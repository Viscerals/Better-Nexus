-- Nexus: core/AutomationRuntime.lua
-- Stateful automation FSM, deadlines, direct poll cadence, and trace owner.

Nexus = Nexus or {}
if type(Nexus.MainInternals) ~= "table" then Nexus.MainInternals = {} end

local AutomationRuntime = {}
Nexus.MainInternals.AutomationRuntime = AutomationRuntime

-- MASTER-RC-001 (amendment 10). Store.State() is a DURABLE_READ and returns a
-- defensive copy; writing through it would be a silent no-op. Every write to
-- per-character state goes through StoreAuthorityOwnerV1.UpdateStateV1, the
-- architecture's counted private mutation entry (lines 1907-1912). Read-only
-- uses of Store.State() are unchanged.
--
-- Declared at FILE scope on purpose: AutomationRuntime.New is a single very
-- large function already close to the Lua 5.1 200-local ceiling, and adding one
-- more local inside it exceeded the limit (measured, not guessed).
-- The constructor records the INJECTED store here. The helper lives at file
-- scope (AutomationRuntime.New is already at the Lua 5.1 200-local ceiling),
-- so it cannot close over the constructor-local `Store` directly.
local boundStore

-- Level-1 Auto prompt + live tome progress: file-scope dialog/helpers so
-- AutomationRuntime.New stays under Lua 5.1's 200-local ceiling. New assigns
-- level1Arm / enable / dismiss callbacks once; StepArm only drives them.
local level1AutoPromptEnable
local level1ProgressDismiss
local level1Arm
local LEVEL1_PROMPT_TEXT = "Your wishlist requires Echo Tome changes, but Auto is OFF. Enable Auto to configure them before you level past 1?"

local function Level1TomeProgressFind()
    local i, frame, which
    for i = 1, 4 do
        frame = _G["StaticPopup" .. i]
        if frame and frame.IsShown and frame:IsShown() then
            which = frame.which
            if which == "NEXUS_LEVEL1_AUTO_TOMES"
                or which == "NEXUS_LEVEL1_TOME_PROGRESS" then
                return frame
            end
        end
    end
    return nil
end

StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopupDialogs["NEXUS_LEVEL1_AUTO_TOMES"] = {
    text = LEVEL1_PROMPT_TEXT,
    button1 = "Yes",
    button2 = "No",
    noCancelOnReuse = 1,
    OnAccept = function(dialog)
        local a = level1Arm
        if a and (a.lastPopupMode == "progress" or a.lastPopupMode == "done"
            or a.lastPopupMode == "stalled") then
            if type(level1ProgressDismiss) == "function" then
                level1ProgressDismiss()
            end
            return false
        end
        if type(level1AutoPromptEnable) == "function" then
            return level1AutoPromptEnable(dialog) == true
        end
    end,
    OnCancel = function(_, _, reason)
        if reason == "override" then return end
        local a = level1Arm
        if a and (a.lastPopupMode == "progress" or a.lastPopupMode == "done"
            or a.lastPopupMode == "stalled") then
            if type(level1ProgressDismiss) == "function" then
                level1ProgressDismiss()
            end
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}
StaticPopupDialogs["NEXUS_LEVEL1_TOME_PROGRESS"] =
    StaticPopupDialogs["NEXUS_LEVEL1_AUTO_TOMES"]

local function Level1TomeProgressHide()
    if type(StaticPopup_Hide) == "function" then
        StaticPopup_Hide("NEXUS_LEVEL1_AUTO_TOMES")
        StaticPopup_Hide("NEXUS_LEVEL1_TOME_PROGRESS")
    end
    -- Clear last-* so a later Auto ON / level-1 return with the same
    -- done/total does not skip StaticPopup_Show on the churn guard.
    local a = level1Arm
    if a then
        a.lastPopupMode = nil
        a.lastProgressDone = nil
        a.lastProgressTotal = nil
    end
end

-- The level-1 dialog in the session's language. The dialog table above is
-- filled at load, before a language is known, so the words are resolved each
-- time the dialog is (re)written. Each helper answers the session pack's own
-- entry or nil: the English base, a refused or missing entry, an undeclared
-- key and an absent seam all answer nil, and the caller then shows its own
-- English, text and buttons together, never two languages in one dialog.
local function Level1PackText(key)
    local localization = Nexus.Localization
    if type(localization) == "table" and type(localization.Text) == "function" then
        local text, source = localization.Text(key)
        if type(text) == "string" and source == "candidate" then return text end
    end
    return nil
end

local function Level1PackFormat(key, args)
    local localization = Nexus.Localization
    if type(localization) == "table" and type(localization.Format) == "function" then
        local text, source = localization.Format(key, args)
        if type(text) == "string" and source == "candidate" then return text end
    end
    return nil
end

-- A count slot's record for a whole number >= 0, or nil.
local function Level1PackCount(value)
    local localization = Nexus.Localization
    if type(localization) == "table" and type(localization.Count) == "function" then
        local count = localization.Count(value)
        if type(count) == "table" and count.known == true then return count end
    end
    return nil
end

-- The pack's sentence and button for a progress dialog mode, or nil.
local function Level1TomeProgressPack(mode, done, total)
    local doneCount, totalCount = Level1PackCount(done), Level1PackCount(total)
    if not (doneCount and totalCount) then return nil end
    local text, button
    if mode == "done" then
        text = Level1PackFormat("automation.popup.tome_done",
            {done = doneCount, total = totalCount})
        button = text and Level1PackText("automation.button.tome_ok")
    elseif mode == "stalled" then
        text = Level1PackFormat("automation.popup.tome_stalled",
            {done = doneCount, total = totalCount})
        button = text and Level1PackText("automation.button.tome_ok")
    else
        local percentCount = Level1PackCount(
            total > 0 and math.floor((done * 100) / total + 0.5) or 100)
        text = percentCount and Level1PackFormat("automation.popup.tome_progress",
            {done = doneCount, total = totalCount, percent = percentCount})
        button = text and Level1PackText("automation.button.tome_hide")
    end
    if text and button then return text, button end
    return nil
end

local function Level1TomePromptShow()
    local a = level1Arm
    if a then
        a.lastPopupMode = "prompt"
        a.lastProgressDone = nil
        a.lastProgressTotal = nil
    end
    local info = StaticPopupDialogs["NEXUS_LEVEL1_AUTO_TOMES"]
    if info then
        local packText = Level1PackText("automation.popup.tome_prompt")
        local packYes = packText and Level1PackText("consent.button.yes")
        local packNo = packYes and Level1PackText("consent.button.no")
        if packNo then
            -- StaticPopup_Show formats info.text: a '%' of the entry is doubled.
            info.text = (packText:gsub("%%", "%%%%"))
            info.button1 = packYes
            info.button2 = packNo
        else
            info.text = LEVEL1_PROMPT_TEXT
            info.button1 = "Yes"
            info.button2 = "No"
        end
    end
    if type(StaticPopup_Show) == "function" then
        StaticPopup_Show("NEXUS_LEVEL1_AUTO_TOMES")
    end
end

-- Typed counts: done is only a confirmed target-state observation.
-- continuing is in-flight pending or still-eligible work. unresolved is
-- unknown/unreadable or an expired unconfirmed send this session. Absence from
-- DisabledLevers is not treated as enabled.
local function Level1LeverMirrorKind(Adapter, lever)
    if Adapter and Adapter.LeverMirrorKind then
        return Adapter.LeverMirrorKind(lever)
    end
    return "unknown"
end

-- Accepted toggles outlive the UI pending timeout, Wishlist changes and runs
-- within this Lua session. Reload recovery still uses the adapter's saved pending.
-- Only the accepted target's typed mirror observation releases this exclusion;
-- visitDir also records current-plan bookkeeping and cannot own that receipt.
local function Level1TomeUnconfirmedSync(Adapter)
    local a = level1Arm
    if not a then return end
    for lever, direction in pairs(a.unconfirmedDir) do
        local kind = Level1LeverMirrorKind(Adapter, lever)
        if (direction == "enable" and kind == "enabled")
            or (direction == "disable" and kind == "disabled") then
            a.unconfirmedDir[lever] = nil
        end
    end
end

local function Level1TomeProgressCounts(plan, disabledLevers, settings, pendingMap, Adapter, visitDir)
    local total, done, continuing, unresolved = 0, 0, 0, 0
    local index, lever, keepList, disableList, optOut, kind, pending, sent
    keepList = plan and plan.leverPlan and plan.leverPlan.keep
    disableList = plan and plan.leverPlan and plan.leverPlan.disable
    pendingMap = type(pendingMap) == "table" and pendingMap or {}
    visitDir = type(visitDir) == "table" and visitDir or {}
    local unconfirmed = level1Arm and level1Arm.unconfirmedDir or {}
    if type(keepList) == "table" then
        for index = 1, #keepList do
            lever = keepList[index]
            total = total + 1
            pending = pendingMap[lever] ~= nil
            kind = Level1LeverMirrorKind(Adapter, lever)
            sent = visitDir[lever] == "enable" or unconfirmed[lever] ~= nil
            if pending then
                continuing = continuing + 1
            elseif kind == "enabled" then
                done = done + 1
            elseif kind == "disabled" then
                if sent then unresolved = unresolved + 1
                else continuing = continuing + 1 end
            else
                unresolved = unresolved + 1
            end
        end
    end
    if type(disableList) == "table" then
        optOut = settings and settings.leverOptOut or {}
        for index = 1, #disableList do
            lever = disableList[index]
            if not optOut[lever]
                and (not Adapter or not Adapter.LeverHasKnownMember
                    or Adapter.LeverHasKnownMember(lever)) then
                total = total + 1
                pending = pendingMap[lever] ~= nil
                kind = Level1LeverMirrorKind(Adapter, lever)
                sent = visitDir[lever] == "disable" or unconfirmed[lever] ~= nil
                if pending then
                    continuing = continuing + 1
                elseif kind == "disabled" then
                    done = done + 1
                elseif kind == "enabled" then
                    if sent then unresolved = unresolved + 1
                    else continuing = continuing + 1 end
                else
                    unresolved = unresolved + 1
                end
            end
        end
    end
    return done, total, continuing, unresolved
end

local function Level1TomeProgressUpdate(mode, done, total)
    local a = level1Arm
    if not a or a.progressDismissed then return end
    local dialog = Level1TomeProgressFind()
    if dialog and a.lastPopupMode == mode and a.lastProgressDone == done
        and a.lastProgressTotal == total then
        return
    end
    a.lastPopupMode = mode
    a.lastProgressDone = done
    a.lastProgressTotal = total
    local text, info, buttonLabel
    if mode == "done" then
        text = string.format(
            "Echo Tomes configured (%d / %d)! You may now level up.",
            done, total)
        buttonLabel = "OK"
    elseif mode == "stalled" then
        text = string.format(
            "Echo Tomes: %d of %d confirmed. Remaining tomes are unconfirmed or unreadable — Nexus will not send another automatic change.",
            done, total)
        buttonLabel = "OK"
    else
        text = string.format(
            "Configuring Echo Tomes: %d / %d (%d%%) — Please wait before leveling up...",
            done, total,
            total > 0 and math.floor((done * 100) / total + 0.5) or 100)
        buttonLabel = "Hide"
    end
    do
        local packText, packButton = Level1TomeProgressPack(mode, done, total)
        if packText then text, buttonLabel = packText, packButton end
    end
    info = StaticPopupDialogs["NEXUS_LEVEL1_AUTO_TOMES"]
    if info then
        -- Escape '%' for StaticPopup_Show's internal text:SetFormattedText(info.text).
        -- Without doubling '%', "(16%)" throws "invalid option '%)' to 'format'".
        info.text = text:gsub("%%", "%%%%")
        info.button1 = buttonLabel
        info.button2 = nil
    end
    if not dialog and type(StaticPopup_Show) == "function" then
        dialog = StaticPopup_Show("NEXUS_LEVEL1_AUTO_TOMES")
            or Level1TomeProgressFind()
    end
    if dialog then
        dialog.numButtons = 1
        if dialog.button2 and dialog.button2.Hide then
            dialog.button2:Hide()
        end
        if dialog.text and dialog.text.SetText then
            dialog.text:SetText(text)
        end
        if dialog.button1 then
            if dialog.button1.ClearAllPoints and dialog.button1.SetPoint then
                dialog.button1:ClearAllPoints()
                dialog.button1:SetPoint("BOTTOM", dialog, "BOTTOM", 0, 16)
            end
            if dialog.button1.SetText then
                dialog.button1:SetText(buttonLabel)
            end
            if dialog.button1.Show then
                dialog.button1:Show()
            end
        end
        if type(StaticPopup_Resize) == "function" then
            StaticPopup_Resize(dialog, dialog.which or "NEXUS_LEVEL1_AUTO_TOMES")
        end
    end
end

local function Level1PromptSnapshot(Adapter)
    local a = level1Arm
    if not a then return end
    local assigned = Adapter and Adapter.AssignedWishlist and Adapter.AssignedWishlist() or nil
    a.promptBoundIdentity = type(assigned) == "table"
        and (assigned.identity or assigned.key) or nil
    a.promptBoundName = type(assigned) == "table" and assigned.name or nil
end

local function Level1PromptStillBound(Adapter, context)
    local a = context or level1Arm
    if not a then return false end
    local assigned = Adapter and Adapter.AssignedWishlist and Adapter.AssignedWishlist() or nil
    local identity = type(assigned) == "table"
        and (assigned.identity or assigned.key) or nil
    local name = type(assigned) == "table" and assigned.name or nil
    if a.promptBoundIdentity ~= identity then return false end
    if a.promptBoundName ~= name then return false end
    return true
end

local function Level1PromptReady(Adapter)
    if (UnitLevel("player") or 0) ~= 1 then return false end
    if not Adapter then return false end
    if Adapter.DiscoverySynced and not Adapter.DiscoverySynced() then return false end
    if Adapter.TomeMutationPaused and Adapter.TomeMutationPaused() then return false end
    if Adapter.OrdinaryBoardAllowed and not Adapter.OrdinaryBoardAllowed() then
        return false
    end
    return true
end

-- Refresh or hide the Level-1 prompt/progress dialog from StepArm.
local function Level1TomeProgressSync(level, plan, disabledLevers, settings,
    schedAuto, Adapter, Store)
    local a = level1Arm
    if level ~= 1 or not settings or not settings.autoDisable
        or not plan or plan.advisorOnly
        or type(plan.leverPlan) ~= "table" then
        Level1TomeProgressHide()
        return
    end
    if not a then return end
    local state = Store and Store.State and Store.State() or nil
    local pendingMap = type(state) == "table"
        and type(state.tomeTogglePending) == "table"
        and state.tomeTogglePending or nil
    local done, total, continuing, unresolved = Level1TomeProgressCounts(
        plan, disabledLevers, settings, pendingMap, Adapter, a.visitDir)
    a.promptDone = done
    a.promptTotal = total
    a.promptContinuing = continuing
    a.promptUnresolved = unresolved
    if a.promptOverwritePending and not a.promptEnableInFlight then
        local warning = Nexus.OverwriteWarning
        if not (warning and warning.IsOpen and warning.IsOpen()) then
            a.promptOverwritePending = false
        end
    end
    if not schedAuto then
        if a.lastPopupMode == "progress" or a.lastPopupMode == "done"
            or a.lastPopupMode == "stalled" then
            Level1TomeProgressHide()
        elseif continuing > 0 then
            if not a.promptedForAuto then
                a.promptedForAuto = true
                Level1PromptSnapshot(Adapter)
                Level1TomePromptShow()
            end
        elseif a.lastPopupMode == "prompt" then
            Level1TomeProgressHide()
        end
        return
    end
    if a.progressDismissed then return end
    if total <= 0 then
        Level1TomeProgressHide()
        return
    end
    if continuing > 0 then
        Level1TomeProgressUpdate("progress", done, total)
    elseif unresolved > 0 then
        Level1TomeProgressUpdate("stalled", done, total)
    elseif a.lastPopupMode == "progress" or a.lastPopupMode == "prompt"
        or a.lastPopupMode == "stalled" or Level1TomeProgressFind() then
        Level1TomeProgressUpdate("done", done, total)
    end
end

-- Run status (last save status/refusal, audit run counter) and the retired
-- flat lockDesignTargets key live in the saved root, or for a read-only saved
-- root in the Store owner's session-only table, which starts with copies of
-- the saved values. File scope for the same local-ceiling reason as above.
local RUN_SAVED_KEYS = {
    "lastSaveStatus", "lastSaveRefusal", "auditRunCounter", "lockDesignTargets",
}
local function RunRoot()
    if type(NexusDB) ~= "table" then return nil end
    local writable = Nexus.MainInternals and Nexus.MainInternals.WritableRootV1
    local root = type(writable) == "function"
        and writable(NexusDB, RUN_SAVED_KEYS) or nil
    return type(root) == "table" and root or NexusDB
end

-- `readLive` (no mutator): the owner's read-only entry for the same live row
-- (the live per-slot design protocol); it compares and invalidates nothing.
local function UpdateStoreState(mutator, readLive)
    local internals = Nexus and Nexus.MainInternals
    local owner = type(internals) == "table" and internals.StoreAuthorityOwner
    -- Honour the INJECTED Store. A stub Store must never resolve the real
    -- durable writer -- writing through the global owner would bypass
    -- dependency injection, which tests/run_wishlist_controller_parity.lua
    -- exists to catch. A stub exposes only the surface it needs (typically
    -- State/Settings); a real Store module exposes the full nine-export facade.
    -- Identity alone is not usable here: fixtures re-`dofile` core/Store.lua,
    -- which rebinds Nexus.Store and the owner while an already-initialized
    -- consumer still holds the previous module, so a real Store legitimately
    -- fails an identity check.
    local Store = boundStore
    local realStore = type(Store) == "table"
        and type(Store.Init) == "function"
        and type(Store.CurrentOwnerKey) == "function"
    if realStore and type(owner) == "table" then
        if readLive and type(owner.ReadStateV1) == "function" then
            return owner.ReadStateV1()
        end
        if type(owner.UpdateStateV1) == "function" then
            return owner.UpdateStateV1(mutator or function(row) return row end)
        end
    end
    -- No authorized owner for THIS Store. Fall back to whatever state table the
    -- injected facade exposes, which is exactly the pre-migration behaviour for
    -- such a Store.
    local injected = Store and Store.State and Store.State()
    if type(injected) ~= "table" then return nil end
    if readLive then return true, injected end
    return true, mutator(injected)
end

function AutomationRuntime.New(options)
    options = options or {}
    local Nexus = assert(options.nexus, "AutomationRuntime requires Nexus")
    local Model = assert(options.model, "AutomationRuntime requires Model")
    local Policy = assert(options.policy, "AutomationRuntime requires Policy")
    local Ratchet = assert(options.ratchet, "AutomationRuntime requires Ratchet")
    local Strategy = assert(options.strategy, "AutomationRuntime requires Strategy")
    local Store = assert(options.store, "AutomationRuntime requires Store")
    boundStore = Store
    if Nexus.RollRecorder then
        Nexus.RollRecorder.Configure({
            enabled = function() return Store.Settings().rollTrace end,
            now = options.now })
    end
    local Adapter = assert(options.adapter, "AutomationRuntime requires GameAdapter")
    local Readout = assert(options.readout, "AutomationRuntime requires Readout")
    local DefaultProfile = assert(options.defaultProfile,
        "AutomationRuntime requires DefaultProfile")
    local ViewModel = assert(options.viewModel,
        "AutomationRuntime requires MainViewModel")
    assert(options.wishlistModel,
        "AutomationRuntime requires WishlistModel")
    local RenderPanel = assert(options.renderPanel,
        "AutomationRuntime requires renderPanel")
    local RenderIdlePanel = assert(options.renderIdlePanel,
        "AutomationRuntime requires renderIdlePanel")
    local BuildProgress = assert(options.buildProgress,
        "AutomationRuntime requires buildProgress")
    local BuildPanelProgress = assert(options.buildPanelProgress,
        "AutomationRuntime requires buildPanelProgress")
    local AppendAudit = assert(options.appendAudit,
        "AutomationRuntime requires appendAudit")
    local AppendAutoLockEvent = assert(options.appendAutoLockEvent,
        "AutomationRuntime requires appendAutoLockEvent")
    local Print = assert(options.print, "AutomationRuntime requires print")
    local RecordError = assert(options.recordError,
        "AutomationRuntime requires recordError")
    local GetTime = assert(options.now, "AutomationRuntime requires clock")
    local ActiveSlotRow = function(slots) return ViewModel.ActiveSlotRow(slots) end

-- Packed cadence constants (one local): keeps AutomationRuntime.New under
-- Lua 5.1's 200-local limit while exposing poll/lever/action/autolock timing.
local cadence = {
    poll=0.2,
    fallbackRecompute=5,
    -- Strictly 1 ToggleLever attempt per beat (accepted or refused both
    -- count). Spacing is the established 0.5-second send gate. Wake slack
    -- keeps RequestStepAt slightly after the spacing gate so early polls
    -- do not burn a beat on code=spacing.
    leverInterval=0.5,
    leverBurst=1,
    leverWakeSlack=0.02,
    actionIntentBeat=0.4,
    actionConfirmTimeout=10,
    autoLockStateVersion=1,
    autoLockConfirmTimeout=10,
    autoLockMaxAdapterAttempts=2,
}
-- Packed session/scheduler flags (one local) — frees ~14 slots in New().
local sched = {
    autoEnabled=false,          -- panel/slash master switch
    quickStartChecked=false,    -- one-time quick-start guard
    pollAccum=0,
    nextStepAt=nil,
    nextAutoLockAt=nil,
    lastFullStepAt=-math.huge,
    lastStaticProbeAt=-math.huge,
    lastFallbackCheckAt=-math.huge,
    fallbackSignature=nil,
    forceStep=true,
    authorizationStepPending=false,
    staticInvalidated=true,
    staticCache=nil,
    staticProbeInProgress=false,
    catalogRevisionUnsubscribe=nil,
}
local recomputeStats = {
    polls=0, fullSteps=0, skipped=0, dirty=0,
    deadlines=0, fallbacks=0, fallbackChecks=0, fallbackRepairs=0,
    forced=0, explicit=0,
    planCompiles=0,planReuses=0,staticProbes=0,
    wishlistFingerprints=0,lockContextRebuilds=0,
    autoLockEvaluations=0,pollFailures=0,
    stepAttempts=0,stepFailures=0,stepRetries=0,stepRetryExhausted=0,
}
local fullStepTriggers = {
    forced=0, dirty=0, deadlines=0, fallbacks=0, explicit=0, other=0,
}
local PHASE_PATHS = {
    static="automation.phase.static",
    catalog="automation.phase.catalog",
    wishlist="automation.phase.wishlist",
    wishlistFingerprint="automation.phase.wishlist-fingerprint",
    plan="automation.phase.plan",
    slots="automation.phase.slots",
    owned="automation.phase.owned",
    levers="automation.phase.levers",
    board="automation.phase.board",
    boardPrepare="automation.phase.board-prepare",
    policy="automation.phase.policy",
    autoLock="automation.phase.autolock",
    preauthorize="automation.phase.preauthorize",
    overlayPrepare="automation.phase.overlay-prepare",
    overlayRender="automation.phase.overlay-render",
}
local phaseCounts = {}
for name in pairs(PHASE_PATHS) do phaseCounts[name] = 0 end
local lastStepContext = {
    trigger="none",dirtyMask=0,staticProbe=false,forceCompile=false,
    autoLockDue=false,fallbackComponent="none",staticRevisionBefore=0,
    staticRevisionAfter=0,planCompiled=false,planReused=false,
    boardPresent=false,actionAttempted=false,actionType="none",
    syncWindowClass="not-observed",outcome="not-run",retainedScalarFields=16,
}
local stepRetry = {
    pending=false,trigger="other",dirtyMask=0,fallbackComponent=nil,
    staticProbe=false,forceCompile=false,autoLockDue=false,
    runBoundaryGeneration=0,levelEvents=0,
}

local function MeasurePhase(name, callback, ...)
    phaseCounts[name] = phaseCounts[name] + 1
    local performance = Nexus and Nexus.Performance
    if performance and type(performance.Measure) == "function" then
        return performance.Measure(PHASE_PATHS[name], callback, ...)
    end
    return callback(...)
end

local function BeginPhase(name)
    phaseCounts[name] = phaseCounts[name] + 1
    local performance = Nexus and Nexus.Performance
    if performance and type(performance.Begin) == "function" then
        local ok, startedAt = pcall(performance.Begin, PHASE_PATHS[name])
        if ok then return performance, startedAt end
    end
    return nil, nil
end

local function FinishPhase(performance, name, startedAt)
    if performance and startedAt and type(performance.Finish) == "function" then
        pcall(performance.Finish, PHASE_PATHS[name], startedAt)
    end
end

local safeTokens = {
    actionTypes={
        take=true,banish=true,freeze=true,reroll=true,wait=true,reveal=true,
    },
    triggers={
        forced=true,dirty=true,deadlines=true,fallbacks=true,explicit=true,
        other=true,
    },
    fallbackComponents={
        none=true,signature=true,service=true,level=true,slots=true,
        activeSlot=true,granted=true,locked=true,discovery=true,
        tomeSafety=true,state=true,settings=true,associations=true,
        association=true,firstRun=true,catalogRevision=true,
    },
}
local function ControlledToken(value, allowed, fallback)
    value = tostring(value or fallback)
    return allowed[value] and value or fallback
end
local function MarkActionAttempt(actionType)
    lastStepContext.actionAttempted = true
    lastStepContext.actionType = safeTokens.actionTypes[actionType]
        and actionType or "other"
end

-- GameAdapter publishes allocation-free scalar generations with ConsumeDirty.
-- Cache only the defensive projections returned by the adapter; Project
-- Ebonhold I/O and normalization remain adapter-owned. A missing generation
-- contract (tests/older injected adapters) disables reuse and preserves the
-- prior call behavior.
local projectionRevisions = {
    valid=false,slots=0,activeSlot=0,granted=0,owned=0,
    locked=0,lockedLocal=0,discovery=0,levers=0,
}
local projectionCache = {
    slots={set=false},owned={set=false},
    locked={set=false},levers={set=false},
}

local function ClearProjectionCache()
    for _, row in pairs(projectionCache) do
        row.set, row.value = false, nil
    end
end

local function UpdateProjectionRevisions(slots, activeSlot, granted, owned,
    locked, lockedLocal, discovery, levers)
    local valid = type(slots) == "number"
        and type(activeSlot) == "number"
        and type(granted) == "number" and type(owned) == "number"
        and type(locked) == "number" and type(lockedLocal) == "number"
        and type(discovery) == "number" and type(levers) == "number"
    if not valid then
        if projectionRevisions.valid then ClearProjectionCache() end
        projectionRevisions.valid = false
        return
    end
    projectionRevisions.valid = true
    projectionRevisions.slots, projectionRevisions.activeSlot = slots, activeSlot
    projectionRevisions.granted, projectionRevisions.owned = granted, owned
    projectionRevisions.locked, projectionRevisions.lockedLocal = locked, lockedLocal
    projectionRevisions.discovery, projectionRevisions.levers = discovery, levers
end

local function ReadProjection(name, catalogRevision, level, callback)
    if not projectionRevisions.valid then
        if PHASE_PATHS[name] then return MeasurePhase(name, callback) end
        return callback()
    end
    local first, second
    if name == "slots" then
        first, second = projectionRevisions.slots,
            projectionRevisions.activeSlot
    elseif name == "owned" then
        first, second = projectionRevisions.granted,
            projectionRevisions.owned
    elseif name == "locked" then
        first, second = projectionRevisions.locked,
            projectionRevisions.lockedLocal
    else
        first, second = projectionRevisions.discovery,
            projectionRevisions.levers
    end
    local cached = projectionCache[name]
    -- Only Owned's dead-run ghost filter depends on level, and only at the
    -- level-one boundary. Slots, permanent locks, and lever state are level
    -- independent; ordinary progress must not invalidate their projections.
    local levelKey = name == "owned" and ((tonumber(level) or 0) <= 1 and 1 or 0)
        or 0
    if cached.set and cached.first == first and cached.second == second
        and cached.catalogRevision == catalogRevision
        and cached.levelKey == levelKey then
        return cached.value
    end
    local value
    if PHASE_PATHS[name] then value = MeasurePhase(name, callback)
    else value = callback() end
    cached.set, cached.value = true, value
    cached.first, cached.second = first, second
    cached.catalogRevision = catalogRevision
    cached.levelKey = levelKey
    return value
end

-- Packed ARM/SAVE visit + level-1 lever-send state (one local).
-- leverLastAt / cadence.lever* pace ToggleTomeEcho without waiting on mirror
-- confirmation between different levers (pending remains per-lever).
-- unconfirmedDir excludes accepted sends across run/plan bookkeeping until a
-- typed target-state observation; unlike visitDir it lasts this Lua session.
-- promptedForAuto latches the level-1 "enable Auto for tomes" StaticPopup once
-- per wishlist; cleared when Auto turns on or the wishlist fingerprint changes.
-- progressDismissed latches a manual Hide/OK on the live progress dialog for
-- the same wishlist fingerprint (does not turn Master Auto off).
local arm = {
    attempts=0,confirmed=false,pendingSince=nil,targetSlot=nil,
    boardsSinceArm=0,leverLastAt=0,
    promptedForAuto=false,promptWishlistKey=nil,
    progressDismissed=false,lastPopupMode=nil,
    lastProgressDone=nil,lastProgressTotal=nil,
    keepCursor=1,disableCursor=1,visitDir={},unconfirmedDir={},
    promptBoundIdentity=nil,promptBoundName=nil,
    promptOverwritePending=false,promptEnableInFlight=false,
    promptContinuing=nil,promptUnresolved=nil,
}
-- File-scope progress helpers read/write through this binding (not a New local).
level1Arm = arm

-- RUN state
local lastDecision = nil
local actionIntent = nil
local actionDecisionRevision = 0
local actionLifecycleStats = {
    prepared=0,submitted=0,confirmed=0,rejected=0,
    uncertain=0,expired=0,superseded=0,preauthFailed=0,
}
local lastActionLifecycle = {
    state="idle",actionType="none",reason="none",decisionRevision=0,
    mutationAttempted=false,preparedAt=0,submittedAt=0,resolvedAt=0,
}
-- AutoLock uses this same direct runtime owner, but its server reply is a
-- separate eventually-consistent locked projection. One accepted adapter
-- submission is allowed per exact identity/lifetime; a short spacing refusal
-- may be retried once without extending that lifetime.
local autoLockLifecycleStats = {
    prepared=0,submitted=0,awaitingConfirmation=0,confirmed=0,
    rejected=0,expired=0,superseded=0,spacingRetries=0,
    explicitRetries=0,postExpiryBlocked=0,
}
local lastAutoLockLifecycle = {
    state="idle",reason="none",error="none",spellId=0,replaces=0,
    lockedRevision=0,adapterAttempts=0,preparedAt=0,submittedAt=0,
    expiresAt=0,resolvedAt=0,
}
local lastAutoLockCapacity = {
    used=0,maximum=0,known=false,source="unavailable",synced=false,
}
local lastLoggedSig = nil        -- decision-log dedupe per board
local lastBoardForRerollWatch = nil
-- Test 13 bracket-fishing budget. These counters are session/run-local and
-- deliberately reset as the guaranteed spell or eligibility bracket changes.
local fillerFishState = {
    guaranteedId = nil,
    consecutive = 0,
    bracket = nil,
    bracketSpent = 0,
}
-- Test 15: per-spell count of FORCED takes this run (Policy.lua's
-- mandatory-select branch, `forced = true` -- zero legal alternatives that
-- board). Fed into Ratchet.Dominates so the save gate weighs an unavoidable
-- duplicate/wrong-quality pick far more lightly than a voluntary one.
-- Reset at the same run boundary as fillerFishState (level == 1, below).
local forcedTakesBySpell = {}
local frozeThisBoard = nil       -- board signature we already spent a freeze on
local refusedBanishSig = nil
local refusedRerollSig = nil
-- Reasons actions are held while Auto stays selected. One table, not
-- separate locals: this factory is at Lua 5.1's 200-local limit.
-- externalUntil: a short pause after the player acted on the board.
-- World fields: loading-screen transitions inside this UI session. The 3.3.5a
-- client gives PLAYER_ENTERING_WORLD no login/reload arguments; the evidence
-- used is that this Lua state saw PLAYER_LEAVING_WORLD first (a login or
-- /reload starts a new Lua state with Auto OFF). Actions are held from the
-- leave until the entry that closes it, then for worldSettle seconds and
-- until the adapter is ready. The settle is pacing only: Adapter.Ready() is
-- normally already true at a same-session entry, and each action still needs
-- its own current reads. worldPending: everything that still waited for the
-- server at the leave (a runtime intent, marked crossedWorld, and every
-- adapter latch) holds actions after the settle too, until player input, a
-- run boundary or, when a single Take was pending, its own grant -- for the
-- adapter's own Select, its exact settlement (GameAdapter
-- ConfirmAwaitingGrant). Player input ends this hold only: the adapter keeps
-- its own unresolved Select in flight whatever Auto does. An entry with no
-- observed leave is not classified and revokes Auto.
local actionHold = { externalUntil = 0, worldLeaving = false,
    worldSettleUntil = nil, worldSettle = 3, worldPending = nil,
    worldNoticePending = nil,
    -- Rolling-policy selection and the open decision's recorder link. Kept on
    -- this table: the factory has no free local slot. `set` is false until the
    -- first read; `inForce` changes only while no action intent exists.
    rolling = { set = false, inForce = nil, requested = nil, switches = 0,
        decisionId = nil, sig = nil, sessionMarked = false,
        lastPolicy = nil, lastFallback = nil },
    -- The adapter's own unresolved Select, on this table for the same
    -- reason: `seen` is the newest resolved local ordinal already handled;
    -- `requests`/`lastAt` count the read-only rechecks the adapter sent for
    -- this runtime. Memory only. Helpers: SelectPoll, SelectWait, Effective.
    select = { seen = 0, requests = 0, lastAt = nil } }

-- Packed SAVE-visit state (one local): frees ~17 slots under Lua 5.1's
-- 200-local limit on AutomationRuntime.New.
local save = {
    savedThisVisit=false,
    slotsRefreshAt=nil,
    verifySlot=nil, verifyAt=nil, seedVerify=nil, verifySnap=nil,
    verifyExpectedActive=nil, verifySummary=nil, verifyName=nil,
    observeSchedule={ 0.5, 1, 2, 4, 8, 15, 30 },
    observeIndex=1, observeReadyAt=nil,
    noChangeReportedVisit=false,
    gateAuditedVisit=false,
    auditRunId=0,
    auditRunStarted=nil,
    lastLevelSeen=nil,
    lastRunBoundaryGeneration=0,
    demotionsClearedThisSession=false,
    -- The adapter reported that this game client has no build-save action
    -- ("save_unavailable"). Set once per level-80 visit: the notice is said
    -- once and StepSave sends no further save attempt until the level leaves
    -- 80 or a run boundary resets it. Never a success: savedThisVisit, the
    -- verification fields and lastSaveStatus are not touched. Memory only.
    unavailableVisit=false,
    -- The reason of the last approved save the adapter did not send, so an
    -- audit record is written when that reason changes, not on every retry
    -- (SaveNotSent). Reset with unavailableVisit. Memory only.
    refusedReason=nil,
    unavailableStatus="Automatic saving is not available with this game client -- finished run not saved",
    unavailableNotice="Automatic saving is not available with this game client. "
        .. "This finished run was not saved and Nexus will not keep retrying; "
        .. "your Saved Builds are unchanged.",
}

local statusLine = "loading"

    local function SetStatus(value)
        if value ~= statusLine then
            statusLine = value
            if type(options.onStatus) == "function" then
                pcall(options.onStatus, value)
            end
        end
    end

    local function RequestStepAt(when)
        when = tonumber(when)
        if not when or when ~= when or when >= math.huge or when <= -math.huge then
            return false
        end
        if not sched.nextStepAt or when < sched.nextStepAt then sched.nextStepAt = when end
        return true
    end

    local function RequestAutoLockAt(when)
        when = tonumber(when)
        if not when or when ~= when or when >= math.huge
            or when <= -math.huge then return false end
        if not sched.nextAutoLockAt or when < sched.nextAutoLockAt then
            sched.nextAutoLockAt = when
        end
        return RequestStepAt(when)
    end

    local function RequestRecompute()
        sched.forceStep = true
        sched.staticInvalidated = true
        return true
    end

local function CopyCounts(src)
    local out = {}
    if type(src) == "table" then
        for fam, n in pairs(src) do
            n = tonumber(n) or 0
            if n ~= 0 then out[tostring(fam)] = n end
        end
    end
    return out
end

local function WishedCounts(counts, plan)
    local out = {}
    local wished = type(plan) == "table" and plan.wishedFamilies or nil
    if type(counts) == "table" and type(wished) == "table" then
        for fam in pairs(wished) do
            local n = tonumber(counts[fam]) or tonumber(counts[tostring(fam)]) or 0
            if n ~= 0 then out[tostring(fam)] = n end
        end
    end
    return out
end

local function EffectiveFlags()
    local flags = {}
    for k, v in pairs(DefaultProfile.defaultFlags or {}) do flags[k] = v end
    local st = Store.State()
    for k in pairs(st.flagDemotions or {}) do flags[k] = false end
    return flags
end

local function DemoteFlag(name, reason)
    UpdateStoreState(function(st)
        st.flagDemotions = st.flagDemotions or {}
        if not st.flagDemotions[name] then
            st.flagDemotions[name] = reason
            -- Log internally; this is an advisor-mode state change that players
            -- don't need to see in chat.
        end
    end)
end

------------------------------------------------------------------------
-- One FSM step (the whole loop; called from OnUpdate at poll cadence)
------------------------------------------------------------------------

local function AutoAllowed()
    if not sched.autoEnabled then return false, "manual mode" end
    -- The session pause holds the selection without changing it (issue #171).
    -- It ends no world or result hold below; those keep their own rules.
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then
        return false, "Nexus paused for this session"
    end
    if actionHold.worldLeaving then return false, "loading screen (waiting for world entry)" end
    if actionHold.worldSettleUntil then
        if GetTime() < actionHold.worldSettleUntil or not Adapter.Ready() then
            return false, "settling after world entry"
        end
        actionHold.worldSettleUntil = nil
    end
    if actionHold.worldPending then
        -- Auto off and on ends this hold, but not the adapter's own
        -- unresolved Select: the text must not promise more than that. Its
        -- exact grant and pending-flag clearance end this hold only for the Select
        -- this hold tracks (its ordinal) while a grant can still settle it:
        -- after a same-Echo overlap ("ambiguous") or a run boundary ("run")
        -- none can. Read refreshes are named only while they could settle
        -- it (its grant not visible yet, no same-Echo overlap:
        -- GameAdapter.RecheckSelect), with SelectWait's condition: SelectPoll
        -- sends none while Auto is OFF or another pause holds. Text only.
        local ownSelect, _, _, wait = nil, nil, nil, nil
        if Adapter.SelectUnresolved then ownSelect, _, _, wait = Adapter.SelectUnresolved() end
        local noGrant = wait == "ambiguous" or wait == "unread" or wait == "run"
        return false, "no confirmed result for "
            .. actionHold.worldPending.label
            .. " sent before the loading screen -- "
            .. (ownSelect and ((noGrant
                        and "a grant can no longer settle the Echo selection already sent; Auto off and on ends only this hold, not the wait for that selection"
                    or actionHold.worldPending.ordinal == ownSelect
                        and "it ends only after the exact grant of the Echo selection already sent and the client's pending Select flag clears"
                    or "the Echo selection already sent still waits for its exact grant; Auto off and on ends only this hold")
                .. ((wait == "grant" or wait == "latch")
                    and " (Nexus re-reads the granted Echoes while Auto is ON and nothing else pauses it; nothing is resent)"
                    or " (nothing is resent)"))
                or (actionHold.worldPending.rerollOrdinal
                    and "Nexus checks the same run's server reroll count and new offer; if it cannot match this request, turn Auto off and on to continue"
                    or "turn Auto off and on to continue"))
    end
    if GetTime() < actionHold.externalUntil then return false, "user acting" end
    if Adapter.RivalDetected() then return false, "Another Echo automation addon is loaded -- disable it" end
    if Adapter.AutoAcceptOn() then return false, "client auto-accept re-enabled" end
    if type(Adapter.OrdinaryBoardAllowed) == "function" then
        local allowed, why = Adapter.OrdinaryBoardAllowed()
        if not allowed then return false, why or "Orb state active or unknown" end
    end
    return true
end

-- Wishlist progress for this run: how many wished FAMILIES are owned, and
-- how many total, family-granular (same identity rule as everything else
-- -- addendum B2). Pure; malformed plan/owned degrades to 0/0.
-- This run's progress toward the wishlist's total STACK target (the
-- "79" number) -- not a family-boolean count. A family sitting at 1 of
-- 9 needed copies contributes only 1 toward the total, not a full
-- credit; "missing" lists anything not yet at its FULL target, whether
-- that's zero copies or a partial stack still short.

-- Locked-slot designs are per-WISHLIST, not one global set -- different
-- Saved Builds/wishlists want different permanent Echoes locked in, and a
-- single shared table meant switching wishlists left the previous one's
-- designs bleeding into the new one's STILL NEEDED/TO LOCK/automation
-- (reported live: designs showing "some I need and some I don't" after
-- switching wishlists).
--
-- Identity is Adapter.WishlistKey(entries) -- a content fingerprint
-- (spellId:stacks pairs, sorted), NOT wl.slot (the server's designed-slot
-- NUMBER, tried first in Dev Test 42-49). Slot number turned out to be
-- unstable across a delete+recreate: the server reuses a freed slot number
-- for the next wishlist created, so a deleted wishlist's locked-Echo design
-- bled into a brand-new, unrelated wishlist that happened to land on that
-- same now-freed number (confirmed live). Content fingerprint has no such
-- reuse hazard -- a genuinely different wishlist can't collide with one
-- unless its 79 Echoes happen to be byte-identical, which is a far more
-- benign case to share a bucket over. A wishlist with no Echoes yet (a
-- brand-new, still-empty draft) shares bucket 0.
local function LockSlotKey(wishlist, knownKey)
    if knownKey ~= nil then return knownKey end
    local echoes = type(wishlist) == "table" and (wishlist.entries or wishlist.echoes) or nil
    recomputeStats.wishlistFingerprints =
        recomputeStats.wishlistFingerprints + 1
    return (Adapter and Adapter.WishlistKey and Adapter.WishlistKey(echoes)) or 0
end

-- NexusDB is ACCOUNT-WIDE (## SavedVariables has no "PerCharacter"), same as
-- every other addon's plain SavedVariables -- a Dev Test 42-47 bucket keyed
-- ONLY by wl.slot collided across different characters on the same account
-- whenever two characters happened to have a wishlist at the same server
-- slot number (reported live: a design from "my other character" showing up
-- on a brand-new wishlist here). Store.State() is this codebase's existing,
-- realm-qualified per-character subtable (NexusDB.chars[name@realm], with
-- transient-only handling until both identity parts are ready) -- nesting the per-slot
-- buckets inside it, instead of at NexusDB's own top level, makes this
-- correctly per-character for free.
--
-- One-time, self-guarding migration: `lockDesignTargets` (Dev Test 37-41)
-- was a single flat, account-wide, ALSO cross-character table. Move
-- whatever's in it into the CURRENTLY ACTIVE wishlist's own per-character
-- bucket (the best available guess for what it was designed against -- and
-- for THIS character specifically, unlike the account-wide bucket it came
-- from) and retire the flat key once its targets are kept: the move was
-- accepted and reads back equal, or the key already holds an equal bucket,
-- and the Store reports durable (Store.StateWriteStatus) at that moment.
-- A refused or unpersisted move, a different bucket that must not be
-- overwritten, or a Store that is not durable leaves the flat key as it was
-- (it can then still be adopted later by a Wishlist that has no bucket yet).
-- The Dev Test 42-47 account-wide
-- lockDesignTargetsBySlot bucket is deliberately NOT migrated forward -- its
-- contents can't be reliably attributed to any one character, so carrying it
-- over would just reintroduce the same cross-character bleed one more time.
-- It's left in place, orphaned and never read again.
local function LockDesignTargetsFor(wishlist, knownKey)
    if type(wishlist)=="table" and wishlist.designTargets~=nil then
        return wishlist.designTargets
    end
    -- Retained designs of this rolled content differ (GameAdapter): no
    -- content-key bucket stands in for the one the player meant.
    if type(wishlist)=="table" and wishlist.designAmbiguous then return nil end
    local runRoot = RunRoot()
    local legacy = runRoot and runRoot.lockDesignTargets
    if type(legacy) == "table" then
        -- The flat table is retired only once its targets are known to be
        -- kept: the Store accepted the move and the bucket reads back equal,
        -- or the key already holds an equal bucket. A refused or unverified
        -- move, or a different bucket that must not be overwritten, leaves
        -- the flat table untouched (nothing is lost and nothing is merged).
        local function Same(a, b, depth)
            if type(a) ~= "table" or type(b) ~= "table" then return a == b end
            if (depth or 0) > 8 then return false end
            for k, v in pairs(a) do
                if not Same(v, b[k], (depth or 0) + 1) then return false end
            end
            for k in pairs(b) do
                if a[k] == nil then return false end
            end
            return true
        end
        -- Retirement also needs the Store to be durable now: while it is only
        -- keeping a transient, never-persisted row (an unusable container, an
        -- unadmitted row) or the lifecycle is still loading, an equal bucket
        -- proves nothing about the saved data. An injected facade is its own
        -- authority; a real Store that cannot say is treated as not durable.
        local function Durable()
            local Store = boundStore
            if not (type(Store) == "table" and type(Store.Init) == "function"
                and type(Store.CurrentOwnerKey) == "function") then
                return true
            end
            if type(Store.StateWriteStatus) ~= "function" then return false end
            local ok, status = pcall(Store.StateWriteStatus)
            return ok and type(status) == "table" and status.mode == "durable"
        end
        local key = LockSlotKey(wishlist, knownKey)
        local function Bucket()
            local ok, row = UpdateStoreState(nil, true)
            local map = ok and type(row) == "table"
                and row.lockDesignTargetsBySlot or nil
            if not ok or type(row) ~= "table" then return false end
            return true, type(map) == "table" and map[key] or nil
        end
        local readable, existing = Bucket()
        if readable and existing ~= nil then
            if Same(existing, legacy) and Durable() then
                runRoot.lockDesignTargets = nil
            end
        elseif readable then
            local moved = false
            local accepted = UpdateStoreState(function(state)
                moved = false -- a re-run of the mutator starts clean
                state.lockDesignTargetsBySlot = state.lockDesignTargetsBySlot or {}
                if not state.lockDesignTargetsBySlot[key] then
                    state.lockDesignTargetsBySlot[key] = legacy
                    moved = true
                end
            end)
            local _, stored = Bucket()
            if accepted and moved and Same(stored, legacy) then
                if Durable() then runRoot.lockDesignTargets = nil end
                -- A bucket was really created and verified: readers that
                -- cached this Wishlist's plan re-read it (a revision step
                -- only; no data changes).
                if Adapter and type(Adapter.NoteLockDesignTargetsMoved) == "function" then
                    Adapter.NoteLockDesignTargetsMoved()
                end
            end
        end
    end
    -- Read LIVE, not from the defensive snapshot. lockDesignTargetsBySlot is
    -- part of the live sub-tree protocol: WishlistController.LockDesignTargets
    -- hands out the live committed per-slot table (its callers only read it; a
    -- design is stored through the authorized entry), and a snapshot read here
    -- could observe stale targets. The owner's read-only entry hands out the
    -- live row: it reads and changes nothing, invalidates nothing and, unlike
    -- a no-op mutator through UpdateStateV1, compares nothing.
    local ok, state = UpdateStoreState(nil, true)
    if not ok or type(state) ~= "table" then return nil end
    local bySlot = state.lockDesignTargetsBySlot
    local key = LockSlotKey(wishlist, knownKey)
    -- Deliberately NOT promoting bucket 0 here the way WishlistEditor.lua's
    -- LoadPendingEchoes does (a wishlist saved for the first time commits
    -- its locks to bucket 0 until the server assigns it a real slot). This
    -- read fires every tick for whatever wishlist is CURRENTLY ACTIVE, which
    -- may be a completely different, unrelated wishlist than the one still
    -- waiting in bucket 0 for its slot to resolve -- promoting here could
    -- attribute a brand-new wishlist's designs to the wrong active one just
    -- because that one has no designs of its own yet. The editor's own
    -- promotion is safe because it only ever runs while THAT specific
    -- wishlist is the one being opened -- automation simply won't pursue a
    -- newly-created wishlist's locks until the player opens it in the
    -- editor at least once after saving, which also happens to be the
    -- moment its real slot resolves.
    return type(bySlot) == "table" and bySlot[key] or nil
end

local function WishlistProgress(plan, owned, catalog, lockOnlyFamilies, wishlist)
    local lockedOwned, designTargets
    if type(plan) == "table" and type(plan.wishedFamilies) == "table" then
        lockedOwned = Adapter and Adapter.LockedOwned and Adapter.LockedOwned()
        if wishlist == nil and sched.staticCache then
            designTargets = sched.staticCache.targets
        else
            designTargets = LockDesignTargetsFor(wishlist)
        end
    end
    return ViewModel.WishlistProgress(plan, owned, catalog, lockOnlyFamilies,
        lockedOwned, designTargets, wishlist)
end

local function FamilyCountsFromEchoes(echoes, catalog)
    local out = {}
    for i = 1, #(echoes or {}) do
        local e = echoes[i]
        local fam = e and (e.family or (catalog and catalog.familyOf and catalog.familyOf[e.spellId]))
        if fam then out[fam] = (out[fam] or 0) + (tonumber(e.stacks) or 1) end
    end
    return out
end

-- Saved Build readback includes the current permanent locked Echoes in the
-- same row as the 79 rolled Echoes. When the same exact spell exists in both
-- places the server represents it once, not twice, so the post-save snapshot
-- is an exact-spell UNION (max count), not an addition. Building verification
-- from rolled ownership alone caused every successful save to look different
-- as soon as permanent locks existed.
local function CopyOwnedSnapshot(owned, locked, catalog)
    local snap = { byFamily = {}, bySpell = {} }
    -- Do not use CopyCounts here: it intentionally stringifies keys for
    -- diagnostics, while exact spell maps must retain numeric IDs so a rolled
    -- copy and a locked copy of the same Echo collapse into one max() entry.
    if type(owned) == "table" and type(owned.bySpell) == "table" then
        for id, n in pairs(owned.bySpell) do
            id, n = tonumber(id), tonumber(n)
            if id and n and n > 0 then snap.bySpell[id] = n end
        end
    end
    if type(locked) == "table" and type(locked.bySpell) == "table" then
        for id, n in pairs(locked.bySpell) do
            id, n = tonumber(id), tonumber(n)
            if id and n and n > 0 then
                local have = tonumber(snap.bySpell[id]) or 0
                if n > have then snap.bySpell[id] = n end
            end
        end
    end
    for id, n in pairs(snap.bySpell) do
        local fam = catalog and catalog.familyOf and catalog.familyOf[id]
        if fam then
            snap.byFamily[fam] = (snap.byFamily[fam] or 0) + n
        end
    end
    return snap
end

local function ExactEchoList(echoes, catalog)
    local exact = {}
    for i = 1, #(echoes or {}) do
        local e = echoes[i]
        local id = e and tonumber(e.spellId)
        local n = e and (tonumber(e.stacks or e.count) or 1)
        if id and n and n > 0 then
            exact[#exact + 1] = {
                id = id,
                fam = e.family or (catalog and catalog.familyOf and catalog.familyOf[id]),
                q = catalog and catalog.rows and catalog.rows[id]
                    and tonumber(catalog.rows[id].quality) or 0,
                n = n,
            }
        end
    end
    table.sort(exact, function(a, b) return a.id < b.id end)
    return exact
end

local function SpellCountsFromEchoes(echoes)
    local out = {}
    for i = 1, #(echoes or {}) do
        local e = echoes[i]
        local id = e and tonumber(e.spellId)
        local n = e and (tonumber(e.stacks or e.count) or 1)
        if id and n and n > 0 then out[id] = (out[id] or 0) + n end
    end
    return out
end

local function CountsEqual(a, b)
    a, b = type(a) == "table" and a or {}, type(b) == "table" and b or {}
    for k, n in pairs(a) do
        local have = tonumber(b[k]) or tonumber(b[tonumber(k)]) or 0
        if have ~= (tonumber(n) or 0) then return false end
    end
    for k, n in pairs(b) do
        local want = tonumber(a[k]) or tonumber(a[tostring(k)]) or 0
        if want ~= (tonumber(n) or 0) then return false end
    end
    return true
end

local function SlotMatchesSnapshot(row, snap, catalog)
    if type(row) ~= "table" or type(row.echoes) ~= "table"
        or type(snap) ~= "table" or type(snap.bySpell) ~= "table" then
        return false
    end
    return CountsEqual(SpellCountsFromEchoes(row.echoes), snap.bySpell)
end

local function ObserveAllSlots(slots, snap, catalog, elapsed)
    if type(slots) ~= "table" then return false end
    local exactMatch = false
    local maxSlots = tonumber(slots.maxSlots) or 0
    local unlocked = Adapter.UnlockedSlots and Adapter.UnlockedSlots() or maxSlots
    maxSlots = math.max(maxSlots, tonumber(unlocked) or 0)
    for slot = 1, maxSlots do
        local row = slots.bySlot and slots.bySlot[slot] or nil
        local family = row and FamilyCountsFromEchoes(row.echoes, catalog) or {}
        local exact = row and ExactEchoList(row.echoes, catalog) or {}
        local exactOk = row and SlotMatchesSnapshot(row, snap, catalog) or false
        local familyOk = row and CountsEqual(family, snap and snap.byFamily) or false
        if exactOk and tonumber(slot) == tonumber(save.verifySlot) then exactMatch = true end
        AppendAudit("SAVE_OBSERVE", {
            level = Adapter.Level(), activeSlot = slots.activeSlot or 0,
            targetSlot = slot,
            result = exactOk and "EXACT_MATCH" or (familyOk and "FAMILY_MATCH" or (row and "DIFFERENT" or "EMPTY")),
            reason = string.format("+%.1fs requested=%s", tonumber(elapsed) or 0,
                tostring(save.verifySlot or 0)),
            incumbent = family,
            candidate = snap and CopyCounts(snap.byFamily) or {},
            exact = exact,
        })
    end
    return exactMatch
end

-- Counted at EXACT spellId granularity, the same identity Ratchet.Dominates
-- uses to approve the save. Counting families here meant the gate and this
-- message could describe the same run in opposite terms: live 2026-08-02, a
-- run that shed three forced Uncommon siblings (Quick Hands, Vital Bond,
-- Ferocious Bond) and gained a real Rare Ferocious Bond was approved as "+1
-- exact progress" and announced as "loadout cleaned up — shed Quick Hands".
local function SaveChangeSummary(owned, incumbentEchoes, plan, catalog, diag)
    local before, lockedExact = {}, {}
    for i = 1, #(incumbentEchoes or {}) do
        local e = incumbentEchoes[i]
        local id = type(e) == "table" and tonumber(e.spellId) or nil
        if id then
            local n = math.max(1, tonumber(e.stacks or e.count or e.stack) or 1)
            before[id] = (before[id] or 0) + n
            -- Locked Echoes are deliberately excluded from `owned` (this run's
            -- rolled ownership -- GameAdapter.lua: "never part of the current
            -- run's rolled ownership"), but a normal Save() never touches
            -- locked slots at all: they persist into the post-save loadout
            -- untouched. Without folding them into `after` below, every
            -- wished-and-locked family reads as fully "shed" on every single
            -- save regardless of what happened.
            if e.locked then lockedExact[id] = (lockedExact[id] or 0) + n end
        end
    end
    local after = {}
    for id, n in pairs((owned and owned.bySpell) or {}) do
        after[id] = math.max(0, tonumber(n) or 0)
    end
    -- Saved Build rows are the rolled loadout UNION the locked Echoes; the
    -- server keeps one entry when a spell is both, so max(), never addition --
    -- identical to Ratchet.Dominates' candidatePostExact.
    for id, n in pairs(lockedExact) do
        if (tonumber(after[id]) or 0) < n then after[id] = n end
    end

    local wished = (plan and plan.wishedFamilies) or {}
    local targets = (plan and plan.targets) or {}
    local gained, shed = {}, {}
    local gainedCopies, fewerCopies = 0, 0

    for fam in pairs(wished) do
        local famExact = Ratchet.TargetExact(targets[fam])
        local b = Ratchet.ExactCoverage(famExact, before)
        local a = Ratchet.ExactCoverage(famExact, after)
        local d = a - b
        local name = catalog and catalog.familyName and catalog.familyName[fam] or tostring(fam)
        if d > 0 then
            gainedCopies=gainedCopies+d
            gained[#gained + 1] = name .. (d > 1 and (" x" .. d) or "")
        elseif d < 0 then
            local n = -d
            fewerCopies=fewerCopies+n
            shed[#shed + 1] = name .. (n > 1 and (" x" .. n) or "")
        end
    end

    table.sort(gained); table.sort(shed)
    local lead = "Matching Wishlist copies: +"..gainedCopies.." / -"..fewerCopies.." compared with the previous saved build"
    local out
    if #gained > 0 and #shed > 0 then
        out = lead .. " — gained " .. table.concat(gained, ", ")
            .. "; fewer requested copies of " .. table.concat(shed, ", ")
    elseif #gained > 0 then
        out = lead .. " — gained " .. table.concat(gained, ", ")
    elseif #shed > 0 then
        out = lead .. " — fewer requested copies of " .. table.concat(shed, ", ")
    else
        out = lead
    end
    -- Those siblings leaving makes the family's owned count visibly drop, so
    -- name the cleanup rather than let the player read it as a regression.
    local cleared = diag and tonumber(diag.wrongQShed) or 0
    if cleared > 0 then
        out = out .. "; reduced " .. cleared .. " wrong-quality cop"
            .. (cleared == 1 and "y" or "ies")
    end
    return out
end

local function MissingEchoSummary(plan, owned, catalog, wishlist)
    local _, _, missing = WishlistProgress(plan, owned, catalog, nil, wishlist)
    if #missing == 0 then return "none" end
    return table.concat(missing, ", ")
end

local function StepArm(level, plan, owned, slots, disabledLevers, static, locked)
    if Adapter.TomeObservationBegin then Adapter.TomeObservationBegin() end
    Level1TomeUnconfirmedSync(Adapter)
    local settings = Store.Settings()
    local automationAllowed = AutoAllowed()
    -- (a) Loadout selection is owned by the stock Echo Journal. Each saved
    -- loadout has its own Nexus wishlist association, so automatically choosing
    -- a different "best" slot would silently move the player into another
    -- build. We only trust the server-confirmed active numbered slot.
    if slots and not ActiveSlotRow(slots) then
        if plan then
            SetStatus("First-run wishlist active — Saved Build will be created by normal server progression")
        else
            SetStatus("Choose or create a wishlist to begin your first run")
        end
    end
    -- Level-1 smart prompt + live progress dialog. Prompt: Auto OFF + mismatch.
    -- Progress: Auto ON while actionable leverPlan work remains (or completion
    -- after a progress pass). Locals stay inside this do-block so they never
    -- join New()'s 200-local pool.
    do
        local wishlistKey = static and static.wishlistKey or nil
        if arm.promptWishlistKey ~= wishlistKey then
            arm.promptWishlistKey = wishlistKey
            arm.promptedForAuto = false
            arm.progressDismissed = false
            arm.lastPopupMode = nil
            arm.lastProgressDone = nil
            arm.lastProgressTotal = nil
            arm.promptDone = nil
            arm.promptTotal = nil
            arm.promptContinuing = nil
            arm.promptUnresolved = nil
            arm.keepCursor, arm.disableCursor = 1, 1
            arm.promptBoundIdentity, arm.promptBoundName = nil, nil
            arm.promptOverwritePending, arm.promptEnableInFlight = false, false
            arm.promptOverwriteContext = nil
        end
        Level1TomeProgressSync(level, plan, disabledLevers, settings,
            sched.autoEnabled, Adapter, Store)
    end
    -- (b) Re-enable needed tomes before pruning the off-wishlist pool. A
    -- changed wishlist must not wait behind every unwanted disable while the
    -- player can leave level 1. Both directions share cadence.leverInterval
    -- and fire at most cadence.leverBurst ToggleLever attempts per beat
    -- (accepted or refused). Different levers may still be in-flight
    -- (pending) at once; we never re-call a pending lever.
    -- ReconcileTomePending owns per-lever confirmation.
    -- Visit bits represent only evaluations this short-circuit actually makes:
    -- Auto=1, permission=2, plan=4, not-advisor=8, discovery=16,
    -- not-paused=32, spacing=64. An unvisited bit is unknown, not false.
    local visited,passed,gate,allowed = 1,0,"auto",automationAllowed
    if allowed then
        passed=1;visited=visited+2;gate="permission";allowed=settings.autoDisable
        if allowed then
            passed=passed+2;visited=visited+4;gate="plan";allowed=plan
            if allowed then
                passed=passed+4;visited=visited+8;gate="advisor";allowed=not plan.advisorOnly
                if allowed then
                    passed=passed+8;visited=visited+16;gate="discovery";allowed=Adapter.DiscoverySynced()
                    if allowed then
                        passed=passed+16;visited=visited+32;gate="pause"
                        allowed=not (Adapter.TomeMutationPaused and Adapter.TomeMutationPaused())
                        if allowed then passed=passed+32;gate="eligible" end
                    end
                end
            end
        end
    end
    if allowed then
        visited=visited+64
        -- Strict < so a wake at exactly leverLastAt+interval still fires the
        -- next burst instead of re-arming the same deadline forever. Schedule
        -- the follow-up slightly after the gate (leverWakeSlack) so timer /
        -- poll jitter does not land back inside spacing and waste the beat.
        do
            local dueAt = arm.leverLastAt + cadence.leverInterval
            if (GetTime() - arm.leverLastAt) < cadence.leverInterval then
                if Adapter.TomeObservationGate then Adapter.TomeObservationGate(level,visited,passed,"spacing",#plan.leverPlan.keep,#plan.leverPlan.disable) end
                if Adapter.TomeObservationEnd then Adapter.TomeObservationEnd() end
                RequestStepAt(dueAt + cadence.leverWakeSlack)
                MeasurePhase("overlayRender", RenderIdlePanel,
                    plan, owned, slots, static.catalog, static, locked)
                return
            end
        end
        passed=passed+64
        if Adapter.TomeObservationGate then Adapter.TomeObservationGate(level,visited,passed,gate,#plan.leverPlan.keep,#plan.leverPlan.disable) end
        -- Beat locals stay inside this do-block so they never join New()'s
        -- 200-local pool. Exactly leverBurst (1) ToggleLever attempt per
        -- leverInterval beat, whether accepted or refused. Pending levers are
        -- skipped without a service call; the scan continues for the next
        -- non-pending candidate. moreWork + RequestStepAt wake the next beat
        -- so the queue drains sequentially.
        do
            local attempted, moreWork, lastStatus, optOut = 0, false, nil, nil
            local ok, reason, lever, index, pendingMap, state = nil, nil, nil, nil, nil, nil
            local keepList, disableList = plan.leverPlan.keep, plan.leverPlan.disable
            local burst = cadence.leverBurst
            local visitDir, keepN, disableN, start, wrap = arm.visitDir, 0, 0, 1, 0
            state = Store.State()
            pendingMap = type(state) == "table"
                and type(state.tomeTogglePending) == "table"
                and state.tomeTogglePending or {}
            keepN = type(keepList) == "table" and #keepList or 0
            start = tonumber(arm.keepCursor) or 1
            if start < 1 or start > keepN then start = 1 end
            -- Fair keep progress: start after the last attempted keep so a
            -- refused first candidate cannot starve later keep candidates.
            for wrap = 0, keepN - 1 do
                index = start + wrap
                if index > keepN then index = index - keepN end
                lever = keepList[index]
                if disabledLevers[lever] == "confirmed" then
                    if pendingMap[lever] then
                        -- In-flight re-enable: mirror may still read disabled.
                        -- Never re-call ToggleLever; wake again after spacing.
                        moreWork = true
                    elseif arm.unconfirmedDir[lever] then
                        -- Expired is still unresolved, even after a plan switch.
                    elseif visitDir[lever] == "enable" then
                        -- Accepted this visit. Expiry is not resubmit permission.
                    elseif attempted >= burst then
                        moreWork = true
                        break
                    else
                        ok, reason = Adapter.ToggleLever(lever, false)
                        -- Every service attempt consumes beat budget, including
                        -- refusals, so one wake cannot retry forever.
                        attempted = attempted + 1
                        arm.keepCursor = index + 1
                        if arm.keepCursor > keepN then arm.keepCursor = 1 end
                        if ok then
                            -- Directional visit latch: a later wishlist that
                            -- needs this lever disabled may still send disable.
                            visitDir[lever] = "enable"
                            arm.unconfirmedDir[lever] = "enable"
                            lastStatus = "re-enabling wishlist tome lever " .. lever
                        elseif reason == "pending" or reason == "pause"
                            or reason == "refused" then
                            moreWork = true
                        end
                        if attempted >= burst then break end
                    end
                elseif disabledLevers[lever] == "pending" or pendingMap[lever] then
                    moreWork = true
                end
            end
            -- (c) Disable off-wishlist conformant controls with leftover beat
            -- budget (none once a keep already attempted this wake).
            disableN = type(disableList) == "table" and #disableList or 0
            if attempted < burst then
                optOut = settings.leverOptOut or {}
                start = tonumber(arm.disableCursor) or 1
                if start < 1 or start > disableN then start = 1 end
                for wrap = 0, disableN - 1 do
                    index = start + wrap
                    if index > disableN then index = index - disableN end
                    lever = disableList[index]
                    if optOut[lever] then
                        if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"opt_out") end
                    elseif pendingMap[lever] or disabledLevers[lever] == "pending" then
                        if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"pending") end
                        moreWork = true
                    elseif arm.unconfirmedDir[lever] then
                        -- A matching current plan is not the earlier send's result.
                        if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"visit_done") end
                    elseif disabledLevers[lever] then
                        if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"disabled") end
                        -- Mirror confirmed disabled: keep the disable latch so a
                        -- player re-enable is not pruned again this visit.
                        visitDir[lever] = "disable"
                    elseif visitDir[lever] == "disable" then
                        -- Accepted disable this visit, mirror not confirmed
                        -- and not pending. Expiry does not unlock a second send.
                        if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"visit_done") end
                    else
                        if Adapter.LeverHasKnownMember(lever) then
                            if attempted >= burst then
                                moreWork = true
                                break
                            end
                            -- Unknown discovery is not an attempted disable.
                            if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"candidate") end
                            ok, reason = Adapter.ToggleLever(lever, true)
                            attempted = attempted + 1
                            arm.disableCursor = index + 1
                            if arm.disableCursor > disableN then arm.disableCursor = 1 end
                            if ok then
                                visitDir[lever] = "disable"
                                arm.unconfirmedDir[lever] = "disable"
                                lastStatus = "disabling off-wishlist tome lever " .. lever
                            elseif reason == "pending" or reason == "pause"
                                or reason == "refused" then
                                moreWork = true
                            end
                            if attempted >= burst then break end
                        else
                            if Adapter.TomeObservationDecision then Adapter.TomeObservationDecision(lever,"no_known_member") end
                        end
                    end
                end
            elseif disableN > 0 then
                -- Keep traffic used this beat; still-needed disables wake next.
                optOut = settings.leverOptOut or {}
                for index = 1, disableN do
                    lever = disableList[index]
                    if not optOut[lever] and not disabledLevers[lever]
                        and not pendingMap[lever]
                        and not arm.unconfirmedDir[lever]
                        and visitDir[lever] ~= "disable"
                        and Adapter.LeverHasKnownMember(lever) then
                        moreWork = true
                        break
                    end
                end
            end
            if attempted > 0 then
                arm.leverLastAt = GetTime()
                if lastStatus then SetStatus(lastStatus) end
            end
            -- Always re-arm slightly after leverLastAt+interval while work
            -- remains, so the wake clears the spacing gate instead of
            -- logging code=spacing and rescheduling.
            if attempted > 0 or moreWork then
                local base = attempted > 0 and arm.leverLastAt or GetTime()
                RequestStepAt(base + cadence.leverInterval + cadence.leverWakeSlack)
            end
        end
    else
        if Adapter.TomeObservationGate then Adapter.TomeObservationGate(level,visited,passed,gate,0,0) end
    end
    if Adapter.TomeObservationEnd then Adapter.TomeObservationEnd() end
    MeasurePhase("overlayRender", RenderIdlePanel,
        plan, owned, slots, static.catalog, static, locked)
end

local function WatchRerollHold(board)
    -- reroll-hold observation: if our last action was a reroll and the
    -- previous board carried a guaranteed card, a changed flag-3 identity
    -- kills the tactic permanently (conservative).
    if lastDecision and lastDecision.type == "reroll" and lastBoardForRerollWatch then
        local prevG, curG = nil, nil
        local pb = lastBoardForRerollWatch
        if pb.guaranteedIndex then prevG = pb.cards[pb.guaranteedIndex].spellId end
        if board.guaranteedIndex then curG = board.cards[board.guaranteedIndex].spellId end
        if prevG and prevG ~= curG then
            UpdateStoreState(function(st)
                st.rerollHoldViolations = (st.rerollHoldViolations or 0) + 1
            end)
            DemoteFlag("REROLL_HOLDS_GUARANTEED", "guaranteed head changed across a reroll")
        end
        lastBoardForRerollWatch = nil
    end
end

local function SelfCheckDisable(board, disabledLevers, catalog)
    -- user-confirmed DISABLE_SUPPRESSES_GUARANTEE=true: if a disabled
    -- lever's echo ever shows up flag-3 anyway, demote for the session.
    if not board.guaranteedIndex then return end
    local g = board.cards[board.guaranteedIndex]
    local row = catalog and catalog.rows[g.spellId]
    if not (row and row.requiredSpell ~= 0) then return end
    -- only a server-CONFIRMED disable proves anything; a pending one may
    -- simply not have been processed before this board was rolled
    if disabledLevers[row.requiredSpell] ~= "confirmed" then return end
    -- and only a CONFORMANT lever we actually disabled: the garbage
    -- requiredSpell=9 cohort (38 unrelated echoes) is never disabled by us,
    -- so a member appearing guaranteed after the user hand-disables one
    -- cohort sibling in the journal is NOT evidence against suppression.
    local lever = catalog.levers and catalog.levers[row.requiredSpell]
    if not (lever and lever.conformant) then return end
    DemoteFlag("DISABLE_SUPPRESSES_GUARANTEE",
        "disabled tome echo " .. tostring(g.spellId) .. " appeared guaranteed")
end

local function RerollBracket(level)
    level = tonumber(level) or 0
    if level <= 34 then return 1 end
    if level <= 63 then return 2 end
    if level <= 69 then return 3 end
    if level <= 77 then return 4 end
    return 5
end

-- Locked-slot design targets (NexusDB.lockDesignTargets, written by the
-- Wishlist Editor's locked-slot picker) are NOT part of the uploaded server
-- wishlist -- the 79-slot cap is real and a player may have zero room to
-- spare there. But the actual requirement is that these still get pursued
-- by the live decision engine the instant a board offers one, across
-- however many runs it takes; there is no "wait for wishlist room" here,
-- since the whole point of a locked slot is a standing, permanent pick
-- that never needs re-acquiring once secured. Folding these into the
-- compiled plan's wishedFamilies/targets is the only change needed --
-- every downstream rule in Policy.lua (guaranteed-take, defer, BANK/
-- freeze, held-echo preference, least-harmful-select) already keys off
-- plan.wishedFamilies, so a lock-designated family is automatically
-- treated exactly like any other wished family with zero changes to that
-- carefully-tuned decision logic itself. A locked target remains an
-- additional exact quota when the ordinary Wishlist already represents its
-- family (or even the same exact spell), so this builds an automation-only
-- merged target without mutating the server Wishlist projection.
local function WishlistWithLockTargets(wishlist, catalog, knownKey, knownTargets)
    local targets = knownTargets or LockDesignTargetsFor(wishlist, knownKey)
    if type(targets) ~= "table" or not next(targets) then return wishlist end
    local targetEntries = options.wishlistModel.TargetMapEntries(targets, catalog)
    if not targetEntries then return wishlist end
    local rows = catalog and catalog.rows
    local familyOf = catalog and catalog.familyOf
    if type(rows) ~= "table" or type(familyOf) ~= "table" then return wishlist end

    local entries, byFamily = {}, {}
    if wishlist then
        for fam, t in pairs(wishlist.byFamily or {}) do byFamily[fam] = t end
        for _, e in ipairs(wishlist.entries or {}) do
            entries[#entries + 1] = e
        end
    end

    local copiedFamilies = {}
    local function WritableTarget(fam)
        if copiedFamilies[fam] then return byFamily[fam] end
        local source = byFamily[fam]
        if type(source) ~= "table" then return nil end
        local copy = {}
        for key, value in pairs(source) do copy[key] = value end
        copy.qualityTiers = {}
        for index, tier in ipairs(source.qualityTiers or {}) do
            local tierCopy = {}
            for key, value in pairs(tier) do tierCopy[key] = value end
            copy.qualityTiers[index] = tierCopy
        end
        byFamily[fam] = copy
        copiedFamilies[fam] = true
        return copy
    end

    local changed = false
    for _, targetEntry in ipairs(targetEntries) do
        local id = targetEntry.spellId
        local row = targetEntry.row
        local fam = targetEntry.family
        local copies = targetEntry.copies
        if id and row and fam and copies then
            local q = tonumber(row.quality) or 0
            -- designTarget: appended from the design, not a row of the
            -- plan itself; it does not make an untyped plan typed.
            entries[#entries + 1] = {
                spellId=id,quality=q,stacks=copies,family=fam,locked=true,
                designTarget=true,
            }
            local target = WritableTarget(fam)
            if target then
                target.targetStacks = math.max(0,
                    tonumber(target.targetStacks) or 0) + copies
                local exactTier
                for _, tier in ipairs(target.qualityTiers) do
                    if tonumber(tier.spellId) == id then
                        exactTier = tier
                        break
                    end
                end
                if exactTier then
                    exactTier.n = math.max(0,
                        tonumber(exactTier.n) or 0) + copies
                else
                    target.qualityTiers[#target.qualityTiers + 1] = {
                        q=q,n=copies,spellId=id,
                    }
                end
                table.sort(target.qualityTiers, function(a, b)
                    local aq, bq = tonumber(a.q) or 0, tonumber(b.q) or 0
                    if aq ~= bq then return aq < bq end
                    return (tonumber(a.spellId) or 0)
                        < (tonumber(b.spellId) or 0)
                end)
            else
                byFamily[fam] = {
                    targetStacks=copies,wishedQuality=q,spellId=id,
                    qualityTiers={{q=q,n=copies,spellId=id}},
                }
            end
            changed = true
        end
    end
    if not changed then return wishlist end

    local merged = {}
    for k, v in pairs(wishlist or {}) do merged[k] = v end
    merged.entries = entries
    merged.byFamily = byFamily
    return merged
end

-- Static automation inputs are expensive but change far less often than the
-- board. Rebuild this immutable context only from explicit represented-data
-- signals (or the five-second self-healing fallback), never from board-only
-- dirtiness or an ordinary decision deadline.
local function CopyStatic(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}; seen[value] = out
    for key, child in pairs(value) do
        out[CopyStatic(key, seen)] = CopyStatic(child, seen)
    end
    return out
end

local function KeyPart(value)
    local kind = type(value)
    local text = tostring(value == nil and "" or value)
    return kind .. ":" .. tostring(#text) .. ":" .. text
end

local function SortedMapKey(value, truthyOnly)
    local parts = {}
    for key, child in pairs(type(value) == "table" and value or {}) do
        if not truthyOnly or child then
            parts[#parts + 1] = KeyPart(key) .. "=" .. KeyPart(child)
        end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function StrategyWishlistKey(wishlist)
    if type(wishlist) ~= "table" then return KeyPart(nil) end
    local familyParts = {}
    for key in pairs(type(wishlist.byFamily) == "table"
        and wishlist.byFamily or {}) do
        familyParts[#familyParts + 1] = KeyPart(key)
    end
    table.sort(familyParts)
    local entryParts = {}
    for index, entry in ipairs(type(wishlist.entries) == "table"
        and wishlist.entries or {}) do
        -- Roles and copies are compiled into the plan (Strategy.Compile's
        -- locked-target counts and explicit-roles signal), so a role-only
        -- change must not reuse the old plan.
        entryParts[index] = type(entry) == "table" and table.concat({
            KeyPart(entry.spellId), KeyPart(entry.stacks),
            KeyPart(entry.locked), KeyPart(entry.sourceRole),
            KeyPart(entry.orBetter == true)}, ":")
            or KeyPart(nil)
    end
    return table.concat({
        table.concat(familyParts, ","),
        table.concat(entryParts, ","),
    }, "|")
end

local function SettingsKey(settings)
    local anchors = {}
    for _, name in ipairs(type(settings) == "table"
        and type(settings.anchorNames) == "table" and settings.anchorNames or {}) do
        anchors[#anchors + 1] = KeyPart(name)
    end
    table.sort(anchors)
    return table.concat({
        KeyPart(type(settings) == "table" and settings.anchorSpellId or nil),
        table.concat(anchors, ","),
        SortedMapKey(type(settings) == "table" and settings.leverOptOut, true),
    }, "|")
end

local autoLockStates = {
    waiting={
        submitted=true,["awaiting-confirmation"]=true,
    },
    terminal={
        confirmed=true,rejected=true,expired=true,superseded=true,
    },
    record={
        prepared=true,submitted=true,["awaiting-confirmation"]=true,
        confirmed=true,rejected=true,expired=true,superseded=true,
    },
}

local function AutoLockInteger(value, allowZero)
    value = tonumber(value)
    if not value or value ~= value or value >= math.huge
        or value ~= math.floor(value)
        or (allowZero and value < 0 or not allowZero and value <= 0) then
        return nil
    end
    return value
end

local function AutoLockTime(value)
    value = tonumber(value)
    if not value or value ~= value or value < 0 or value >= math.huge then
        return nil
    end
    return value
end

local function AutoLockBaseKey(wishlistKey, spellId, replacementToken, copies)
    local parts = {
        KeyPart(wishlistKey),KeyPart(spellId),KeyPart(replacementToken or false),
    }
    if tonumber(copies) and tonumber(copies) > 1 then
        parts[#parts + 1] = KeyPart(tonumber(copies))
    end
    return table.concat(parts, "|")
end

local function AutoLockIdentity(baseKey, lockedRevision, lockedToken)
    return baseKey .. "|locked=" .. KeyPart(lockedRevision)
        .. "|state=" .. KeyPart(lockedToken)
end

-- Returns the LIVE bucket sub-table, deliberately: callers mutate
-- `bucket.records` in place (retryRequested, supersession), so returning a copy
-- here would silently discard those writes. It is obtained THROUGH the
-- authorized mutation entry rather than through the read, which is the
-- distinction that matters -- the DURABLE_READ no longer hands out writable
-- durable state.
local function AutoLockBucket(create)
    local ok, bucket = UpdateStoreState(function(state)
        local existing = state.autoLockAttempts
        if existing == nil and create then
            existing = {version=cadence.autoLockStateVersion,records={}}
            state.autoLockAttempts = existing
        end
        return existing
    end)
    if not ok then return nil, "state_unavailable" end
    if type(bucket) ~= "table"
        or tonumber(bucket.version) ~= cadence.autoLockStateVersion
        or type(bucket.records) ~= "table" then
        return nil, "state_incompatible"
    end
    local count = 0
    for key, record in pairs(bucket.records) do
        count = count + 1
        local preparedAt = type(record) == "table"
            and AutoLockTime(record.preparedAt) or nil
        local expiresAt = type(record) == "table"
            and AutoLockTime(record.expiresAt) or nil
        local adapterAttempts = type(record) == "table"
            and AutoLockInteger(record.adapterAttempts, true) or nil
        local spellId = type(record) == "table"
            and AutoLockInteger(record.spellId) or nil
        local lockedRevision = type(record) == "table"
            and AutoLockInteger(record.lockedRevision, true) or nil
        local replaces = type(record) == "table" and record.replaces ~= nil
            and AutoLockInteger(record.replaces) or nil
        local replacementToken = type(record) == "table"
            and record.replacementToken or nil
        local replacementIdentity = replacementToken ~= nil
            and replacementToken or replaces
        local copies = type(record) == "table" and record.copies ~= nil
            and AutoLockInteger(record.copies) or 1
        local submittedAt = type(record) == "table"
            and AutoLockTime(record.submittedAt) or nil
        local resolvedAt = type(record) == "table"
            and AutoLockTime(record.resolvedAt) or nil
        local nextAttemptAt = type(record) == "table"
            and record.nextAttemptAt ~= nil
            and AutoLockTime(record.nextAttemptAt) or nil
        if type(key) ~= "string" or type(record) ~= "table"
            or key ~= record.baseKey
            or not autoLockStates.record[record.state]
            or type(record.identity) ~= "string"
            or type(record.baseKey) ~= "string"
            or type(record.wishlistKey) ~= "string"
            or type(record.lockedToken) ~= "string"
            or spellId == nil or lockedRevision == nil
            or (record.replaces ~= nil and replaces == nil)
            or (record.replacementToken ~= nil
                and type(replacementToken) ~= "string")
            or copies == nil
            or record.baseKey ~= AutoLockBaseKey(record.wishlistKey,
                spellId,replacementIdentity,copies)
            or record.identity ~= AutoLockIdentity(record.baseKey,
                lockedRevision,record.lockedToken)
            or adapterAttempts == nil
            or adapterAttempts > cadence.autoLockMaxAdapterAttempts
            or preparedAt == nil or expiresAt == nil
            or expiresAt < preparedAt
            or submittedAt == nil or resolvedAt == nil
            -- A reload can reset GetTime before a retained attempt expires,
            -- so resolvedAt is finite but may legitimately precede preparedAt.
            or (submittedAt > 0
                and (submittedAt < preparedAt or submittedAt > expiresAt))
            or (record.nextAttemptAt ~= nil
                and (nextAttemptAt == nil or nextAttemptAt < preparedAt
                    or nextAttemptAt > expiresAt))
            or (record.retryRequested ~= nil
                and record.retryRequested ~= true)
            or (record.reason ~= nil and type(record.reason) ~= "string")
            or (record.error ~= nil and type(record.error) ~= "string")
            or count > 6 then
            return nil, "record_incompatible"
        end
    end
    return bucket
end

local function CaptureAutoLockLifecycle(record)
    if type(record) ~= "table" then return end
    lastAutoLockLifecycle = {
        state=tostring(record.state or "idle"),
        reason=tostring(record.reason or "none"),
        error=tostring(record.error or "none"),
        spellId=tonumber(record.spellId) or 0,
        replaces=tonumber(record.replaces) or 0,
        lockedRevision=tonumber(record.lockedRevision) or 0,
        adapterAttempts=tonumber(record.adapterAttempts) or 0,
        preparedAt=tonumber(record.preparedAt) or 0,
        submittedAt=tonumber(record.submittedAt) or 0,
        expiresAt=tonumber(record.expiresAt) or 0,
        resolvedAt=tonumber(record.resolvedAt) or 0,
    }
end

local function TransitionAutoLock(record, state, reason, now, err)
    if record.state ~= state then
        local counter = state == "awaiting-confirmation"
            and "awaitingConfirmation" or state
        if autoLockLifecycleStats[counter] ~= nil then
            autoLockLifecycleStats[counter] =
                autoLockLifecycleStats[counter] + 1
        end
    end
    record.state = state
    record.reason = reason or "none"
    record.error = err
    if state == "submitted" then record.submittedAt = now end
    if autoLockStates.terminal[state] then record.resolvedAt = now end
    CaptureAutoLockLifecycle(record)
end

local function AutoLockRecordMatches(record, descriptor)
    return type(record) == "table"
        and record.baseKey == descriptor.baseKey
        and tonumber(record.spellId) == descriptor.spellId
        and record.replacementToken == descriptor.replacementToken
        and (tonumber(record.copies) or 1) == descriptor.copies
        and record.identity == AutoLockIdentity(descriptor.baseKey,
            tonumber(record.lockedRevision),record.lockedToken)
end

-- The identity of the locked state an attempt was prepared against: the
-- copies by spell and, when a spell is held in more than one record, the
-- record partition (the same copies in other records occupy other slots).
-- With one mirrored record per locked spell, the token keeps the copies-only
-- form of earlier builds.
local function AutoLockLockedToken(locked)
    if type(locked) ~= "table" or locked.synced ~= true
        or type(locked.bySpell) ~= "table" then return nil end
    local parts, seen = {}, {}
    for spellId, count in pairs(locked.bySpell) do
        spellId = AutoLockInteger(spellId)
        count = AutoLockInteger(count)
        if not spellId or not count or seen[spellId] then return nil end
        seen[spellId] = true
        parts[#parts + 1] = tostring(spellId) .. "x" .. tostring(count)
    end
    table.sort(parts)
    local token = #parts > 0 and table.concat(parts, ",") or "0"
    local records, perSpell, split = locked.records, {}, false
    if type(records) == "table" then
        local rows = {}
        for index = 1, #records do
            local row = records[index]
            local spellId = type(row) == "table" and AutoLockInteger(row.spellId)
            local stacks = type(row) == "table" and AutoLockInteger(row.stacks)
            if not spellId or not stacks then return nil end
            perSpell[spellId] = (perSpell[spellId] or 0) + 1
            if perSpell[spellId] > 1 then split = true end
            rows[index] = tostring(spellId) .. "x" .. tostring(stacks)
        end
        if split then
            table.sort(rows)
            token = token .. "|records:" .. table.concat(rows, ",")
        end
    end
    return token
end

local function AutoLockDescriptors(targets, wishlistKey, catalog)
    local out, seen = {}, {}
    local targetEntries = options.wishlistModel.TargetMapEntries(targets, catalog)
    if not targetEntries then
        return nil, nil, "invalid persisted lock target map"
    end
    for _, targetEntry in ipairs(targetEntries) do
        local spellId = targetEntry.spellId
        local replaces = targetEntry.replaces
        local copies = targetEntry.copies
        local replacementParts = {}
        for _, replacement in ipairs(targetEntry.replacements) do
            replacementParts[#replacementParts + 1] = tostring(replacement)
        end
        local replacementToken = table.concat(replacementParts, ",")
        local baseKey = AutoLockBaseKey(
            wishlistKey, spellId, replacementToken, copies)
        if not seen[baseKey] then
            seen[baseKey] = true
            out[#out + 1] = {
                spellId=spellId,replaces=replaces,copies=copies,
                replacements=targetEntry.replacements,
                replacementToken=replacementToken,
                baseKey=baseKey,
            }
        end
    end
    table.sort(out, function(left, right)
        if left.spellId ~= right.spellId then
            return left.spellId < right.spellId
        end
        return left.replacementToken < right.replacementToken
    end)
    return out, seen
end

local function SupersedeMissingAutoLockRecords(records, seen, now)
    for key, record in pairs(records) do
        if not seen[key] then
            if record.state ~= "superseded" then
                TransitionAutoLock(record, "superseded", "target_changed", now)
            end
            records[key] = nil
        end
    end
end

local function NewAutoLockRecord(descriptor, wishlistKey, lockedRevision,
    lockedToken, now)
    local record = {
        identity=AutoLockIdentity(descriptor.baseKey, lockedRevision,
            lockedToken),
        baseKey=descriptor.baseKey,
        wishlistKey=wishlistKey,spellId=descriptor.spellId,
        replaces=descriptor.replaces,copies=descriptor.copies,
        replacementToken=descriptor.replacementToken,
        lockedRevision=lockedRevision,
        lockedToken=lockedToken,
        state="idle",reason="none",adapterAttempts=0,
        preparedAt=now,submittedAt=0,
        expiresAt=now + cadence.autoLockConfirmTimeout,resolvedAt=0,
    }
    TransitionAutoLock(record, "prepared", "ready", now)
    return record
end

local function RefreshAutoLockRecord(record, lockedRevision, lockedToken,
    isLocked, now)
    if record.retryRequested then
        record.retryRequested = nil
        TransitionAutoLock(record, "superseded", "explicit_retry", now)
        return nil
    end
    if tonumber(record.lockedRevision) ~= lockedRevision
        or record.lockedToken ~= lockedToken then
        if record.lockedToken == lockedToken then
            -- Session generations restart at login/reload. Identical
            -- authoritative content rebases the diagnostic revision only;
            -- it never grants a fresh submission lifetime.
            record.lockedRevision = lockedRevision
            record.identity = AutoLockIdentity(record.baseKey, lockedRevision,
                lockedToken)
            CaptureAutoLockLifecycle(record)
            return record
        end
        if isLocked then
            record.lockedRevision = lockedRevision
            record.lockedToken = lockedToken
            record.identity = AutoLockIdentity(record.baseKey, lockedRevision,
                lockedToken)
            TransitionAutoLock(record, "confirmed",
                "locked_state_observed", now)
            return record
        end
        TransitionAutoLock(record, "superseded", "locked_state_changed", now)
        return nil
    end
    if record.state == "submitted" then
        TransitionAutoLock(record, "awaiting-confirmation",
            "awaiting_locked_state", now)
    end
    if record.state == "prepared"
        or record.state == "awaiting-confirmation" then
        local preparedAt = tonumber(record.preparedAt) or now
        local expiresAt = tonumber(record.expiresAt)
            or (preparedAt + cadence.autoLockConfirmTimeout)
        record.expiresAt = expiresAt
        if now < preparedAt then
            TransitionAutoLock(record, "expired", "runtime_clock_reset", now,
                "runtime_clock_reset")
        elseif now >= expiresAt then
            TransitionAutoLock(record, "expired", "confirmation_timeout", now,
                "confirmation_timeout")
        else
            local nextAttemptAt = tonumber(record.nextAttemptAt)
            RequestAutoLockAt(nextAttemptAt and nextAttemptAt > now
                and nextAttemptAt or expiresAt)
            CaptureAutoLockLifecycle(record)
        end
    elseif record.state == "expired" then
        autoLockLifecycleStats.postExpiryBlocked =
            autoLockLifecycleStats.postExpiryBlocked + 1
        CaptureAutoLockLifecycle(record)
    else
        CaptureAutoLockLifecycle(record)
    end
    return record
end

local function RequestAutoLockRetry()
    local bucket = AutoLockBucket(false)
    if not bucket then return false end
    local changed = false
    for _, record in pairs(bucket.records) do
        if record.state == "expired" or record.state == "rejected" then
            if not record.retryRequested then
                record.retryRequested = true
                autoLockLifecycleStats.explicitRetries =
                    autoLockLifecycleStats.explicitRetries + 1
            end
            changed = true
        end
    end
    if changed then RequestRecompute() end
    return changed
end

local function CatalogRevision()
    local revisions = Nexus and Nexus.Revisions
    if not (revisions and type(revisions.Get) == "function") then return 0 end
    return revisions.Get(revisions.CATALOG_CHANGED) or 0
end

local fallback = {
    signatureFields={
        "service", "level", "slots", "activeSlot", "granted", "locked",
        "discovery", "tomeSafety",
        "state", "settings", "associations", "association", "firstRun",
    },
    staticComponents={
        signature=true,service=true,level=true,slots=true,activeSlot=true,
        state=true,settings=true,associations=true,association=true,
        firstRun=true,catalogRevision=true,
    },
    mismatchFields={
        catalogRevision=0,signature=0,service=0,level=0,slots=0,
        activeSlot=0,granted=0,locked=0,discovery=0,tomeSafety=0,
        state=0,settings=0,associations=0,association=0,firstRun=0,
    },
    lastReason="",
}

local function SameFallbackSignature(left, right)
    if type(left) ~= "table" or type(right) ~= "table" then
        return false, {"signature"}
    end
    local mismatches = {}
    for _, key in ipairs(fallback.signatureFields) do
        if left[key] ~= right[key] then mismatches[#mismatches + 1] = key end
    end
    if left.catalogRevision ~= right.catalogRevision then
        mismatches[#mismatches + 1] = "catalogRevision"
    end
    return #mismatches == 0, mismatches
end

local function RecordFallbackMismatches(fields)
    for _, field in ipairs(fields or {"signature"}) do
        if fallback.mismatchFields[field] ~= nil then
            fallback.mismatchFields[field] = fallback.mismatchFields[field] + 1
            fallback.lastReason = "fallback:" .. field
        end
    end
end

local function ReadFallbackSignature()
    if type(Adapter.AutomationSignature) ~= "function" then return nil end
    local signature = Adapter.AutomationSignature()
    if type(signature) ~= "table" then return nil end
    signature.catalogRevision = CatalogRevision()
    return signature
end

local function CaptureFallbackSignature()
    sched.lastFallbackCheckAt = GetTime()
    local ok, signature = pcall(ReadFallbackSignature)
    if ok and type(signature) == "table" then
        sched.fallbackSignature = signature
        return true
    end
    return false
end

local function FallbackNeedsRepair(now)
    recomputeStats.fallbackChecks = recomputeStats.fallbackChecks + 1
    sched.lastFallbackCheckAt = now
    local ok, signature = pcall(ReadFallbackSignature)
    local same, mismatches
    if ok and type(signature) == "table" then
        same, mismatches = SameFallbackSignature(sched.fallbackSignature, signature)
    else
        same, mismatches = false, {"signature"}
    end
    if not same then
        RecordFallbackMismatches(mismatches)
        recomputeStats.fallbackRepairs = recomputeStats.fallbackRepairs + 1
        -- A complete validated signature is itself the new repair baseline.
        -- Dynamic-only mismatches intentionally skip static reconstruction,
        -- so retain this snapshot here rather than requiring StaticContext to
        -- run merely to prevent the same mismatch repairing every five seconds.
        if ok and type(signature) == "table" then
            sched.fallbackSignature = signature
        end
        -- The repair rebuilds the static context when ANY mismatched component
        -- is static, so the reported component is the first static one. Taking
        -- only the first field let a dynamic one listed earlier (granted,
        -- locked, discovery, tomeSafety) hide a static one listed later
        -- (state, settings, associations, association, firstRun), and the new
        -- baseline above then absorbed that static change for good.
        for _, field in ipairs(mismatches or {}) do
            if fallback.staticComponents[field] then
                return true, field, signature
            end
        end
        return true, mismatches and mismatches[1] or nil, signature
    end
    return false, nil, signature
end

local function AdvanceFallbackGeneration(field, value)
    if type(sched.fallbackSignature) ~= "table" or type(value) ~= "number" then
        return
    end
    local current = tonumber(sched.fallbackSignature[field])
    if current == nil or value >= current then
        sched.fallbackSignature[field] = value
    end
end

local function AdvanceFallbackDynamicBaseline(level)
    if type(sched.fallbackSignature) ~= "table" then return end
    level = tonumber(level)
    if level then sched.fallbackSignature.level = level end
    if projectionRevisions.valid then
        -- Reconcile performed during StaticContext may already have captured
        -- a newer generation than ConsumeDirty returned at the start of this
        -- same tick. Never roll that freshly validated fallback baseline back.
        -- Only the dynamic generations are advanced here: this step re-read
        -- those projections. The slots and active-slot generations are static
        -- inputs; their baseline moves only when StaticContext rebuilt the
        -- static context (CaptureFallbackSignature). Advancing them after a
        -- step that did not rebuild it hid a slot change that a non-dirty
        -- reader had already reconciled, so the plan stayed stale for good.
        AdvanceFallbackGeneration("granted", projectionRevisions.granted)
        AdvanceFallbackGeneration("locked", projectionRevisions.locked)
        AdvanceFallbackGeneration("discovery", projectionRevisions.discovery)
    end
    AdvanceFallbackGeneration("catalogRevision", CatalogRevision())
end

local function StaticContext(probe, forceCompile)
    if sched.staticCache and not probe and not sched.staticInvalidated then
        recomputeStats.planReuses = recomputeStats.planReuses + 1
        return sched.staticCache
    end
    recomputeStats.staticProbes = recomputeStats.staticProbes + 1
    sched.lastStaticProbeAt = GetTime()
    sched.staticProbeInProgress = true
    local catalogOk, catalog = pcall(MeasurePhase,
        "catalog", Adapter.Catalog)
    sched.staticProbeInProgress = false
    if not catalogOk then error(catalog) end
    if not catalog then
        sched.staticInvalidated = true
        CaptureFallbackSignature()
        return {catalog=nil}
    end
    local wishlist = MeasurePhase("wishlist", Adapter.Wishlist)
    local wishlistKey = MeasurePhase("wishlistFingerprint",
        LockSlotKey, wishlist)
    local targets = CopyStatic(LockDesignTargetsFor(wishlist, wishlistKey))
    recomputeStats.lockContextRebuilds =
        recomputeStats.lockContextRebuilds + 1
    local sourceSettings = Store.Settings()
    local settings = {
        anchorSpellId=type(sourceSettings) == "table"
            and sourceSettings.anchorSpellId or nil,
        anchorNames=CopyStatic(type(sourceSettings) == "table"
            and sourceSettings.anchorNames or nil),
        leverOptOut=CopyStatic(type(sourceSettings) == "table"
            and sourceSettings.leverOptOut or nil),
    }
    local wishlistSnapshot = CopyStatic(wishlist)
    local augmented = WishlistWithLockTargets(
        wishlistSnapshot, catalog, wishlistKey, targets)
    local targetToken = options.wishlistModel.TargetMapToken(targets, catalog)
    local key = table.concat({
        KeyPart(CatalogRevision()),StrategyWishlistKey(wishlist),
        KeyPart(wishlistKey),
        KeyPart(targetToken or "invalid"),SettingsKey(settings),
    }, "|")
    local plan
    if forceCompile or not sched.staticCache or sched.staticCache.key ~= key then
        plan = MeasurePhase("plan", Strategy.Compile,
            catalog, augmented, settings)
        recomputeStats.planCompiles = recomputeStats.planCompiles + 1
    else
        plan = sched.staticCache.plan
        recomputeStats.planReuses = recomputeStats.planReuses + 1
    end
    sched.staticCache = {
        key=key,catalog=catalog,wishlist=wishlistSnapshot,
        wishlistKey=wishlistKey,targets=targets,plan=plan,
    }
    sched.staticInvalidated = false
    -- This capture reconciles the Echo mirrors, so it can move a generation
    -- after ConsumeDirty keyed this poll's projections, and it makes that
    -- generation the fallback baseline: no later fallback would repair it.
    -- A projection whose generation moved here is read again in this step,
    -- not served under the earlier key (its value predates the change), so
    -- what the step renders and caches matches the revisions now current.
    -- The keys stay as ConsumeDirty set them: a disagreeing stub can cause an
    -- extra read, never a stale one. Inline and allocation-free: New is at
    -- the 200-local limit.
    if CaptureFallbackSignature() and projectionRevisions.valid then
        local s, k = sched.fallbackSignature, projectionRevisions
        if (type(s.slots) == "number" and s.slots ~= k.slots)
            or (type(s.activeSlot) == "number"
                and s.activeSlot ~= k.activeSlot) then
            projectionCache.slots.set, projectionCache.slots.value = false, nil
        end
        if type(s.granted) == "number" and s.granted ~= k.granted then
            projectionCache.owned.set, projectionCache.owned.value = false, nil
        end
        if type(s.locked) == "number" and s.locked ~= k.locked then
            projectionCache.locked.set, projectionCache.locked.value = false, nil
        end
        if type(s.discovery) == "number" and s.discovery ~= k.discovery then
            projectionCache.levers.set, projectionCache.levers.value = false, nil
        end
    end
    return sched.staticCache
end

-- Auto-lock: the actual write side of the locked-slot feature. Confirmed
-- live via /nexus sniff, 2026-08-01 -- LockPerk(spellId)/UnlockPerk(spellId)
-- are real, callable functions (GameAdapter.lua's A.LockPerk/A.UnlockPerk).
-- Runs at ordinary poll cadence, independent of the board decision loop --
-- locking is a wholly separate character-state system.
--
-- For each NexusDB.lockDesignTargets entry not yet really locked:
--   - if the player now owns at least one copy (it's ready to lock) AND a
--     real slot is free, lock it immediately;
--   - if slots are full but this spellId was explicitly designed to
--     REPLACE a specific still-locked Echo (LockDesignTargets()[id] is that
--     Echo's spellId, not just `true`), unlock the old one to make room --
--     the next poll tick sees the freed slot and locks the new one.
-- Once LockedOwned() confirms an entry, the design target remains committed:
-- it describes the build's desired permanent lock state, not a disposable
-- work item. A later explicit replacement removes it when the wishlist is saved.
--
-- Replacement unlocks retain their prior conservative cooldown. LockPerk has
-- a stronger identity-bound confirmation lifecycle below and never uses a
-- time-only cooldown as permission to resubmit.
-- Packed unlock/trace session state (one local).
local autoUnlock = {
    cooldown={}, contextKey=nil, contextSince=0,
    lastTrace={ at = 0, lines = {} },
}
local function TryAutoLock(owned, catalog, slots, wishlist, targets, wishlistKey,
    locked, lockedRevision)
    local trace = {}
    local now = GetTime()
    autoUnlock.lastTrace = { at = now, lines = trace }

    -- Reuses the same master-switch gate as board automation (sched.autoEnabled,
    -- not mid-manual-action, no rival addon, no client auto-accept
    -- conflict) -- if the player has paused Nexus, it shouldn't be taking
    -- ANY action on their behalf, locking included.
    local allowed, whyNot = AutoAllowed()
    trace[#trace + 1] = string.format("AutoAllowed: %s%s", tostring(allowed),
        (not allowed and whyNot) and (" (" .. tostring(whyNot) .. ")") or "")
    if not allowed then return end

    -- Separate opt-in, off by default (Wishlist Editor checkbox next to the
    -- Locked strip) -- a player may want full board automation without
    -- also handing Nexus this specific, more consequential write action.
    local settings = Store.Settings()
    trace[#trace + 1] = string.format("autoLockEchoes setting: %s", tostring(settings.autoLockEchoes))
    if not settings.autoLockEchoes then return end

    -- An Echo action whose outcome is not settled -- above all a Select still
    -- waiting for its grant -- defers locking. Locking the awaited Echo in that
    -- window would move its stacks out of the granted mirror, so the grant
    -- could never be seen and automation would stay held.
    if Adapter.InFlight and Adapter.InFlight() then
        trace[#trace + 1] = "deferred: an Echo action is still in flight"
        -- Come back for it. A grant marks data dirty, which makes this step
        -- due again. A Banish, Freeze or Reroll latch clearing or a refused
        -- Select marks only the board dirty, and a latch the watchdog
        -- declares dead marks nothing dirty; neither makes this step due.
        -- The delay only schedules a re-check: the
        -- gate above is still the in-flight evidence, and nothing here
        -- counts or confirms anything.
        RequestAutoLockAt(GetTime() + 1)
        return
    end

    targets = targets or LockDesignTargetsFor(wishlist, wishlistKey)
    if type(targets) ~= "table" then
        trace[#trace + 1] = string.format(
            "lockDesignTargetsBySlot[%s]: table missing",
            tostring(LockSlotKey(wishlist, wishlistKey)))
        return
    end
    if not (Adapter.LockPerk and Adapter.UnlockPerk and Adapter.LockedOwned) then
        trace[#trace + 1] = "Adapter.LockPerk/UnlockPerk/LockedOwned: missing on this build"
        return
    end
    local descriptors, seen, descriptorError = AutoLockDescriptors(
        targets, wishlistKey, catalog)
    if not descriptors then
        trace[#trace + 1] = "AutoLock target state: "
            .. tostring(descriptorError or "invalid")
        return
    end
    local bucket, bucketError = AutoLockBucket(true)
    if not bucket then
        trace[#trace + 1] = "AutoLock attempt state: " .. tostring(bucketError)
        return
    end
    SupersedeMissingAutoLockRecords(bucket.records, seen, now)
    local targetCount = #descriptors
    trace[#trace + 1] = string.format("lockDesignTargets[slot %s]: %d entries",
        tostring(LockSlotKey(wishlist, wishlistKey)), targetCount)
    if targetCount == 0 then return end

    -- lockedCount is the number of OCCUPIED locked records: the native
    -- journal's client lock gate compares records, not copies, with the
    -- capacity; here too a lock needs one record slot, whatever its copies.
    local lockedBySpell, lockedCount, recordsBySpell =
        options.wishlistModel.LockedSpellCounts(locked)
    if not lockedBySpell or not lockedCount then
        trace[#trace + 1] = "authoritative locked-state counts are invalid"
        return
    end
    lockedRevision = AutoLockInteger(lockedRevision, true)
    local lockedToken = AutoLockLockedToken(locked)
    local maxSlots, capacitySource = Adapter.MaxPermanentEchoes
        and Adapter.MaxPermanentEchoes() or nil, "unavailable"
    maxSlots = AutoLockInteger(maxSlots)
    if maxSlots then capacitySource = "service" end
    lastAutoLockCapacity = {
        used=lockedCount,maximum=maxSlots or 0,known=maxSlots ~= nil,
        source=capacitySource,synced=locked and locked.synced == true or false,
    }
    trace[#trace + 1] = string.format("locked records: %d/%s source=%s synced=%s revision=%s",
        lockedCount,tostring(maxSlots or "unknown"),tostring(capacitySource),
        tostring(lastAutoLockCapacity.synced),tostring(lockedRevision))
    if not lastAutoLockCapacity.synced or lockedRevision == nil
        or lockedToken == nil then
        trace[#trace + 1] =
            "authoritative locked-state evidence unavailable; no submission"
        return
    end
    if not maxSlots then
        trace[#trace + 1] =
            "authoritative permanent-Echo capacity unavailable; no submission"
        return
    end

    -- "Owned" here needs to be more than Adapter.Owned() -- that reflects
    -- GetGrantedPerks(), a THIS-RUN concept that resets at every level-1
    -- boundary, so an Echo that's simply been sitting in the active saved
    -- loadout since an earlier run (never re-rolled this run) wouldn't show
    -- as owned at all, even though the player unmistakably has it. Copied
    -- into a fresh local table -- never mutate the shared owned.bySpell
    -- that StepRun/Policy.Decide also read this same tick.
    local ownedBySpell = {}
    for id, n in pairs((owned and owned.bySpell) or {}) do ownedBySpell[id] = n end
    local activeIdx = slots and tonumber(slots.activeSlot)
    -- Only a whole native active index in 1..the declared Saved Build range
    -- (the bound the adapter's association writers use) names a Saved Build.
    -- A higher index is a native Wishlist: its row lists desired Echoes, not
    -- owned ones, so it is neither ownership evidence below nor a context for
    -- the destructive unlock, also while Nexus keeps a Saved Build selected.
    local declaredSavedBuilds = slots and (tonumber(slots.maxSlots) or 5) or 5
    local activeRow = activeIdx and activeIdx >= 1 and activeIdx <= declaredSavedBuilds
        and activeIdx == math.floor(activeIdx)
        and slots.bySlot and slots.bySlot[activeIdx]
    trace[#trace + 1] = string.format("active loadout: slot=%s echoes=%s",
        tostring(activeIdx),
        tostring(activeRow and type(activeRow.echoes) == "table" and #activeRow.echoes or "n/a"))
    if activeRow and type(activeRow.echoes) == "table" then
        for _, e in ipairs(activeRow.echoes) do
            local eid = tonumber(e and e.spellId)
            if eid then
                local n = tonumber(e.stacks) or 1
                if n > (tonumber(ownedBySpell[eid]) or 0) then ownedBySpell[eid] = n end
            end
        end
    end

    -- LockPerk is additive and can safely continue during a first run. An
    -- UnlockPerk is different: only allow it while a populated numbered
    -- Saved Build is active AND its association is what produced this
    -- wishlist. Never unlock during activeSlot=0, a death/reset transition,
    -- an unassociated loadout, or a transient slot refresh.
    local unlockContextKey = nil
    if activeIdx and activeIdx > 0 and activeRow
        and type(activeRow.echoes) == "table" and #activeRow.echoes > 0
        and wishlist and wishlist.source == "loadout-association" then
        unlockContextKey = tostring(activeIdx) .. "|"
            .. tostring(LockSlotKey(wishlist, wishlistKey))
    end
    if unlockContextKey ~= autoUnlock.contextKey then
        autoUnlock.contextKey = unlockContextKey
        autoUnlock.contextSince = now
    end
    local canUnlock = unlockContextKey ~= nil and (now - autoUnlock.contextSince) >= 2
    if unlockContextKey ~= nil and not canUnlock then
        RequestAutoLockAt(autoUnlock.contextSince + 2)
    end
    trace[#trace + 1] = string.format("destructive unlock context: %s%s",
        tostring(canUnlock), unlockContextKey and (" (" .. unlockContextKey .. ")")
            or " (no confirmed active Saved Build association)")

    local rows = catalog and catalog.rows
    local function EchoName(id)
        local row = rows and rows[id]
        return (row and row.name) or ("spell " .. tostring(id))
    end
    local function IsStillTarget(id)
        return id and (targets[id] ~= nil or targets[tostring(id)] ~= nil) and true or false
    end
    local function UnlockReplacement(oldId, newId)
        oldId, newId = tonumber(oldId), tonumber(newId)
        if not oldId or not newId or oldId == newId
            or (tonumber(lockedBySpell[oldId]) or 0) <= 0 then
            return false
        end
        -- Never honor a stale/inconsistent replacement pointer by unlocking an
        -- Echo the same committed design still explicitly says it wants.
        if IsStillTarget(oldId) then
            trace[#trace + 1] = "  -> replacement pointer conflicts with another desired target; unlock blocked"
            return false
        end
        if not canUnlock then
            trace[#trace + 1] =
                "  -> replacement is ready, but unlock deferred until a Saved Build association is active and stable"
            return false
        end
        local stillAllowed, actionWhy = AutoAllowed()
        local currentSettings = Store.Settings()
        if not stillAllowed or not currentSettings.autoLockEchoes then
            trace[#trace + 1] = "  -> unlock authorization changed: "
                .. tostring(actionWhy or "AutoLock disabled")
            return false
        end
        local lastAttempt = autoUnlock.cooldown[oldId] or -30
        if (now - lastAttempt) < 10 then return false end
        autoUnlock.cooldown[oldId] = now
        local ok, err = Adapter.UnlockPerk(oldId)
        trace[#trace + 1] = string.format(
            "  -> UnlockPerk(%s) for ready replacement %s: ok=%s err=%s",
            tostring(oldId), tostring(newId), tostring(ok), tostring(err))
        if err ~= "spacing" then
            AppendAutoLockEvent({ action = "unlock", spellId = oldId,
                name = EchoName(oldId), forTarget = newId, forName = EchoName(newId),
                pairing = "replacement", ok = ok and true or false, err = err,
                wishlistKey = LockSlotKey(wishlist, wishlistKey) })
        end
        if ok then
            Print(string.format(
                "|cff4dff80Nexus:|r unlocked %s -- %s is acquired and ready to replace it.",
                EchoName(oldId), EchoName(newId)))
            local removedRecords = tonumber(recordsBySpell
                and recordsBySpell[oldId]) or 1
            lockedBySpell[oldId] = nil
            lockedCount = math.max(0, lockedCount - removedRecords)
            return true
        elseif err ~= "spacing" then
            Print(string.format("|cffff6060Nexus:|r couldn't unlock %s: %s",
                EchoName(oldId), tostring(err)))
        end
        return false
    end

    -- Reconcile every persisted identity before considering a new mutation.
    -- This is what makes /reload and unrelated dirty/fallback work retain the
    -- original lifetime instead of manufacturing a fresh cooldown window.
    local currentRecords = {}
    local outstanding, uncertainTerminal = false, false
    for _, descriptor in ipairs(descriptors) do
        local record = bucket.records[descriptor.baseKey]
        if record and not AutoLockRecordMatches(record, descriptor) then
            trace[#trace + 1] =
                "AutoLock attempt record does not match its target identity"
            return
        end
        if record then
            record = RefreshAutoLockRecord(record, lockedRevision, lockedToken,
                (tonumber(lockedBySpell[descriptor.spellId]) or 0)
                    >= descriptor.copies, now)
            bucket.records[descriptor.baseKey] = record
        end
        currentRecords[descriptor.baseKey] = record
        if record and autoLockStates.waiting[record.state] then
            outstanding = true
        elseif record and record.state == "expired" then
            uncertainTerminal = true
        end
    end

    -- Never sweep every currently-locked Echo just because it is absent from
    -- a momentary wanted set. Replacements remain transactional, and at most
    -- one AutoLock mutation crosses the adapter boundary per evaluation.
    local mutationAttempted = false
    for _, descriptor in ipairs(descriptors) do
        local id = descriptor.spellId
        local replaces
        for _, replacement in ipairs(descriptor.replacements) do
            if replacement ~= id and not IsStillTarget(replacement)
                and (tonumber(lockedBySpell[replacement]) or 0) > 0 then
                replaces = replacement
                break
            end
        end
        local targetCopies = descriptor.copies
        local haveN = tonumber(ownedBySpell[id]) or 0
        local isLocked = (tonumber(lockedBySpell[id]) or 0) >= targetCopies
        local record = currentRecords[descriptor.baseKey]
        trace[#trace + 1] = string.format(
            "target %s (%s): locked=%s owned=%s/%s replaces=%s lifecycle=%s",
            tostring(id), EchoName(id or 0), tostring(isLocked), tostring(haveN),
            tostring(targetCopies),tostring(descriptor.replacementToken),
            tostring(record and record.state or "none"))
        if isLocked then
            -- Fulfilled targets stay in the committed set permanently. They
            -- are desired lock-slot state, not a temporary work queue. If this
            -- target was a replacement and both Echoes are temporarily locked
            -- (because an open slot let the new one lock first), finish the
            -- exact pair by shedding only its explicitly replaced old Echo.
            if replaces and not outstanding and not uncertainTerminal
                and not mutationAttempted then
                UnlockReplacement(replaces, id)
                mutationAttempted = true
            end
        elseif (tonumber(lockedBySpell[id]) or 0) > 0 then
            -- Locked already, with fewer copies than the target. LockPerk
            -- sends only the spellId, and the native journal refuses to lock
            -- an already-locked Echo, so Nexus submits no lock to add copies.
            trace[#trace + 1] =
                "  -> already locked with fewer copies than the target; a lock cannot add copies to its record"
        elseif haveN >= targetCopies then
            -- One lock occupies one more record, whatever its copies.
            if lockedCount + 1 <= maxSlots then
                if not record and not outstanding and not uncertainTerminal
                    and not mutationAttempted then
                    record = NewAutoLockRecord(descriptor, wishlistKey,
                        lockedRevision, lockedToken, now)
                    bucket.records[descriptor.baseKey] = record
                    currentRecords[descriptor.baseKey] = record
                end
                local nextAttemptAt = record and tonumber(record.nextAttemptAt)
                local canAttempt = record and record.state == "prepared"
                    and not outstanding and not uncertainTerminal
                    and not mutationAttempted
                    and (not nextAttemptAt or now >= nextAttemptAt)
                if canAttempt then
                    -- Immediate authorization is re-read after preparation and
                    -- directly before the consequential adapter call.
                    local stillAllowed, actionWhy = AutoAllowed()
                    local currentSettings = Store.Settings()
                    if not stillAllowed or not currentSettings.autoLockEchoes then
                        TransitionAutoLock(record, "superseded",
                            "authorization_changed", now,
                            actionWhy or "authorization_changed")
                        mutationAttempted = true
                    else
                        record.adapterAttempts =
                            (tonumber(record.adapterAttempts) or 0) + 1
                        record.nextAttemptAt = nil
                        local ok, err = Adapter.LockPerk(id)
                        mutationAttempted = true
                        trace[#trace + 1] = string.format(
                            "  -> LockPerk(%s): ok=%s err=%s attempt=%d/%d",
                            tostring(id),tostring(ok),tostring(err),
                            record.adapterAttempts,cadence.autoLockMaxAdapterAttempts)
                        if err ~= "spacing" then
                            AppendAutoLockEvent({ action = "lock", spellId = id,
                                name = EchoName(id),ok = ok and true or false,
                                err = err,wishlistKey = LockSlotKey(wishlist,
                                    wishlistKey),lifecycle=ok and "submitted"
                                    or "rejected" })
                        end
                        if ok then
                            TransitionAutoLock(record, "submitted",
                                "adapter_accepted", now)
                            TransitionAutoLock(record, "awaiting-confirmation",
                                "awaiting_locked_state", now)
                            RequestAutoLockAt(record.expiresAt)
                            outstanding = true
                            Print(string.format(
                                "|cff4dff80Nexus:|r lock request sent for %s; waiting for server confirmation.",
                                EchoName(id)))
                        elseif err == "spacing"
                            and record.adapterAttempts
                                < cadence.autoLockMaxAdapterAttempts
                            and (now + 3) < record.expiresAt then
                            record.reason, record.error = "spacing", "spacing"
                            record.nextAttemptAt = now + 3
                            autoLockLifecycleStats.spacingRetries =
                                autoLockLifecycleStats.spacingRetries + 1
                            CaptureAutoLockLifecycle(record)
                            RequestAutoLockAt(record.nextAttemptAt)
                        else
                            local reason = err == "spacing"
                                and "spacing_bound" or tostring(err or "refused")
                            TransitionAutoLock(record, "rejected", reason, now,
                                reason)
                            if err ~= "spacing" then
                                Print(string.format(
                                    "|cffff6060Nexus:|r couldn't lock %s: %s",
                                    EchoName(id),tostring(err)))
                            end
                        end
                    end
                elseif record and record.state == "expired" then
                    trace[#trace + 1] =
                        "  -> expired identity retained; explicit retry or authoritative change required"
                elseif record and record.state == "rejected" then
                    trace[#trace + 1] =
                        "  -> rejected identity retained; explicit retry or authoritative change required"
                end
            elseif replaces then
                if not outstanding and not uncertainTerminal
                    and not mutationAttempted then
                    UnlockReplacement(replaces, id)
                    mutationAttempted = true
                end
            elseif #descriptor.replacements > 0 then
                trace[#trace + 1] =
                    "  -> paired old Echo is no longer locked; waiting for a free slot/server refresh"
            else
                trace[#trace + 1] =
                    "  -> all lock slots full; no explicit replacement pairing, so nothing destructive was attempted"
            end
        end
    end
end

local function ActionKey(action)
    if type(action) ~= "table" then return "none" end
    return table.concat({
        tostring(action.type or "none"),
        tostring(tonumber(action.spellId) or 0),
        tostring(tonumber(action.index) or 0),
        tostring(action.reason or "none"),
        action.endgame and "1" or "0",
        action.forced and "1" or "0",
    }, ":")
end

local function RecordActionLifecycle(intent, state, reason)
    if type(intent) ~= "table" then return end
    if intent.state ~= state and actionLifecycleStats[state] ~= nil then
        actionLifecycleStats[state] = actionLifecycleStats[state] + 1
    end
    intent.state, intent.lifecycleReason = state, reason
    lastActionLifecycle.state = state
    lastActionLifecycle.actionType = safeTokens.actionTypes[intent.action.type]
        and intent.action.type or "other"
    lastActionLifecycle.reason = tostring(reason or "none")
    lastActionLifecycle.decisionRevision = intent.decisionRevision
    lastActionLifecycle.mutationAttempted = intent.mutationAttempted and true or false
    lastActionLifecycle.preparedAt = intent.preparedAt or 0
    lastActionLifecycle.submittedAt = intent.submittedAt or 0
    lastActionLifecycle.resolvedAt = (state == "prepared" or state == "submitted")
        and 0 or GetTime()
    do
        local recorder = Nexus.RollRecorder
        if recorder and intent.decisionId then
            local prepared = intent.action
            recorder.Intent(intent.decisionId, state, reason, {
                elapsed = GetTime() - (intent.preparedAt or GetTime()),
                mutation = intent.mutationAttempted and true or false,
                type = prepared and prepared.type, index = prepared and prepared.index,
                spellId = prepared and prepared.spellId })
        end
    end
end

local function FinishActionIntent(state, reason, keepBlocking)
    local intent = actionIntent
    if not intent then return end
    RecordActionLifecycle(intent, state, reason)
    if not keepBlocking then actionIntent = nil end
end

local function ResolveActionIntent(board)
    local intent = actionIntent
    if not intent then return end
    -- Sent before a loading screen and unresolved at its start: a board read
    -- after it (missing, changed or the same) and elapsed time are not its
    -- result. It stays unresolved and AutoAllowed holds every automatic
    -- action until new player input, a run boundary or, for a Take, its own
    -- grant (DispatchLevelStep) ends it.
    if intent.crossedWorld then return end
    -- A tracked Take (its Select's local ordinal) has one supported result:
    -- the adapter's exact settlement of that Select ("proven"). A board that
    -- moved on or went away is not it: the Take is recorded as uncertain and
    -- released (so the next decision is prepared at the normal beat), and
    -- actionHold.select.take keeps it, so that a later exact grant is recorded
    -- as its result (SelectPoll). The adapter keeps its own Select tracking
    -- either way. Freeze, Banish and Reroll keep their board-change result.
    -- answeredGone: the game answered it and publishes another choice, so the
    -- same cards again are a new offer, not the choice this Take blocks.
    local outcome, answeredGone
    if intent.action.type == "take" and intent.selectOrdinal and Adapter.SelectOutcome then
        outcome, answeredGone = Adapter.SelectOutcome(intent.selectOrdinal)
    end
    local sent = intent.state == "submitted" or intent.state == "uncertain"
    if outcome == "refused" and (sent or intent.state == "expired") then
        -- The client's own refused result. That choice stays blocked, as after
        -- a Take the client refuses at once, until the game publishes another.
        FinishActionIntent("rejected", "refused", true)
        sent = false
    end
    if type(board) ~= "table" or board.signature ~= intent.boardSignature
        or answeredGone then
        local gone = type(board) ~= "table"
        if intent.state == "prepared" then
            FinishActionIntent("superseded", gone and "board_unavailable_before_submit"
                or "board_changed_before_submit", false)
        elseif outcome == "proven" and (sent or intent.state == "expired") then
            FinishActionIntent("confirmed", "grant_observed", false)
        elseif outcome and sent then
            if outcome == "unresolved" then actionHold.select.take = intent end
            FinishActionIntent("uncertain", gone and "board_cleared" or "board_transition", false)
        elseif outcome and intent.state == "expired" then
            if outcome == "unresolved" then actionHold.select.take = intent end
            actionIntent = nil
        elseif sent then
            FinishActionIntent("confirmed", gone and "board_cleared" or "board_transition", false)
        else
            actionIntent = nil
        end
        return
    end
    local now = GetTime()
    if outcome == "proven" and (sent or intent.state == "expired") then
        -- Its exact grant on an unchanged board: the observed result. The
        -- unchanged board stays blocked, as after any answered Take here.
        FinishActionIntent("confirmed", "grant_observed", true)
    elseif intent.state == "submitted" then
        -- A Take whose client latch cleared on the same board is uncertain:
        -- not refused and not granted. The adapter keeps that Select in
        -- flight (phase "grant") until its exact grant, so InFlight alone no
        -- longer shows the clear.
        local _, phase, ownSpell = nil, nil, nil
        if Adapter.SelectUnresolved then _, phase, ownSpell = Adapter.SelectUnresolved() end
        if now >= (intent.expiresAt or math.huge) then
            FinishActionIntent("expired", "confirmation_timeout", true)
        elseif not Adapter.InFlight() or (phase == "grant"
            and intent.action.type == "take"
            and ownSpell == tonumber(intent.action.spellId)) then
            FinishActionIntent("uncertain", "latch_cleared_same_board", true)
        end
    elseif intent.state == "uncertain"
        and now >= (intent.expiresAt or math.huge) then
        FinishActionIntent("expired", "confirmation_timeout", true)
    end
end

local function PrepareActionIntent(board, action)
    actionDecisionRevision = actionDecisionRevision + 1
    local copy = {
        type=action.type,spellId=tonumber(action.spellId),
        index=tonumber(action.index),reason=action.reason,
        endgame=action.endgame and true or false,
        forced=action.forced and true or false,
    }
    local targetSpellId = copy.spellId
    if not targetSpellId and copy.index and board.cards[copy.index] then
        targetSpellId = tonumber(board.cards[copy.index].spellId)
    end
    local now = GetTime()
    actionIntent = {
        boardSignature=board.signature,
        boardIdSignature=board.idSignature,
        action=copy,actionKey=ActionKey(copy),
        targetSpellId=targetSpellId,
        decisionRevision=actionDecisionRevision,
        decisionId=(actionHold.rolling.sig == board.signature)
            and actionHold.rolling.decisionId or nil,
        preparedAt=now,readyAt=now + cadence.actionIntentBeat,
        mutationAttempted=false,state="idle",
        -- The session pause transition count when it was decided: a Pause
        -- (even with a Resume before the next turn) supersedes it.
        pauseEpoch=Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0,
    }
    RecordActionLifecycle(actionIntent, "prepared", "intent_beat")
    RequestStepAt(actionIntent.readyAt)
    return actionIntent
end

local function PreauthorizeActionIntent(intent, settings)
    if not intent or intent.state ~= "prepared" then
        return false, "intent_not_prepared"
    end
    -- Decided before a session pause (issue #171): never submitted later.
    -- Only this unsubmitted intent ends; a fresh decision follows.
    local pause = Nexus.SessionPause
    if pause and (pause.IsPaused() or pause.Status().epoch ~= intent.pauseEpoch) then
        FinishActionIntent("superseded", "session_pause", false)
        RequestStepAt(GetTime() + cadence.poll)
        return false, "session_pause"
    end
    if GetTime() < (intent.readyAt or math.huge) then
        RequestStepAt(intent.readyAt)
        return false, "intent_beat"
    end
    local allowed, reason = MeasurePhase("preauthorize", AutoAllowed)
    if not (allowed and settings.autoPick) then
        actionLifecycleStats.preauthFailed =
            actionLifecycleStats.preauthFailed + 1
        FinishActionIntent("superseded", "authorization_changed", false)
        return false, reason or "authorization_changed"
    end
    if MeasurePhase("preauthorize", Adapter.InFlight) then
        RequestStepAt(GetTime() + cadence.poll)
        return false, "adapter_in_flight"
    end
    local fresh = MeasurePhase("preauthorize", Adapter.Board)
    if not fresh or fresh.signature ~= intent.boardSignature then
        actionLifecycleStats.preauthFailed =
            actionLifecycleStats.preauthFailed + 1
        FinishActionIntent("superseded", "board_changed_before_submit", false)
        RequestStepAt(GetTime() + cadence.poll)
        return false, "board_changed_before_submit"
    end
    local action = intent.action
    if (action.type == "freeze" and settings.autoFreeze == false)
        or (action.type == "reroll" and settings.autoReroll == false)
        or (action.type == "banish" and settings.autoBanish == false) then
        FinishActionIntent("superseded", "action_setting_disabled", false)
        return false, "action_setting_disabled"
    end
    if action.type == "take" then
        local found = false
        for i = 1, #fresh.cards do
            if fresh.cards[i].spellId == action.spellId then found = true; break end
        end
        if not found then
            actionLifecycleStats.preauthFailed =
                actionLifecycleStats.preauthFailed + 1
            FinishActionIntent("superseded", "target_changed_before_submit", false)
            return false, "target_changed_before_submit"
        end
    elseif action.type == "banish" or action.type == "freeze" then
        local card = action.index and fresh.cards[action.index]
        if not card or tonumber(card.spellId) ~= intent.targetSpellId then
            actionLifecycleStats.preauthFailed =
                actionLifecycleStats.preauthFailed + 1
            FinishActionIntent("superseded", "target_changed_before_submit", false)
            return false, "target_changed_before_submit"
        end
    end
    -- A leveling intent: mode, autoPick, live level, the fresh board's
    -- winner (identity, index AND observed rarity: the signature omits
    -- rarity) and the known-unassigned target, read again.
    if intent.leveling then
        local why = actionHold.LevelingRecheck(intent, fresh)
        if why then
            actionLifecycleStats.preauthFailed =
                actionLifecycleStats.preauthFailed + 1
            -- Only this captured intent: one a reentrant read already
            -- superseded (or replaced) keeps its own lifecycle record.
            if actionIntent == intent then FinishActionIntent("superseded", why, false) end
            RequestStepAt(GetTime() + cadence.poll)
            return false, why
        end
    end
    -- The reads above can run other code: a Pause, or a Pause and Resume,
    -- since this intent was decided still supersedes it.
    if pause and (pause.IsPaused() or pause.Status().epoch ~= intent.pauseEpoch) then
        FinishActionIntent("superseded", "session_pause", false)
        RequestStepAt(GetTime() + cadence.poll)
        return false, "session_pause"
    end
    return true
end

local function MarkIntentSubmitted(intent)
    intent.mutationAttempted = true
    intent.submittedAt = GetTime()
    intent.expiresAt = intent.submittedAt + cadence.actionConfirmTimeout
    RecordActionLifecycle(intent, "submitted", "adapter_accepted")
    RequestStepAt(intent.expiresAt)
end

-- Optional "Auto-pick while leveling" (settings.autoPickLeveling): fields of
-- actionHold, not locals (New is at Lua 5.1's 200-local ceiling). Authority
-- is the exact opt-in, a compiled advisor plan with no Wishlist and the
-- adapter's positive known-unassigned projection; master Auto, the exact
-- autoPick permission and every existing gate still apply in StepRun and
-- PreauthorizeActionIntent. A thrown or malformed read grants nothing.
actionHold.LevelingAssignment = function()
    if type(Adapter.AssignedWishlist) ~= "function" then return nil, "assignment unreadable" end
    local ok, a = pcall(Adapter.AssignedWishlist)
    if not ok or type(a) ~= "table" then return nil, "assignment unreadable" end
    if a.knownUnassigned ~= true or type(a.unassignedKey) ~= "string" then
        return nil, "no Wishlist is not positively known (" .. tostring(a.state) .. ")"
    end
    return a.unassignedKey
end
actionHold.LevelingAuthority = function(plan, static, settings)
    if type(settings) ~= "table" or settings.autoPickLeveling ~= true then return nil, "off" end
    if type(plan) ~= "table" or plan.advisorOnly ~= true
        or type(static) ~= "table" or static.wishlist ~= nil then return nil, "wishlist" end
    if not (Policy.LevelingLevel and Policy.DecideLevelingRarity) then
        return nil, "selector unavailable"
    end
    return actionHold.LevelingAssignment()
end
-- Every fact a prepared leveling intent was decided on, read again: nil when
-- all still hold, else the refusing reason. `fresh` is the board to re-run the
-- whole-board choice on: preauthorization's read, or Adapter.Take's own FINAL
-- read (R2-SPEC-02). The reads that can run other code come first (settings,
-- level, horizon, assignment, Orb gate, level again); the final authority
-- after them is memory only and cannot change while it is checked
-- (R2-SPEC-01): master Auto, this exact prepared intent, pause, world holds.
actionHold.LevelingRecheck = function(intent, fresh)
    local lv = type(intent) == "table" and intent.leveling or nil
    if type(lv) ~= "table" then return "leveling_intent_invalid" end
    local settings = Store.Settings()
    if type(settings) ~= "table" or settings.autoPickLeveling ~= true
        or settings.autoPick ~= true then
        return "leveling_setting_changed"
    end
    local okLevel, level = pcall(Adapter.Level)
    if not okLevel or not Policy.LevelingLevel(level) then return "leveling_level_changed" end
    if fresh ~= nil then
        local okH, horizon = pcall(Adapter.Horizon)
        local again = Policy.DecideLevelingRarity({board = fresh, level = level,
            horizon = okH and horizon or nil, ordinaryBoardAllowed = true})
        if again.type ~= "take" or again.index ~= lv.index
            or again.spellId ~= lv.spellId or again.quality ~= lv.quality then
            return "leveling_offer_changed"
        end
    end
    -- Ownership readiness (R4C): current-run synchronized ownership, as the
    -- Wishlist planner requires. Adapter.Take additionally needs a readable
    -- exact granted baseline, since this flag can outlive a later nil read.
    local okOwned, ownedNow = pcall(Adapter.Owned)
    if not okOwned or type(ownedNow) ~= "table" or ownedNow.synced ~= true then
        return "leveling_owned_unsynced"
    end
    if actionHold.LevelingAssignment() ~= lv.key then return "leveling_assignment_changed" end
    if type(Adapter.OrdinaryBoardAllowed) == "function" then
        local okGate, gate = pcall(Adapter.OrdinaryBoardAllowed)
        if not okGate or gate ~= true then return "leveling_orb_gate_changed" end
    end
    local okFinal, finalLevel = pcall(Adapter.Level)
    if not okFinal or not Policy.LevelingLevel(finalLevel) then return "leveling_level_changed" end
    return actionHold.LevelingFinal(intent)
end
-- Memory only: nothing here calls out, so a callback during any earlier read
-- (Auto OFF, a supersede, a loading screen, a pause, the mode or autoPick
-- turned off) is seen. Adapter.Take calls it again (expect.final) after its
-- own last service reads, right before the native Select.
actionHold.LevelingFinal = function(intent)
    if type(intent) ~= "table" or type(intent.leveling) ~= "table" then return "leveling_intent_invalid" end
    local final = Store.Settings()
    if type(final) ~= "table" or final.autoPickLeveling ~= true or final.autoPick ~= true then
        return "leveling_setting_changed"
    end
    if actionIntent ~= intent or intent.state ~= "prepared" then return "leveling_intent_superseded" end
    if sched.autoEnabled ~= true then return "authorization_changed" end
    local pause = Nexus.SessionPause
    if pause and (pause.IsPaused() or pause.Status().epoch ~= intent.pauseEpoch) then
        return "session_pause"
    end
    if actionHold.worldLeaving or actionHold.worldPending ~= nil
        or actionHold.worldSettleUntil ~= nil then
        return "leveling_world_hold"
    end
    if GetTime() < (tonumber(actionHold.externalUntil) or 0) then return "user acting" end
    return nil
end
-- Souvenir reveal (Adapter.RevealMemory). verify: decided again on fresh
-- reads (the Wishlist plan probed again, the board, rolled and locked
-- ownership, level and horizon); it must still be this souvenir's reveal.
-- It may call out. final: memory only, the same authority as LevelingFinal
-- without the leveling mode: master Auto, the exact autoPick, this prepared
-- intent, no pause, no world hold, no player action.
actionHold.RevealVerify = function(intent)
    if type(intent) ~= "table" or type(intent.action) ~= "table" then return false end
    local okS, static = pcall(StaticContext, true)
    if not okS or type(static) ~= "table" or type(static.plan) ~= "table"
        or static.plan.advisorOnly then return false end
    local okB, fresh = pcall(Adapter.Board)
    if not okB or type(fresh) ~= "table" or fresh.signature ~= intent.boardSignature then return false end
    local okO, owned = pcall(Adapter.Owned)
    if not okO or type(owned) ~= "table" or owned.synced ~= true then return false end
    local locked = nil
    if Adapter.LockedOwned then
        local okL, l = pcall(Adapter.LockedOwned)
        if not okL then return false end
        locked = l
    end
    local okLevel, level = pcall(Adapter.Level)
    local okH, horizon = pcall(Adapter.Horizon)
    local okD, again = pcall(Policy.Decide, {board = fresh, owned = owned, locked = locked,
        plan = static.plan, catalog = static.catalog, level = okLevel and level or nil,
        horizon = okH and horizon or nil, ordinaryBoardAllowed = true,
        params = DefaultProfile.params, charges = {}, rollingPolicy = actionHold.rolling.inForce})
    return okD and type(again) == "table" and again.type == "reveal"
        and tonumber(again.spellId) == intent.action.spellId
end
actionHold.RevealFinal = function(intent)
    local settings = Store.Settings()
    if type(settings) ~= "table" or settings.autoPick ~= true then return false end
    if actionIntent ~= intent or intent.state ~= "prepared" then return false end
    if sched.autoEnabled ~= true then return false end
    local pause = Nexus.SessionPause
    if pause and (pause.IsPaused() or pause.Status().epoch ~= intent.pauseEpoch) then return false end
    if actionHold.worldLeaving or actionHold.worldPending ~= nil
        or actionHold.worldSettleUntil ~= nil then return false end
    if GetTime() < (tonumber(actionHold.externalUntil) or 0) then return false end
    return true
end


-- The adapter's later-frame settle refusal (GameAdapter A.SETTLE_REASON):
-- nothing was sent and the choice only needs a later frame, so the intent is
-- superseded and decided again; never kept as a rejected hold.
local function SettleRefused(err)
    return err ~= nil and Adapter.SETTLE_REASON ~= nil and err == Adapter.SETTLE_REASON
end
local function StepRun(level, plan, slots, owned, flags, disabledLevers, static,
    locked)
    local settings = Store.Settings()
    local catalog = static.catalog
    local board = MeasurePhase("board", Adapter.Board)
    lastStepContext.boardPresent = board ~= nil
    ResolveActionIntent(board)
    if not board then
        do
            local recorder, rolling = Nexus.RollRecorder, actionHold.rolling
            if recorder and rolling.decisionId then
                rolling.decisionId, rolling.sig = nil, nil
                recorder.After({ basis = "board_cleared", owned = owned })
            end
        end
        -- A loading-screen hold keeps its reason visible without a board.
        local heldOk, heldWhy = true, nil
        if sched.autoEnabled and actionHold.worldPending then
            heldOk, heldWhy = AutoAllowed()
        end
        -- An overdue own Select holds between boards too (memory only).
        local selectWait, _, _, selectOverdue = actionHold.SelectWait()
        if not (sched.autoEnabled and selectOverdue) then selectWait = nil end
        SetStatus(not heldOk and ("auto paused: " .. tostring(heldWhy))
            or selectWait and ("waiting: " .. selectWait)
            or "waiting for board")
        local preparePerformance, prepareStarted = BeginPhase("overlayPrepare")
        local model = { status = statusLine, cards = {}, recommendation = "",
            progress = BuildProgress(plan, owned, slots, catalog,
                nil, nil, static, locked),
            -- The selection, as on the board path: a hold is shown in the
            -- status line, never as a button that reads OFF.
            auto = sched.autoEnabled,
            paused = nil,
            version = Nexus.VERSION }
        model.effective = {}
        model.effective.state, model.effective.reason, model.effective.hold =
            actionHold.Effective()
        if sched.autoEnabled then
            -- Between boards the same pause stays visible (read-only gate),
            -- and so does a wait that is not a normal short answer.
            local gateOk, gateWhy = true, nil
            if Adapter.OrdinaryBoardAllowed then gateOk, gateWhy = Adapter.OrdinaryBoardAllowed() end
            if not heldOk then model.paused = tostring(heldWhy)
            elseif not gateOk then model.paused = tostring(gateWhy)
            elseif selectWait then model.paused = selectWait
            elseif model.effective.hold then model.paused = model.effective.reason end
        end
        -- Display only (Panel.RandomRollShown, the no-Wishlist line): between
        -- boards Auto-pick by rarity is what picks next while its authority and level
        -- hold, owned Echoes are synchronized, Auto and the exact autoPick
        -- are on and nothing above or the session pause holds it. Read by no
        -- gate, intent or action; it grants and changes nothing.
        if sched.autoEnabled and not model.paused and settings.autoPick == true
            and not (Nexus.SessionPause and Nexus.SessionPause.IsPaused())
            and type(owned) == "table" and owned.synced == true
            and actionHold.LevelingAuthority(plan, static, settings)
            and Policy.LevelingLevel(level) then
            model.randomRoll = true
        end
        if Nexus.OrbGuidance then
            model.orbGuidance = Nexus.OrbGuidance.Project(Nexus.OrbGuidance.Observe(
                model.progress, (actionIntent and (actionIntent.state == "submitted"
                or actionIntent.state == "uncertain" or actionIntent.state == "expired")
                and actionIntent.state or nil),
            plan and not plan.advisorOnly, {skipHorizon = actionHold.worldLeaving == true}))
        end
        FinishPhase(preparePerformance, "overlayPrepare", prepareStarted)
        MeasurePhase("overlayRender", RenderPanel, model)
        return
    end

    if refusedBanishSig and refusedBanishSig ~= board.signature then
        refusedBanishSig = nil
    end
    if refusedRerollSig and refusedRerollSig ~= board.signature then
        refusedRerollSig = nil
    end

    if arm.targetSlot and not arm.confirmed then
        arm.boardsSinceArm = arm.boardsSinceArm + 1
        if board.guaranteedIndex then
            arm.confirmed = true
            SetStatus("armed (guaranteed queue live)")
        elseif arm.boardsSinceArm >= 3 then
            SetStatus("Activate did not guarantee -- treating as unarmed")
        end
    end

    WatchRerollHold(board)
    SelfCheckDisable(board, disabledLevers, catalog)

    local currentGuaranteedId = nil
    if board.guaranteedIndex and board.cards[board.guaranteedIndex] then
        currentGuaranteedId = tonumber(board.cards[board.guaranteedIndex].spellId)
    end
    local currentBracket = RerollBracket(level)
    if currentBracket ~= fillerFishState.bracket then
        fillerFishState.bracket = currentBracket
        fillerFishState.bracketSpent = 0
        fillerFishState.consecutive = 0
        fillerFishState.guaranteedId = currentGuaranteedId
    elseif currentGuaranteedId ~= fillerFishState.guaranteedId then
        fillerFishState.guaranteedId = currentGuaranteedId
        fillerFishState.consecutive = 0
    end

    local preparePerformance, prepareStarted = BeginPhase("boardPrepare")
    local activeRow = ActiveSlotRow(slots)
    -- No guaranteed future Echo rolls: the active saved row, verified or not,
    -- supplies no predicted offers and selects no planner. Its verification
    -- stays identity and ownership evidence for the owners that need it.
    local queue = {entries={}}
    local charges = Adapter.Charges()
    local horizon = Adapter.Horizon()
    -- Rolling policy selector. It is read every decision but takes effect only
    -- while no action intent exists, so a policy change never clears, replays
    -- or re-decides an unresolved intent.
    do
        local rolling = actionHold.rolling
        rolling.requested = settings.rollingPolicy
        if not rolling.set or actionIntent == nil then
            if rolling.set and rolling.inForce ~= rolling.requested then
                rolling.switches = rolling.switches + 1
                if Nexus.RollRecorder then
                    Nexus.RollRecorder.Boundary("policy", tostring(rolling.inForce or "default")
                        .. ">" .. tostring(rolling.requested or "default"))
                end
            end
            rolling.set, rolling.inForce = true, rolling.requested
        end
    end
    -- The ordinary-board gate and its own reason, read once: a planner wait
    -- then says why (for example "orb state not yet known"), not a generic
    -- Orb sentence.
    local ordinaryGate = {true}
    if Adapter.OrdinaryBoardAllowed then ordinaryGate = {Adapter.OrdinaryBoardAllowed()} end
    local state = {
        board = board, owned = owned, locked = locked, charges = charges, plan = plan,
        rollingPolicy = actionHold.rolling.inForce,
        ordinaryBoardAllowed = ordinaryGate[1], ordinaryWhy = ordinaryGate[2],
        allowReroll = settings.autoReroll ~= false,
        allowFreeze = settings.autoFreeze ~= false,
        activeEchoes = activeRow and activeRow.echoes or {},
        queue = queue, flags = flags, level = level, catalog = catalog,
        horizon = horizon,
        canFreeze = settings.autoFreeze ~= false and (level < 80
            or (type(horizon) == "number" and horizon > 1))
            and (frozeThisBoard ~= board.signature),
        -- No draw-support list: Policy.Decide routes every ordinary board to
        -- EchoWeaver, which never reads it; only the historical scoring path
        -- did. Building it walked the whole Echo catalog per new board
        -- (measured 0.5 ms at 2090 rows) for nothing.
        params = DefaultProfile.params,
        allowBanish = settings.autoBanish ~= false,
        searchRefused = {
            banish = refusedBanishSig == board.signature,
            reroll = settings.autoReroll == false or refusedRerollSig == board.signature,
        },
        rerollBudget = {
            consecutive = fillerFishState.consecutive,
            -- Bracket 1 (RerollBracket above) spans levels 1-34 and the
            -- 4-reroll budget below is meant to be rationed across that
            -- whole span for ONE continuous attempt. fillerFishState is
            -- deliberately reset on every run boundary (see its
            -- declaration above), so repeated early deaths/restarts each
            -- grant a full fresh allowance -- fine deep into a run, but
            -- confirmed live 2026-08-01 to compound badly when death
            -- keeps happening at level 1-10: the same thin, mostly
            -- level-ineligible pool gets fished again and again on a full
            -- budget every time. Shrink the allowance itself for that
            -- narrow band rather than touch the reset semantics.
            consecutiveLimit = (level <= 10) and 2 or 3,
            bracketSpent = fillerFishState.bracketSpent,
            bracketLimit = (level <= 10) and 2 or 4,
            -- Preserve a late-run reserve while several brackets remain.
            -- At 78-80 unused charges have no future value.
            reserve = (level >= 78) and 0 or 5,
        },
    }
    FinishPhase(preparePerformance, "boardPrepare", prepareStarted)
    local action = MeasurePhase("policy", Policy.Decide, state)
    -- Optional leveling pick: only where the planner waits with no Wishlist
    -- and the adapter positively knows nothing is assigned. Any assigned
    -- Wishlist (fulfilled included) keeps the planner's decision.
    local levelingKey = nil
    if action.type == "wait" and settings.autoPickLeveling == true then
        local key, why = actionHold.LevelingAuthority(plan, static, settings)
        if key and Policy.LevelingLevel(level)
            and not (type(owned) == "table" and owned.synced == true) then
            -- Unsynchronized ownership is not "owns nothing": wait, as the
            -- Wishlist planner does (R4C).
            action.reason = "Auto-pick by rarity waits: owned Echoes not synchronized"
        elseif key and Policy.LevelingLevel(level) then
            action = Policy.DecideLevelingRarity(state)
            if action.type == "take" then levelingKey = key end
        elseif why ~= "off" and why ~= "wishlist" then
            action.reason = "Auto-pick by rarity waits: "
                .. tostring(why or "level is not 2 to 79")
        end
    end
    actionHold.rolling.lastPolicy = action.policyId
    actionHold.rolling.lastFallback = action.fallbackReason

    -- ------------------------------------------------------------------
    -- Decision log (manual-training data). One entry per fresh board:
    -- everything needed to replay the decision offline, plus whatever
    -- the USER manually clicked on that board. Lives in SavedVariables
    -- (NexusDB.decisionLog) -- persists on /reload or logout.
    -- ------------------------------------------------------------------
    do
        local logs = Nexus.DiagnosticLogs
        -- Attach any pending user action to the PREVIOUS entry BEFORE
        -- creating this tick's new one. See file header note above.
        local ua = Adapter.ConsumeUserAction and Adapter.ConsumeUserAction()
        if ua and logs and type(logs.UpdateLast) == "function" then
            logs.UpdateLast("decision", function(e)
                e.user = type(e.user) == "table" and e.user or {}
                e.user[#e.user + 1] = { kind = ua.kind, arg = ua.arg }
            end)
        end
        if lastLoggedSig ~= board.signature then
            lastLoggedSig = board.signature
            do
                -- Automatic local record (core/RollRecorder.lua): the previous
                -- decision's first observation, then this decision. Observation
                -- only; it never blocks or changes the action below.
                local recorder, rolling = Nexus.RollRecorder, actionHold.rolling
                if recorder then
                    if not rolling.sessionMarked then
                        rolling.sessionMarked = true
                        recorder.Boundary("session", "")
                    end
                    recorder.After({ basis = "next_board", board = board, owned = owned, charges = charges })
                    rolling.decisionId = recorder.Decision({
                        state = state, action = action, board = board, owned = owned,
                        locked = locked, plan = plan, catalog = catalog, level = level,
                        horizon = horizon, charges = charges, disabledLevers = disabledLevers,
                        activeSlot = slots and slots.activeSlot or 0,
                        catalogRevision = CatalogRevision() })
                    rolling.sig = board.signature
                end
            end
            local entry = {
                t = date and date("%H:%M:%S") or "",
                level = level,
                horizon = horizon,
                gIndex = board.guaranteedIndex,
                charges = { b = charges.banish, r = charges.reroll,
                            f = charges.freeze, ok = charges.trustworthy },
                proposal = { type = action.type, spellId = action.spellId,
                             index = action.index, reason = action.reason,
                             endgame = action.endgame },
                cards = {},
                pending = (function()
                    local out = {}
                    local total = #(queue.entries or {})
                    for qi = 1, math.min(12, total) do
                        local qe = queue.entries[qi]
                        if type(qe) == "table" and qe.family then
                            out[#out + 1] = tostring(qe.family)
                                .. (qe.wanted and "*" or "")
                        end
                    end
                    if total > 12 then out[#out + 1] = "...+" .. tostring(total - 12) end
                    return table.concat(out, ",")
                end)(),
                run = save.auditRunId,
                activeSlot = slots and slots.activeSlot or 0,
                queueN = #(queue.entries or {}),
                queueHead = (function()
                    local out = {}
                    for qi = 1, math.min(8, #(queue.entries or {})) do
                        local qe = queue.entries[qi]
                        if type(qe) == "table" then
                            out[#out + 1] = {
                                id = tonumber(qe.spellId) or 0,
                                fam = tostring(qe.family or ""),
                                wished = qe.wanted and true or false,
                            }
                        end
                    end
                    return out
                end)(),
            }
            for i = 1, #board.cards do
                local c = board.cards[i]
                local row = catalog.rows[c.spellId]
                local fam = c.family
                entry.cards[i] = {
                    id = c.spellId,
                    name = row and row.name or ("spell " .. tostring(c.spellId)),
                    fam = tostring(fam),
                    cardQ = c.quality,
                    catQ = row and row.quality,
                    maxStack = row and row.maxStack,
                    g = c.isGuaranteed or nil,
                    frozen = (c.isFrozen or c.isCarried or c.justFrozen) or nil,
                    wished = (plan.wishedFamilies and fam
                        and plan.wishedFamilies[fam]) and true or false,
                    wishQ = Model.EffectiveWishedQuality
                        and Model.EffectiveWishedQuality(plan, catalog, fam,
                            (owned and owned.byFamily and fam and owned.byFamily[fam]) or 0,
                            owned and owned.bySpell) or nil,
                    owned = (owned and owned.byFamily and fam
                        and owned.byFamily[fam]) or 0,
                    delta = action.deltas and action.deltas[i],
                    ann = action.annotations and action.annotations[i],
                }
            end
            if logs and type(logs.Append) == "function" then
                logs.Append("decision", entry)
            end

            if save.auditRunStarted ~= save.auditRunId then
                save.auditRunStarted = save.auditRunId
                local slotCounts = activeRow and FamilyCountsFromEchoes(activeRow.echoes, catalog) or {}
                local exact = {}
                for _, ae in ipairs((activeRow and activeRow.echoes) or {}) do
                    exact[#exact + 1] = {
                        id = tonumber(ae.spellId) or 0,
                        fam = tostring(ae.family or ""),
                        q = tonumber(ae.quality) or -1,
                        n = tonumber(ae.stacks) or 1,
                    }
                end
                AppendAudit("RUN_START", {
                    level = level,
                    activeSlot = slots and slots.activeSlot or 0,
                    wishlist = (static.wishlist and static.wishlist.name) or "",
                    incumbent = WishedCounts(slotCounts, plan),
                    exact = exact,
                })
            end
        end
    end

    -- render (bridge display names onto the copies -- Readout is id-blind)
    local overlayPerformance, overlayStarted = BeginPhase("overlayPrepare")
    local cardLines = {}
    for i = 1, #board.cards do
        local card = board.cards[i]
        local row = catalog.rows[card.spellId]
        card.name = row and row.name or nil
        cardLines[#cardLines + 1] = {
            text = Readout.CardLine(card,
                action.annotations and action.annotations[i],
                action.deltas and action.deltas[i]),
            highlight = (action.type == "take"
                and board.cards[i].spellId == action.spellId),
            -- Display only: the card offers the Echo the recommendation
            -- freezes (Readout.FreezeCard names one only when exactly one
            -- card does). It grants and requests nothing.
            freeze = (action.type == "freeze"
                and board.cards[i].spellId == action.spellId) or nil,
            -- The whole name and own quality the line was written from, so
            -- the offer cards never read a quality from the text.
            facts = Readout.CardFacts and Readout.CardFacts(card) or nil,
            -- Display only: the Policy's own annotation code for this card,
            -- the same value the line above was written from, so the panel
            -- words a card's status from the code and never from the
            -- line's text. A card without a code carries none. It is read
            -- by no gate, intent or action; it grants and changes nothing.
            annotation = action.annotations and action.annotations[i] or nil,
        }
    end
    local okAuto, autoWhy = MeasurePhase("preauthorize", AutoAllowed)
    -- An own Select that outlived its normal answer window holds every
    -- action (adapter in flight) even when this gate passes, for example
    -- after Auto off and on: the HUD must not present that as acting.
    local selectWait, _, _, selectOverdue = actionHold.SelectWait()
    if not selectOverdue then selectWait = nil end
    local recommendation = action.reason or action.type or ""
    if type(action.steps) == "table" and #action.steps > 0 then
        local lines = {}
        for si, step in ipairs(action.steps) do
            local row = step.spellId and catalog.rows[step.spellId]
            local label = step.type == "freeze" and "Freeze"
                or step.type == "take" and "Take"
                or tostring(step.type)
            lines[#lines + 1] = string.format("%d. %s %s",
                si, label, row and row.name or ("spell " .. tostring(step.spellId or "?")))
        end
        recommendation = table.concat(lines, "\n")
    end
    local panelModel = {
        status = statusLine,
        cards = cardLines,
        progress = BuildPanelProgress(plan, owned, slots, catalog, static,
            locked),
        level = level,
        recommendation = recommendation,
        auto = sched.autoEnabled,
        -- Auto stays ON; this only says it is not acting now, and why.
        paused = sched.autoEnabled and (not okAuto and tostring(autoWhy)
            or selectWait) or nil,
        version = Nexus.VERSION,
        -- The compact charges row of the manual (Auto OFF) recommendation:
        -- a display copy of the charges this decision already read above
        -- (no second read; Adapter.Charges reconciles a ledger). Unreported
        -- counts stay unknown (arrived=false) and untrusted ones estimated
        -- (trustworthy=false). With Auto ON Nexus spends them itself and the
        -- panel is unchanged; renders without a board carry none.
        charges = (not sched.autoEnabled and type(charges) == "table") and {
            banish = charges.banish, reroll = charges.reroll, freeze = charges.freeze,
            trustworthy = charges.trustworthy, arrived = charges.arrived,
        } or nil,
    }
    panelModel.effective = {}
    panelModel.effective.state, panelModel.effective.reason, panelModel.effective.hold =
        actionHold.Effective()
    -- A wait that is not a normal short answer (an uncertain, expired or
    -- refused action on this board, a pending flag Nexus does not track, an
    -- overdue own Select) is named as that wait, never shown as acting. The
    -- normal answer window of a sent action keeps the active heading.
    if sched.autoEnabled and not panelModel.paused and panelModel.effective.hold then
        panelModel.paused = panelModel.effective.reason
    end
    -- Display only (Panel.RandomRollShown, the no-Wishlist line): this board's
    -- Take is Auto-pick by rarity's own (levelingKey), Auto and the exact autoPick are
    -- on and nothing above pauses or holds it. Read by no gate, intent or
    -- action; it grants and changes nothing.
    if levelingKey and sched.autoEnabled and settings.autoPick == true
        and not panelModel.paused then
        panelModel.randomRoll = true
    end
    if Nexus.OrbGuidance then
        panelModel.orbGuidance = Nexus.OrbGuidance.Project(Nexus.OrbGuidance.Observe(
            panelModel.progress, (actionIntent and (actionIntent.state == "submitted"
                or actionIntent.state == "uncertain" or actionIntent.state == "expired")
                and actionIntent.state or nil),
            plan and not plan.advisorOnly, {horizon = horizon, horizonKnown = true}))
    end
    FinishPhase(overlayPerformance, "overlayPrepare", overlayStarted)
    MeasurePhase("overlayRender", RenderPanel, panelModel)

    -- pacing: decide, show intent, act after a short beat
    if action.type == "wait" then
        if actionIntent and actionIntent.boardSignature == board.signature
            and actionIntent.state == "prepared" then
            FinishActionIntent("superseded", "policy_wait", false)
        end
        SetStatus(action.reason == "advisor"
            and "No wishlist set -- advisor only" or ("waiting: " .. tostring(action.reason)))
        -- A choice not yet settled (Adapter.Board revealSettling): decide
        -- again when it can be actionable (Adapter.ChoiceSettleDueAt: the end
        -- of its settle period, then the next frame), never later than the
        -- poll pace. Pacing only; the adapter still decides admission.
        if board.revealSettling then
            local now = GetTime()
            local due = Adapter.ChoiceSettleDueAt and Adapter.ChoiceSettleDueAt() or nil
            if type(due) ~= "number" or due ~= due then due = now + cadence.poll end
            if due <= now then due = now + 0.001 end
            RequestStepAt(math.min(due, now + cadence.poll))
        end
        return
    end
    SetStatus("L" .. level .. " -- " .. (action.reason or action.type))
    if not (okAuto and settings.autoPick
        and (not levelingKey or settings.autoPick == true)) then
        if actionIntent and actionIntent.boardSignature == board.signature
            and actionIntent.state == "prepared" then
            FinishActionIntent("superseded", (Nexus.SessionPause and Nexus.SessionPause.IsPaused())
                and "session_pause" or "authorization_changed", false)
        end
        if not okAuto then SetStatus("auto paused: " .. autoWhy) end
        return
    end
    -- An overdue own Select: say so and prepare nothing while it holds. After
    -- its exact settlement the next step decides afresh at the normal beat.
    if selectWait then
        SetStatus("waiting: " .. selectWait)
        return
    end
    if actionIntent and actionIntent.boardSignature == board.signature then
        if actionIntent.state ~= "prepared" then
            SetStatus("waiting: " .. tostring(actionIntent.state)
                .. " " .. tostring(actionIntent.action.type))
            return
        end
        if actionIntent.actionKey ~= ActionKey(action) then
            FinishActionIntent("superseded", "decision_changed", false)
        end
    end
    local intent = actionIntent
    if not intent then
        local prepared = PrepareActionIntent(board, action)
        if levelingKey then
            prepared.leveling = {key = levelingKey, index = action.index,
                spellId = action.spellId, quality = action.quality}
        end
        return -- show the immutable intent one beat before acting
    end
    local authorized = PreauthorizeActionIntent(intent, settings)
    if not authorized then return end
    local immutable = intent.action

    if immutable.type == "take" then
        MarkActionAttempt(immutable.type)
        fillerFishState.consecutive = 0
        if immutable.forced then
            local fid = tonumber(immutable.spellId)
            if fid then
                forcedTakesBySpell[fid] = (forcedTakesBySpell[fid] or 0) + 1
            end
        end
        -- This Take's result is the adapter's exact settlement of its
        -- Select, found by the adapter's local ordinal (not a server token);
        -- the adapter keeps that Select's pre-send count with it.
        -- A leveling Take re-checks its card (index, observed rarity) and its
        -- authority after the adapter's own last board read, before sending.
        -- verify gets the adapter's FINAL board read and re-runs the whole
        -- choice and the final authority on it (R2-SPEC-01/02).
        local expect = intent.leveling and {index = intent.leveling.index,
            quality = intent.leveling.quality,
            verify = function(finalBoard)
                return type(finalBoard) == "table"
                    and actionHold.LevelingRecheck(intent, finalBoard) == nil
            end,
            -- Memory-only final authority, after the adapter's last reads.
            final = function() return actionHold.LevelingFinal(intent) == nil end} or nil
        local ok, err = Adapter.Take(immutable.spellId, expect)
        if ok then
            lastDecision = immutable
            intent.selectOrdinal = Adapter.SelectUnresolved
                and Adapter.SelectUnresolved() or nil
            MarkIntentSubmitted(intent)
        elseif expect and (err == "leveling_offer_changed"
            or err == "leveling_authority_changed") then
            -- Nothing was sent: superseded, and a fresh decision follows.
            -- A captured intent another owner already ended stays as recorded.
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        elseif SettleRefused(err) then
            -- Nothing was sent: the choice is not yet actionable (it was
            -- republished, or the game's own pick window has not passed).
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        else
            intent.mutationAttempted = true
            FinishActionIntent("rejected", err or "adapter_refused", true)
            -- The HUD above was rendered for the prepared beat. The kept
            -- rejected intent now holds this board as a wait: one bounded
            -- step at the early-poll pace renders that wait, then stops at
            -- the same-board intent check and resends nothing.
            RequestStepAt(GetTime())
        end
    elseif immutable.type == "banish" and settings.autoBanish then
        MarkActionAttempt(immutable.type)
        fillerFishState.consecutive = 0
        -- Policy indexes cards 1-based; the client (and adapter) are 0-based
        local ok, err = Adapter.Banish(immutable.index - 1)
        if ok then
            lastDecision = immutable
            MarkIntentSubmitted(intent)
            SetStatus(string.format("|cffff6666Banished|r echo #%d", immutable.index))
        elseif SettleRefused(err) then
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        else
            refusedBanishSig = board.signature
            intent.mutationAttempted = true
            FinishActionIntent("rejected", err or "adapter_refused", false)
            SetStatus(immutable.endgame
                and "final-search Banish refused -- re-evaluating"
                or "Banish refused -- trying another action")
        end
    elseif immutable.type == "freeze" then
        MarkActionAttempt(immutable.type)
        fillerFishState.consecutive = 0
        -- one freeze per board; the follow-up banish/reroll happens on a
        -- later tick once this resolves
        local ok, err = Adapter.Freeze(immutable.index - 1)
        if ok then
            lastDecision = immutable
            MarkIntentSubmitted(intent)
            frozeThisBoard = board.signature
            SetStatus(string.format("|cff66aaff Froze|r echo #%d -- waiting for board to update",
                immutable.index))
        elseif SettleRefused(err) then
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        else
            intent.mutationAttempted = true
            -- A refused Freeze does not keep the board blocked. Its loop
            -- breaker is frozeThisBoard below: the next decision runs with
            -- canFreeze=false and takes a needed offer. (A refused Take keeps
            -- blocking on purpose: re-deciding would pick the same card.)
            -- Keeping the rejected intent here left the board at "waiting:
            -- rejected freeze" until the player acted on it.
            FinishActionIntent("rejected", err or "adapter_refused", false)
            frozeThisBoard = board.signature   -- refused: do not retry this board
        end
    elseif immutable.type == "reveal" then
        -- One request per souvenir draw (the adapter never sends it twice).
        -- Accepted: its result is the next board (ResolveActionIntent).
        -- Refused because the fresh decision changed: superseded, decided
        -- afresh. Any other refusal keeps this board held; never resent.
        MarkActionAttempt(immutable.type)
        local ok, err = false, "souvenir reveal unavailable"
        if Adapter.RevealMemory then
            ok, err = Adapter.RevealMemory(immutable.spellId, {
                verify = function() return actionHold.RevealVerify(intent) end,
                final = function() return actionHold.RevealFinal(intent) end})
        end
        if ok then
            lastDecision = immutable
            MarkIntentSubmitted(intent)
        elseif err == "reveal_decision_changed" or err == "reveal_not_settled" then
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        else
            intent.mutationAttempted = true
            if actionIntent == intent then FinishActionIntent("rejected", err or "adapter_refused", true) end
            RequestStepAt(GetTime())
        end
    elseif immutable.type == "reroll" then
        MarkActionAttempt(immutable.type)
        local ok, err = Adapter.Reroll()
        if ok then
            lastDecision = immutable
            intent.rerollOrdinal = Adapter.RerollOrdinal
                and Adapter.RerollOrdinal() or nil
            MarkIntentSubmitted(intent)
            lastBoardForRerollWatch = board
            if immutable.reason == "bracket fishing: reroll filler guarantee" then
                fillerFishState.consecutive = fillerFishState.consecutive + 1
                fillerFishState.bracketSpent = fillerFishState.bracketSpent + 1
            else
                fillerFishState.consecutive = 0
            end
        elseif SettleRefused(err) then
            if actionIntent == intent then FinishActionIntent("superseded", err, false) end
            RequestStepAt(GetTime())
        else
            refusedRerollSig = board.signature
            intent.mutationAttempted = true
            FinishActionIntent("rejected", "adapter_refused", false)
            SetStatus(immutable.endgame
                and "final-search Reroll refused -- taking held Echo"
                or "Reroll refused -- taking the least-harmful Echo")
        end
    end
end

-- An approved save the adapter did not send. It is recorded when its reason
-- changes within a level-80 visit. "spacing" is the adapter's shared 3-second
-- window of build actions (the Wishlist Editor uploads and then assigns in
-- one step): the save is looked at again when that window has passed. Before,
-- it waited for an unrelated game event, and a quiet game left the finished
-- run unsaved.
local function SaveNotSent(level, slot, reason)
    if save.refusedReason ~= reason then
        save.refusedReason = reason
        AppendAudit("SAVE_REFUSED", { level = level, targetSlot = slot, reason = tostring(reason) })
    end
    if reason == "spacing" then RequestStepAt(GetTime() + 3) end
end

local function StepSave(level, plan, slots, owned, static, locked)
    MeasurePhase("overlayRender", RenderIdlePanel,
        plan, owned, slots, static.catalog, static, locked)
    local settings = Store.Settings()
    local automationAllowed, heldWhy = AutoAllowed()
    if not automationAllowed and sched.autoEnabled and actionHold.worldPending then
        -- The save gate is held too; show why, as the board path does.
        SetStatus("auto paused: " .. tostring(heldWhy))
    end
    if not automationAllowed or not settings.autoSave or save.savedThisVisit then
        return
    end
    -- A level-80 character can load with owned data that looks like a
    -- completed run. Never evaluate or send a save unless this session
    -- actually observed at least one offering for the current run.
    if save.auditRunStarted ~= save.auditRunId then
        SetStatus("saved loadout unchanged — no current run observed")
        return
    end
    if plan.advisorOnly then
        -- with no wishlist every family is "filler": Dominates would bless
        -- any smaller build and shrink the snapshot -- never save
        SetStatus("No wishlist set -- not saving")
        return
    end
    if not slots then SetStatus("waiting for slot data"); return end
    if not owned.synced then SetStatus("waiting for owned-state sync"); return end
    local catalog = static.catalog
    local incumbent = ActiveSlotRow(slots)
    if incumbent then
        local incumbentCounts = FamilyCountsFromEchoes(incumbent.echoes, catalog)
        local candidateCounts = CopyCounts(owned.byFamily)
        local ok, detail, saveDiag = Ratchet.Dominates(
            owned, incumbent.echoes, plan, catalog, forcedTakesBySpell)
        if not save.gateAuditedVisit then
            AppendAudit("SAVE_GATE", {
                level = level, activeSlot = slots.activeSlot, targetSlot = incumbent.slot,
                result = ok and "APPROVED" or "BLOCKED", reason = tostring(detail or ""),
                incumbent = WishedCounts(incumbentCounts, plan),
                candidate = WishedCounts(candidateCounts, plan),
                -- Test 15: itemized save-gate breakdown (nil-safe -- Dominates
                -- returns no diag table on its early unreadable-input paths).
                exactGained = saveDiag and saveDiag.gainedStacks,
                exactLost = saveDiag and saveDiag.lostStacks,
                excessForced = saveDiag and saveDiag.excessIncreaseForced,
                excessAvoidable = saveDiag and saveDiag.excessIncreaseAvoidable,
                excessShed = saveDiag and saveDiag.excessDecrease,
                wrongQForced = saveDiag and saveDiag.wrongQForced,
                wrongQAvoidable = saveDiag and saveDiag.wrongQAvoidable,
                wrongQShed = saveDiag and saveDiag.wrongQShed,
                wrongQDetail = saveDiag and saveDiag.wrongQDetail,
                pollutionScore = saveDiag and saveDiag.pollutionScore
                    and string.format("%.2f", saveDiag.pollutionScore) or nil,
            })
            save.gateAuditedVisit = true
        end
        if ok then
            -- Writes must always target the server-confirmed active loadout.
            if tonumber(incumbent.slot) ~= tonumber(slots.activeSlot) then
                SetStatus("active loadout changed before save -- write cancelled")
                return
            end
            -- The saved loadout is the in-progress form of its associated
            -- wishlist, so keep both names aligned whenever Nexus overwrites it.
            local wl = Adapter.Wishlist()
            local saveName = wl and tostring(wl.name or "") or ""
            if saveName == "" then saveName = incumbent.name or "Nexus" end
            if save.unavailableVisit then
                -- Already reported this visit: no further attempt or notice.
                SetStatus(save.unavailableStatus)
                return
            end
            local saved, saveErr = Adapter.Save(incumbent.slot, saveName)
            if not saved and saveErr == "save_unavailable" then
                -- The game client has no save action (not a refused call):
                -- say so once and stop. Nothing was sent or changed, and an
                -- ordinary refusal keeps its retry below.
                save.unavailableVisit = true
                SetStatus(save.unavailableStatus)
                Print(save.unavailableNotice)
                return
            end
            if not saved then SaveNotSent(level, incumbent.slot, saveErr) end
            if saved then
                -- send != success: SS-541 FAIL (combat/dead) is consumed
                -- invisibly. Block re-save, but only CONFIRM after a fresh
                -- SS-540 shows the slot now holds the improved build.
                save.savedThisVisit = true
                -- Snapshot the exact post-save state at send time. Saved Build
                -- readback merges permanent locks into the rolled loadout, so
                -- verification must expect that same server-normalized union.
                local lockedNow = Adapter.LockedOwned and Adapter.LockedOwned() or nil
                local snap = CopyOwnedSnapshot(owned, lockedNow, catalog)
                save.verifySlot, save.verifyAt, save.seedVerify, save.verifySnap =
                    incumbent.slot, GetTime(), false, snap
                save.verifyExpectedActive = tonumber(slots.activeSlot)
                save.verifySummary = SaveChangeSummary(owned, incumbent.echoes, plan, catalog, saveDiag)
                save.verifyName = saveName
                save.noChangeReportedVisit = false
                save.observeIndex, save.observeReadyAt = 1, nil
                save.slotsRefreshAt = nil
                AppendAudit("SAVE_SENT", {
                    level = level, activeSlot = slots.activeSlot,
                    targetSlot = incumbent.slot, expectedActive = slots.activeSlot,
                    candidate = WishedCounts(snap.byFamily, plan), summary = save.verifySummary or "",
                })
                local stillNeeded = MissingEchoSummary(plan, owned, catalog, wl or static.wishlist)
                SetStatus("Save sent — checking server")
                Print(string.format("Save sent — %s. Checking the Saved Build now. Still needed: %s.",
                    save.verifySummary or "loadout improved", stillNeeded))
                RunRoot().lastSaveStatus = {
                    state = "sent", slot = incumbent.slot, name = saveName,
                    t = date and date("%H:%M:%S") or "",
                    summary = save.verifySummary or "", stillNeeded = stillNeeded,
                }
            end
        else
            local wl = Adapter.Wishlist()
            local wlName = wl and ((wl.name ~= "" and wl.name) or "your build") or "your build"
            -- Translate the raw Ratchet detail into something readable
            local readableDetail
            if tostring(detail):find("no net gain") then
                readableDetail = "wishlist coverage unchanged this run"
            elseif tostring(detail):find("progress regressed")
                or tostring(detail):find("coverage lost") then
                readableDetail = "this run finished farther from the wishlist than your saved snapshot"
            elseif tostring(detail):find("pollution") and saveDiag and saveDiag.wrongQDetail then
                -- Name the actual offending Echo instead of the generic technical
                -- phrase. "cleanup-only save added new excess/wrong-quality
                -- pollution" reads as if nothing happened, but what actually
                -- happened is a forced wrong-quality sibling -- visible in the
                -- UI as that family's owned count going UP -- with no other net
                -- wishlist progress to offset it. Live 2026-08-02: a player saw
                -- Swift Step's count rise and read that as progress; it was a
                -- forced quality-1 copy while the wished quality-2 target was
                -- already fully covered by the saved build.
                local id, actualQ, wishedQ =
                    tostring(saveDiag.wrongQDetail):match("(%d+) q(%d+)<q(%d+)")
                local row = id and catalog and catalog.rows and catalog.rows[tonumber(id)]
                local name = row and row.name or (id and ("spell " .. id)) or nil
                if name and actualQ and wishedQ then
                    readableDetail = string.format(
                        "%s rolled at quality tier %s instead of the wished tier %s -- "
                            .. "not real progress, and nothing else this run offset it",
                        name, actualQ, wishedQ)
                else
                    readableDetail = tostring(detail)
                end
            else
                readableDetail = tostring(detail)
            end
            SetStatus(string.format(
                "Working toward '%s' — run complete, no improvement (%s)",
                wlName, readableDetail))
            RunRoot().lastSaveRefusal = {
                t = date and date("%H:%M:%S") or "",
                level = level, detail = tostring(detail),
                incumbentSlot = incumbent.slot,
            }
            if not save.noChangeReportedVisit then
                Print(string.format("No improvement run — not saving. Still needed: %s.",
                    MissingEchoSummary(plan, owned, catalog, wl or static.wishlist)))
                save.noChangeReportedVisit = true
            end
        end
    else
        -- Seeding: only create a new snapshot if the player has NO echo
        -- data in any slot at all. If they have existing slots with echoes,
        -- the problem is activation (wrong slot is active), not seeding.
        -- Seeding into an empty slot when slots with data exist was causing
        -- the "must manually overwrite your loadout after first run" bug.
        local hasAnyData = false
        for _, slotData in pairs(slots.bySlot) do
            if slotData and slotData.echoes and #slotData.echoes > 0 then
                hasAnyData = true; break
            end
        end
        if hasAnyData then
            SetStatus("First run complete — save/activate it in My Builds before resetting")
            if not save.noChangeReportedVisit then
                Print("|cffff9040Nexus:|r Nexus cannot safely choose or overwrite a Saved Build while none is active. "
                    .. "Open Echo Journal > My Builds, save this finished run into a slot, and activate that slot before resetting.")
                save.noChangeReportedVisit = true
            end
        else
            -- Truly fresh install: seed into the first unlocked empty slot
            local unlocked = Adapter.UnlockedSlots()
            local target = nil
            for slot = 1, math.min(slots.maxSlots, unlocked) do
                if slots.bySlot[slot] == nil then target = slot; break end
            end
            if target then
                if save.unavailableVisit then
                    SetStatus(save.unavailableStatus)
                    return
                end
                local saved, saveErr = Adapter.Save(target, "Nexus")
                if not saved and saveErr == "save_unavailable" then
                    -- No save action in this game client: the same single
                    -- notice as the assigned path, and no manual-save
                    -- instruction (whether the game still offers one is not
                    -- established offline).
                    save.unavailableVisit = true
                    SetStatus(save.unavailableStatus)
                    Print(save.unavailableNotice)
                    return
                end
                if not saved then SaveNotSent(level, target, saveErr) end
                if saved then
                    save.savedThisVisit = true
                    local lockedNow = Adapter.LockedOwned and Adapter.LockedOwned() or nil
                    local snap = CopyOwnedSnapshot(owned, lockedNow, catalog)
                    save.verifySlot, save.verifyAt, save.seedVerify, save.verifySnap =
                        target, GetTime(), true, snap
                    save.verifyExpectedActive = nil
                    save.verifySummary = "first completed run"
                    save.verifyName = "Nexus"
                    save.observeIndex, save.observeReadyAt = 1, nil
                    save.slotsRefreshAt = nil
                    AppendAudit("SAVE_SENT", {
                        level = level, activeSlot = slots.activeSlot or 0,
                        targetSlot = target, candidate = WishedCounts(snap.byFamily, plan),
                        summary = "first completed run",
                    })
                    SetStatus("first-run save sent to Saved Build " .. target .. " -- confirming")
                    Print("|cffff9040Nexus:|r first run complete. Nexus is attempting to store it in Saved Build "
                        .. tostring(target) .. ". Wait for the confirmation message before resetting; "
                        .. "if it does not confirm, save this finished loadout manually in Echo Journal > My Builds.")
                elseif saveErr ~= "spacing" then
                    save.savedThisVisit = true
                    SetStatus("First run complete — save it manually in My Builds before resetting")
                    Print("|cffff9040Nexus:|r I couldn't create the first Saved Build automatically. "
                        .. "Open Echo Journal > My Builds and save this finished run into a Saved Build slot before resetting.")
                end
            else
                SetStatus("First run complete — no free Saved Build slot; save manually before resetting")
                if not save.noChangeReportedVisit then
                    Print("|cffff9040Nexus:|r your first run is finished, but Nexus found no free Saved Build slot. "
                        .. "Save this loadout manually in Echo Journal > My Builds before resetting.")
                    save.noChangeReportedVisit = true
                end
            end
        end
    end
end

local function BeginStepContext(work)
    work = type(work) == "table" and work or {}
    local compileBefore = recomputeStats.planCompiles
    local reuseBefore = recomputeStats.planReuses
    lastStepContext.trigger = ControlledToken(
        work.trigger, safeTokens.triggers, "other")
    lastStepContext.dirtyMask = tonumber(work.dirtyMask) or 0
    lastStepContext.staticProbe = work.staticProbe and true or false
    lastStepContext.forceCompile = work.forceCompile and true or false
    lastStepContext.autoLockDue = work.autoLockDue and true or false
    lastStepContext.fallbackComponent = ControlledToken(
        work.fallbackComponent, safeTokens.fallbackComponents, "none")
    lastStepContext.staticRevisionBefore = CatalogRevision()
    lastStepContext.staticRevisionAfter = lastStepContext.staticRevisionBefore
    lastStepContext.planCompiled = false
    lastStepContext.planReused = false
    lastStepContext.boardPresent = false
    lastStepContext.actionAttempted = false
    lastStepContext.actionType = "none"
    lastStepContext.outcome = "running"
    lastStepContext.syncWindowClass = "unavailable"
    if Nexus.Sync and type(Nexus.Sync.IsReceiving) == "function" then
        local okReceiving, receiving = pcall(Nexus.Sync.IsReceiving)
        if okReceiving then
            lastStepContext.syncWindowClass = receiving
                and "receiving" or "quiet"
        end
    end
    return work, compileBefore, reuseBefore
end

local function FinishStepContext(compileBefore, reuseBefore)
    lastStepContext.staticRevisionAfter = CatalogRevision()
    lastStepContext.planCompiled = recomputeStats.planCompiles > compileBefore
    lastStepContext.planReused = recomputeStats.planReuses > reuseBefore
end

local function ResetRunBoundary()
    if save.seedVerify and save.verifySlot then
        Print("|cffff9040Nexus:|r the first-run Saved Build write was not confirmed before the reset. "
            .. "Open Echo Journal > My Builds and verify/save the loadout manually before relying on automated convergence.")
    end
    local runRoot = RunRoot()
    runRoot.auditRunCounter = (tonumber(runRoot.auditRunCounter) or 0) + 1
    save.auditRunId = runRoot.auditRunCounter
    save.auditRunStarted = nil
    arm.visitDir = {}
    arm.keepCursor, arm.disableCursor = 1, 1
    arm.attempts, arm.targetSlot = 0, nil
    arm.confirmed, arm.boardsSinceArm = false, 0
    save.verifySlot, save.seedVerify, save.verifySnap = nil, nil, nil
    save.verifyExpectedActive, save.verifySummary = nil, nil
    save.observeIndex, save.observeReadyAt = 1, nil
    save.noChangeReportedVisit = false
    save.gateAuditedVisit = false
    save.unavailableVisit = false
    save.refusedReason = nil
    fillerFishState.guaranteedId = nil
    fillerFishState.consecutive = 0
    fillerFishState.bracket = nil
    fillerFishState.bracketSpent = 0
    forcedTakesBySpell = {}
    if actionIntent then
        FinishActionIntent("superseded", "run_boundary", false)
    end
    if Nexus.RollRecorder then
        Nexus.RollRecorder.Boundary("run", "")
        actionHold.rolling.decisionId, actionHold.rolling.sig = nil, nil
    end
    actionHold.worldPending = nil -- the dead run's pending action ends here
    actionHold.worldNoticePending = nil
    lastDecision = nil
    lastLoggedSig = nil
    lastBoardForRerollWatch = nil
    frozeThisBoard = nil
    refusedBanishSig, refusedRerollSig = nil, nil
    Adapter.RunBoundaryReset()   -- void the dead run's picks/trust
end

local function HandleLevelTransition(level, boundaryGeneration)
    boundaryGeneration = tonumber(boundaryGeneration)
    if boundaryGeneration
        and boundaryGeneration == math.floor(boundaryGeneration)
        and boundaryGeneration > save.lastRunBoundaryGeneration then
        ResetRunBoundary()
        -- A sticky generation can be observed again after a later Step phase
        -- fails. Acknowledge it immediately after the authoritative reset so
        -- the bounded retry cannot reset the same run twice.
        save.lastRunBoundaryGeneration = boundaryGeneration
    end
    local levelChanged = save.lastLevelSeen ~= level
    if levelChanged then
        -- A short user-action pause belongs to the board/level where it was
        -- observed. Never let it suppress the first actionable board after a
        -- genuine progression transition.
        actionHold.externalUntil = 0
        if level ~= 80 then
            save.savedThisVisit = false
            save.unavailableVisit = false
            save.refusedReason = nil
        end
        save.lastLevelSeen = level
    end
    if Adapter.ExternalActionSeen() and not levelChanged then
        actionHold.externalUntil = GetTime() + 3
    end
end

local function ShowQuickStartOnce(wishlist)
    if sched.quickStartChecked then return end
    sched.quickStartChecked = true
    if Nexus.QuickStart then
        Nexus.QuickStart.ShowIfFirstTime(wishlist ~= nil)
    end
end

local function RunAutoLockStep(work, owned, catalog, slots, wishlist,
                               static, locked)
    if not work.autoLockDue then return true end
    recomputeStats.autoLockEvaluations =
        recomputeStats.autoLockEvaluations + 1
    local okAutoLock, errAutoLock = pcall(MeasurePhase, "autoLock",
        TryAutoLock, owned, catalog, slots, wishlist, static.targets,
        static.wishlistKey, locked,
        projectionRevisions.valid and projectionRevisions.locked or nil)
    if okAutoLock then return true end
    SetStatus("error (see /nexus err)")
    RecordError("TryAutoLock", errAutoLock)
    return false
end

local function ClearStaleDemotions()
    if not save.demotionsClearedThisSession and Adapter.Ready() then
        UpdateStoreState(function(st) st.flagDemotions = {} end)
        save.demotionsClearedThisSession = true
    end
end

local function ObservePendingSave(catalog)
    -- One write is sent, then Nexus polls every Snapshot slot for 30 seconds.
    -- It never resubmits automatically. This distinguishes a real server write
    -- failure from stale or differently normalized slot data without risking
    -- repeated overwrites.
    if not save.verifySlot then return end
    local elapsed = GetTime() - (save.verifyAt or GetTime())
    local due = save.observeSchedule[save.observeIndex]
    if due and elapsed >= due and not save.observeReadyAt then
        if Adapter.RequestSlots() then
            save.observeReadyAt = GetTime() + 0.4
            RequestStepAt(save.observeReadyAt)
        elseif not (Nexus.SessionPause and Nexus.SessionPause.IsPaused()) then
            -- Paused, the read waits without a step per poll: Resume changes
            -- the gate key, and that evaluation asks again.
            RequestStepAt(GetTime() + cadence.poll)
        end
    elseif save.observeReadyAt and GetTime() >= save.observeReadyAt then
        local freshSlots = Adapter.Slots()
        local confirmed = ObserveAllSlots(freshSlots, save.verifySnap, catalog,
            due or elapsed)
        save.observeReadyAt = nil
        save.observeIndex = save.observeIndex + 1
        if confirmed then
            if save.verifyExpectedActive
                and tonumber(freshSlots and freshSlots.activeSlot)
                    ~= tonumber(save.verifyExpectedActive) then
                SetStatus("save data matched, but active loadout changed — not claiming overwrite")
            else
                AppendAudit("SAVE_CONFIRMED", {
                    targetSlot = save.verifySlot,
                    activeSlot = freshSlots and freshSlots.activeSlot or 0,
                    candidate = CopyCounts(save.verifySnap and save.verifySnap.byFamily),
                    summary = save.verifySummary or "",
                })
                if save.seedVerify then
                    SetStatus("First run saved to Saved Build " .. save.verifySlot
                        .. " — activate it in My Builds before resetting")
                    Print("|cff4dff80Nexus:|r first run saved to Saved Build "
                        .. tostring(save.verifySlot)
                        .. ". Activate that slot in My Builds before starting the next run.")
                else
                    SetStatus("Save complete — server confirmed Active Loadout "
                        .. save.verifySlot)
                end
                RunRoot().lastSaveStatus = {
                    state = "confirmed", slot = save.verifySlot,
                    t = date and date("%H:%M:%S") or "",
                    summary = save.verifySummary or "",
                }
                save.verifySlot, save.seedVerify, save.verifySnap = nil, nil, nil
                save.verifyExpectedActive, save.verifySummary, save.verifyName =
                    nil, nil, nil
                save.observeIndex, save.observeReadyAt = 1, nil
            end
        elseif not save.observeSchedule[save.observeIndex] then
            AppendAudit("SAVE_UNCONFIRMED", {
                targetSlot = save.verifySlot,
                activeSlot = freshSlots and freshSlots.activeSlot or 0,
                candidate = CopyCounts(save.verifySnap and save.verifySnap.byFamily),
                summary = save.verifySummary or "",
                reason = "no exact spell/stack match after 30 seconds; no retry sent",
            })
            if save.seedVerify then
                SetStatus("First run not confirmed — save it manually in My Builds before resetting")
                Print("|cffff9040Nexus:|r I couldn't confirm that your first completed run was stored in Saved Build "
                    .. tostring(save.verifySlot)
                    .. ". Open Echo Journal > My Builds and save this finished loadout into a slot before resetting.")
            else
                SetStatus("Save request sent; server confirmation not received. Check My Builds before resetting.")
            end
            RunRoot().lastSaveStatus = {
                state = save.seedVerify and "first_run_unconfirmed" or "saved_unverified",
                slot = save.verifySlot,
                name = save.verifyName or "",
                t = date and date("%H:%M:%S") or "",
                summary = save.verifySummary or "",
            }
            -- Timeout uncertainty never authorizes a second write.
            save.verifySlot, save.seedVerify, save.verifySnap = nil, nil, nil
            save.verifyExpectedActive, save.verifySummary, save.verifyName =
                nil, nil, nil
            save.observeIndex, save.observeReadyAt = 1, nil
        else
            SetStatus(string.format(
                "Save sent to Active Loadout %d — checking server (+%.0fs)",
                save.verifySlot, due or elapsed))
        end
    end
end

local function DispatchLevelStep(level, plan, slots, owned, flags,
                                 disabledLevers, static, locked)
    -- The one supported result after a loading screen: the adapter's exact
    -- settlement of its own tracked Select. The leave sets ordinal only when
    -- that Select was the one pending item (and the crossed intent's own
    -- spell); the settlement is its count rise above the pre-send count with
    -- a readable Perks table showing no Select flag and no outside Select of
    -- that spell seen (GameAdapter ConfirmAwaitingGrant). A rise alone, a
    -- cleared flag alone or a player's latch is not. Checked here, before
    -- every level path, so the hold and its intent end together.
    -- The client's own answer (refused, or accepted and never listed) ends it
    -- too; the crossed intent then blocks only the choice it was sent for
    -- (ResolveActionIntent).
    local held = actionHold.worldPending
    local settled = held and held.ordinal and Adapter.SelectOutcome
        and Adapter.SelectOutcome(held.ordinal)
    if settled == "proven" or settled == "refused" or settled == "accepted" then
        actionHold.worldPending = nil
        if actionIntent and actionIntent.crossedWorld then
            if settled == "proven" then
                FinishActionIntent("confirmed", "grant_observed", false)
            else
                -- Accepted: the choice it was sent for is gone, so this ends it.
                actionIntent.crossedWorld = nil
            end
        end
    end
    -- Only a single crossed, own reroll can use the adapter's same-run
    -- server-counter settlement. The ordinal is local provenance, never a
    -- request ID. Ambiguous or external requests keep the world hold.
    held = actionHold.worldPending
    if held and held.rerollOnly and held.rerollOrdinal
        and Adapter.RerollOutcome
        and Adapter.RerollOutcome(held.rerollOrdinal) == "proven" then
        actionHold.worldPending = nil
        if actionIntent and actionIntent.crossedWorld
            and actionIntent.action.type == "reroll"
            and actionIntent.rerollOrdinal == held.rerollOrdinal then
            FinishActionIntent("confirmed", "reroll_run_data_observed", false)
        end
    end
    -- R6 (A06): a non-number live level (for example a string) decides nothing.
    if type(level) ~= "number" then
        SetStatus("waiting: the character level is unknown")
        MeasurePhase("overlayRender", RenderIdlePanel,
            plan, owned, slots, static.catalog, static, locked)
        return
    end
    -- Optional leveling pick with a positively known unassigned target: idle
    -- at level 1 (no tome setup) and stopped at 80 and above (no new pick, no
    -- Save, no level-80 search). A sent action still settles exactly below.
    local levelingKey = actionHold.LevelingAuthority(plan, static, Store.Settings())
    if level == 1 and levelingKey then
        SetStatus("Auto-pick by rarity: idle at level 1 (no level-up offer yet; no tome setup)")
        MeasurePhase("overlayRender", RenderIdlePanel,
            plan, owned, slots, static.catalog, static, locked)
    elseif level == 1 then
        StepArm(level, plan, owned, slots, disabledLevers, static, locked)
        if plan.advisorOnly then
            SetStatus("No wishlist set -- advisor only")
        end
    else
        -- StepArm only runs at level 1; cancel stale Level-1 prompt/progress
        -- if the player leveled past 1 while either dialog was still open.
        if type(StaticPopup_Hide) == "function" then
            StaticPopup_Hide("NEXUS_LEVEL1_AUTO_TOMES")
        end
        Level1TomeProgressHide()
    end
    if levelingKey and type(level) == "number" and level >= 80 then
        -- Exact settlement only: the existing board rule resolves a sent
        -- intent; a prepared one is superseded. Nothing is decided or sent.
        ResolveActionIntent(Adapter.Board())
        if actionIntent and actionIntent.state == "prepared" then
            FinishActionIntent("superseded", "level_cap", false)
        end
        local pending = actionIntent and actionIntent.state
        SetStatus((pending == "submitted" or pending == "uncertain" or pending == "expired")
            and "Auto-pick by rarity: stopped at level 80; the Echo selection already sent still waits for its result (nothing is resent)"
            or "Auto-pick by rarity: stopped at level 80 (it picks only at levels 2-79; no save or search)")
        MeasurePhase("overlayRender", RenderIdlePanel,
            plan, owned, slots, static.catalog, static, locked)
    elseif level >= 2 and level < 80 then
        StepRun(level, plan, slots, owned, flags, disabledLevers, static,
            locked)
    elseif level == 80 then
        -- A run is complete when the current rolled loadout reaches the
        -- server's 79-Echo capacity. Do not use an arbitrary no-board delay:
        -- board frames can disappear briefly between chained selections.
        -- Locked Echoes are not included in owned.total.
        local rolledTotal = tonumber(owned and owned.total) or 0
        local complete = owned and owned.synced and rolledTotal >= 79
        -- Without a board no StepRun resolves a tracked automatic Take at
        -- this level, on either path below (the final grant can fill the
        -- 79th copy). Once the adapter has settled its Select (proven, or
        -- accepted and never listed: ConfirmAwaitingGrant), that is its result:
        -- the missing-board rule (ResolveActionIntent) records it once and
        -- releases the intent before either idle render (StepSave renders
        -- first), so neither the Orb guidance nor the effective state still
        -- waits for it. The board is read once: below 79 copies as before,
        -- on the save path only for such a Take. A Take sent before a
        -- loading screen keeps its hold (the check above), and an
        -- unresolved or voided Select keeps its existing handling.
        local intent = actionIntent
        local settled = intent and not intent.crossedWorld
            and intent.action.type == "take" and intent.selectOrdinal
            and (intent.state == "submitted" or intent.state == "uncertain"
                or intent.state == "expired")
            and Adapter.SelectOutcome
            and Adapter.SelectOutcome(intent.selectOrdinal)
        settled = settled == "proven" or settled == "accepted"
        local board = (settled or not complete) and Adapter.Board() or nil
        if settled and not board then ResolveActionIntent(nil) end
        if complete then
            StepSave(level, plan, slots, owned, static, locked)
        else
            if board then
                StepRun(level, plan, slots, owned, flags, disabledLevers,
                    static, locked)
            -- Both waits below render the idle HUD, as every other outcome of
            -- this dispatch already does. A status line alone never reaches
            -- the screen when no panel input exists yet: Panel.Toggle then
            -- only schedules a recompute and keeps itself hidden, so without
            -- a render here the main HUD could not be opened at all in this
            -- state, and each left-click only added to its hidden count.
            -- The idle render takes, freezes, banishes, rerolls, saves,
            -- locks and spends nothing.
            elseif Adapter.InFlight() then
                -- An own Select that outlived its normal answer window names
                -- its wait (memory only): its grant may never arrive, so
                -- "finishing" would promise progress nobody can confirm.
                local selectWait, _, _, selectOverdue = actionHold.SelectWait()
                SetStatus(selectOverdue and ("waiting: " .. selectWait)
                    or "finishing final Echo selections")
                MeasurePhase("overlayRender", RenderIdlePanel,
                    plan, owned, slots, static.catalog, static, locked)
            else
                -- A count that has not been synchronized is not a count:
                -- say it is unknown rather than show a number it lacks.
                if owned and owned.synced then
                    SetStatus(string.format("finishing run — %d/79 Echoes",
                        rolledTotal))
                else
                    SetStatus("finishing run — Echo count not synchronized yet")
                end
                MeasurePhase("overlayRender", RenderIdlePanel,
                    plan, owned, slots, static.catalog, static, locked)
            end
        end
    end
end

local function Step(work)
    local compileBefore, reuseBefore
    work, compileBefore, reuseBefore = BeginStepContext(work)
    local level = Adapter.Level()
    work.observedLevel = level
    HandleLevelTransition(level, work.runBoundaryGeneration)
    local static = MeasurePhase("static", StaticContext,
        work.staticProbe, work.forceCompile)
    FinishStepContext(compileBefore, reuseBefore)
    local catalog = static.catalog
    if not catalog then
        SetStatus("waiting for ProjectEbonhold")
        MeasurePhase("overlayRender", RenderIdlePanel,
            nil, nil, nil, nil, static)
        return
    end
    local wishlist = static.wishlist
    ShowQuickStartOnce(wishlist)
    local plan = static.plan
    local catalogRevision = CatalogRevision()
    local slots = ReadProjection("slots", catalogRevision, level,
        Adapter.Slots)
    local owned = ReadProjection("owned", catalogRevision, level,
        Adapter.Owned)
    local locked = Adapter.LockedOwned
        and ReadProjection("locked", catalogRevision, level,
            Adapter.LockedOwned)
        or nil
    local flags = EffectiveFlags()
    local disabledLevers = ReadProjection("levers", catalogRevision, level,
        Adapter.DisabledLevers)
    if not RunAutoLockStep(work, owned, catalog, slots, wishlist, static,
        locked) then return end
    ClearStaleDemotions()
    ObservePendingSave(catalog)
    DispatchLevelStep(level, plan, slots, owned, flags, disabledLevers,
        static, locked)
end

------------------------------------------------------------------------
-- Journal tab data provider
------------------------------------------------------------------------

local function JournalData()
    local catalog = Adapter.Catalog()
    local wishlist = Adapter.Wishlist()
    local settings = Store.Settings()
    local plan = Strategy.Compile(catalog, WishlistWithLockTargets(wishlist, catalog), settings)
    local owned = Adapter.Owned()
    local slots = Adapter.Slots()
    local flags = EffectiveFlags()
    local sections = {}

    if not wishlist then
        local note = Adapter.WishlistNote and Adapter.WishlistNote()
        sections[#sections + 1] = { title = "Target", lines = {
            "No wishlist set -- advisor only.",
            note or "Design a build with 'New Wishlist' (the Echo Wishlist section).",
        } }
    else
        local ownedN, pending, filler = 0, {}, {}
        for fam in pairs(plan.wishedFamilies) do
            if (owned.byFamily[fam] or 0) > 0 then ownedN = ownedN + 1
            else pending[#pending + 1] = catalog.familyName[fam] or fam end
        end
        local activeRow = ActiveSlotRow(slots)   -- genuinely-verified only
        if activeRow then
            local seen = {}
            for _, e in ipairs(activeRow.echoes) do
                if not plan.wishedFamilies[e.family] and not seen[e.family] then
                    seen[e.family] = true
                    filler[#filler + 1] = catalog.familyName[e.family] or e.family
                end
            end
        end
        table.sort(pending); table.sort(filler)
        local famN = 0
        for _ in pairs(plan.wishedFamilies) do famN = famN + 1 end
        local srcTag = (wishlist.source == "designed" and " (Echo Wishlist build)")
            or (wishlist.source == "active" and " (active loadout)") or ""
        local lines = {
            string.format("Wishlist '%s'%s: %d Echo families -- %d represented, %d missing, %d off-Wishlist families in the saved build",
                wishlist.name, srcTag, famN, ownedN, #pending, #filler),
        }
        sections[#sections + 1] = { title = "Target", lines = lines }
        sections[#sections + 1] = { title = "Pending (" .. #pending .. ")", lines = pending }
        local fillerLines = {}
        for _, f in ipairs(filler) do
            fillerLines[#fillerLines + 1] = f .. (flags.DISABLE_SUPPRESSES_GUARANTEE
                and "  (not on the target plan; compare after the next run)" or "  (a later run may reduce these extras)")
        end
        sections[#sections + 1] = { title = "Extra copies compared with the plan", lines = fillerLines }
    end

    local tomeHold = actionHold.worldLeaving and "world transition in progress"
        or (actionHold.worldSettleUntil and GetTime() < actionHold.worldSettleUntil
            and "character data is settling after a world transition") or nil
    local tomes = Adapter.TomeStateObservation(tomeHold)
    local coverage = {
        string.format("Known client catalog: %d tomes; coverage of the whole game is unverified.", #tomes.rows),
        "Client mirror observed when this page was refreshed; server freshness and current server state are unverified.",
        "Missing Tomes means undiscovered Wishlist requirements; disabled tomes and pending requests are separate below.",
    }
    if not tomes.catalogAvailable then coverage[#coverage + 1] = "Catalog unavailable; no complete tome list can be shown." end
    if tomes.stale then
        coverage[#coverage + 1] = "State may be stale: " .. table.concat(tomes.reasons, "; ") .. "."
    end
    sections[#sections + 1] = { title="Tome state coverage", lines=coverage }
    -- Each state section has readable lines and the same entries as
    -- structured tomeRows for the Journal's icon rows. The request title must
    -- not begin with "Pending": the Journal reads every such title as the
    -- Wishlist's missing-family list, and a second one makes progress unknown.
    -- Enabled tomes, usually the longest list, come last.
    local disabled = { title="Disabled tomes (client mirror)", lines={}, tomeRows={} }
    local requests = { title="Tome requests awaiting confirmation", lines={}, tomeRows={} }
    local unknown = { title="Unknown or mixed tome state", lines={}, tomeRows={} }
    local enabled = { title="Enabled tomes (client mirror)", lines={}, tomeRows={} }
    local plans = {}
    if wishlist then
        -- Keep also holds the player's opt-outs, not only Wishlist families.
        local optOut = type(settings) == "table" and type(settings.leverOptOut) == "table"
            and settings.leverOptOut or {}
        for _, lever in ipairs(plan.leverPlan.disable) do plans[lever] = "plan: disable" end
        for _, lever in ipairs(plan.leverPlan.keep) do
            plans[lever] = optOut[lever] and "plan: keep enabled (opted out of automatic disabling)"
                or "plan: keep enabled (a Wishlist family uses it)"
        end
    end
    for _, lever in ipairs(plan.leverPlan.skippedNonConformant) do
        plans[lever] = "automatic toggle skipped: unsupported availability data"
    end
    for _, row in ipairs(tomes.rows) do
        local status, target
        if row.observed == "disabled" then status, target = "Disabled", disabled
        elseif row.observed == "enabled" and row.known == true then status, target = "Enabled", enabled
        elseif row.observed == "mixed" then status, target = "Mixed", unknown
        elseif row.known == false and row.observed == "enabled" then status, target = "Undiscovered", unknown
        else status, target = "Unknown", unknown end
        local reason = row.reason
        if row.known == false then
            reason = (reason and (reason .. "; ") or "") .. "undiscovered in the client mirror"
        elseif row.known == nil then
            reason = (reason and (reason .. "; ") or "") .. "discovery state unavailable"
        end
        if tomes.stale then status = status .. " (stale)" end
        -- One entry per tome. Its status is always the observation; a
        -- pending request lists the same entry again, direction in pending.
        local detail = {
            name=row.name, icon=row.icon, iconSource=row.iconSource, leverId=row.lever,
            observed=row.observed, pending=row.pending, known=row.known,
            reason=reason, echoNames=row.echoNames, status=status,
            plan=plans[row.lever], stale=tomes.stale,
        }
        local tail = (reason and ("; " .. reason) or "") .. (detail.plan and ("; " .. detail.plan) or "")
        target.tomeRows[#target.tomeRows + 1] = detail
        target.lines[#target.lines + 1] = row.name .. ": " .. status .. tail
        if row.pending then
            requests.tomeRows[#requests.tomeRows + 1] = detail
            requests.lines[#requests.lines + 1] = row.name .. ": "
                .. (row.pending == "unknown" and "request direction unknown" or (row.pending .. " requested"))
                .. "; awaiting confirmation; last observed: " .. status .. tail
        end
    end
    for _, section in ipairs({disabled, requests, unknown, enabled}) do
        if #section.lines == 0 then
            section.lines[1] = section == requests and "No pending requests recorded for tomes in the known catalog."
                or (tomes.stale and "None observed; state may be stale." or "None observed in this client catalog.")
        end
        sections[#sections + 1] = section
    end
    local est = "no estimate (advisor mode)"
    if wishlist then
        -- The estimate counts known deficits only; no future offer is assumed.
        local e = Ratchet.RunsEstimate(plan, owned, nil, nil)
        est = (e and e.text) or "estimate unavailable"
    end
    sections[#sections + 1] = { title = "Notes", lines = {
        "Compares the assigned Wishlist with the active Saved Build; planned locked targets are not proof of ownership.",
        est,
    } }
    return { sections = sections, version = Nexus.VERSION }
end

local function ScheduleKnownDeadlines()
    local now = GetTime()
    if Adapter.TomeMutationResumeAt then
        local resumeAt = Adapter.TomeMutationResumeAt()
        if resumeAt and resumeAt > now then RequestStepAt(resumeAt) end
    end
    if actionHold.externalUntil and actionHold.externalUntil > now then
        RequestStepAt(actionHold.externalUntil)
    end
    if actionHold.worldSettleUntil and actionHold.worldSettleUntil > now then
        RequestStepAt(actionHold.worldSettleUntil)
    end
    if actionIntent then
        if actionIntent.state == "prepared"
            and actionIntent.readyAt and actionIntent.readyAt > now then
            RequestStepAt(actionIntent.readyAt)
        elseif (actionIntent.state == "submitted"
                or actionIntent.state == "uncertain")
            and actionIntent.expiresAt and actionIntent.expiresAt > now then
            RequestStepAt(actionIntent.expiresAt)
        end
    end
    if save.verifySlot then
        if save.observeReadyAt and save.observeReadyAt > now then
            RequestStepAt(save.observeReadyAt)
        else
            local due = save.observeSchedule[save.observeIndex]
            local when = due and ((save.verifyAt or now) + due) or nil
            if when then
                RequestStepAt(when > now and when or (now + cadence.poll))
            end
        end
    end
    if autoUnlock.contextKey and autoUnlock.contextSince
        and (autoUnlock.contextSince + 2) > now then
        RequestAutoLockAt(autoUnlock.contextSince + 2)
    end
end

local function RunFullStep(trigger, errorSource, work)
    if type(work) ~= "table" then
        work = {staticProbe=true,forceCompile=true,autoLockDue=true}
    end
    trigger = trigger or "other"
    work.trigger = work.trigger or trigger
    sched.forceStep = false
    lastStepContext.outcome = "running"
    recomputeStats.stepAttempts = recomputeStats.stepAttempts + 1
    local ok, err
    local performance = Nexus and Nexus.Performance
    if performance and type(performance.Measure) == "function" then
        ok, err = pcall(performance.Measure, "automation.step", Step, work)
    else
        ok, err = pcall(Step, work)
    end
    if not ok then
        if performance and type(performance.CancelAutomationStep) == "function" then
            pcall(performance.CancelAutomationStep)
        end
        recomputeStats.stepFailures = recomputeStats.stepFailures + 1
        lastStepContext.outcome = "failed"
        SetStatus("error (see /nexus err)")
        RecordError(errorSource or "Main.Step", err)
        return false
    end
    sched.lastFullStepAt = GetTime()
    recomputeStats.fullSteps = recomputeStats.fullSteps + 1
    recomputeStats[trigger] = (recomputeStats[trigger] or 0) + 1
    local triggerKey = fullStepTriggers[trigger] ~= nil and trigger or "other"
    fullStepTriggers[triggerKey] = fullStepTriggers[triggerKey] + 1
    lastStepContext.outcome = "completed"
    AdvanceFallbackDynamicBaseline(work.observedLevel)
    ScheduleKnownDeadlines()
    return true
end

local function MergeDirtyMasks(left, right)
    left, right = tonumber(left) or 0, tonumber(right) or 0
    local merged = 0
    local flag = 1
    while flag <= 16 do
        if math.floor(left / flag) % 2 == 1
            or math.floor(right / flag) % 2 == 1 then
            merged = merged + flag
        end
        flag = flag * 2
    end
    return merged
end

local function CaptureStepRetry(work, levelEvents)
    stepRetry.pending = true
    stepRetry.trigger = work.trigger or "other"
    stepRetry.dirtyMask = tonumber(work.dirtyMask) or 0
    stepRetry.fallbackComponent = work.fallbackComponent
    stepRetry.staticProbe = work.staticProbe and true or false
    stepRetry.forceCompile = work.forceCompile and true or false
    stepRetry.autoLockDue = work.autoLockDue and true or false
    stepRetry.runBoundaryGeneration =
        tonumber(work.runBoundaryGeneration) or 0
    stepRetry.levelEvents = math.max(0, tonumber(levelEvents) or 0)
end

local function ClearStepRetry()
    stepRetry.pending = false
    stepRetry.trigger = "other"
    stepRetry.dirtyMask = 0
    stepRetry.fallbackComponent = nil
    stepRetry.staticProbe = false
    stepRetry.forceCompile = false
    stepRetry.autoLockDue = false
    stepRetry.runBoundaryGeneration = 0
    stepRetry.levelEvents = 0
end

-- The adapter's own unresolved Select. Table fields, not locals: this
-- factory is at Lua 5.1's 200-local limit.
--
-- SelectWait: memory only (no client read, no request). Why the adapter's
-- own Select still holds automation, or nil; then its wait, its recheck count
-- and whether it is overdue (GameAdapter.SelectUnresolved). It names a wait,
-- never a result: a read refresh is not an answer, and Auto off/on is not a
-- grant. An answer may never arrive, so the text says the
-- wait can last the run, and names read refreshes only while they could
-- prove its grant (no same-Echo overlap, its grant not visible yet:
-- GameAdapter.RecheckSelect). A Select flag is "a selection pending", not
-- proof of which one. Player-facing text: spell IDs and local ordinals stay
-- in the support report and the roll record.
actionHold.SelectWait = function()
    if not Adapter.SelectUnresolved then return nil end
    local ordinal, _, _, wait, rechecks, overdue = Adapter.SelectUnresolved()
    if not ordinal then return nil end
    local why = wait == "latch_after_grant"
            and "a matching grant is visible, but the game still shows a selection pending"
        or wait == "ambiguous"
            and "Nexus cannot attribute a grant to this selection alone, and the game does not say which request a grant answers, so no later grant can settle it"
        or wait == "unread"
            and "Nexus could not read the granted Echoes right after sending it, so it cannot tell whether a later grant comes from this selection and no later grant can settle it"
        or wait == "grant"
            and "the game's pending flag cleared, but no matching grant is visible yet"
        or wait == "latch_unknown"
            and "the game's selection state cannot be read right now"
        or wait == "run"
            and "it was sent before a run boundary, so no grant of this run can settle it"
        or "the game shows a selection pending and no result yet"
    local limit = (wait == "ambiguous" or wait == "unread" or wait == "run")
            and "This wait can last until a new run"
        or wait == "latch_after_grant"
            and "While the game shows a selection pending, this wait can last until a new run"
        or "A matching grant may never arrive, so this wait can last until a new run"
    return "waiting for the result of the Echo selection already sent: " .. why
        .. ((wait == "grant" or wait == "latch")
            and "; Nexus re-reads the granted Echoes while Auto is ON and nothing else pauses it" or "")
        .. " -- nothing is resent. " .. limit
        .. "; Auto off and on keeps it, and a /reload drops it without learning or cancelling its result",
        wait, rechecks, overdue
end

-- SelectPoll: once per poll, after GameAdapter.Poll and the poll's one read
-- of the ordinary gate (RunUpdate). It first keeps this poll's clock and
-- facts for the memory-only readers (Effective). (1) The adapter has just
-- resolved an own Select. A tracked Take that a board change left uncertain
-- (ResolveActionIntent) gets its exact grant recorded as its result. One that
-- outlived its watchdog, crossed a world entry or was rechecked is noted by a
-- bounded roll-record boundary, and a proven one gives a prepared intent
-- decided while it waited a new intent beat, so the next action is a fresh
-- decision on the current board and ownership at the normal spacing, never a
-- replay. The crossed intent and the world hold end in DispatchLevelStep.
-- (2) While Auto is ON, outside a loading screen and its settle, it keeps
-- this poll's actionable pause in sel.blocked, in its English wording: the
-- game not ready, the player acting, a rival addon, client auto-accept, or
-- the Orb gate (the key RunUpdate just read; no second gate call). Effective
-- shows that pause first. (3) While an own Select is unresolved and nothing
-- is blocked, the adapter may send its paced read-only granted refresh
-- (GameAdapter.RecheckSelect). The exclusions are read here, not through
-- AutoAllowed: that gate ends the settle, and its world hold is exactly what
-- these rechecks serve. Auto OFF sends nothing; ON resumes it; neither
-- retires the unresolved Select.
actionHold.SelectPoll = function()
    local sel = actionHold.select
    sel.now = GetTime()
    -- Also for Effective: whether the adapter holds any action (an own
    -- Select, any live client latch) as of this poll.
    sel.inFlight = type(Adapter.InFlight) == "function" and Adapter.InFlight() == true
    if Adapter.LastSelectOutcome then
        local ordinal, outcome, recovered = Adapter.LastSelectOutcome()
        if ordinal and ordinal > sel.seen then
            sel.seen = ordinal
            local take = sel.take
            if take and take.selectOrdinal == ordinal then
                sel.take = nil
                if outcome == "proven" then
                    RecordActionLifecycle(take, "confirmed", "grant_observed")
                end
            end
            if recovered and outcome == "proven" and actionIntent
                and actionIntent.state == "prepared" then
                actionIntent.readyAt = GetTime() + cadence.actionIntentBeat
                RequestStepAt(actionIntent.readyAt)
            end
            local recorder = Nexus.RollRecorder
            if recovered and recorder and Adapter.SelectRecoveryFacts then
                local facts = Adapter.SelectRecoveryFacts()
                local row = facts.outcomes[#facts.outcomes] or {}
                -- Whole fields within the recorder's detail limit: a field
                -- that does not fit is left out and " ..." marks it, so no
                -- number is ever cut short. "L#" is local provenance.
                local parts = { tostring(outcome),
                    string.format("L#%d", ordinal),
                    string.format("spell %d", tonumber(row.spellId) or 0),
                    string.format("pre %d", tonumber(row.baseline) or 0),
                    string.format("now %d", tonumber(row.count) or 0),
                    string.format("e%d", tonumber(row.entries) or 0),
                    string.format("r%d", tonumber(row.rechecks) or 0) }
                local limit = tonumber(recorder.LIMITS and recorder.LIMITS.detailBytes) or 48
                local detail = table.concat(parts, " ")
                while #detail > limit and #parts > 1 do
                    parts[#parts] = nil
                    detail = table.concat(parts, " ") .. " ..."
                end
                recorder.Boundary("select_recovery", detail)
            end
        end
    end
    sel.blocked = nil
    if not sched.autoEnabled or actionHold.worldLeaving then return end
    local settle = actionHold.worldSettleUntil
    if settle and sel.now < settle then return end
    local gate = recomputeStats.ordinaryGateKey
    local blocked = not Adapter.Ready() and "the game has not finished loading the character"
        or sel.now < (actionHold.externalUntil or 0) and "user acting"
        or Adapter.RivalDetected() and "Another Echo automation addon is loaded -- disable it"
        or Adapter.AutoAcceptOn() and "client auto-accept re-enabled"
        or gate ~= nil and gate ~= "allowed"
            and (gate:sub(1, 8) == "blocked:" and gate:sub(9) ~= "nil" and gate:sub(9)
                or "Orb state active or unknown")
        or nil
    if blocked then
        -- The English wording, whatever the language: Effective's reason is
        -- also a support report line. Displays say it once, in the active
        -- language (Readout.AutoHoldText -> UserText.Message).
        local text = Nexus.UserText
        local english = text and (text.EnglishMessage or text.Message)
        sel.blocked = english and english(blocked) or blocked
        return
    end
    if not Adapter.RecheckSelect
        or not (Adapter.SelectUnresolved and Adapter.SelectUnresolved()) then
        return
    end
    if Adapter.RecheckSelect() then
        sel.requests = sel.requests + 1
        sel.lastAt = sel.now
        -- One step per recheck (so at the recheck pacing): the HUD shows the
        -- rechecking state now, not at the next fallback recompute.
        RequestStepAt(sel.now)
    end
end

-- Called after the poll's full step (or when no step is due). A same-poll
-- grant or run boundary must get the first chance to end the world hold.
actionHold.ShowWorldNotice = function(now)
    if not actionHold.worldNoticePending then return end
    local ok, err = pcall(function()
        if not actionHold.worldPending then
            actionHold.worldNoticePending = nil
            return
        end
        if not sched.autoEnabled or actionHold.worldLeaving
            or (actionHold.worldSettleUntil
                and now < actionHold.worldSettleUntil)
            or not Adapter.Ready() then return end
        actionHold.worldNoticePending = nil
        -- The gate's wording distinguishes an unresolved Echo selection,
        -- whose own wait may outlive the world hold and an Auto toggle.
        local _, reason = AutoAllowed()
        Print("Auto is ON but paused: " .. reason)
    end)
    if not ok then RecordError("AutomationRuntime.WorldNotice", err) end
end

-- Effective: memory only, for the HUD, M.EffectiveState and the support
-- report. The Auto selection is sched.autoEnabled; this says what it is doing now
-- and why. It reads no client data, no clock, requests nothing and calls no
-- gate (AutoAllowed reads the game and ends the settle): runtime state, the
-- last poll's clock, in-flight fact and actionable pause (SelectPoll) and the
-- adapter's memory-only Select facts. state: "off" (not selected), "paused"
-- (loading screen, settle, a world hold that needs player input, or an
-- actionable pause: the game not ready, the player acting, a rival addon,
-- client auto-accept, the Orb gate -- its reason keeps the wait it
-- interrupts), "waiting" (for a sent action's result, a refused action's
-- board, or a pending client action), "rechecking" (waiting while read-only
-- refreshes can be sent: nothing blocks them now) or "ready" (nothing known
-- here holds it; each action still makes its own checks). The third value,
-- hold, is true for a wait or pause that is not a sent action's normal short
-- answer window (the HUD names it instead of showing automation as acting).
actionHold.Effective = function()
    local sel = actionHold.select
    local now = sel.now or 0
    local wait, kind, rechecks, overdue = actionHold.SelectWait()
    local intent = actionIntent and actionIntent.state
    if not sched.autoEnabled then
        return "off", "Auto is OFF: no rechecks and no automatic actions"
            .. (wait and ("; " .. wait) or ""), false
    elseif actionHold.worldLeaving then
        return "paused", "loading screen (waiting for world entry)", true
    elseif actionHold.worldSettleUntil and now < actionHold.worldSettleUntil then
        return "paused", "settling after world entry", true
    end
    local state, reason, hold = "ready", nil, false
    if wait then
        state = (sel.blocked == nil and (rechecks or 0) > 0
            and (kind == "grant" or kind == "latch")) and "rechecking" or "waiting"
        reason = wait
        hold = overdue == true or kind == "ambiguous" or kind == "unread" or kind == "run"
    elseif actionHold.worldPending then
        -- No grant path ends this hold; player input does: a pause.
        state, reason, hold = "paused", "no confirmed result for "
            .. tostring(actionHold.worldPending.label)
            .. " sent before the loading screen -- turn Auto off and on to continue", true
    elseif intent == "submitted" or intent == "uncertain" or intent == "expired" then
        state, reason = "waiting", "waiting for the result of the automatic "
            .. tostring(actionIntent.action.type) .. " (" .. intent .. ")"
        hold = intent ~= "submitted"
    elseif intent == "rejected" then
        -- "refused" is the game's own refusal; any other reason means Nexus
        -- did not send it (for example a selection already pending).
        local refusal = tostring(actionIntent.lifecycleReason)
        state, reason, hold = "waiting", (refusal == "refused"
                and "the game refused the last automatic "
                or "Nexus did not send the last automatic ")
            .. tostring(actionIntent.action.type) .. " on this choice"
            .. (refusal == "refused" and "" or (" (" .. refusal .. ")"))
            .. "; waiting for a new choice", true
    elseif sel.inFlight then
        state, reason, hold = "waiting", "the game shows an Echo action or selection pending;"
            .. " Nexus sends no Echo action until it clears", true
    end
    local pause = sel.blocked or (now < (actionHold.externalUntil or 0) and "user acting") or nil
    if pause then
        return "paused", pause .. (reason and ("; " .. reason) or ""), true
    end
    return state, reason or "nothing known here holds it", hold
end

    local M = {}

    function M.Initialize()
        save.auditRunId = tonumber(RunRoot() and RunRoot().auditRunCounter) or 0
        local revisions = Nexus and Nexus.Revisions
        if not sched.catalogRevisionUnsubscribe and revisions
            and type(revisions.Subscribe) == "function" then
            sched.catalogRevisionUnsubscribe = revisions.Subscribe(
                revisions.CATALOG_CHANGED, function()
                    if not sched.staticProbeInProgress then RequestRecompute() end
                end)
        end
        return true
    end

    function M.RequestRecompute() return RequestRecompute() end
    function M.RequestStepAt(when) return RequestStepAt(when) end
    function M.StatusLine() return statusLine end
    -- Read-only: "submitted" or "uncertain" while an automatic action waits
    -- for its result (HUD guidance only; it authorizes nothing).
    function M.PendingIntentState()
        local state = actionIntent and actionIntent.state
        -- An expired intent is not a confirmed one: it still counts.
        if state == "submitted" or state == "uncertain" or state == "expired" then return state end
        return nil
    end
    -- Memory only (HUD, support report): the Auto selection, the effective
    -- state, its reason and hold (actionHold.Effective), and the read-only
    -- rechecks this runtime requested for all own Selects. Reads no client
    -- data, requests nothing and calls no authorization gate.
    function M.EffectiveState()
        local state, reason, hold = actionHold.Effective()
        local sel = actionHold.select
        return { selected = sched.autoEnabled == true, state = state, reason = reason,
            hold = hold == true, rechecks = sel.requests, lastRecheckAt = sel.lastAt }
    end
    -- Read-only: true between a loading screen's start and its world entry.
    function M.WorldLeaving() return actionHold.worldLeaving == true end
    function M.AutoEnabled() return sched.autoEnabled end
    function M.AutoAllowed() return AutoAllowed() end
    function M.ToggleAuto()
        local function CommitToggle()
            sched.autoEnabled = not sched.autoEnabled
            if Nexus.RollRecorder then
                Nexus.RollRecorder.Boundary("auto", sched.autoEnabled and "on" or "off")
            end
            if sched.autoEnabled then
                -- Authorization changed, represented data did not. Coalesce one
                -- bounded decision evaluation without invalidating static state.
                sched.authorizationStepPending = true
                -- New player input ends the hold of an action that a loading
                -- screen left unresolved. Its result stays unknown: it is
                -- recorded as uncertain, never as confirmed.
                actionHold.worldPending = nil
                actionHold.worldNoticePending = nil
                if actionIntent and actionIntent.crossedWorld then
                    FinishActionIntent("uncertain", "player_resumed", false)
                end
                -- Latch was only for the OFF→prompt path; Auto ON clears it so
                -- a later OFF + mismatch can ask again. Keep the original
                -- Level-1 dialog open and transition it immediately into live
                -- progress when actionable tome changes remain.
                arm.promptedForAuto = false
                arm.promptOverwritePending = false
                arm.promptEnableInFlight = false
                arm.promptOverwriteContext = nil
                if (UnitLevel("player") or 0) == 1
                    and (arm.promptContinuing or 0) > 0 then
                    Level1TomeProgressUpdate("progress",
                        arm.promptDone or 0, arm.promptTotal or 0)
                elseif (UnitLevel("player") or 0) == 1
                    and (arm.promptUnresolved or 0) > 0 then
                    Level1TomeProgressUpdate("stalled",
                        arm.promptDone or 0, arm.promptTotal or 0)
                elseif Level1TomeProgressFind()
                    and arm.lastPopupMode == "prompt" then
                    Level1TomeProgressHide()
                end
            else
                sched.authorizationStepPending = false
                actionHold.worldNoticePending = nil
                arm.promptOverwritePending = false
                arm.promptEnableInFlight = false
                arm.promptOverwriteContext = nil
                Level1TomeProgressHide()
                if actionIntent and actionIntent.state == "prepared" then
                    local revokedDeadline = actionIntent.readyAt
                    FinishActionIntent("superseded", "authorization_changed", false)
                    if revokedDeadline ~= nil and sched.nextStepAt == revokedDeadline then
                        sched.nextStepAt = nil
                        ScheduleKnownDeadlines()
                    end
                end
            end
            return sched.autoEnabled
        end
        local warning = Nexus.OverwriteWarning
        if sched.autoEnabled then
            if warning and warning.CancelAuto then warning.CancelAuto(M) end
            return CommitToggle()
        end
        if Nexus.OrbRuntime and (Nexus.OrbRuntime.BlocksOrdinaryRolling or Nexus.OrbRuntime.BlocksOrdinary)() then
            SetStatus("Ordinary Automation stays OFF while the Orb operation is active or unresolved.")
            return false
        end
        -- No new authority while the session is paused: OFF stays OFF.
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then
            SetStatus("Auto stays OFF while Nexus is paused. Resume Nexus first.")
            return false
        end
        if not warning or type(warning.RequestAuto) ~= "function" then
            SetStatus("Auto stays OFF: its overwrite warning is unavailable.")
            return false
        end
        if arm.promptOverwritePending and not arm.promptEnableInFlight then
            if not (warning and warning.IsOpen and warning.IsOpen()) then
                arm.promptOverwritePending = false
            end
        end
        -- The callback owns its prompt origin. Shared UI flags are reset when
        -- the Wishlist changes, so they cannot decide whether to revalidate.
        local promptContext
        if arm.promptEnableInFlight then
            promptContext = {
                promptBoundIdentity = arm.promptBoundIdentity,
                promptBoundName = arm.promptBoundName,
                promptWishlistKey = arm.promptWishlistKey,
            }
            arm.promptOverwriteContext = promptContext
        end
        -- Set once the request returned without enabling: a later Yes is then
        -- reported (M.OnAutoApproved), since the request's own reply said OFF.
        local deferred = false
        local requested = warning.RequestAuto(M, function()
            -- Approval belongs to this still-OFF request. Recheck interruption
            -- and Orb exclusion rather than authorizing a stale UI callback.
            if sched.autoEnabled or (Nexus.OrbRuntime and (Nexus.OrbRuntime.BlocksOrdinaryRolling or Nexus.OrbRuntime.BlocksOrdinary)())
                or (Nexus.SessionPause and Nexus.SessionPause.IsPaused()) then
                arm.promptOverwritePending = false
                return false
            end
            if promptContext then
                arm.promptOverwritePending = false
                if arm.promptOverwriteContext ~= promptContext then return false end
                arm.promptOverwriteContext = nil
                local promptSettings = Store.Settings()
                if not promptSettings or not promptSettings.autoDisable then return false end
                if not Level1PromptReady(Adapter) then return false end
                if not Level1PromptStillBound(Adapter, promptContext) then return false end
                local static = sched.staticCache
                if not static or static.wishlistKey ~= promptContext.promptWishlistKey then
                    return false
                end
                local state = Store.State()
                local pendingMap = type(state) == "table"
                    and type(state.tomeTogglePending) == "table"
                    and state.tomeTogglePending or nil
                local disabledNow = Adapter.DisabledLevers and Adapter.DisabledLevers() or {}
                local _, _, continuing = Level1TomeProgressCounts(
                    static.plan, disabledNow, promptSettings, pendingMap,
                    Adapter, arm.visitDir)
                if not (continuing and continuing > 0) then return false end
            end
            local enabled = CommitToggle()
            if Nexus.Panel and Nexus.Panel.SetAuto then Nexus.Panel.SetAuto(enabled) end
            if deferred and enabled and type(M.OnAutoApproved) == "function" then pcall(M.OnAutoApproved) end
            return enabled
        end)
        deferred = true
        return requested
    end
    -- File-scope StaticPopup OnAccept routes here (no New-local upvalue needed).
    -- Revalidate the bound Wishlist, current mismatch, tome permission,
    -- still-at-level-1, and readiness: the player may have flipped autoDisable,
    -- leveled past 1, changed assignment, or resolved the mismatch while the
    -- dialog (or a deferred overwrite warning) was open.
    -- Returns true when Auto is now ON so StaticPopup_OnClick keeps the
    -- original dialog box open on screen while it transitions to progress.
    level1AutoPromptEnable = function()
        if sched.autoEnabled then return true end
        local promptSettings = Store.Settings()
        if not promptSettings or not promptSettings.autoDisable then return false end
        if not Level1PromptReady(Adapter) then return false end
        if not Level1PromptStillBound(Adapter) then return false end
        local static = sched.staticCache
        if not static or static.wishlistKey ~= arm.promptWishlistKey then
            return false
        end
        local state = Store.State()
        local pendingMap = type(state) == "table"
            and type(state.tomeTogglePending) == "table"
            and state.tomeTogglePending or nil
        local disabledNow = Adapter.DisabledLevers and Adapter.DisabledLevers() or {}
        local _, _, continuing = Level1TomeProgressCounts(
            static.plan, disabledNow, promptSettings, pendingMap,
            Adapter, arm.visitDir)
        if not (continuing and continuing > 0) then return false end
        -- Fresh Enable Auto from the prompt: allow the progress dialog again.
        arm.progressDismissed = false
        arm.lastPopupMode = nil
        arm.lastProgressDone = nil
        arm.lastProgressTotal = nil
        arm.promptEnableInFlight = true
        arm.promptOverwritePending = true
        -- This request-origin marker must not survive a dependency exception.
        local toggleOk, toggleError = pcall(M.ToggleAuto)
        arm.promptEnableInFlight = false
        if not toggleOk then error(toggleError, 0) end
        if sched.autoEnabled then
            arm.promptOverwritePending = false
        else
            local warning = Nexus.OverwriteWarning
            if not (warning and warning.IsOpen and warning.IsOpen()) then
                arm.promptOverwritePending = false
            end
        end
        return sched.autoEnabled == true
    end
    level1ProgressDismiss = function()
        arm.progressDismissed = true
    end
    -- Called by Main before the lifecycle sees the event. Returns "held",
    -- "resuming", "revoked" or "off" (Auto was not selected).
    function M.OnWorldEvent(event)
        if Nexus.OverwriteWarning and Nexus.OverwriteWarning.CancelAuto then
            Nexus.OverwriteWarning.CancelAuto(M)
        end
        arm.promptOverwritePending = false
        arm.promptEnableInFlight = false
        if event == "PLAYER_LEAVING_WORLD" then
            actionHold.worldLeaving = true
            actionHold.worldSettleUntil = nil
            actionHold.worldNoticePending = nil
            -- A prepared (unsubmitted) action is dropped, not kept for after
            -- the loading screen. A sent action without a result is marked:
            -- nothing is resent, and it stays unresolved (ResolveActionIntent,
            -- AutoAllowed). (Inline, not a helper local: this factory is at
            -- Lua 5.1's 200-local limit.)
            -- Every request the adapter still sees (GameAdapter.PendingActions;
            -- a live latch next to a Select awaiting its grant is a separate
            -- request, even for the same spell).
            local pendingNow = Adapter.PendingActions()
            local sent = actionIntent and (actionIntent.state == "submitted"
                or actionIntent.state == "uncertain"
                or actionIntent.state == "expired")
            local answer = sent and actionIntent.selectOrdinal and Adapter.SelectOutcome
                and Adapter.SelectOutcome(actionIntent.selectOrdinal)
            if (answer == "refused" or answer == "accepted")
                and not actionIntent.crossedWorld then
                -- The game answered it just before the leave: nothing of it is
                -- pending, so it must not become a world hold.
                ResolveActionIntent(Adapter.Board())
                sent = false
            end
            local sameSpellLatch = false
            for i = 1, #pendingNow do
                local item = pendingNow[i]
                if actionIntent and item.kind == "select"
                    and item.source == "latch"
                    and item.spellId == tonumber(actionIntent.action.spellId) then
                    sameSpellLatch = true
                end
            end
            if actionIntent and actionIntent.state == "prepared" then
                local revokedDeadline = actionIntent.readyAt
                FinishActionIntent("superseded", "world_transition", false)
                if revokedDeadline ~= nil and sched.nextStepAt == revokedDeadline then
                    sched.nextStepAt = nil
                    ScheduleKnownDeadlines()
                end
            elseif sent and not actionIntent.crossedWorld
                and not sameSpellLatch
                and actionIntent.action.type == "take"
                and actionIntent.selectOrdinal and Adapter.SelectOutcome
                and Adapter.SelectOutcome(actionIntent.selectOrdinal) == "proven" then
                -- The adapter has already settled its Select exactly (for
                -- example at level 80, where no StepRun resolves it) and no
                -- other request for the same spell is pending: this is its
                -- result. A Take that was never sent, one with another
                -- same-spell request seen, or a bare count rise cannot be
                -- matched to a grant.
                FinishActionIntent("confirmed", "grant_observed", false)
            elseif sent then
                actionIntent.crossedWorld = true
                FinishActionIntent("uncertain", "world_transition", true)
            end
            -- Also every latch the adapter still holds, with or without a
            -- runtime intent: a board read one poll before the leave may
            -- already have recorded the action as a result, or the player
            -- sent it. A later watchdog release of a latch is not a result.
            -- A grant can end the hold only when a single Select is pending
            -- and it is the adapter's own tracked request (an ordinal; with a
            -- crossed intent, that Take's own spell), and then only by the
            -- adapter's exact settlement of it (DispatchLevelStep). A
            -- player's Select latch has no such provenance: no grant ends its
            -- hold, player input or a run boundary does. A later leave adds
            -- its items to an open hold, and keeps the grant release only if
            -- that same Select is still all that is pending.
            local crossed = actionIntent and actionIntent.crossedWorld
            local held = actionHold.worldPending
            if held or crossed or #pendingNow > 0 then
                local only = #pendingNow == 1 and pendingNow[1] or nil
                local byGrant = only and only.kind == "select"
                    and only.spellId and only.baseline and only.ordinal
                    and only.source ~= "latch"
                    and (not crossed or (actionIntent.action.type == "take"
                        and tonumber(actionIntent.action.spellId) == only.spellId))
                local byReroll = crossed and actionIntent.action.type == "reroll"
                    and actionIntent.rerollOrdinal
                    and (#pendingNow == 0 or (only and only.kind == "reroll"
                        and only.source == "own"))
                -- `ordinal`: the adapter's own Select keeps its local
                -- provenance, so only that request's settlement ends the hold.
                if not held then
                    held = { kinds = {}, label = "",
                        spellId = byGrant and only.spellId or nil,
                        baseline = byGrant and only.baseline or nil,
                        ordinal = byGrant and only.ordinal or nil,
                        rerollOrdinal = byReroll and actionIntent.rerollOrdinal or nil }
                    actionHold.worldPending = held
                elseif held.spellId and #pendingNow > 0
                    and not (byGrant and only.spellId == held.spellId
                        and only.ordinal == held.ordinal) then
                    held.spellId, held.baseline, held.ordinal = nil, nil, nil
                end
                if held.rerollOrdinal and not byReroll then
                    held.rerollOrdinal = nil
                end
                -- Requests per kind, for a truthful reason. A crossed Take is
                -- the adapter's own tracked Select ("own"/"grant") when one is
                -- listed; otherwise it is one more Take request. Freeze,
                -- Banish and Reroll have one client latch each and no grant
                -- path; a crossed one is named once with its latch.
                local counts, tracked = {}, false
                for i = 1, #pendingNow do
                    local kind = tostring(pendingNow[i].kind)
                    kind = kind == "select" and "take" or kind
                    counts[kind] = (counts[kind] or 0) + 1
                    if kind == "take" and pendingNow[i].source ~= "latch" then
                        tracked = true
                    end
                end
                if crossed then
                    local kind = tostring(actionIntent.action.type)
                    if kind == "take" then
                        if not tracked then counts.take = (counts.take or 0) + 1 end
                    elseif not counts[kind] then
                        counts[kind] = 1
                    end
                end
                for kind, n in pairs(counts) do
                    if n > (held.kinds[kind] or 0) then held.kinds[kind] = n end
                end
                held.rerollOnly = held.rerollOrdinal ~= nil
                    and held.kinds.reroll == 1
                for kind in pairs(held.kinds) do
                    if kind ~= "reroll" then held.rerollOnly = false end
                end
                local names, labels = {}, {}
                for kind in pairs(held.kinds) do names[#names + 1] = kind end
                table.sort(names)
                for i = 1, #names do
                    local n = held.kinds[names[i]]
                    labels[i] = n > 1 and (n .. " " .. names[i] .. " requests") or names[i]
                end
                held.label = table.concat(labels, " and ")
            end
            if Nexus.RollRecorder then
                Nexus.RollRecorder.Boundary("world_leave", "")
                actionHold.rolling.decisionId, actionHold.rolling.sig = nil, nil
            end
            return sched.autoEnabled and "held" or "off"
        end
        if event == "PLAYER_ENTERING_WORLD" and Nexus.RollRecorder then
            Nexus.RollRecorder.Boundary("world_enter", "")
        end
        local closesTransition = event == "PLAYER_ENTERING_WORLD"
            and actionHold.worldLeaving
        actionHold.worldLeaving = false
        actionHold.worldSettleUntil = nil
        if closesTransition then
            actionHold.worldSettleUntil = GetTime() + actionHold.worldSettle
            if not sched.autoEnabled then return "off" end
            actionHold.worldNoticePending = actionHold.worldPending ~= nil or nil
            RequestStepAt(actionHold.worldSettleUntil)
            return "resuming"
        end
        actionHold.worldNoticePending = nil
        -- Logout, or an entry this session cannot classify (no leave seen).
        if not sched.autoEnabled then return "off" end
        M.ToggleAuto()
        return "revoked"
    end
    function M.RecomputeStats()
        local out = {}
        for key, value in pairs(recomputeStats) do out[key] = value end
        out.fallbackMismatchFields = {}
        for key, value in pairs(fallback.mismatchFields) do
            out.fallbackMismatchFields[key] = value
        end
        out.fullStepTriggers = {}
        for key, value in pairs(fullStepTriggers) do
            out.fullStepTriggers[key] = value
        end
        out.phaseCounts = {}
        for key, value in pairs(phaseCounts) do
            out.phaseCounts[key] = value
        end
        out.lastStepContext = {}
        for key, value in pairs(lastStepContext) do
            out.lastStepContext[key] = value
        end
        out.actionLifecycle = {}
        for key, value in pairs(actionLifecycleStats) do
            out.actionLifecycle[key] = value
        end
        out.lastActionLifecycle = {}
        for key, value in pairs(lastActionLifecycle) do
            out.lastActionLifecycle[key] = value
        end
        out.autoLockLifecycle = {}
        for key, value in pairs(autoLockLifecycleStats) do
            out.autoLockLifecycle[key] = value
        end
        out.lastAutoLockLifecycle = {}
        for key, value in pairs(lastAutoLockLifecycle) do
            out.lastAutoLockLifecycle[key] = value
        end
        out.autoLockCapacity = {}
        for key, value in pairs(lastAutoLockCapacity) do
            out.autoLockCapacity[key] = value
        end
        out.autoEnabled = sched.autoEnabled
        out.lastFallbackReason = fallback.lastReason
        if type(Adapter.EchoReconcileStats) == "function" then
            local ok, stats = pcall(Adapter.EchoReconcileStats)
            if ok and type(stats) == "table" then out.echoReconcile = stats end
        end
        if type(Adapter.LevelBurstStats) == "function" then
            local ok, stats = pcall(Adapter.LevelBurstStats)
            if ok and type(stats) == "table" then
                out.levelBurst = stats
                out.levelEvents = tonumber(stats.events) or 0
                out.levelBursts = tonumber(stats.bursts) or 0
                out.levelEventsCoalesced = tonumber(stats.coalesced) or 0
            end
        end
        out.nextStepAt = sched.nextStepAt
        out.nextAutoLockAt = sched.nextAutoLockAt
        out.stepRetryPending = stepRetry.pending
        out.lastFullStepAt = sched.lastFullStepAt
        out.lastStaticProbeAt = sched.lastStaticProbeAt
        out.lastFallbackCheckAt = sched.lastFallbackCheckAt
        out.fallbackSeconds = cadence.fallbackRecompute
        return out
    end
    -- The rolling-policy selection: what the saved setting asks for, what is
    -- in force (they differ while an action intent is unresolved), and what
    -- the last decision actually ran, with the fallback reason if any.
    function M.RollingPolicyStatus()
        local rolling = actionHold.rolling
        local selection = Nexus.EchoWeaver and Nexus.EchoWeaver.PolicySelection
        local requested = selection and selection(rolling.requested) or tostring(rolling.requested)
        local inForce = selection and selection(rolling.inForce) or tostring(rolling.inForce)
        return { requested = requested, inForce = inForce,
            changePending = rolling.set and requested ~= inForce or false,
            switches = rolling.switches, lastPolicy = rolling.lastPolicy,
            lastFallback = rolling.lastFallback }
    end
    function M.EffectiveFlags() return EffectiveFlags() end
    function M.LockDesignTargetsFor(wishlist)
        return LockDesignTargetsFor(wishlist)
    end
    function M.WishlistWithLockTargets(wishlist, catalog)
        return WishlistWithLockTargets(wishlist, catalog)
    end
    function M.WishlistProgress(plan, owned, catalog, lockOnlyFamilies, wishlist)
        return WishlistProgress(plan, owned, catalog, lockOnlyFamilies, wishlist)
    end
    function M.LastAutoLockTrace() return autoUnlock.lastTrace end
    function M.RetryAutoLock() return RequestAutoLockRetry() end
    function M.AuditRunId() return save.auditRunId end
    function M.ResetAuditState()
        lastLoggedSig = nil
        save.auditRunStarted = nil
        save.auditRunId = 0
    end
    function M.JournalData() return JournalData() end
    function M.RunFullStep(trigger, errorSource)
        return RunFullStep(trigger, errorSource)
    end
    local function RunUpdate(elapsed)
        sched.pollAccum = sched.pollAccum + (elapsed or 0)
        if sched.pollAccum < cadence.poll then
            -- Early poll (docs/ROLLING_LATENCY.md). The loop normally waits for the
            -- next 0.2 s tick, which adds up to 0.2 s after every server reply and
            -- after every scheduled deadline. While Auto is ON, and at most once per
            -- 0.05 s, the same poll runs at once when (a) a scheduled step is due, or
            -- (b) the client reports a board or Echo-data notification the poll would
            -- reconcile. Nothing else changes: the poll, the confirmation rules, the
            -- in-flight and grant holds, the 0.4 s intent beat and the authorization
            -- checks run exactly as before, only earlier. Two scalar reads per frame
            -- while Auto is ON, none while it is OFF.
            if not sched.autoEnabled or sched.pollAccum < 0.05 or Nexus.EarlyPollDisabled
                or recomputeStats.earlyBlocked or stepRetry.pending then
                return
            end
            local due = sched.nextStepAt ~= nil and GetTime() >= sched.nextStepAt
            if not due and not (Adapter.NotificationPending
                and Adapter.NotificationPending()) then
                return
            end
            recomputeStats.earlyPolls = (recomputeStats.earlyPolls or 0) + 1
        end
        sched.pollAccum = 0
        recomputeStats.polls = recomputeStats.polls + 1
        local performance = Nexus and Nexus.Performance
        local startedAt
        if performance and type(performance.Begin) == "function" then
            local okStarted, value = pcall(performance.Begin,
                "gameadapter.poll")
            if okStarted then startedAt = value end
        end
        local okPoll, errPoll = pcall(Adapter.Poll)
        if startedAt and performance and type(performance.Finish) == "function" then
            pcall(performance.Finish, "gameadapter.poll", startedAt)
        end
        -- A failing poll or step is never retried early (state is kept in recomputeStats:
        -- this chunk is at Lua's local-variable limit).
        recomputeStats.earlyBlocked = not okPoll or nil
        if not okPoll then
            recomputeStats.pollFailures = recomputeStats.pollFailures + 1
            SetStatus("error (see /nexus err)")
            RecordError("GameAdapter.Poll", errPoll)
            return
        end

        local boardDirty, slotsDirty, dataDirty, autoLockDirty =
            false, false, false, false
        local staticDependencyDirty = false
        local levelEvents = 0
        local runBoundaryGeneration = 0
        if Adapter.ConsumeDirty then
            local okDirty, board, slots, data, lock,
                slotsRevision, activeSlotRevision,
                grantedRevision, ownedRevision,
                lockedRevision, lockedLocalRevision,
                discoveryRevision, leverRevision,
                staticDirty
            okDirty, board, slots, data, lock,
                slotsRevision, activeSlotRevision,
                grantedRevision, ownedRevision,
                lockedRevision, lockedLocalRevision,
                discoveryRevision, leverRevision,
                staticDirty, levelEvents, runBoundaryGeneration =
                    pcall(Adapter.ConsumeDirty)
            if okDirty then
                boardDirty, slotsDirty, dataDirty = board and true or false,
                    slots and true or false, data and true or false
                autoLockDirty = lock and true or false
                if lock == nil then
                    autoLockDirty = slotsDirty or dataDirty
                end
                UpdateProjectionRevisions(slotsRevision, activeSlotRevision,
                    grantedRevision, ownedRevision,
                    lockedRevision, lockedLocalRevision,
                    discoveryRevision, leverRevision)
                staticDependencyDirty = staticDirty == true
                    or (staticDirty == nil
                        and type(slotsRevision) ~= "number" and dataDirty)
            else
                UpdateProjectionRevisions()
                sched.forceStep = true
                sched.staticInvalidated = true
                RecordError("GameAdapter.ConsumeDirty", board)
            end
        end
        -- The ordinary-board gate (Orb state known/pending, Orb ownership)
        -- can change with no board, slot or ownership change, and the game
        -- sends no event for it. One scalar comparison per poll (poll cadence,
        -- not per frame) turns such a change into one coalesced decision
        -- evaluation, the same bounded trigger that an authorization change
        -- uses. It reads the gate only, invalidates no static state and
        -- submits nothing itself. State lives in recomputeStats because this
        -- chunk is at Lua's local-variable limit.
        -- The session pause (issue #171) is part of this key: Pause and Resume
        -- each give one such evaluation, and SelectPoll reads the paused key
        -- as an actionable pause, so it sends no read-only recheck.
        if type(Adapter.OrdinaryBoardAllowed) == "function" then
            local okGate, gateAllowed, gateWhy = pcall(Adapter.OrdinaryBoardAllowed)
            local gateKey = not okGate and "error"
                or (gateAllowed and "allowed" or ("blocked:" .. tostring(gateWhy)))
            if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then
                gateKey = "blocked:Nexus paused for this session"
            end
            if gateKey ~= recomputeStats.ordinaryGateKey then
                if recomputeStats.ordinaryGateKey ~= nil then
                    recomputeStats.ordinaryGateChanges =
                        (recomputeStats.ordinaryGateChanges or 0) + 1
                    sched.authorizationStepPending = true
                end
                recomputeStats.ordinaryGateKey = gateKey
            end
        end
        -- The adapter's own unresolved Select: its outcome edge, this poll's
        -- actionable pause (from the gate key just read, not a second gate
        -- call) and the paced read-only rechecks (actionHold.SelectPoll).
        -- Never a resend.
        local okSelect, errSelect = pcall(actionHold.SelectPoll)
        if not okSelect then RecordError("AutomationRuntime.SelectPoll", errSelect) end
        local now = GetTime()
        local boundaryDirty = type(runBoundaryGeneration) == "number"
            and runBoundaryGeneration > save.lastRunBoundaryGeneration
        local retrying = stepRetry.pending
        local isDirty = boardDirty or slotsDirty or dataDirty or boundaryDirty
        local deadlineDue = sched.nextStepAt ~= nil and now >= sched.nextStepAt
        local autoLockDeadlineDue = sched.nextAutoLockAt ~= nil
            and now >= sched.nextAutoLockAt
        local fallbackDue = (now - sched.lastFallbackCheckAt) >= cadence.fallbackRecompute
        local fallbackRepair = false
        local fallbackMismatch = nil
        local fallbackSnapshot = nil
        local fallbackStatic = false
        if fallbackDue then
            local performance = Nexus and Nexus.Performance
            if performance and type(performance.Measure) == "function" then
                fallbackRepair, fallbackMismatch, fallbackSnapshot = performance.Measure(
                    "automation.fallback.check", FallbackNeedsRepair, now)
            else
                fallbackRepair, fallbackMismatch, fallbackSnapshot =
                    FallbackNeedsRepair(now)
            end
            if fallbackRepair and projectionRevisions.valid
                and type(fallbackSnapshot) == "table" then
                UpdateProjectionRevisions(
                    fallbackSnapshot.slots, fallbackSnapshot.activeSlot,
                    fallbackSnapshot.granted, projectionRevisions.owned,
                    fallbackSnapshot.locked, projectionRevisions.lockedLocal,
                    fallbackSnapshot.discovery, projectionRevisions.levers)
            end
            if not fallbackRepair and not (sched.forceStep
                or sched.authorizationStepPending or isDirty or autoLockDirty
                or deadlineDue or autoLockDeadlineDue or retrying) then
                recomputeStats.skipped = recomputeStats.skipped + 1
                actionHold.ShowWorldNotice(now)
                return
            end
            fallbackStatic = fallbackRepair
                and fallback.staticComponents[fallbackMismatch] == true
            if fallbackStatic then sched.staticInvalidated = true end
        end
        if not (sched.forceStep or sched.authorizationStepPending
            or isDirty or autoLockDirty or deadlineDue
            or autoLockDeadlineDue or fallbackRepair or retrying) then
            recomputeStats.skipped = recomputeStats.skipped + 1
            actionHold.ShowWorldNotice(now)
            return
        end
        if deadlineDue then sched.nextStepAt = nil end
        if autoLockDeadlineDue then sched.nextAutoLockAt = nil end
        local forced = sched.forceStep
        local authorizationRequested = sched.authorizationStepPending
        sched.authorizationStepPending = false
        local freshTrigger = sched.forceStep and "forced"
            or fallbackRepair and "fallbacks"
            or (isDirty or autoLockDirty) and "dirty"
            or (deadlineDue or autoLockDeadlineDue) and "deadlines"
            or authorizationRequested and "explicit"
            or nil
        local trigger = freshTrigger
            or (retrying and stepRetry.trigger)
            or "fallbacks"
        local repairStarted
        local performance = Nexus and Nexus.Performance
        if fallbackRepair and performance
            and type(performance.Begin) == "function" then
            local okStarted, value = pcall(performance.Begin,
                "automation.fallback.repair")
            if okStarted then repairStarted = value end
        end
        local burstRenderBefore = phaseCounts.overlayRender
        local burstAutoLockBefore = autoLockLifecycleStats.submitted
            + autoLockLifecycleStats.rejected
        local work = {
            trigger=trigger,
            dirtyMask=(boardDirty and 1 or 0)
                + (slotsDirty and 2 or 0)
                + (dataDirty and 4 or 0)
                + (autoLockDirty and 8 or 0)
                + (boundaryDirty and 16 or 0),
            fallbackComponent=fallbackMismatch,
            staticProbe=sched.staticInvalidated or forced or slotsDirty
                or staticDependencyDirty or fallbackStatic,
            forceCompile=forced,
            autoLockDue=forced or slotsDirty or dataDirty
                or autoLockDirty or autoLockDeadlineDue or fallbackRepair,
            runBoundaryGeneration=runBoundaryGeneration,
        }
        local retryLevelEvents = 0
        if retrying then
            retryLevelEvents = stepRetry.levelEvents
            work.dirtyMask = MergeDirtyMasks(
                work.dirtyMask, stepRetry.dirtyMask)
            work.fallbackComponent = work.fallbackComponent
                or stepRetry.fallbackComponent
            work.staticProbe = work.staticProbe or stepRetry.staticProbe
            work.forceCompile = work.forceCompile or stepRetry.forceCompile
            work.autoLockDue = work.autoLockDue or stepRetry.autoLockDue
            work.runBoundaryGeneration = math.max(
                tonumber(work.runBoundaryGeneration) or 0,
                tonumber(stepRetry.runBoundaryGeneration) or 0)
            ClearStepRetry()
            recomputeStats.stepRetries = recomputeStats.stepRetries + 1
        end
        local stepSucceeded = RunFullStep(trigger, "Main.Step", work)
        actionHold.ShowWorldNotice(now)
        if not stepSucceeded then
            if retrying then
                recomputeStats.stepRetryExhausted =
                    recomputeStats.stepRetryExhausted + 1
            else
                CaptureStepRetry(work, levelEvents)
            end
        end
        local burstLevelEvents = (tonumber(levelEvents) or 0)
            + (tonumber(retryLevelEvents) or 0)
        if burstLevelEvents > 0
            and type(Adapter.RecordLevelBurstPump) == "function" then
            local burstActions = lastStepContext.actionAttempted and 1 or 0
            burstActions = burstActions
                + math.max(0, autoLockLifecycleStats.submitted
                    + autoLockLifecycleStats.rejected - burstAutoLockBefore)
            pcall(Adapter.RecordLevelBurstPump, burstLevelEvents,
                stepSucceeded and 1 or 0,
                math.max(0, phaseCounts.overlayRender - burstRenderBefore),
                burstActions)
        end
        if repairStarted and performance
            and type(performance.Finish) == "function" then
            pcall(performance.Finish, "automation.fallback.repair", repairStarted, {
                trigger="fallback",
                mismatch=fallbackMismatch,
            })
        end
    end

    function M.OnUpdate(elapsed)
        local performance = Nexus and Nexus.Performance
        if performance and type(performance.Measure) == "function" then
            return performance.Measure("automation.update", RunUpdate, elapsed)
        end
        return RunUpdate(elapsed)
    end

    -- For passive readers (support report) that must neither create nor step
    -- a runtime: the newest instance answers M.EffectiveState (memory only).
    Nexus.AutomationEffectiveState = M.EffectiveState

    return M
end
