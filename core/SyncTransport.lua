-- Nexus: durable outbound Sync queue admission and paced channel transport.

Nexus = Nexus or {}
if type(Nexus.SyncInternals) ~= "table" then Nexus.SyncInternals = {} end

local Transport = {}
Nexus.SyncInternals.Transport = Transport

function Transport.New(options)
    options = options or {}
    local maxBulk = assert(options.maxBulk, "maxBulk required")
    local maxControl = assert(options.maxControl, "maxControl required")
    local responseHeadroom = assert(options.responseHeadroom,
        "responseHeadroom required")
    local chatLimit = assert(options.chatLimit, "chatLimit required")
    local sendInterval = assert(options.sendInterval, "sendInterval required")
    local slowInterval = options.slowInterval or 1.75
    local throttlePause = assert(options.throttlePause,
        "throttlePause required")
    local throttleSlowTime = assert(options.throttleSlowTime,
        "throttleSlowTime required")
    local controlBurstLimit = tonumber(options.controlBurstLimit) or 4
    local maxAttempts = tonumber(options.maxAttempts) or 3
    local cleanupBudget = math.max(1,
        math.floor(tonumber(options.cleanupBudget) or 32))
    local now = assert(options.now, "now callback required")
    local escapedLen = assert(options.escapedLen,
        "escapedLen callback required")
    local log = assert(options.log, "log callback required")
    local stats = assert(options.stats, "stats table required")
    local resolveChannel = assert(options.resolveChannel,
        "resolveChannel callback required")
    local channelLabel = assert(options.channelLabel,
        "channelLabel callback required")
    local sendChat = assert(options.sendChat, "sendChat callback required")
    local addMessageFilter = assert(options.addMessageFilter,
        "addMessageFilter callback required")
    -- Optional: registers a handler for a game event (not a chat message)
    -- with the owner's event frame. Absent, events are not observed.
    local listenEvent = type(options.listenEvent) == "function"
        and options.listenEvent or nil
    local observe = type(options.observe) == "function"
        and options.observe or function() end
    -- The saved Sync mode decision (core/SyncModePolicy.lua), asked before
    -- work is admitted and again before a queued packet is submitted. Absent,
    -- everything is permitted as before.
    local permit = type(options.permit) == "function" and options.permit
        or function() return true end

    local bulk, bulkHead, bulkTail = {}, 1, 0
    local control, controlHead, controlTail = {}, 1, 0
    local preparedCleanupIndex = 1
    local ticker = 0
    local throttlePauseUntil, throttleSlowUntil = 0, 0
    local lastAttempt = -math.huge
    local lastSent = nil
    local consecutiveControl = 0
    local filtersInstalled = false
    local throttleNoticeWindow = 4
    local identityCounts, identityContexts = {}, {}
    local requestIdCounts, requestTransferCounts, cancelledRequests = {}, {}, {}
    local operationOwners = {}
    local outstandingTransfers, requestOutstandingTransfers, requestPackets =
        0, 0, 0
    local T = {}

    local scalarMetadata = {
        "requester", "requestId", "transferId", "shareId", "buildId", "dpsId",
        "queueClass", "enqueuedAt", "expiresAt", "attempts",
        "chunkOrdinal", "chunkTotal", "category",
        "dataKind", "bucket",
        "operationKind", "operationId", "operationVersion", "operationKey",
        "manualGrant", "shareCapability",
    }
    local controlPriority = {share=1,request=2,claim=3,control=4}

    local function RequestScope(metadata)
        if type(metadata) ~= "table" then return "" end
        local requestId = tostring(metadata.requestId or "")
        if requestId == "" then return "" end
        local requester = tostring(metadata.requester or "")
        return tostring(#requester) .. ":" .. requester
            .. tostring(#requestId) .. ":" .. requestId
    end

    local function KeyPart(value)
        value = tostring(value or "")
        return tostring(#value) .. ":" .. value
    end

    local function CopyMetadata(source, queueClass, ordinal, total)
        local copy = {}
        if type(source) == "table" then
            for _, key in ipairs(scalarMetadata) do
                local value = source[key]
                local kind = type(value)
                if kind == "string" or kind == "number"
                    or kind == "boolean" then
                    copy[key] = value
                end
            end
        end
        copy.queueClass = queueClass
        copy.enqueuedAt = tonumber(copy.enqueuedAt) or now()
        copy.attempts = tonumber(copy.attempts) or 0
        copy.chunkOrdinal = tonumber(ordinal) or tonumber(copy.chunkOrdinal) or 1
        copy.chunkTotal = tonumber(total) or tonumber(copy.chunkTotal) or 1
        return copy
    end

    local function EventMetadata(packet)
        return CopyMetadata(packet and packet.metadata,
            packet and packet.metadata and packet.metadata.queueClass or "bulk",
            packet and packet.metadata and packet.metadata.chunkOrdinal or 1,
            packet and packet.metadata and packet.metadata.chunkTotal or 1)
    end

    local function IdentityKey(metadata, queueClass, payload, transferScoped)
        if type(metadata) ~= "table" then return nil end
        local requestId = tostring(metadata.requestId or "")
        local transferId = tostring(metadata.transferId or "")
        local shareId = tostring(metadata.shareId or "")
        local requester = tostring(metadata.requester or "")
        local operationKey = tostring(metadata.operationKey or "")
        if operationKey ~= "" then
            return KeyPart(queueClass) .. KeyPart("operation")
                .. KeyPart(operationKey)
        end
        if transferScoped and transferId ~= "" then
            return KeyPart(queueClass) .. KeyPart(requester)
                .. KeyPart(requestId) .. KeyPart(transferId)
        end
        if shareId ~= "" then
            return KeyPart(queueClass) .. KeyPart("share") .. KeyPart(shareId)
        end
        if transferId ~= "" or requestId ~= "" then
            return KeyPart(queueClass) .. KeyPart(requester)
                .. KeyPart(requestId) .. KeyPart(transferId)
                .. KeyPart(payload)
        end
        return nil
    end

    local function OperationContext(metadata)
        if type(metadata) ~= "table" then return nil end
        local status = metadata.operationStatus or metadata.shareStatus
        if type(status) ~= "table" then return nil end
        local state = operationOwners[status]
        if not state then
            state = {terminal=false}
            operationOwners[status] = state
        end
        return {
            operationStatus=status,
            -- Preserve the established Share callback while Sync moves to the
            -- generic Share/delete operation owner.
            shareStatus=metadata.shareStatus,
            _operationState=state,
        }
    end

    local function NewPacket(payload, metadata, queueClass, ordinal, total,
        identityKey)
        local pause = Nexus and Nexus.SessionPause
        return {
            payload=payload,
            pauseEpoch=pause and pause.Status().epoch or 0,
            metadata=CopyMetadata(metadata, queueClass, ordinal, total),
            identityKey=identityKey,
            -- Only admitted Share/delete operations retain an opaque owner
            -- reference. Wire text and represented payloads stay queue-owned.
            context=OperationContext(metadata),
        }
    end

    local function TrackAdmit(packet)
        local key = packet and packet.identityKey
        local newIdentity = false
        if key then
            local count = tonumber(identityCounts[key]) or 0
            if count == 0 then
                outstandingTransfers = outstandingTransfers + 1
                newIdentity = true
            end
            identityCounts[key] = count + 1
            if packet.context and not identityContexts[key] then
                identityContexts[key] = packet.context
            end
        end
        local requestScope = packet and RequestScope(packet.metadata) or ""
        if requestScope ~= "" then
            if newIdentity then
                requestOutstandingTransfers = requestOutstandingTransfers + 1
                requestTransferCounts[requestScope] =
                    (tonumber(requestTransferCounts[requestScope]) or 0) + 1
            end
            requestIdCounts[requestScope] =
                (tonumber(requestIdCounts[requestScope]) or 0) + 1
            requestPackets = requestPackets + 1
        end
    end

    local function TrackRemove(packet)
        local key = packet and packet.identityKey
        local removedIdentity = false
        if key and identityCounts[key] then
            local count = identityCounts[key] - 1
            if count <= 0 then
                identityCounts[key] = nil
                identityContexts[key] = nil
                outstandingTransfers = math.max(0, outstandingTransfers - 1)
                removedIdentity = true
            else
                identityCounts[key] = count
            end
        end
        local requestScope = packet and RequestScope(packet.metadata) or ""
        if requestScope ~= "" and requestIdCounts[requestScope] then
            if removedIdentity then
                requestOutstandingTransfers = math.max(0,
                    requestOutstandingTransfers - 1)
                local transfers = (tonumber(requestTransferCounts[requestScope])
                    or 0) - 1
                if transfers <= 0 then
                    requestTransferCounts[requestScope] = nil
                else
                    requestTransferCounts[requestScope] = transfers
                end
            end
            local count = requestIdCounts[requestScope] - 1
            requestPackets = math.max(0, requestPackets - 1)
            if count <= 0 then
                requestIdCounts[requestScope] = nil
                local attemptedScope = lastSent and lastSent.packet
                    and RequestScope(lastSent.packet.metadata) or ""
                if attemptedScope ~= requestScope then
                    cancelledRequests[requestScope] = nil
                end
            else
                requestIdCounts[requestScope] = count
            end
        end
    end

    local function OperationState(packet)
        local context = packet and packet.context
        local state = type(context) == "table" and context._operationState
            or nil
        if type(context) ~= "table" or type(context.operationStatus) ~= "table"
            or type(state) ~= "table" then return nil end
        return state
    end

    local function CopyFields(fields)
        local copy = {}
        for key, value in pairs(type(fields) == "table" and fields or {}) do
            copy[key] = value
        end
        return copy
    end

    local function ObserveOperation(kind, fields, packet)
        local state = OperationState(packet)
        if not state or state.terminal then return false end
        observe(kind, fields, EventMetadata(packet), packet.context)
        return true
    end

    local function MarkOperationTerminal(packet)
        local state = OperationState(packet)
        if not state or state.terminal then return false end
        state.terminal = true
        local status = packet.context and packet.context.operationStatus
        if status then operationOwners[status] = nil end
        return true
    end

    local function ObserveOperationTerminal(packet, outcome, fields)
        if not MarkOperationTerminal(packet) then return false end
        local event = CopyFields(fields)
        event.outcome = tostring(outcome or "reset")
        observe("operation_terminal", event, EventMetadata(packet),
            packet.context)
        return true
    end

    local function ObserveDropped(packet, fields)
        local state = OperationState(packet)
        if state then
            if not MarkOperationTerminal(packet) then return false end
        end
        observe("send_dropped", fields, EventMetadata(packet),
            packet and packet.context)
        return true
    end

    local function ObserveSettled(packet, fields)
        if not MarkOperationTerminal(packet) then return false end
        observe("send_settled", fields, EventMetadata(packet), packet.context)
        return true
    end

    local function ExistingOperation(identityKey)
        if not identityKey then return nil end
        local context = identityContexts[identityKey]
        if not context and lastSent and lastSent.packet
            and lastSent.packet.identityKey == identityKey
            and not lastSent.requeued then
            local state = OperationState(lastSent.packet)
            if state and not state.terminal then
                context = lastSent.packet.context
            end
        end
        return context and context.operationStatus or nil
    end

    local function Depth(head, tail)
        return math.max(0,
            (tonumber(tail) or 0) - (tonumber(head) or 1) + 1)
    end

    local function QueueDepth(isControl)
        if isControl then return Depth(controlHead, controlTail) end
        return Depth(bulkHead, bulkTail)
    end

    function T.Snapshot()
        local bulkDepth = Depth(bulkHead, bulkTail)
        local controlDepth = Depth(controlHead, controlTail)
        local current = now()
        local bulkPacket, controlPacket = bulk[bulkHead], control[controlHead]
        local function Stale(packet)
            if not packet then return false end
            local requestScope = RequestScope(packet.metadata)
            local expiresAt = tonumber(packet.metadata.expiresAt)
            return (requestScope ~= ""
                    and cancelledRequests[requestScope] == true)
                or (expiresAt and current >= expiresAt) or false
        end
        local bulkStale, controlStale = Stale(bulkPacket), Stale(controlPacket)
        local estimatedStale = (bulkStale and bulkDepth or 0)
            + (controlStale and controlDepth or 0)
        local oldestValidAge = 0
        local function ConsiderValidAge(packet)
            if packet and not Stale(packet) then
                oldestValidAge = math.max(oldestValidAge,
                    math.max(0, current - (tonumber(packet.metadata.enqueuedAt)
                        or current)))
            end
        end
        ConsiderValidAge(controlPacket)
        ConsiderValidAge(bulkPacket)
        local headQueueClass = "none"
        if controlPacket and not controlStale
            and (not bulkPacket or bulkStale
                or consecutiveControl < controlBurstLimit) then
            headQueueClass = tostring(controlPacket.metadata.queueClass
                or "control")
        elseif bulkPacket and not bulkStale then
            headQueueClass = "bulk"
        elseif controlStale then
            headQueueClass = "stale-control"
        elseif bulkStale then
            headQueueClass = "stale-bulk"
        end
        return {
            bulk=bulkDepth, control=controlDepth,
            outbound=bulkDepth + controlDepth,
            maxBulk=maxBulk, maxControl=maxControl,
            responseHeadroom=responseHeadroom,
            throttlePauseUntil=throttlePauseUntil,
            controlBurst=consecutiveControl,
            outstandingTransfers=outstandingTransfers,
            requestOutstandingTransfers=requestOutstandingTransfers,
            requestRelated=requestPackets,
            estimatedStaleBacklog=estimatedStale,
            estimatedStaleBulk=bulkStale and bulkDepth or 0,
            estimatedStaleControl=controlStale and controlDepth or 0,
            oldestValidAge=oldestValidAge,
            headQueueClass=headQueueClass,
            expiredInspected=tonumber(stats.expiredInspected) or 0,
            cleanupInspected=tonumber(stats.cleanupInspected) or 0,
            expiredRemoved=tonumber(stats.expiredRemoved) or 0,
            supersededRemoved=tonumber(stats.supersededRemoved) or 0,
            cleanupBatches=tonumber(stats.cleanupBatches) or 0,
            admissionRejected=tonumber(stats.admissionRejected) or 0,
            duplicateSuppressed=tonumber(stats.duplicateSuppressed) or 0,
        }
    end

    -- Exact, bounded projection for one immutable request identity. This uses
    -- queue-owned scalar counters; status polling never scans or retains wire
    -- payloads and unrelated maintenance traffic cannot become request work.
    function T.RequestSnapshot(requester, requestId)
        local scope = RequestScope({requester=requester,requestId=requestId})
        if scope == "" then
            return {packets=0,outstandingTransfers=0,requestRelated=0}
        end
        local packets = math.max(0, tonumber(requestIdCounts[scope]) or 0)
        return {
            packets=packets,
            outstandingTransfers=math.max(0,
                tonumber(requestTransferCounts[scope]) or 0),
            requestRelated=packets,
        }
    end

    function T.BulkFree()
        return math.max(0, maxBulk - Depth(bulkHead, bulkTail))
    end

    function T.Backpressured()
        return T.BulkFree() < responseHeadroom
    end

    function T.CanAdmit(count)
        return tonumber(count) ~= nil and count >= 1
            and count <= T.BulkFree()
    end

    function T.HasPending()
        return bulk[bulkHead] ~= nil or control[controlHead] ~= nil
    end

    local function ValidatePayload(payload)
        if type(payload) ~= "string" or payload == "" then return false end
        local wireLength = escapedLen(payload)
        if wireLength > chatLimit then
            stats.oversizeDropped = (stats.oversizeDropped or 0) + 1
            log("TX", "REJECT oversize queued msg (%d>%d): %s",
                wireLength, chatLimit, payload:sub(1, 40))
            return false
        end
        return true
    end

    local function RejectOverflow(kind, need, depth, cap)
        stats.queueOverflowRejected =
            (stats.queueOverflowRejected or 0) + 1
        stats.admissionRejected = (stats.admissionRejected or 0) + 1
        log("TX", "REJECT newest %s packet(s): queue full (%d+%d>%d)",
            tostring(kind), tonumber(depth) or 0, tonumber(need) or 1,
            tonumber(cap) or 0)
        observe("queue_rejected", {outcome="queue full",chunks=need,
            queue=depth,reason=tostring(kind)})
        return false, "sync queue full"
    end

    -- Work the saved Sync mode refuses is never admitted, so no backlog can
    -- wait behind the refusal and be released later.
    local function RefuseByMode(metadata, chunks, queueClass)
        local permitted, why = permit(metadata)
        if permitted then return nil end
        stats.modeRefused = (stats.modeRefused or 0) + 1
        stats.admissionRejected = (stats.admissionRejected or 0) + 1
        observe("queue_rejected", {outcome="sync mode",chunks=chunks or 1,
            reason=tostring(why),queueClass=queueClass})
        return why or "saved Sync mode refused"
    end

    local function Admit(packet, isControl)
        if isControl then
            controlTail = controlTail + 1
            control[controlTail] = packet
        else
            bulkTail = bulkTail + 1
            bulk[bulkTail] = packet
        end
        TrackAdmit(packet)
        local key = packet.metadata.queueClass == "share"
            and "admittedShare" or isControl and "admittedControl"
            or "admittedBulk"
        stats[key] = (stats[key] or 0) + 1
    end

    function T.Enqueue(payload, metadata)
        if not ValidatePayload(payload) then return false, "invalid packet" end
        local refused = RefuseByMode(metadata, 1, "bulk")
        if refused then return false, refused end
        -- A single-packet enqueue is packet-scoped. Some compatibility paths
        -- legitimately enqueue distinct chunks one at a time under one transfer
        -- ID; only an identical packet is a duplicate here.
        local identityKey = IdentityKey(metadata, "bulk", payload, false)
        local existingOperation = ExistingOperation(identityKey)
        if identityKey and (identityCounts[identityKey] or existingOperation) then
            stats.duplicateSuppressed = (stats.duplicateSuppressed or 0) + 1
            observe("queue_deduplicated", {outcome="suppressed",chunks=1,
                queue=T.Snapshot().bulk,queueClass="bulk"})
            return true, "duplicate", existingOperation
        end
        local depth = Depth(bulkHead, bulkTail)
        if depth >= maxBulk then
            return RejectOverflow("bulk", 1, depth, maxBulk)
        end
        local packet = NewPacket(payload, metadata, "bulk", 1, 1, identityKey)
        Admit(packet, false)
        stats.admittedPackets = (stats.admittedPackets or 0) + 1
        stats.admittedBytes = (stats.admittedBytes or 0) + escapedLen(payload)
        return true, nil, packet.context and packet.context.operationStatus
    end

    function T.EnqueueBatch(payloads, metadata)
        if type(payloads) ~= "table" or #payloads == 0 then
            return false, "empty batch"
        end
        for index = 1, #payloads do
            if not ValidatePayload(payloads[index]) then
                return false, "invalid packet"
            end
        end
        local refused = RefuseByMode(metadata, #payloads,
            type(metadata) == "table" and metadata.queueClass or "bulk")
        if refused then return false, refused end
        local isControl = type(metadata) == "table"
            and (metadata.queueClass == "control"
                or metadata.queueClass == "share"
                or metadata.queueClass == "request"
                or metadata.queueClass == "claim")
        local depth = QueueDepth(isControl)
        local cap = isControl and maxControl or maxBulk
        local queueClass = isControl and tostring(metadata.queueClass)
            or "bulk"
        -- A validated batch is one immutable transfer, so its request/transfer
        -- identity is sufficient to suppress a second outstanding copy.
        local identityKey = IdentityKey(metadata, queueClass, payloads[1], true)
        local existingOperation = ExistingOperation(identityKey)
        if identityKey and (identityCounts[identityKey] or existingOperation) then
            stats.duplicateSuppressed = (stats.duplicateSuppressed or 0) + 1
            observe("queue_deduplicated", {outcome="suppressed",
                chunks=#payloads,queue=depth,queueClass=queueClass})
            return true, "duplicate", existingOperation
        end
        if depth + #payloads > cap then
            return RejectOverflow(isControl and "control batch" or "bulk batch",
                #payloads, depth, cap)
        end
        local admittedBytes = 0
        local operationStatus
        for index = 1, #payloads do
            admittedBytes = admittedBytes + escapedLen(payloads[index])
            local packet = NewPacket(payloads[index], metadata, queueClass,
                index, #payloads, identityKey)
            operationStatus = operationStatus
                or packet.context and packet.context.operationStatus
            Admit(packet, isControl)
        end
        stats.admittedPackets = (stats.admittedPackets or 0) + #payloads
        stats.admittedBytes = (stats.admittedBytes or 0) + admittedBytes
        observe("queue_admitted", {outcome="admitted",chunks=#payloads,
            queue=QueueDepth(isControl),queueClass=queueClass},
            CopyMetadata(metadata, queueClass, 1, #payloads))
        return true, nil, operationStatus
    end

    function T.EnqueueControl(payload, metadata)
        if not ValidatePayload(payload) then return false, "invalid packet" end
        local refused = RefuseByMode(metadata, 1,
            type(metadata) == "table" and metadata.queueClass or "control")
        if refused then return false, refused end
        local requestedClass = type(metadata) == "table"
            and tostring(metadata.queueClass or "control") or "control"
        local queueClass = requestedClass == "share" and "share"
            or requestedClass == "request" and "request"
            or requestedClass == "claim" and "claim" or "control"
        local identityKey = IdentityKey(metadata, queueClass, payload, true)
        local existingOperation = ExistingOperation(identityKey)
        if identityKey and (identityCounts[identityKey] or existingOperation) then
            stats.duplicateSuppressed = (stats.duplicateSuppressed or 0) + 1
            observe("queue_deduplicated", {outcome="suppressed",chunks=1,
                queue=Depth(controlHead, controlTail),queueClass=queueClass})
            return true, "duplicate", existingOperation
        end
        local depth = Depth(controlHead, controlTail)
        if depth >= maxControl then
            return RejectOverflow("control", 1, depth, maxControl)
        end
        local packet = NewPacket(payload, metadata, queueClass, 1, 1,
            identityKey)
        if queueClass ~= "control" and depth > 0 then
            -- Explicit Share, requests, and claims have stable bounded priority
            -- while retaining FIFO order within their class. They still consume
            -- the same fixed control cap and never overwrite older entries.
            local insertion = controlHead
            while insertion <= controlTail
                and (controlPriority[control[insertion].metadata.queueClass]
                        or 4)
                    <= (controlPriority[queueClass] or 4) do
                insertion = insertion + 1
            end
            controlTail = controlTail + 1
            for index = controlTail, insertion + 1, -1 do
                control[index] = control[index - 1]
            end
            control[insertion] = packet
            TrackAdmit(packet)
        else
            Admit(packet, true)
        end
        stats.admittedPackets = (stats.admittedPackets or 0) + 1
        stats.admittedBytes = (stats.admittedBytes or 0) + escapedLen(payload)
        return true, nil, packet.context and packet.context.operationStatus
    end

    local function IsWaitingNotice(text)
        text = type(text) == "string" and text:lower() or ""
        return text:find("waiting to send", 1, true)
            or text:find("wait to send", 1, true)
            or text:find("message is queued", 1, true)
    end

    local function IsThrottleNotice(text)
        text = type(text) == "string" and text:lower() or ""
        return IsWaitingNotice(text)
            or text:find("sending messages too quickly", 1, true)
            or text:find("too many messages", 1, true)
            or text:find("chat thrott", 1, true)
    end

    local function PushFront(packet, isControl)
        if isControl then
            if Depth(controlHead, controlTail) == 0 then
                control, controlHead, controlTail = {[1]=packet}, 1, 1
            else
                controlHead = controlHead - 1
                control[controlHead] = packet
            end
        elseif Depth(bulkHead, bulkTail) == 0 then
            bulk, bulkHead, bulkTail = {[1]=packet}, 1, 1
        else
            bulkHead = bulkHead - 1
            bulk[bulkHead] = packet
        end
        TrackAdmit(packet)
    end

    function T.NoteTransportNotice(text)
        -- Offline notices remain visible. The wire owns localized exact-target
        -- attribution; its callback cancels both consumers and producers.
        if type(options.noteOfflineNotice)=="function" and options.noteOfflineNotice(text) then return false end
        if not IsThrottleNotice(text) then return false end
        local current = now()
        if current - lastAttempt > throttleNoticeWindow then return false end
        throttlePauseUntil = math.max(throttlePauseUntil or 0,
            current + throttlePause)
        throttleSlowUntil = math.max(throttleSlowUntil or 0,
            current + throttleSlowTime)
        ticker = 0
        local attempted = lastSent
        if attempted and not attempted.requeued then
            attempted.requeued = true
            local packet = attempted.packet
            local expiresAt = tonumber(packet.metadata.expiresAt)
            local requestScope = RequestScope(packet.metadata)
            local superseded = requestScope ~= ""
                and cancelledRequests[requestScope] == true
            local cap = attempted.isControl and maxControl or maxBulk
            local queueHasRoom = QueueDepth(attempted.isControl) < cap
            if packet.metadata.attempts < maxAttempts and queueHasRoom
                and (not expiresAt or current < expiresAt) and not superseded then
                PushFront(packet, attempted.isControl)
                stats.requeued = (stats.requeued or 0) + 1
                observe("send_requeued", {outcome="requeued",
                    reason="server throttle",attempts=packet.metadata.attempts,
                    queue=T.Snapshot().outbound}, EventMetadata(packet),
                    packet.context)
            else
                if superseded then
                    stats.supersededAfterAttempt =
                        (stats.supersededAfterAttempt or 0) + 1
                    if not requestIdCounts[requestScope] then
                        cancelledRequests[requestScope] = nil
                    end
                else
                    stats.retryExhausted = (stats.retryExhausted or 0) + 1
                end
                ObserveDropped(packet, {outcome="dropped",
                    reason=superseded and "superseded"
                        or expiresAt and current >= expiresAt and "expired"
                        or not queueHasRoom and "retry queue full"
                        or "throttle exhausted",
                    attempts=packet.metadata.attempts,
                    queue=T.Snapshot().outbound})
            end
        end
        log("TX", "server throttle detected; transport paused %.0fs",
            throttlePause)
        return IsWaitingNotice(text) and true or false
    end

    function T.InstallFilters()
        if filtersInstalled then return end
        filtersInstalled = true
        local function QuietWaitNotice(_, _, text, ...)
            if T.NoteTransportNotice(text) then return true end
            return false, text, ...
        end
        pcall(addMessageFilter, "CHAT_MSG_SYSTEM", QuietWaitNotice)
        -- A UI error is an event (3.3.5: the message is its first argument),
        -- never a chat message: the client runs message filters only for
        -- CHAT_MSG events, so a filter registered for it never ran. A frame
        -- registered for the event sees it. The same attribution to a recent
        -- attempt applies; the error itself is left to the game to show.
        if listenEvent then
            pcall(listenEvent, "UI_ERROR_MESSAGE", function(message)
                T.NoteTransportNotice(message)
            end)
        end
    end

    local function Pop(isControl, selectedIndex)
        local packet
        if isControl then packet = control[selectedIndex or controlHead]
        else packet = bulk[bulkHead] end
        if isControl and selectedIndex and selectedIndex > controlHead then
            -- Restricted dispatch or cleanup removes only its selected Share. Retain
            -- every withheld control packet and the relative FIFO order.
            for index = selectedIndex, controlTail - 1 do
                control[index] = control[index + 1]
            end
            control[controlTail], controlTail = nil, controlTail - 1
        elseif isControl then
            control[controlHead] = nil
            controlHead = controlHead + 1
            if controlHead > controlTail then
                control, controlHead, controlTail = {}, 1, 0
            end
        else
            bulk[bulkHead] = nil
            bulkHead = bulkHead + 1
            if bulkHead > bulkTail then
                bulk, bulkHead, bulkTail = {}, 1, 0
            end
        end
        TrackRemove(packet)
        return packet
    end

    local function StaleReason(packet, current)
        if not packet then return nil end
        if OperationState(packet) and type(options.operationCurrent) == "function"
            and options.operationCurrent(packet.context.operationStatus) ~= true then
            return "superseded", "player or catalog changed"
        end
        local requestScope = RequestScope(packet.metadata)
        if requestScope ~= "" and cancelledRequests[requestScope] == true then
            return "superseded"
        end
        local expiresAt = tonumber(packet.metadata.expiresAt)
        if expiresAt and current >= expiresAt then return "expired" end
        return nil
    end

    local function PruneQueue(isControl, current)
        local inspected, expired, superseded = 0, 0, 0
        for _ = 1, cleanupBudget do
            local packet
            if isControl then packet = control[controlHead]
            else packet = bulk[bulkHead] end
            if not packet then break end
            inspected = inspected + 1
            local reason, detail = StaleReason(packet, current)
            if not reason then break end
            Pop(isControl)
            if OperationState(packet) then
                ObserveOperationTerminal(packet, reason, {reason=detail or reason,
                    attempts=packet.metadata.attempts,
                    queue=QueueDepth(true) + QueueDepth(false)})
            end
            if reason == "expired" then expired = expired + 1
            else superseded = superseded + 1 end
        end
        return inspected, expired, superseded
    end

    local function PrunePreparedShares(current)
        local inspected, expired, superseded = 0, 0, 0
        -- A live requeued request can withhold the head. Rotate through a
        -- bounded slice so owned Share receipts still settle without sending.
        local remaining = math.min(cleanupBudget, QueueDepth(true))
        for _ = 1, remaining do
            if preparedCleanupIndex < controlHead
                or preparedCleanupIndex > controlTail then
                preparedCleanupIndex = controlHead
            end
            local packet = control[preparedCleanupIndex]
            if not packet then break end
            inspected = inspected + 1
            local reason, detail
            if packet.metadata.queueClass == "share"
                and packet.metadata.operationKind == "share"
                and OperationState(packet) then
                reason, detail = StaleReason(packet, current)
            end
            if reason then
                Pop(true, preparedCleanupIndex)
                ObserveOperationTerminal(packet, reason, {reason=detail or reason,
                    attempts=packet.metadata.attempts,
                    queue=QueueDepth(true) + QueueDepth(false)})
                if reason == "expired" then expired = expired + 1
                else superseded = superseded + 1 end
            else
                preparedCleanupIndex = preparedCleanupIndex + 1
            end
        end
        return inspected, expired, superseded
    end

    local function PruneStaleHeads(current)
        local controlInspected, controlExpired, controlSuperseded =
            PruneQueue(true, current)
        local bulkInspected, bulkExpired, bulkSuperseded =
            PruneQueue(false, current)
        local preparedInspected, preparedExpired, preparedSuperseded =
            PrunePreparedShares(current)
        local inspected = controlInspected + bulkInspected + preparedInspected
        local expired = controlExpired + bulkExpired + preparedExpired
        local superseded = controlSuperseded + bulkSuperseded + preparedSuperseded
        local removed = expired + superseded
        stats.cleanupInspected = (stats.cleanupInspected or 0) + inspected
        stats.expiredInspected = (stats.expiredInspected or 0) + expired
        if removed > 0 then
            stats.cleanupBatches = (stats.cleanupBatches or 0) + 1
            stats.expiredRemoved = (stats.expiredRemoved or 0) + expired
            stats.supersededRemoved = (stats.supersededRemoved or 0)
                + superseded
            -- Preserve the established aggregate while adding exact cleanup
            -- outcomes. One bounded event replaces per-packet trace churn.
            stats.expiredDropped = (stats.expiredDropped or 0) + expired
            observe("queue_cleanup", {outcome="removed",chunks=removed,
                expired=expired,superseded=superseded,
                queue=T.Snapshot().outbound,queueClass="heads"})
        end
    end

    local function ExpireAttemptCancellation(current)
        if not lastSent
            or current - lastAttempt <= throttleNoticeWindow then return end
        if not lastSent.requeued and OperationState(lastSent.packet) then
            ObserveSettled(lastSent.packet, {outcome="sent-attempted",
                reason="attribution window elapsed",
                attempts=lastSent.packet.metadata.attempts,
                queue=QueueDepth(true) + QueueDepth(false)})
        end
        local requestScope = lastSent.packet
            and RequestScope(lastSent.packet.metadata) or ""
        if requestScope ~= "" and not requestIdCounts[requestScope] then
            cancelledRequests[requestScope] = nil
        end
        lastSent = nil
    end

    -- A queued answer to a peer's request for a record this session
    -- explicitly shared, inside that Share's own deadline.
    local function ShareFollowUp(packet)
        local metadata = packet and packet.metadata
        local policy = Nexus and Nexus.SyncModePolicy
        return type(metadata) == "table" and metadata.buildId ~= nil
            and (metadata.shareCapability == true
                or type(metadata.requester) == "string" and metadata.requester ~= "")
            and policy ~= nil and type(policy.ExplicitShareActive) == "function"
            and policy.ExplicitShareActive(metadata.buildId) == true
    end

    local function SelectPacket(current, preparedShareOnly)
        local controlPacket = control[controlHead]
        local bulkPacket = bulk[bulkHead]
        if StaleReason(controlPacket, current) then controlPacket = nil end
        if StaleReason(bulkPacket, current) then bulkPacket = nil end
        if preparedShareOnly == "follow-up" then
            -- The capability notice of a live explicit Share goes out before
            -- that Share's summary, so the peer's request can state its own.
            for index = controlHead, controlTail do
                local packet = control[index]
                if packet.metadata.shareCapability == true
                    and ShareFollowUp(packet)
                    and not StaleReason(packet, current) then
                    return packet, true, index
                end
            end
        end
        if preparedShareOnly then
            -- EnqueueControl prioritizes Shares, but a throttled earlier
            -- non-Share can be pushed ahead of them. Inspect only the bounded
            -- control queue; never release that unrelated packet to make room.
            for index = controlHead, controlTail do
                local packet = control[index]
                local state = OperationState(packet)
                local status = packet.context and packet.context.operationStatus
                if packet.metadata.queueClass == "share"
                    and packet.metadata.operationKind == "share"
                    and state and not state.terminal and status.kind == "share"
                    and not status.terminal and not StaleReason(packet, current) then
                    return packet, true, index
                end
            end
            -- The explicit-Share turn also sends the answers to requests
            -- for an explicitly shared record: the claim, then the chunks.
            if preparedShareOnly == "follow-up" then
                if ShareFollowUp(controlPacket) then return controlPacket, true end
                if ShareFollowUp(bulkPacket) then return bulkPacket, false end
            end
            return nil
        end
        if controlPacket and (not bulkPacket
            or consecutiveControl < controlBurstLimit) then
            return controlPacket, true
        end
        if bulkPacket then return bulkPacket, false end
        return controlPacket, controlPacket ~= nil
    end

    -- Queue housekeeping has no channel, hash or catalog dependency. Keep the
    -- existing bounded cleanup and attempt settlement separate from sending.
    function T.Housekeep()
        -- Scope cleanup may compact either queue. Run it before selection;
        -- per-packet wire policy/readiness checks are read-only.
        if type(options.housekeepWire)=="function" then options.housekeepWire() end
        local current = now()
        ExpireAttemptCancellation(current)
        PruneStaleHeads(current)
        return current
    end

    local function Pump(elapsed, preparedShareOnly)
        local current = T.Housekeep()
        if current < (throttlePauseUntil or 0) then return end
        ticker = ticker + (elapsed or 0)
        local interval = current < (throttleSlowUntil or 0)
            and slowInterval or sendInterval
        if ticker < interval then return end
        ticker = 0

        local packet, isControl, selectedIndex = SelectPacket(current, preparedShareOnly)
        if not packet then return end
        local function RefreshSelection()
            if not isControl then return bulk[bulkHead]==packet end
            if control[selectedIndex or controlHead]==packet then return true end
            -- An immediate native notice can cancel another peer, compacting
            -- the mixed control queue. Relocate this exact immutable packet.
            for index=controlHead,controlTail do
                if control[index]==packet then selectedIndex=index;return true end
            end
            return false
        end

        -- Queued before the saved mode refused it (for example a mode change
        -- by an existing control): end it through the existing dropped
        -- handling with the mode as its reason. It is not held at the head,
        -- where it would stall permitted work, and never released later.
        local permitted, modeWhy = permit(packet.metadata)
        if permitted then
            local pause = Nexus and Nexus.SessionPause
            if pause and pause.Status().epoch ~= (packet.pauseEpoch or 0) then
                permitted, modeWhy = false, "admitted before a session pause"
            end
        end
        if not RefreshSelection() then return end
        if not permitted then
            Pop(isControl, selectedIndex)
            stats.modeDropped = (stats.modeDropped or 0) + 1
            ObserveDropped(packet, {outcome="dropped",
                reason=tostring(modeWhy or "saved Sync mode refused"),
                attempts=packet.metadata.attempts,
                queue=T.Snapshot().outbound})
            return
        end
        if type(options.canDispatch)=="function" then
            local allowed=options.canDispatch(packet.payload,packet.metadata)
            if allowed~=true or not RefreshSelection() then return end
        end
        local channel = resolveChannel()
        if not channel or not RefreshSelection() then return end
        -- The dispatch and channel reads above can run other code: after a
        -- Pause, or a Pause and Resume, this packet is not submitted now; the
        -- next turn ends it through the epoch check above.
        do
            local pause = Nexus and Nexus.SessionPause
            if pause and (pause.IsPaused() or pause.Status().epoch ~= (packet.pauseEpoch or 0)) then return end
        end
        local escaped = packet.payload:gsub("|", "||")
        if #escaped > chatLimit then
            log("TX", "DROPPED oversize msg (%d>%d): %s",
                #escaped, chatLimit, packet.payload:sub(1, 40))
            stats.oversizeDropped = (stats.oversizeDropped or 0) + 1
            Pop(isControl, selectedIndex)
            ObserveDropped(packet, {outcome="dropped",reason="oversize",
                queue=T.Snapshot().outbound})
            return
        end

        -- The pre-submit observers below (the previous packet's settlement and
        -- this packet's send_attempting) run other code. Nothing is committed
        -- before them: this attempt is only prospective until the final check.
        if lastSent and lastSent.packet then
            if not lastSent.requeued and OperationState(lastSent.packet) then
                -- That packet really was submitted; it settles once
                -- (MarkOperationTerminal), whatever happens to this one.
                ObserveSettled(lastSent.packet, {outcome="sent-attempted",
                    reason="later send",
                    attempts=lastSent.packet.metadata.attempts,
                    queue=QueueDepth(true) + QueueDepth(false)})
            end
        end
        local attempt = packet.metadata.attempts + 1
        if OperationState(packet) then
            ObserveOperation("send_attempting", {outcome="attempting",
                attempts=attempt,
                queue=QueueDepth(true) + QueueDepth(false)}, packet)
        end
        -- Final submission boundary (issue #171). A callback above may have
        -- removed or moved this exact packet: then it is not sent and no
        -- other entry is popped. After a Pause, or a Pause and Resume, since
        -- its admission (its own original epoch) it is dropped unsent, with no
        -- attempt counted; the previous submission keeps its identity.
        if not RefreshSelection() then return end
        -- Cancelled, superseded or expired by a callback: not sent now; the
        -- existing stale-head pruning ends it on a later turn.
        if StaleReason(packet, current) then return end
        do
            local pause = Nexus and Nexus.SessionPause
            if pause and (pause.IsPaused() or pause.Status().epoch ~= (packet.pauseEpoch or 0)) then
                Pop(isControl, selectedIndex)
                stats.modeDropped = (stats.modeDropped or 0) + 1
                ObserveDropped(packet, {outcome="dropped",
                    reason="admitted before a session pause",
                    attempts=packet.metadata.attempts,
                    queue=T.Snapshot().outbound})
                return
            end
        end
        if lastSent and lastSent.packet then
            local priorScope = RequestScope(lastSent.packet.metadata)
            if priorScope ~= "" and not requestIdCounts[priorScope] then
                cancelledRequests[priorScope] = nil
            end
        end
        lastAttempt = current
        lastSent = nil
        packet.metadata.attempts = attempt
        stats.sendAttempts = (stats.sendAttempts or 0) + 1
        stats.attempted = (stats.attempted or 0) + 1
        local ok, accepted
        if type(options.sendPacket)=="function" then
            ok, accepted = pcall(options.sendPacket,packet.payload,packet.metadata,channel)
        else
            ok, accepted = pcall(sendChat, escaped, "CHANNEL", nil, channel)
        end
        if not RefreshSelection() then
            -- A synchronous offline/error callback already removed and settled
            -- this packet. Never pop an unrelated entry or recreate lastSent.
            lastAttempt=-math.huge
            stats.cancelledDuringAttempt=(stats.cancelledDuringAttempt or 0)+1
            return
        end
        if ok and accepted~=false then
            Pop(isControl, selectedIndex)
            if isControl then
                consecutiveControl = consecutiveControl + 1
            else
                consecutiveControl = 0
            end
            lastSent = {packet=packet,isControl=isControl,sentAt=current,
                requeued=false}
            stats.sent = (stats.sent or 0) + 1
            -- One outbound unit is a whole transfer: its last chunk, or a
            -- packet that is not part of a sequence.
            if (tonumber(packet.metadata.chunkOrdinal) or 1)
                >= (tonumber(packet.metadata.chunkTotal) or 1) then
                stats.unitsSent = (stats.unitsSent or 0) + 1
            end
            log("TX", "attempted %d chars ch=%s: %s",
                #escaped, tostring(channel), packet.payload:sub(1, 44))
            observe("send_attempted", {outcome="api returned",bytes=#escaped,
                attempts=packet.metadata.attempts,queue=T.Snapshot().outbound},
                EventMetadata(packet), packet.context)
        else
            stats.sendFailures = (stats.sendFailures or 0) + 1
            throttlePauseUntil = math.max(throttlePauseUntil or 0, current + 2)
            if packet.metadata.attempts >= maxAttempts then
                Pop(isControl, selectedIndex)
                stats.retryExhausted = (stats.retryExhausted or 0) + 1
                log("TX", "SendChatMessage FAILED ch=%s; retry exhausted",
                    tostring(channelLabel()))
                ObserveDropped(packet, {outcome="dropped",
                    reason="retry exhausted",attempts=packet.metadata.attempts,
                    queue=T.Snapshot().outbound})
            else
                log("TX", "SendChatMessage FAILED ch=%s; retained for retry",
                    tostring(channelLabel()))
                observe("send_retry", {outcome="retained",reason="send failed",
                    attempts=packet.metadata.attempts,
                    queue=T.Snapshot().outbound}, EventMetadata(packet),
                    packet.context)
            end
        end
    end

    function T.Pump(elapsed)
        return Pump(elapsed, false)
    end

    -- An explicit Share already owns immutable, prepared wire bytes. Catalog
    -- preparation may withhold other traffic without starving this admission.
    -- Use the same ticker, throttle, wire checks and operation settlement.
    function T.PumpPreparedShare(elapsed)
        return Pump(elapsed, true)
    end

    -- Prepared Shares, and the answers to requests for a shared record.
    function T.PumpExplicitShare(elapsed)
        return Pump(elapsed, "follow-up")
    end

    function T.ThrottleRemaining()
        return math.max(0, (throttlePauseUntil or 0) - now())
    end

    -- Read-only view for schedulers. `waiting` counts valid queued packets,
    -- `midTransfer` is true while a started multi-chunk transfer still has a
    -- valid chunk at either queue head, `unitsSent` counts completed units.
    function T.OutboundProgress()
        local current = now()
        local function Continues(packet)
            return packet ~= nil and not StaleReason(packet, current)
                and (tonumber(packet.metadata.chunkOrdinal) or 1) > 1
        end
        local snapshot = T.Snapshot()
        return {
            waiting=math.max(0, (tonumber(snapshot.outbound) or 0)
                - (tonumber(snapshot.estimatedStaleBacklog) or 0)),
            midTransfer=Continues(control[controlHead]) or Continues(bulk[bulkHead]),
            unitsSent=tonumber(stats.unitsSent) or 0,
        }
    end

    function T.CancelPeer(requester, reason)
        if type(requester)~="string" or requester=="" then return false end
        reason=reason or "peer unavailable"
        -- Settle the latest attempt first: a later throttle notice must never
        -- PushFront a packet whose peer-owned response has been cancelled.
        if lastSent and lastSent.packet.metadata.requester==requester then
            if not lastSent.requeued then
                ObserveDropped(lastSent.packet,{outcome="dropped",reason=reason,
                    attempts=lastSent.packet.metadata.attempts,queue=T.Snapshot().outbound})
            end
            local scope=RequestScope(lastSent.packet.metadata)
            lastSent=nil;lastAttempt=-math.huge
            if not requestIdCounts[scope] then cancelledRequests[scope]=nil end
        end
        local removed=0
        local function Filter(queue,head,tail)
            local keep={}
            for index=head,tail do
                local packet=queue[index]
                if packet.metadata.requester==requester then
                    TrackRemove(packet);removed=removed+1
                    ObserveDropped(packet,{outcome="dropped",reason=reason,
                        attempts=packet.metadata.attempts,queue=T.Snapshot().outbound})
                else keep[#keep+1]=packet end
            end
            return keep,1,#keep
        end
        bulk,bulkHead,bulkTail=Filter(bulk,bulkHead,bulkTail)
        control,controlHead,controlTail=Filter(control,controlHead,controlTail)
        preparedCleanupIndex=controlHead
        stats.peerPacketsCancelled=(stats.peerPacketsCancelled or 0)+removed
        return removed>0
    end

    function T.CancelRequest(requestId, requester)
        requestId = tostring(requestId or "")
        if requestId == "" then return false end
        local requestScope = RequestScope({requestId=requestId,
            requester=requester})
        local attemptedScope = lastSent and lastSent.packet
            and RequestScope(lastSent.packet.metadata) or ""
        if not requestIdCounts[requestScope]
            and attemptedScope ~= requestScope then return false end
        cancelledRequests[requestScope] = true
        stats.requestsCancelled = (stats.requestsCancelled or 0) + 1
        return true
    end

    function T.Reset()
        for index = bulkHead, bulkTail do
            local packet = bulk[index]
            if OperationState(packet) then
                ObserveOperationTerminal(packet, "reset", {reason="reset",
                    attempts=packet.metadata.attempts,
                    queue=QueueDepth(true) + QueueDepth(false)})
            end
        end
        for index = controlHead, controlTail do
            local packet = control[index]
            if OperationState(packet) then
                ObserveOperationTerminal(packet, "reset", {reason="reset",
                    attempts=packet.metadata.attempts,
                    queue=QueueDepth(true) + QueueDepth(false)})
            end
        end
        if lastSent and not lastSent.requeued
            and OperationState(lastSent.packet) then
            ObserveOperationTerminal(lastSent.packet, "reset", {reason="reset",
                attempts=lastSent.packet.metadata.attempts,
                queue=QueueDepth(true) + QueueDepth(false)})
        end
        bulk, bulkHead, bulkTail = {}, 1, 0
        control, controlHead, controlTail = {}, 1, 0
        preparedCleanupIndex = 1
        ticker = 0
        throttlePauseUntil, throttleSlowUntil = 0, 0
        lastAttempt = -math.huge
        lastSent = nil
        consecutiveControl = 0
        identityCounts, identityContexts = {}, {}
        requestIdCounts, requestTransferCounts, cancelledRequests = {}, {}, {}
        operationOwners = {}
        outstandingTransfers, requestOutstandingTransfers, requestPackets =
            0, 0, 0
    end

    return T
end
