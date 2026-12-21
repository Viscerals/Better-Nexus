-- Opt-in, session-only peer convergence trace. This owner stores only bounded
-- sanitized outcomes; it never retains wire text, payloads, Echo lists, or
-- SavedVariables state and performs no polling while disabled.

Nexus = Nexus or {}
local Identity = assert(Nexus.Identity,
    "Nexus Identity must load before PeerDebug")
local PeerDebug = {}
Nexus.PeerDebug = PeerDebug

local MAX_EVENTS = 160
local MAX_AGE = 900
local MAX_TEXT = 96
local MAX_EVENT_REPORT = 220
local events, first, count = {}, 1, 0
local enabled, startedAt, stoppedAt, intendedPeer = false, 0, 0, nil
local intendedRequester, intendedNativeRequester
local dropped, expired, revisionSource = 0, 0, nil
local counters = {}
local selectedBuildId

local ALLOWED_FIELDS = {
    id=true,class=true,echoes=true,outcome=true,reason=true,chunks=true,
    bytes=true,queue=true,revision=true,scope=true,page=true,rows=true,
    peer=true,category=true,builds=true,dps=true,quiet=true,sent=true,
    received=true,duplicate=true,tombstone=true,
    operation=true,attempts=true,
}
-- Correlation comes only from existing scalar request/transfer envelopes.
-- Keep wire-sized IDs exact; reject oversized or non-scalar values rather
-- than truncating two distinct IDs into the same apparent request.
local CORRELATION_TEXT = {requestId=96,requester=96,transferId=160}

-- Owner-boundary evidence has no player or build identifiers. Keep these
-- fields typed even if a caller supplies unexpected values.
local OWNER_BOOLEANS = {
    rawSenderQualified=true,localRealmAvailable=true,directOwner=true,claimMatches=true,
    storedOwnerConflict=true,existingVerified=true,
}
local OWNER_SOURCES = {none=true,bundled=true,overlay=true,other=true}

local function Now()
    local ok, value = pcall(function()
        return (GetTime and GetTime()) or 0
    end)
    value = ok and tonumber(value) or 0
    return value and value == value and value < math.huge
        and value > -math.huge and value or 0
end

local function CleanText(value, limit)
    return Identity.SanitizeText(value, limit or MAX_TEXT)
end

local function CleanPeer(value)
    return Identity.DisplayPlayer(value)
end

local function CorrelationText(key, value)
    return type(value) == "string" and value ~= ""
        and #value <= CORRELATION_TEXT[key]
        and CleanText(value, #value) == value
        and (key ~= "requester" or Identity.ValidPlayer(value))
end

local function SetRequesterFilter(value)
    intendedRequester = Identity.PlayerKey(value, true)
    -- A short selection may match this exact native realm, pinned once at
    -- selection. Never strip a supplied requester's realm or alias realms.
    local native
    if intendedRequester and not value:find("-", 1, true) then
        local ok, sender = pcall(Identity.NativeChannelSender, value)
        if ok then native = sender end
    end
    intendedNativeRequester = native and Identity.PlayerKey(native, true) or nil
end

local function RequestCorrelation(fields)
    if not CorrelationText("requestId", fields.requestId)
        or not CorrelationText("requester", fields.requester) then return false end
    -- Wire IDs obey the existing identifier grammar. Generated legacy scopes
    -- instead bind the exact valid requester and an integer clock suffix.
    if not fields.requestId:match("^[%w%._:@%+%-]+$") then
        local prefix = "legacy-" .. fields.requester .. "-"
        if fields.requestId:sub(1, #prefix) ~= prefix
            or not fields.requestId:sub(#prefix + 1):match("^%d+$") then return false end
    end
    return true
end

local function RequesterMatches(value)
    local key = Identity.PlayerKey(value, true)
    return key ~= nil and (key == intendedRequester or key == intendedNativeRequester)
end

local function ResetEvents()
    events, first, count, dropped, expired, counters = {}, 1, 0, 0, 0, {}
    selectedBuildId = nil
end

local function Append(event)
    local position
    if count < MAX_EVENTS then
        position = ((first + count - 1) % MAX_EVENTS) + 1
        count = count + 1
    else
        position = first
        first = (first % MAX_EVENTS) + 1
        dropped = dropped + 1
    end
    events[position] = event
end

local function CheckAge()
    local current = Now()
    if startedAt > 0 and current - startedAt > MAX_AGE
        and (enabled or count > 0 or selectedBuildId ~= nil) then
        events, first, count, dropped, counters = {}, 1, 0, 0, {}
        selectedBuildId = nil
        enabled, stoppedAt, expired = false, current, expired + 1
        return false
    end
    return enabled
end

local function SafeCall(target, name, default, ...)
    local callback = type(target) == "table" and target[name]
    if type(callback) ~= "function" then return default end
    local ok, value = pcall(callback, ...)
    return ok and value ~= nil and value or default
end

function PeerDebug.IsEnabled()
    return CheckAge()
end

function PeerDebug.SetPeer(value)
    intendedPeer = CleanPeer(value)
    SetRequesterFilter(value)
    return intendedPeer
end

function PeerDebug.Start(peer)
    local cleaned = CleanPeer(peer)
    if peer ~= nil and peer ~= "" and not cleaned then
        return false
    end
    ResetEvents()
    intendedPeer = cleaned
    SetRequesterFilter(peer)
    startedAt, stoppedAt, enabled = Now(), 0, true
    PeerDebug.Record("session_start", {
        peer=intendedPeer or "any",outcome="active",
    })
    return true
end

function PeerDebug.Stop()
    if not CheckAge() then return false end
    PeerDebug.Record("session_stop", {outcome="stopped"})
    enabled, stoppedAt = false, Now()
    return true
end

function PeerDebug.Clear()
    ResetEvents()
    enabled, startedAt, stoppedAt, intendedPeer = false, 0, 0, nil
    intendedRequester, intendedNativeRequester = nil, nil
    return true
end

function PeerDebug.Record(kind, fields)
    if not CheckAge() then return false end
    kind = CleanText(kind, 40)
    if kind == "" then return false end
    if intendedPeer and type(fields) == "table" then
        local correlated = kind ~= "owner_boundary" and RequestCorrelation(fields)
        local requesterMatches = correlated and RequesterMatches(fields.requester)
        if fields.peer ~= nil then
            local eventPeer = CleanPeer(fields.peer)
            if not eventPeer then return false end
            if not Identity.SamePlayer(eventPeer, intendedPeer)
                and not requesterMatches then return false end
        elseif correlated and not requesterMatches then
            -- Global observations keep their old behavior; a real request
            -- envelope must not bypass the selection merely by having no peer.
            return false
        end
    end
    local event = {at=Now(),kind=kind,fields={}}
    if type(fields) == "table" then
        for key, value in pairs(fields) do
            if kind == "owner_boundary" and OWNER_BOOLEANS[key] then
                if type(value) == "boolean" then event.fields[key] = value end
            elseif kind == "owner_boundary" and key == "sourceKind" then
                if type(value) == "string" and OWNER_SOURCES[value] then
                    event.fields[key] = value
                end
            elseif kind ~= "owner_boundary" and CORRELATION_TEXT[key] then
                if CorrelationText(key, value) then
                    event.fields[key] = value
                end
            elseif kind ~= "owner_boundary" and key == "dataKind" then
                if value == "B" or value == "D" then event.fields[key] = value end
            elseif kind ~= "owner_boundary" and key == "bucket" then
                if type(value) == "number" and value >= 1 and value <= 8
                    and value == math.floor(value) then event.fields[key] = value end
            elseif kind ~= "owner_boundary" and key == "relay" then
                if type(value) == "boolean" then event.fields[key] = value end
            elseif kind ~= "owner_boundary" and key == "senderForm" then
                if value == "bare" or value == "qualified" then
                    event.fields[key] = value
                end
            elseif kind ~= "owner_boundary" and key == "nativeOwnerContext" then
                if type(value) == "boolean" then event.fields[key] = value end
            elseif kind ~= "owner_boundary" and ALLOWED_FIELDS[key] then
                local valueType = type(value)
                if valueType == "number" then
                    if value == value and value < math.huge
                        and value > -math.huge then event.fields[key] = value end
                elseif valueType == "boolean" then
                    event.fields[key] = value
                elseif valueType == "string" then
                    if key == "peer" then
                        event.fields[key] = CleanPeer(value)
                    else
                        event.fields[key] = CleanText(value,
                            key == "id" and 56 or MAX_TEXT)
                    end
                end
            end
        end
    end
    if event.fields.id and (kind == "share_created" or not selectedBuildId) then
        selectedBuildId = event.fields.id
    end
    counters[kind] = (counters[kind] or 0) + 1
    Append(event)
    return true
end

local function SnapshotEvents()
    local out = {}
    for offset = 0, count - 1 do
        local index = ((first + offset - 1) % MAX_EVENTS) + 1
        local source = events[index]
        local copy = {at=source.at,kind=source.kind,fields={}}
        for key, value in pairs(source.fields or {}) do copy.fields[key] = value end
        out[#out + 1] = copy
    end
    return out
end

-- Detached, bounded session evidence. No records, payloads or SV references.
function PeerDebug.Events()
    CheckAge()
    return SnapshotEvents()
end

function PeerDebug.Stats()
    local counterCopy = {}
    for key, value in pairs(counters) do counterCopy[key] = value end
    return {
        enabled=PeerDebug.IsEnabled(),startedAt=startedAt,stoppedAt=stoppedAt,
        peer=intendedPeer,retained=count,dropped=dropped,expired=expired,
        selectedBuild=selectedBuildId,
        cap=MAX_EVENTS,maxAge=MAX_AGE,counters=counterCopy,
    }
end

function PeerDebug.SelectBuild(id)
    id = CleanText(id, 96)
    selectedBuildId = id ~= "" and id or nil
    return selectedBuildId
end

function PeerDebug.SelectedBuild()
    return selectedBuildId
end

function PeerDebug.ExplainBuild(id, filters)
    id = CleanText(id, 96)
    if id == "" then return "no selected build" end
    local projections = Nexus and Nexus.ViewProjections
    if not (projections and type(projections.ExplainBuild) == "function") then
        return "projection explanation unavailable"
    end
    if type(filters) ~= "table" then
        -- The filters the Library window reads now, its session choices
        -- included, so the explanation is about the list it shows; the saved
        -- ones before the Library's controller exists.
        local community = Nexus.CommunityBuilds
        filters = community and type(community.CurrentFilters) == "function"
            and community.CurrentFilters()
            or (type(NexusDB) == "table" and type(NexusDB.buildFilters) == "table"
                and NexusDB.buildFilters) or {}
    end
    local ok, result = pcall(projections.ExplainBuild, id, filters)
    if not ok then return "projection explanation failed" end
    return CleanText(result or "projection explanation unavailable", MAX_TEXT)
end

function PeerDebug.ExplainLockedEvidence(id)
    id = CleanText(id, 96)
    if id == "" then return "unavailable", "no selected build" end
    local catalog = Nexus and Nexus.BuildCatalog
    if not (catalog and type(catalog.GetSummary) == "function") then
        return "unavailable", "build summary unavailable"
    end
    local okSummary, summary = pcall(catalog.GetSummary, id)
    if not okSummary or type(summary) ~= "table" then
        return "unavailable", okSummary and "build unavailable"
            or "build summary failed"
    end

    local dps = Nexus and Nexus.DpsCapture
    if not (dps and type(dps.GetCachedLockedEvidence) == "function") then
        return "unavailable", "locked evidence cache unavailable"
    end
    local okCached, cached, cacheReason = pcall(
        dps.GetCachedLockedEvidence, summary.id or id,
        summary.fingerprint, summary.fingerprintHash)
    if not okCached or type(cached) ~= "table" then
        return "unavailable", CleanText(okCached
            and (cacheReason or "locked evidence unavailable")
            or "locked evidence lookup failed", MAX_TEXT)
    end

    local resolver = Nexus and Nexus.CandidateEvidence
    if not (resolver and type(resolver.ResolveLocked) == "function") then
        return "unavailable", "locked Echo resolver unavailable"
    end
    local ordinary = cached.ordinaryEchoes
        or (type(cached.dummy) == "table" and cached.dummy.echoes)
        or (type(cached.lk) == "table" and cached.lk.echoes)
    local okResolve, result = pcall(resolver.ResolveLocked, {
        buildId=summary.id or id,fingerprint=summary.fingerprint,
        ordinaryEchoes=ordinary,dummyRecord=cached.dummy,lkRecord=cached.lk,
    })
    if not okResolve or type(result) ~= "table" then
        return "unavailable", "locked Echo resolution failed"
    end
    return CleanText(result.status or "unavailable", 24),
        CleanText(result.reason or "", MAX_TEXT)
end

local function FormatFields(fields)
    local keys = {}
    for key in pairs(fields or {}) do keys[#keys + 1] = key end
    if not (fields.requestId or fields.requester or fields.transferId) then
        -- Keep the established descriptive report/paging behavior unchanged
        -- for events without a correlation envelope.
        table.sort(keys)
        local out, used = {}, 0
        for _, key in ipairs(keys) do
            local part = key .. "=" .. CleanText(fields[key], MAX_TEXT)
            local separator = #out > 0 and 1 or 0
            if used + separator + #part > MAX_EVENT_REPORT then
                local remaining = MAX_EVENT_REPORT - used - separator
                if remaining >= 4 then out[#out + 1] = part:sub(1, remaining - 3) .. "..." end
                break
            end
            out[#out + 1] = part
            used = used + separator + #part
        end
        return table.concat(out, " ")
    end
    local priority = {requestId=1,outcome=2,requester=3,dataKind=4,bucket=5,transferId=6}
    table.sort(keys, function(left, right)
        local l, r = priority[left] or 7, priority[right] or 7
        return l == r and left < right or l < r
    end)
    local out, used, omitted, omittedFields = {}, 0, {}, 0
    -- Reserve enough room to name all three omitted correlation fields and
    -- count omitted descriptive fields. Never print a partial ID as proof.
    local budget = MAX_EVENT_REPORT - 56
    for _, key in ipairs(keys) do
        local part = key .. "=" .. CleanText(fields[key],
            CORRELATION_TEXT[key] or MAX_TEXT)
        local separator = #out > 0 and 1 or 0
        if used + separator + #part <= budget then
            out[#out + 1] = part
            used = used + separator + #part
        elseif CORRELATION_TEXT[key] then
            omitted[#omitted + 1] = key
        else
            omittedFields = omittedFields + 1
        end
    end
    if #omitted > 0 then out[#out + 1] = "omitted=" .. table.concat(omitted, ",") end
    if omittedFields > 0 then out[#out + 1] = "fields_omitted=" .. omittedFields end
    return table.concat(out, " ")
end

function PeerDebug.Report()
    local runtimeBuild = CleanText(
        SafeCall(Nexus, "RuntimeBuildLabel", "source"), 48)
    if not PeerDebug.IsEnabled() and startedAt == 0 then
        return table.concat({
            "NEXUS PEER TEST REPORT",
            "status=disabled (zero collection work)",
            string.format("version=%s build=%s",
                CleanText(Nexus.VERSION or "?", 40), runtimeBuild),
            "Use Start on this tab to begin a bounded session.",
        }, "\n")
    end

    local sync = Nexus.Sync
    local work = SafeCall(sync, "WorkState", {})
    local transport = type(work) == "table" and work or {}
    local syncStats = SafeCall(sync, "Stats", {})
    local buildCache = SafeCall(Nexus.BuildHashCache, "Stats", {})
    local dpsCache = SafeCall(Nexus.DpsCapture, "HashCacheStats", {})
    local dpsRejects = SafeCall(Nexus.DpsCapture, "RejectionStats", {})
    local dpsOutbound = SafeCall(Nexus.DpsCapture, "OutboundStats", {})
    local leaderboard = SafeCall(Nexus.Leaderboard, "VirtualStats", nil)
    local revisions = Nexus.Revisions
    local buildRevision = SafeCall(revisions, "Get", 0,
        revisions and revisions.BUILD_LIBRARY_CHANGED)
    local dpsRevision = SafeCall(revisions, "Get", 0,
        revisions and revisions.DPS_CHANGED)
    local protocol = SafeCall(Nexus.DpsCapture, "ProtocolVersion", "unknown")
    local rows = SnapshotEvents()
    -- Passive scalar reads only. ManualPreparationStatus and
    -- BuildHashCache.Stats return detached scalars; StartupStatus carries the
    -- last observed booleans the lifecycle gate actually decided with; the
    -- manual timing table holds session-only scalars. None of them pumps,
    -- admits, invalidates, initializes or submits. Catalog.Status,
    -- Catalog.RootState and the Community view snapshot are deliberately not
    -- read: they pass the catalog read gate, which can record a rebind or
    -- invalidate a drifted root. The new lines take nothing from Sync.Stats,
    -- which writes a live field; sync_pending reuses the work snapshot this
    -- report already fetched above.
    -- A source that is missing or fails is nil here, and every field read
    -- from it is shown as "unknown", never as false, zero or none. `absent`
    -- is what a nil field means inside a source that was read successfully.
    local function Shown(source, key, limit, absent)
        if type(source) ~= "table" then return "unknown" end
        local value = source[key]
        if value == nil then return absent or "unknown" end
        if type(value) == "boolean" then return tostring(value) end
        return CleanText(value, limit or 16)
    end
    local function Availability(source)
        return type(source) == "table" and "ok" or "unavailable"
    end
    local preparation = SafeCall(Nexus.BuildCatalog, "ManualPreparationStatus", nil)
    if type(preparation) ~= "table" then preparation = nil end
    local startup = SafeCall(Nexus, "StartupStatus", nil)
    if type(startup) ~= "table" then startup = nil end
    local manual = type(Nexus.manualSyncTiming) == "table"
        and Nexus.manualSyncTiming or nil
    local hashWalk = type(buildCache) == "table" and buildCache.available == true
        and buildCache or nil
    local pendingWork = type(work) == "table" and work.pendingResponses ~= nil
        and work or nil
    -- The selected-build explanations read Catalog.GetSummary, which passes
    -- the catalog read gate: on a drifted source, a changed owner or another
    -- database that read invalidates the root or records a rebind. They run
    -- only when the passive status proves the gate has nothing to change:
    -- the serving root's own token agrees and no foreign candidate exists.
    -- Otherwise the report says specifically why they are unavailable.
    local catalogRead
    if not preparation then
        catalogRead = "catalog status unavailable"
    elseif preparation.ownerAgrees ~= true then
        catalogRead = "catalog source, owner or binding disagrees"
    elseif preparation.ready ~= true and preparation.relevant ~= true then
        catalogRead = "catalog admission or rebind in progress"
    end
    local lockedStatus, lockedReason = "unavailable", "no selected build"
    local communityExplanation = "no selected build"
    if selectedBuildId and catalogRead then
        lockedReason = "not read: " .. catalogRead
        communityExplanation = "unavailable, not read: " .. catalogRead
    elseif selectedBuildId then
        lockedStatus, lockedReason =
            PeerDebug.ExplainLockedEvidence(selectedBuildId)
        communityExplanation = PeerDebug.ExplainBuild(selectedBuildId)
    end
    local out = {
        "NEXUS PEER TEST REPORT",
        string.format("status=%s age=%.1fs retained=%d/%d dropped=%d expired=%d peer=%s",
            enabled and "active" or "stopped", math.max(0, Now() - startedAt),
            count, MAX_EVENTS, dropped, expired, intendedPeer or "any"),
        string.format("event_scope=observation peer_filter=%s peer_events=%s correlated_events=peer_or_exact_requester global_events=included routing=unchanged",
            intendedPeer or "any", intendedPeer and "filtered" or "all"),
        "counter_scope=addon_session event_history=peer_test_session",
        string.format("version=%s build=%s protocol=%s channel=%s index=%s connected=%s receiving=%s quiet_in=%.1fs",
            CleanText(Nexus.VERSION or "?", 40),
            runtimeBuild,
            CleanText(protocol, 12),
            CleanText(SafeCall(sync, "ChannelName", "unavailable"), 40),
            CleanText(SafeCall(sync, "ChannelIndex", "unavailable"), 12),
            tostring(SafeCall(sync, "IsConnected", false)),
            tostring(SafeCall(sync, "IsReceiving", false)),
            tonumber(SafeCall(sync, "ReceiveTimeLeft", 0)) or 0),
        string.format("queue=%s sent=%s received=%s build_rows_cached=%s dps_rows_hash_eligible=%s",
            CleanText(type(transport) == "table" and transport.outbound or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.sent or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.received or 0, 16),
            buildCache.initialized and CleanText(buildCache.buildRows or 0, 16)
                or "unknown",
            dpsCache.initialized and CleanText(dpsCache.rows or 0, 16)
                or "unknown"),
        string.format("sync_request id=%s useful=%s new=%s updated=%s share=%s duplicate=%s rejected=%s baseline=%s unrelated=%s",
            CleanText(type(syncStats) == "table" and syncStats.requestId or "none", 64),
            tostring(type(syncStats) == "table" and syncStats.useful == true),
            CleanText(type(syncStats) == "table" and syncStats.requestNew or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestUpdated or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestShares or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestDuplicates or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestRejected or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestBaseline or 0, 16),
            CleanText(type(syncStats) == "table" and syncStats.requestUnrelated or 0, 16)),
        string.format("sync_terminal reason=%s queue=%s last_reason=%s",
            CleanText(type(syncStats) == "table" and syncStats.terminalReason or "none", 32),
            CleanText(type(syncStats) == "table" and syncStats.queueOutcome or "none", 24),
            CleanText(type(syncStats) == "table" and syncStats.requestLastReason or "none", 32)),
        string.format("dps_sync requested=%s offered=%s direct_ok=%s relay_ok=%s rejected=%s",
            CleanText(type(syncStats) == "table"
                and syncStats.dpsRequestsReceived or 0, 16),
            CleanText(type(syncStats) == "table"
                and syncStats.dpsRelayOffered or 0, 16),
            CleanText(type(syncStats) == "table"
                and syncStats.dpsDirectAccepted or 0, 16),
            CleanText(type(syncStats) == "table"
                and syncStats.dpsRelayAccepted or 0, 16),
            CleanText(type(syncStats) == "table"
                and ((tonumber(syncStats.dpsDirectRejected) or 0)
                    + (tonumber(syncStats.dpsRelayRejected) or 0)) or 0, 16)),
        string.format("dps_reject duration=%s owner_sender=%s relay_auth=%s schema=%s stale=%s duplicate=%s category=%s integrity=%s outside_request=%s",
            CleanText(dpsRejects.duration or 0, 16),
            CleanText(dpsRejects.owner_sender or 0, 16),
            CleanText(dpsRejects.relay_authorization or 0, 16),
            CleanText(dpsRejects.schema or 0, 16),
            CleanText(dpsRejects.stale_record or 0, 16),
            CleanText(dpsRejects.duplicate_not_better or 0, 16),
            CleanText(dpsRejects.invalid_category or 0, 16),
            CleanText(dpsRejects.integrity or 0, 16),
            CleanText(dpsRejects.outside_request or 0, 16)),
        string.format("dps_outbound considered=%s eligible=%s direct=%s relay=%s peer_current=%s outside_bucket=%s",
            CleanText(dpsOutbound.considered or 0, 16),
            CleanText(dpsOutbound.eligible or 0, 16),
            CleanText(dpsOutbound.offered_direct or 0, 16),
            CleanText(dpsOutbound.offered_relay or 0, 16),
            CleanText(dpsOutbound.peer_current or 0, 16),
            CleanText(dpsOutbound.outside_bucket or 0, 16)),
        string.format("dps_outbound_skip duration=%s score=%s owner_sender=%s relay_auth=%s schema=%s stale=%s duplicate=%s category=%s integrity=%s outside_request=%s other=%s",
            CleanText(dpsOutbound.duration or 0, 16),
            CleanText(dpsOutbound.score or 0, 16),
            CleanText(dpsOutbound.owner_sender or 0, 16),
            CleanText(dpsOutbound.relay_authorization or 0, 16),
            CleanText(dpsOutbound.schema or 0, 16),
            CleanText(dpsOutbound.stale_record or 0, 16),
            CleanText(dpsOutbound.duplicate_not_better or 0, 16),
            CleanText(dpsOutbound.invalid_category or 0, 16),
            CleanText(dpsOutbound.integrity or 0, 16),
            CleanText(dpsOutbound.outside_request or 0, 16),
            CleanText(dpsOutbound.other or 0, 16)),
        string.format("dps_outbound_deferred queue=%s wire=%s",
            CleanText(dpsOutbound.queue_deferred or 0, 16),
            CleanText(dpsOutbound.wire_deferred or 0, 16)),
        string.format("build_revision=%s dps_revision=%s build_cache=%s dps_cache=%s",
            CleanText(buildRevision, 16),CleanText(dpsRevision, 16),
            buildCache.initialized and "warm" or "cold",
            dpsCache.initialized and "warm" or "cold"),
        string.format("lifecycle_gate read=%s last_observed=%s owner=%s adapter_ready=%s catalog_ready=%s hashes_ready=%s startup=%s phase=%s sync_ready=%s",
            Availability(startup),
            Shown(startup, "syncGate", 32), Shown(startup, "syncGateOwner", 24),
            Shown(startup, "syncGateAdapterReady"),
            Shown(startup, "syncGateCatalogReady"),
            Shown(startup, "syncGateHashesReady"),
            Shown(startup, "state", 16), Shown(startup, "phase", 32),
            Shown(startup, "syncReady")),
        string.format("catalog_preparation read=%s ready=%s relevant=%s owner_agrees=%s reason=%s kind=%s phase=%s pumps=%s work=%s row=%s index=%s generation=%s binding=%s total_pumps=%s",
            Availability(preparation),
            Shown(preparation, "ready"), Shown(preparation, "relevant"),
            Shown(preparation, "ownerAgrees"),
            Shown(preparation, "reason", 40),
            Shown(preparation, "kind", 24, "none"),
            Shown(preparation, "phase", 32, "none"),
            Shown(preparation, "pumps"), Shown(preparation, "work"),
            Shown(preparation, "row"), Shown(preparation, "index"),
            Shown(preparation, "generation"), Shown(preparation, "binding"),
            Shown(preparation, "totalPumps")),
        -- Walk progress only. Hash readiness is hashes_ready in the line
        -- above: a warm cache can still hold dirty buckets.
        string.format("hash_walk read=%s phase=%s pending=%s prepared_rows=%s observed_revision=%s dirty_buckets=%s",
            Availability(hashWalk),
            Shown(hashWalk, "phase", 24), Shown(hashWalk, "pending"),
            Shown(hashWalk, "preparedRows"), Shown(hashWalk, "revision"),
            Shown(hashWalk, "dirtyBuckets", 8)),
        string.format("manual_preparation read=%s updates=%s slices=%s overshoots=%s fallback_updates=%s max_batch_ms=%s wait_reason=%s catalog_phase=%s catalog_kind=%s",
            Availability(manual),
            Shown(manual, "updates"), Shown(manual, "slices"),
            Shown(manual, "overshoots"), Shown(manual, "fallbackUpdates"),
            manual and type(manual.maxBatchMs) == "number"
                and CleanText(string.format("%.2f", manual.maxBatchMs), 16) or "unknown",
            Shown(manual, "waitReason", 40, "none"),
            Shown(manual, "catalogPhase", 32, "none"),
            Shown(manual, "catalogKind", 24, "none")),
        string.format("sync_pending read=%s responses=%s loadouts=%s shares=%s recovery=%s retained_inbound=%s",
            Availability(pendingWork),
            Shown(pendingWork, "pendingResponses"), Shown(pendingWork, "pendingLoadouts"),
            Shown(pendingWork, "pendingShares"), Shown(pendingWork, "recovery"),
            Shown(pendingWork, "deferredAdmissions")),
        string.format("dps_counts stored=%s hash_eligible=%s published_board=%s displayed_rows=%s",
            dpsCache.initialized and CleanText(
                dpsCache.storedRows or dpsCache.rows or 0, 16)
                or "unknown",
            dpsCache.initialized and CleanText(dpsCache.rows or 0, 16)
                or "unknown",
            type(leaderboard) == "table"
                and CleanText(leaderboard.publishedRows or 0, 16) or "unknown",
            type(leaderboard) == "table"
                and CleanText(leaderboard.displayedRows or 0, 16) or "unknown"),
        string.format("dps_local_ineligible duration=%s score=%s schema=%s",
            dpsCache.initialized
                and CleanText(dpsCache.durationIneligibleRows or 0, 16)
                or "unknown",
            dpsCache.initialized
                and CleanText(dpsCache.scoreIneligibleRows or 0, 16)
                or "unknown",
            dpsCache.initialized
                and CleanText(dpsCache.schemaIneligibleRows or 0, 16)
                or "unknown"),
        string.format("build_digest=%s buckets=%s state=%s dps_digest=%s buckets=%s state=%s",
            CleanText(buildCache.digest or "unknown", MAX_TEXT),
            CleanText(buildCache.buckets or "unknown", 8),
            buildCache.initialized and ((tonumber(buildCache.dirtyBuckets) or 0) > 0
                and ("dirty:" .. CleanText(buildCache.dirtyBuckets, 8)) or "current")
                or "cold",
            CleanText(dpsCache.digest or "unknown", MAX_TEXT),
            CleanText(dpsCache.buckets or "unknown", 8),
            dpsCache.initialized and ((tonumber(dpsCache.dirtyBuckets) or 0) > 0
                and ("dirty:" .. CleanText(dpsCache.dirtyBuckets, 8)) or "current")
                or "cold"),
        string.format("selected_build=%s community=%s",
            CleanText(selectedBuildId or "none", 56),
            CleanText(communityExplanation, MAX_TEXT)),
        string.format("locked_evidence=%s locked_reason=%s",
            CleanText(lockedStatus or "unavailable", 24),
            CleanText(lockedReason or "", MAX_TEXT)),
        "events (oldest first; sanitized scalar outcomes only):",
    }
    if #rows == 0 then out[#out + 1] = "  (none)" end
    for _, event in ipairs(rows) do
        out[#out + 1] = string.format("  +%.2fs %-28s %s",
            math.max(0, (tonumber(event.at) or startedAt) - startedAt),
            event.kind, FormatFields(event.fields))
    end
    return table.concat(out, "\n")
end

function PeerDebug.Init()
    local revisions = Nexus.Revisions
    if revisionSource == revisions then return true end
    revisionSource = revisions
    if revisions and type(revisions.Subscribe) == "function" then
        revisions.Subscribe(revisions.BUILD_LIBRARY_CHANGED,
            function(_, revision, detail)
                if not PeerDebug.IsEnabled() then return end
                PeerDebug.Record("build_revision", {
                    revision=revision,scope=type(detail) == "table"
                        and detail.scope or "unknown",
                    id=type(detail) == "table" and detail.id or nil,
                })
            end)
        revisions.Subscribe(revisions.DPS_CHANGED,
            function(_, revision, detail)
                if not PeerDebug.IsEnabled() then return end
                PeerDebug.Record("dps_revision", {
                    revision=revision,scope=type(detail) == "table"
                        and detail.scope or "unknown",
                    category=type(detail) == "table" and detail.category or nil,
                })
            end)
    end
    return true
end

function PeerDebug.Limits()
    return {events=MAX_EVENTS,age=MAX_AGE,text=MAX_TEXT,
        eventReport=MAX_EVENT_REPORT}
end
