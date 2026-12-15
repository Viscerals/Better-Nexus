-- Nexus: ui/OrbHistory.lua
-- Presentation projection for the Orb run log. Pure: no frames, no WoW API,
-- no gameplay calls and no Orb runtime calls, so it loads under bare LuaJIT
-- for the offline suite and can be asserted directly.
--
-- It turns one RunLog view (the runtime's own structured record) into rows,
-- details and report text. It reads recorded fields only. It never infers a
-- result, an offer, a reason or a name that the runtime did not record, and it
-- never turns a runtime outcome into "success": every label below maps one
-- recorded state or one recorded selection kind, and anything else is stated
-- as unknown.
--
-- Localization (full UI, issues #143-#148): every label here stays the exact
-- English it was, because the copied report (M.Report) keeps its English
-- bytes and other views read these tables. A code-owned label also carries
-- the stable key of its meaning (textKey, detailKey, labelKey and the *_KEYS
-- tables); the Orb window (ui/OrbPanel.lua) resolves those keys through
-- Nexus.Localization at display time. This module never calls the seam and
-- never reads a translated text back.

Nexus = Nexus or {}
local M = {}
Nexus.OrbHistory = M

-- The addon's Echo rarity mapping, the same words and colours the Wishlist
-- overlay and renderer use. Echo quality is its own scale: it is NOT mapped
-- through a WoW item-quality offset, and an unlisted value stays unknown.
M.QUALITY_NAMES = {
    [0] = "Common", [1] = "Uncommon", [2] = "Rare",
    [3] = "Epic", [4] = "Legendary",
}
M.QUALITY_KEYS = {
    [0] = "orb.value.quality_common", [1] = "orb.value.quality_uncommon",
    [2] = "orb.value.quality_rare", [3] = "orb.value.quality_epic",
    [4] = "orb.value.quality_legendary",
}
M.QUALITY_COLORS = {
    [0] = { 1, 1, 1 },
    [1] = { 0.12, 1, 0.12 },
    [2] = { 0.2, 0.6, 1 },
    [3] = { 0.72, 0.36, 0.98 },
    [4] = { 1, 0.65, 0 },
}
local UNKNOWN_COLOR = { 0.68, 0.68, 0.70 }

-- One recorded runtime state, one plain label. "Confirmed" is the only label
-- that claims a replacement happened. `status` is the same state's kind in
-- the shared status vocabulary (Readout.StatusParts, issue #163), whose word
-- is this label; it adds no state.
-- The status kind of a result names its label's meaning (one label per kind).
M.RESULT_KEYS = {
    confirmed = "orb.value.result_confirmed", awaiting = "orb.value.result_awaiting",
    choice = "orb.value.result_choice", requested = "orb.value.result_requested",
    unconfirmed = "orb.value.result_unconfirmed",
    spendUnconfirmed = "orb.value.result_spend_unconfirmed", paused = "orb.value.result_paused",
}
local RESULTS = {
    ["confirmed"] = { label = "Confirmed", confirmed = true, status = "confirmed" },
    ["selected"] = { label = "Awaiting result", pending = true, status = "awaiting" },
    ["offered"] = { label = "Waiting for choice", pending = true, status = "choice" },
    -- This is written before the adapter's spend call. It is not a send
    -- receipt, even when a later offer eventually appears.
    ["requested"] = { label = "Request prepared", pending = true, status = "requested" },
    ["submitted"] = { label = "Unconfirmed", pending = true, status = "unconfirmed" },
    -- The runtime also writes this state after a HOST_FALSE spend refusal,
    -- which can follow a host call. RunLog does not retain boundaryStatus;
    -- the generic presentation cannot assert that nothing was sent.
    ["not sent"] = { label = "Spend not confirmed", unresolved = true,
        status = "spendUnconfirmed" },
    ["unknown"] = { label = "Unconfirmed", unresolved = true, status = "unconfirmed" },
    ["paused"] = { label = "Paused", pending = true, status = "paused" },
}
M.RESULTS = RESULTS

local FALLBACK_DETAIL =
    "Not a missing exact Wishlist target; chosen under the approved fallback "
    .. "rule. It may be replaced again only after the normal safety checks."

-- One recorded selection kind, one plain reason. "Manual choice" is only ever
-- produced from a recorded manual selection, so it cannot appear for a policy
-- decision.
local REASONS = {
    ["TARGET"] = { label = "Missing Wishlist target", textKey = "orb.value.reason_missing_target" },
    ["RECYCLE"] = { label = "Reusable fallback", detail = FALLBACK_DETAIL,
        textKey = "orb.value.reason_fallback", detailKey = "orb.tooltip.reason_fallback_detail" },
    ["FALLBACK"] = { label = "Reusable fallback", detail = FALLBACK_DETAIL,
        textKey = "orb.value.reason_fallback", detailKey = "orb.tooltip.reason_fallback_detail" },
    ["MANUAL"] = { label = "Manual choice", textKey = "orb.value.reason_manual" },
}
M.REASONS = REASONS

-- The run states the header shows as one sentence. The technical report keeps
-- the raw state and the runtime's own reason string.
local RUN_STATES = {
    IDLE = "Not started", READY = "Preparing next replacement",
    WAIT_WORLD = "Waiting for the game after loading",
    WAIT_OFFER = "Waiting for the Orb offer",
    WAIT_RESULT = "Waiting for result confirmation",
    PAUSED = "Paused", STOPPED = "Stopped",
    COMPLETE = "Targets complete", ROLLED_COMPLETE = "Rolled targets complete",
    LIMIT = "Maximum reached", OUT_OF_ORBS = "No Orbs remain",
    NO_SOURCES = "No safe surplus copies remain",
    RECOVERY = "Previous result is unresolved",
    FINISHED = "Finished - Orb limit reached",
}
M.RUN_STATES = RUN_STATES
-- The meaning of each RUN_STATES label (the header's state sentence).
M.RUN_STATE_KEYS = {
    IDLE = "orb.status.history_state_idle", READY = "orb.status.history_state_ready",
    WAIT_WORLD = "orb.status.history_state_wait_world",
    WAIT_OFFER = "orb.status.history_state_wait_offer",
    WAIT_RESULT = "orb.status.history_state_wait_result",
    PAUSED = "orb.status.history_state_paused", STOPPED = "orb.status.history_state_stopped",
    COMPLETE = "orb.status.history_state_complete",
    ROLLED_COMPLETE = "orb.status.history_state_rolled_complete",
    LIMIT = "orb.status.history_state_limit", OUT_OF_ORBS = "orb.status.history_state_out_of_orbs",
    NO_SOURCES = "orb.status.history_state_no_sources",
    RECOVERY = "orb.status.history_state_recovery",
    FINISHED = "orb.status.history_state_finished",
}

M.SESSION_NOTE = "History clears on reload or logout."
-- For an unresolved action restored after a reload: its saved record is kept,
-- but the steps that led to it were in the cleared session history.
M.RELOAD_CLEARED_NOTE = "History clears on reload or logout; steps before the reload are not listed."

-- Recorded values bounded for rows, headers and reports, in bytes of the
-- displayed text. Tooltips and details get the complete value instead.
local NAME_BYTES, REASON_BYTES, WISHLIST_BYTES = 60, 40, 48

-- The byte after the character that starts at byte i. A lead byte owns only
-- the continuation bytes that follow it, so malformed text still advances and
-- a well-formed multi-byte letter is never split.
local function nextChar(text, i)
    local b = text:byte(i)
    local size = b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1
    local j = i + 1
    while j < i + size do
        local c = text:byte(j)
        if not c or c < 128 or c > 191 then break end
        j = j + 1
    end
    return j
end

-- Display-only sanitising for a recorded label. Control characters become
-- spaces, and a pipe is doubled because a FontString interprets pipe
-- sequences. Without a limit the whole value is kept. A limit is a byte budget
-- for the displayed text: a longer value is cut on a character boundary and
-- ends in "...", so it says that it was shortened. Pipes are doubled after the
-- cut, so a cut never falls inside a multi-byte letter or an escaped "||".
-- Returns the text and whether it was shortened. The value itself is never
-- rewritten, only its projection.
local function display(value, limit)
    local text = (tostring(value or ""):gsub("%c", " "))
    local shortened = false
    limit = tonumber(limit)
    if limit then
        limit = math.max(4, math.floor(limit))
        local _, pipes = text:gsub("|", "")
        if #text + pipes > limit then
            local i, size, keep = 1, 0, 0
            while i <= #text do
                local j = nextChar(text, i)
                local width = text:sub(i, j - 1) == "|" and 2 or j - i
                if size + width > limit - 3 then break end
                size, keep, i = size + width, j - 1, j
            end
            text, shortened = text:sub(1, keep) .. "...", true
        end
    end
    return (text:gsub("|", "||")), shortened
end
M.Display = display

-- A cell shows what fits and says that it was shortened; the caller keeps the
-- whole value for the tooltip and the details. The limit counts characters and
-- a cut never splits one. Nothing is escaped here: a caller doubles pipes after
-- the cut.
function M.Ellipsis(value, limit)
    local text = tostring(value or "")
    limit = math.max(4, math.floor(tonumber(limit) or 32))
    local i, count, keep = 1, 0, 0
    while i <= #text do
        count = count + 1
        if count > limit then return text:sub(1, keep) .. "...", true end
        i = nextChar(text, i)
        if count == limit - 3 then keep = i - 1 end
    end
    return text, false
end

function M.Rarity(quality)
    local q = tonumber(quality)
    local label = q and M.QUALITY_NAMES[q]
    if not label then
        return { label = "Unknown quality", color = UNKNOWN_COLOR,
            known = false, quality = q, labelKey = "orb.value.quality_unknown" }
    end
    return { label = label, color = M.QUALITY_COLORS[q], known = true,
        quality = q, labelKey = M.QUALITY_KEYS[q] }
end

-- A recorded key is "<spellId>:<quality>". It is the identity the runtime
-- wrote down, so parsing it is reading, not guessing.
function M.Identity(key)
    if type(key) ~= "string" then return nil end
    local id, quality = key:match("^(%d+):(%d+)$")
    if not id then return nil end
    return tonumber(id), tonumber(quality)
end

-- The name the runtime recorded for this exact key, if it recorded one. The
-- offer list carries names for the three choices; sourceName carries the
-- source's. Nothing else is searched.
local function recordedName(entry, key, spellId)
    if type(entry) ~= "table" or not key then return nil end
    if entry.sourceKey == key and entry.sourceName then
        return tostring(entry.sourceName)
    end
    for _, offer in ipairs(entry.offered or {}) do
        if offer.spellId == spellId and offer.name then
            return tostring(offer.name)
        end
    end
    return nil
end

-- One Echo cell. resolve(spellId) is an optional bounded, read-only lookup of
-- that exact id supplied by the caller; it may return a label and an icon.
-- A name that cannot be resolved stays usable: "Unknown Echo (200728)".
-- label is bounded for rows and reports, full is the complete name for
-- tooltips and details, and text is the complete name unescaped, for a caller
-- that shortens its own cell and escapes after the cut.
function M.Echo(key, entry, resolve)
    local spellId, quality = M.Identity(key)
    if not spellId then
        return { known = false, label = "Not recorded", full = "Not recorded",
            text = "Not recorded", rarity = M.Rarity(nil), recorded = false,
            textKey = "orb.value.echo_not_recorded" }
    end
    local label, icon = recordedName(entry, key, spellId), nil
    local source = label and "recorded" or nil
    if not label and type(resolve) == "function" then
        local found, foundIcon = resolve(spellId)
        if found and found ~= "" then label, source = tostring(found), "looked up" end
        icon = foundIcon
    elseif type(resolve) == "function" then
        local _, foundIcon = resolve(spellId)
        icon = foundIcon
    end
    local name = label or ("Unknown Echo (" .. spellId .. ")")
    return {
        known = true, recorded = true, spellId = spellId, key = key,
        label = display(name, NAME_BYTES), full = display(name),
        text = (name:gsub("%c", " ")),
        -- An unresolved name is the code-owned "Unknown Echo (<id>)" wording;
        -- unknownId lets a display say it in the active language. fullName is
        -- the complete escaped name without any marker a caller appends to
        -- full (Rows adds " (proposed)").
        unknownId = not label and spellId or nil, fullName = display(name),
        resolved = label ~= nil, labelSource = source or "unresolved",
        icon = icon, rarity = M.Rarity(quality),
    }
end

local function resultOf(entry)
    local state = entry and entry.state
    -- A malformed/incomplete record must not display a confirmed replacement
    -- without the same parseable identity M.Echo uses for that replacement.
    if state == "confirmed" then
        local spellId, quality = M.Identity(entry.obtained)
        if not spellId or quality == nil then
            return {label = "Unconfirmed", unresolved = true, status = "unconfirmed",
                state = state}
        end
    end
    local mapped = state and RESULTS[state]
    if mapped then
        return { label = mapped.label, confirmed = mapped.confirmed == true,
            pending = mapped.pending == true, refused = mapped.refused == true,
            unresolved = mapped.unresolved == true, state = state, status = mapped.status }
    end
    return { label = "Unconfirmed", unresolved = true, status = "unconfirmed",
        state = state and tostring(state) or "not recorded" }
end
M.Result = resultOf

-- A compact chronology of evidence within a single runtime log entry. The
-- log keeps an opening stamp and (sometimes) a confirmation stamp, but does
-- not timestamp offer/choice or record a separate successful host-call send.
-- Therefore these are ordered recorded facts, not a reconstructed wire trace
-- or invented durations. "Sent" is deliberately absent unless a future
-- runtime revision persists an explicit send receipt.
function M.Timeline(entry)
    if type(entry) ~= "table" then return {} end
    local stages = {{kind = "stored", text = "Operation recorded on this client.",
        textKey = "orb.body.timeline_stored"}}
    if entry.sourceKey then
        stages[#stages + 1] = {kind = "requested",
            text = "Orb request prepared; a send receipt is not recorded.",
            textKey = "orb.body.timeline_requested"}
    end
    if type(entry.offered) == "table" and #entry.offered > 0 then
        stages[#stages + 1] = {kind = "choice", text = "Actual Orb offer observed.",
            textKey = "orb.body.timeline_offer"}
    end
    if entry.selectedKey then
        stages[#stages + 1] = {kind = "unconfirmed",
            text = "Choice proposed; submission and result are not confirmed by this stage.",
            textKey = "orb.body.timeline_choice_proposed"}
    end
    local result = resultOf(entry)
    if result.confirmed then
        stages[#stages + 1] = {kind = "confirmed",
            text = "Replacement confirmed from the recorded result.",
            textKey = "orb.body.timeline_confirmed"}
    elseif entry.state == "not sent" then
        stages[#stages + 1] = {kind = "spendUnconfirmed",
            text = "Spend not confirmed from this record; a host call may have occurred.",
            textKey = "orb.body.timeline_spend_unconfirmed"}
    else
        stages[#stages + 1] = {kind = "unconfirmed",
            text = "Result not confirmed; the current outcome remains unconfirmed.",
            textKey = "orb.body.timeline_unconfirmed"}
    end
    return stages
end

local function reasonOf(entry)
    local kind = entry and entry.selectionKind
    local mapped = kind and REASONS[tostring(kind):upper()]
    if mapped then
        return { label = mapped.label, full = mapped.label, detail = mapped.detail,
            recorded = entry.selectionReason, textKey = mapped.textKey, detailKey = mapped.detailKey }
    end
    -- A recorded reason with no recognised kind is shown as it was recorded,
    -- never re-worded into one of the mapped labels: bounded in its cell,
    -- complete in the tooltip and the details.
    if entry and entry.selectionReason then
        return { label = display(entry.selectionReason, REASON_BYTES),
            full = display(entry.selectionReason),
            recorded = entry.selectionReason, verbatim = true }
    end
    return { label = "Reason unavailable", full = "Reason unavailable",
        textKey = "orb.value.reason_unavailable" }
end
M.Reason = reasonOf

-- One row per recorded operation on the page the caller asked the runtime for.
function M.Rows(view, resolve)
    local rows = {}
    for _, entry in ipairs(view and view.entries or {}) do
        local result = resultOf(entry)
        local replacement
        if result.confirmed then
            replacement = M.Echo(entry.obtained, entry, resolve)
            replacement.confirmed = true
        elseif entry.selectedKey then
            -- A selected choice is not a received result. It is labelled
            -- proposed until the runtime records a confirmation.
            replacement = M.Echo(entry.selectedKey, entry, resolve)
            replacement.proposed = true
            replacement.label = replacement.label .. " (proposed)"
            replacement.full = replacement.full .. " (proposed)"
        else
            local label = result.refused and "No replacement" or "Not recorded"
            replacement = { known = false, recorded = false,
                label = label, full = label, text = label,
                rarity = M.Rarity(nil),
                textKey = result.refused and "orb.value.echo_no_replacement" or "orb.value.echo_not_recorded" }
        end
        rows[#rows + 1] = {
            ordinal = entry.ordinal, serial = entry.serial,
            source = M.Echo(entry.sourceKey, entry, resolve),
            replacement = replacement,
            reason = reasonOf(entry),
            result = result,
            entry = entry,
        }
    end
    return rows
end

-- The offers exactly as they were recorded. A missing offer list says so; it
-- is never reconstructed from current ownership or from the board.
function M.Offers(entry, resolve)
    if type(entry) ~= "table" or type(entry.offered) ~= "table"
        or #entry.offered == 0 then
        return nil
    end
    local offers = {}
    local confirmed = resultOf(entry).confirmed
    for index, offer in ipairs(entry.offered) do
        local key = tostring(offer.spellId) .. ":" .. tostring(offer.quality)
        local echo = M.Echo(key, entry, resolve)
        echo.index = index
        echo.selected = entry.selectedKey == key
        echo.confirmed = confirmed and entry.obtained == key
        offers[#offers + 1] = echo
    end
    return offers
end

-- Everything recorded about one operation, for the details area. Nothing here
-- is computed from the present: no durations from a single timestamp, no
-- current ownership, no prediction.
function M.Details(entry, resolve, runStartedAt)
    if type(entry) ~= "table" then return nil end
    local result = resultOf(entry)
    local reason = reasonOf(entry)
    local details = {
        ordinal = entry.ordinal, serial = entry.serial,
        result = result, reason = reason,
        offers = M.Offers(entry, resolve),
        offersNote = (not entry.offered or #entry.offered == 0)
            and "Offer not recorded" or nil,
        source = M.Echo(entry.sourceKey, entry, resolve),
        -- sourceCopies is the eligible surplus the policy saw at selection.
        -- It is NOT a count of copies sacrificed, and is not labelled as one.
        eligibleSurplus = entry.sourceCopies,
        recycled = entry.recycle == true,
        note = entry.reason and display(entry.reason) or nil,
        technical = {
            state = entry.state, sourceKey = entry.sourceKey,
            sourceQuality = entry.sourceQuality,
            selectedKey = entry.selectedKey, selectionKind = entry.selectionKind,
            selectionReason = entry.selectionReason,
            obtained = entry.obtained, recordedAt = entry.at,
            confirmedAt = entry.confirmedAt, reason = entry.reason,
        },
        timeline = M.Timeline(entry),
    }
    if result.confirmed then
        details.consumed = details.source
        details.received = M.Echo(entry.obtained, entry, resolve)
    elseif entry.selectedKey then
        details.proposedSource = details.source
        details.proposedReplacement = M.Echo(entry.selectedKey, entry, resolve)
    end
    -- A relative time only when both ends were recorded; one timestamp alone
    -- is never turned into a duration.
    local at, start = tonumber(entry.at), tonumber(runStartedAt)
    if at and start and at >= start then
        details.sinceStart = at - start
    end
    if tonumber(entry.confirmedAt) and at and tonumber(entry.confirmedAt) >= at then
        details.toConfirm = tonumber(entry.confirmedAt) - at
    end
    return details
end

function M.Header(view)
    if not view or not view.runId then
        return { empty = true, title = "Orb history",
            status = "No run is listed here for this session. A run started with Start is not recorded on this page.",
            sessionNote = M.SESSION_NOTE }
    end
    local spent, limit = tonumber(view.spent) or 0, tonumber(view.limit) or 0
    local reserved = tonumber(view.reserved) or 0
    -- The live run's usage is read as it is now (RunLog), while its state is
    -- the one recorded at its last event. When the run has moved on since
    -- (Pause records no event), both are said, each for what it is.
    local recorded = RUN_STATES[view.state] or tostring(view.state or "unknown")
    local status = recorded
    if view.liveState ~= nil and view.liveState ~= view.state then
        status = "Now: " .. (RUN_STATES[view.liveState] or tostring(view.liveState))
            .. " (last recorded: " .. recorded .. ")"
    end
    return {
        title = "Orb history",
        which = view.which,
        runLabel = "Run " .. tostring(view.runId),
        wishlist = display(view.wishlist or "none", WISHLIST_BYTES),
        wishlistFull = display(view.wishlist or "none"),
        status = status,
        recordedStatus = recorded,
        usage = "Orbs used: " .. spent .. " / " .. limit .. " approved"
            .. ((tonumber(view.uncertain) or 0)>0 and ("; unknown spend exposure: "..view.uncertain) or "")
            .. ((tonumber(view.unconfirmedResults) or 0)>0 and ("; unconfirmed outcomes: "..view.unconfirmedResults) or ""),
        increased = view.increased == true,
        -- reserved counts the Orbs this run requested whose spend is not
        -- confirmed yet, the report's "pending (requested, not confirmed)".
        -- It is not a count of operations and is not called one; that the
        -- run is unsettled is a separate statement. Observed use, unknown
        -- spend exposure and unconfirmed outcomes keep their own fields.
        pending = reserved > 0 and
            ("Pending (requested, not confirmed): " .. reserved .. " Orb" .. (reserved == 1 and "" or "s")
                .. "; the run has an unresolved operation and is not settled.") or nil,
        truncated = view.truncated == true and
            "The history reached its bound; later operations are not listed."
            or nil,
        total = view.total or 0,
        hasPrevious = view.hasPrevious == true,
        hasCurrent = view.hasCurrent == true,
        sessionNote = M.SESSION_NOTE,
    }
end

function M.PageLabel(total, page, rows, truncated)
    total = tonumber(total) or 0
    rows = math.max(1, tonumber(rows) or 1)
    local bounded = truncated and " (recording stopped at this bound)" or ""
    if total == 0 then return "No operations recorded" .. bounded end
    local first = (math.max(1, tonumber(page) or 1) - 1) * rows + 1
    local last = math.min(total, first + rows - 1)
    return "Operations " .. first .. "-" .. last .. " of " .. total .. bounded
end

function M.Pages(total, rows)
    return math.max(1, math.ceil((tonumber(total) or 0)
        / math.max(1, tonumber(rows) or 1)))
end

local function line(out, text) out[#out + 1] = text end

-- The report the player copies. Readable by default; technical adds the
-- identities and recorded state fields an error report needs. Both formats
-- describe the SAME recorded operations, and neither drops an operation.
function M.Report(view, resolve, technical)
    local out = {}
    local header = M.Header(view)
    if header.empty then
        line(out, "Nexus Orb history: no run has been started in this session.")
        return table.concat(out, "\n")
    end
    line(out, "Nexus Orb history (" .. tostring(view.which or "current")
        .. " run). " .. M.SESSION_NOTE)
    line(out, "Run " .. tostring(view.runId) .. "; build "
        .. tostring(view.build or "unknown"))
    line(out, "Assigned Wishlist at start: " .. tostring(view.wishlist or "none"))
    -- The same usage words as every Orb surface: Orbs used, and pending for a
    -- requested Orb whose spend is not confirmed.
    line(out, "Approved maximum: " .. tostring(view.limit)
        .. (header.increased and " (increased during the run)" or "")
        .. "; Orbs used: " .. tostring(view.spent or 0) .. " (observed Orb decrement)"
        .. "; pending (requested, not confirmed): " .. tostring(view.reserved or 0)
        .. "; unknown spend exposure: " .. tostring(view.uncertain or 0)
        .. "; unconfirmed outcomes: " .. tostring(view.unconfirmedResults or 0))
    line(out, "Stopping state: " .. header.recordedStatus
        .. (view.reason and ("; " .. tostring(view.reason)) or ""))
    if view.liveState ~= nil and view.liveState ~= view.state then
        line(out, "Current state: " .. (RUN_STATES[view.liveState] or tostring(view.liveState)))
    end
    line(out, "Operations recorded: " .. tostring(view.total or 0))
    if header.truncated then line(out, "Note: " .. header.truncated) end
    if technical then
        line(out, "Character: " .. tostring(view.character or "unknown")
            .. "; run identity " .. tostring(view.runId)
            .. "; revision " .. tostring(view.revision))
    end
    line(out, "")
    for _, row in ipairs(M.Rows(view, resolve)) do
        local entry = row.entry
        local text = tostring(row.ordinal) .. ". " .. row.source.label
            .. " (" .. row.source.rarity.label .. ")"
        if row.replacement.confirmed then
            text = text .. " -> " .. row.replacement.label
                .. " (" .. row.replacement.rarity.label .. ")"
        elseif row.replacement.proposed then
            text = text .. " -> " .. row.replacement.label
                .. " (" .. row.replacement.rarity.label .. ")"
        else
            text = text .. " -> " .. row.replacement.label
        end
        text = text .. ". " .. row.reason.label .. ". " .. row.result.label .. "."
        line(out, text)
        if entry.reason then line(out, "    " .. tostring(entry.reason)) end
        if technical then
            local offers = {}
            for _, offer in ipairs(entry.offered or {}) do
                offers[#offers + 1] = tostring(offer.spellId) .. ":"
                    .. tostring(offer.quality)
                    .. (offer.name and (" " .. tostring(offer.name)) or "")
            end
            line(out, "    serial=" .. tostring(entry.serial)
                .. " state=" .. tostring(entry.state)
                .. " source=" .. tostring(entry.sourceKey)
                .. " eligible surplus=" .. tostring(entry.sourceCopies)
                .. " recycle=" .. tostring(entry.recycle == true))
            line(out, "    offered=" .. (#offers > 0 and table.concat(offers, ", ")
                or "not recorded")
                .. "; selected=" .. tostring(entry.selectedKey)
                .. " (" .. tostring(entry.selectionKind) .. "/"
                .. tostring(entry.selectionReason) .. ")"
                .. "; obtained=" .. tostring(entry.obtained))
            line(out, "    recordedAt=" .. tostring(entry.at)
                .. " confirmedAt=" .. tostring(entry.confirmedAt))
        end
    end
    return table.concat(out, "\n")
end

return M
