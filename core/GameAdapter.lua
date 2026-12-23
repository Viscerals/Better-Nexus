-- Nexus: core/GameAdapter.lua
-- The adapter for the Echo services of ProjectEbonhold.* and for
-- _G["ProjectEbonholdOptionsService"]. The Orb adapter and runtime and the
-- Callboard, Journal, server status and panel windows read their own parts
-- of ProjectEbonhold directly. Every getter here deep-copies (the client
-- returns live internal tables by reference). Owns the availability
-- predicates, the charge ledger, the whole-loop in-flight gate (released by
-- polling the client's private pending* latches -- freeze success emits no
-- signal at all, banish lands via PerkUI.UpdateSinglePerk), the per-LEVER
-- tome-toggle pending set, and the run-boundary / owned-sync trust model.

Nexus = Nexus or {}
Nexus.GameAdapter = {}
local A = Nexus.GameAdapter
A.DIAGNOSTIC_PASSIVE = false

-- Hot-path WoW API locals (Poll and its callees run ~5 Hz). UnitLevel is
-- captured once. GetTime stays global so offline fixtures can replace it
-- after load (tome pause provenance) without adding another New-scope local
-- at the 200-local ceiling. IsAddOnLoaded stays on _G for the same reason
-- (rival_picker_detection).
local UnitLevel = UnitLevel

-- Tome observations are session-only. No Store/history owner is used here.
-- The working arm summary and 16 ring rows are allocated once, not per beat.
-- Repeated multi-lever scans commit only if their final primitive facts change.
do
    local fields = {"level","visited","passed","gate","keep","disable",
        "checked","noKnown","optOut","disabled","done","lastLever","knownKind","known","knownMember","assignmentSequence"}
    local eventFields = {"seq","kind","code","lever","want","member","rawKind","cur","age","visited","passed"}
    local codes = {not_observed=true,auto=true,permission=true,plan=true,advisor=true,
        discovery=true,pause=true,spacing=true,eligible=true,opt_out=true,disabled=true,
        visit_done=true,expired_retry=true,candidate=true,no_known_member=true,
        accepted=true,refused=true,
        passive=true,["no api"]=true,["unknown lever"]=true,["non-conformant lever"]=true,
        ["not level 1"]=true,pending=true,already=true,mirror_match=true,
        catalog_missing=true,expired=true,first=true,loadout=true,unknown=true}
    local kinds = {boolean=true,["nil"]=true,number=true,string=true,table=true,
        ["function"]=true,userdata=true,thread=true,mixed=true,not_evaluated=true,unknown=true}
    local f = {schema=1,cap=16,revision=0,sequence=0,count=0,head=1,dropped=0,
        armObserved=false,active=false,attempts=0,accepted=0,associations=0,
        arm={},work={},assignment={observed=false},transaction={observed=false},
        tracked={observed=false},resolution={observed=false},pause={observed=false},events={}}
    for i=1,16 do f.events[i]={} end
    local function id(v)
        return type(v)=="number" and v==math.floor(v) and v>=0 and v<=2147483647 and v or 0
    end
    local function code(v) return type(v)=="string" and codes[v] and v or "unknown" end
    local function kind(v) return type(v)=="string" and kinds[v] and v or "unknown" end
    local function boolean(v) if type(v)=="boolean" then return v end end
    local function emit(event,reason,lever,want,member,rawKind,cur,age,visited,passed)
        local index
        if f.count<16 then index=((f.head+f.count-1)%16)+1;f.count=f.count+1
        else index=f.head;f.head=(f.head%16)+1;f.dropped=f.dropped+1 end
        f.sequence=f.sequence+1;f.revision=f.revision+1
        local row=f.events[index]
        row.seq=f.sequence;row.kind=event;row.code=code(reason);row.lever=id(lever)
        row.want=boolean(want);row.member=id(member)
        row.rawKind=kind(rawKind);row.cur=boolean(cur)
        row.age=type(age)=="number" and age>=0 and age<8640000 and age or nil
        row.visited=id(visited);row.passed=id(passed)
    end
    function A.TomeObservationBegin()
        f.armObserved=true;f.active=true
        local w=f.work
        w.level=0;w.visited=0;w.passed=0;w.gate="not_observed";w.keep=0;w.disable=0
        w.checked=0;w.noKnown=0;w.optOut=0;w.disabled=0;w.done=0;w.lastLever=0
        w.knownKind="not_evaluated";w.known=nil;w.knownMember=0
        w.assignmentSequence=f.associations
    end
    function A.TomeObservationGate(level,visited,passed,reason,keep,disable)
        if not f.active then return end
        local w=f.work;w.level=id(level);w.visited=id(visited);w.passed=id(passed)
        w.gate=code(reason);w.keep=id(keep);w.disable=id(disable)
    end
    function A.TomeObservationDecision(lever,reason)
        if not f.active then return end
        local w=f.work;w.checked=w.checked+1;w.lastLever=id(lever)
        if reason=="opt_out" then w.optOut=w.optOut+1
        elseif reason=="disabled" then w.disabled=w.disabled+1
        elseif reason=="visit_done" then w.done=w.done+1
        elseif reason=="no_known_member" then w.noKnown=w.noKnown+1 end
    end
    function A.TomeObservationKnown(lever,rawKind,known,member)
        if not f.active then return end
        f.work.lastLever=id(lever);f.work.knownKind=kind(rawKind);f.work.known=known==true
        f.work.knownMember=known==true and id(member) or 0
    end
    function A.TomeObservationEnd()
        if not f.active then return end
        f.active=false
        local changed=false
        for _,key in ipairs(fields) do if f.arm[key]~=f.work[key] then changed=true;break end end
        if changed then
            for _,key in ipairs(fields) do f.arm[key]=f.work[key] end
            emit("arm",f.arm.gate,f.arm.lastLever,nil,f.arm.knownMember,f.arm.knownKind,nil,nil,f.arm.visited,f.arm.passed)
        end
    end
    function A.TomeObservationAssignment(which,loadout,wishlist)
        f.associations=f.associations+1
        local a=f.assignment;a.observed=true;a.kind=code(which);a.loadout=id(loadout)
        a.wishlist=id(wishlist);a.sequence=f.associations
        emit("assignment",a.kind,a.wishlist,nil,a.loadout,"not_evaluated")
    end
    function A.TomeObservationAttempt(lever,want,reason,member,rawKind,cur)
        f.attempts=f.attempts+1
        local t=f.transaction;t.observed=true;t.lever=id(lever);t.want=want==true
        t.admission=code(reason);t.member=id(member);t.rawKind=kind(rawKind)
        t.cur=boolean(cur)
        if reason=="accepted" then
            f.accepted=f.accepted+1
            local tracked=f.tracked
            tracked.observed=true;tracked.lever=t.lever;tracked.want=t.want
            tracked.member=t.member;tracked.rawKind=t.rawKind
            tracked.pending=true;tracked.acceptedOrdinal=f.accepted
        end
        emit("attempt",t.admission,t.lever,t.want,t.member,t.rawKind,t.cur)
    end
    function A.TomeObservationResolve(lever,want,outcome,cur,rawKind,age)
        local r=f.resolution;r.observed=true;r.lever=id(lever);r.want=want==true
        r.outcome=code(outcome);r.cur=boolean(cur);r.rawKind=kind(rawKind)
        r.age=type(age)=="number" and age>=0 and age<8640000 and age or nil
        if f.tracked.observed and f.tracked.lever==r.lever and f.tracked.want==r.want then
            f.tracked.pending=false
        end
        emit("resolution",r.outcome,r.lever,r.want,0,r.rawKind,r.cur,r.age)
    end
    function A.TomeObservationPause(source,remaining)
        -- Copy only the result of a normal guard read. Reports never probe bags,
        -- popups or clocks, and no item names, links or popup text are retained.
        local p=f.pause;p.observed=true
        p.source=(source=="bag" or source=="popup" or source=="settling"
            or source=="clear") and source or "unknown"
        if source=="bag" or source=="popup" then p.lastPositive=source end
        p.remainingSeconds=type(remaining)=="number" and remaining>=0
            and remaining<8640000 and math.ceil(remaining) or nil
    end
    function A.TomeObservationFacts()
        -- Clone only the bounded, already-observed primitives. No facade,
        -- Store, service, clock, callback, poll or repair is entered.
        local out={schema=1,cap=16,revision=f.revision,retained=f.count,dropped=f.dropped,
            armObserved=f.armObserved,armInProgress=f.active,attempts=f.attempts,
            accepted=f.accepted,arm={},assignment={},transaction={},tracked={},resolution={},pause={},events={}}
        for _,key in ipairs(fields) do out.arm[key]=f.arm[key] end
        for _,name in ipairs({"assignment","transaction","tracked","resolution","pause"}) do
            for key,value in pairs(f[name]) do out[name][key]=value end
        end
        for i=1,f.count do
            local row=f.events[((f.head+i-2)%16)+1];local copy={}
            for _,key in ipairs(eventFields) do copy[key]=row[key] end
            out.events[i]=copy
        end
        return out
    end
end

-- Explicit opt-in, memory-only detail. The ordinary path reads no detail clock
-- and creates no scope/closure; Performance owns bounded nesting when enabled.
local function AssignmentMeasure(name, callback, ...)
    local performance = Nexus.Performance
    if performance and performance.DetailAssignmentEnabled
        and performance.DetailAssignmentEnabled() then
        return performance.MeasureAssignmentDetail(name, callback, ...)
    end
    return callback(...)
end
local function AssignmentCount(name, amount)
    local performance = Nexus.Performance
    if performance and performance.DetailAssignmentEnabled
        and performance.DetailAssignmentEnabled() then
        performance.NoteAssignmentCount(name, amount)
    end
end
local function AssignmentBranch(name)
    local performance = Nexus.Performance
    if performance and performance.DetailAssignmentEnabled
        and performance.DetailAssignmentEnabled() then
        performance.NoteAssignmentBranch(name)
    end
end

-- Forward-declare every closure-captured local (Lua 5.1 scoping rule).
local Store

-- MASTER-RC-001 (amendment 10). Store.State() is a DURABLE_READ and returns a
-- defensive copy; writing through it would be a silent no-op. Every write to
-- per-character state goes through StoreAuthorityOwnerV1.UpdateStateV1, the
-- architecture's counted private mutation entry (lines 1907-1912). Read-only
-- uses of Store.State() below are unchanged.
-- `readLive` (no mutator): the owner's read-only entry for the same live row,
-- for an identity sentinel; it compares and invalidates nothing.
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
local callbacks
local catalogCache, playerMaskCache
local catalogObservedRef, catalogObservedHint
local catalogPublishedCanonical, catalogPublishedHash
local catalogFailureMessage
-- NX-01 scheduled verifier: the one pending pass (nil when none), the pass
-- serial, the reused spell-ID stamps that reject a row seen twice in one pass,
-- and its functions (Drop, Start). One main-chunk local: this chunk is close
-- to the Lua limit of 200 active locals. See the verifier block below.
local catalogVerify = {pass=nil, serial=0, seen={}}
local catalogStatus = {
    checks=0, fastHits=0, equivalent=0, rebuilds=0,
    failures=0, familyBlocks=0, scheduled=false,
    intervalVerified=0, intervalFallbacks=0, intervalAbandoned=0,
}
local boardDirty, slotsDirty, dataDirty = true, true, true
local staticDirty = false
local lastBoardSig
local boardNotificationPending = false
local inFlightKind, inFlightSig, pendingOwnPick, pendingOwnBaseline
-- The adapter's own Select after its client latch cleared -- whatever the
-- board did (moved on, stayed the same or went away) -- while its exact grant
-- is not proven: the same table as selectRecovery.record, in phase "grant".
-- Boards auto-chain and the granted mirror can lag the next board by one
-- pick, and a cleared latch is no result either way, so this keeps the Select
-- "in flight" -- blocking a duplicate Select and every dependent action --
-- until ConfirmAwaitingGrant proves its grant or a run boundary voids it. It
-- is intent, never ownership: Owned() reads the granted mirror only. It used
-- to be recordedPicks, which Owned() merged into ownership (issue #62).
local awaitingGrant = nil
-- The adapter's own Select from its submission until its exact grant is
-- proven or a run boundary voids it; awaitingGrant is this same record once
-- the client's latch has cleared. Memory only and bounded: `record` is the
-- one unresolved Select (no second one is sent while it is in flight) and
-- `outcomes` keeps the last few resolved ones. `ordinal` counts this
-- session's own submissions: local provenance, never a server token. A
-- watchdog expiry, a loading screen, a cleared latch or any board is not its
-- result (ConfirmAwaitingGrant). `choice` is the choice table the last one was
-- sent for (A.SelectOutcome). `staleList` is the granted list that predates the
-- last accepted pick, the player's or its own (selectRecovery.ListStale). The
-- RECHECK fields pace the read-only granted refreshes the runtime asks for
-- while Auto is ON and the world has settled (A.RecheckSelect): an early
-- burst, then a slow cadence.
local selectRecovery = { ordinal = 0, record = nil, outcomes = {},
    RECHECK_AFTER = 10, EARLY = 3, EARLY_SPACING = 4, SLOW_SPACING = 25,
    MAX_OUTCOMES = 4 }

-- Ends the own Select's wait and keeps its facts in `outcomes`: "proven"
-- (ConfirmAwaitingGrant saw its exact grant), "voided" (a run boundary
-- ended it with its result unknown), "refused" (the client's own refused
-- result: selectRecovery.NoteResult) or "accepted" (the client accepted it,
-- but its later granted lists never showed it: answered, never owned).
local function FinishOwnSelect(outcome)
    local own = selectRecovery.record
    if not own then return end
    selectRecovery.record = nil
    if awaitingGrant == own then awaitingGrant = nil end
    own.outcome, own.resolvedAt = outcome, GetTime()
    local outcomes = selectRecovery.outcomes
    outcomes[#outcomes + 1] = own
    while #outcomes > selectRecovery.MAX_OUTCOMES do table.remove(outcomes, 1) end
end
-- The client's answer to the own Select, from its selection-result handler
-- (perks_service.lua, source sha256 301446e2...). Its SelectPerk sends nothing
-- while pendingSelectSpellId is set, and only that handler clears it, so the
-- first result after the own send is the own Select's. Accepted: it clears the
-- choice and calls EchoJournal.NotifyNewEcho (its only caller). Refused: it
-- keeps the choice and calls PerkUI.ResetSelection, which it also calls for
-- every Banish answer (never for a Freeze). An own Select that overlapped a
-- Banish or another Echo's Select takes no result (`mixed`). Called from
-- those two post-hooks, before any later client code runs; memory only.
-- Accepted is no ownership: the grant is still the only proof of that.
selectRecovery.NoteResult = function(result, perks)
    local own = selectRecovery.record
    if not own or own.phase ~= "latch" or own.receipt ~= nil
        or own.mixed or type(perks) ~= "table"
        or rawget(perks, "pendingSelectSpellId") ~= nil then
        return
    end
    own.receipt = result
    if result == "accepted" then
        own.acceptedAt, selectRecovery.acceptedList = GetTime(), selectRecovery.staleList
    end
end
local ownedProjectionRevision = 0
local lockedProjectionRevision = 0
local leverProjectionRevision = 0
local wishlistProjectionRevision = 0
local wishlistEvidenceObservations = {}
local ledger = { banish = nil, reroll = nil, freeze = nil, runDataRef = nil,
    banishThisPush = false,
    rerollRecovery = { ordinal = 0, record = nil, externalEpoch = 0 } }
local selfFreezeSig, selfFreezeIndex
local lastBuildOpAt = -10
local ownedSyncedFlag, ownedRequestAt, ownedRetries = false, nil, 0
local selfCalling = false
local ownedSeen = false
local ownedGeneration, ownedConfirmedGeneration = 0, -1
local ownedRequestGeneration = -1
local ownedBaselineRef, ownedBaselineSig = nil, nil
local boundaryAt = 0     -- time of last run boundary / PEW (owned-sync settle)
local GHOST_OWNED = 25   -- level-1 owned count at/above which we suspect a dead-run ghost
-- Diagnostics only (A.OwnershipTrustView): the facts the last normal Owned()
-- and the last normal LockedOwned() evaluation saw, each with the time of its
-- own read. Memory only; written in place by those two reads and nothing else.
-- No decision reads them.
local ownedSample, lockedSample = {}, {}
local pewDone = false
local externalActionSeen = false
local uiHooksInstalled = {
    Show = false,
    UpdateSinglePerk = false,
    OnDataChanged = false,
}
local serviceHooksInstalled = {
    SelectPerk = false,
    BanishPerk = false,
    FreezePerk = false,
    RequestReroll = false,
}
local tomeMutationPausedUntil = 0
-- per-latch watchdog: a client latch stuck >10s with no reply is DEAD until
-- it clears (per-action, like the client itself) and no longer stalls the
-- whole loop -- except the adapter's own Select, which stays held with its
-- provenance, and a voided Select's flag, which holds every Echo action until
-- it clears (WatchLatches). A dead Select flag is still a set flag: it keeps
-- Select admission closed (A.Take), as a dead Freeze flag keeps Freeze closed.
local latchSince, deadLatch = {}, {}
local slotsRetryAt, slotsRetries = nil, 0
local slotsRefreshAt = 0
local lastAutoAcceptState, lastRivalState = nil, nil
-- Recycled scratch arrays for Poll callees that previously allocated {} every
-- beat (ReconcileLegacyAssignments gate walk; ResolveInFlight board fingerprint).
local legacyPartsScratch, legacyPlanScratch, resolvePartsScratch = {}, {}, {}
local echoNotificationPending = false
local echoSnapshot = nil
local echoActiveSlot = 0
local echoVerifiedAt = nil
-- Display-only reuse (NX-02; see A.EchoActiveSlotGeneration). The record of
-- the last clean scan a display read made: {at, pe, svc, guid}, or nil. Every
-- scan clears it first; only a clean display scan sets it again. The window is
-- this fixed constant; no caller value changes it.
local ECHO_DISPLAY_REUSE_SECONDS = 1
local echoDisplayReuse = nil
-- The Echo fields the strict check rejected at the last scan: field -> reason.
-- Current state only (never the last accepted one); see CaptureEchoSnapshot.
local echoRejected = {}
-- Presentation only. CaptureEchoSnapshot keeps an unreadable (nil) active
-- slot as 0, as it always has for automation, so the activeSlot field and
-- generation cannot show an unknown <-> known change that ReadSlots reports
-- as activeKnown. known: that knownness at the last capture (nil before the
-- first); generation: how often it changed between captures. Only
-- A.PresentationRevisions reads it. Nothing is marked dirty, and the
-- snapshot, ConsumeDirty and the stats are unchanged. It is held as
-- echoGenerations.knownness, not as its own main-chunk local (this chunk is at
-- the Lua 5.1 limit of 200 active locals). It is not one of ECHO_FIELDS, and
-- echoGenerations is only read field by field, so nothing walks or exports it.
local echoGenerations = {
    slots=0, granted=0, locked=0, discovery=0, activeSlot=0,
    knownness = { known=nil, generation=0 },
}
local echoStatus = {
    slotRequests=0, notifications=0, reconciliations=0, scans=0, cacheHits=0,
    equivalentNotifications=0, equivalentFallbacks=0,
    semanticChanges=0, failures=0, associationRefreshes=0,
    fieldChanges={slots=0,granted=0,locked=0,discovery=0,activeSlot=0},
    dirtyReasons={slots=0,data=0},
    lastReason="",
}
-- Session-only aggregate work indicators for the projections consumed inside
-- AutomationRuntime.Step. Counts are fixed-shape, contain no spell IDs or
-- payloads, and never participate in revisions, dirtying, or gameplay logic.
local projectionStatus = {
    board={calls=0,cards=0,notifications=0,equivalent=0},
    slots={calls=0,slots=0,echoes=0},
    owned={calls=0,entries=0,distinct=0},
    locked={calls=0,spells=0,copies=0},
    levers={calls=0,levers=0,memberChecks=0},
    wishlist={calls=0},
}
-- Fixed session-only proof for rapid level notifications. The event handler
-- only increments scalars and the existing dirty bit; no per-level rows,
-- callbacks, timers, or scheduler work are retained.
local levelBurstStatus = {
    events=0,bursts=0,coalesced=0,pending=0,queueHighWater=0,
    pumps=0,recomputes=0,renders=0,actions=0,
    lastEvents=0,lastLevel=0,lastWorkPerPump=0,maxWorkPerPump=0,
    runBoundaryArmed=false,runBoundaryGeneration=0,
}

local function MarkWishlistPresentationDirty()
    wishlistProjectionRevision = wishlistProjectionRevision + 1
end

local function MarkWishlistProjectionDirty()
    dataDirty = true
    staticDirty = true
    wishlistEvidenceObservations = {}
    MarkWishlistPresentationDirty()
    -- Marks a held-open Journal page only (no read); the UI may be absent.
    local journal = Nexus.JournalTab
    if journal and type(journal.Invalidate) == "function" then pcall(journal.Invalidate) end
end

local CORRECTED_CLASS_MASKS = {
    -- PerkClassMasks.DRUID is a client bug (0x200); every Druid DB row uses
    -- 1024 (ALL = 1535 = 511 + 1024, bit 512 unused). Corrected map:
    WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16,
    DEATHKNIGHT = 32, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024,
}

------------------------------------------------------------------------
-- Raw access helpers (nil-safe on every hop)
------------------------------------------------------------------------

local function PE() return _G.ProjectEbonhold end
local function PS()
    local pe = PE()
    return pe and pe.PerkService
end
local function PerksTbl()
    local pe = PE()
    return pe and pe.Perks
end
local function OptSvc() return _G["ProjectEbonholdOptionsService"] end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

selectRecovery.GrantedList = function()
    local svc = PS()
    return svc and SafeCall(svc.GetGrantedPerks) or nil
end
-- The client replaces its granted list with a new table on every server
-- answer, and an accepted pick asks for one. Until it comes, the counts read
-- low by that pick, and the same Echo offered again would be taken once too
-- often. So an accepted pick holds Echo actions (A.InFlight) until the list is
-- replaced, but no longer than RECHECK_AFTER seconds: a lost answer never stops
-- Auto. After that the counts are used as they are. PendingActions does not
-- list it: a loading screen must not turn it into a world hold.
selectRecovery.ListAccepted = function()
    selectRecovery.staleList = selectRecovery.GrantedList()
    selectRecovery.staleAt = GetTime()
end
selectRecovery.ListStale = function()
    local stale = selectRecovery.staleList
    if stale == nil then return false end
    if GetTime() - selectRecovery.staleAt < selectRecovery.RECHECK_AFTER
        and rawequal(selectRecovery.GrantedList(), stale) then
        return true
    end
    selectRecovery.staleList = nil
    boardDirty = true
    return false
end

-- The time of a diagnostic sample. Never raises, so the bookkeeping cannot
-- change the read that records it.
local function DiagnosticTime()
    if type(GetTime) ~= "function" then return nil end
    local ok, now = pcall(GetTime)
    if ok and type(now) == "number" and now == now then return now end
    return nil
end

-- One bounded sample of an existing GetCurrentChoice read. It is independent
-- of Orb offers, runner state and action latches, and never grants authority.
-- Keep this private: projectionStatus exporters only shallow-copy their rows.
local choiceDiagnostics={epoch=0,world="unknown",serial=0}
function choiceDiagnostics.time()
    local t=DiagnosticTime()
    if type(t)=="number" and t>=0 and t<math.huge then return t end
end
function A.ObserveChoiceWorldEvent(event)
    local phase=event=="PLAYER_LEAVING_WORLD" and "leaving"
        or event=="PLAYER_ENTERING_WORLD" and "entered"
        or event=="PLAYER_LOGOUT" and "logged_out" or nil
    if phase then
        choiceDiagnostics.epoch=(choiceDiagnostics.epoch+1)%65536
        choiceDiagnostics.world=phase
    end
end
function A.ChoiceObservationContext() return choiceDiagnostics.epoch,choiceDiagnostics.world end
function A.InvalidateChoiceObservation() choiceDiagnostics.invalid=true end
function A.ObserveChoiceRead(ok,value,source,reason)
    local state,count="unknown",nil
    if ok and value==nil then reason="nil_response"
    elseif ok and type(value)=="table" and getmetatable(value)==nil then
        local n,key,valid=0,nil,true
        repeat
            key=next(value,key)
            if key~=nil then
                n=n+1
                if n>3 or type(key)~="number" or key~=math.floor(key) or key<1 or key>3 then valid=false;break end
                local row=rawget(value,key)
                local id=type(row)=="table" and getmetatable(row)==nil and rawget(row,"spellId")
                if type(id)~="number" or id~=math.floor(id) or id<=0 or id==math.huge then valid=false;break end
            end
        until key==nil
        if valid and (n==0 or #value==n) then
            state=n==0 and "absent" or "present";count=n;reason="observed"
        else reason="malformed" end
    elseif ok then reason="malformed" end
    if reason~="observed" and reason~="nil_response" and reason~="malformed"
        and reason~="no_service" and reason~="no_getter" then reason="read_failed" end
    choiceDiagnostics.serial=choiceDiagnostics.serial%999999+1
    choiceDiagnostics.sample={choicePresence=state,choiceCount=count,choiceReason=reason,
        at=choiceDiagnostics.time(),choiceSampleEpoch=choiceDiagnostics.epoch,
        source=source=="adapter_board" and source or "orb_read",serial=choiceDiagnostics.serial}
    choiceDiagnostics.invalid=false
end
-- No game read, constructor, request, save or action. Recency is a one-second
-- client sampling bound, not server freshness; old facts remain historical.
function A.ChoicePresenceView()
    local s=choiceDiagnostics.sample
    local v={observed=s~=nil,choicePresence="unknown",choiceFreshness="unknown",
        choiceReason="unobserved",choiceCurrentEpoch=choiceDiagnostics.epoch,choiceWorld=choiceDiagnostics.world}
    if not s then return v end
    for k,x in pairs(s) do v[k]=x end
    v.lastChoicePresence=s.choicePresence;v.lastChoiceCount=s.choiceCount;v.lastChoiceReason=s.choiceReason
    v.choiceObservedAt=type(s.at)=="number" and math.floor(s.at) or nil
    local t=choiceDiagnostics.time()
    local elapsed=t and s.at and t-s.at
    if type(elapsed)=="number" and elapsed>=0 then
        v.age=math.floor(elapsed);v.choiceFreshness=elapsed<=1 and "recent" or "stale"
    end
    if s.choiceSampleEpoch~=choiceDiagnostics.epoch or choiceDiagnostics.world=="leaving"
        or choiceDiagnostics.world=="logged_out" then v.choiceFreshness="transition" end
    if choiceDiagnostics.invalid then v.choiceFreshness="unknown";v.choiceReason="read_blocked"
    elseif v.choiceFreshness~="recent" then
        v.choiceReason=v.choiceFreshness=="unknown" and "clock_unavailable" or v.choiceFreshness
    end
    if v.choiceFreshness~="recent" then v.choicePresence="unknown";v.choiceCount=nil end
    return v
end

------------------------------------------------------------------------
-- Revision-aware catalog. Ordinary reads are O(1); the keyed noncritical
-- scheduler starts a resumable verifier for in-place edits (NX-01). Every
-- explicit check and every change, error, reference/hint, class or no-catalog
-- case uses the complete atomic source check.
------------------------------------------------------------------------

local CATALOG_CHECK_INTERVAL = 30

local function CatalogText(value)
    local safe = Nexus.DiagnosticHistory and Nexus.DiagnosticHistory.SafeText
    if type(safe) == "function" then return safe(value, 512) end
    local ok, text = pcall(tostring, value)
    return ok and tostring(text or "") or "unprintable catalog error"
end

local function SourceVersionHint(pe)
    if type(pe) ~= "table" then return "" end
    for _, key in ipairs({"catalogVersion", "databaseVersion", "VERSION", "Version", "version"}) do
        local value = rawget(pe, key)
        local kind = type(value)
        if kind == "string" or kind == "number" then return tostring(value) end
    end
    if type(GetAddOnMetadata) == "function" then
        local ok, value = pcall(GetAddOnMetadata, "ProjectEbonhold", "Version")
        local kind = ok and type(value) or "nil"
        if kind == "string" or kind == "number" then return tostring(value) end
    end
    return ""
end

local function CaptureCatalogSource()
    local pe = PE()
    if type(pe) ~= "table" then return nil, "" end
    return pe.PerkDatabase, SourceVersionHint(pe)
end

-- An atomic check or a recorded failure is newer than any pending verifier
-- pass. The pass is dropped so it can never record over the newer state.
function catalogVerify.Drop()
    if catalogVerify.pass then
        catalogVerify.pass = nil
        catalogStatus.intervalAbandoned = catalogStatus.intervalAbandoned + 1
    end
end

local function RecordCatalogFailure(message, familyBlock)
    catalogVerify.Drop()
    catalogStatus.lastCheckKind = "atomic"
    message = CatalogText(message)
    catalogStatus.failures = catalogStatus.failures + 1
    if familyBlock then catalogStatus.familyBlocks = catalogStatus.familyBlocks + 1 end
    catalogStatus.lastResult = familyBlock and "family-blocked" or "failed"
    catalogStatus.lastError = message
    if message ~= catalogFailureMessage then
        catalogFailureMessage = message
        local errors = Nexus and Nexus.Errors
        if errors and type(errors.Record) == "function" then
            pcall(errors.Record, "GameAdapter.Catalog", message)
        end
    end
end

local function InspectCatalogSource(database, sourceHint)
    catalogVerify.Drop()
    catalogStatus.lastCheckKind = "atomic"
    catalogStatus.checks = catalogStatus.checks + 1
    catalogObservedRef, catalogObservedHint = database, sourceHint

    local _, classToken = UnitClass("player")
    local mask = CORRECTED_CLASS_MASKS[classToken or ""]
    if not mask then
        -- Do not mark an unresolved login-time class as a durable source
        -- failure. A first build retries once the player is known.
        catalogStatus.lastResult = "waiting-for-class"
        return catalogCache
    end
    if type(database) ~= "table" then
        if catalogCache then RecordCatalogFailure("Project Ebonhold catalog source unavailable") end
        return catalogCache
    end

    local source = Nexus and Nexus.EchoCatalogSource
    if not source or type(source.Materialize) ~= "function" then
        RecordCatalogFailure("EchoCatalogSource module unavailable")
        return catalogCache
    end
    local candidate, canonicalOrError, hash = source.Materialize(
        database, function(spellId) return GetSpellInfo(spellId) end)
    if not candidate then
        RecordCatalogFailure(canonicalOrError)
        return catalogCache
    end
    local canonical = canonicalOrError
    catalogStatus.sourceVersion = sourceHint ~= "" and sourceHint or nil
    catalogStatus.observedHash = hash

    if catalogCache and canonical == catalogPublishedCanonical then
        catalogStatus.equivalent = catalogStatus.equivalent + 1
        catalogStatus.lastResult = "unchanged"
        catalogStatus.lastError = nil
        catalogFailureMessage = nil
        return catalogCache
    end

    if catalogCache and type(source.FamilyDrift) == "function" then
        local drift = source.FamilyDrift(catalogCache, candidate)
        if drift then
            RecordCatalogFailure(string.format(
                "family migration required for spell %s (%s -> %s)",
                tostring(drift.spellId), tostring(drift.before), tostring(drift.after)), true)
            return catalogCache
        end
    end

    candidate.playerMask = mask
    playerMaskCache = mask
    catalogCache = candidate
    catalogPublishedCanonical = canonical
    catalogPublishedHash = hash
    catalogStatus.rebuilds = catalogStatus.rebuilds + 1
    catalogStatus.lastResult = "rebuilt"
    catalogStatus.lastError = nil
    catalogStatus.publishedHash = hash
    catalogStatus.rows = candidate.rowCount
    catalogFailureMessage = nil

    local revisions = Nexus and Nexus.Revisions
    if revisions and type(revisions.Advance) == "function" then
        pcall(revisions.Advance, revisions.CATALOG_CHANGED,
            catalogStatus.rebuilds == 1 and "Echo catalog built" or "Echo catalog source changed")
    end
    return catalogCache
end

function A.Catalog()
    local ok, database, sourceHint = pcall(CaptureCatalogSource)
    if not ok then
        RecordCatalogFailure(database)
        return catalogCache
    end
    if catalogCache and database == catalogObservedRef
        and sourceHint == catalogObservedHint then
        catalogStatus.fastHits = catalogStatus.fastHits + 1
        return catalogCache
    end
    return InspectCatalogSource(database, sourceHint)
end

function A.CheckCatalogSource()
    local ok, database, sourceHint = pcall(CaptureCatalogSource)
    if not ok then
        RecordCatalogFailure(database)
        return false, CatalogText(database)
    end
    local before = catalogCache
    local result = InspectCatalogSource(database, sourceHint)
    local completed = result ~= nil and catalogStatus.lastResult ~= "failed"
        and catalogStatus.lastResult ~= "family-blocked"
        and catalogStatus.lastResult ~= "waiting-for-class"
    return completed, catalogStatus.lastResult, result ~= before
end

------------------------------------------------------------------------
-- NX-01 scheduled verifier. The 30-second task no longer materializes and
-- hashes the whole source in one frame while it is unchanged. It starts a
-- pass that reads at most CATALOG_VERIFY_ENTRIES source entries per frame and
-- compares each catalog row with the published row (name and lever tome name
-- resolved again, so a name the client answers late is still retried). A
-- completed pass needs the same row count, no row seen twice and the same
-- source reference, hint, class and published catalog. The verifier never builds or
-- publishes a catalog and never authorizes an action. Any difference, row
-- error, next() error, reference/hint change, class change, missing catalog,
-- prior failure/block/wait or a pass older than one interval runs the
-- complete atomic A.CheckCatalogSource() in that frame instead (O(N) there,
-- as before). An atomic check or a recorded failure drops the pass.
--
-- A completed pass is INTERVAL evidence, not an atomic snapshot: each row was
-- equal when its frame read it. It records lastResult "unchanged" with
-- lastCheckKind "interval" and adds to equivalent and intervalVerified. It
-- runs only from a clean atomic "unchanged"/"rebuilt" state with no error, so
-- it cannot clear a failure or a family block, and it does not change the
-- published catalog, hash, observedHash, sourceVersion or revisions.
------------------------------------------------------------------------

do
    local CATALOG_VERIFY_KEY = "catalog.source-verify"
    local CATALOG_VERIFY_ENTRIES = 32

    local function SpellName(spellId) return GetSpellInfo(spellId) end

    local function Clean()
        return catalogCache ~= nil and catalogStatus.lastError == nil
            and (catalogStatus.lastResult == "unchanged"
                or catalogStatus.lastResult == "rebuilt")
    end

    -- The class the published catalog was built for is still the known class.
    local function SameClass()
        local ok, _, classToken = pcall(UnitClass, "player")
        local mask = ok and CORRECTED_CLASS_MASKS[classToken or ""] or nil
        return mask ~= nil and catalogCache ~= nil and mask == catalogCache.playerMask
    end

    -- The source reference, hint and published catalog of the pass are current.
    local function Current(pass)
        local ok, database, sourceHint = pcall(CaptureCatalogSource)
        return ok and database == pass.database and sourceHint == pass.hint
            and catalogCache == pass.catalog
    end

    local function Fallback()
        catalogVerify.pass = nil
        catalogStatus.intervalFallbacks = catalogStatus.intervalFallbacks + 1
        A.CheckCatalogSource()
    end

    local function Finish(pass)
        if catalogVerify.pass ~= pass then return end
        if pass.rows ~= pass.catalog.rowCount or not Clean()
            or not Current(pass) or not SameClass() then
            return Fallback()
        end
        catalogVerify.pass = nil
        catalogStatus.checks = catalogStatus.checks + 1
        catalogStatus.equivalent = catalogStatus.equivalent + 1
        catalogStatus.intervalVerified = catalogStatus.intervalVerified + 1
        catalogStatus.lastResult = "unchanged"
        catalogStatus.lastCheckKind = "interval"
    end

    local function Step()
        local pass = catalogVerify.pass
        if not pass then return end
        local source = Nexus and Nexus.EchoCatalogSource
        if not (source and type(source.VerifyRow) == "function")
            or not Current(pass) then
            return Fallback()
        end
        local database, catalog, serial = pass.database, pass.catalog, pass.serial
        local seen, cursor = catalogVerify.seen, pass.cursor
        for _ = 1, CATALOG_VERIFY_ENTRIES do
            -- The cursor is held across frames. A foreign edit can make next()
            -- raise or skip/repeat keys: raise, repeat and a wrong row count
            -- fall back to the atomic check.
            local ok, spellId, row = pcall(next, database, cursor)
            if not ok then return Fallback() end
            if spellId == nil then return Finish(pass) end
            cursor = spellId
            local same = source.VerifyRow(catalog, spellId, row, SpellName)
            if catalogVerify.pass ~= pass then return end
            if same ~= "skip" then
                if same ~= true or seen[spellId] == serial
                    or pass.rows >= catalog.rowCount then
                    return Fallback()
                end
                seen[spellId] = serial
                pass.rows = pass.rows + 1
            end
        end
        pass.cursor = cursor
        local scheduler = Nexus and Nexus.Scheduler
        local scheduled = scheduler and type(scheduler.After) == "function"
            and scheduler.After(CATALOG_VERIFY_KEY, 0, Step)
        if scheduled ~= true then return Fallback() end
    end

    -- The 30-second scheduled task.
    function catalogVerify.Start()
        if catalogVerify.pass then
            -- A pass that outlived one interval is not resumed.
            return Fallback()
        end
        local scheduler = Nexus and Nexus.Scheduler
        local source = Nexus and Nexus.EchoCatalogSource
        if not (scheduler and type(scheduler.After) == "function"
            and source and type(source.VerifyRow) == "function")
            or not Clean() or not SameClass() then
            return A.CheckCatalogSource()
        end
        local ok, database, sourceHint = pcall(CaptureCatalogSource)
        if not ok or type(database) ~= "table" or database ~= catalogObservedRef
            or sourceHint ~= catalogObservedHint then
            return A.CheckCatalogSource()
        end
        catalogVerify.serial = catalogVerify.serial + 1
        catalogVerify.pass = {
            database=database, hint=sourceHint, catalog=catalogCache,
            serial=catalogVerify.serial, rows=0, cursor=nil,
        }
        return Step()
    end
end

function A.CatalogStatus()
    return {
        checks=catalogStatus.checks,
        fastHits=catalogStatus.fastHits,
        equivalent=catalogStatus.equivalent,
        rebuilds=catalogStatus.rebuilds,
        failures=catalogStatus.failures,
        familyBlocks=catalogStatus.familyBlocks,
        scheduled=catalogStatus.scheduled,
        lastResult=catalogStatus.lastResult,
        lastError=catalogStatus.lastError,
        sourceVersion=catalogStatus.sourceVersion,
        observedHash=catalogStatus.observedHash,
        publishedHash=catalogPublishedHash,
        rows=catalogStatus.rows or 0,
        -- Additive NX-01 diagnostics. lastCheckKind is "atomic" (complete
        -- one-frame source check or recorded failure) or "interval" (a
        -- completed scheduled verifier pass); interval is never fresh
        -- authority. intervalVerified is the interval part of equivalent.
        lastCheckKind=catalogStatus.lastCheckKind,
        intervalVerified=catalogStatus.intervalVerified,
        intervalFallbacks=catalogStatus.intervalFallbacks,
        intervalAbandoned=catalogStatus.intervalAbandoned,
        intervalPending=catalogVerify.pass ~= nil,
    }
end

-- True only once the client can answer per-character getters safely: PEW
-- has fired and UnitName is a real name. Calling GetActiveEchoLoadout /
-- GetPendingRollsCount before this latches the client's poisoned _charKey
-- and resets its pick counter (addendum B5); the main loop gates on it.
function A.Ready()
    if not pewDone then return false end
    local nm = UnitName("player")
    return nm ~= nil and nm ~= "" and nm ~= "Unknown"
end

local function FamilyOf(spellId)
    local cat = A.Catalog()
    return cat and cat.familyOf[spellId] or ("s" .. tostring(spellId))
end

------------------------------------------------------------------------
-- Board (deep copy; guaranteed by FLAG, never position)
------------------------------------------------------------------------

-- Cheap semantic identity for hooked board notifications. It contains every
-- choice field consumed by policy, but performs no Catalog lookup and retains
-- no board payload. A failed/malformed read deliberately returns nil so the
-- caller fails open and schedules the established full step.
local function BoardFingerprint(choice)
    if type(choice) ~= "table" or #choice == 0 then return "none" end
    local parts = {}
    for i = 1, #choice do
        local card = choice[i]
        local spellId = type(card) == "table" and tonumber(card.spellId) or nil
        local quality = type(card) == "table" and tonumber(card.quality or 0) or nil
        if not spellId or not quality then return nil end
        parts[i] = table.concat({
            tostring(spellId), tostring(quality),
            card.isFrozen and "F" or "-",
            card.isCarried and "C" or "-",
            card.isGuaranteed and "G" or "-",
            card.justFrozen and "J" or "-",
        }, ":")
    end
    return table.concat(parts, ",")
end

local function ReconcilePendingBoardState()
    if not boardNotificationPending then return end
    boardNotificationPending = false
    local svc = PS()
    local choice = svc and SafeCall(svc.GetCurrentChoice)
    local signature = BoardFingerprint(choice)
    -- The same cards in another table after a refused pick are a new offer
    -- (A.SelectOutcome), so they wake the decision that choice blocked.
    local answer, offeredAgain = A.SelectOutcome(selectRecovery.ordinal)
    if signature == nil or signature ~= lastBoardSig
        or (answer == "refused" and offeredAgain) then
        boardDirty = true
        lastBoardSig = signature
    else
        projectionStatus.board.equivalent =
            projectionStatus.board.equivalent + 1
    end
end

function A.Board()
    projectionStatus.board.calls = projectionStatus.board.calls + 1
    pcall(A.InvalidateChoiceObservation)
    local svc = PS()
    local getter=svc and svc.GetCurrentChoice
    local ok,ch=false,nil
    if type(getter)=="function" then ok,ch=pcall(getter) end
    pcall(A.ObserveChoiceRead,ok,ch,"adapter_board",not svc and "no_service" or type(getter)~="function" and "no_getter" or nil)
    if not ok then ch=nil end -- preserve SafeCall's original failed-read result
    if type(ch) ~= "table" or #ch == 0 then return nil end
    -- A souvenir reveal waiting for its reply: binds the first new choice
    -- that is its reply (ledger.RevealObserve), memory and bounded reads.
    if ledger.reveal then pcall(ledger.RevealObserve, ch) end
    if ledger.choiceSeen and ledger.choiceSeen[ch] == nil then ledger.choiceSeen[ch] = GetTime() end
    local cards, gi = {}, nil
    local sigParts = {}
    -- D-ROLL-01: the position in the client's choice array of each projected
    -- card, for A.Banish/A.Freeze. An entry without a spellId is skipped, so
    -- after one a card's projected position is not its client slot. Weak keys:
    -- a record lives as long as its card, and the cards and board a caller
    -- receives keep their shape. Held in the mutators' ledger, not as another
    -- main-chunk local (this chunk is at the Lua 5.1 limit of 200).
    local rawSlots = ledger.boardSlots
    if not rawSlots then
        rawSlots = setmetatable({}, { __mode = "k" })
        ledger.boardSlots = rawSlots
    end
    for i = 1, #ch do
        local c = ch[i]
        projectionStatus.board.cards = projectionStatus.board.cards + 1
        if type(c) == "table" and c.spellId then
            local card = {
                spellId = c.spellId,
                quality = c.quality or 0,
                -- The rarity the offer actually reports: an exact integer
                -- 0..4, else nil (`quality` above keeps its historical 0
                -- default). Only the optional leveling pick reads it.
                observedQuality = (type(c.quality) == "number"
                    and c.quality == math.floor(c.quality)
                    and c.quality >= 0 and c.quality <= 4) and c.quality or nil,
                family = FamilyOf(c.spellId),
                isFrozen = c.isFrozen and true or false,
                isCarried = c.isCarried and true or false,
                isGuaranteed = c.isGuaranteed and true or false,
                -- stamped onto the live entry by the SS-104 handler; preserve
                justFrozen = c.justFrozen and true or false,
            }
            cards[#cards + 1] = card
            rawSlots[card] = i
            if card.isGuaranteed and not gi then gi = #cards end
            sigParts[#sigParts + 1] = tostring(c.spellId)
                .. (card.isFrozen and "F" or "") .. (card.isCarried and "C" or "")
                .. (card.isGuaranteed and "G" or "") .. (card.justFrozen and "J" or "")
        end
    end
    if #cards == 0 then return nil end
    local sig = table.concat(sigParts, ",")
    local idParts = {}
    for i = 1, #cards do idParts[i] = tostring(cards[i].spellId) end
    local idSig = table.concat(idParts, ",")
    -- our own freeze-in-flight overlay: cleared only when the board changes
    if selfFreezeSig and selfFreezeSig ~= sig then
        selfFreezeSig, selfFreezeIndex = nil, nil
    end
    if selfFreezeSig == sig and selfFreezeIndex and cards[selfFreezeIndex] then
        cards[selfFreezeIndex].justFrozen = true
    end
    -- R5: whether the WHOLE raw choice is a strict three-card observation
    -- (the leveling pick refuses a filtered subset); other readers ignore it.
    -- memoryStage: the updated provider's souvenir stage, a VISIBLE memory
    -- card (flag 3), so the planner does not wait for three cards there. By a
    -- static reading of one captured client (perks.lua SHA-256 43e28dae...,
    -- "Memory stage"; perks_service.lua SHA-256 3303632e..., see CONTRACTS.md;
    -- offline only, no native result) the souvenir is shown alone or beside
    -- carried cards and the three random cards stay hidden until it is given
    -- up. Its absence proves nothing: a dropped fourth card can hide one.
    local memoryStage = gi ~= nil and ledger.MemoryCardContract
        and ledger.MemoryCardContract() == true or nil
    -- Souvenir reveal (ledger.RevealMemory): revealSent, this lone souvenir
    -- was already given up (one request per draw, never again); revealable,
    -- a lone souvenir that has not been; revealBound, the three Echoes that
    -- answered Nexus's own reveal; revealSettling, that choice is not yet
    -- actionable (ledger.ChoiceActionable: no reveal or Take before).
    local revealSent, revealable, settling = nil, nil, nil
    if memoryStage and #ch == 1 and #cards == 1 then
        local r = ledger.reveal
        if (r and rawequal(r.ref, ch)) or ledger.RevealDoneFor(ch) then
            revealSent = true
        elseif ledger.RevealSnapshot(PerksTbl(), cards[1].spellId) then
            -- Revealable only where RevealMemory would not refuse at once:
            -- the game's own build must not ask for the souvenir, and the
            -- choice must have settled (else revealSettling).
            local svc = PS()
            local wants = svc and rawget(svc, "WantsMoreOfEcho")
            local okW, wanted = false, nil
            if type(wants) == "function" then okW, wanted = pcall(wants, cards[1].spellId) end
            if okW and not wanted then
                if ledger.ChoiceActionable(ch) then revealable = true else settling = true end
            end
        end
    end
    local bound = ledger.revealBound
    if bound and not rawequal(bound.ref, ch) then bound = nil end
    if bound and not ledger.ChoiceActionable(ch) then settling = true end
    -- An ordinary three-card draw on the updated provider waits for the same
    -- later-frame rule before any action (ChoiceAdmission); revealSettling
    -- makes the planner wait and the runtime decide again at the poll pace.
    if not memoryStage and not bound and #ch == 3 and rawget(ch, 4) == nil
        and ledger.MemoryCardContract() and not ledger.ChoiceActionable(ch) then
        settling = true
    end
    return { cards = cards, guaranteedIndex = gi, signature = sig,
             idSignature = idSig,
             memoryStage = memoryStage,
             revealSent = revealSent, revealable = revealable,
             revealBound = bound and true or nil,
             revealSettling = settling,
             strictObservation = ledger.LevelingStrictCards
                 and ledger.LevelingStrictCards(ch) ~= nil or false }
end

------------------------------------------------------------------------
-- Charges (eventually-consistent client counts + own conservative ledger)
------------------------------------------------------------------------

local function RawRunData()
    local pe = PE()
    local prs = pe and pe.PlayerRunService
    local d = prs and SafeCall(prs.GetCurrentData)
    if type(d) ~= "table" then return nil end
    return d
end

function A.Charges()
    local d = RawRunData()
    local arrived = d ~= nil and (d.remainingBanishes ~= nil or d.totalRerolls ~= nil)
    if not arrived then
        return { banish = 0, freeze = 0, reroll = 0, trustworthy = false, arrived = false }
    end
    -- table identity change = fresh server push: reconcile the ledger
    if ledger.runDataRef ~= d then
        ledger.runDataRef = d
        ledger.banish = tonumber(d.remainingBanishes) or 0
        ledger.reroll = math.max(0,
            (tonumber(d.totalRerolls) or 0) - (tonumber(d.usedRerolls) or 0))
        ledger.freeze = math.max(0,
            (tonumber(d.totalFreezes) or 0) - (tonumber(d.usedFreezes) or 0))
        ledger.banishThisPush = false
    end
    local clientBanish = tonumber(d.remainingBanishes) or 0
    local clientReroll = math.max(0,
        (tonumber(d.totalRerolls) or 0) - (tonumber(d.usedRerolls) or 0))
    local tf, uf = tonumber(d.totalFreezes) or 0, tonumber(d.usedFreezes) or 0
    local clientFreeze = math.max(0, tf - uf)
    -- synthesized legacy formats fabricate remainingBanishes=1 with 0/0 freezes
    local trustworthy = not (tf == 0 and uf == 0 and clientBanish == 1)
    local banish = math.max(0, math.min(clientBanish, ledger.banish or clientBanish))
    local reroll = math.max(0, math.min(clientReroll, ledger.reroll or clientReroll))
    local freeze = math.max(0, math.min(clientFreeze, ledger.freeze or clientFreeze))
    if deadLatch.banish then banish = 0 end     -- dead latch: action is gone
    if deadLatch.reroll then reroll = 0 end
    if deadLatch.freeze then freeze = 0 end
    return {
        banish = banish,
        freeze = freeze,
        reroll = reroll,
        trustworthy = trustworthy, arrived = true,
        banishSpentThisPush = ledger.banishThisPush,
    }
end

------------------------------------------------------------------------
-- Owned (the current run's granted Echoes; trust model)
------------------------------------------------------------------------

-- Diagnostics only (A.LockedShapeView): the anonymous structure of the last
-- normal LockedOwned() read that refused a table. Hooks inside that read's own
-- parse record it, each under pcall: a failing hook ends the collection, never
-- the parse, and there is no second walk. Per entered table, in pre-order,
-- seven integers or fixed codes, flat: parent row, key class, ID class (by
-- first appearance; the IDs are dropped with the read), copies added, the ID
-- and count alias bits the parser read, the defect bits raised there. No key,
-- ID, name, value or table reference is kept. Memory only; replaced by the
-- next such read and by nothing else. No decision reads it.
local LockedShape = {
    MAX_ROWS = 64,
    DEFECT_BITS = { depth = 1, cycle = 2, invalid_value = 4,
        conflicting_alias = 8, over_cap = 16, scalar_leaf = 32 },
    last = nil,
}

function LockedShape.New()
    return { entered = 0, classes = {}, classCount = 0 }
end

-- One table the parser entered. `id` is the one valid ID it read (nil: none;
-- false: an invalid or conflicting alias); `why` the defect it raised. Returns
-- the row, or false past the row bound, which ends the collection.
function LockedShape.Row(s, key, parent, id, added, why, idBits, countBits)
    local row = s.entered + 1
    s.entered = row
    if row > LockedShape.MAX_ROWS then return false end
    local keyClass, class = "-", 0
    if row > 1 then
        -- The key's type and number only; its text is never read.
        local kind = type(key)
        keyClass = kind == "string" and "s"
            or (kind == "number" and key >= 1 and key < math.huge
                and key == math.floor(key) and "i" or "o")
    end
    if id == false then
        class = "x"
    elseif id ~= nil then
        class = s.classes[id]
        if not class then
            class = s.classCount + 1
            s.classCount, s.classes[id] = class, class
        end
    end
    local base = (row - 1) * 7
    s[base + 1], s[base + 2], s[base + 3], s[base + 4] =
        row > 1 and parent or 0, keyClass, class, added
    s[base + 5], s[base + 6], s[base + 7] =
        idBits or 0, countBits or 0, LockedShape.DEFECT_BITS[why] or 0
    return row
end

-- A defect raised at a recorded row after its children (scalar_leaf).
function LockedShape.Defect(s, row, why)
    local at = row * 7
    s[at] = s[at] + LockedShape.DEFECT_BITS[why]
    return row
end

-- GetLockedPerks has appeared in more than one server-side shape: a flat
-- numeric array, a name-keyed table of arrays, and entries using spellId/id
-- plus stack/stacks/count. Locked perks may also sit outside the normal roll
-- catalog, so never discard them merely because Catalog().rows lacks the id.
--
-- Live report (2026-07-31): a player with 6 total locked Echoes only saw 5
-- via this reader (the 6th had never been on their wishlist, ruling out any
-- wishlist-side cause -- this function/GetLockedPerks is the only remaining
-- suspect). Widened the recognized id-field names and recursion depth
-- defensively since the exact shape of the missing entry isn't confirmed
-- yet; A.DumpLockedPerksRaw below exists to get a definitive answer instead
-- of guessing again.
-- The third return is diagnostics only: the first defect found, as a fixed
-- code (absent, not_table, depth, cycle, invalid_value, conflicting_alias,
-- over_cap, scalar_leaf), or nil when the view is valid.
-- `sink` (diagnostics only): a LockedShape collector. Only LockedOwned() passes
-- one; without it the parse is the same.
-- Each locked SS18 entry is one client record with its own stack, and the
-- native journal's client lock gate counts records against the capacity. Each
-- table with a recognized ID is one occupied record; its copies stay exact.
-- `limits` (LockedReadLimits): `records`, the live capacity when it is known
-- (else the record ceiling), and `rowStacks`, the per-record copy ceiling. A
-- record past `records`, or holding more copies than rowStacks, is over_cap.
-- A record's own maxStack bounds nothing here: the native SS18 parser stores
-- stack and maxStack independently, and whether the server holds one to the
-- other (or retunes it) is unknown. The fourth and fifth returns are the
-- occupied record count and the records ({spellId, stacks}, read order; not
-- kept past the bound).
local function ReadLockedPerks(raw, sink, limits)
    local bySpell = {}
    local seenTables = {}
    local malformed = false
    local rejection = nil
    local occupied, records = 0, {}
    local maxRecords = limits and limits.records or 256
    local maxStacks = limits and limits.rowStacks or 120

    local function Reject(code)
        malformed = true
        rejection = rejection or code
    end

    -- One protected collector step. A failure, or the row bound, ends the
    -- collection for this read; the parse goes on unchanged.
    local function Collect(hook, ...)
        local ok, row = pcall(hook, sink, ...)
        if ok and row then return row end
        if not ok then sink.failed = true end
        sink = nil
    end

    local function RecognizedInteger(value, names)
        local found, selected, bits = false, nil, 0
        for i = 1, #names do
            local rawValue = rawget(value, names[i])
            if rawValue ~= nil then
                -- Diagnostics only: the aliases read as present, in list order.
                if sink then bits = bits + 2 ^ (i - 1) end
                local number = tonumber(rawValue)
                if type(number) ~= "number" or number ~= number
                    or number <= 0 or number >= math.huge
                    or number ~= math.floor(number) then
                    return nil, false, true, "invalid_value", bits
                end
                if found and number ~= selected then
                    return nil, false, true, "conflicting_alias", bits
                end
                found, selected = true, number
            end
        end
        return selected, true, found, nil, bits
    end

    local function Walk(value, depth, key, parent)
        if type(value) ~= "table" then
            Reject(value == nil and "absent" or "not_table"); return
        end
        if depth > 8 then
            Reject("depth")
            if sink then Collect(LockedShape.Row, key, parent, nil, 0, "depth") end
            return
        end
        if seenTables[value] then
            Reject("cycle")
            if sink then Collect(LockedShape.Row, key, parent, nil, 0, "cycle") end
            return
        end
        seenTables[value] = true

        local id, idValid, hasId, idWhy, idBits = RecognizedInteger(value, {
            "spellId", "spellID", "id", "perkId", "perkID", "entryId",
            "entryID", "echoId", "echoID", "spell", "perk",
        })
        local count, countValid, hasCount, countWhy, countBits = RecognizedInteger(value, {
            "stack", "stacks", "count", "amount", "qty",
        })
        -- `why` and `n` are this table's defect and copies, for the collector.
        local why, n = nil, 0
        if not idValid or not countValid then why = idWhy or countWhy; Reject(why) end
        if hasId and idValid and countValid then
            n = hasCount and count or 1
            bySpell[id] = (bySpell[id] or 0) + n
            occupied = occupied + 1
            if occupied <= maxRecords then
                records[occupied] = {spellId=id, stacks=n}
            end
            if occupied > maxRecords or n > maxStacks then
                why = "over_cap"; Reject(why)
            end
            -- Do not `return` here -- if this table ALSO nests further locked
            -- entries as children (an id field alongside a child array, rather
            -- than instead of one), those must still be walked, not skipped.
        end
        local row = sink and Collect(LockedShape.Row, key, parent,
            idValid and id, n, why, idBits, countBits)

        local childTables, scalarLeaves = 0, 0
        for childKey, child in pairs(value) do
            if type(child) == "table" then
                childTables = childTables + 1
                Walk(child, depth + 1, childKey, row)
            else
                scalarLeaves = scalarLeaves + 1
            end
        end
        if not hasId and childTables == 0 and scalarLeaves > 0 then
            Reject("scalar_leaf")
            if sink and row then Collect(LockedShape.Defect, row, "scalar_leaf") end
        end
    end

    Walk(raw, 0)
    return bySpell, not malformed, rejection, occupied, records
end

-- The bounds of one locked read: the live capacity when the service states
-- one, else the record ceiling; the per-record copy ceiling. The ceilings are
-- the envelope owner's locked row ceilings (LoadoutEvidence.SemanticLimits),
-- resource bounds that never stand in for the capacity.
local function LockedReadLimits(capacity)
    local owner = Nexus and Nexus.LoadoutEvidence
    local ok, limits = false, nil
    if owner and type(owner.SemanticLimits) == "function" then
        ok, limits = pcall(owner.SemanticLimits)
    end
    limits = ok and type(limits) == "table" and limits or {}
    local ceiling = tonumber(limits.lockedRows) or 256
    return {records=capacity and math.min(capacity, ceiling) or ceiling,
        rowStacks=tonumber(limits.lockedRowStacks) or 120}
end

-- The only raw type classes a locked sample reports (Lua type names).
local LOCKED_RAW_TYPES = { ["nil"] = true, boolean = true, number = true,
    string = true, table = true, ["function"] = true, userdata = true,
    thread = true }

-- Diagnostic-only: the exact, unfiltered GetLockedPerks() return, serialized
-- via Codec.JSONEncode. Never used by decision logic -- exists solely so a
-- ReadLockedPerks miscount can be diagnosed from real data instead of a guess.
function A.DumpLockedPerksRaw()
    local svc = PS()
    local raw = svc and SafeCall(svc.GetLockedPerks)
    if raw == nil then return "GetLockedPerks() returned nil" end
    local Codec = Nexus and Nexus.Codec
    if Codec and type(Codec.JSONEncode) == "function" then
        local ok, text = pcall(Codec.JSONEncode, raw)
        if ok then return text end
    end
    return tostring(raw)
end

function A.LockedOwned()
    projectionStatus.locked.calls = projectionStatus.locked.calls + 1
    -- This read's serial (diagnostics only): the counter as it left it.
    local serial = projectionStatus.locked.calls
    -- The live capacity bounds the occupied records of this read; it is read
    -- first. Unknown (nil) leaves the record ceiling as the only bound: the
    -- records stay trusted, and the capacity stays unavailable to actions.
    local capacity = A.MaxPermanentEchoes()
    local limits = LockedReadLimits(capacity)
    local svc = PS()
    -- SafeCall written out, so that the diagnostic sample can tell a getter
    -- that raised (or is missing) from one that answered nil.
    local getter = svc and svc.GetLockedPerks
    local readable, locked = type(getter) == "function", nil
    if readable then
        readable, locked = pcall(getter)
        if not readable then locked = nil end
    end
    -- The shape collector of this read (diagnostics only), made under
    -- protection; a table it cannot make is recorded as failed.
    local madeShape, shape = false, nil
    if type(locked) == "table" then madeShape, shape = pcall(LockedShape.New) end
    if not madeShape then shape = nil end
    local bySpell, valid, rejection, occupied, records =
        ReadLockedPerks(locked, shape, limits)
    local byFamily, copies, ids = {}, 0, 0
    for id, n in pairs(bySpell) do
        projectionStatus.locked.spells = projectionStatus.locked.spells + 1
        projectionStatus.locked.copies = projectionStatus.locked.copies
            + (tonumber(n) or 0)
        local fam = FamilyOf(id) or id
        byFamily[fam] = (byFamily[fam] or 0) + n
        copies = copies + n
        ids = ids + 1
    end
    local synced = type(locked) == "table" and valid == true
    -- The diagnostic sample of this read. The parsed copies stay beside the
    -- trust answer, as in the result; a rejection is a fixed code and the raw
    -- value is reduced to its type name. Nothing here changes the result.
    lockedSample.observed = true
    lockedSample.at = DiagnosticTime()
    lockedSample.synced = synced
    lockedSample.copies = copies < math.huge and copies or nil
    lockedSample.rejection = not readable and "unreadable"
        or (synced and "none" or rejection)
    lockedSample.rawType = readable and LOCKED_RAW_TYPES[type(locked)]
        and type(locked) or "unknown"
    lockedSample.serial = serial
    -- A refused table replaces the shape record, from this read's own values.
    -- A collector that failed keeps no row; past the row bound the rows are
    -- the first ones the parse entered. The ID classes are dropped here.
    if type(locked) == "table" and not synced then
        local kept = shape and not shape.failed and shape or nil
        local entered = kept and kept.entered or 0
        if kept then kept.classes = nil end
        LockedShape.last = {
            serial = serial, at = lockedSample.at, generation = ownedGeneration,
            first = rejection, copies = lockedSample.copies, ids = ids,
            status = not kept and "failed"
                or (entered > LockedShape.MAX_ROWS and "truncated" or "captured"),
            rows = entered > LockedShape.MAX_ROWS and LockedShape.MAX_ROWS or entered,
            row = kept,
        }
    end
    -- diagnosticSerial is diagnostics only: this read's serial, so that a
    -- caller can tell whether the passive sample (OwnershipTrustView) belongs
    -- to exactly this read. It selects refusal wording (OrbAdapter.Read) and
    -- nothing else; no decision, gate or count reads it.
    -- occupied: the occupied locked records this read counted, and records:
    -- one {spellId, stacks} per record within the bound, ordered by spell and
    -- stack (read order is not a meaning). capacity: the live capacity it was
    -- held to, or nil when unknown. Only a synced read is authority.
    local recordList = {}
    for i = 1, #records do recordList[i] = records[i] end
    table.sort(recordList, function(left, right)
        if left.spellId ~= right.spellId then return left.spellId < right.spellId end
        return left.stacks < right.stacks
    end)
    return { bySpell = bySpell, byFamily = byFamily, synced = synced,
        diagnosticSerial = serial, occupied = occupied, records = recordList,
        capacity = capacity }
end

-- Confirmed live via /nexus sniff, 2026-08-01: the server exposes the real
-- locked-slot cap directly rather than it being a hardcoded assumption.
function A.MaxPermanentEchoes()
    local svc = PS()
    local maximum = tonumber(svc and SafeCall(svc.GetMaximumPermanentEchoes))
    if not maximum or maximum ~= maximum or maximum <= 0
        or maximum >= math.huge or maximum ~= math.floor(maximum) then
        -- The editor deliberately exposes six design cells, but that is not
        -- evidence of this character's live server capacity. Automation must
        -- fail closed when the authoritative service value is unavailable.
        return nil, "unavailable"
    end
    return maximum, "service"
end

local function GrantedSignature(granted)
    if type(granted) ~= "table" then return nil end
    local counts = {}
    for _, entries in pairs(granted) do
        if type(entries) == "table" then
            for i = 1, #entries do
                local id = type(entries[i]) == "table"
                    and tonumber(entries[i].spellId) or nil
                if id then counts[id] = (counts[id] or 0) + 1 end
            end
        end
    end
    local ids = {}
    for id in pairs(counts) do ids[#ids + 1] = id end
    table.sort(ids)
    local out = {}
    for i = 1, #ids do
        out[#out + 1] = tostring(ids[i]) .. ":" .. tostring(counts[ids[i]])
    end
    return table.concat(out, ",")
end

-- How many stacks of one spell the granted mirror holds right now: the same
-- evidence, counted the same way, as GrantedSignature and A.Owned. A Select is
-- confirmed only when this rises above the count taken when it was submitted.
-- This is exact spell AND tier evidence: the server guarantees exact spell
-- IDs, and each quality tier of an Echo is its own sibling spellId (see
-- Ratchet), so a count of one spellId is never another tier's stacks.
local function GrantedCountOf(spellId)
    local svc = PS()
    local granted = svc and SafeCall(svc.GetGrantedPerks)
    if type(granted) ~= "table" then return 0 end
    local n = 0
    for _, entries in pairs(granted) do
        if type(entries) == "table" then
            for i = 1, #entries do
                local e = entries[i]
                if type(e) == "table" and tonumber(e.spellId) == spellId then
                    n = n + 1
                end
            end
        end
    end
    return n
end

function A.Owned()
    projectionStatus.owned.calls = projectionStatus.owned.calls + 1
    local cat = A.Catalog()
    local svc = PS()
    local bySpell = {}
    local granted = svc and SafeCall(svc.GetGrantedPerks)
    if type(granted) == "table" then
        for _, entries in pairs(granted) do        -- name-keyed; use values only
            if type(entries) == "table" then
                for i = 1, #entries do
                    projectionStatus.owned.entries =
                        projectionStatus.owned.entries + 1
                    local e = entries[i]
                    local id = type(e) == "table" and tonumber(e.spellId)
                    if id and cat and cat.rows[id] then
                        bySpell[id] = (bySpell[id] or 0) + 1  -- one entry per stack
                    end
                end
            end
        end
    end
    -- Locked Echoes are a separate, permanent player selection. They are
    -- captured for leaderboard/build metadata through LockedOwned(), but they
    -- are never part of the current run's rolled ownership, guarantee queue,
    -- wishlist progress, board decisions, or save candidate.
    -- Ownership is the granted mirror and nothing else. A submitted Select is
    -- not merged in here, however the board moved: until the mirror shows it,
    -- it is intent, held by A.InFlight() (see awaitingGrant), not a stack.
    local byFamily, distinct, total = {}, 0, 0
    for id, n in pairs(bySpell) do
        local fam = FamilyOf(id)
        byFamily[fam] = (byFamily[fam] or 0) + n
        distinct = distinct + 1
        total = total + (tonumber(n) or 0)
    end
    -- A response belongs to this run only when it changes the pre-request
    -- table/reference or content snapshot. A successful prior run must not
    -- satisfy a later generation, and elapsed time alone never makes an empty
    -- snapshot authoritative. Replacing the granted table with a fresh empty
    -- table is the supported confirmed-empty signal.
    local level = tonumber(A.Level()) or 0 -- R6: a non-number level is not compared
    local ghost = (level <= 1 and distinct >= GHOST_OWNED)
    local currentResponse = ownedRequestGeneration == ownedGeneration
        and type(granted) == "table"
        and (granted ~= ownedBaselineRef
            or GrantedSignature(granted) ~= ownedBaselineSig)
    if (currentResponse or (ownedGeneration == 0 and distinct > 0))
        and not ghost then
        if ownedConfirmedGeneration ~= ownedGeneration then
            ownedConfirmedGeneration = ownedGeneration
            ownedProjectionRevision = ownedProjectionRevision + 1
            dataDirty = true
        end
    end
    ownedSeen = ownedConfirmedGeneration == ownedGeneration
    local synced = ownedSeen and not ghost
    projectionStatus.owned.distinct = projectionStatus.owned.distinct + distinct
    -- The diagnostic sample of this evaluation. `fresh` compares the mirror
    -- with the armed request baseline only; nil when none is armed.
    ownedSample.observed = true
    ownedSample.at = DiagnosticTime()
    ownedSample.generation = ownedGeneration
    ownedSample.confirmed = ownedSeen
    ownedSample.synced = synced
    ownedSample.fresh = nil
    if ownedRequestGeneration == ownedGeneration then
        ownedSample.fresh = currentResponse == true
    end
    ownedSample.ghost = ghost
    ownedSample.distinct = distinct
    ownedSample.total = total
    return { bySpell = bySpell, byFamily = byFamily,
             synced = synced, ghostSuspect = ghost,
             distinct = distinct, total = total,
             generation = ownedGeneration }
end

-- Run boundary (a level below 80 seen after level 80): the previous run's
-- recorded picks are void, and we re-request granted so the fresh run's
-- owned set loads.
-- Sync trust is handled per-level in A.Owned (no fragile snapshot compare).
function A.RunBoundaryReset()
    -- The dead run's own Select is void, not granted: its wait ends with its
    -- result unknown. Voiding it opens nothing: a client Select flag still
    -- set at that moment (live or past the watchdog), or a Perks table that
    -- cannot be read, re-arms the in-flight marker, which holds every Echo
    -- action (Take, Banish, Freeze, Reroll, Orb actions) until a readable
    -- table shows no flag (ResolveInFlight then finds no record to wait for).
    -- That flag is "a selection pending", not proof that the voided Select
    -- is the one still pending. With no own Select, a client latch is handled
    -- as before.
    selectRecovery.staleList = nil -- the dead run's list
    if selectRecovery.record then
        FinishOwnSelect("voided")
        local p = PerksTbl()
        if type(p) ~= "table" or p.pendingSelectSpellId ~= nil then
            inFlightKind, inFlightSig = "select", nil
        elseif inFlightKind == "select" then
            inFlightKind, inFlightSig = nil, nil
        end
    end
    awaitingGrant = nil
    -- A run boundary voids the previous run's reroll evidence, never proves
    -- that a request sent in that run succeeded.
    ledger.rerollRecovery.record = nil
    ledger.rerollRecovery.externalEpoch = 0
    ownedProjectionRevision = ownedProjectionRevision + 1
    pendingOwnPick, pendingOwnBaseline = nil, nil
    ownedGeneration = ownedGeneration + 1
    -- A revealed board of the previous run is no admission in this one.
    ledger.revealBound = nil
    ownedConfirmedGeneration = -1
    ownedRequestGeneration = -1
    ownedBaselineRef, ownedBaselineSig = nil, nil
    ownedSeen = false
    ownedSyncedFlag = false
    ownedRequestAt = nil
    ownedRetries = 0
    boundaryAt = GetTime()
    A.RequestGranted()
end

-- `selectRecheck`: a read refresh for an unresolved own Select
-- (A.RecheckSelect). It is the same request, but it does not use up the
-- bounded owned-sync retries below.
function A.RequestGranted(selectRecheck)
    -- Session pause: no new read request, and no baseline, time or retry mark.
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false end
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    local svc = PS()
    if svc and svc.RequestGrantedPerks then
        if ownedRequestGeneration ~= ownedGeneration then
            local before = SafeCall(svc.GetGrantedPerks)
            -- The read can run other code: no baseline and no request after
            -- a Pause (or Pause and Resume) it raised.
            if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
                or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false end
            ownedBaselineRef = before
            ownedBaselineSig = GrantedSignature(before)
            ownedRequestGeneration = ownedGeneration
        end
        SafeCall(svc.RequestGrantedPerks)
        ownedRequestAt = GetTime()
        if not selectRecheck then ownedRetries = ownedRetries + 1 end
        return true
    end
end

------------------------------------------------------------------------
-- Wishlist (sole target store; NEVER IsSpellInActiveEchoLoadout)
------------------------------------------------------------------------

local function LockState(value)
    if type(value) == "boolean" then return value end
    return nil
end

local function PositiveInteger(value)
    value = tonumber(value)
    if not value or value ~= value or value <= 0 or value >= math.huge
        or value ~= math.floor(value) then return nil end
    return value
end

local function NonNegativeInteger(value)
    value = tonumber(value)
    if not value or value ~= value or value < 0 or value >= math.huge
        or value ~= math.floor(value) then return nil end
    return value
end

-- Build the internal wishlist shape from a raw echo list. echoHasQuality is
-- true for the active-loadout store (carries rolled quality) and false for a
-- designed server build (id.stack.locked on the wire -> quality is nominal,
-- taken from the catalog).
local function EchoesToWishlist(echoes, name, source, echoHasQuality, slot)
    local cat = A.Catalog()
    if type(echoes) ~= "table" then return nil end
    local entries, byFamily = {}, {}
    for i = 1, #echoes do
        local e = echoes[i]
        local id = type(e) == "table" and tonumber(e.spellId)
        if id and cat and cat.rows[id] then
            local fam = FamilyOf(id)
            local stacks = tonumber(e.stacks) or 1
            if stacks < 1 then stacks = 1 end
            local q = (echoHasQuality and (tonumber(e.quality) or 0))
                or (cat.rows[id].quality or 0)
            -- Preserve the raw tri-state lock field parsed by A.Slots(). A
            -- boolean is authoritative; an omitted or unknown field remains
            -- unavailable rather than being manufactured as false. This lets
            -- LoadPendingEchoes
            -- (ui/WishlistEditor.lua) recognize a wishlist's intended locked
            -- picks reliably, including ones that never went through Nexus's
            -- own Import button (e.g. the game's native ImportEchoLoadout UI).
            entries[#entries + 1] = { spellId = id, quality = q,
                                      stacks = stacks, family = fam,
                                      locked = LockState(e.locked),
                                      orBetter = (LockState(e.locked) ~= true
                                          and (q == 0 or q == 1)
                                          and e.orBetter == true) or nil }
            local t = byFamily[fam]
            if not t then
                byFamily[fam] = {
                    targetStacks  = stacks,
                    wishedQuality = q,
                    spellId       = id,
                    qualityTiers  = { { q = q, n = stacks, spellId = id } },
                }
            else
                t.targetStacks = t.targetStacks + stacks
                if q < t.wishedQuality then t.wishedQuality = q end
                local found = false
                for _, tier in ipairs(t.qualityTiers) do
                    if tier.q == q then
                        tier.n = tier.n + stacks
                        -- keep the spellId of this tier (first encountered wins;
                        -- all same-quality variants map to the same tier)
                        found = true
                        break
                    end
                end
                if not found then
                    t.qualityTiers[#t.qualityTiers + 1] = { q = q, n = stacks, spellId = id }
                end
            end
        end
    end
    -- Sort tiers ascending so callers walk low→high.
    for _, t in pairs(byFamily) do
        if t.qualityTiers and #t.qualityTiers > 1 then
            table.sort(t.qualityTiers, function(a, b) return a.q < b.q end)
        end
    end
    if #entries == 0 then return nil end
    return { name = tostring(name or ""), entries = entries,
             byFamily = byFamily, source = source, slot = slot }
end

-- Target resolution (corrected 2026-07-24 -- supersedes addendum B4's
-- "GetActiveEchoLoadout only"). Reality: the modern Echo Journal's "Echo
-- Wishlist" section is DESIGNED server build slots (verified==false / ids
-- above the snapshot range); activating one only sets serverActiveSlot and
-- NEVER feeds GetActiveEchoLoadout (perks_service SS-542 handler). So:
--   1. an explicit active loadout ("Play with..." -> SetActiveEchoLoadout)
--      wins when present (legacy, rare in the current UI); else
--   2. the designed "Echo Wishlist" build -- the active one if a designed
--      build is active, else the sole designed build; ambiguous only when
--      several exist with none active.
local function WishlistIdentity(echoes)
    if type(echoes) ~= "table" then return nil end
    local totals = {}
    for i = 1, #echoes do
        local e = echoes[i]
        if type(e) ~= "table" then return nil end
        local id = PositiveInteger(e.spellId)
        local stacks = e.stacks == nil and 1 or PositiveInteger(e.stacks)
        local quality = e.quality == nil and 0 or NonNegativeInteger(e.quality)
        if not id or not stacks or quality == nil then return nil end
        totals[id] = (totals[id] or 0) + stacks
    end
    local parts = {}
    for id, stacks in pairs(totals) do
        parts[#parts + 1] = tostring(id) .. ":" .. tostring(stacks)
    end
    if #parts == 0 then return nil end
    table.sort(parts)
    return table.concat(parts, ",")
end

local MAX_WISHLIST_ECHOES = 79
local MAX_WISHLIST_LOCKED_TARGETS = 6
local MAX_COMPLETE_WISHLIST_ECHOES = MAX_WISHLIST_ECHOES
    + MAX_WISHLIST_LOCKED_TARGETS
local WISHLIST_LOCK_EVIDENCE_VERSION = 1

local function WishlistStackTotal(echoes)
    local total = 0
    for i = 1, #(echoes or {}) do
        total = total + math.max(1, tonumber(echoes[i].stacks) or 1)
    end
    return total
end

local function WishlistRequiresLockEvidence(candidate)
    return type(candidate) == "table"
        and tonumber(candidate.lockEvidenceVersion)
            ~= WISHLIST_LOCK_EVIDENCE_VERSION
        and WishlistStackTotal(candidate.echoes) > MAX_WISHLIST_ECHOES
end

local function AllWishlistLocksExplicitFalse(echoes)
    if type(echoes) ~= "table" or #echoes < 1 then return false end
    for i = 1, #echoes do
        if type(echoes[i]) ~= "table" or echoes[i].locked ~= false then
            return false
        end
    end
    return true
end

-- Designed builds can contain the ordinary 79-copy upload plus as many as six
-- explicit locked targets. A legacy record without role evidence remains
-- visible up to the 85-copy envelope; explicit user confirmation supplies PLAN
-- roles without making any claim about owned/granted Echoes. Existing exact
-- active-loadout evidence may also resolve the roles when actually available.
local function NormalizeWishlistEchoes(echoes, evidenceVersion, allowInlineEvidence)
    if type(echoes) ~= "table" then return nil end
    local count, maxIndex = 0, 0
    for index in pairs(echoes) do
        if type(index) == "number" then
            if index < 1 or index ~= math.floor(index) then return nil end
            count = count + 1
            if index > maxIndex then maxIndex = index end
        end
    end
    if count < 1 or count ~= maxIndex then return nil end

    local markedEvidence = tonumber(evidenceVersion)
        == WISHLIST_LOCK_EVIDENCE_VERSION
    local inlineEvidence = allowInlineEvidence and true or false
    local out = {}
    for i = 1, maxIndex do
        local entry = echoes[i]
        if type(entry) ~= "table" or type(entry.locked) ~= "boolean" then
            inlineEvidence = false
            if markedEvidence then return nil end
        end
    end
    local hasLockEvidence = markedEvidence or inlineEvidence
    local ordinaryStacks, lockedStacks, totalStacks = 0, 0, 0
    for i = 1, maxIndex do
        local entry = echoes[i]
        local spellId = type(entry) == "table"
            and PositiveInteger(entry.spellId) or nil
        local stacks = type(entry) == "table"
            and PositiveInteger(entry.stacks) or nil
        local quality = type(entry) == "table" and (entry.quality == nil
            and 0 or NonNegativeInteger(entry.quality)) or nil
        if not spellId or not stacks or quality == nil then
            return nil
        end
        totalStacks = totalStacks + stacks
        if hasLockEvidence and entry.locked then
            lockedStacks = lockedStacks + stacks
        elseif hasLockEvidence then
            ordinaryStacks = ordinaryStacks + stacks
        end
        if (hasLockEvidence and ordinaryStacks > MAX_WISHLIST_ECHOES)
            or lockedStacks > MAX_WISHLIST_LOCKED_TARGETS
            or totalStacks > MAX_COMPLETE_WISHLIST_ECHOES then return nil end
        out[i] = {
            spellId=spellId, quality=quality,
            stacks=stacks,
            locked=LockState(entry.locked),
        }
    end
    return out, hasLockEvidence,
        hasLockEvidence and "authoritative" or "unavailable"
end

-- Fixed diagnostic states distinguish a missing identity from a malformed or
-- mismatched one without ever turning an unknown lock flag into false. The
-- passive "unavailable" marker is authoritative for classification: it keeps
-- an over-envelope identity visible while withholding all action authority.
local function ClassifyWishlistEvidence(candidate, expectedKey)
    if candidate == nil then return "identity-unavailable" end
    if type(candidate) ~= "table" or type(candidate.echoes) ~= "table" then
        return "invalid-schema"
    end
    if candidate.lockEvidenceStatus ~= nil
        and candidate.lockEvidenceStatus ~= "unavailable"
        and candidate.lockEvidenceStatus ~= "authoritative" then
        return "invalid-schema"
    end
    if candidate.lockEvidenceVersion ~= nil
        and tonumber(candidate.lockEvidenceVersion)
            ~= WISHLIST_LOCK_EVIDENCE_VERSION then
        return "invalid-schema"
    end
    if candidate.lockEvidenceStatus == "unavailable"
        and tonumber(candidate.lockEvidenceVersion)
            == WISHLIST_LOCK_EVIDENCE_VERSION then
        return "invalid-schema"
    end
    if candidate.key ~= nil and type(candidate.key) ~= "string" then
        return "invalid-schema"
    end
    for index, entry in pairs(candidate.echoes) do
        if type(index) == "number" and (type(entry) ~= "table"
            or (entry.locked ~= nil and type(entry.locked) ~= "boolean")) then
            return "invalid-schema"
        end
    end

    local allowInlineEvidence = candidate.lockEvidenceStatus ~= "unavailable"
    local echoes, hasLockEvidence = NormalizeWishlistEchoes(
        candidate.echoes, candidate.lockEvidenceVersion, allowInlineEvidence)
    if not echoes then return "invalid-schema" end
    local key = WishlistIdentity(echoes)
    if not key then return "invalid-schema" end
    if type(candidate.key) == "string" and candidate.key ~= ""
        and candidate.key ~= key then
        return "association-mismatch", key
    end
    if expectedKey ~= nil and (type(expectedKey) ~= "string"
        or expectedKey == "" or expectedKey ~= key) then
        return "association-mismatch", key
    end
    if not hasLockEvidence
        and WishlistStackTotal(echoes) > MAX_WISHLIST_ECHOES then
        return "evidence-pending", key
    end
    return "actionable", key
end

-- P1.3: a Wishlist is a desired plan, not a claim about current ownership.
-- Legacy server mirrors can omit all role bits. An explicit choice, or the
-- user's enabled current-lock default on an open/import action, can fill them.
-- Both are local desired-plan evidence, never grants of ownership. Persist as a
-- bounded character-local array: full content lives in VALUES, never a wide
-- SavedVariables key. Exact ID/quality/copy comparison protects slot reuse and
-- hash collisions; neither input order nor the permanent-slot display matters.
local WishlistRoles = { VERSION=1, MAX_RECORDS=128, OR_BETTER_MAX_RECORDS=512 }

function WishlistRoles.CopyDesign(value)
    if type(value)~="table" then return value end
    local out={}
    for key,item in pairs(value) do out[key]=WishlistRoles.CopyDesign(item) end
    return out
end

-- Keep assignment records within the existing six-level saved graph bound.
-- The runtime target map has two extra wrapper tables; persist its exact rows.
function WishlistRoles.EncodeDesign(targets)
    if targets==nil then return nil end
    local model=Nexus.WishlistModel.New()
    local entries=model.TargetMapEntries(targets)
    if not entries then return nil,"invalid permanent design" end
    local rows={}
    for _,target in ipairs(entries) do
        local source=type(target.value)=="table" and target.value.rows
            or {{spellId=target.spellId,stacks=target.copies,replaces=target.replaces}}
        for _,row in ipairs(source) do
            rows[#rows+1]={spellId=row.spellId,quality=row.quality,stacks=row.stacks,
                replaces=row.replaces or target.replaces}
        end
    end
    return rows
end

function WishlistRoles.DecodeDesign(rows)
    if rows==nil then return nil end
    if type(rows)~="table" or #rows>6 then return false end
    local targets,count={},0
    for index,row in pairs(rows) do
        if type(index)~="number" or index<1 or index>#rows or index~=math.floor(index)
            or type(row)~="table" or type(row.spellId)~="number" then return false end
        count=count+1
        local target=targets[row.spellId] or {version=1,copies=0,rows={}}
        targets[row.spellId]=target
        target.copies=target.copies+(tonumber(row.stacks) or 0)
        target.rows[#target.rows+1]={spellId=row.spellId,quality=row.quality,stacks=row.stacks,
            replaces=row.replaces,locked=true,sourceRole="locked"}
    end
    if count~=#rows or not Nexus.WishlistModel.New().TargetMapEntries(targets) then return false end
    return targets
end

function WishlistRoles.Content(echoes)
    local normalized = NormalizeWishlistEchoes(echoes, nil, false)
    if not normalized then return nil end
    local totals, parts = {}, {}
    for _, e in ipairs(normalized) do
        if e.quality > 255 then return nil end
        local k = tostring(e.spellId) .. ":" .. tostring(e.quality)
        totals[k] = (totals[k] or 0) + e.stacks
    end
    for k, copies in pairs(totals) do
        parts[#parts + 1] = k .. ":" .. tostring(copies)
    end
    table.sort(parts)
    return table.concat(parts, ","), normalized
end

function WishlistRoles.RoleKey(echoes)
    local totals,parts={},{}
    for _,e in ipairs(echoes) do
        local k=tostring(e.spellId)..":"..tostring(e.quality)..":"..tostring(e.locked==true)
        totals[k]=(totals[k] or 0)+e.stacks
    end
    for k,n in pairs(totals) do parts[#parts+1]=k..":"..tostring(n) end
    table.sort(parts);return table.concat(parts,",")
end

function WishlistRoles.IsLocal(source)
    return source == "user-confirmed" or source == "current-locks"
end

function WishlistRoles.Projection(candidate, echoes, source)
    return {
        slot=candidate.slot,name=candidate.name,count=#echoes,
        echoes=echoes,key=WishlistIdentity(echoes),active=candidate.active,
        stored=candidate.stored,
        assignmentId=candidate.assignmentId,
        designTargets=WishlistRoles.CopyDesign(candidate.designTargets),
        orBetterIds=WishlistRoles.NormalizeOrBetter(candidate.orBetterIds, echoes),
        lockEvidenceVersion=WISHLIST_LOCK_EVIDENCE_VERSION,
        lockEvidenceStatus="authoritative",
        evidenceSource=WishlistRoles.IsLocal(source) and source or "user-confirmed",
    }
end

-- Local-only per-Echo "or better" choices. Stored as a flat sorted array of
-- ordinary Common/Uncommon spell IDs inside assignment records and in a bounded
-- character-local array (state.wishlistOrBetter, depth <= 4, no wide keys).
function WishlistRoles.NormalizeOrBetter(ids, echoes)
    local eligible = nil
    local cat = type(echoes) == "table" and A.Catalog and A.Catalog() or nil
    if type(echoes) == "table" then
        eligible = {}
        for _, e in ipairs(echoes) do
            if type(e) == "table" and LockState(e.locked) ~= true then
                local id = PositiveInteger(e.spellId)
                if id then
                    local row = cat and cat.rows and cat.rows[id]
                    local q = row and NonNegativeInteger(row.quality)
                    if q == nil then q = e.quality == nil and 0 or NonNegativeInteger(e.quality) end
                    if q == 0 or q == 1 then eligible[id] = true end
                end
            end
        end
    end
    local seen, out = {}, {}
    local function add(rawId)
        local id = PositiveInteger(rawId)
        if not id or seen[id] or #out >= MAX_WISHLIST_ECHOES then return end
        if eligible ~= nil and not eligible[id] then return end
        seen[id] = true
        out[#out + 1] = id
    end
    if type(ids) == "table" then
        for _, rawId in ipairs(ids) do add(rawId) end
    end
    if type(echoes) == "table" then
        for _, e in ipairs(echoes) do
            if type(e) == "table" and e.orBetter == true and LockState(e.locked) ~= true then
                add(e.spellId)
            end
        end
    end
    if #out == 0 then return nil end
    table.sort(out)
    return out
end

function WishlistRoles.OrBetterKey(ids)
    if type(ids) ~= "table" or #ids == 0 then return "" end
    local parts = {}
    for i = 1, #ids do parts[i] = tostring(ids[i]) end
    return table.concat(parts, ",")
end

function WishlistRoles.FindOrBetterIndex(records, key, storedName, slotNum, previous)
    if type(records) ~= "table" then return nil end
    local slotlessIdx = nil
    for i = 1, #records do
        local rec = records[i]
        if type(rec) == "table" and rec.key == key and tostring(rec.name or "") == storedName then
            local recSlot = PositiveInteger(rec.slot)
            if slotNum ~= nil then
                if recSlot == slotNum then return i end
                if recSlot == nil and slotlessIdx == nil then slotlessIdx = i end
            elseif recSlot == nil then
                return i
            end
        end
    end
    if slotlessIdx ~= nil then return slotlessIdx end
    if type(previous) ~= "table" then return nil end
    local prevKey = type(previous.key) == "string" and previous.key ~= "" and previous.key or nil
    local prevName = tostring(previous.name or "")
    local prevSlot = PositiveInteger(previous.slot)
    if not prevKey or prevName == "" then return nil end
    local prevSlotless = nil
    for i = 1, #records do
        local rec = records[i]
        if type(rec) == "table" and rec.key == prevKey and tostring(rec.name or "") == prevName then
            local recSlot = PositiveInteger(rec.slot)
            if prevSlot ~= nil then
                if recSlot == prevSlot then return i end
                if recSlot == nil and prevSlotless == nil then prevSlotless = i end
            elseif recSlot == nil then
                return i
            end
        end
    end
    return prevSlotless
end

function WishlistRoles.StoredOrBetter(echoes, name, slot)
    local key = WishlistIdentity(echoes)
    local wantName = tostring(name or "")
    if not key or wantName == "" then return nil end
    local character = Store and Store.State and Store.State()
    local records = character and character.wishlistOrBetter
    if type(records) ~= "table" or #records > WishlistRoles.OR_BETTER_MAX_RECORDS then return nil end
    local wantSlot = PositiveInteger(slot)
    local slotlessIds, namedKey, namedIds, conflict = nil, nil, nil, false
    for i = 1, #records do
        local rec = records[i]
        if type(rec) == "table" and rec.version == WishlistRoles.VERSION
            and rec.key == key and tostring(rec.name or "") == wantName then
            local recSlot = PositiveInteger(rec.slot)
            local ids = WishlistRoles.NormalizeOrBetter(rec.spellIds, echoes)
            if wantSlot ~= nil then
                if recSlot == wantSlot then return ids end
                if recSlot == nil and slotlessIds == nil then slotlessIds = ids end
            else
                local sig = WishlistRoles.OrBetterKey(ids)
                if namedKey == nil then
                    namedKey, namedIds = sig, ids
                elseif namedKey ~= sig then
                    conflict = true
                end
            end
        end
    end
    if wantSlot ~= nil then return slotlessIds end
    if not conflict then return namedIds end
    return nil
end

function WishlistRoles.SyncOrBetterInState(state, key, storedName, slotNum, ids, syncAssignments, previous)
    if type(state) ~= "table" or not key or storedName == "" then return true end
    local current = state.wishlistOrBetter
    if current ~= nil and type(current) ~= "table" then return false end
    local function slotCompatible(recSlot)
        if slotNum ~= nil and recSlot ~= nil then return recSlot == slotNum end
        return true
    end
    local changed = false
    if current ~= nil or ids ~= nil then
        current = current or {}
        if not ids then
            for i = #current, 1, -1 do
                local rec = current[i]
                if type(rec) == "table" and rec.key == key
                    and tostring(rec.name or "") == storedName
                    and slotCompatible(PositiveInteger(rec.slot)) then
                    table.remove(current, i)
                    changed = true
                end
            end
            if type(previous) == "table" then
                local prevIdx = WishlistRoles.FindOrBetterIndex(current, nil, nil, nil, previous)
                if prevIdx then
                    table.remove(current, prevIdx)
                    changed = true
                end
            end
            if changed then
                if #current == 0 then state.wishlistOrBetter = nil
                else state.wishlistOrBetter = current end
            end
        else
            local idx = WishlistRoles.FindOrBetterIndex(current, key, storedName, slotNum, previous)
            local keptSlot = slotNum or (idx and PositiveInteger(current[idx].slot)) or nil
            local row = {version=WishlistRoles.VERSION, key=key, name=storedName,
                slot=keptSlot, spellIds=WishlistRoles.CopyDesign(ids)}
            if idx then current[idx] = row
            elseif #current < WishlistRoles.OR_BETTER_MAX_RECORDS then current[#current + 1] = row
            else return false end
            state.wishlistOrBetter = current
        end
    end
    if syncAssignments then
        local function syncRecord(rec)
            if type(rec) ~= "table" or rec.key ~= key
                or tostring(rec.name or "") ~= storedName then return end
            if not slotCompatible(PositiveInteger(rec.slot)) then return end
            if ids then rec.orBetterIds = WishlistRoles.CopyDesign(ids)
            else rec.orBetterIds = nil end
        end
        syncRecord(state.firstRunWishlist)
        if type(state.loadoutWishlists) == "table" then
            for _, rec in pairs(state.loadoutWishlists) do syncRecord(rec) end
        end
    end
    return true
end

function WishlistRoles.RememberOrBetter(echoes, name, spellIds, slot, previous)
    if A.DIAGNOSTIC_PASSIVE then return false, "diagnostic mode is read-only" end
    local key = WishlistIdentity(echoes)
    if not key then return false, "Invalid Wishlist contents" end
    local ids = WishlistRoles.NormalizeOrBetter(spellIds, echoes)
    local storedName = tostring(name or "")
    if storedName == "" then return true end
    local slotNum = PositiveInteger(slot)
    local character = Store and Store.State and Store.State()
    if type(character) ~= "table" then return false, "Wishlist storage is unavailable" end
    local old = character.wishlistOrBetter
    if old ~= nil and type(old) ~= "table" then
        return false, "Saved or-better choices are malformed; no data was replaced"
    end
    old = old or {}
    local count, maxIndex = 0, 0
    for k in pairs(old) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false, "Saved or-better choices are malformed; no data was replaced"
        end
        count = count + 1; maxIndex = math.max(maxIndex, k)
    end
    if count ~= maxIndex or count > WishlistRoles.OR_BETTER_MAX_RECORDS then
        return false, "Saved or-better choices are malformed; no data was replaced"
    end
    local function slotCompatible(recSlot)
        if slotNum ~= nil and recSlot ~= nil then return recSlot == slotNum end
        return true
    end
    local matchIndex = WishlistRoles.FindOrBetterIndex(old, key, storedName, slotNum, previous)
    local assignmentNeedsSync = false
    local function needsSync(rec)
        if type(rec) == "table" and rec.key == key and tostring(rec.name or "") == storedName
            and slotCompatible(PositiveInteger(rec.slot)) then
            if WishlistRoles.OrBetterKey(rec.orBetterIds) ~= WishlistRoles.OrBetterKey(ids) then
                assignmentNeedsSync = true
            end
        end
    end
    needsSync(character.firstRunWishlist)
    if type(character.loadoutWishlists) == "table" then
        for _, rec in pairs(character.loadoutWishlists) do needsSync(rec) end
    end
    if not ids and not matchIndex and not assignmentNeedsSync then return true end
    if ids and not matchIndex and #old >= WishlistRoles.OR_BETTER_MAX_RECORDS then
        return false, "Saved or-better limit reached; no existing choices were removed", "limit"
    end
    local ok, why = UpdateStoreState(function(state)
        return WishlistRoles.SyncOrBetterInState(state, key, storedName, slotNum, ids, true, previous)
    end)
    if not ok or why == false then return false, "Could not preserve Wishlist or-better choices" end
    MarkWishlistProjectionDirty()
    return true
end

function A.RememberWishlistOrBetter(echoes, name, spellIds, slot, previous)
    return WishlistRoles.RememberOrBetter(echoes, name, spellIds, slot, previous)
end

function A.WishlistOrBetter(echoes, name, slot)
    return WishlistRoles.StoredOrBetter(echoes, name, slot)
end

function WishlistRoles.Stored(candidate)
    local signature = WishlistRoles.Content(candidate.echoes)
    if not signature then return nil end
    local character = Store and Store.State and Store.State()
    local choices = character and character.wishlistRoleChoices
    if type(choices) ~= "table" or #choices > WishlistRoles.MAX_RECORDS then
        return nil
    end
    for i=1,#choices do
        local record=choices[i]
        if type(record)=="table" and record.version==WishlistRoles.VERSION
            and record.signature==signature then
            local typed=NormalizeWishlistEchoes(record.echoes,
                WISHLIST_LOCK_EVIDENCE_VERSION,false)
            if typed and WishlistRoles.Content(typed)==signature then
                return WishlistRoles.Projection(candidate,typed,record.source)
            end
        end
    end
    return nil
end

function WishlistRoles.Remember(echoes, source)
    if source ~= nil and not WishlistRoles.IsLocal(source) then
        return false,"Invalid local role provenance"
    end
    if A.DIAGNOSTIC_PASSIVE then return false, "diagnostic mode is read-only" end
    local typed=NormalizeWishlistEchoes(echoes,WISHLIST_LOCK_EVIDENCE_VERSION,false)
    if not typed then return false,"Choose at most six locked copies and at most 79 ordinary copies" end
    local signature=WishlistRoles.Content(typed)
    if not signature then return false,"Invalid Wishlist role contents" end
    local character=Store and Store.State and Store.State()
    if type(character)~="table" then return false,"Wishlist storage is unavailable" end
    local old=character.wishlistRoleChoices
    if old~=nil and type(old)~="table" then return false,"Saved role choices are malformed; no data was replaced" end
    old=old or {}
    local count,maxIndex=0,0
    for k in pairs(old) do
        if type(k)~="number" or k<1 or k~=math.floor(k) then
            return false,"Saved role choices are malformed; no data was replaced"
        end
        count=count+1;maxIndex=math.max(maxIndex,k)
    end
    if count~=maxIndex or count>WishlistRoles.MAX_RECORDS then
        return false,"Saved role choices are malformed; no data was replaced"
    end
    local replacement
    for i=1,#old do
        if type(old[i])=="table" and old[i].signature==signature then
            replacement=i;break
        end
    end
    if not replacement and #old>=WishlistRoles.MAX_RECORDS then
        -- "limit": the one refusal a caller may go on after (nothing is malformed or lost).
        return false,"Saved role-choice limit reached; no existing choices were removed","limit"
    end
    local ok,why=UpdateStoreState(function(state)
        local current=state.wishlistRoleChoices
        if current~=nil and type(current)~="table" then return false end
        -- UpdateStateV1 executes synchronously. Preserve all other records and
        -- use a detached normalized payload (no aliases into the live mirror).
        current=current or {}
        current[replacement or (#current+1)]={version=WishlistRoles.VERSION,
            signature=signature,echoes=typed,source=source or "user-confirmed"}
        state.wishlistRoleChoices=current
        return true
    end)
    if not ok or why==false then return false,"Could not preserve Wishlist role choices" end
    MarkWishlistProjectionDirty()
    return true
end

-- Called only after a user-confirmed save/role action. Does not assign a
-- loadout, upload a build, or change permanent owned Echoes.
function A.RememberWishlistRoles(echoes)
    return WishlistRoles.Remember(echoes)
end

local function WishlistEchoesFromIdentity(key)
    if type(key) ~= "string" or key == "" then return nil end
    local out, totalStacks = {}, 0
    for part in key:gmatch("[^,]+") do
        if #out >= MAX_COMPLETE_WISHLIST_ECHOES then return nil end
        local idText, stacksText = part:match("^(%d+):(%d+)$")
        local spellId, stacks = tonumber(idText), tonumber(stacksText)
        if not spellId or spellId <= 0 or not stacks or stacks < 1 then
            return nil
        end
        totalStacks = totalStacks + stacks
        if totalStacks > MAX_COMPLETE_WISHLIST_ECHOES then return nil end
        out[#out + 1] = {
            spellId=spellId, quality=0, stacks=stacks,
        }
    end
    return #out > 0 and out or nil
end

local function StoredWishlistRecord(candidate)
    candidate = type(candidate) == "table" and candidate or {}
    local design=candidate.designTargets
    if design==nil then design=WishlistRoles.DecodeDesign(candidate.designRows) end
    local designRows,designError=WishlistRoles.EncodeDesign(design)
    if designError then return nil end
    local echoes, hasLockEvidence = NormalizeWishlistEchoes(
        candidate.echoes, candidate.lockEvidenceVersion,
        candidate.lockEvidenceStatus ~= "unavailable")
    if not echoes then return nil end
    if not hasLockEvidence
        and WishlistStackTotal(echoes) > MAX_WISHLIST_ECHOES then return nil end
    local key = WishlistIdentity(echoes)
    if type(candidate.key) == "string" and candidate.key ~= ""
        and candidate.key ~= key then return nil end
    local record = {
        slot=tonumber(candidate.slot), name=tostring(candidate.name or ""),
        key=key,
        assignmentId=candidate.assignmentId,
        designRows=designRows,
    }
    local orBetterIds = WishlistRoles.NormalizeOrBetter(candidate.orBetterIds, candidate.echoes)
    if orBetterIds then record.orBetterIds = orBetterIds end
    if echoes then record.echoes = echoes end
    if hasLockEvidence then
        record.lockEvidenceVersion = WISHLIST_LOCK_EVIDENCE_VERSION
    end
    if WishlistRoles.IsLocal(candidate.evidenceSource) then
        record.evidenceSource = candidate.evidenceSource
    elseif candidate.evidenceSource == "verified-active" then
        -- The user may associate this exact identity, but cached role evidence
        -- still has to be rechecked against the active loadout on later reads.
        record.evidenceSource = "verified-active"
    end
    return record
end

local function CandidateFromStoredRecord(saved)
    if type(saved) ~= "table" then return nil end
    local design=WishlistRoles.DecodeDesign(saved.designRows)
    if saved.designRows==nil then design=WishlistRoles.CopyDesign(saved.designTargets) end
    local echoes, hasLockEvidence = NormalizeWishlistEchoes(
        saved.echoes, saved.lockEvidenceVersion, false)
    if not echoes then echoes = WishlistEchoesFromIdentity(saved.key) end
    if not echoes then return nil end
    local key = WishlistIdentity(echoes)
    if type(saved.key) == "string" and saved.key ~= ""
        and saved.key ~= key then return nil end
    local candidate = {
        slot=tonumber(saved.slot), name=tostring(saved.name or ""),
        count=#echoes, echoes=echoes, key=key, active=false, stored=true,
        assignmentId=saved.assignmentId,
        designTargets=design,
        orBetterIds=WishlistRoles.NormalizeOrBetter(saved.orBetterIds, echoes),
        evidenceSource=(saved.evidenceSource == "verified-active"
            or WishlistRoles.IsLocal(saved.evidenceSource)) and saved.evidenceSource or nil,
        lockEvidenceVersion=hasLockEvidence
            and WISHLIST_LOCK_EVIDENCE_VERSION or nil,
    }
    if WishlistRequiresLockEvidence(candidate) then
        candidate.lockEvidenceStatus = "unavailable"
    end
    return candidate
end

local function CandidateSnapshot(candidate, expectedSlot)
    if type(candidate) ~= "table"
        or tonumber(candidate.slot) ~= tonumber(expectedSlot) then return nil end
    local echoes, hasLockEvidence = NormalizeWishlistEchoes(
        candidate.echoes, candidate.lockEvidenceVersion,
        candidate.lockEvidenceStatus ~= "unavailable")
    if not echoes then return nil end
    if not hasLockEvidence and WishlistStackTotal(echoes) > MAX_WISHLIST_ECHOES
        and candidate.lockEvidenceStatus ~= "unavailable" then return nil end
    local key = WishlistIdentity(echoes)
    if type(candidate.key) == "string" and candidate.key ~= ""
        and candidate.key ~= key then return nil end
    local snapshot = {
        slot=tonumber(candidate.slot), name=tostring(candidate.name or ""),
        count=#echoes, echoes=echoes, key=key, active=false,
        assignmentId=candidate.assignmentId,
        designTargets=WishlistRoles.CopyDesign(candidate.designTargets),
        orBetterIds=WishlistRoles.NormalizeOrBetter(candidate.orBetterIds, candidate.echoes),
        evidenceSource=(candidate.evidenceSource == "verified-active"
            or WishlistRoles.IsLocal(candidate.evidenceSource)) and candidate.evidenceSource or nil,
        lockEvidenceVersion=hasLockEvidence
            and WISHLIST_LOCK_EVIDENCE_VERSION or nil,
    }
    if WishlistRequiresLockEvidence(snapshot) then
        snapshot.lockEvidenceStatus = "unavailable"
    end
    return snapshot
end

-- A server upload carries rolled contents only. Equal rolled contents cannot
-- identify a local permanent design. Keep that design on its exact assignment;
-- use a unique exact-content/name mirror only to locate its editable server row.
function WishlistRoles.ResolveSaved(saved, candidates)
    local fallback=CandidateFromStoredRecord(saved)
    if not fallback then return nil end
    fallback.orBetterResolved=true
    local content=WishlistRoles.Content(fallback.echoes)
    local matches,named={},{}
    for _,candidate in ipairs(candidates) do
        if candidate.key==fallback.key and WishlistRoles.Content(candidate.echoes)==content then
            matches[#matches+1]=candidate
            if candidate.name==fallback.name then named[#named+1]=candidate end
        end
    end
    local function shallow(c)
        local copy={}
        for k,v in pairs(c) do copy[k]=v end
        return copy
    end
    local mirror=#named==1 and named[1] or (#named==0 and #matches==1 and matches[1] or nil)
    if fallback.designTargets~=nil then
        -- The permanent rows are not in the mirror. A differently named plan
        -- with the same rolled rows cannot identify this design's server slot.
        mirror=#named==1 and named[1] or nil
        fallback.slot=mirror and mirror.slot or nil
        fallback.mirrorUnavailable=not mirror
        return fallback
    end
    if fallback.orBetterIds~=nil then
        mirror=#named==1 and named[1] or nil
        if mirror then
            local out=shallow(mirror)
            out.assignmentId=saved.assignmentId
            out.orBetterIds=WishlistRoles.CopyDesign(fallback.orBetterIds)
            out.orBetterResolved=true
            return out
        end
        fallback.slot=nil;fallback.mirrorUnavailable=true
        return fallback
    end
    if mirror then
        local out=shallow(mirror)
        out.assignmentId=saved.assignmentId
        out.orBetterIds=nil
        out.orBetterResolved=true
        return out
    end
    fallback.slot=nil;fallback.mirrorUnavailable=true
    return fallback
end

-- Whether the retained permanent designs of one rolled-content key differ.
-- A server mirror carries rolled rows only, so a plain mirror of that content
-- cannot say which design it means. The content-key bucket, every stored
-- assignment, the first-run plan and the removal history are retained
-- designs; when the bucket exists and two of them differ, none is chosen for
-- the mirror (not the first saved, the newest or any other guess). Designs are
-- compared by their canonical target token.
function WishlistRoles.DesignAmbiguous(state, key)
    if type(state) ~= "table" or type(key) ~= "string" or key == "" then return false end
    local buckets = state.lockDesignTargetsBySlot
    if type(buckets) ~= "table" or buckets[key] == nil then return false end
    A._assignmentTargetModel = A._assignmentTargetModel or Nexus.WishlistModel.New()
    local tokenOf = A._assignmentTargetModel.TargetMapToken
    local first
    local function Differs(design)
        if design == nil or design == false then return false end
        local token = tokenOf(design) or "invalid"
        if first == nil then first = token; return false end
        return token ~= first
    end
    local function RecordDiffers(saved)
        if type(saved) ~= "table"
            or (saved.designRows == nil and saved.designTargets == nil) then return false end
        local savedKey = saved.key
        if type(savedKey) ~= "string" then
            local candidate = CandidateFromStoredRecord(saved)
            savedKey = candidate and candidate.key
        end
        if savedKey ~= key then return false end
        local design = saved.designTargets
        if saved.designRows ~= nil then design = WishlistRoles.DecodeDesign(saved.designRows) end
        return Differs(design)
    end
    if Differs(buckets[key]) or RecordDiffers(state.firstRunWishlist) then return true end
    for _, saved in pairs(type(state.loadoutWishlists) == "table" and state.loadoutWishlists or {}) do
        if RecordDiffers(saved) then return true end
    end
    for _, retained in ipairs(type(state.forgottenWishlists) == "table" and state.forgottenWishlists or {}) do
        if type(retained) == "table" and RecordDiffers(retained.record) then return true end
    end
    return false
end

-- The design an explicit selection of a plain server row carries when its
-- rolled contents alone are ambiguous (DesignAmbiguous). A retained design is
-- kept under its plan's name and contents, and ResolveSaved puts it only on
-- the unique live row of that name and contents. So the clicked row is that
-- plan when it is still the row the picker showed (same name and contents),
-- ResolveSaved puts that plan's validated stored record on exactly this row,
-- and every other retained design that could be this plan's is the same one.
-- The content-key bucket names no plan: it must be that design, or the design
-- of a valid retained plan of another name. Otherwise -- a row renamed since
-- the picker opened, two designs for this plan, a bucket no retained plan
-- explains, a record only its stored key ties to these contents -- nil, and
-- the read stays unavailable. Read-only; the records DesignAmbiguous counts.
function WishlistRoles.SelectedDesign(state, clicked, selected, live)
    if type(clicked) ~= "table" or type(selected) ~= "table"
        or selected.designTargets ~= nil
        or not WishlistRoles.DesignAmbiguous(state, selected.key) then return nil end
    local key, name, slot = selected.key, tostring(selected.name or ""), tonumber(selected.slot)
    local content = WishlistRoles.Content(selected.echoes)
    if name == "" or not slot or not content or clicked.key ~= key
        or tostring(clicked.name or "") ~= name
        or WishlistRoles.Content(clicked.echoes) ~= content then return nil end
    A._assignmentTargetModel = A._assignmentTargetModel or Nexus.WishlistModel.New()
    local tokenOf = A._assignmentTargetModel.TargetMapToken
    local own, agreed, others = nil, nil, {}
    local function Agrees(saved)
        if type(saved) ~= "table"
            or (saved.designRows == nil and saved.designTargets == nil) then return true end
        local candidate = CandidateFromStoredRecord(saved)
        local savedKey = saved.key
        if type(savedKey) ~= "string" then savedKey = candidate and candidate.key end
        if savedKey ~= key then return true end
        local design = candidate and candidate.designTargets
        local token = type(design) == "table" and tokenOf(design) or nil
        -- A valid plan of another name is another plan.
        if token and candidate.name ~= "" and candidate.name ~= name then
            others[token] = true
            return true
        end
        -- Anything else could be this plan's: one design only.
        if not token or (agreed ~= nil and token ~= agreed) then return false end
        agreed = token
        local resolved = WishlistRoles.ResolveSaved(saved, live)
        if resolved and tonumber(resolved.slot) == slot then own = design end
        return true
    end
    if not Agrees(state.firstRunWishlist) then return nil end
    for _, saved in pairs(type(state.loadoutWishlists) == "table" and state.loadoutWishlists or {}) do
        if not Agrees(saved) then return nil end
    end
    for _, retained in ipairs(type(state.forgottenWishlists) == "table" and state.forgottenWishlists or {}) do
        if type(retained) == "table" and not Agrees(retained.record) then return nil end
    end
    local bucket = tokenOf(state.lockDesignTargetsBySlot[key])
    if own == nil or not bucket or (bucket ~= agreed and not others[bucket]) then return nil end
    return WishlistRoles.CopyDesign(own)
end

function WishlistRoles.Wishlist(candidate, source, hasQuality)
    local wishlist=EchoesToWishlist(candidate.echoes,candidate.name,source,hasQuality,candidate.slot)
    if wishlist then
        wishlist.assignmentId=candidate.assignmentId
        wishlist.designTargets=WishlistRoles.CopyDesign(candidate.designTargets)
        wishlist.mirrorUnavailable=candidate.mirrorUnavailable
        local orBetterIds=WishlistRoles.NormalizeOrBetter(candidate.orBetterIds, wishlist.entries)
        if orBetterIds==nil and candidate.orBetterResolved~=true then
            orBetterIds=WishlistRoles.StoredOrBetter(wishlist.entries, candidate.name, candidate.slot)
        end
        wishlist.orBetterResolved=true
        if orBetterIds then
            wishlist.orBetterIds=orBetterIds
            local orBetterSet={}
            for i=1,#orBetterIds do orBetterSet[orBetterIds[i]]=true end
            for _,entry in ipairs(wishlist.entries or {}) do
                if entry.locked~=true and (entry.quality==0 or entry.quality==1)
                    and orBetterSet[entry.spellId] then
                    entry.orBetter=true
                end
            end
        end
        -- A plan without its own design would read the content-key bucket;
        -- when retained designs of that content differ, it reads none.
        if candidate.designTargets==nil then
            local state=Store and Store.State and Store.State() or nil
            wishlist.designAmbiguous=WishlistRoles.DesignAmbiguous(state,
                A.WishlistKey(wishlist.entries)) or nil
        end
    end
    return wishlist
end

-- Public wrapper: a stable, content-based wishlist identity (spellId:stacks
-- pairs, sorted) usable outside this file. See LockDesignTargetsFor/
-- LockDesignTargets (core/Main.lua, ui/WishlistEditor.lua) -- this is what
-- locked-slot designs are keyed by, instead of the server's designed-slot
-- NUMBER, which gets reused for a new, unrelated wishlist the moment an old
-- one occupying it is deleted (confirmed live: a deleted wishlist's locked-
-- Echo design bled into a brand-new, differently-named wishlist that
-- happened to land on the same now-freed slot number).
function A.WishlistKey(echoes)
    return WishlistIdentity(echoes)
end

-- Read-only: whether the retained locked-target designs of one rolled-content
-- key differ (WishlistRoles.DesignAmbiguous). The editor asks before it fills
-- a plan without its own design from the content-key bucket.
function A.WishlistDesignAmbiguous(key)
    local state = Store and Store.State and Store.State() or nil
    return WishlistRoles.DesignAmbiguous(state, key) == true
end

function A.WishlistEvidenceState(candidate, expectedKey)
    return ClassifyWishlistEvidence(candidate, expectedKey)
end

-- A designed 80-85-copy mirror and the verified active loadout carry the exact
-- total, but their inline lock flags may be absent or unusably all-false.
-- Resolve that exact identity before association as well as on later reads.
-- Prove exact spell/stack identity, then
-- subtract the independent authoritative LockedOwned counts from the active
-- totals. The result is a new projection; neither mirror nor SavedVariables
-- is rewritten.
local function ExactActiveWishlistRoles(slots, loadoutSlot, candidate)
    loadoutSlot = tonumber(loadoutSlot)
    if type(slots) ~= "table" or not loadoutSlot
        or tonumber(slots.activeSlot) ~= loadoutSlot
        or type(candidate) ~= "table"
        or not WishlistRequiresLockEvidence(candidate) then
        return nil, "no verified active loadout for locked-Echo evidence"
    end

    local active = slots.bySlot and slots.bySlot[loadoutSlot]
    if type(active) ~= "table" or active.verified ~= true
        or active.verifiedFieldPresent ~= true
        or active.suspectParse == true
        or active.roleSourceValid == false
        or type(active.echoes) ~= "table" or #active.echoes < 1 then
        return nil, "active loadout is not verified; locked-Echo evidence is pending"
    end
    local candidateKey = type(candidate.key) == "string" and candidate.key
        or WishlistIdentity(candidate.echoes)
    local activeKey = WishlistIdentity(active.echoes)
    if not candidateKey or not activeKey or candidateKey ~= activeKey then
        return nil, "wishlist does not exactly match the verified active loadout; locked roles remain unknown"
    end

    local catalog = A.Catalog()
    local totalBySpell, qualityBySpell = {}, {}
    local totalCopies = 0
    for index = 1, #active.echoes do
        local echo = active.echoes[index]
        local id = type(echo) == "table" and PositiveInteger(echo.spellId)
        local stacks = type(echo) == "table" and PositiveInteger(echo.stacks)
        local quality = type(echo) == "table"
            and NonNegativeInteger(echo.quality) or nil
        if quality == nil and id and catalog and catalog.rows
            and catalog.rows[id] then
            quality = NonNegativeInteger(catalog.rows[id].quality)
        end
        if not id or not stacks or quality == nil then
            return nil, "active loadout contains malformed Echo evidence"
        end
        totalCopies = totalCopies + stacks
        if qualityBySpell[id] ~= nil and qualityBySpell[id] ~= quality then
            return nil, "active loadout contains conflicting Echo quality evidence"
        end
        qualityBySpell[id] = quality
        totalBySpell[id] = (totalBySpell[id] or 0) + stacks
    end
    if totalCopies > MAX_COMPLETE_WISHLIST_ECHOES then
        return nil, "active loadout exceeds the supported Echo count"
    end

    local owned = A.LockedOwned()
    if type(owned) ~= "table" or owned.synced ~= true
        or type(owned.bySpell) ~= "table" then
        return nil, "waiting for synchronized permanent locked-Echo evidence"
    end
    local represented, lockedCopies = {}, 0
    for spellId, count in pairs(owned.bySpell) do
        local id, copies = PositiveInteger(spellId), PositiveInteger(count)
        if not id or not copies or copies > (totalBySpell[id] or 0) then
            return nil, "permanent locked-Echo counts do not fit the exact active loadout"
        end
        represented[id] = (represented[id] or 0) + copies
        lockedCopies = lockedCopies + copies
    end
    if lockedCopies > MAX_WISHLIST_LOCKED_TARGETS
        or totalCopies - lockedCopies > MAX_WISHLIST_ECHOES then
        return nil, "locked evidence cannot establish at most 79 ordinary and 6 locked copies"
    end

    local ids, ordinary, lockedRows = {}, {}, {}
    for id in pairs(totalBySpell) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local lockedCount = represented[id] or 0
        local ordinaryCount = totalBySpell[id] - lockedCount
        if ordinaryCount > 0 then
            ordinary[#ordinary + 1] = {
                spellId=id,quality=qualityBySpell[id],stacks=ordinaryCount,
                locked=false,sourceRole="ordinary",
                evidenceSource="verified-active-minus-locked",
            }
        end
        if lockedCount > 0 then
            lockedRows[#lockedRows + 1] = {
                spellId=id,quality=qualityBySpell[id],stacks=lockedCount,
                locked=true,sourceRole="locked",
                evidenceSource="authoritative-locked-owned",
            }
        end
    end
    local evidence = Nexus and Nexus.CandidateEvidence
    if not (evidence
        and type(evidence.NormalizeLockedEchoes) == "function") then
        return nil, "locked-Echo evidence validator is unavailable"
    end
    local normalizedLocked, lockedReason = evidence.NormalizeLockedEchoes(
        lockedRows)
    if not normalizedLocked or lockedReason ~= nil then
        return nil, "permanent locked-Echo evidence is malformed"
    end

    local echoes = {}
    for _, row in ipairs(ordinary) do echoes[#echoes + 1] = row end
    for _, row in ipairs(normalizedLocked) do echoes[#echoes + 1] = row end
    return {
        slot=candidate.slot, name=candidate.name, count=#echoes,
        echoes=echoes, key=activeKey, active=candidate.active,
        lockEvidenceVersion=WISHLIST_LOCK_EVIDENCE_VERSION,
        lockEvidenceStatus="authoritative",
        evidenceSource="verified-active",
        activeLoadoutSlot=loadoutSlot,
    }
end

-- Shared read-only boundary for discovery, editor opening, selection, and
-- post-association reads. A derived projection is never trusted just because a
-- previous click or saved record carried its version flag.
local function ResolveWishlistEvidence(candidate, slots, requiredActiveSlot)
    local state, key = ClassifyWishlistEvidence(candidate)
    if state == "invalid-schema" or state == "association-mismatch"
        or state == "identity-unavailable" then
        return candidate, state, key, "wishlist identity or structure is invalid"
    end
    -- Explicit local PLAN roles may resolve a legacy mirror independently of
    -- equipped contents. They never certify owned/granted Echoes.
    if state == "evidence-pending" or WishlistRoles.IsLocal(candidate.evidenceSource) then
        local chosen=WishlistRoles.Stored(candidate)
        if chosen then return chosen,"actionable",key end
        if WishlistRoles.IsLocal(candidate.evidenceSource) then
            return candidate,"evidence-pending",key,
                "Choose locked targets in the Wishlist Editor; the saved role choice is unavailable"
        end
    end
    local needsActive = state == "evidence-pending"
        or candidate.evidenceSource == "verified-active"
    if not needsActive then return candidate, state, key end

    local passive = {
        slot=candidate.slot, name=candidate.name, count=candidate.count,
        echoes=candidate.echoes, key=key, active=candidate.active,
        stored=candidate.stored, lockEvidenceStatus="unavailable",
    }
    slots = slots or A.Slots()
    if requiredActiveSlot ~= nil and (not slots
        or tonumber(slots.activeSlot) ~= tonumber(requiredActiveSlot)) then
        passive.lockEvidenceReason = "associated loadout is not active; locked roles remain unknown"
        return passive, "evidence-pending", key, passive.lockEvidenceReason
    end
    local resolved, reason = ExactActiveWishlistRoles(slots,
        slots and slots.activeSlot, passive)
    if resolved then return resolved, "actionable", key end
    passive.lockEvidenceReason = reason
        or "waiting for authoritative locked-Echo evidence"
    return passive, "evidence-pending", key, passive.lockEvidenceReason
end

-- Used by the real editor before loading a possibly delayed candidate. It is
-- read-only: no association, source mirror, or current ownership is modified.
function A.ResolveWishlistEvidence(candidate)
    return ResolveWishlistEvidence(candidate)
end

local function ReadLiveWishlistCandidates(slots)
    slots = slots or A.Slots()
    if not slots then return {} end
    local maxSlots = slots.maxSlots or 5
    local out = {}
    local cat, catalogRead
    for slotId, row in pairs(slots.bySlot or {}) do
        local isDesigned = (row.verified == false)
            or (type(row.slot) == "number" and row.slot > maxSlots)
        if isDesigned and type(row.echoes) == "table" and #row.echoes > 0 then
            if not catalogRead then
                cat, catalogRead = A.Catalog(), true
            end
            local echoes = {}
            for i = 1, #row.echoes do
                local e = row.echoes[i]
                -- e.locked here is the same real, server-reported per-echo
                -- flag A.Slots() parses off GetServerBuildSlots() -- NOT
                -- inferred from position. Previously dropped on the floor,
                -- which meant a wishlist's intended locked picks were only
                -- ever recognized if this exact candidate had just been
                -- decoded from a pasted string (Import button); reading it
                -- back later (reopening, or importing via the game's own
                -- native UI) lost the signal entirely.
                --
                -- A.Slots() never carries a real .quality for a designed
                -- build (it's nominal -- see EchoesToWishlist's comment
                -- above), so this must look it up from the catalog itself.
                -- Previously defaulted straight to the literal 0 -- since 0
                -- is truthy in Lua, LoadPendingEchoes' own
                -- "tonumber(e.quality) or catalog fallback" never triggered,
                -- so every Echo in a reopened server wishlist displayed as
                -- quality 0/Common in the editor regardless of its real
                -- quality.
                local id = tonumber(e.spellId)
                local catQuality = id and cat and cat.rows and cat.rows[id]
                    and tonumber(cat.rows[id].quality)
                echoes[#echoes + 1] = {
                    spellId = id,
                    quality = catQuality or 0,
                    stacks = math.max(1, tonumber(e.stacks) or 1),
                    locked = LockState(e.locked),
                }
            end
            local normalized, hasLockEvidence = NormalizeWishlistEchoes(
                echoes, nil, true)
            -- An explicit all-false 80-85 mirror proves a stable server
            -- identity, but also proves that it cannot be an actionable
            -- ordinary Wishlist. Keep that identity passively visible by
            -- deliberately discarding inline authority for discovery only.
            -- Preserve that passive marker through selection. Role evidence
            -- comes from the shared exact-active resolver or an explicit
            -- content-matched user plan, never from list position alone.
            if not normalized and AllWishlistLocksExplicitFalse(echoes) then
                normalized, hasLockEvidence = NormalizeWishlistEchoes(
                    echoes, nil, false)
            end
            if normalized then
                local candidate = {
                    slot = tonumber(slotId) or tonumber(row.slot),
                    name = tostring(row.name or ""), count = #normalized,
                    echoes = normalized, key = WishlistIdentity(normalized),
                    active = false,
                    lockEvidenceVersion=hasLockEvidence
                        and WISHLIST_LOCK_EVIDENCE_VERSION or nil,
                }
                if WishlistRequiresLockEvidence(candidate) then
                    candidate.lockEvidenceStatus = "unavailable"
                end
                candidate = ResolveWishlistEvidence(candidate, slots)
                out[#out + 1] = candidate
            end
        end
    end
    table.sort(out, function(a, b) return (tonumber(a.slot) or 0) < (tonumber(b.slot) or 0) end)
    AssignmentCount("candidate_rows", #out)
    return out
end

local function LiveWishlistCandidates(slots)
    AssignmentCount("candidate_builds", 1)
    local candidates = AssignmentMeasure("assignment.candidates", ReadLiveWishlistCandidates, slots)
    return candidates
end

-- One assignment read builds the candidate list at most once. AssignedWishlist
-- makes a context for the slot projection it read and passes it down; the
-- list is built on first use and shared by every step of that read that was
-- given the same projection. It lives only in that read's locals, so nothing
-- survives the read (early return or error included), and a step given any
-- other projection, or none, builds its own as before.
local function CandidateContext(slots)
    return {slots = slots}
end

local function ContextCandidates(context, slots)
    if context and slots ~= nil and context.slots == slots then
        local list = context.candidates
        if list == nil then
            list = LiveWishlistCandidates(slots)
            context.candidates = list
        end
        return list
    end
    local list = LiveWishlistCandidates(slots)
    return list
end

-- Discovery retains the complete live + saved merge. Its immutable live list
-- belongs to this exact read/projection; stamps/replacements are made only in a
-- detached result. No previous prepare, character, or missing read is cached.
local function ReadWishlistCandidates(slots, context)
    local live = ContextCandidates(context, slots)
    local out = WishlistRoles.CopyDesign(live)

    -- Slot mirrors are eventually consistent. When the complete designed list
    -- is absent or partial, also expose immutable identities the user already
    -- associated; never infer an unrelated candidate from a recycled slot.
    local state = Store and Store.State and Store.State()
    if not state then return out end
    local seen,seenAssignments = {},{}
    for _, candidate in ipairs(out) do
        if candidate.key then seen[candidate.key] = true end
    end
    local maxLoadout = tonumber(slots and slots.maxSlots) or 5
    local associationIndex, associationUsable
    local function Stamp(candidate)
        if not candidate or associationIndex == nil then return candidate end
        candidate.associationIndex = associationIndex
        candidate.associationUsable = associationUsable
        return candidate
    end
    local function Add(saved)
        local candidate = CandidateFromStoredRecord(saved)
        if candidate and candidate.designTargets~=nil and candidate.assignmentId then
            if seenAssignments[candidate.assignmentId] then return end
            seenAssignments[candidate.assignmentId]=true
            -- A missing initial projection is not an empty authoritative list.
            -- Preserve the existing per-design retry: a later native read may
            -- supply the mirror before this synchronous discovery completes.
            local current = slots ~= nil and live or LiveWishlistCandidates(slots)
            candidate=WishlistRoles.ResolveSaved(saved,current)
            candidate=ResolveWishlistEvidence(candidate,slots)
            Stamp(candidate)
            for index,live in ipairs(out) do
                if candidate.slot and live.slot==candidate.slot and live.designTargets==nil then
                    out[index]=candidate;return
                end
            end
            out[#out+1]=candidate;return
        end
        if not candidate then return end
        if seen[candidate.key] then
            -- The same contents are already offered from the live list. The
            -- association still belongs on it: dropping it here is what made
            -- an out-of-range record reach the switch list unlabelled.
            if associationIndex ~= nil then
                for _, existing in ipairs(out) do
                    if existing.key == candidate.key
                        and existing.associationIndex == nil then
                        Stamp(existing)
                        break
                    end
                end
            end
            return
        end
        seen[candidate.key] = true
        candidate = ResolveWishlistEvidence(candidate, slots)
        out[#out + 1] = Stamp(candidate)
    end
    associationIndex, associationUsable = nil, nil
    Add(state.firstRunWishlist)
    for loadoutIndex, saved in pairs(state.loadoutWishlists or {}) do
        local index = tonumber(loadoutIndex)
        associationIndex = index or loadoutIndex
        -- An index outside the configured Saved Build range names no loadout.
        -- The plan is kept and shown; only its use as a target is withheld.
        associationUsable = index ~= nil and index >= 1
            and index == math.floor(index) and index <= maxLoadout
        Add(saved)
    end
    associationIndex, associationUsable = nil, nil
    table.sort(out, function(a, b)
        return (tonumber(a.slot) or 0) < (tonumber(b.slot) or 0)
    end)
    AssignmentCount("discovery_rows", #out)
    return out
end

local function PublicWishlistCandidates()
    AssignmentBranch("discovery")
    local slots = A.Slots()
    return AssignmentMeasure("assignment.discovery", ReadWishlistCandidates,
        slots, CandidateContext(slots))
end
function A.GetWishlistCandidates()
    return AssignmentMeasure("assignment.read", PublicWishlistCandidates)
end
-- Respect an explicitly injected public discovery facade as before. Only the
-- established implementation can consume the private projection/context seam.
WishlistRoles.DiscoveryGetter = A.GetWishlistCandidates

-- Revalidate the actual selected server identity before recording a role
-- choice. Neither a duplicate name nor a recycled numeric slot is proof.
function A.ConfirmWishlistRoles(candidate, echoes, source)
    local state,key=ClassifyWishlistEvidence(candidate)
    if state~="evidence-pending" and state~="actionable" then
        return nil,"Wishlist identity or structure is invalid"
    end
    local signature=WishlistRoles.Content(candidate.echoes)
    local typed=NormalizeWishlistEchoes(echoes,WISHLIST_LOCK_EVIDENCE_VERSION,false)
    if not typed or not signature or WishlistRoles.Content(typed)~=signature then
        return nil,"Role selection must preserve every original Echo ID, quality and copy"
    end
    local slot=tonumber(candidate.slot)
    if not slot or slot<1 or slot~=math.floor(slot) then
        return nil,"The Wishlist has no current server slot; import it as a new plan instead"
    end
    local matched
    for _,live in ipairs(LiveWishlistCandidates(A.Slots())) do
        if tonumber(live.slot)==slot then
            if live.key~=key or WishlistRoles.Content(live.echoes)~=signature
                or (candidate.name~=nil and tostring(live.name or "")~=tostring(candidate.name)) then
                return nil,"This Wishlist changed while the role picker was open; reopen it"
            end
            if live.lockEvidenceVersion==WISHLIST_LOCK_EVIDENCE_VERSION
                and not WishlistRoles.IsLocal(live.evidenceSource)
                and WishlistRoles.RoleKey(live.echoes)~=WishlistRoles.RoleKey(typed) then
                return nil,"This Wishlist now provides different locked roles; reopen its current version"
            end
            matched=live;break
        end
    end
    if not matched then
        return nil,"The selected Wishlist is not currently available; refresh and reopen it"
    end
    local ok,why=WishlistRoles.Remember(typed,source)
    if not ok then return nil,why end
    return WishlistRoles.Projection(matched,typed,source)
end

local function SelectWishlistCandidate(wishlistSlot, candidate)
    wishlistSlot = tonumber(wishlistSlot)
    local localPlan=type(candidate)=="table" and candidate.designTargets~=nil
        and type(candidate.assignmentId)=="string"
    if (not wishlistSlot or wishlistSlot < 1
        or wishlistSlot ~= math.floor(wishlistSlot)) and not localPlan then
        return nil, "invalid wishlist slot"
    end
    local snapshot = candidate ~= nil
        and CandidateSnapshot(candidate, wishlistSlot) or nil
    if candidate ~= nil and not snapshot then
        return nil, "wishlist identity or structure is invalid"
    end
    local slots = A.Slots()
    local function Select(current)
        local resolved, status, _, reason = ResolveWishlistEvidence(current, slots)
        if status == "actionable" then
            if resolved.orBetterIds == nil and resolved.orBetterResolved ~= true then
                local storedOb = WishlistRoles.StoredOrBetter(
                    resolved.echoes, resolved.name, resolved.slot)
                if storedOb ~= nil then
                    local copy = {}
                    for k, v in pairs(resolved) do copy[k] = v end
                    copy.orBetterIds = storedOb
                    copy.orBetterResolved = true
                    resolved = copy
                end
            end
            return resolved
        end
        return nil, reason or "wishlist evidence is pending"
    end
    -- Reconcile the identity first. Do not require an association in order to
    -- resolve the exact evidence needed to create that very association.
    local live = LiveWishlistCandidates(slots)
    if snapshot then
        if snapshot.designTargets~=nil then
            return Select(WishlistRoles.ResolveSaved(snapshot,live))
        end
        -- Equal rolled contents do not identify one Wishlist: two plans can
        -- differ only in local permanent designs. The clicked slot decides
        -- while it exists; changed contents there are refused, never
        -- redirected to another equal-content slot. A key-only match follows
        -- an identity that left its slot only when that match is unique.
        local moved, matches = nil, 0
        for _, current in ipairs(live) do
            if tonumber(current.slot) == wishlistSlot then
                if current.key ~= snapshot.key then
                    return nil, "wishlist changed; refresh and try again"
                end
                -- The clicked row can still be exactly one retained plan of
                -- these contents; the selection then keeps that plan's design.
                local selected, why = Select(current)
                if selected and selected.designTargets == nil then
                    selected.designTargets = WishlistRoles.SelectedDesign(
                        Store and Store.State and Store.State() or nil, snapshot, selected, live)
                end
                return selected, why
            end
            if current.key == snapshot.key then
                moved, matches = current, matches + 1
            end
        end
        if matches > 1 then
            return nil, "wishlist identity is ambiguous; refresh and try again"
        end
        if moved then return Select(moved) end
        -- A missing mirror is not deletion evidence. Derived evidence still
        -- has to pass the current exact-active checks before it can be used.
        return Select(snapshot)
    end
    for _, current in ipairs(live) do
        if tonumber(current.slot) == wishlistSlot then return Select(current) end
    end
    for _, stored in ipairs(A.GetWishlistCandidates()) do
        if tonumber(stored.slot) == wishlistSlot then return Select(stored) end
    end
    return nil, "wishlist data is unavailable; waiting for the server mirror"
end

-- `slots` is optional: a caller that already read the slot projection in the
-- same call passes it, so the server slots are not projected again. `context`
-- is optional: the read's candidate context (see CandidateContext).
local function ResolveAssociation(loadoutSlot, slots, context)
    loadoutSlot = tonumber(loadoutSlot)
    if not loadoutSlot then return nil end
    local state = Store and Store.State and Store.State()
    local links = state and state.loadoutWishlists
    local saved = links and links[loadoutSlot]
    if saved == nil then return nil end

    -- 1.0.5 stored a bare designed-slot number. It is recognized here, against
    -- the current contents; the content identity that stops a recycled server
    -- slot from capturing it is persisted by ReconcileLegacyAssignments, not
    -- here: Store.State() is a detached copy, and a write to it is lost.
    if type(saved) == "number" or type(saved) == "string" then
        local wanted = tonumber(saved)
        local candidates
        if slots ~= nil and context and context.slots == slots
            and A.GetWishlistCandidates == WishlistRoles.DiscoveryGetter then
            candidates = AssignmentMeasure("assignment.discovery",
                ReadWishlistCandidates, slots, context)
        else
            candidates = A.GetWishlistCandidates()
        end
        for _, c in ipairs(candidates) do
            if tonumber(c.slot) == wanted then
                return c
            end
        end
        return nil
    end
    if type(saved) ~= "table" then
        return nil
    end

    local candidates = ContextCandidates(context, slots or A.Slots())
    local wantedKey = saved.key
    if wantedKey and wantedKey ~= "" then
        return WishlistRoles.ResolveSaved(saved,candidates)
    end
    -- No key means an incomplete/old record. The slot fallback is accepted
    -- while the record has no identity; ReconcileLegacyAssignments persists the
    -- identity (a write to this detached copy would be lost).
    local wantedSlot = tonumber(saved.slot)
    if not wantedKey and wantedSlot then
        for _, c in ipairs(candidates) do
            if tonumber(c.slot) == wantedSlot then
                return c
            end
        end
    end
    -- Missing or partial server mirrors are not deletion evidence. Retain the
    -- association and its bounded payload until an explicit user action clears
    -- or replaces it.
    return CandidateFromStoredRecord(saved)
end

-- First-run target: players with no populated/active Saved Build still need a
-- wishlist target so Nexus can guide their very first 1-80 run. This is a
-- temporary account-local association and is replaced naturally once the
-- player has a real Saved Build selected.
local function ResolveFirstRunWishlist(slots, context)
    local state = Store and Store.State and Store.State()
    local saved = state and state.firstRunWishlist
    if type(saved) ~= "table" then return nil end
    return WishlistRoles.ResolveSaved(saved,ContextCandidates(context,slots or A.Slots()))
end

function A.GetFirstRunWishlist()
    local candidate, status = ResolveWishlistEvidence(ResolveFirstRunWishlist())
    if status ~= "actionable" then return nil end
    return candidate
end

function WishlistRoles.StampAssignment(state, record)
    state.wishlistAssignmentSerial=(tonumber(state.wishlistAssignmentSerial) or 0)+1
    record.assignmentId="assigned:"..tostring(state.wishlistAssignmentSerial)
end

function WishlistRoles.FirstRunHandoff(state)
    local first = state.firstRunWishlist
    local handoff = type(state.loadoutWishlists) == "table" and state.loadoutWishlists[1]
    return type(first) == "table" and type(handoff) == "table"
        and type(first.assignmentId) == "string" and first.assignmentId ~= ""
        and handoff.assignmentId == first.assignmentId
end

-- A stored assignment as an editor binds it: its assignment identity; for
-- records saved before identities, its server slot (which ResolveAssociation's
-- read-time upgrade of the oldest shapes keeps), else its content key. "none"
-- when nothing is assigned.
function WishlistRoles.AssignmentToken(saved)
    if saved == nil or saved == false then return "none" end
    if type(saved) == "table" and saved.assignmentId ~= nil then
        return "id:" .. tostring(saved.assignmentId)
    end
    local slot
    if type(saved) == "table" then slot = tonumber(saved.slot) else slot = tonumber(saved) end
    if slot then return "slot:" .. tostring(slot) end
    if type(saved) == "table" and type(saved.key) == "string" and saved.key ~= "" then
        return "key:" .. saved.key
    end
    return "invalid"
end

-- The first-run plan as an editor binds it; false is an explicit Unassign.
function WishlistRoles.FirstRunToken(first)
    if first == false then return "unassigned" end
    return WishlistRoles.AssignmentToken(first)
end

-- Assignment action tokens: one opaque token per assignment destination (a
-- numbered Saved Build index, or "first" for the first-run plan), separate
-- from plan identity and contents. Every write to a destination replaces its
-- token: each explicit Assign, Unassign (also of an empty destination),
-- Restore and Forget, a re-pick of the same plan, the automatic promotion,
-- and an editor's own save. An editor binds a snapshot when it opens; its
-- save writes a destination only while that destination's token is still the
-- bound one, and adopts only the tokens that save installed. Session memory
-- only: an editor does not survive a reload, so nothing is persisted and no
-- token comes back from retained data. Bound to the owner and database
-- identity; a change of either starts a new epoch with fresh tokens.
local assignmentActions = {epoch = 0, serial = 0, tokens = {}}

local function AssignmentActions()
    local actions = assignmentActions
    local owner = Store and type(Store.CurrentOwnerKey) == "function"
        and Store.CurrentOwnerKey() or nil
    if actions.epoch == 0 or actions.owner ~= owner or actions.db ~= NexusDB then
        actions.epoch = actions.epoch + 1
        actions.owner, actions.db = owner, NexusDB
        actions.tokens = {}
    end
    return actions
end

local function ActionDestination(destination)
    if destination == "first" then return "first" end
    return tonumber(destination)
end

function WishlistRoles.ActionToken(destination)
    local actions = AssignmentActions()
    local key = ActionDestination(destination)
    if key == nil then return nil end
    return actions.tokens[key] or ("e" .. actions.epoch .. ":0")
end

-- Whether a bound snapshot still holds this destination's current token.
function WishlistRoles.ActionUnchanged(bound, destination)
    local key = ActionDestination(destination)
    if type(bound) ~= "table" or key == nil then return false end
    local token = type(bound.tokens) == "table" and bound.tokens[key]
        or ("e" .. tostring(bound.epoch) .. ":0")
    return token == WishlistRoles.ActionToken(destination)
end

-- Inside a write: may it write `destination`? Without a bound snapshot (an
-- explicit action) yes; for an editor save only while the token is unchanged.
function WishlistRoles.MayWrite(bound, destination)
    return bound == nil or WishlistRoles.ActionUnchanged(bound, destination)
end

-- Inside a write that wrote `destination`: replace its token and record the
-- new one in `installed` (the result an editor's save returns).
function WishlistRoles.Wrote(installed, destination)
    local key = ActionDestination(destination)
    if key == nil then return nil end
    local actions = AssignmentActions()
    actions.serial = actions.serial + 1
    local token = "e" .. actions.epoch .. ":" .. actions.serial
    actions.tokens[key] = token
    if installed then installed[key] = token end
    return token
end

-- A bounded copy of every destination's current token, for an editor to bind.
function A.AssignmentActionSnapshot()
    local actions = AssignmentActions()
    local tokens = {}
    for key, token in pairs(actions.tokens) do tokens[key] = token end
    return {epoch = actions.epoch, tokens = tokens}
end

function A.AssignmentActionToken(destination)
    return WishlistRoles.ActionToken(destination)
end

function A.AssignmentActionUnchanged(bound, destination)
    return WishlistRoles.ActionUnchanged(bound, destination)
end

function WishlistRoles.ReplaceFirstRun(state, record)
    -- Prove ownership before stamping the replacement. An explicit picker
    -- change must keep its existing bootstrap handoff on the same target.
    local handoff = WishlistRoles.FirstRunHandoff(state)
    WishlistRoles.StampAssignment(state,record)
    state.firstRunWishlist = record
    WishlistRoles.Wrote(nil, "first")
    if handoff then
        state.loadoutWishlists[1] = WishlistRoles.CopyDesign(record)
        WishlistRoles.Wrote(nil, 1)
    end
end

function A.SetFirstRunWishlist(wishlistSlot, candidate)
    wishlistSlot = tonumber(wishlistSlot)
    local selected, why = SelectWishlistCandidate(wishlistSlot, candidate)
    if not selected then return false, why end
    local record = StoredWishlistRecord(selected)
    if not record then return false, "invalid wishlist" end
    if not UpdateStoreState(function(state)
        WishlistRoles.ReplaceFirstRun(state,record)
    end) then return false, "store unavailable" end
    MarkWishlistProjectionDirty()
    A.TomeObservationAssignment("first",0,wishlistSlot)
    return true
end

function A.SetFirstRunWishlistIdentity(name, echoes)
    local record = StoredWishlistRecord({name=name, echoes=echoes})
    if not record then return false end
    if not UpdateStoreState(function(state)
        WishlistRoles.ReplaceFirstRun(state,record)
        WishlistRoles.SyncOrBetterInState(state, record.key, record.name, PositiveInteger(record.slot), record.orBetterIds, false)
    end) then return false end
    MarkWishlistProjectionDirty()
    return true
end

function A.ClearFirstRunWishlist()
    if not UpdateStoreState(function(state)
        -- Only the bootstrap's stamped slot-1 mirror belongs to this action.
        -- Equal names or contents cannot identify an unrelated assignment.
        if WishlistRoles.FirstRunHandoff(state) then
            state.loadoutWishlists[1] = nil
            WishlistRoles.Wrote(nil, 1)
        end
        -- False records an explicit first-run Unassign. Nil still means that
        -- an older assignment may be waiting for its active-loadout identity.
        state.firstRunWishlist = false
        WishlistRoles.Wrote(nil, "first")
    end) then return false end
    MarkWishlistProjectionDirty()
    return true
end

local function IsPopulatedLoadout(loadoutSlot, slots)
    loadoutSlot = tonumber(loadoutSlot)
    slots = slots or A.Slots()
    local row = slots and slots.bySlot and loadoutSlot and slots.bySlot[loadoutSlot]
    return row and type(row.echoes) == "table" and #row.echoes > 0 and true or false
end

-- True only when the server reports this numbered Saved Build with a valid,
-- empty Echo list. A missing row or a malformed list is not known to be empty.
local function IsKnownEmptyLoadout(loadoutSlot, slots)
    local row = slots and slots.bySlot and slots.bySlot[loadoutSlot]
    return type(row) == "table" and type(row.echoes) == "table"
        and row.roleSourceValid == true and #row.echoes == 0
end

-- Whether a numbered Saved Build holds Echoes now (a locked-only build does).
-- Read-only; the editor asks it before it uploads for that destination.
function A.IsLoadoutPopulated(loadoutSlot)
    return IsPopulatedLoadout(loadoutSlot)
end

-- The Saved Build Nexus targets is kept apart from the native active slot.
-- The native active slot can be a Wishlist, numbered above the declared Saved
-- Build range. Switching the native Wishlist chooses no other Saved Build, so
-- while a Wishlist is natively active Nexus keeps the Saved Build it last read
-- as the native active slot. Session memory only, never saved, so a reload
-- starts with none. It is set only by reading a populated Saved Build as the
-- native active slot; reading slot 0 or an empty or missing Saved Build as
-- active drops it, and so does a kept Saved Build that is no longer populated
-- or no longer declared. An unreadable active slot changes nothing.
-- A.Slots().activeSlot stays the native fact. (Fields of WishlistRoles: this
-- file is near the main chunk's local-variable limit.)
WishlistRoles.keptSavedBuild = nil

function WishlistRoles.ObserveSavedBuild(slots)
    if type(slots) ~= "table" or slots.activeKnown == false then return end
    local active = tonumber(slots.activeSlot) or 0
    if active > (tonumber(slots.maxSlots) or 5) then return end
    WishlistRoles.keptSavedBuild = active >= 1 and IsPopulatedLoadout(active, slots)
        and active or nil
end

-- The Saved Build slot Nexus targets for `slots`, and whether it is the kept
-- one: the native active slot when it is in 1..maxSlots; while a Wishlist above
-- that range is natively active, the kept Saved Build if it is still populated
-- and declared; otherwise nil (slot 0, unknown, or nothing kept).
function WishlistRoles.SelectedSavedBuild(slots)
    if type(slots) ~= "table" or slots.activeKnown == false then return nil, false end
    local active = tonumber(slots.activeSlot) or 0
    local maxSlots = tonumber(slots.maxSlots) or 5
    if active >= 1 and active <= maxSlots then return active, false end
    if active <= maxSlots or active >= math.huge then return nil, false end
    local kept = WishlistRoles.keptSavedBuild
    if kept and kept <= maxSlots and IsPopulatedLoadout(kept, slots) then
        return kept, true
    end
    WishlistRoles.keptSavedBuild = nil
    return nil, false
end

function A.SelectedSavedBuild(slots)
    return WishlistRoles.SelectedSavedBuild(slots or A.Slots())
end

-- Read-only association diagnosis for presentation code. Unlike
-- ResolveAssociation, this never migrates, renames, reindexes, or otherwise
-- rewrites SavedVariables; it admits only an exact stable identity or the
-- bounded immutable fallback already stored for that identity.
local function ReadLoadoutWishlistState(loadoutSlot)
    loadoutSlot = tonumber(loadoutSlot)
    if not loadoutSlot then return nil, "identity-unavailable", nil end
    local slots = A.Slots()
    -- The fourth value of every answer below: the declared Saved Build range
    -- of this same slots read (GetServerMaxSlots, a whole number of at least
    -- 1; else five).
    local maxSlots = PositiveInteger(slots and slots.maxSlots) or 5
    if not IsPopulatedLoadout(loadoutSlot, slots) then
        return nil, "identity-unavailable", nil, maxSlots
    end
    local state = Store and Store.State and Store.State()
    local links = state and state.loadoutWishlists
    local saved = links and links[loadoutSlot]
    if saved == nil then return nil, "identity-unavailable", nil, maxSlots end
    if type(saved) ~= "table" then return nil, "invalid-schema", nil, maxSlots end
    if saved.key ~= nil and type(saved.key) ~= "string" then
        return nil, "invalid-schema", nil, maxSlots
    end

    local expectedKey = saved.key
    local candidate=WishlistRoles.ResolveSaved(saved,LiveWishlistCandidates(slots))
    if not candidate then
        return nil, expectedKey and expectedKey ~= ""
            and "invalid-schema" or "association-mismatch", expectedKey, maxSlots
    end

    candidate = ResolveWishlistEvidence(candidate, slots, loadoutSlot)
    local evidenceState, key = ClassifyWishlistEvidence(candidate,
        expectedKey ~= "" and expectedKey or nil)
    if expectedKey == nil or expectedKey == "" then
        evidenceState = "association-mismatch"
    end
    return candidate, evidenceState, key, maxSlots
end

-- Observations are kept for the declared Saved Build range only (the same
-- bound every loadout writer uses), never for a slot outside it.
local function RememberLoadoutWishlistState(loadoutSlot, key, evidenceState, maxSlots)
    loadoutSlot = tonumber(loadoutSlot)
    if not loadoutSlot or loadoutSlot < 1 or loadoutSlot > (maxSlots or 5)
        or type(key) ~= "string" or key == "" then
        if loadoutSlot then wishlistEvidenceObservations[loadoutSlot] = nil end
        return
    end
    local previous = wishlistEvidenceObservations[loadoutSlot]
    if not previous or previous.key ~= key then
        wishlistEvidenceObservations[loadoutSlot] = {
            key=key,state=evidenceState,
        }
        return
    end
    -- Preserve the pending edge until the semantic notification path observes
    -- it. A UI read that happens just before Poll must not consume the edge.
    if previous.state == "evidence-pending"
        and evidenceState == "actionable" then return end
    previous.state = evidenceState
end

function A.GetLoadoutWishlistState(loadoutSlot)
    local candidate, evidenceState, key, maxSlots =
        ReadLoadoutWishlistState(loadoutSlot)
    RememberLoadoutWishlistState(loadoutSlot, key, evidenceState, maxSlots)
    return candidate, evidenceState, key
end

-- Runs only after a semantic slot/active/locked-evidence change and only when
-- a presentation reader previously observed an association. The table is bounded by the declared
-- loadout slots; ordinary 0.2-second Poll calls do no Wishlist traversal.
local function RefreshWishlistEvidenceTransitions()
    if next(wishlistEvidenceObservations) == nil then return false end
    local liveStates = {}
    for _, candidate in ipairs(LiveWishlistCandidates()) do
        local evidenceState, key = ClassifyWishlistEvidence(candidate)
        if key then
            if liveStates[key] == nil then
                liveStates[key] = evidenceState
            elseif liveStates[key] ~= evidenceState then
                liveStates[key] = "ambiguous"
            end
        end
    end

    local transitioned = false
    for _, observed in pairs(wishlistEvidenceObservations) do
        local evidenceState = liveStates[observed.key]
        if evidenceState then
            if observed.state == "evidence-pending"
                and evidenceState == "actionable" then
                transitioned = true
            end
            observed.state = evidenceState
        end
    end
    if transitioned then MarkWishlistPresentationDirty() end
    return transitioned
end

function A.GetLoadoutWishlist(loadoutSlot)
    -- An association on an empty numbered slot is stale metadata, not a usable
    -- build. Never expose it to the panel/UI as though the player can swap to it.
    local slots = A.Slots()
    if not IsPopulatedLoadout(loadoutSlot, slots) then return nil end
    local candidate = ResolveAssociation(loadoutSlot)
    local resolved, status = ResolveWishlistEvidence(candidate, slots, loadoutSlot)
    if status ~= "actionable" then return nil end
    return resolved
end

-- What the Saved Build holds now, as an open editor binds it.
function A.LoadoutAssignmentToken(loadoutSlot)
    local state = Store and Store.State and Store.State()
    local links = type(state) == "table" and state.loadoutWishlists or nil
    return WishlistRoles.AssignmentToken(type(links) == "table"
        and links[tonumber(loadoutSlot)] or nil)
end

-- What the first-run plan is now, as an open editor binds it.
function A.FirstRunToken()
    local state = Store and Store.State and Store.State()
    local first = nil
    if type(state) == "table" then first = state.firstRunWishlist end
    return WishlistRoles.FirstRunToken(first)
end

function A.GetLoadoutWishlistSlot(loadoutSlot)
    local c = A.GetLoadoutWishlist(loadoutSlot)
    return c and tonumber(c.slot) or nil
end

function A.SetLoadoutWishlistIdentity(loadoutSlot, name, echoes, designTargets, bound)
    loadoutSlot = tonumber(loadoutSlot)
    local slots = A.Slots()
    if not slots or not loadoutSlot or loadoutSlot < 1
        or loadoutSlot > (tonumber(slots.maxSlots) or 5) then
        return false, "invalid loadout"
    end
    if not IsPopulatedLoadout(loadoutSlot, slots) then
        return false, "that loadout slot is empty or unavailable"
    end
    local record = StoredWishlistRecord({name=name, echoes=echoes,designTargets=designTargets})
    if not record then return false, "invalid wishlist" end
    -- `bound`: an editor's snapshot (WishlistRoles.MayWrite); each written
    -- destination is checked on its own and its new token returned.
    local installed, changed = {}, false
    if not UpdateStoreState(function(state)
        if not WishlistRoles.MayWrite(bound, loadoutSlot) then changed = true; return end
        WishlistRoles.StampAssignment(state,record)
        state.loadoutWishlists = state.loadoutWishlists or {}
        state.loadoutWishlists[loadoutSlot] = record
        WishlistRoles.SyncOrBetterInState(state, record.key, record.name, PositiveInteger(record.slot), record.orBetterIds, false)
        WishlistRoles.Wrote(installed, loadoutSlot)
        if WishlistRoles.MayWrite(bound, "first") then
            state.firstRunWishlist = nil
            WishlistRoles.Wrote(installed, "first")
        end
    end) then return false, "store unavailable" end
    if changed then return false, "assignment_changed" end
    MarkWishlistProjectionDirty()
    return true, nil, record.assignmentId, record.key, installed
end

-- Bootstrap for a genuinely brand-new character: no Saved Build exists yet
-- at all (every loadout slot empty), so there's no active/populated loadout
-- to associate the first wishlist with via SetLoadoutWishlistIdentity above
-- (which requires the target slot to already have echoes in it -- that
-- guard is right for its normal callers, just wrong for this one case).
--
-- Writes to BOTH places, deliberately:
--   - state.loadoutWishlists[1] -- a first Saved Build is always created in
--     slot 1, so this makes ResolveAssociation(1) find it the INSTANT the
--     player's activeSlot becomes 1, with no extra hand-off step. (The old
--     firstRunWishlist-only path never actually got promoted into a real
--     loadout association anywhere in this codebase -- "replaced naturally"
--     was the intent, but nothing implemented the replacement, so a player
--     who set one up would see "no wishlist association" again the moment
--     they got their first real Saved Build.)
--   - state.firstRunWishlist -- still needed for BEFORE that point: while
--     activeSlot is 0 (no Saved Build activated in-game yet at all, still
--     leveling 1-79), A.Wishlist() reads ONLY this, via
--     ResolveFirstRunWishlist -- ResolveAssociation is never even reached
--     yet since there's no active slot to resolve.
function A.SetFirstLoadoutWishlistIdentity(name, echoes, designTargets, bound)
    local record = StoredWishlistRecord({name=name, echoes=echoes,designTargets=designTargets})
    if not record then return false, "invalid wishlist" end
    local mirrored = StoredWishlistRecord(record)
    local installed, changed = {}, false
    if not UpdateStoreState(function(state)
        -- `bound`: an editor's snapshot. The first-run plan and the slot-1
        -- handoff are separate destinations, each checked on its own.
        if not WishlistRoles.MayWrite(bound, "first") then changed = true; return end
        -- Slot 1 receives the handoff only when it holds no assignment or
        -- holds the proven handoff of the current first-run plan
        -- (WishlistRoles.FirstRunHandoff). Another assignment there is never
        -- replaced; the first-run plan alone is then updated.
        local handoff = WishlistRoles.FirstRunHandoff(state)
        local current = type(state.loadoutWishlists) == "table" and state.loadoutWishlists[1] or nil
        WishlistRoles.StampAssignment(state,record)
        mirrored.assignmentId=record.assignmentId
        state.loadoutWishlists = state.loadoutWishlists or {}
        if (current == nil or handoff) and WishlistRoles.MayWrite(bound, 1) then
            state.loadoutWishlists[1] = record
            WishlistRoles.Wrote(installed, 1)
        end
        state.firstRunWishlist = mirrored
        WishlistRoles.SyncOrBetterInState(state, record.key, record.name, PositiveInteger(record.slot), record.orBetterIds, false)
        WishlistRoles.Wrote(installed, "first")
    end) then return false, "store unavailable" end
    if changed then return false, "assignment_changed" end
    MarkWishlistProjectionDirty()
    -- The identity this save stamped and the tokens it installed, for an
    -- editor that holds this plan.
    return true, nil, mirrored.assignmentId, mirrored.key, installed
end

function A.SetLoadoutWishlist(loadoutSlot, wishlistSlot, candidate)
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    loadoutSlot, wishlistSlot = tonumber(loadoutSlot), tonumber(wishlistSlot)
    local slots = A.Slots()
    if not slots or not loadoutSlot or loadoutSlot < 1
        or loadoutSlot > (tonumber(slots.maxSlots) or 5) then
        return false, "invalid loadout"
    end
    -- The server's populated echo list is the reliable proof that this is a
    -- real saved loadout. Optional verification fields are missing on some
    -- Ebonhold responses and previously made valid rows impossible to assign.
    if not IsPopulatedLoadout(loadoutSlot, slots) then
        return false, "that loadout slot is empty or unavailable"
    end
    local selected, why = SelectWishlistCandidate(wishlistSlot, candidate)
    if not selected then return false, why end
    local record = StoredWishlistRecord(selected)
    if not record then return false, "invalid wishlist" end
    if not UpdateStoreState(function(state)
        WishlistRoles.StampAssignment(state,record)
        state.loadoutWishlists = state.loadoutWishlists or {}
        state.loadoutWishlists[loadoutSlot] = record
        WishlistRoles.Wrote(nil, loadoutSlot)
        state.firstRunWishlist = nil
        WishlistRoles.Wrote(nil, "first")
    end) then return false, "store unavailable" end
    MarkWishlistProjectionDirty()
    A.TomeObservationAssignment("loadout",loadoutSlot,wishlistSlot)
    return true
end


function A.UpdateWishlistAssociationAfterSave(loadoutSlot, wishlistSlot, name, echoes, designTargets, binding)
    loadoutSlot, wishlistSlot = PositiveInteger(loadoutSlot), PositiveInteger(wishlistSlot)
    -- Slot 0 is the first-run context, never a numbered loadout association.
    -- Refuse invalid identifiers before clearing its durable assignment.
    if not loadoutSlot or not wishlistSlot then return false, "invalid slot" end
    -- The SAME loadout range its two sibling writers require. Without it this
    -- was the one path that could persist an association under a Wishlist
    -- mirror number (the designed range sits ABOVE maxSlots), and a stored map
    -- key is then read back as though it named a playable Saved Build.
    -- The range is the configured one: a higher supported slot stays valid.
    local slots = A.Slots()
    if not slots or loadoutSlot > (tonumber(slots.maxSlots) or 5) then
        return false, "invalid loadout"
    end
    -- Its two sibling writers refuse an empty Saved Build as well. An
    -- association stored under one is unusable (GetLoadoutWishlist hides it)
    -- yet this write also clears the first-run plan. The editor checks
    -- before it uploads; this is the check at the moment of the write.
    if not IsPopulatedLoadout(loadoutSlot, slots) then
        return false, "that loadout slot is empty or unavailable"
    end
    local record = StoredWishlistRecord({
        slot=wishlistSlot, name=name, echoes=echoes,designTargets=designTargets,
    })
    if not record then return false end
    local installed, changed = {}, false
    if not UpdateStoreState(function(state)
        -- `binding` is an open editor's: its action snapshot (`actions`) and,
        -- as additional safeguards, what this Saved Build held (`assignment`)
        -- and the first-run plan (`firstRun`) when it opened. Any Assign,
        -- Unassign or Restore of this Saved Build since then -- also of the
        -- same plan -- is kept; so is a first-run plan chosen since then.
        local current = type(state.loadoutWishlists) == "table"
            and state.loadoutWishlists[loadoutSlot] or nil
        local bound = nil
        if type(binding) == "table" then bound = binding.actions or false end
        if type(binding) == "table" and (not WishlistRoles.MayWrite(bound, loadoutSlot)
            or WishlistRoles.AssignmentToken(current) ~= binding.assignment) then
            changed = true
            return
        end
        WishlistRoles.StampAssignment(state,record)
        state.loadoutWishlists = state.loadoutWishlists or {}
        state.loadoutWishlists[loadoutSlot] = record
        WishlistRoles.SyncOrBetterInState(state, record.key, record.name, PositiveInteger(record.slot), record.orBetterIds, false)
        WishlistRoles.Wrote(installed, loadoutSlot)
        if type(binding) ~= "table" or (WishlistRoles.MayWrite(bound, "first")
            and WishlistRoles.FirstRunToken(state.firstRunWishlist) == binding.firstRun) then
            state.firstRunWishlist = nil
            WishlistRoles.Wrote(installed, "first")
        end
    end) then return false end
    if changed then return false, "assignment_changed" end
    MarkWishlistProjectionDirty()
    -- The identity this save stamped and the tokens it installed, for the
    -- editor that holds this plan.
    return true, nil, record.assignmentId, record.key, installed
end

-- How many removals stay recoverable at once. A later removal must never
-- discard an earlier one the player can still see offered as an undo.
local REMOVAL_HISTORY = 5

-- The removal list, newest first, migrating the single-record shape that
-- earlier bytes wrote. Returns the live array so a writer can edit it.
-- The list, migrating the single-record shape that earlier bytes wrote.
--
-- Adoption happens ONLY when there is no list yet, which is the whole of the
-- upgrade path. A record written into the single field BESIDE an existing
-- list -- which needs an older build to write after a newer one created the
-- list -- stays where it is and is not offered. Adopting it here was tried
-- and withdrawn: this function runs inside the write, while the caller chose
-- from a list read before it, so inserting an entry shifted every position
-- the caller had selected by and restored a different plan than the one the
-- player picked. Not offering a record is a limitation; restoring the wrong
-- plan is a defect, and the limitation is the safer of the two.
local function RemovalList(state)
    if type(state) ~= "table" then return {} end
    if type(state.forgottenWishlists) ~= "table" then
        state.forgottenWishlists = {}
        local single = state.forgottenWishlist
        if type(single) == "table" and type(single.record) == "table" then
            state.forgottenWishlists[1] = single
        end
    end
    return state.forgottenWishlists
end

-- Put one removed record at the front of the list and drop the oldest beyond
-- the cap. The dropped one is genuinely gone, which is why the cap is not 1.
local function RememberRemoval(state, entry)
    local list = RemovalList(state)
    table.insert(list, 1, entry)
    -- Unassign and a confirmed removal share one bounded budget, but they are
    -- not worth the same: the player was told a confirmed removal could be
    -- undone. When the list is full the oldest UNASSIGN is dropped first, and
    -- a confirmed removal only when there is nothing else left to drop.
    while #list > REMOVAL_HISTORY do
        local dropped
        for position = #list, 2, -1 do
            local entry = list[position]
            -- Saved data this build did not write can hold anything; reading
            -- a field off it must refuse, not raise, inside a store write.
            if type(entry) == "table" and entry.source == "unassign" then
                dropped = position
                break
            end
        end
        table.remove(list, dropped or #list)
    end
    -- The old single field is kept in step so bytes written here stay
    -- readable by a build that only knows the earlier shape.
    state.forgottenWishlist = list[1]
end

-- Unassign. The label and tooltip promise the Wishlist is kept, which holds
-- for a plan that mirrors a server Wishlist because the server copy stays.
-- A local-only plan has no other copy, so the removed record is retained in
-- the SAME write as a recoverable entry, and the control can no longer be the
-- last thing that touched a plan the player still wants.
function A.ClearLoadoutWishlist(loadoutSlot)
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    loadoutSlot = tonumber(loadoutSlot)
    if not loadoutSlot then return false end
    if not UpdateStoreState(function(state)
        state.loadoutWishlists = state.loadoutWishlists or {}
        local removed = state.loadoutWishlists[loadoutSlot]
        state.loadoutWishlists[loadoutSlot] = nil
        WishlistRoles.Wrote(nil, loadoutSlot)
        if type(removed) == "table" then
            RememberRemoval(state,
                {record = removed, loadoutSlot = loadoutSlot, source = "unassign"})
        end
    end) then return false end
    MarkWishlistProjectionDirty()
    return true
end

-- Every retained local plan, with the identity a caller must quote to act on
-- one. Read-only: it associates nothing, resolves no mirror and writes nothing.
-- `usable` states whether this record's map index names a Saved Build in the
-- CONFIGURED range; a plan whose index does not is still the player's plan.
function A.RetainedWishlistPlans()
    local state = Store and Store.State and Store.State()
    if type(state) ~= "table" then return {} end
    local slots = A.Slots()
    local maxLoadout = tonumber(slots and slots.maxSlots) or 5
    -- Whether a server Wishlist currently mirrors a plan is a fact about the
    -- live list, not about the number the record happens to carry. A stored
    -- hint survives the mirror it names, and a caller that reads it as
    -- "a copy exists elsewhere" tells the player the opposite of the truth.
    local liveKeys, liveSlots = {}, {}
    for _, live in ipairs(LiveWishlistCandidates(slots) or {}) do
        if live.key then liveKeys[live.key] = true end
        if tonumber(live.slot) then liveSlots[tonumber(live.slot)] = true end
    end
    local out = {}
    for loadoutIndex, saved in pairs(state.loadoutWishlists or {}) do
        local candidate = CandidateFromStoredRecord(saved)
        if candidate then
            local index = tonumber(loadoutIndex)
            local ordinary, locked = 0, 0
            for _, echo in ipairs(candidate.echoes or {}) do
                if echo.locked == true then locked = locked + (tonumber(echo.stacks) or 1)
                else ordinary = ordinary + (tonumber(echo.stacks) or 1) end
            end
            out[#out + 1] = {
                associationIndex = index or loadoutIndex,
                usable = index ~= nil and index >= 1 and index == math.floor(index)
                    and index <= maxLoadout or false,
                name = candidate.name, key = candidate.key,
                assignmentId = candidate.assignmentId,
                mirrorSlot = candidate.slot,
                -- Two different facts, never merged: a server Wishlist whose
                -- contents are exactly this plan, and a live mirror slot with
                -- this number, which may hold anything by now.
                mirrorResolved = candidate.key ~= nil
                    and liveKeys[candidate.key] == true or false,
                mirrorSlotLive = tonumber(candidate.slot) ~= nil
                    and liveSlots[tonumber(candidate.slot)] == true or false,
                rows = #(candidate.echoes or {}),
                ordinaryCopies = ordinary, lockedCopies = locked,
                designTargets = candidate.designTargets ~= nil,
            }
        end
    end
    -- Saved Build 10 comes after Saved Build 2. Anything that is not a
    -- number sorts after every number, by its text.
    table.sort(out, function(left, right)
        local leftNumber = tonumber(left.associationIndex)
        local rightNumber = tonumber(right.associationIndex)
        if leftNumber and rightNumber then return leftNumber < rightNumber end
        if leftNumber then return true end
        if rightNumber then return false end
        return tostring(left.associationIndex) < tostring(right.associationIndex)
    end)
    return out
end

-- Stop exposing ONE exact retained plan. The caller must quote the identity it
-- means; a name is never enough, and two plans can share one. Nothing on the
-- server, in the build, on another character, in another plan's shared design
-- or in any pending receipt is touched: this removes one association record
-- and the first-run pointer if it names the same identity.
--
-- A bounded number of removals stay recoverable, newest first, so cleaning up
-- several plans never costs the first one. The list is short on purpose: this
-- is an undo, not an archive.
function A.ForgetWishlistPlan(selector)
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if type(selector) ~= "table" then return false, "no plan was selected" end
    local wantIndex = tonumber(selector.associationIndex)
    local wantKey = type(selector.key) == "string" and selector.key ~= "" and selector.key or nil
    local wantAssignment = type(selector.assignmentId) == "string"
        and selector.assignmentId ~= "" and selector.assignmentId or nil
    if wantIndex == nil and not wantKey and not wantAssignment then
        return false, "the exact plan identity is required"
    end
    -- Nothing is written unless a plan actually matched. A store write that
    -- changes nothing still bumps the saved state, and an incident that says
    -- `committed = false` beside one would be wrong.
    local state = Store and Store.State and Store.State()
    if type(state) ~= "table" or type(state.loadoutWishlists) ~= "table" then
        return false, "that exact plan is no longer retained"
    end
    local removed, removedIndex
    local firstRunRemoved = false
    local ok = UpdateStoreState(function(state)
        state.loadoutWishlists = state.loadoutWishlists or {}
        for loadoutIndex, saved in pairs(state.loadoutWishlists) do
            local candidate = CandidateFromStoredRecord(saved)
            local sameIndex = wantIndex == nil
                or tonumber(loadoutIndex) == wantIndex
            local sameKey = not wantKey
                or (candidate and candidate.key == wantKey)
            local sameAssignment = not wantAssignment
                or (candidate and candidate.assignmentId == wantAssignment)
            if sameIndex and sameKey and sameAssignment and removed == nil then
                removed, removedIndex = saved, loadoutIndex
            end
        end
        if removed == nil then return end
        state.loadoutWishlists[removedIndex] = nil
        WishlistRoles.Wrote(nil, removedIndex)
        -- The same identity pointed at from first-run state would restore the
        -- record on the next read. It is reconciled in THIS write.
        local first = CandidateFromStoredRecord(state.firstRunWishlist)
        local removedCandidate = CandidateFromStoredRecord(removed)
        if first and removedCandidate and first.key == removedCandidate.key
            and first.assignmentId == removedCandidate.assignmentId then
            state.firstRunWishlist = nil
            WishlistRoles.Wrote(nil, "first")
            firstRunRemoved = true
        end
        RememberRemoval(state, {
            record = removed, loadoutSlot = tonumber(removedIndex) or removedIndex,
            firstRun = firstRunRemoved or nil, source = "removal",
        })
    end)
    if not ok then return false, "saved data is not writable right now" end
    if removed == nil then return false, "that exact plan is no longer retained" end
    MarkWishlistProjectionDirty()
    return true, nil, {loadoutSlot = tonumber(removedIndex) or removedIndex,
        firstRun = firstRunRemoved or nil}
end

-- Everything currently recoverable, newest first, as facts a caller can show
-- and an identity it can quote back. Read-only, and never the stored records.
function A.ForgottenWishlistPlans()
    local state = Store and Store.State and Store.State()
    if type(state) ~= "table" then return {} end
    local list = type(state.forgottenWishlists) == "table"
        and state.forgottenWishlists or nil
    if not list then
        local single = state.forgottenWishlist
        list = (type(single) == "table" and type(single.record) == "table")
            and {single} or {}
    end
    local out = {}
    for position, retained in ipairs(list) do
        local candidate = type(retained) == "table"
            and CandidateFromStoredRecord(retained.record) or nil
        if candidate then
            out[#out + 1] = {
                position = position,
                name = candidate.name,
                key = candidate.key,
                assignmentId = candidate.assignmentId,
                associationIndex = retained.loadoutSlot,
                -- Removed from the first run. With no associationIndex it was
                -- the first-run plan alone (A.ClearAssignmentVerified): its
                -- origin is the first run, not a Saved Build index.
                firstRun = retained.firstRun == true or nil,
                mirrorSlot = candidate.slot,
                rows = #(candidate.echoes or {}),
            }
        end
    end
    return out
end

-- The most recent one, for callers that only offer a single undo.
function A.ForgottenWishlistPlan()
    return A.ForgottenWishlistPlans()[1]
end

-- Undo one removal. Without a selector this is the most recent one; with a
-- `position`, or an exact identity, it is that one, so an older removal that
-- is still offered can be taken back without disturbing the newer ones.
--
-- The record goes back under the index it had. When that index now holds a
-- different plan, the record lands on the lowest free Saved Build index and
-- the caller is told which: the alternative is telling the player to remove
-- whatever occupies it, and a removal would push this record further down its
-- own list. A refusal here never asks for a destructive step.
--
-- A record removed from the first run alone carries no index (the shape
-- A.ClearAssignmentVerified keeps). It goes back to the first run, and the
-- result says so (detail.firstRun), only while the first run is still the
-- destination and positively has nothing assigned (A.NoWishlistTarget), and
-- its record is still the explicit Unassign or absent inside the write: a
-- newer first-run plan or a Saved Build's assignment is never replaced. In
-- every other case it lands on the lowest free Saved Build index as above
-- and the first-run record is left exactly as it is; the result says that
-- it came from the first run and what the first run holds
-- (detail.fromFirstRun, detail.firstRunName).
function A.RestoreForgottenWishlistPlan(selector)
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    local state = Store and Store.State and Store.State()
    if type(state) ~= "table" then
        return false, "nothing was removed in a way this can restore"
    end
    selector = type(selector) == "table" and selector or {}
    local wantPosition = tonumber(selector.position)
    local wantKey = type(selector.key) == "string" and selector.key ~= "" and selector.key or nil
    local wantAssignment = type(selector.assignmentId) == "string"
        and selector.assignmentId ~= "" and selector.assignmentId or nil
    local offered = A.ForgottenWishlistPlans()
    local chosen
    for _, entry in ipairs(offered) do
        local samePosition = wantPosition == nil or entry.position == wantPosition
        local sameKey = not wantKey or entry.key == wantKey
        local sameAssignment = not wantAssignment or entry.assignmentId == wantAssignment
        if samePosition and sameKey and sameAssignment and chosen == nil then
            chosen = entry
        end
    end
    if chosen == nil then
        return false, "nothing was removed in a way this can restore"
    end
    local landedOn, full = nil, false
    local firstRunOnly = chosen.firstRun == true and chosen.associationIndex == nil
    local firstRunOpen, firstRunName = false, nil
    if firstRunOnly then
        local okTarget, target = pcall(A.NoWishlistTarget)
        firstRunOpen = okTarget and type(target) == "table" and target.state == "unassigned"
            and type(target.destination) == "table" and target.destination.kind == "firstRun"
    end
    local ok = UpdateStoreState(function(live)
        live.loadoutWishlists = live.loadoutWishlists or {}
        local list = RemovalList(live)
        local retained = list[chosen.position]
        if type(retained) ~= "table" or type(retained.record) ~= "table" then
            return
        end
        if firstRunOnly and firstRunOpen and retained.firstRun == true and retained.loadoutSlot == nil
            and (live.firstRunWishlist == nil or live.firstRunWishlist == false) then
            live.firstRunWishlist = retained.record
            WishlistRoles.Wrote(nil, "first")
            table.remove(list, chosen.position)
            live.forgottenWishlist = list[1]
            landedOn = "first"
            return
        end
        firstRunName = type(live.firstRunWishlist) == "table" and live.firstRunWishlist.name or nil
        local index = retained.loadoutSlot
        if index == nil or live.loadoutWishlists[index] ~= nil then
            index = nil
            local maxLoadout = tonumber((A.Slots() or {}).maxSlots) or 5
            for candidateIndex = 1, maxLoadout do
                if live.loadoutWishlists[candidateIndex] == nil then
                    index = candidateIndex
                    break
                end
            end
            if index == nil then full = true; return end
        end
        live.loadoutWishlists[index] = retained.record
        WishlistRoles.Wrote(nil, index)
        -- The first-run record is refilled only for an INDEXED removal, which
        -- took that record together with its Saved Build copy in one write
        -- and puts both back. An entry removed from the first run alone has
        -- no index: stored here under a Saved Build index, it leaves the
        -- first-run record exactly as it is (absent after a later numbered
        -- assignment as much as the explicit Unassign), so no plan waits to
        -- be handed to a Saved Build the player did not choose.
        if retained.firstRun and retained.loadoutSlot ~= nil and live.firstRunWishlist == nil then
            live.firstRunWishlist = retained.record
            WishlistRoles.Wrote(nil, "first")
        end
        table.remove(list, chosen.position)
        live.forgottenWishlist = list[1]
        landedOn = index
    end)
    if not ok then return false, "saved data is not writable right now" end
    if full then
        return false, "every Saved Build already holds a plan; this one stays "
            .. "recoverable until one is free"
    end
    if landedOn == nil then
        return false, "nothing was removed in a way this can restore"
    end
    MarkWishlistProjectionDirty()
    if landedOn == "first" then return true, nil, {firstRun = true} end
    return true, nil, {loadoutSlot = landedOn,
        movedFrom = (tonumber(chosen.associationIndex) ~= landedOn)
            and chosen.associationIndex or nil,
        fromFirstRun = firstRunOnly or nil,
        firstRunName = firstRunOnly and firstRunName or nil}
end

-- What the supported client interface can do about a SERVER Wishlist. The
-- service surface this addon is given has no delete of any kind: a Wishlist
-- mirror is a build slot the server reports unverified or above maxSlots, and
-- every write path offered creates or overwrites one. Overwriting a slot with
-- other contents is not deletion and would alter what the player has saved, so
-- no delete is offered and the reason is stated rather than hidden.
function A.ServerWishlistDeletionSupport()
    local svc = PS()
    local names = {"DeleteServerBuildSlot", "RemoveServerBuildSlot",
        "DeleteWishlist", "RemoveWishlist", "ClearServerBuildSlot"}
    for _, name in ipairs(names) do
        if svc and type(svc[name]) == "function" then
            return {supported = true, entry = name}
        end
    end
    return {supported = false,
        reason = "this client build exposes no Wishlist deletion call"}
end

-- `slots` is optional: AssignedWishlist passes the projection it read in the
-- same call. Every other caller reads the current slots here. `context` is
-- private to AssignedWishlist (its candidate context for that projection);
-- no other caller passes one.
function A.Wishlist(slots, context)
    projectionStatus.wishlist.calls = projectionStatus.wishlist.calls + 1
    A._wishlistNote = nil
    A._wishlistNoteFacts = nil
    if slots == nil then slots = A.Slots() end
    if not slots or slots.activeKnown==false then
        local saved = Store and Store.State and Store.State()
        local known = saved and (saved.firstRunWishlist
            or (type(saved.loadoutWishlists)=="table" and next(saved.loadoutWishlists)))
        A._wishlistNote = known and "Restoring assigned Wishlist..." or "Waiting for loadout data..."
        return nil
    end
    local activeSlot = slots and tonumber(slots.activeSlot) or 0
    local maxSlots = slots and (tonumber(slots.maxSlots) or 5) or 5
    -- While a Wishlist is natively active, the kept Saved Build is the target.
    local selected, kept = WishlistRoles.SelectedSavedBuild(slots)
    if kept then activeSlot = selected end
    if activeSlot < 1 or activeSlot > maxSlots then
        local starter = ResolveFirstRunWishlist(slots, context)
        if starter then
            if WishlistRequiresLockEvidence(starter) then
                A._wishlistNote = "Wishlist needs locked targets. Open the Wishlist Editor to choose and confirm them."
                return nil
            end
            A._wishlistNote = "First-run wishlist target"
            return WishlistRoles.Wishlist(starter,"first-run-wishlist",false)
        end
        local state = Store and Store.State and Store.State()
        if state and type(state.firstRunWishlist) == "table" then
            A._wishlistNote = "First-run wishlist data is temporarily unavailable; waiting for the server mirror."
            return nil
        end
        if state and state.firstRunWishlist ~= false
            and type(state.loadoutWishlists)=="table" and next(state.loadoutWishlists)then
            A._wishlistNote="Restoring assigned Wishlist..."
            return nil
        end
        A._wishlistNote = "Choose or create a wishlist to begin your first run."
        return nil
    end
    local linked = ResolveAssociation(activeSlot, slots, context)
    if linked then
        local status, resolvedKey, reason
        linked, status, resolvedKey, reason = ResolveWishlistEvidence(linked, slots)
        if status ~= "actionable" then
            A._wishlistNote = "Wishlist identity found; "
                .. tostring(reason or "locked roles are unavailable") .. "."
            if status == "evidence-pending" then
                A._wishlistNote = A._wishlistNote
                    .. " Open the Wishlist Editor to choose and confirm its locked targets."
            end
            -- Display facts of exactly this note: its reason and whether the
            -- editor instruction follows (A.WishlistNoteFacts).
            A._wishlistNoteFacts = {text = A._wishlistNote,
                reason = tostring(reason or "locked roles are unavailable"),
                pending = status == "evidence-pending"}
            return nil
        end
        return WishlistRoles.Wishlist(linked,"loadout-association",linked.evidenceSource=="verified-active")
    end
    local state = Store and Store.State and Store.State()
    if state and type(state.loadoutWishlists) == "table"
        and state.loadoutWishlists[activeSlot] ~= nil then
        A._wishlistNote = "Wishlist data is temporarily unavailable; waiting for the server mirror."
        return nil
    end
    -- Promote one explicitly selected zero-slot target when the server later
    -- publishes a real populated active loadout. This is the only automatic
    -- hand-off; ambiguous stored associations remain unresolved. A kept Saved
    -- Build is not natively active, so it never triggers this write.
    local starter = not kept and IsPopulatedLoadout(activeSlot, slots)
        and ResolveFirstRunWishlist(slots, context) or nil
    if starter then
        -- The same gate as the first-run read above: a record that still
        -- needs its locked targets confirmed is no target here either.
        if WishlistRequiresLockEvidence(starter) then
            A._wishlistNote = "Wishlist needs locked targets. Open the Wishlist Editor to choose and confirm them."
            return nil
        end
        local record = StoredWishlistRecord(starter)
        if record then
            UpdateStoreState(function(state)
                state.loadoutWishlists = state.loadoutWishlists or {}
                state.loadoutWishlists[activeSlot] = record
                WishlistRoles.Wrote(nil, activeSlot)
                state.firstRunWishlist = nil
                WishlistRoles.Wrote(nil, "first")
            end)
            MarkWishlistProjectionDirty()
        end
        return WishlistRoles.Wishlist(starter,"loadout-association",false)
    end
    if IsKnownEmptyLoadout(activeSlot, slots) then
        -- Assigning to an empty Saved Build is refused (SetLoadoutWishlist).
        A._wishlistNote = "Loadout " .. tostring(activeSlot)
            .. " is empty. A Wishlist can be assigned once it holds Echoes."
        return nil
    end
    A._wishlistNote = "Loadout " .. tostring(activeSlot)
        .. " has no wishlist association. Set it in the Echo Journal."
    return nil
end

function A.WishlistNote() return A._wishlistNote end
-- Display only: the facts of the identity-found note when `text` is exactly
-- the current note (its reason, and whether the editor instruction follows);
-- nil for any other text. The note itself is unchanged.
function A.WishlistNoteFacts(text)
    local facts = A._wishlistNoteFacts
    if type(facts) ~= "table" or type(text) ~= "string" or text ~= A._wishlistNote
        or facts.text ~= text then return nil end
    return {reason = facts.reason, pending = facts.pending == true}
end

-- The retired flat locked-design table moved under a Wishlist's content key
-- (AutomationRuntime and WishlistController do this once). That changes what
-- AssignedWishlist reads for that Wishlist without touching any assignment
-- record, so no Wishlist revision moved and a reader that had cached the plan
-- kept the old rows. The mover calls this once, after a bucket was really
-- created. It only advances the Wishlist presentation revision; it changes
-- no data and makes no decision.
function A.NoteLockDesignTargetsMoved()
    MarkWishlistPresentationDirty()
end

-- One read-only assignment projection for the HUD, editor-facing status and
-- Orb controller. Local permanent designs are part of the assigned target,
-- even when the server stores only the 79 rolled copies. No Orb-only cache
-- or name match can replace this authority.
-- The HUD runs this for every preparation. It reads the server slots once and
-- passes that projection to Wishlist, and reads the character row through the
-- Store read (Store.State), as Wishlist does: no Store mutation entry, which
-- would compare the whole row with the read snapshot on every call. The
-- candidate list is built at most once for this read's projection: the
-- association lookup and the mirror check below share it (CandidateContext).
function WishlistRoles.ProjectAssignment(result, w, state, saved, slots, context)
    result.state="ready";result.name=w.name;result.wishlist=w;result.entries={}
    result.key=A.WishlistKey(w.entries)
    result.identity=type(saved)=="table" and (saved.assignmentId or saved.key) or result.key
    local permanent={}
    for _,e in ipairs(w.entries or {}) do
        local row={spellId=e.spellId,quality=e.quality,stacks=e.stacks,locked=e.locked==true,
            orBetter=(e.locked~=true and (e.quality==0 or e.quality==1) and e.orBetter==true) or nil}
        result.entries[#result.entries+1]=row
        if row.locked then permanent[row.spellId]=(permanent[row.spellId] or 0)+(row.stacks or 1) end
    end
    local targets=w.designTargets
    -- Read from the Store.State snapshot. AutomationRuntime reads this subtree
    -- live because WishlistController.LockDesignTargets hands out the live
    -- per-slot table. Its callers (ApplyCommittedTargets, PlanLockCommit) only
    -- read it, and CommitLockDesignTargets stores a new table inside the
    -- mutation entry, so the snapshot holds the same targets. A future caller
    -- that edits that table in place must do so through the mutation entry.
    if targets==nil then
        -- Equal rolled contents cannot name one of two different retained
        -- designs: none is substituted, and the assignment is not ready until
        -- the intended plan is assigned or restored, or its targets are set.
        if w.designAmbiguous then
            result.state="unavailable"
            result.note="More than one saved locked-target design exists for this Wishlist's rolled contents. Nexus does not choose one: assign or restore the intended plan, or set its locked targets in the Wishlist Editor."
            AssignmentCount("projection_rows", #result.entries)
    return result
        end
        targets=state.lockDesignTargetsBySlot and state.lockDesignTargetsBySlot[result.key]
    end
    if targets~=nil then
        A._assignmentTargetModel=A._assignmentTargetModel or Nexus.WishlistModel.New()
        local rows=A._assignmentTargetModel.TargetMapEntries(targets,A.Catalog())
        if not rows then
            result.state="unavailable";result.note="Assigned locked targets are unavailable. Open the Wishlist Editor to inspect them."
            AssignmentCount("projection_rows", #result.entries)
    return result
        end
        for _,e in ipairs(rows) do
            local extra=e.copies-(permanent[e.spellId] or 0)
            if extra>0 then result.entries[#result.entries+1]={spellId=e.spellId,quality=e.row.quality,stacks=extra,locked=true} end
        end
    end
    -- An absent mirror is not deletion proof. Keep the local exact plan and
    -- explain its absence without silently switching to a namesake.
    if w.mirrorUnavailable then
        result.mirrorNote="Assigned Wishlist has no distinct current server mirror. Its exact saved plan is retained. Refresh the list or reassign deliberately."
    elseif type(saved)=="table" and saved.slot then
        local found=false
        for _,candidate in ipairs(ContextCandidates(context,slots)) do if candidate.key==saved.key then found=true;break end end
        if not found then result.mirrorNote="Assigned Wishlist is absent from the current server list. Its saved plan is retained. Refresh the list or reassign deliberately." end
    end
    AssignmentCount("projection_rows", #result.entries)
    return result
end

local function ReadAssignedWishlist()
    local slots=A.Slots()
    local context=CandidateContext(slots)
    local state=Store and Store.State and AssignmentMeasure("assignment.state", Store.State) or {}
    local active=slots and tonumber(slots.activeSlot)
    -- The Saved Build Nexus selects, as A.Wishlist resolves it. result.activeSlot
    -- below stays the native fact (an Orb run binding compares it).
    local selected,kept=WishlistRoles.SelectedSavedBuild(slots)
    local target=kept and selected or active
    local saved=target and target>0 and state.loadoutWishlists and state.loadoutWishlists[target]
    -- The first-run plan is the target only where no Saved Build is in use. An
    -- empty Saved Build with no association of its own is unassigned: it has
    -- no saved assignment, and the first-run plan is not one.
    local emptySlot = target and target>0 and target<=(tonumber(slots.maxSlots) or 5)
        and IsKnownEmptyLoadout(target,slots)
    if not saved and not emptySlot then saved=state.firstRunWishlist end
    if not slots or slots.activeKnown==false then AssignmentBranch("loading")
    elseif type(saved)=="number" or type(saved)=="string" then AssignmentBranch("legacy")
    elseif saved and saved==state.firstRunWishlist then AssignmentBranch("first_run")
    elseif type(saved)=="table" then AssignmentBranch("table")
    else AssignmentBranch("unassigned") end
    local w=AssignmentMeasure("assignment.wishlist", A.Wishlist, slots, context)
    local result={state="unassigned",activeSlot=active,owner=Store and Store.CurrentOwnerKey and Store.CurrentOwnerKey(),
        note=A.WishlistNote(),name=type(saved)=="table" and saved.name or nil}
    if not slots or slots.activeKnown==false then
        result.state=(state.firstRunWishlist or (type(state.loadoutWishlists)=="table" and next(state.loadoutWishlists)))
            and "restoring" or "loading"
        return result
    end
    if not w then
        if result.note=="Restoring assigned Wishlist..." then result.state="restoring"
        elseif saved then result.state="unavailable"
        elseif emptySlot then
            -- Which Saved Build is empty, for display (the panel names it).
            result.emptySlot=true
            result.emptySlotNumber=target
            result.emptySlotName=type(slots.bySlot)=="table" and type(slots.bySlot[target])=="table"
                and slots.bySlot[target].name or nil
        end
        -- Positively known: nothing is assigned (the optional leveling pick
        -- needs this, never "unassigned" alone). Only the two A.Wishlist
        -- routes that mean "no assignment exists" qualify: no Saved Build in
        -- use and no first-run plan, or a populated Saved Build with no
        -- association. Loading, restoring, temporarily unavailable, identity
        -- or lock-evidence notes, an empty Saved Build, a retained first-run
        -- plan, an unknown active slot or owner all leave it unset.
        if result.state=="unassigned" and Store and Store.State and type(active)=="number"
            and type(result.owner)=="string" and result.owner~=""
            and (state.firstRunWishlist==nil or state.firstRunWishlist==false)
            and (state.loadoutWishlists==nil or type(state.loadoutWishlists)=="table") then
            local slot=target and target>=1 and target<=(tonumber(slots.maxSlots) or 5) and target or nil
            local note=result.note
            if (not slot and note=="Choose or create a wishlist to begin your first run.")
                or (slot and not emptySlot and IsPopulatedLoadout(slot,slots) and note=="Loadout "..tostring(slot)
                    .." has no wishlist association. Set it in the Echo Journal.") then
                result.knownUnassigned=true
                result.unassignedKey=table.concat({result.owner,tostring(target or 0),tostring(active)},"|")
            end
        end
        return result
    end
    return AssignmentMeasure("assignment.projection", WishlistRoles.ProjectAssignment,
        result, w, state, saved, slots, context)
end

function A.AssignedWishlist()
    return AssignmentMeasure("assignment.read", ReadAssignedWishlist)
end

-- What choosing "Auto-pick by rarity" instead of a Wishlist (the optional
-- leveling pick, settings.autoPickLeveling) would act on now. Read-only: it
-- writes, requests, selects and assumes nothing. `state` is
--   "unassigned": the adapter positively knows nothing is assigned
--       (A.AssignedWishlist's knownUnassigned, the runtime's own authority);
--   "assigned": a resolved Wishlist is assigned and its stored record is the
--       destination's own: a numbered Saved Build's association, or the
--       first-run plan while no Saved Build is in use;
--   "unknown" with a `reason`: loading, restoring, unavailable, an empty
--       Saved Build, a first-run plan that a numbered Saved Build follows, a
--       stored first-run plan that is not this destination's own and would
--       be handed to it once its association goes, a native Wishlist slot
--       with no kept Saved Build, an unknown owner or an unreadable
--       assignment. Unknown is never treated as unassigned.
-- `destination` names the target exactly ({kind = "savedBuild", slot, name}
-- or {kind = "firstRun"}), `name` the assigned Wishlist, and `bound` what
-- A.AssignmentBindingHolds compares before anything is removed: the owner
-- and the destination's key, and for an assigned destination its current
-- assignment-action token and the assignment's identity.
function A.NoWishlistTarget()
    local out = {state = "unknown", reason = "unreadable"}
    local okRead, a = pcall(A.AssignedWishlist)
    if not okRead or type(a) ~= "table" then return out end
    if a.state == "loading" or a.state == "restoring" then
        out.reason = a.state
        return out
    end
    local slots = A.Slots()
    local state = Store and Store.State and Store.State()
    if type(slots) ~= "table" or slots.activeKnown == false or type(state) ~= "table" then
        out.reason = "loading"
        return out
    end
    if type(a.owner) ~= "string" or a.owner == "" then
        out.reason = "owner"
        return out
    end
    local active = tonumber(slots.activeSlot)
    local selected, kept = WishlistRoles.SelectedSavedBuild(slots)
    local target = kept and selected or active
    local maxSlots = tonumber(slots.maxSlots) or 5
    if type(target) ~= "number" or target < 0 or target > maxSlots then
        out.reason = "no_saved_build"
        return out
    end
    local key = target >= 1 and target or "first"
    local row = target >= 1 and slots.bySlot and slots.bySlot[target] or nil
    out.destination = target >= 1
        and {kind = "savedBuild", slot = target, name = type(row) == "table" and row.name or nil}
        or {kind = "firstRun"}
    if a.knownUnassigned == true and type(a.unassignedKey) == "string" then
        out.state, out.reason = "unassigned", nil
        out.bound = {owner = a.owner, key = key}
        return out
    end
    if a.emptySlot == true then
        out.reason = "empty_slot"
        return out
    end
    if a.state ~= "ready" then
        out.reason = a.state == "unavailable" and "unavailable" or "not_confirmed"
        return out
    end
    local record
    if target >= 1 then
        record = type(state.loadoutWishlists) == "table" and state.loadoutWishlists[target] or nil
        -- The Saved Build follows the first-run plan, not an association of
        -- its own: its Unassign is the Echo Journal's, never guessed here.
        if type(record) ~= "table" then
            out.reason = "first_run_plan"
            return out
        end
        -- A stored first-run plan is handed to a populated active Saved Build
        -- that has no association (A.Wishlist's one automatic hand-off). It
        -- is this destination's own only as the proven handoff pair of Saved
        -- Build 1 (WishlistRoles.FirstRunHandoff). Any other first-run plan
        -- would be assigned here the moment this association goes, and is
        -- never removed on this destination's behalf: its Unassign is the
        -- Echo Journal's.
        if type(state.firstRunWishlist) == "table"
            and not (target == 1 and WishlistRoles.FirstRunHandoff(state)) then
            out.reason = "first_run_plan_pending"
            return out
        end
    else
        record = state.firstRunWishlist
        if type(record) ~= "table" then
            out.reason = "not_confirmed"
            return out
        end
    end
    out.state, out.reason, out.name = "assigned", nil, a.name
    out.bound = {owner = a.owner, key = key, token = WishlistRoles.ActionToken(key),
        identity = a.identity}
    return out
end

-- Does `bound` (an A.NoWishlistTarget read's own binding) still hold? Read
-- only. true, "assigned": the same owner and destination, no assignment
-- action since (its token) and the same assignment. true, "already": the same
-- owner and destination, by now positively unassigned, whatever happened in
-- between; nothing is left to remove there. Otherwise false and the reason.
-- A binding read as unassigned never answers "assigned": it carries no
-- identity, and an assignment always has one.
function A.AssignmentBindingHolds(bound)
    if type(bound) ~= "table" or type(bound.owner) ~= "string" or bound.key == nil then
        return false, "no_binding"
    end
    local now = A.NoWishlistTarget()
    local current = type(now.bound) == "table" and now.bound or nil
    if not current or current.owner ~= bound.owner or current.key ~= bound.key then
        return false, now.state == "unknown" and now.reason or "changed"
    end
    if now.state == "unassigned" then return true, "already" end
    if now.state ~= "assigned" or current.token ~= bound.token
        or current.identity ~= bound.identity then
        return false, "changed"
    end
    return true, "assigned"
end

-- Removes the assignment `bound` was read for, only while it still holds
-- (A.AssignmentBindingHolds, read again here, immediately before the write).
-- A destination already unassigned answers true, "already", and writes
-- nothing. Anything else that does not hold answers false and a reason, and
-- writes nothing.
--   A numbered Saved Build's own association: the existing Unassign
--   (A.ClearLoadoutWishlist), which keeps the removed plan recoverable.
--   The first-run plan, and Saved Build 1's stamped copy of it (the proven
--   handoff pair): ONE write removes every record that plan owns here (the
--   first-run record, recorded as an explicit Unassign, and the stamped
--   copy), so no later read hands it back, and keeps the exact plan as a
--   recoverable entry in that same write (RememberRemoval, restorable by
--   A.RestoreForgottenWishlistPlan). A first-run plan may have no server
--   copy; A.ClearFirstRunWishlist keeps none, so it is not used here.
-- No other Saved Build's assignment, no unrelated first-run plan and no
-- setting is touched.
function A.ClearAssignmentVerified(bound)
    local holds, what = A.AssignmentBindingHolds(bound)
    if not holds then return false, what end
    if what == "already" then return true, "already" end
    if A.DIAGNOSTIC_PASSIVE then return false, "write_failed" end
    local key = bound.key
    local state = Store and Store.State and Store.State()
    if key ~= "first" and not (key == 1 and type(state) == "table"
        and WishlistRoles.FirstRunHandoff(state)) then
        if A.ClearLoadoutWishlist(key) ~= true then return false, "write_failed" end
        return true
    end
    local removed = false
    local wrote = UpdateStoreState(function(live)
        local lists = type(live.loadoutWishlists) == "table" and live.loadoutWishlists or nil
        local pair = lists ~= nil and WishlistRoles.FirstRunHandoff(live)
        local record
        if key == "first" then
            record = live.firstRunWishlist
        elseif pair then
            record = lists[1]
        end
        if type(record) ~= "table" then return end
        if pair then
            lists[1] = nil
            WishlistRoles.Wrote(nil, 1)
        end
        -- False records the explicit first-run Unassign (as A.ClearFirstRunWishlist).
        live.firstRunWishlist = false
        WishlistRoles.Wrote(nil, "first")
        RememberRemoval(live, {record = record, loadoutSlot = pair and 1 or nil,
            firstRun = true, source = "unassign"})
        removed = true
    end)
    if not wrote or not removed then return false, "write_failed" end
    MarkWishlistProjectionDirty()
    return true
end

function A.GetLoadoutCandidates()
    local slots = A.Slots()
    if not slots then return {} end
    local out = {}
    local maxSlots = tonumber(slots.maxSlots) or 5
    for slot = 1, maxSlots do
        local row = slots.bySlot and slots.bySlot[slot]
        -- Only populated server loadouts are real switch targets. A stale
        -- association on an empty slot must never make Nexus present it as one.
        if IsPopulatedLoadout(slot, slots) then
            local linked = ResolveAssociation(slot)
            out[#out + 1] = {
                slot = slot,
                name = row and tostring(row.name or "") or "",
                count = row and #(row.echoes or {}) or 0,
                available = true,
                active = tonumber(slots.activeSlot) == slot,
                wishlist = linked, wishlistSlot = linked and linked.slot or nil,
            }
        end
    end
    return out
end

------------------------------------------------------------------------
-- Build slots (nil-until-540; sparse; verified-field + parse heuristics)
------------------------------------------------------------------------

local function ReadSlots()
    AssignmentCount("slots_reads", 1)
    projectionStatus.slots.calls = projectionStatus.slots.calls + 1
    local svc = PS()
    local raw = svc and SafeCall(svc.GetServerBuildSlots)
    if type(raw) ~= "table" then return nil end
    local maxSlots = tonumber(svc and SafeCall(svc.GetServerMaxSlots)) or 5
    local bySlot = {}
    local anyFalse, designedTrue = false, false
    -- One fresh catalog acquisition per projection (NX-03), taken at the
    -- first projected Echo. A nil result is not kept past this projection.
    local cat, catRead = nil, false
    for slot, s in pairs(raw) do
        if type(s) == "table" then
            projectionStatus.slots.slots = projectionStatus.slots.slots + 1
            local echoes, refused = {}, {}
            local roleSourceValid = type(s.echoes) == "table"
            local readComplete = roleSourceValid
            if type(s.echoes) == "table" then
                -- Keep the existing slot projection, but do not derive roles
                -- from a source whose malformed/sparse entries were omitted.
                -- readComplete: the source list was read in full; unlike
                -- roleSourceValid it is not cleared by a well-formed refusal
                -- (avoid == true), so a mixed wanted+refused row is a known
                -- row of wanted Echoes for the legacy assignment migration.
                local sourceCount, lastIndex = 0, 0
                for index in pairs(s.echoes) do
                    if type(index) == "number" then
                        sourceCount = sourceCount + 1
                        if not PositiveInteger(index) then roleSourceValid = false;readComplete = false end
                        if index > lastIndex then lastIndex = index end
                    end
                end
                if sourceCount ~= lastIndex then roleSourceValid = false;readComplete = false end
                for i = 1, #s.echoes do
                    projectionStatus.slots.echoes =
                        projectionStatus.slots.echoes + 1
                    local e = s.echoes[i]
                    local id = type(e) == "table" and tonumber(e.spellId)
                    if type(e) ~= "table" or not PositiveInteger(id)
                        or (e.stacks ~= nil and not PositiveInteger(e.stacks))
                        or (e.quality ~= nil and NonNegativeInteger(e.quality) == nil) then
                        roleSourceValid = false
                        readComplete = false
                    end
                    if e ~= nil and type(e) == "table" and e.avoid ~= nil
                        and type(e.avoid) ~= "boolean" then
                        readComplete = false
                    end
                    if id and e.avoid ~= nil and e.avoid ~= false then
                        -- Updated client: a Wishlist row's refused Echo
                        -- (avoid). It is never a target: it is kept apart
                        -- (row.refused) and the row is not a complete role
                        -- source, so it has no identity token and no Nexus
                        -- upload replaces it. The Wishlist list still shows
                        -- the row's wanted Echoes; the editor names the
                        -- refusals at Save (Fable R1, WishlistController).
                        refused[#refused + 1] = {spellId = id, stacks = tonumber(e.stacks) or 1,
                            quality = tonumber(e.quality)}
                        roleSourceValid = false
                    elseif id then
                        if not catRead then cat, catRead = A.Catalog(), true end
                        echoes[#echoes + 1] = {
                            spellId = id, stacks = tonumber(e.stacks) or 1,
                            quality = tonumber(e.quality),
                            locked = LockState(e.locked),
                            family = cat and cat.familyOf[id] or ("s" .. tostring(id)),
                        }
                    end
                end
            end
            if s.verified == false then anyFalse = true end
            if s.verified and type(slot) == "number" and slot > maxSlots then
                designedTrue = true  -- designed slots are never really verified
            end
            bySlot[slot] = {
                slot = slot, name = tostring(s.name or ""),
                verified = s.verified and true or false,
                echoes = echoes,
                suspectParse = (s.verified and #echoes == 0) and true or false,
                roleSourceValid = roleSourceValid,
                readComplete = readComplete,
                refused = #refused > 0 and refused or nil,
            }
        end
    end
    -- Field-presence heuristic (addendum C1): a payload lacking the [01]
    -- field parses EVERYTHING as verified=true -- including designed slots
    -- above maxSlots, which are never verified on a real payload.
    local fieldPresent = anyFalse or not designedTrue
    for _, s in pairs(bySlot) do s.verifiedFieldPresent = fieldPresent end
    local rawActive = svc and SafeCall(svc.GetServerActiveSlot)
    local active = tonumber(rawActive)
    local activeKnown=active~=nil and active>=0 and active==math.floor(active)
    local result = { bySlot = bySlot, activeSlot = activeKnown and active or 0, activeKnown=activeKnown,maxSlots = maxSlots }
    -- Every read observes the native active slot (see keptSavedBuild).
    WishlistRoles.ObserveSavedBuild(result)
    return result
end

function A.Slots()
    return AssignmentMeasure("assignment.slots", ReadSlots)
end

-- What one numbered Saved Build is, as one comparable string: its slot, its
-- name as the game reports it and everything it holds (every Echo with its
-- stacks, quality and lock state, every refused Echo, and whether the game's
-- list was complete), in an order that does not depend on the game's. nil
-- when that cannot be read or the Saved Build holds nothing: an unknown
-- target is never equal to anything. A slot number or a name alone
-- identifies nothing (the same slot can be saved over, with the same name).
-- `row` is this adapter's row for that slot (A.Slots().bySlot[slot]) when the
-- caller already holds the read it belongs to; without one the slots are
-- read now. Read only. The one definition for every assignment route: the
-- Echo Journal's question, the editor's candidates and role picker
-- (ui/JournalTab.lua, ui/WishlistEditor.lua) and the editor's Save & assign
-- (core/WishlistController.lua).
function A.SavedBuildIdentity(slot, row)
    slot = tonumber(slot)
    if not slot or slot < 1 then return nil end
    if row == nil then
        local ok, slots = pcall(A.Slots)
        if not ok or type(slots) ~= "table" or type(slots.bySlot) ~= "table" then return nil end
        row = slots.bySlot[slot]
    end
    if type(row) ~= "table" or type(row.name) ~= "string"
        or type(row.echoes) ~= "table" or #row.echoes == 0 then
        return nil
    end
    local function Parts(list)
        local parts = {}
        for i = 1, #list do
            local echo = list[i]
            local id = type(echo) == "table" and tonumber(echo.spellId) or nil
            if not id then return nil end
            parts[i] = string.format("%.0f:%s:%s:%s", id, tostring(tonumber(echo.stacks)),
                tostring(tonumber(echo.quality)), tostring(echo.locked))
        end
        table.sort(parts)
        return table.concat(parts, ",")
    end
    local held = Parts(row.echoes)
    local refused = ""
    if row.refused ~= nil then
        refused = type(row.refused) == "table" and Parts(row.refused) or nil
    end
    if not held or not refused then return nil end
    -- The name is length-prefixed: no name can imitate another field.
    return table.concat({string.format("%.0f", slot), #row.name .. ":" .. row.name,
        tostring(row.roleSourceValid), held, refused}, "|")
end

-- NOTE: this is a READ (asks the server to re-send slot data), so it has
-- its own throttle and deliberately does NOT touch lastBuildOpAt.
-- Sharing that guard was a real bug (2026-07-24): the background loop
-- calls this every ~5s, and the write guard is 3s, so a manual Save /
-- Activate / UploadWishlist was refused with "spacing" roughly 60% of
-- the time. Reads must never block writes.
local lastSlotRequestAt = -10
function A.RequestSlots()
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false end
    local svc = PS()
    if svc and svc.RequestServerBuildSlots and (GetTime() - lastSlotRequestAt) >= 3 then
        echoStatus.slotRequests = echoStatus.slotRequests + 1
        SafeCall(svc.RequestServerBuildSlots)
        lastSlotRequestAt = GetTime()
        return true
    end
    return false
end

------------------------------------------------------------------------
-- Tome levers (per-requiredSpell; latch-less client call -> own pending set)
------------------------------------------------------------------------

function A.DiscoverySynced()
    local p = PerksTbl()
    return (p and p.discoveredEchoes) ~= nil
end

-- A tome can only be disabled if it is KNOWN -- the client's own journal
-- gates its disable toggle on tomeKnown = owned OR discovered
-- [echo_journal.lua:399,508]. Disabling an unknown tome is a no-op the
-- server never confirms (the echo is absent from the discovery mirror),
-- which is what produced the "no confirmation" spam. GetDiscoveredEchoes
-- (ever-obtained) is the cross-run "known" signal.
function A.LeverHasKnownMember(leverId)
    local cat = A.Catalog()
    local svc = PS()
    if not cat or not svc then return false end
    local lv = cat.levers[leverId]
    if not lv then return false end
    local discovered = SafeCall(svc.GetDiscoveredEchoes)
    local rawKind = type(discovered)
    discovered = discovered or {}
    for i = 1, #lv.members do
        if discovered[lv.members[i]] ~= nil then
            A.TomeObservationKnown(leverId,rawKind,true,lv.members[i])
            return true
        end
    end
    A.TomeObservationKnown(leverId,rawKind,false)
    return false
end

-- Returns the unique tome gates required by a wishlist that the character
-- has never discovered. These Echoes cannot enter the roll pool yet.
function A.UnknownTomesForEchoes(echoes)
    local cat = A.Catalog()
    local svc = PS()
    if not cat or not svc or type(echoes) ~= "table" then return {} end
    local discovered = SafeCall(svc.GetDiscoveredEchoes)
    if type(discovered) ~= "table" then return {} end
    local seen, found = {}, {}
    for _, entry in ipairs(echoes) do
        local spellId = tonumber(entry and (entry.spellId or entry.id))
        local row = spellId and cat.rows[spellId]
        local lever = row and tonumber(row.requiredSpell) or 0
        if lever > 0 and not seen[lever] then
            local lv = cat.levers[lever]
            local known = false
            if lv then
                for i = 1, #lv.members do
                    if discovered[lv.members[i]] ~= nil then known = true; break end
                end
            else
                known = discovered[spellId] ~= nil
            end
            if not known then
                seen[lever] = true
                -- A catalog tome name is data; without one the generated
                -- "Tome of <Echo name or id>" stands in, and its Echo is kept
                -- as provenance so a display can word it (out.generated).
                local echo = tostring(row.name or spellId)
                found[#found + 1] = (lv and lv.tomeName) and {text = lv.tomeName}
                    or {text = "Tome of " .. echo, echo = echo}
            end
        end
    end
    -- Sorted by the raw text, as before; generated[i] marks entry i.
    table.sort(found, function(a, b) return a.text < b.text end)
    local out = {}
    for i, item in ipairs(found) do
        out[i] = item.text
        if item.echo then
            out.generated = out.generated or {}
            out.generated[i] = {echo = item.echo}
        end
    end
    return out
end

-- On-demand UI observation only. Pool math deliberately keeps DisabledLevers'
-- separate pending semantics. No requests, reconciliation or retained state:
-- these are client mirror answers, never proof of fresh server state.
-- The Journal supplies its existing world-transition hold, without changing it.
function A.TomeStateObservation(unavailableReason)
    -- Icons are the GetSpellInfo texture of a spell ID, which the Journal's
    -- family rows already rely on. GetSpellTexture is not used: what it does
    -- with a bare number is not established for this 3.3.5 client.
    local function SpellIcon(id)
        if type(GetSpellInfo) ~= "function" then return nil end
        local ok, _, _, texture = pcall(GetSpellInfo, id)
        if ok and ((type(texture) == "string" and texture ~= "") or type(texture) == "number") then
            return texture
        end
    end
    local cat = A.Catalog()
    local svc = PS()
    local ready = A.Ready() and not unavailableReason
    local reasons = {}
    if not cat then reasons[#reasons + 1] = "catalog is unavailable" end
    if unavailableReason then reasons[#reasons + 1] = unavailableReason
    elseif not ready then reasons[#reasons + 1] = "character data is not ready" end
    if not A.DiscoverySynced() then
        reasons[#reasons + 1] = "discovery mirror is unsynced"
    end
    if echoNotificationPending then
        reasons[#reasons + 1] = "client mirror update is awaiting reconciliation"
    end
    local catalogState = A.CatalogStatus().lastResult
    if catalogState == "failed" or catalogState == "family-blocked"
        or catalogState == "waiting-for-class" then
        reasons[#reasons + 1] = "catalog may be stale (" .. catalogState .. ")"
    end
    local discovered = ready and svc and SafeCall(svc.GetDiscoveredEchoes)
    if ready and type(discovered) ~= "table" then
        reasons[#reasons + 1] = "discovery state is unavailable"
    end
    local state = Store and Store.State()
    local pending = state and state.tomeTogglePending or {}
    local out = { rows={}, stale=#reasons > 0, reasons=reasons,
        catalogAvailable=cat ~= nil, serverFreshness="unverified" }
    local nameFacts = {}
    for lever, lv in pairs(cat and cat.levers or {}) do
        local names, seenNames, generatedIds, suppliedNames = {}, {}, {}, {}
        local yes, no, unreadable, known, invalidDiscovery = 0, 0, 0, false, false
        local members = lv.members or {}
        for i = 1, #members do
            local id = members[i]
            local member = cat.rows[id]
            local name = member and member.name or ("Echo name unavailable (#" .. tostring(id) .. ")")
            if not seenNames[name] then names[#names + 1] = name; seenNames[name] = true end
            -- A name is generated only when every member that gives these
            -- bytes is generated; any supplied contributor keeps it literal.
            if member and member.name then suppliedNames[name] = true
            elseif generatedIds[name] == nil then generatedIds[name] = id end
            if type(discovered) == "table" then
                local marker = discovered[id]
                if marker == true or (type(marker) == "number" and marker == marker
                    and marker ~= math.huge and marker ~= -math.huge) then known = true
                elseif marker ~= nil and marker ~= false then invalidDiscovery = true end
            end
            local ok, value = false, nil
            if ready and svc and type(svc.IsTomeEchoDisabled) == "function" then
                ok, value = pcall(svc.IsTomeEchoDisabled, id)
            end
            if ok and value == true then yes = yes + 1
            elseif ok and value == false then no = no + 1
            else unreadable = unreadable + 1 end
        end
        table.sort(names)
        local observed = "unknown"
        if #members > 0 and unreadable == 0 then
            observed = yes > 0 and (no > 0 and "mixed" or "disabled") or "enabled"
        end
        local p = pending[lever]
        local direction
        if type(p) == "table" then
            if p.want == true then direction = "disable"
            elseif p.want == false then direction = "enable"
            else direction = "unknown" end
        elseif type(p) == "number" and p == p and p >= 0
            and p ~= math.huge then direction = "disable"
        elseif p ~= nil then direction = "unknown" end
        local discoveredKnown
        if type(discovered) == "table" and A.DiscoverySynced() then
            if known then discoveredKnown = true
            elseif not invalidDiscovery then discoveredKnown = false end
        end
        local supplied = type(lv.tomeName) == "string" and lv.tomeName ~= ""
        local name = supplied and lv.tomeName or ("Tome name unavailable: " .. table.concat(names, ", "))
        -- Display facts (A.TomeNameFacts): which of these names this function
        -- generated; supplied names, however they read, have none.
        local memberIds, echoCopy = {}, {}
        for i = 1, #names do
            echoCopy[i] = names[i]
            memberIds[i] = not suppliedNames[names[i]] and generatedIds[names[i]] or nil
        end
        nameFacts[lever] = {name = name, echoNames = echoCopy, nameGenerated = not supplied, memberIds = memberIds}
        -- The tome's own icon, else the first member Echo that has one; the
        -- source is stated, and with neither the Journal shows a neutral tile.
        local icon, iconSource = SpellIcon(lever), "tome spell"
        if icon == nil then
            iconSource = nil
            for i = 1, #members do
                icon = SpellIcon(members[i])
                if icon ~= nil then iconSource = "representative Echo spell"; break end
            end
        end
        out.rows[#out.rows + 1] = {
            lever=lever, name=name, echoNames=names, icon=icon, iconSource=iconSource,
            observed=observed, known=discoveredKnown, pending=direction,
            reason=observed == "unknown" and "member state unavailable or unreadable"
                or (observed == "mixed" and "members have different disable states" or nil),
        }
    end
    table.sort(out.rows, function(a,b)
        if a.name ~= b.name then return a.name < b.name end
        return a.lever < b.lever
    end)
    A._tomeNameFacts = nameFacts
    return out
end

-- Display only: the facts of a tome row's names when `name` and `echoNames`
-- are exactly those of the latest observation of `lever`: whether the tome
-- name is the generated fallback, and at each Echo position the member ID of
-- a generated member name (nil for a supplied name). nil for anything else.
-- The observation, its names and rows are unchanged.
function A.TomeNameFacts(lever, name, echoNames)
    local facts = type(A._tomeNameFacts) == "table" and A._tomeNameFacts[lever] or nil
    if type(facts) ~= "table" or facts.name ~= name or type(echoNames) ~= "table"
        or #echoNames ~= #facts.echoNames then return nil end
    local ids = {}
    for i = 1, #echoNames do
        if echoNames[i] ~= facts.echoNames[i] then return nil end
        ids[i] = facts.memberIds[i]
    end
    return {nameGenerated = facts.nameGenerated == true, memberIds = ids}
end

-- values: "confirmed" (server mirror says disabled) or "pending" (our
-- disable request not yet 530-confirmed). Both are truthy for pool math;
-- only "confirmed" may drive the flag self-check (a pending lever proves
-- nothing about the server).
function A.DisabledLevers()
    projectionStatus.levers.calls = projectionStatus.levers.calls + 1
    local cat = A.Catalog()
    local svc = PS()
    local out = {}
    if not cat or not svc then return out end
    local pending = Store and Store.State().tomeTogglePending or {}
    for lever, lv in pairs(cat.levers) do
        projectionStatus.levers.levers = projectionStatus.levers.levers + 1
        local dis = false
        for i = 1, #lv.members do
            projectionStatus.levers.memberChecks =
                projectionStatus.levers.memberChecks + 1
            if SafeCall(svc.IsTomeEchoDisabled, lv.members[i]) then dis = true; break end
        end
        local p = pending[lever]
        local pendingDisable = p ~= nil
            and not (type(p) == "table" and p.want == false)
        if dis then
            out[lever] = "confirmed"
        elseif pendingDisable then
            out[lever] = "pending"
        end
    end
    return out
end

-- Typed current member observation for a single lever. DisabledLevers omits
-- unreadable answers, so an absent key is not proof of enabled. Returns
-- "disabled" (any readable true), "enabled" (every member is boolean false),
-- or "unknown" (no members, mixed/unreadable answers, or no API).
function A.LeverMirrorKind(leverId)
    local cat = A.Catalog()
    local svc = PS()
    if not cat or not svc then return "unknown" end
    local lv = cat.levers[leverId]
    if not lv then return "unknown" end
    local yes, no, unreadable, members = 0, 0, 0, lv.members or {}
    if #members == 0 then return "unknown" end
    for i = 1, #members do
        local value = SafeCall(svc.IsTomeEchoDisabled, members[i])
        if value == true then yes = yes + 1
        elseif value == false then no = no + 1
        else unreadable = unreadable + 1 end
    end
    if unreadable > 0 then return "unknown" end
    if yes > 0 then return "disabled" end
    if no > 0 then return "enabled" end
    return "unknown"
end

function A.ToggleLever(leverId, wantDisabled)
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    if A.DIAGNOSTIC_PASSIVE then
        A.TomeObservationAttempt(leverId,wantDisabled,"passive",0,"not_evaluated")
        return false, "internal.6 passive diagnostic: write blocked"
    end
    if A.TomeMutationPaused and A.TomeMutationPaused() then
        A.TomeObservationAttempt(leverId,wantDisabled,"pause",0,"not_evaluated")
        return false, "Tome of Echo transaction settling"
    end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then
        A.TomeObservationAttempt(leverId,wantDisabled,"pause",0,"not_evaluated")
        return false, "Nexus paused for this session"
    end
    local cat = A.Catalog()
    local svc = PS()
    if not cat or not svc or not svc.ToggleTomeEcho then
        A.TomeObservationAttempt(leverId,wantDisabled,"no api",0,"not_evaluated")
        return false, "no api"
    end
    local lv = cat.levers[leverId]
    if not lv then A.TomeObservationAttempt(leverId,wantDisabled,"unknown lever",0,"not_evaluated");return false, "unknown lever" end
    if not lv.conformant then A.TomeObservationAttempt(leverId,wantDisabled,"non-conformant lever",0,"not_evaluated");return false, "non-conformant lever" end
    if (UnitLevel("player") or 0) ~= 1 then A.TomeObservationAttempt(leverId,wantDisabled,"not level 1",0,"not_evaluated");return false, "not level 1" end
    local st = Store and Store.State()
    local pending = st and st.tomeTogglePending or {}
    -- Per-lever only: another lever may be toggled while this one awaits
    -- ReconcileTomePending. Blocking the same lever prevents a second
    -- ToggleTomeEcho from flipping direction before the mirror settles.
    if pending[leverId] then A.TomeObservationAttempt(leverId,wantDisabled,"pending",0,"not_evaluated");return false, "pending" end
    -- effective state: any member disabled OR pending counts as disabled
    local cur = false
    for i = 1, #lv.members do
        if SafeCall(svc.IsTomeEchoDisabled, lv.members[i]) then cur = true; break end
    end
    if cur == (wantDisabled and true or false) then
        A.TomeObservationAttempt(leverId,wantDisabled,"already",lv.members[1],"not_evaluated",cur)
        return false, "already"
    end
    -- Final boundary: the reads above can run other code.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then
        A.TomeObservationAttempt(leverId,wantDisabled,"pause",lv.members[1],"not_evaluated",cur)
        return false, "Nexus paused for this session"
    end
    local ok = SafeCall(svc.ToggleTomeEcho, lv.members[1])
    if ok then
        -- `pending` belongs to the read snapshot. The entry is written into
        -- the owner's own map, so no snapshot table becomes durable state.
        local entry = { t = GetTime(), want = wantDisabled and true or false }
        UpdateStoreState(function(state)
            local durable = type(state.tomeTogglePending) == "table"
                and state.tomeTogglePending or {}
            durable[leverId] = entry
            state.tomeTogglePending = durable
        end)
        leverProjectionRevision = leverProjectionRevision + 1
        -- The new request badge: mark a held-open Journal page (no read).
        local journal = Nexus.JournalTab
        if journal and type(journal.Invalidate) == "function" then pcall(journal.Invalidate) end
        A.TomeObservationAttempt(leverId,wantDisabled,"accepted",lv.members[1],type(ok),cur)
        return true
    end
    A.TomeObservationAttempt(leverId,wantDisabled,"refused",lv.members[1],type(ok),cur)
    return false, "refused"
end

-- called from the poll: clear pending entries the client mirror has confirmed
-- or that expired with no match. Confirmation is NOT an aura or spell buff
-- check: it re-reads the Perk service's IsTomeEchoDisabled for
-- each lever member (the same client catalog mirror DisabledLevers uses).
-- Expiry is not proof that resubmission is safe: ToggleTomeEcho is a
-- non-idempotent toggle, so a late first effect can be undone by a second
-- call. AutomationRuntime visit-latches an accepted request and will not
-- send another in that direction during the same level-1 visit.
-- Expiry only counts once the session's discovery mirror is authoritative
-- (first SS-530 arrived) and clamps timestamps from a previous boot
-- (GetTime() restarts at reboot -- a persisted future timestamp would
-- otherwise never expire).
local TOME_PENDING_EXPIRE = 30
local function ReconcileTomePending()
    local st = Store and Store.State()
    -- Every shaped row has this map, usually empty. With nothing pending the
    -- update below changes nothing, so the poll does not enter the Store
    -- mutation entry (a whole-row comparison) five times a second for it.
    if not st or not st.tomeTogglePending or next(st.tomeTogglePending) == nil then return end
    local cat = A.Catalog()
    local svc = PS()
    if not cat or not svc then return end
    local now = GetTime()
    local mirrorLive = A.DiscoverySynced()
    local revision = leverProjectionRevision
    UpdateStoreState(function(state)
    local map = state.tomeTogglePending
    if not map then return end
    for lever, p in pairs(map) do
        local sentAt = (type(p) == "table" and tonumber(p.t)) or tonumber(p) or 0
        local want = not (type(p) == "table" and p.want == false)
        if sentAt > now then      -- cross-boot entry: restart the window
            if type(p) == "table" then p.t = now else
                map[lever] = { t = now, want = want }
            end
            sentAt = now
        end
        local lv = cat.levers[lever]
        local cur, rawKind, readable = false, "not_evaluated", false
        if lv then
            for i = 1, #lv.members do
                local value = SafeCall(svc.IsTomeEchoDisabled, lv.members[i])
                if type(value) == "boolean" then
                    readable = true
                    if rawKind == "not_evaluated" then rawKind = "boolean" end
                    if value then cur = true; break end
                else
                    rawKind = "mixed"
                end
            end
        end
        -- Only confirm from a readable boolean mirror. An unreadable member
        -- answer must not count as "already enabled" (cur stays false). Age
        -- still expires the pending entry so the UI is not stuck; expiry
        -- does not authorize a second ToggleTomeEcho.
        local confirmed = lv and readable and (cur == want)
        local expired = mirrorLive and (now - sentAt) > TOME_PENDING_EXPIRE
        if confirmed or not lv or expired then
            A.TomeObservationResolve(lever,want,confirmed and "mirror_match"
                or (not lv and "catalog_missing" or "expired"),cur,rawKind,now-sentAt)
            -- clear pending; a genuine failure just leaves the echo in the
            -- pool (mild), and we no longer disable unknown tomes (the old
            -- "no confirmation" spam)
            map[lever] = nil
            leverProjectionRevision = leverProjectionRevision + 1
        end
    end
    end)
    -- Every request cleared by this pass marks a held-open Journal page once.
    if leverProjectionRevision ~= revision then
        local journal = Nexus.JournalTab
        if journal and type(journal.Invalidate) == "function" then pcall(journal.Invalidate) end
    end
end

------------------------------------------------------------------------
-- In-flight gate v2 (latch polling is the primary release)
------------------------------------------------------------------------

local LATCH_FIELDS = {
    select = "pendingSelectSpellId", banish = "pendingBanishIndex",
    freeze = "pendingFreezeIndex", reroll = "pendingReroll",
}

-- true when any LIVE (not watchdog-dead) client latch is set
local function AnyLatch()
    local p = PerksTbl()
    if not p then return false end
    for kind, field in pairs(LATCH_FIELDS) do
        if p[field] ~= nil and not deadLatch[kind] then return true end
    end
    return false
end

-- Read-only, for display: true while ANY client latch is set, including one
-- the watchdog declared dead. An expired watchdog is not a confirmed result.
function A.UnconfirmedLatch()
    local p = PerksTbl()
    if not p then return false end
    for _, field in pairs(LATCH_FIELDS) do
        if p[field] ~= nil then return true end
    end
    return false
end

-- stuck-latch watchdog: the client's latches have NO timeout and some
-- refusals arrive with no reply at all (a user-clicked freeze the server
-- ignores would otherwise halt automation forever). A latch still set after
-- 10s is declared dead -- per-ACTION, mirroring the client's own failure
-- mode -- and excluded from the whole-loop gate. Never writes the client's
-- fields; recovers if the latch does clear later. The adapter's own Select
-- is the exception: an expired watchdog is not its result, so it stays in
-- flight with its provenance (spell, pre-send count, run, ordinal) until its
-- exact grant is proven or a run boundary voids it.
local function WatchLatches()
    local p = PerksTbl()
    if not p then return end
    local now = GetTime()
    for kind, field in pairs(LATCH_FIELDS) do
        if p[field] ~= nil then
            latchSince[kind] = latchSince[kind] or now
            if not deadLatch[kind] and (now - latchSince[kind]) > 10 then
                deadLatch[kind] = true
                -- The adapter's Select tracking is never released here: the
                -- own Select keeps its provenance, and a flag left by one a
                -- run boundary voided keeps every Echo action held (InFlight)
                -- until it clears. Other kinds keep the per-action release.
                local held = kind == "select" and inFlightKind == "select"
                local own = held and selectRecovery.record
                if own then own.latchDeadAt = now end
                if inFlightKind == kind and not held then
                    inFlightKind, inFlightSig = nil, nil
                end
                -- What was observed, nothing more: the client's flag is still
                -- set. Not a claim that the server stayed silent. For the own
                -- Select the grant clause comes from this poll's count sample
                -- (ConfirmAwaitingGrant runs first): a matching grant can be
                -- visible while the flag stays set. Read refreshes are named
                -- only while they could settle it (A.RecheckSelect). A flag
                -- left by a voided Select holds every Echo action (InFlight),
                -- and it is "a selection pending", not proof of which one.
                -- R12: an unread post-send read is named as that alone: no
                -- outside Select is claimed, a visible rise is not attributed
                -- and no refresh is named (RecheckSelect needs an accepted answer).
                if callbacks and callbacks.OnStatus then
                    local seen = own and (own.count or 0) > (own.baseline or 0)
                    local unread = own and own.postsend ~= nil and (own.competing or 0) == 0
                    local text
                    if own then
                        text = "Select still unresolved after 10s: the client's pending"
                            .. " flag is still set"
                            .. (unread and ", and Nexus could not read the granted Echoes right after sending it"
                                or seen and " although a matching grant is visible"
                                or " and its grant is not visible yet")
                            .. ". Nexus sends nothing new and waits"
                            .. ((own.competing or 0) > 0
                                    and "; it cannot attribute a grant to this selection alone, so no grant can settle it"
                                or unread and "; it cannot tell whether a later grant comes from this selection, so no grant can settle it"
                                or seen and " for the flag to clear"
                                or "; while Auto is ON it re-reads the granted Echoes")
                            .. ". This wait can last until a new run."
                    elseif held then
                        text = "Select: the game still shows a selection pending after 10s"
                            .. " with no result observed; Nexus sends no Echo action until it clears."
                    elseif kind == "select" then
                        -- An outside Select flag: past its watchdog it no
                        -- longer holds the other Echo actions (InFlight), but
                        -- A.Take admits a Select only while the flag is nil.
                        text = "select: the client's pending flag is still set after 10s"
                            .. " with no result observed; it no longer holds other Echo actions,"
                            .. " and Nexus sends no Select while it is set."
                    else
                        text = kind .. ": the client's pending flag is still set after 10s"
                            .. " with no result observed -- no longer waited on"
                            .. " (it is honoured again if the flag clears)"
                    end
                    callbacks.OnStatus(text)
                end
            end
        else
            if latchSince[kind] ~= nil then boardDirty = true end
            latchSince[kind] = nil
            if deadLatch[kind] then deadLatch[kind] = nil end  -- late reply: recover
        end
    end
end

-- A Select stays in flight until its grant is seen, not only while the
-- client's latch is held: pending intent blocks a duplicate Select and every
-- dependent action (Take, Banish, Freeze, Reroll, Orb actions), and is never
-- counted as owned. An accepted pick also holds them, briefly, until the
-- client's next granted list (selectRecovery.ListStale).
function A.InFlight()
    return (inFlightKind ~= nil) or awaitingGrant ~= nil or AnyLatch()
        or selectRecovery.ListStale()
end
-- Read-only: true only while this adapter itself is inside a game service
-- call (its own Select, Banish, Freeze, Reroll or Lock), so a post-hook can
-- tell that call from the player's input.
function A.SelfCalling()
    return selfCalling == true
end

-- Read-only, for a caller that must not treat a loading screen as a result:
-- every request that still waits for the server, by the same rules as
-- A.InFlight(). A new list of { kind, source, spellId, baseline }, sorted by
-- kind, spell and source; kind is "select", "freeze", "banish" or "reroll".
-- source is local bookkeeping, not a server identity:
--   "own"   the adapter's own in-flight request (its client latch is the
--           same request and is not listed again);
--   "grant" the adapter's own Select after its latch cleared, waiting for
--           its grant;
--   "latch" any other live client latch (for example the player's click).
-- A live select latch is never merged with "grant": that request's latch has
-- already cleared, so a latch seen now is a separate request, even for the
-- same spell. A Select has its spell and its granted count before the send
-- (a "latch" Select: the count now). The own Select ("own" or "grant") also
-- has its local `ordinal` (provenance in this session, not a server token);
-- it stays "own" while its latch is set, also after the watchdog expired it.
-- Empty when nothing is pending.
function A.PendingActions()
    local out = {}
    if awaitingGrant then
        out[#out + 1] = { kind = "select", source = "grant",
            spellId = awaitingGrant.spellId, baseline = awaitingGrant.baseline,
            ordinal = awaitingGrant.ordinal }
    end
    if inFlightKind == "select" then
        local own = selectRecovery.record
        out[#out + 1] = { kind = "select", source = "own",
            spellId = pendingOwnPick, baseline = pendingOwnBaseline,
            ordinal = own and own.ordinal or nil }
    elseif inFlightKind then
        out[#out + 1] = { kind = inFlightKind, source = "own" }
    end
    local p = PerksTbl()
    if p then
        for kind, field in pairs(LATCH_FIELDS) do
            if p[field] ~= nil and not deadLatch[kind] then
                local spellId = kind == "select" and tonumber(p[field]) or nil
                local ownLatch = inFlightKind == kind and (kind ~= "select"
                    or spellId == tonumber(pendingOwnPick))
                if not ownLatch then
                    out[#out + 1] = { kind = kind, source = "latch",
                        spellId = spellId,
                        baseline = spellId and GrantedCountOf(spellId) or nil }
                end
            end
        end
    end
    table.sort(out, function(left, right)
        if left.kind ~= right.kind then return left.kind < right.kind end
        local l, r = tonumber(left.spellId) or 0, tonumber(right.spellId) or 0
        if l ~= r then return l < r end
        return left.source < right.source
    end)
    return out
end

-- The granted-mirror count ConfirmAwaitingGrant compares with a baseline.
function A.GrantedCount(spellId)
    return GrantedCountOf(tonumber(spellId))
end

-- The one confirmation there is: the granted mirror shows the selected spell
-- above the count it had when the Select was submitted, in the same run,
-- while the client shows no Select pending at all (its latch field is nil:
-- native Select admission is clear) and no outside Select of that spell, or
-- one whose spell could not be read, was seen while it waited. Such a
-- `competing` Select makes any rise ambiguous for good: no supported receipt
-- says which request a grant answered, so further rises settle nothing. Then
-- only the client's own answer (`refused`, or `accepted` and a newer list) or
-- a run boundary ends it. A board transition, a
-- cleared latch, an expired watchdog, a loading screen, elapsed time, a new
-- table with the same contents, an old copy or a grant of a different spell
-- confirms nothing. A matching grant seen while any Select flag is still set
-- waits for it to clear, and so does one seen while the client's Perks table
-- cannot be read: an absent surface is not a cleared flag. Every poll also
-- samples the count and the wait reason (memory only).
local function ConfirmAwaitingGrant()
    local own = selectRecovery.record
    if not own then return end
    if own.receipt == "refused" and own.phase == "grant" then
        FinishOwnSelect("refused")
        boardDirty = true
        return
    end
    local count, now = GrantedCountOf(own.spellId), GetTime()
    own.count, own.sampledAt = count, now
    if now - own.sentAt >= selectRecovery.RECHECK_AFTER then own.overdue = true end
    local p = PerksTbl()
    local base = own.baseline or 0
    -- Accepted by the client, and RECHECK_AFTER seconds later a newer granted
    -- list still leaves it unproven: the game has answered, so it holds nothing
    -- any more. It is not owned; a later rise counts as any other copy.
    local answered = own.receipt == "accepted" and own.phase == "grant"
        and now - own.acceptedAt >= selectRecovery.RECHECK_AFTER
        and type(p) == "table" and p.pendingSelectSpellId == nil
    -- R11 (R10-SPEC-01/R10-STANDARDS-01): an unreadable leveling post-send
    -- read (`postsend = "unread"`) hid whether a copy of the spell already sat
    -- above the baseline. No freshness, publication or acknowledgement
    -- contract makes any LATER reply (a baseline-equal one included) evidence
    -- of what it hid, so it is held like a competing Select: never proven,
    -- never resent; a run boundary voids it. R12: its wait is named "unread";
    -- "ambiguous" stays for competing evidence, which wins when both hold.
    if (own.competing or 0) > 0 then
        own.wait = "ambiguous"
    elseif own.postsend ~= nil then
        own.wait = "unread"
    elseif type(p) ~= "table" then
        own.wait = "latch_unknown"
    elseif own.phase ~= "grant" or p.pendingSelectSpellId ~= nil then
        own.wait = count > base and "latch_after_grant" or "latch"
    elseif count <= base then
        own.wait = "grant"
    elseif own.run ~= ownedGeneration then
        -- Defensive: not this run's grant. RunBoundaryReset voids the record
        -- before the generation changes, so this is not expected to occur.
        own.wait = "run"
    else
        FinishOwnSelect("proven")
        boardDirty = true
        dataDirty = true
        return
    end
    if answered then
        local list = selectRecovery.GrantedList()
        if type(list) == "table" and not rawequal(list, selectRecovery.acceptedList) then
            FinishOwnSelect("accepted")
            boardDirty = true
        end
    end
end

-- poll tick: resolve our own in-flight marker from latch + board transitions
local function ResolveInFlight()
    if not inFlightKind then return end
    local p = PerksTbl()
    if inFlightKind == "select" then
        -- Only a readable Perks table with no Select flag ends the latch
        -- wait; an absent surface is not a cleared latch.
        if type(p) == "table" and p.pendingSelectSpellId == nil then
            local ch = p.currentChoice
            local resolvedSig = nil
            if type(ch) == "table" then
                local parts = resolvePartsScratch
                for i = #parts, 1, -1 do parts[i] = nil end
                for i = 1, #ch do parts[i] = tostring(ch[i].spellId) end
                resolvedSig = table.concat(parts, ",")
            end
            -- The client's latch cleared. That ends the latch wait, not the
            -- Select, whatever the board did: a board that moved on
            -- (auto-chain) or went away is not its grant, and one that stayed
            -- the same is not a proven refusal -- no supported signal says
            -- which. It now waits for its grant, still in flight and still
            -- not owned (ConfirmAwaitingGrant). The board is kept as a
            -- diagnostic fact only.
            local own = selectRecovery.record
            if own and own.phase == "latch" then
                own.phase, own.latchClearedAt = "grant", GetTime()
                own.board = ch == nil and "missing"
                    or (resolvedSig == inFlightSig and "same" or "moved")
                awaitingGrant = own
            end
            inFlightKind, inFlightSig, pendingOwnPick, pendingOwnBaseline =
                nil, nil, nil, nil
            boardDirty = true
        end
    elseif inFlightKind == "banish" then
        if not (p and p.pendingBanishIndex) then
            inFlightKind, inFlightSig = nil, nil
            boardDirty = true          -- SS-103 mutated the board in place
        end
    elseif inFlightKind == "reroll" then
        if not (p and p.pendingReroll) then
            inFlightKind, inFlightSig = nil, nil
            boardDirty = true
        end
    elseif inFlightKind == "reveal" then
        -- No client flag exists for it: a new choice, or the reply window
        -- passing, ends the wait. The draw stays given up either way.
        local r = ledger.reveal
        local ch = type(p) == "table" and rawget(p, "currentChoice") or nil
        if not r or not rawequal(ch, r.ref) or GetTime() - r.at > ledger.REVEAL_WINDOW then
            inFlightKind, inFlightSig = nil, nil
            boardDirty = true
        end
    else
        inFlightKind, inFlightSig = nil, nil
        boardDirty = true
    end
end

-- A read-only granted refresh for the own Select while it is unresolved and
-- its grant is not visible: never a resend, never a write to a client field.
-- The runtime calls this only while Auto is ON, outside a loading screen and
-- after its settle; the pacing is here. Nothing before RECHECK_AFTER seconds
-- (the client normally answers well within that), then an early burst of
-- EARLY requests EARLY_SPACING apart (a world entry starts a new burst), then
-- one every SLOW_SPACING for as long as it stays unresolved. Coalesced with
-- every other granted request (ownedRequestAt). A request or an unchanged
-- answer is not grant evidence: only ConfirmAwaitingGrant settles the Select. Returns true when it sent a request.
function A.RecheckSelect()
    local own = selectRecovery.record
    if not own then return false end
    -- Nothing a refresh could settle: its grant is already visible (the
    -- wait is the client's flag), or the rise is ambiguous for good
    -- (`competing`, or R11 an unread post-send). A newer list still ends an
    -- accepted one (ConfirmAwaitingGrant), so a lost list is asked for again.
    if (own.count or 0) > (own.baseline or 0) or own.receipt ~= "accepted"
        and ((own.competing or 0) > 0 or own.postsend ~= nil) then
        return false
    end
    local now = GetTime()
    if now - (own.sentAt or now) < selectRecovery.RECHECK_AFTER then return false end
    local spacing = own.early < selectRecovery.EARLY
        and selectRecovery.EARLY_SPACING or selectRecovery.SLOW_SPACING
    if now - (ownedRequestAt or -math.huge) < spacing then return false end
    if not A.RequestGranted(true) then return false end
    own.rechecks = own.rechecks + 1
    own.early = math.min(own.early + 1, selectRecovery.EARLY)
    own.lastRecheckAt = now
    return true
end

-- Memory only (no client read), for the runtime's gates and text: the
-- unresolved own Select as ordinal, phase, spellId, wait, rechecks, overdue
-- -- or nil. phase "latch": the client's latch still holds it (live, or past
-- the watchdog); "grant": the latch cleared and it waits for its grant. wait,
-- as of the last poll: "latch" (a selection is pending -- its own flag, or
-- after that cleared another selection's flag -- and no matching grant is
-- visible), "latch_after_grant" (a matching grant is visible, a Select flag
-- is still set), "latch_unknown" (the Perks table cannot be read), "grant"
-- (no flag, no matching grant yet), "ambiguous" (competing evidence: an outside
-- Select of the same spell was seen, or the post-send count already differed
-- from the baseline; no grant settles it), "unread" (the leveling post-send read
-- was unreadable and no competing evidence exists; no grant settles it) or
-- "run" (defensive: a grant of another run). overdue: it has outlived the normal answer window (its
-- watchdog expired, a world entry passed, or a poll saw RECHECK_AFTER seconds
-- since the send). rechecks: read refreshes requested for it, not answers.
-- No clock or client read here.
function A.SelectUnresolved()
    local own = selectRecovery.record
    if not own then return nil end
    local overdue = own.overdue == true or own.latchDeadAt ~= nil or own.entries > 0
    return own.ordinal, own.phase, own.spellId, own.wait, own.rechecks, overdue
end

-- What became of the own Select with this local ordinal -- "unresolved",
-- "proven", "refused", "accepted" or "voided" -- or nil when unknown here.
-- Then, for the last one sent, whether the game answered it and now publishes
-- another choice table (one client field read): the same cards again are then a
-- new offer. An unanswered one never says so.
function A.SelectOutcome(ordinal)
    local own, outcome = selectRecovery.record, nil
    if own and own.ordinal == ordinal then
        outcome = "unresolved"
    else
        own = nil
        local outcomes = selectRecovery.outcomes
        for i = #outcomes, 1, -1 do
            if outcomes[i].ordinal == ordinal then own = outcomes[i]; break end
        end
        if not own then return nil end
        outcome = own.outcome
    end
    local perks = ordinal == selectRecovery.ordinal
        and (own.receipt ~= nil or outcome == "proven") and PerksTbl()
    return outcome, type(perks) == "table"
        and not rawequal(rawget(perks, "currentChoice"), selectRecovery.choice)
end

-- Memory only: the newest resolved own Select as ordinal, outcome, recovered
-- (or nil). recovered: it was resolved only after outliving its watchdog,
-- crossing a world entry or being rechecked -- not an ordinary prompt answer.
function A.LastSelectOutcome()
    local last = selectRecovery.outcomes[#selectRecovery.outcomes]
    if not last then return nil end
    return last.ordinal, last.outcome, last.latchDeadAt ~= nil
        or last.entries > 0 or last.rechecks > 0
end

-- Memory only, for display and the support report: copies of the
-- unresolved own Select and of the last few resolved ones (scalar fields
-- only). Nothing is read from the client and nothing is requested: count,
-- latch wait and board are what the last poll observed. `ordinal` is local
-- provenance, not a server token; `rechecks` counts read refreshes this
-- session requested, not server answers.
function A.SelectRecoveryFacts()
    local function Copy(row)
        local out = {}
        for key, value in pairs(row) do out[key] = value end
        return out
    end
    local out = { submitted = selectRecovery.ordinal, outcomes = {} }
    if selectRecovery.record then out.unresolved = Copy(selectRecovery.record) end
    for i, row in ipairs(selectRecovery.outcomes) do out.outcomes[i] = Copy(row) end
    return out
end

------------------------------------------------------------------------
-- Availability predicates (the stall fix) + actions
------------------------------------------------------------------------

local function CardBlocked(card)
    return card.isGuaranteed or card.isFrozen or card.isCarried or card.justFrozen
end

-- Text only. OrbRuntime owns the truthful reason for an Orb block: what the
-- code can do about it and what it cannot. It changes no block.
function A.OrbBlockReason(subject)
    local runtime = Nexus.OrbRuntime
    if not (runtime and type(runtime.BlockReason) == "function") then return nil end
    local ok, reason = pcall(runtime.BlockReason, subject)
    if ok and type(reason) == "string" and reason ~= "" then return reason end
    return nil
end

-- The Orb gate of a loadout, lock or upload change, by a player or by the
-- automation: nil, or the refusal to return. Each such action asks twice.
-- First on entry, where nothing changes. Then with `sending`, when it has
-- passed every other refusal and is about to be sent: a restored Orb receipt
-- with no exit is then kept as history (OrbRuntime.AdmitOrdinaryChange).
-- That ask reads the game, which can run other code: a session pause raised
-- meanwhile still stops the send.
function A.OrbChangeRefusal(sending)
    local orb = Nexus.OrbRuntime
    if not orb then return nil end
    local held
    if sending then held = not orb.AdmitOrdinaryChange() else held = orb.BlocksOrdinaryChange() end
    if held then
        return A.OrbBlockReason("This change") or "An Orb refinement action is active or unresolved; this change is blocked"
    end
    if sending and Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return "Nexus paused for this session" end
    return nil
end

-- Updated client (wow.export 0.2.19 capture, 3.3.5 / 12340). Every read
-- below is memory only (rawget on the client's own Perks table and its rows;
-- no metamethod, service or client callout), so the same reads can be made
-- again at a send boundary. Fields of the ledger (main-chunk local limit).
--
-- The choice parser keeps Perks.currentSpecDraw = {chosen = n} while the
-- shown draw is a specialization draw, nil on an ordinary draw. chosen 0
-- chooses the run's specialization (the game's own auto-accept skips it;
-- Nexus decides it like any draw, by the selected build). "choosing": chosen is 0, or the field is present
-- but chosen is not a positive whole number (fail closed). "spec" (and the
-- chosen value): a draw of the specialization already chosen. nil: no such
-- field, or no readable Perks table.
ledger.SpecDrawOf = function(perks)
    if type(perks) ~= "table" then return nil end
    local draw = rawget(perks, "currentSpecDraw")
    if draw == nil then return nil end
    local chosen = type(draw) == "table" and rawget(draw, "chosen") or nil
    if type(chosen) == "number" and chosen >= 1 and chosen < math.huge
        and chosen == math.floor(chosen) then
        return "spec", chosen
    end
    return "choosing"
end
ledger.MEMORY_GIVEN_UP = "the memory card would be given up"
ledger.MEMORY_UNKNOWN = "the memory card state is not known; the choice is left to the player"
-- The updated provider: flag 3 (isGuaranteed) is the MEMORY card, an Echo of
-- the live loadout's engraved build; taking another card gives it up for the
-- rest of the climb. It is recognized by its new loadout readers
-- (GetServerActiveDesign, WantsMoreOfEcho). An older provider keeps the
-- historical guaranteed-card meaning, and the memory rules do not apply.
ledger.MemoryCardContract = function()
    local svc = PS()
    if type(svc) ~= "table" then return false end
    return type(rawget(svc, "GetServerActiveDesign")) == "function"
        or type(rawget(svc, "WantsMoreOfEcho")) == "function"
end
-- The visible memory card of a published choice: its spellId, false when the
-- choice shows none, nil when the choice is not a readable table.
ledger.ChoiceMemory = function(ch)
    if type(ch) ~= "table" then return nil end
    for i = 1, #ch do
        local c = rawget(ch, i)
        if type(c) == "table" and rawget(c, "isGuaranteed") then
            return rawget(c, "spellId") or "?"
        end
    end
    return false
end
-- What the admitted updated-client source cannot establish (independent
-- Spec reviews of revisions 1 and 2):
--   * whether a memory card is offered but hidden: the client drops a fourth
--     card before it publishes currentChoice (perks_service.lua 188-190; the
--     same lines are in the October source) and the memory card's wire order
--     is not proven. The live rows' memoryTotal/memoryRemaining are parser
--     defaults when absent and carry no binding to the current draw, so no
--     cached value is taken as proof that nothing is hidden;
--   * whether the game's own automatic pick is armed: its timer keeps the card
--     it chose at the parse and re-checks neither its option nor the
--     highlighted Wishlist when it fires (83-92, 197-225); no handle, state or
--     ordering of it is readable, and the current design proves nothing about
--     a design that armed it earlier.
-- So on the updated provider: a board that shows a souvenir admits only a
-- Take of that souvenir (or the souvenir lane's reveal); an ordinary draw
-- admits ordinary actions once it is actionable (the later-frame rule that
-- outlasts an armed auto-accept timer). The first point is accepted as a
-- residual on the official design (a souvenir draw shows the souvenir face
-- up, its three random cards face down) and the single client parser; it is
-- not removed. The older provider keeps its earlier admission.
ledger.UPDATED_UNAVAILABLE = "automatic rolling is not available with this game client; the choice is left to the player"
-- The whole updated-client admission of one automatic choice action, memory
-- only (rawget on the published choice). `spellId`: the card a Take would
-- select (nil for the gate and for Reroll/Banish/Freeze). `sending`: at a send
-- boundary an unreadable choice refuses. Returns true, or false and a reason.
ledger.ChoiceAdmission = function(perks, contract, spellId, kind, sending)
    -- A specialization draw (currentSpecDraw) is decided like any other draw,
    -- as in 9095: its cards are Echo spells, and the selected build's exact
    -- targets choose among them (2026-11-18: the earlier refusal was an
    -- assumption from the game's own auto-accept comment, not a user rule).
    if not contract then return true end
    local ch = type(perks) == "table" and rawget(perks, "currentChoice") or nil
    local visible = ledger.ChoiceMemory(ch)
    if visible == nil or (type(ch) == "table" and #ch == 0) then
        if sending then return false, "the game's selection state cannot be read" end
        if kind == "gate" then return true end
        return false, ledger.UPDATED_UNAVAILABLE
    end
    -- The three Echoes that answered Nexus's own souvenir reveal: the
    -- souvenir was just given up, so no hidden one is shown or dropped there
    -- (ledger.RevealObserve). A Take of one of them is admitted once that
    -- choice is actionable (ledger.ChoiceActionable): the reply's own parse
    -- may have armed the game's auto-accept timer, which the option and the
    -- Auto gate do not cancel; the shared Select flag also separates the two
    -- picks.
    local bound = ledger.revealBound
    if visible == false and bound and rawequal(ch, bound.ref) then
        if kind == "gate" then return true end
        if kind == "take" then
            if not ledger.ChoiceActionable(ch) then return false, ledger.SETTLE_REASON end
            for i = 1, #ch do
                local c = rawget(ch, i)
                if type(c) == "table" and rawget(c, "spellId") == spellId then return true end
            end
            return false, "not on board"
        end
        return false, ledger.UPDATED_UNAVAILABLE
    end
    -- An ordinary draw (no souvenir shown): ordinary Take, Reroll, Banish and
    -- Freeze, as on the older provider. The game's own auto-accept timer may
    -- have been armed at this choice's parse and is not cancelled by its
    -- option, so an action waits until the choice is actionable (the same
    -- later-frame rule as the reveal); the pending-select checks at each send
    -- boundary stay as they are. For a Reroll, Banish or Freeze that rule is
    -- the only ordering against such a timer: the pending-Select flag orders
    -- a Take against it, not a mutation sent before the timer fires. Accepted residual: a souvenir dropped by the
    -- client's four-entry trim is not visible to any reader (CONTRACTS.md).
    if visible == false and #ch == 3 and rawget(ch, 4) == nil then
        if kind == "gate" then return true end
        if not ledger.ChoiceActionable(ch) then return false, ledger.SETTLE_REASON end
        return true
    end
    -- A souvenir is shown: only a Take of the souvenir itself (or the
    -- souvenir lane's reveal); the game offers no reroll, banish or freeze
    -- until that decision. A board of other than three cards without a
    -- souvenir is neither, and keeps its earlier refusal.
    if kind == "take" then
        if not visible then return false, ledger.MEMORY_UNKNOWN end
        if visible ~= spellId then return false, ledger.MEMORY_GIVEN_UP end
        return true
    end
    if kind == "gate" then
        if visible then return true end
        return false, ledger.MEMORY_UNKNOWN
    end
    return false, ledger.UPDATED_UNAVAILABLE
end
-- Admission of a Banish, Freeze or Reroll: the choice admission (above) and,
-- at a send boundary, no Select pending in the game. Memory only.
ledger.MutationAdmission = function(perks, contract, kind, sending)
    local admitted, why = ledger.ChoiceAdmission(perks, contract, nil, kind, sending)
    if not admitted then return false, why end
    if sending and (type(perks) ~= "table" or rawget(perks, "pendingSelectSpellId") ~= nil) then
        return false, "a selection is pending in the game"
    end
    return true
end
-- Souvenir reveal (user requirement 2026-11-17: an unneeded souvenir is given
-- up and the three hidden Echoes are chosen from). Static reading of the
-- captured client (CONTRACTS.md, souvenir stage): the client's own give-up
-- sends ProjectEbonhold.sendToServer(CS.REQUEST_PERK_MEMORY_DRAW, "") with
-- CS.REQUEST_PERK_MEMORY_DRAW = 349; the souvenir is then lost for the climb.
-- No reply opcode or request ID exists; the reply is read as the next
-- published choice. Its own give-up flag is a file local, not readable, and
-- the game's window keeps showing the souvenir until that reply.
ledger.REVEAL_CODE = 349
-- Seconds within which a new choice may be the reply to Nexus's reveal.
ledger.REVEAL_WINDOW = 10
-- The game's own auto-accept timer (perks_service.lua) is armed at a choice
-- parse with the card it chose, adds each frame's elapsed time, and on the
-- first frame its sum reaches 0.18 s calls Perks.SelectPerk, re-checking
-- neither its option nor the Wishlist; switching the option off does not
-- cancel it. A reveal sets no client flag, so a timer firing later in the
-- same frame as Nexus's reveal would still pick the souvenir. Therefore a
-- reveal, and a Take on a revealed board, act on a choice table only when it
-- is actionable: observed for CHOICE_SETTLE (first observation is never
-- before the parse) and on a frame strictly later than the first frame on
-- which that held. In that first frame the timer's summed elapsed time
-- already covers the settle, so it has fired in or before that frame, and
-- its Select is pending (every send boundary refuses) or it was refused.
-- Assumed, not proven here: GetTime() is constant within a frame, a shown
-- frame's OnUpdate runs on every frame, and its elapsed time tracks GetTime().
-- The bound: from its parse the timer's summed elapsed time is at least the
-- GetTime() difference, and Nexus's first observation is never earlier than
-- the parse, so any settle of at least 0.18 s covers it; 0.2 s adds a margin
-- for the summed float steps. (It was 1.0 s, a margin with no further
-- basis; tests/prototype/updated_provider_native_timer_order.lua races it.)
ledger.CHOICE_SETTLE = 0.2
ledger.SETTLE_REASON = "waiting for the game's own pick window to pass"
-- The runtime treats exactly this refusal as superseded (decided again).
A.SETTLE_REASON = ledger.SETTLE_REASON
ledger.choiceSeen = setmetatable({}, { __mode = "k" })
ledger.choiceSettledAt = setmetatable({}, { __mode = "k" })
ledger.ChoiceSettled = function(ch)
    local seen = type(ch) == "table" and ledger.choiceSeen[ch] or nil
    if seen == nil or GetTime() - seen < ledger.CHOICE_SETTLE then return false end
    if ledger.choiceSettledAt[ch] == nil then ledger.choiceSettledAt[ch] = GetTime() end
    return true
end
ledger.ChoiceActionable = function(ch)
    return ledger.ChoiceSettled(ch) and GetTime() > ledger.choiceSettledAt[ch]
end
-- Pacing only (decides nothing): when the published choice can next become
-- actionable. The end of its settle period, or now while it is settled but
-- not yet on a later frame (the next frame then). nil when it is actionable,
-- not yet observed, or unreadable. Memory only.
function A.ChoiceSettleDueAt()
    local perks = PerksTbl()
    local ch = type(perks) == "table" and rawget(perks, "currentChoice") or nil
    local seen = type(ch) == "table" and ledger.choiceSeen[ch] or nil
    if seen == nil then return nil end
    local due = seen + ledger.CHOICE_SETTLE
    local settledAt = ledger.choiceSettledAt[ch]
    if settledAt ~= nil then
        if GetTime() > settledAt then return nil end
        return settledAt
    end
    return due
end
-- One reveal per souvenir draw, for the session: the run (ownedGeneration,
-- advanced at each run boundary), the souvenir, the pending draw count and
-- the owned total identify a draw. Never cleared.
ledger.revealDone = {}
ledger.GrantedTotal = function()
    local svc = PS()
    local granted = svc and SafeCall(svc.GetGrantedPerks)
    if type(granted) ~= "table" then return nil end
    local n = 0
    for _, entries in pairs(granted) do
        if type(entries) == "table" then n = n + #entries end
    end
    return n
end
ledger.RevealKey = function(perks, ch, granted)
    local c = type(ch) == "table" and rawget(ch, 1) or nil
    if type(perks) ~= "table" or type(c) ~= "table" or type(granted) ~= "number" then return nil end
    return tostring(ownedGeneration) .. ":" .. tostring(rawget(c, "spellId")) .. ":"
        .. tostring(rawget(perks, "pendingRollsCount")) .. ":" .. granted
end
-- Whether this lone souvenir's draw was already given up (bounded read).
ledger.RevealDoneFor = function(ch)
    local key = ledger.RevealKey(PerksTbl(), ch, ledger.GrantedTotal())
    return key ~= nil and ledger.revealDone[key] == true
end
-- Memory only: the lone souvenir a reveal may give up, or nil and a reason.
ledger.RevealSnapshot = function(perks, spellId)
    if type(perks) ~= "table" then return nil, "the game's selection state cannot be read" end
    if rawget(perks, "pendingSelectSpellId") ~= nil then return nil, "a selection is pending in the game" end
    for _, f in ipairs({"pendingReroll", "pendingOrbReroll", "pendingBanishIndex", "pendingFreezeIndex"}) do
        if rawget(perks, f) ~= nil then return nil, "an action is pending in the game" end
    end
    local ch = rawget(perks, "currentChoice")
    if type(ch) ~= "table" or #ch ~= 1 or rawget(ch, 2) ~= nil then return nil, "the souvenir is not shown alone" end
    local c = rawget(ch, 1)
    if type(c) ~= "table" or not rawget(c, "isGuaranteed") or rawget(c, "spellId") ~= spellId then
        return nil, "the souvenir changed"
    end
    local pe = PE()
    local cs = type(pe) == "table" and rawget(pe, "CS") or nil
    if type(cs) ~= "table" or rawget(cs, "REQUEST_PERK_MEMORY_DRAW") ~= ledger.REVEAL_CODE
        or type(rawget(pe, "sendToServer")) ~= "function" then
        return nil, "the souvenir reveal is not available on this client"
    end
    return ch
end
-- The first new choice after Nexus's reveal is its reply only when it comes
-- within the window, shows exactly three unflagged Echoes, no Select is
-- pending, and the pending draw count and the owned
-- total are those of the request. Then, and only then, it is bound. Any
-- other new choice ends the reveal unbound (ordinary admission applies).
ledger.RevealObserve = function(ch)
    local r = ledger.reveal
    if not r or rawequal(ch, r.ref) then return end
    if type(ch) ~= "table" then
        if GetTime() - r.at > ledger.REVEAL_WINDOW then ledger.reveal = nil end
        return
    end
    ledger.reveal = nil
    if GetTime() - r.at > ledger.REVEAL_WINDOW then return end
    local perks = PerksTbl()
    -- A specialization marker on the reply does not refuse the binding: its
    -- three Echoes are chosen from like any revealed board.
    if type(perks) ~= "table" or rawget(perks, "pendingSelectSpellId") ~= nil then return end
    if #ch ~= 3 or rawget(ch, 4) ~= nil then return end
    for i = 1, 3 do
        local c = rawget(ch, i)
        if type(c) ~= "table" or rawget(c, "isGuaranteed") then return end
        local id = rawget(c, "spellId")
        if type(id) ~= "number" or id < 1 or id ~= math.floor(id) or id >= math.huge then return end
    end
    if rawget(perks, "pendingRollsCount") ~= r.rolls then return end
    if ledger.GrantedTotal() ~= r.granted then return end
    ledger.revealBound = { ref = ch, souvenir = r.spellId }
end
-- The admission state as one comparable string, for the leveling choice key.
ledger.AdmissionKey = function()
    local state, chosen = ledger.SpecDrawOf(PerksTbl())
    return "spec:" .. tostring(state or "none") .. ":" .. tostring(chosen or "")
        .. "|contract:" .. (ledger.MemoryCardContract() and "updated" or "legacy")
end

function A.OrdinaryBoardAllowed()
    -- The choice admission (ChoiceAdmission): on the updated provider a
    -- shown souvenir admits only its own Take. Memory-only reads; the game's
    -- own UI is not touched, so the player's manual choice stays available.
    local admitted, why = ledger.ChoiceAdmission(PerksTbl(), ledger.MemoryCardContract(), nil, "gate")
    if not admitted then return false, why end
    -- A Start/Stop run (OrbAuto) owns the Orb token for its whole run, but
    -- the ordinary flow on a free draw is not its Orb action: the ordinary
    -- path (its own Take, ordinary Auto, the player's actions) is admitted
    -- while the run has no Orb request awaiting the game's answer. Orb mode's
    -- ownership blocks as before.
    local orbOwned = A.Orbs and A.Orbs.IsOwned()
    if orbOwned and A.Orbs.RunOwned and A.Orbs.RunOwned()
        and Nexus.OrbAuto and Nexus.OrbAuto.OrdinaryOpen and Nexus.OrbAuto.OrdinaryOpen() then
        orbOwned = false
    end
    if orbOwned or (Nexus.OrbRuntime and (Nexus.OrbRuntime.BlocksOrdinaryRolling or Nexus.OrbRuntime.BlocksOrdinary)()) then
        return false, A.OrbBlockReason("Ordinary rolling")
            or "Orb refinement owns the current action; ordinary rolling is paused"
    end
    -- OrbAdapter owns the OrbService state classification (ServiceState). An
    -- absent OrbService is the explicit legacy capability and keeps ordinary
    -- rolling. When an OrbService exists, only an authoritative idle answer
    -- permits ordinary mutation: unknown, pending, missing capability, invalid
    -- return and thrown callback all block.
    local orbs = A.Orbs
    if not (orbs and type(orbs.ServiceState) == "function") then
        local pe = PE()
        if type(pe) ~= "table" or pe.OrbService == nil then return true end
        return false, "orb state unavailable"
    end
    local _, status, reason = orbs.ServiceState()
    if status == "ABSENT" or status == "IDLE" then return true end
    return false, reason or "orb state unknown"
end

-- Read-only: which OrbService capability case the ordinary gate is using.
function A.OrbCapability()
    local orbs = A.Orbs
    if not (orbs and type(orbs.ServiceState) == "function") then return "UNAVAILABLE" end
    return (orbs.ServiceState())
end

-- Strict identity of the client's raw current choice, for the leveling pick's
-- final admission (R4C): count, each card's exact spellId, the TYPE and value
-- of its quality (nil, 0, "4" and 7 all differ; BoardFingerprint coerces) and
-- its flags. A field of the mutators' ledger, not a main-chunk local (the Lua
-- 5.1 limit). nil when the read is not a table.
ledger.LevelingChoiceKey = function(ch)
    if type(ch) ~= "table" then return nil end
    local parts = {}
    for i = 1, #ch do
        local c = ch[i]
        if type(c) ~= "table" then
            parts[i] = "?"
        else
            parts[i] = table.concat({type(c.spellId), tostring(c.spellId), type(c.quality), tostring(c.quality),
                c.isFrozen and "F" or "-", c.isCarried and "C" or "-",
                c.isGuaranteed and "G" or "-", c.justFrozen and "J" or "-"}, ":")
        end
    end
    -- Updated client (independent Spec P1): the key binds the specialization
    -- draw and the memory authority too, so a change to either with the same
    -- card IDs refuses at raw2, raw3 and the final mirror.
    return tostring(#ch) .. "|" .. table.concat(parts, ",") .. "|" .. ledger.AdmissionKey()
end

-- R5: the WHOLE raw choice as the leveling pick's selector input, or nil.
-- Exactly three raw entries, each a table with a number spellId (positive
-- integer) and a number quality (integer 0..4); any other raw entry refuses
-- the whole board (never a filtered valid subset). Cards keep raw order.
ledger.LevelingStrictCards = function(ch)
    if type(ch) ~= "table" or #ch ~= 3 or ch[4] ~= nil then return nil end
    -- A specialization draw is three ordinary offers (as in 9095); a board
    -- with the memory card is not (checked per card below).
    local memory = ledger.MemoryCardContract()
    -- On the updated provider a board that shows a souvenir is not three
    -- ordinary offers (checked per card below).
    local cards = {}
    for i = 1, 3 do
        local c = ch[i]
        if type(c) ~= "table" then return nil end
        local id, q = c.spellId, c.quality
        if type(id) ~= "number" or id ~= math.floor(id) or id < 1 or id >= math.huge then return nil end
        if type(q) ~= "number" or q ~= math.floor(q) or q < 0 or q > 4 then return nil end
        if memory and c.isGuaranteed then return nil end
        cards[i] = {spellId = id, observedQuality = q, quality = q,
            isFrozen = c.isFrozen and true or false, isCarried = c.isCarried and true or false,
            isGuaranteed = c.isGuaranteed and true or false, justFrozen = c.justFrozen and true or false}
    end
    return cards
end

-- R6: the exact count of one spell in a granted table, or nil when the table is
-- not readable (unreadable is never zero). Shared by the leveling baseline and
-- its post-send check.
ledger.LevelingCountIn = function(granted, spellId)
    if type(granted) ~= "table" then return nil end
    local n = 0
    for _, entries in pairs(granted) do
        if type(entries) == "table" then
            for i = 1, #entries do
                local e = entries[i]
                if type(e) == "table" and tonumber(e.spellId) == spellId then n = n + 1 end
            end
        end
    end
    return n
end

-- R8 (R6-SPEC-03): plain-memory identity of the saved authority the Store
-- reads for this owner (Store.State: NexusDB, db.chars[owner] or the plain-name
-- row of db.chars): the root, its chars table and every row in it, the
-- owner's row, its firstRunWishlist and each loadoutWishlists entry by
-- reference or value, and the kept Saved Build. rawget/next/rawequal only:
-- no metamethod, service or client callout, so it can be compared after the
-- last service read. Fields of the ledger (main-chunk local limit).
ledger.LevelingRootMark = function(owner)
    local root = rawget(_G, "NexusDB")
    local chars = type(root) == "table" and rawget(root, "chars") or nil
    local row, lw, first = nil, nil, nil
    if type(chars) == "table" and type(owner) == "string" then row = rawget(chars, owner) end
    if type(row) == "table" then
        lw = rawget(row, "loadoutWishlists")
        first = rawget(row, "firstRunWishlist")
    end
    local mark = {root = root, chars = chars, row = row, lw = lw, first = first,
        kept = WishlistRoles.keptSavedBuild, rows = {}, slots = {}}
    for _, pair in ipairs({{chars, mark.rows}, {lw, mark.slots}}) do
        if type(pair[1]) == "table" then
            local k, v = next(pair[1])
            while k ~= nil do pair[2][k] = v; k, v = next(pair[1], k) end
        end
    end
    return mark
end
ledger.LevelingRootSame = function(mark, owner)
    if type(mark) ~= "table" then return false end
    local now = ledger.LevelingRootMark(owner)
    for _, f in ipairs({"root", "chars", "row", "lw", "first", "kept"}) do
        if not rawequal(now[f], mark[f]) then return false end
    end
    for _, set in ipairs({"rows", "slots"}) do
        local a, b = mark[set], now[set]
        for k, v in pairs(a) do if not rawequal(b[k], v) then return false end end
        for k, v in pairs(b) do if not rawequal(a[k], v) then return false end end
    end
    return true
end
-- R9 (R8-SPEC-01): the native active slot exactly as ReadSlots reads it
-- (PerkService GetServerActiveSlot, a non-negative integer), or nil when it is
-- not known. The source has no memory mirror of it, so this is a bounded
-- service read, taken at Take entry and once more after raw3 (never in the
-- memory phase). A.Slots is not called: no kept-Saved-Build observation.
ledger.LevelingActiveSlot = function(svc)
    local active = tonumber(svc and SafeCall(svc.GetServerActiveSlot))
    if active ~= nil and active >= 0 and active == math.floor(active) then return active end
    return nil
end

-- `expect` (optional, the leveling pick only): {index=, quality=, verify=}.
-- A.LevelingAdmissionPhase (R6): a memory-only diagnostic naming the current
-- final-admission step, so tests can prove which seam they reached.
-- After this function's own board read, the card must still be at that index
-- with that observed rarity, and verify(board) -- given THIS final board
-- observation, so the caller re-runs its whole-board choice on it -- must
-- answer exactly true; otherwise nothing is sent ("leveling_offer_changed" /
-- "leveling_authority_changed").
function A.Take(spellId, expect)
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    -- Updated client: which provider contract this Take is admitted under,
    -- decided once (field reads only) and used again at the send boundary.
    local memoryContract = ledger.MemoryCardContract()
    -- Leveling pick (R4C): assignment projection revision (every real
    -- assignment setter advances it through MarkWishlistProjectionDirty) and
    -- owner at entry; compared again after the last callback-capable read.
    local projectionMark = wishlistProjectionRevision
    A.LevelingAdmissionPhase = expect ~= nil and "entry" or nil
    local ownerMark = Store and Store.CurrentOwnerKey and Store.CurrentOwnerKey()
    -- R8: the saved root/owner row/association identity at entry (memory only).
    local rootMark = expect ~= nil and ledger.LevelingRootMark(ownerMark) or nil
    -- R9: the native active slot at entry (a service read; nil when unknown).
    local activeMark = expect ~= nil and ledger.LevelingActiveSlot(PS()) or nil
    local allowed, reason = A.OrdinaryBoardAllowed()
    if not allowed then return false, reason end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if A.InFlight() then return false, "in flight" end
    -- Native Select admission: only a readable Perks table whose Select field
    -- is nil admits a Select, checked before the client is called. A flag the
    -- watchdog declared dead is still a set flag (only the whole-loop gate
    -- stops waiting on it), and an unreadable table is not a cleared one.
    -- Nothing is sent and no client field is written.
    local perks = PerksTbl()
    if type(perks) ~= "table" then return false, "the game's selection state cannot be read" end
    if perks.pendingSelectSpellId ~= nil then return false, "a selection is pending in the game" end
    if expect ~= nil then A.LevelingAdmissionPhase = "board" end
    local board = A.Board()
    if not board then return false, "no board" end
    local found, foundIndex = nil, nil
    for i = 1, #board.cards do
        if board.cards[i].spellId == spellId then found = board.cards[i]; foundIndex = i; break end
    end
    if not found then return false, "not on board" end
    do
        local admitted, why = ledger.ChoiceAdmission(PerksTbl(), memoryContract, spellId, "take")
        if not admitted then return false, why end
    end
    local svc = PS()
    -- The count before the Select is sent: the only later proof of its grant
    -- is the mirror rising above this.
    -- The leveling pick takes its own baseline later (R5: no granted read
    -- between its selector observation and its key).
    local baseline = expect == nil and GrantedCountOf(spellId) or 0
    -- R17 (C02): the admitted raw1 strict choice key, hoisted to the Take's own
    -- scope for the final mirror comparison before the Select (nil for an
    -- ordinary Take, which never reads it).
    local choiceMark = nil
    if expect ~= nil then
        if type(expect) ~= "table" then return false, "leveling_offer_changed" end
        -- R5 final admission. Callouts first, in a fixed bounded order (no
        -- loop): raw1 (the selector's actual input, strict whole raw board),
        -- verify (runtime reads), owner identity, granted g1, raw2 == raw1,
        -- granted g2 == g1 (the baseline), Orb gate, live level. Then
        -- memory-only checks. A change made INSIDE the last callouts (g2,
        -- Orb gate, level) to native Orb or level facts is not detectable
        -- from this source; the choice is re-keyed once more at the final
        -- 'mirror' step (R17, C02) immediately before the Select. No atomic
        -- or memory-mirrored native observation exists.
        A.LevelingAdmissionPhase = "raw1"
        local raw1 = svc and SafeCall(svc.GetCurrentChoice)
        local strict1 = ledger.LevelingStrictCards(raw1)
        choiceMark = ledger.LevelingChoiceKey(raw1)
        local chosen = strict1 and strict1[expect.index]
        if not (strict1 and choiceMark and chosen and chosen.spellId == spellId
            and chosen.observedQuality == expect.quality) then
            return false, "leveling_offer_changed"
        end
        if expect.verify ~= nil then
            A.LevelingAdmissionPhase = "verify"
            local okVerify, pass = pcall(expect.verify, {cards = strict1, strictObservation = true})
            if not okVerify or pass ~= true then return false, "leveling_authority_changed" end
        end
        -- Identity is a client callout (UnitName/realm): read here, before
        -- the memory checks that would see what it changed.
        A.LevelingAdmissionPhase = "final_owner"
        if (Store and Store.CurrentOwnerKey and Store.CurrentOwnerKey()) ~= ownerMark then
            return false, "leveling_authority_changed"
        end
        A.LevelingAdmissionPhase = "g1"
        local g1 = svc and SafeCall(svc.GetGrantedPerks)
        if type(g1) ~= "table" then return false, "leveling_authority_changed" end
        local sig1 = GrantedSignature(g1)
        A.LevelingAdmissionPhase = "raw2"
        if ledger.LevelingChoiceKey(svc and SafeCall(svc.GetCurrentChoice)) ~= choiceMark then
            return false, "leveling_offer_changed"
        end
        -- The exact pre-send count: readable, and unchanged across the choice
        -- re-read (nil, non-table, a throw or a drift is never zero).
        A.LevelingAdmissionPhase = "g2"
        local g2 = svc and SafeCall(svc.GetGrantedPerks)
        if type(g2) ~= "table" or GrantedSignature(g2) ~= sig1 then
            return false, "leveling_authority_changed"
        end
        baseline = ledger.LevelingCountIn(g2, spellId)
        -- R6 (R5-SPEC-02): the whole raw choice once more AFTER g2, so a
        -- change made inside the g2 service read refuses before the Select.
        A.LevelingAdmissionPhase = "raw3"
        if ledger.LevelingChoiceKey(svc and SafeCall(svc.GetCurrentChoice)) ~= choiceMark then
            return false, "leveling_offer_changed"
        end
        -- R9 (R8-SPEC-01): the native active slot once more after g2/raw3. A
        -- switch to another Saved Build (for example an assigned slot 2)
        -- since entry, or an unknown slot, refuses: the known-unassigned key
        -- was decided for the entry slot. The kept Saved Build is in rootMark.
        A.LevelingAdmissionPhase = "slot"
        local activeNow = ledger.LevelingActiveSlot(svc)
        if activeMark == nil or activeNow ~= activeMark then
            return false, "leveling_authority_changed"
        end
        -- Cap and Orb authority after every PerkService read.
        A.LevelingAdmissionPhase = "orb"
        if A.OrdinaryBoardAllowed() ~= true then return false, "leveling_authority_changed" end
        A.LevelingAdmissionPhase = "level"
        local liveLevel = A.Level()
        if type(liveLevel) ~= "number" or liveLevel ~= math.floor(liveLevel)
            or liveLevel < 2 or liveLevel > 79 then
            return false, "leveling_authority_changed"
        end
        -- Memory only from here: native pending flag (existing ~= nil
        -- contract, on the CURRENT Perks table), assignment revision,
        -- current-run ownership confirmation, then the runtime's own final
        -- authority (intent, master Auto, mode, pause, world holds).
        A.LevelingAdmissionPhase = "memory"
        local perksNow = PerksTbl()
        if type(perksNow) ~= "table" or perksNow.pendingSelectSpellId ~= nil then
            return false, "leveling_authority_changed"
        end
        if wishlistProjectionRevision ~= projectionMark then
            return false, "leveling_authority_changed"
        end
        -- R8 (R6-SPEC-03): a same-owner NexusDB root, owner row, any chars row,
        -- stored association or kept Saved Build replaced since entry (for
        -- example inside g2, without a setter revision) refuses.
        if not ledger.LevelingRootSame(rootMark, ownerMark) then
            return false, "leveling_authority_changed"
        end
        if ownedConfirmedGeneration ~= ownedGeneration then return false, "leveling_authority_changed" end
        if expect.final ~= nil then
            local okFinal, passFinal = pcall(expect.final)
            if not okFinal or passFinal ~= true then return false, "leveling_authority_changed" end
        end
    end
    -- Final submission boundary: no Pause, nor a Pause and Resume, since entry.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    -- R17 (C02): the LAST memory-only observation before the native Select, after
    -- expect.final and the pause boundary. The strict typed key of the current
    -- `Perks.currentChoice` field (rawget: no metamethod, no service or client
    -- callout; the field the provider publishes wholesale and that
    -- GetCurrentChoice returns by reference) must equal the admitted raw1 key:
    -- a republished table with changed values, an in-place mutation, a cleared
    -- or malformed mirror refuses; a distinct value-identical republication
    -- passes (a value key, never an identity refusal). No callout separates
    -- this read from the Select in this source; no atomic or event-ordering
    -- guarantee is claimed, and nothing is sent on refusal.
    if expect ~= nil then
        A.LevelingAdmissionPhase = "mirror"
        local perksFinal = PerksTbl()
        local mirror = type(perksFinal) == "table" and rawget(perksFinal, "currentChoice") or nil
        if choiceMark == nil or ledger.LevelingChoiceKey(mirror) ~= choiceMark then
            return false, "leveling_offer_changed"
        end
    end
    -- No false attribution: a restored Orb receipt that could count this
    -- Take's gain as its own outcome is kept as history first (memory only).
    if Nexus.OrbRuntime and Nexus.OrbRuntime.HistoryBeforeOrdinaryTake then
        pcall(Nexus.OrbRuntime.HistoryBeforeOrdinaryTake)
    end
    -- Updated client (independent Spec P1): the visible memory card and the
    -- memory authority once more, after every callback above (granted reads,
    -- verify, owner, level, final, pause), from memory only; no callout
    -- separates this read from the Select.
    do
        local perksSend = PerksTbl()
        if type(perksSend) ~= "table" then return false, "the game's selection state cannot be read" end
        local admitted, why = ledger.ChoiceAdmission(perksSend, memoryContract, spellId, "take", true)
        if not admitted then return false, why end
    end
    selfCalling = true
    local ok = svc and SafeCall(svc.SelectPerk, spellId)
    selfCalling = false
    if ok then
        -- ids-only signature: ResolveInFlight records like-for-like whether
        -- the board moved when the latch cleared (a diagnostic fact only)
        inFlightKind, inFlightSig, pendingOwnPick = "select", board.idSignature, spellId
        pendingOwnBaseline = baseline
        -- Its provenance until its exact grant is proven or a run boundary
        -- voids it (selectRecovery). The exact spellId is the tier.
        selectRecovery.ordinal = selectRecovery.ordinal + 1
        selectRecovery.record = { ordinal = selectRecovery.ordinal,
            spellId = spellId, quality = tonumber(found.quality),
            baseline = baseline, count = baseline, run = ownedGeneration,
            level = tonumber(A.Level()) or 0,
            sentAt = GetTime(), phase = "latch", wait = "latch",
            competing = 0, entries = 0, rechecks = 0, early = 0 }
        local sent = PerksTbl()
        selectRecovery.choice = sent and rawget(sent, "currentChoice")
        selectRecovery.record.mixed = sent and sent.pendingBanishIndex ~= nil or nil
        if expect ~= nil then
            -- R6 (R5-SPEC-01): one granted read right after the send. A count
            -- that already differs from the captured baseline cannot be
            -- attributed to this Select (a pre-existing copy hidden from g2
            -- looks the same as an immediate grant): the record is held
            -- ambiguous (existing ConfirmAwaitingGrant rule), never proven,
            -- replayed, cancelled or refunded. An unreadable read sets
            -- `postsend = "unread"`: what it hid stays unattributable, so
            -- ConfirmAwaitingGrant holds it ambiguous too (R11; no later
            -- baseline-equal reply clears it).
            A.LevelingAdmissionPhase = "postsend"
            local now = ledger.LevelingCountIn(svc and SafeCall(svc.GetGrantedPerks), spellId)
            if now == nil then
                selectRecovery.record.postsend = "unread"
            elseif now ~= baseline then
                selectRecovery.record.competing = 1
            end
            A.LevelingAdmissionPhase = nil
        end
        return true
    end
    return false, "refused"
end

function A.Banish(index0)
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    local memoryContract = ledger.MemoryCardContract()
    local allowed, reason = A.OrdinaryBoardAllowed()
    if not allowed then return false, reason end
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "banish")
        if not admitted then return false, why end
    end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if A.InFlight() then return false, "in flight" end
    local board = A.Board()
    if not board then return false, "no board" end
    local card = board.cards[index0 + 1]
    if not card then return false, "no card" end
    if CardBlocked(card) then return false, "blocked card" end
    -- D-ROLL-01: name the client slot this card was projected from by this
    -- mutator's own read above, never a skipped neighbour's. A card A.Board()
    -- did not project has no record and keeps its projected position, which
    -- is its client slot whenever no entry was skipped.
    local slots = ledger.boardSlots
    local slot = slots and slots[card]
    local clientIndex0 = slot and slot - 1 or index0
    local ch = A.Charges()
    if ch.banish <= 0 then return false, "no charges" end
    if ledger.banishThisPush then return false, "one per push" end
    local pe = PE()
    if not (pe and pe.Constants and pe.Constants.ENABLE_BANISH_SYSTEM) then
        return false, "system off"
    end
    local svc = PS()
    -- Final submission boundary: no Pause, nor a Pause and Resume, since entry.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    -- Updated client (independent action review): the whole admission once
    -- more after Charges and every other callout, memory only.
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "banish", true)
        if not admitted then return false, why end
    end
    selfCalling = true
    local ok = svc and SafeCall(svc.BanishPerk, clientIndex0)
    selfCalling = false
    if ok then
        ledger.banish = math.max(0, (ledger.banish or 1) - 1)
        ledger.banishThisPush = true
        inFlightKind, inFlightSig = "banish", board.signature
        return true
    end
    return false, "refused"
end

function A.Reroll()
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    local memoryContract = ledger.MemoryCardContract()
    local allowed, reason = A.OrdinaryBoardAllowed()
    if not allowed then return false, reason end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if A.InFlight() then return false, "in flight" end
    local ch = A.Charges()
    if ch.reroll <= 0 then return false, "no charges" end
    -- Capture raw server-derived run data before the client service call.
    -- Charges() has an optimistic local ledger and cannot confirm a spend.
    local recovery = ledger.rerollRecovery
    local prior = recovery.record
    local priorOutcome = prior and A.RerollOutcome(prior.ordinal) or nil
    local d = RawRunData()
    local used = d and NonNegativeInteger(d.usedRerolls)
    local total = d and NonNegativeInteger(d.totalRerolls)
    local board = A.Board()
    -- Updated client: what a reroll does to the memory card is not stated by
    -- the client source, so Nexus does not reroll a board that shows one, or
    -- one whose memory state is not proven (ChoiceAdmission).
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "reroll")
        if not admitted then return false, why end
    end
    local attributable = used ~= nil and total ~= nil
        and board ~= nil and board.idSignature ~= nil
        -- A prior player/rival reroll can have advanced the board before its
        -- run-data push arrives. Without a request ID, later +1 is ambiguous.
        and recovery.externalEpoch == 0
        and (not prior or (priorOutcome == "proven"
            and used == prior.used + 1 and total == prior.total))
    local svc = PS()
    -- Final submission boundary: no Pause, nor a Pause and Resume, since entry.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    -- Updated client (independent action review): the same admission at the
    -- send boundary, after Charges, RawRunData and Board (whose catalog reads
    -- can run other code), from the raw published choice -- never the flags
    -- the projection copied earlier. Memory only.
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "reroll", true)
        if not admitted then return false, why end
    end
    selfCalling = true
    local ok = svc and SafeCall(svc.RequestReroll)
    selfCalling = false
    if ok then
        recovery.ordinal = recovery.ordinal + 1
        recovery.record = { ordinal = recovery.ordinal,
            runGeneration = ownedGeneration, dataRef = d,
            used = used, total = total,
            boardIdSignature = board and board.idSignature or nil,
            externalEpoch = recovery.externalEpoch,
            attributable = attributable, outcome = "waiting" }
        ledger.reroll = math.max(0, (ledger.reroll or 1) - 1)
        local b = A.Board()
        inFlightKind, inFlightSig = "reroll", b and b.signature or ""
        return true
    end
    return false, "refused"
end

-- Gives up a lone souvenir that the caller decided is not needed, once per
-- draw, by the request the client's own give-up sends (ledger.REVEAL_CODE).
-- `expect.verify()` re-decides on fresh reads (it may call out) and
-- `expect.final()` re-checks the caller's authority from memory; both must
-- return true. Refused (nothing sent) unless: the updated provider, the
-- ordinary gate (specialization, Orb), no pause, nothing in flight, no
-- reveal waiting, the souvenir shown alone and unchanged, no Select or other
-- client action pending, the captured request code, the game's own build
-- does not ask for the souvenir (WantsMoreOfEcho false), the owned Echoes
-- readable, and this draw not already given up. The last checks are memory
-- only, after every callout. A send is never retried, even if it fails.
function A.RevealMemory(spellId, expect)
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    if not ledger.MemoryCardContract() then return false, "the souvenir reveal needs the updated game client" end
    local allowed, reason = A.OrdinaryBoardAllowed()
    if not allowed then return false, reason end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if A.InFlight() then return false, "in flight" end
    if ledger.reveal then return false, "a souvenir reveal is waiting for its reply" end
    if type(expect) ~= "table" or type(expect.verify) ~= "function" or type(expect.final) ~= "function" then
        return false, "the reveal authority is missing"
    end
    local perks = PerksTbl()
    local ch, why = ledger.RevealSnapshot(perks, spellId)
    if not ch then return false, why end
    local svc = PS()
    local wants = svc and rawget(svc, "WantsMoreOfEcho")
    if type(wants) ~= "function" then return false, "the game's own build cannot be read" end
    local okW, wanted = pcall(wants, spellId)
    if not okW or wanted then return false, "the game's own build asks for this souvenir" end
    local granted = ledger.GrantedTotal()
    if granted == nil then return false, "the owned Echoes cannot be read" end
    local rolls = rawget(perks, "pendingRollsCount")
    local key = ledger.RevealKey(perks, ch, granted)
    if not key or ledger.revealDone[key] then return false, "this souvenir was already given up" end
    local okV, pass = pcall(expect.verify)
    if not okV or pass ~= true then return false, "reveal_decision_changed" end
    -- Memory only from here: no callout separates these checks from the send.
    local okF, passF = pcall(expect.final)
    if not okF or passF ~= true then return false, "the reveal authority changed" end
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    if A.InFlight() or ledger.reveal then return false, "in flight" end
    local perksSend = PerksTbl()
    if not rawequal(perksSend, perks) then return false, "the game's selection state changed" end
    local chSend, whySend = ledger.RevealSnapshot(perksSend, spellId)
    if not chSend then return false, whySend end
    if not rawequal(chSend, ch) or rawget(perksSend, "pendingRollsCount") ~= rolls
        or not ledger.MemoryCardContract() then
        return false, "the souvenir changed"
    end
    -- A choice re-published with the same cards keeps the board signature,
    -- so a prepared reveal can reach here on a table the game just parsed.
    if not ledger.ChoiceActionable(ch) then return false, "reveal_not_settled" end
    local send = rawget(PE(), "sendToServer")
    ledger.revealDone[key] = true
    ledger.reveal = { ref = ch, spellId = spellId, rolls = rolls, granted = granted, at = GetTime() }
    inFlightKind, inFlightSig = "reveal", nil
    selfCalling = true
    local ok = pcall(send, ledger.REVEAL_CODE, "")
    selfCalling = false
    if not ok then
        -- Whether anything left is unknown; the draw stays given up here.
        ledger.reveal = nil
        inFlightKind, inFlightSig = nil, nil
        return false, "the souvenir reveal request failed; it is not retried"
    end
    boardDirty = true
    return true
end

-- Session-only, read-only settlement of an own reroll. A fresh server run
-- record with exactly one additional used reroll, a changed offer, a clear
-- client latch, the same run, and no competing reroll are all required. The
-- service supplies no request ID, so uncertain cases stay uncertain; this
-- never sends, refunds, or manufactures a charge.
function A.RerollOutcome(ordinal)
    local recovery = ledger.rerollRecovery
    local own = recovery.record
    if not own or own.ordinal ~= ordinal then return nil end
    if own.outcome ~= "waiting" then return own.outcome end
    if ownedGeneration ~= own.runGeneration then
        own.outcome = "voided"
        return own.outcome
    end
    if not own.attributable or recovery.externalEpoch ~= own.externalEpoch then
        own.outcome = "ambiguous"
        return own.outcome
    end
    local d = RawRunData()
    local used = d and NonNegativeInteger(d.usedRerolls)
    local total = d and NonNegativeInteger(d.totalRerolls)
    if d == own.dataRef or used == nil or total == nil then return "waiting" end
    if total ~= own.total or used < own.used or used > own.used + 1 then
        own.outcome = "ambiguous"
        return own.outcome
    end
    -- Unrelated server refreshes may replace this table before the spend
    -- appears. Do not turn a delayed matching +1 into a permanent failure.
    if used == own.used then return "waiting" end
    local p = PerksTbl()
    local board = A.Board()
    if type(p) ~= "table" or p.pendingReroll ~= nil or not board then
        return "waiting"
    end
    if board.idSignature == own.boardIdSignature then return "waiting" end
    own.outcome = "proven"
    return own.outcome
end

function A.RerollOrdinal()
    local own = ledger.rerollRecovery.record
    return own and own.ordinal or nil
end

-- FreezePerk emits no success signal of its own [mirrors BanishPerk/
-- RequestReroll]; release comes from the pendingFreezeIndex latch via
-- WatchLatches/ResolveInFlight like every other mutator. Never at level
-- 80 (no next board for a freeze to carry into). Never a blocked card.
function A.Freeze(index0)
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    local memoryContract = ledger.MemoryCardContract()
    local allowed, reason = A.OrdinaryBoardAllowed()
    if not allowed then return false, reason end
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "freeze")
        if not admitted then return false, why end
    end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if A.InFlight() then return false, "in flight" end
    if deadLatch.freeze then return false, "freeze dead this session" end
    if (UnitLevel("player") or 0) >= 80 then
        local horizon = A.Horizon()
        if type(horizon) ~= "number" or horizon <= 1 then
            return false, "no trustworthy next board"
        end
    end
    local board = A.Board()
    if not board then return false, "no board" end
    local card = board.cards[index0 + 1]
    if not card then return false, "no card" end
    if CardBlocked(card) then return false, "blocked card" end
    -- D-ROLL-01: the client slot of this card, as in A.Banish.
    local slots = ledger.boardSlots
    local slot = slots and slots[card]
    local clientIndex0 = slot and slot - 1 or index0
    local ch = A.Charges()
    if ch.freeze <= 0 or ch.trustworthy == false then return false, "no charges" end
    local svc = PS()
    -- Final submission boundary: no Pause, nor a Pause and Resume, since entry.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    -- Updated client (independent action review): the whole admission once
    -- more after UnitLevel, Horizon, Board and Charges, memory only.
    do
        local admitted, why = ledger.MutationAdmission(PerksTbl(), memoryContract, "freeze", true)
        if not admitted then return false, why end
    end
    selfCalling = true
    local ok = svc and SafeCall(svc.FreezePerk, clientIndex0)
    selfCalling = false
    if ok then
        ledger.freeze = math.max(0, (ledger.freeze or 1) - 1)
        -- The overlay marks a projected card (A.Board), so it keeps the
        -- projected position, not the client slot.
        selfFreezeSig, selfFreezeIndex = board.signature, index0 + 1
        inFlightKind, inFlightSig = "freeze", board.signature
        return true
    end
    return false, "refused"
end

------------------------------------------------------------------------
-- Build-slot actions (explicit level gates; 3s spacing; observation-verified)
------------------------------------------------------------------------

function A.Activate(slot)
    local orbHeld = A.OrbChangeRefusal()
    if orbHeld then return false, orbHeld end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    local level = UnitLevel("player") or 0
    if level ~= 1 and level ~= 80 then return false, "not level 1/80" end
    if (GetTime() - lastBuildOpAt) < 3 then return false, "spacing" end
    local svc = PS()
    local activate = svc and svc.ActivateServerBuildSlot
    if type(activate) ~= "function" then return false, "refused" end
    orbHeld = A.OrbChangeRefusal(true)
    if orbHeld then return false, orbHeld end
    local ok = SafeCall(activate, slot)
    if ok then
        lastBuildOpAt = GetTime()
        A.RequestSlots()
        return true
    end
    return false, "refused"
end

function A.Save(slot, name)
    local orbHeld = A.OrbChangeRefusal()
    if orbHeld then return false, orbHeld end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if (UnitLevel("player") or 0) ~= 80 then return false, "not level 80" end
    -- Updated client: the service table is present but no longer exports
    -- SaveServerBuildSlot. That absent capability is its own reason
    -- ("save_unavailable"), read once here and never called, so a caller can
    -- tell it from an ordinary refused call ("refused": the function exists
    -- and declined or failed, or no service table is loaded yet) and from
    -- spacing. Nothing is sent and no spacing window is started.
    local svc = PS()
    local saveFn = svc and svc.SaveServerBuildSlot
    if type(svc) == "table" and saveFn == nil then return false, "save_unavailable" end
    if (GetTime() - lastBuildOpAt) < 3 then return false, "spacing" end
    orbHeld = A.OrbChangeRefusal(true)
    if orbHeld then return false, orbHeld end
    local ok = svc and SafeCall(saveFn, slot, name)
    if ok then lastBuildOpAt = GetTime(); return true end
    return false, "refused"
end

-- Writes an arbitrary echo list to a DESIGNED build slot -- i.e. the
-- wishlist itself, not a rolled loadout snapshot. Confirmed via /wr
-- sniff (2026-07-24): two independent real captures (a community-loadout
-- import and a raw ImportEchoLoadout string import) both called
-- UploadServerBuildSlot(0, name, echoes) with slot 0, regardless of
-- source -- strong evidence slot 0 is a fixed sentinel for "the designed
-- wishlist slot", distinct from the 1..maxSlots loadout snapshot range.
-- echoes: array of { spellId=n, quality=n, stacks=n } -- exactly the
-- shape both captures showed. No level gate (unlike Save, which is
-- level-80-only for rolled loadouts) -- designing a wishlist isn't tied
-- to being at cap. Same spacing guard as Save/Activate.
-- What the slot service shows at a server Wishlist slot, as one comparable
-- string: the name and the content (WishlistIdentity: Echo id and total copies,
-- the same identity every Wishlist candidate carries). The mirror exposes no
-- revision of a slot, so this is the strongest identity that can be observed
-- there. It is never proof of identity: a match means no contradiction was
-- seen, and an absent, empty or unreadable row has no token at all.
local function ServerSlotToken(name, echoes)
    local key = WishlistIdentity(echoes)
    if not key then return nil end
    return tostring(name or "") .. "\n" .. key
end

function A.ServerWishlistSlotToken(slot)
    slot = PositiveInteger(slot)
    local slots = slot and A.Slots()
    local row = slots and slots.bySlot and slots.bySlot[slot]
    if type(row) ~= "table" then return nil end
    -- A.Slots() flags a source it could not read in full (a sparse list, an
    -- entry without a readable id or count) and still projects the entries it
    -- could read. Those survivors are not the row: no token.
    if row.roleSourceValid == false then return nil end
    return ServerSlotToken(row.name, row.echoes)
end

-- The token the slot will show once the server holds this upload.
function A.ServerWishlistTokenFor(name, echoes)
    return ServerSlotToken(tostring(name or "Nexus"), echoes)
end

-- Slot 0 creates a new Wishlist and its destination is never checked. Any slot
-- above 0 replaces an EXISTING server Wishlist, so (updated client) it is sent
-- only when the current slot list shows that row in full and the row refuses
-- no Echo: an unreadable list, a missing row or a row read only in part is
-- "stale_slot", and a row with refusals (or an incoming refused entry) is
-- "refused_entries"; nothing is sent and the spacing clock does not start.
-- `expected` (optional): a set of tokens an editor accepts for that existing
-- slot. The slot is read again immediately before the host call; a slot that
-- shows anything else is refused ("stale_slot") and nothing is sent. A caller
-- that passes no set is checked only as above.
function A.UploadWishlist(slot, name, echoes, expected)
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    local orbHeld = A.OrbChangeRefusal()
    if orbHeld then return false, orbHeld end
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    if type(echoes) ~= "table" or #echoes == 0 then return false, "no echoes" end
    if (GetTime() - lastBuildOpAt) < 3 then return false, "spacing" end
    local svc = PS()
    local clean, bySpell, total = {}, {}, 0
    local catalog = A.Catalog and A.Catalog()
    for i = 1, #echoes do
        local e = echoes[i]
        -- Updated client: a refused Echo (avoid) cannot travel in this upload,
        -- which sends every entry as wanted. Refused; nothing is sent.
        if type(e) == "table" and e.avoid ~= nil and e.avoid ~= false then
            return false, "refused_entries"
        end
        local id = type(e) == "table" and tonumber(e.spellId)
        local copies = type(e) == "table" and tonumber(e.stacks or 1)
        if not id or id <= 0 or id == math.huge or id ~= math.floor(id)
            or not copies or copies < 1 or copies == math.huge or copies ~= math.floor(copies) then
            return false, "invalid exact Echo target"
        end
        local row = catalog and catalog.rows and catalog.rows[id]
        local quality = tonumber(row and row.quality) or tonumber(e.quality) or 0
        if quality < 0 or quality > 4 or quality ~= math.floor(quality) then
            return false, "invalid quality"
        end
        if e.quality ~= nil and tonumber(e.quality) ~= quality then
            return false, "Echo quality does not match its exact ID"
        end
        local prior = bySpell[id]
        if prior and prior.quality ~= quality then return false, "conflicting quality" end
        local count = (prior and prior.stacks or 0) + copies
        if row and count > math.max(1, tonumber(row.maxStack) or 1) then
            return false, "too many copies of one Echo"
        end
        bySpell[id] = {spellId=id,quality=quality,stacks=count}
        total=total+copies
        if total > 79 then return false, "ordinary Wishlist exceeds 79 copies" end
    end
    for _, e in pairs(bySpell) do clean[#clean + 1] = e end
    table.sort(clean, function(a, b) return a.spellId < b.spellId end)
    if #clean == 0 then return false, "no valid echoes" end
    -- Updated client (independent Spec P1): an existing server Wishlist is
    -- replaced only when its current row is read in full. An unreadable slot
    -- list (nil, a throw, a non-table), a missing row or a row that could not
    -- be read in full is "stale_slot"; a row that refuses Echoes is
    -- "refused_entries" (this upload would erase the refusals). Nothing is sent.
    if (tonumber(slot) or 0) > 0 then
        local okSlots, current = pcall(A.Slots)
        local rows = okSlots and type(current) == "table" and current.bySlot or nil
        local row = type(rows) == "table" and rows[tonumber(slot)] or nil
        if type(row) ~= "table" then return false, "stale_slot" end
        if type(row.refused) == "table" and #row.refused > 0 then return false, "refused_entries" end
        if row.roleSourceValid == false then return false, "stale_slot" end
    end
    if type(expected) == "table" and (tonumber(slot) or 0) > 0 then
        local current = A.ServerWishlistSlotToken(slot)
        if current == nil or not expected[current] then return false, "stale_slot" end
    end
    -- The one native call of an upload. A falsy return is the host's own
    -- refusal: nothing was sent, and the caller may try again. A raise inside
    -- the host function is not a refusal: the host may have sent the change
    -- before it failed, so the outcome is unknown ("host_error"); the caller
    -- must not repeat it blindly. Either way the spacing clock and the slot
    -- list are treated as after a send. (Only this call; SafeCall is unchanged.)
    local upload = svc and svc.UploadServerBuildSlot
    if type(upload) ~= "function" then return false, "refused" end
    -- Final boundary: the catalog and slot reads above can run other code, and
    -- so can the Orb ask, so it is checked on both sides of that ask. A pause
    -- seen before it leaves a restored Orb receipt as it was.
    local function paused()
        return Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
            or Nexus.SessionPause.Status().epoch ~= pauseMark)
    end
    if paused() then return false, "Nexus paused for this session" end
    orbHeld = A.OrbChangeRefusal(true)
    if orbHeld then return false, orbHeld end
    if paused() then return false, "Nexus paused for this session" end
    local called, ok = pcall(upload, tonumber(slot) or 0, tostring(name or "Nexus"), clean)
    if not called then
        lastBuildOpAt = GetTime()
        A.RequestSlots()
        return false, "host_error"
    end
    if ok then
        lastBuildOpAt = GetTime()
        -- the slot cache is now stale; re-request like Save/seed does
        A.RequestSlots()
        return true
    end
    return false, "refused"
end

------------------------------------------------------------------------
-- Locked Echo write path (LockPerk/UnlockPerk) -- confirmed live via
-- /nexus sniff, 2026-08-01: manually locking an Echo in the character
-- progression UI calls LockPerk(spellId) then RequestGrantedPerks();
-- unlocking calls UnlockPerk(spellId) the same way. Independent
-- throttle from lastBuildOpAt -- locking is a separate, more
-- consequential action and gets its own conservative spacing rather
-- than competing with wishlist saves for the same window.
------------------------------------------------------------------------

-- Both directions go through one sender, so each refusal is stated once and
-- a lock and an unlock share one spacing window. `action` is the Perk
-- service's own name for the request.
do
    local lastLockOpAt = -10

    local function ChangeLock(action, spellId)
        local orbHeld = A.OrbChangeRefusal()
        if orbHeld then return false, orbHeld end
        if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
        spellId = tonumber(spellId)
        if not spellId then return false, "invalid spellId" end
        if (GetTime() - lastLockOpAt) < 3 then return false, "spacing" end
        local svc = PS()
        local change = svc and svc[action]
        if type(change) ~= "function" then return false, "refused" end
        orbHeld = A.OrbChangeRefusal(true)
        if orbHeld then return false, orbHeld end
        local ok = SafeCall(change, spellId)
        if ok then
            lastLockOpAt = GetTime()
            lockedProjectionRevision = lockedProjectionRevision + 1
            -- A synchronous callback may have paused the session: the accepted
            -- action stands, only this new ownership read is not sent.
            if svc and svc.RequestGrantedPerks and not (Nexus.SessionPause and Nexus.SessionPause.IsPaused()) then SafeCall(svc.RequestGrantedPerks) end
            return true
        end
        return false, "refused"
    end

    function A.LockPerk(spellId) return ChangeLock("LockPerk", spellId) end
    function A.UnlockPerk(spellId) return ChangeLock("UnlockPerk", spellId) end
end

------------------------------------------------------------------------
-- Solo picker + rival detection
------------------------------------------------------------------------

function A.SetSoloPicker()
    -- Session pause transitions at admission (issue #171): a Pause, or a Pause
    -- and Resume, inside a later callback is seen even when it is over.
    local pauseMark = Nexus.SessionPause and Nexus.SessionPause.Status().epoch or 0
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false, "Nexus paused for this session" end
    local opt = OptSvc()
    if not (opt and opt.SetSetting and opt.GetSetting) then return false end
    local cur = SafeCall(function() return opt:GetSetting("autoAcceptLoadoutEchoes") end)
    -- The read above can run other code: no lease and no option change after
    -- a Pause (or a Pause and Resume) it raised.
    if Nexus.SessionPause and (Nexus.SessionPause.IsPaused()
        or Nexus.SessionPause.Status().epoch ~= pauseMark) then return false, "Nexus paused for this session" end
    if cur then
        UpdateStoreState(function(state)
            if state.priorAutoAccept == nil then state.priorAutoAccept = true end
        end)
        pcall(function() opt:SetSetting("autoAcceptLoadoutEchoes", false) end)
        return true, "disabled"
    end
    return true, "already off"
end

function A.AutoAcceptOn()
    local opt = OptSvc()
    if not (opt and opt.GetSetting) then return false end
    return SafeCall(function() return opt:GetSetting("autoAcceptLoadoutEchoes") end)
        and true or false
end

function A.RestoreAutoAccept()
    if A.DIAGNOSTIC_PASSIVE then return false, "internal.6 passive diagnostic: write blocked" end
    local st = Store and Store.State()
    local opt = OptSvc()
    if st and st.priorAutoAccept and opt and opt.SetSetting then
        pcall(function() opt:SetSetting("autoAcceptLoadoutEchoes", true) end)
        UpdateStoreState(function(state) state.priorAutoAccept = nil end)
        return true
    end
    return false
end

function A.RivalDetected()
    -- Another loaded picker may own the same server action latches, so
    -- automation pauses while one is loaded. The addon name and slash-command
    -- key below belong to a separately distributed picker: they are exact
    -- compatibility detection keys, not Nexus names (THIRD_PARTY.md).
    -- Read IsAddOnLoaded from _G each call so tests can replace the global.
    local isAddOnLoaded = _G.IsAddOnLoaded
    return _G.EchoOptimizer ~= nil
        or (type(isAddOnLoaded) == "function" and isAddOnLoaded("LoadoutPilot"))
        or (type(SlashCmdList) == "table" and type(SlashCmdList.LOADOUTPILOT) == "function")
end

------------------------------------------------------------------------
-- Misc reads
------------------------------------------------------------------------

function A.Level() return UnitLevel("player") or 0 end

-- A new Echo run is authoritative only after this session has observed the
-- previous run at level 80 and then observes a live lower level -- or, while
-- an own Select is unresolved, a live level below the one it was sent at. An
-- accepted death resets the character to level 1 at any level, and the client
-- itself starts a new run at any level drop (perks_service.lua,
-- GetPerkPicksMade). Death, a loading screen or time is not a drop. The sticky
-- generation survives event coalescing until AutomationRuntime consumes it;
-- PLAYER_LEVEL_UP arguments are deliberately not trusted as live state.
local function ObserveRunBoundary()
    local level = tonumber(A.Level())
    if not level or level ~= math.floor(level) or level < 1 or level > 80 then
        return false
    end
    if level == 80 then
        levelBurstStatus.runBoundaryArmed = true
        return false
    end
    local own = selectRecovery.record
    if not levelBurstStatus.runBoundaryArmed then
        -- Once: the record stays until the runtime consumes the generation.
        if not own or own.runEnded or level >= own.level then return false end
        own.runEnded = true
    end
    levelBurstStatus.runBoundaryArmed = false
    levelBurstStatus.runBoundaryGeneration =
        levelBurstStatus.runBoundaryGeneration + 1
    boardDirty = true
    return true
end

function A.Horizon()
    -- GetPendingRollsCount has PERSISTENT SIDE EFFECTS at level<=1 /
    -- loading screens (pick-counter reset, char-key latch): call guarded.
    if not pewDone then return nil end
    if (tonumber(UnitLevel("player")) or 0) < 2 then return nil end
    local svc = PS()
    local n = svc and SafeCall(svc.GetPendingRollsCount)
    if type(n) ~= "number" then return nil end
    return n
end

function A.ExternalActionSeen()
    local v = externalActionSeen
    externalActionSeen = false
    return v
end

function A.OwnedSyncInfo()
    return { requestedAt = ownedRequestAt, retries = ownedRetries }
end

-- Read-only diagnostics for the support report: a new table of scalars on
-- each call. ownedGeneration/ownedConfirmed/ownedArmed/ownedRetries are the
-- CURRENT generation facts. Every other key is a SAMPLE: the last normal
-- Owned() (owned*) or LockedOwned() (locked*) evaluation, each with its own
-- observed flag, time and age. This reads module locals and GetTime() only: no
-- getter, request, counter, revision, confirmation or dirty flag. A sample's
-- age is the time of that read, not proof of a fresh server response.
function A.OwnershipTrustView()
    local now = DiagnosticTime()
    local function age(at)
        if not now or type(at) ~= "number" then return nil end
        -- GetTime() counts milliseconds; half of one keeps float noise in the
        -- subtraction from costing a whole second.
        local seconds = math.floor(now - at + 0.0005)
        if seconds ~= seconds or seconds < 0 or seconds >= math.huge then return nil end
        return seconds
    end
    local view = {
        ownedGeneration = ownedGeneration,
        ownedConfirmed = ownedConfirmedGeneration == ownedGeneration,
        ownedArmed = ownedRequestGeneration == ownedGeneration,
        ownedRetries = ownedRetries,
        ownedObserved = ownedSample.observed == true,
        lockedObserved = lockedSample.observed == true,
    }
    if view.ownedObserved then
        view.ownedAt = ownedSample.at
        view.ownedAge = age(ownedSample.at)
        view.ownedSampledGeneration = ownedSample.generation
        view.ownedSampledConfirmed = ownedSample.confirmed
        view.ownedSynced = ownedSample.synced
        view.ownedFresh = ownedSample.fresh
        view.ownedGhost = ownedSample.ghost
        view.ownedDistinct = ownedSample.distinct
        view.ownedTotal = ownedSample.total
    end
    if view.lockedObserved then
        view.lockedAt = lockedSample.at
        view.lockedAge = age(lockedSample.at)
        view.lockedSynced = lockedSample.synced
        view.lockedCopies = lockedSample.copies
        view.lockedRejection = lockedSample.rejection
        view.lockedRawType = lockedSample.rawType
        view.lockedSerial = lockedSample.serial
    end
    return view
end

-- Read-only diagnostics for the support report: the shape record of the last
-- normal LockedOwned() read that refused a table (LockedShape), as a new
-- table on each call whose row list and rows are new tables too. This reads
-- module locals and GetTime() only, like OwnershipTrustView. `current` and
-- `laterReads` compare that read's serial with the last locked sample's: a
-- later read is no proof that the source changed, and a generation is
-- context, never a rule for locked ownership.
function A.LockedShapeView()
    local view = { observed = false, currentGeneration = ownedGeneration }
    local last = LockedShape.last
    if not last then return view end
    view.observed = true
    view.serial, view.at, view.sampledGeneration = last.serial, last.at, last.generation
    view.first, view.copies, view.ids = last.first, last.copies, last.ids
    view.status, view.rows = last.status, last.rows
    local now = DiagnosticTime()
    if now and type(last.at) == "number" then
        -- As in OwnershipTrustView: half a millisecond absorbs float noise.
        local seconds = math.floor(now - last.at + 0.0005)
        if seconds >= 0 and seconds < math.huge then view.age = seconds end
    end
    if type(lockedSample.serial) == "number" then
        view.laterReads = lockedSample.serial - last.serial
        view.current = view.laterReads == 0
    end
    local rows, flat = {}, last.row
    for i = 1, last.rows do
        local base = (i - 1) * 7
        rows[i] = { p = flat[base + 1], k = flat[base + 2], c = flat[base + 3],
            n = flat[base + 4], im = flat[base + 5], cm = flat[base + 6],
            e = flat[base + 7] }
    end
    view.row = rows
    return view
end

function A.UnlockedSlots()
    local svc = PS()
    return tonumber(svc and SafeCall(svc.GetServerUnlockedSlots)) or 0
end

------------------------------------------------------------------------
-- Hooks + events + poll
------------------------------------------------------------------------

-- Project Ebonhold replaces its Echo tables on routine server replies. Raw
-- identity is therefore not change evidence. These exact canonical snapshots
-- are built only for a received Echo notification or the five-second
-- AutomationRuntime fallback -- never for an ordinary 0.2-second Poll.
local ECHO_FIELDS = {"slots", "granted", "locked", "discovery", "activeSlot"}

local function EchoReason(value)
    value = tostring(value or "")
    if #value > 96 then value = value:sub(1, 96) end
    echoStatus.lastReason = value
end

local function FiniteNumber(value)
    return type(value) == "number" and value == value
        and value < math.huge and value > -math.huge
end

local function NumberPart(value)
    if not FiniteNumber(value) then return nil end
    return string.format("%.17g", value)
end

local function IntegerAtLeast(value, minimum)
    return FiniteNumber(value) and value == math.floor(value)
        and value >= (minimum or 0)
end

local function DenseArrayLength(values, label)
    if type(values) ~= "table" then return nil, label .. ":not-table" end
    local count, maximum = 0, 0
    for key in pairs(values) do
        if type(key) ~= "number" or not IntegerAtLeast(key, 1) then
            return nil, label .. ":key"
        end
        count = count + 1
        if key > maximum then maximum = key end
    end
    if count ~= maximum then return nil, label .. ":sparse" end
    return maximum
end

local function TextPart(value)
    if value == nil then return "0:" end
    local kind = type(value)
    if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
        return nil
    end
    local text = tostring(value)
    return tostring(#text) .. ":" .. text
end

local function CountsFingerprint(counts)
    local ids = {}
    for id in pairs(counts or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = {}
    for i = 1, #ids do
        parts[i] = tostring(ids[i]) .. ":" .. tostring(counts[ids[i]])
    end
    return table.concat(parts, ",")
end

local function SlotsFingerprint(raw, maxSlots)
    if raw == nil then return "nil" end
    if type(raw) ~= "table" then return nil, "slots:not-table" end
    local maxPart = NumberPart(maxSlots)
    if not maxPart then return nil, "slots:max" end
    local rows, seenSlots = {}, {}
    for slotKey, row in pairs(raw) do
        local slot = tonumber(slotKey)
        if not IntegerAtLeast(slot, 1)
            or seenSlots[slot] or type(row) ~= "table" then
            return nil, "slots:row"
        end
        seenSlots[slot] = true
        local name = TextPart(row.name or "")
        if not name then return nil, "slots:name" end
        if row.verified ~= nil and type(row.verified) ~= "boolean" then
            return nil, "slots:verified"
        end
        local echoes = row.echoes
        if echoes ~= nil and type(echoes) ~= "table" then
            return nil, "slots:echoes"
        end
        local echoCount, echoCountError =
            DenseArrayLength(echoes or {}, "slots:echoes")
        if not echoCount then return nil, echoCountError end
        local echoParts = {}
        for i = 1, echoCount do
            local entry = echoes[i]
            local spellId = type(entry) == "table"
                and tonumber(entry.spellId) or nil
            local stacks = type(entry) == "table"
                and (tonumber(entry.stacks) or 1) or nil
            local idPart, stackPart = NumberPart(spellId), NumberPart(stacks)
            if not idPart or not stackPart or not IntegerAtLeast(spellId, 1)
                or not IntegerAtLeast(stacks, 1)
                or (entry.locked ~= nil and type(entry.locked) ~= "boolean")
                or (entry.avoid ~= nil and type(entry.avoid) ~= "boolean") then
                return nil, "slots:echo"
            end
            local lockPart = entry.locked == nil and "?"
                or (entry.locked and "1" or "0")
            -- Updated client: a Wishlist row's refused Echo (avoid). An entry
            -- without the field keeps its earlier fingerprint exactly.
            local parts = {idPart, stackPart, lockPart}
            if entry.avoid ~= nil then parts[4] = entry.avoid and "A" or "a" end
            echoParts[#echoParts + 1] = table.concat(parts, ":")
        end
        table.sort(echoParts)
        rows[#rows + 1] = table.concat({
            NumberPart(slot), name, row.verified and "1" or "0",
            table.concat(echoParts, ","),
        }, "|")
    end
    table.sort(rows)
    return maxPart .. ";" .. table.concat(rows, ";")
end

local function GrantedFingerprint(raw, catalog)
    if raw == nil then return "nil" end
    if type(raw) ~= "table" then return nil, "granted:not-table" end
    local counts = {}
    for groupName, entries in pairs(raw) do
        if type(groupName) ~= "string" or groupName == ""
            or type(entries) ~= "table" then
            return nil, "granted:entries"
        end
        local entryCount, entryCountError =
            DenseArrayLength(entries, "granted:entries")
        if not entryCount then return nil, entryCountError end
        for i = 1, entryCount do
            local entry = entries[i]
            local spellId = type(entry) == "table"
                and tonumber(entry.spellId) or nil
            if not IntegerAtLeast(spellId, 1) then
                return nil, "granted:entry"
            end
            if type(catalog) == "table" and type(catalog.rows) == "table"
                and catalog.rows[spellId] then
                counts[spellId] = (counts[spellId] or 0) + 1
            end
        end
    end
    return CountsFingerprint(counts)
end

-- The occupied records are part of the locked state: the same per-spell
-- copies held in another partition of records occupy other slots. The
-- records are compared as a sorted multiset, so read order is no change. The
-- capacity the records were held to is part of it too: it decides trust.
local function LockedFingerprint(raw, capacity)
    if raw == nil then return "nil" end
    if type(raw) ~= "table" then return nil, "locked:not-table" end
    local ok, counts, valid, _, occupied, records = pcall(ReadLockedPerks, raw,
        nil, LockedReadLimits(capacity))
    if not ok or type(counts) ~= "table" or not valid then
        return nil, "locked:read"
    end
    for spellId, count in pairs(counts) do
        if not IntegerAtLeast(spellId, 1) or not IntegerAtLeast(count, 1) then
            return nil, "locked:value"
        end
    end
    local parts = {}
    for i = 1, #records do
        parts[i] = tostring(records[i].spellId) .. "x" .. tostring(records[i].stacks)
    end
    table.sort(parts)
    return CountsFingerprint(counts) .. "|records:" .. tostring(occupied)
        .. ":" .. table.concat(parts, ",")
        .. "|capacity:" .. tostring(capacity or "unknown")
end

local function DiscoveryFingerprint(raw, catalog)
    if raw == nil then return "nil" end
    if type(raw) ~= "table" then return nil, "discovery:not-table" end
    local discovered = {}
    for key, marker in pairs(raw) do
        local spellId
        if type(key) == "number" then
            spellId = key
        elseif type(key) == "string" and key:match("^[1-9][0-9]*$") then
            spellId = tonumber(key)
        end
        if not FiniteNumber(spellId) or spellId <= 0
            or spellId ~= math.floor(spellId)
            or (type(marker) == "boolean" and marker ~= true)
            or (type(marker) ~= "boolean" and not FiniteNumber(marker)) then
            return nil, "discovery:key"
        end
        if type(catalog) == "table" and type(catalog.rows) == "table"
            and catalog.rows[spellId] then
            if discovered[spellId] then return nil, "discovery:duplicate" end
            discovered[spellId] = 1
        end
    end
    return CountsFingerprint(discovered)
end

local function DisabledFingerprint(svc, catalog)
    if not (type(catalog) == "table" and type(catalog.levers) == "table") then
        return "unavailable"
    end
    if not (svc and type(svc.IsTomeEchoDisabled) == "function") then
        return nil, "disabled:unavailable"
    end
    local disabled = {}
    for lever, row in pairs(catalog.levers) do
        local leverId = tonumber(lever)
        if not IntegerAtLeast(leverId, 1) or type(row) ~= "table"
            or type(row.members) ~= "table" then
            return nil, "disabled:lever"
        end
        for i = 1, #row.members do
            local spellId = tonumber(row.members[i])
            if not IntegerAtLeast(spellId, 1) then return nil, "disabled:member" end
            local ok, value = pcall(svc.IsTomeEchoDisabled, spellId)
            if not ok then return nil, "disabled:read" end
            if type(value) ~= "boolean" then return nil, "disabled:value" end
            if value then disabled[leverId] = 1; break end
        end
    end
    return CountsFingerprint(disabled)
end

local function ServiceRead(svc, name, optional)
    local fn = svc and svc[name]
    if type(fn) ~= "function" then
        if optional then return true, nil end
        return false, nil, name .. ":unavailable"
    end
    local ok, value = pcall(fn)
    if not ok then return false, nil, name .. ":error" end
    return true, value
end

-- A field the strict check refused is not accepted. Its snapshot value reads
-- "rejected", the reason, and how the raw source reads now -- never the last
-- accepted fingerprint, so a rejected mirror is not presented as an unchanged
-- one. That raw reading is change evidence only: the field's generation moves
-- when its source moves (into, within and out of rejection) and stays put
-- while identical rejections repeat. Nothing takes ownership, confirmation,
-- roles or slots from it; every reader still uses its own getter and rules.
-- The reading is bounded WHILE it is made: keys are counted as they are
-- collected (nothing over the limit is sorted), a string is measured before it
-- is copied, and the size is checked before every append. A source deeper than
-- RAW_SHAPE_DEPTH, with more than RAW_SHAPE_ENTRIES tables, keys and values,
-- larger than RAW_SHAPE_BYTES, holding one string longer than
-- RAW_SHAPE_SCALAR_BYTES, or containing a cycle reads "unreadable" as a whole.
-- That reading does not track further change until the source is back within
-- the limits. Supported mirrors are well inside them (a 15-row, 85-Echo slot
-- mirror reads about 73 KB in about 13000 entries).
-- Keys: a raw source can be rejected precisely because its keys are malformed,
-- so each key is checked as it is collected, before it is stored, compared or
-- converted. Only primitive keys are read: a finite number, a string of at most
-- RAW_SHAPE_SCALAR_BYTES, a boolean. Any other key (table, function, userdata,
-- thread) or an infinite number reads "unreadable" for the whole field. No key
-- is ever passed to tostring, so no source metamethod runs, and the comparator
-- only orders primitives: booleans (false before true), numbers, strings.
local RAW_SHAPE_DEPTH, RAW_SHAPE_ENTRIES = 8, 20000
local RAW_SHAPE_BYTES, RAW_SHAPE_SCALAR_BYTES = 262144, 1024
local RAW_SHAPE_UNREADABLE = "unreadable"
local RAW_SHAPE_KEY_RANK = { boolean = 1, number = 2, string = 3 }

local function RawShapeKeyLess(a, b)
    local ra, rb = RAW_SHAPE_KEY_RANK[type(a)], RAW_SHAPE_KEY_RANK[type(b)]
    if ra ~= rb then return ra < rb end
    if ra == 1 then return a == false and b == true end
    return a < b
end

local function RawShape(value)
    local parts, count, bytes, entries, open = {}, 0, 0, 0, {}
    local function Over() error(RAW_SHAPE_UNREADABLE, 0) end
    local function Add(text)
        bytes = bytes + #text
        if bytes > RAW_SHAPE_BYTES then Over() end
        count = count + 1
        parts[count] = text
    end
    local function Walk(v, depth)
        entries = entries + 1
        if entries > RAW_SHAPE_ENTRIES then Over() end
        local kind = type(v)
        if kind == "table" then
            if depth > RAW_SHAPE_DEPTH or open[v] then Over() end
            open[v] = true
            local keys, n = {}, 0
            for k in next, v do
                local keyKind = type(k)
                if keyKind == "string" then
                    if #k > RAW_SHAPE_SCALAR_BYTES then Over() end
                elseif keyKind == "number" then
                    if k ~= k or k == math.huge or k == -math.huge then Over() end
                elseif keyKind ~= "boolean" then
                    Over()
                end
                n = n + 1
                if entries + n > RAW_SHAPE_ENTRIES then Over() end
                keys[n] = k
            end
            table.sort(keys, RawShapeKeyLess)
            Add("{")
            for i = 1, n do
                Walk(keys[i], depth + 1); Add("=")
                Walk(rawget(v, keys[i]), depth + 1); Add(";")
            end
            Add("}")
            open[v] = nil
        elseif kind == "string" then
            local size = #v
            if size > RAW_SHAPE_SCALAR_BYTES
                or bytes + size + 12 > RAW_SHAPE_BYTES then Over() end
            Add(TextPart(v))
        elseif kind == "number" then Add(NumberPart(v) or tostring(v))
        elseif kind == "boolean" then Add(v and "T" or "F")
        else Add(kind) end
    end
    if not pcall(Walk, value, 0) then return RAW_SHAPE_UNREADABLE end
    return table.concat(parts)
end

-- What IsTomeEchoDisabled answers for every lever member, as plain text: the
-- raw reading of a rejected lever part (change evidence only, as above).
local function DisabledAnswers(svc, catalog)
    local out = {}
    if type(catalog) ~= "table" or type(catalog.levers) ~= "table"
        or not (svc and type(svc.IsTomeEchoDisabled) == "function") then
        return out
    end
    for lever, row in pairs(catalog.levers) do
        local members = type(row) == "table" and type(row.members) == "table"
            and row.members or {}
        local answers = {}
        for i = 1, #members do
            local ok, value = pcall(svc.IsTomeEchoDisabled, members[i])
            answers[i] = ok and tostring(value) or "error"
        end
        out[tostring(lever)] = answers
    end
    return out
end

-- Every field is checked on its own: one rejected field no longer holds back
-- the others (it used to fail the whole capture before any generation moved,
-- freezing every generation-keyed reader on its last accepted reading).
-- Returns the snapshot, the active slot number (0 when unknown) and the
-- rejected fields (field -> reason).
local function CaptureEchoSnapshot()
    local svc = PS()
    if not svc then
        return {
            slots="unavailable", granted="unavailable", locked="unavailable",
            discovery="unavailable", activeSlot=0,
        }, 0, {}
    end
    local rejected = {}
    local function Rejected(field, reason, raw)
        reason = tostring(reason or (field .. ":malformed"))
        rejected[field] = rejected[field] or reason
        if type(raw) == "function" then
            local okRaw, value = pcall(raw)
            raw = okRaw and value or nil
        end
        return "rejected:" .. reason .. "|raw:" .. RawShape(raw), false
    end
    local function Accept(field, raw, readError, check, ...)
        if readError then return Rejected(field, readError, raw) end
        local okCheck, sig, why = pcall(check, ...)
        if okCheck and type(sig) == "string" then return sig, true end
        return Rejected(field, okCheck and why or (field .. ":error"), raw)
    end
    local okSlots, rawSlots, slotsError = ServiceRead(svc, "GetServerBuildSlots")
    local okMax, maxSlots, maxError = ServiceRead(svc, "GetServerMaxSlots", true)
    local okActive, rawActive, activeError = ServiceRead(svc, "GetServerActiveSlot")
    local okGranted, granted, grantedError = ServiceRead(svc, "GetGrantedPerks")
    local okLocked, locked, lockedError = ServiceRead(svc, "GetLockedPerks")
    local okDiscovered, discovered, discoveredError =
        ServiceRead(svc, "GetDiscoveredEchoes")
    local okCatalog, catalog = pcall(A.Catalog)
    local catalogError = not okCatalog and "disabled:catalog" or nil
    if not okCatalog then catalog = nil end

    if okMax then
        maxSlots = maxSlots == nil and 5 or tonumber(maxSlots)
        if not IntegerAtLeast(maxSlots, 1) then okMax, maxError = false, "echo:scalar" end
    end
    local slotsSig = Accept("slots", rawSlots,
        (not okSlots and slotsError) or (not okMax and maxError) or nil,
        SlotsFingerprint, rawSlots, maxSlots)

    local activeSlot, activeField = 0, nil
    -- Presentation only (echoKnownness): raw nil stays 0 in the field, but
    -- only an accepted value that was read is a known active slot (ReadSlots).
    local activeKnown = false
    if okActive then
        local value = rawActive == nil and 0 or tonumber(rawActive)
        if IntegerAtLeast(value, 0) then activeSlot, activeField = value, value end
        activeKnown = rawActive ~= nil and activeField ~= nil
    end
    if activeField == nil then
        activeField = Rejected("activeSlot",
            okActive and "echo:scalar" or activeError, rawActive)
    end

    local grantedSig, grantedAccepted = Accept("granted", granted,
        (not okGranted and grantedError) or catalogError,
        GrantedFingerprint, granted, catalog)
    local lockedSig = Accept("locked", locked, not okLocked and lockedError or nil,
        LockedFingerprint, locked, A.MaxPermanentEchoes())
    local discoveredSig = Accept("discovery", discovered,
        (not okDiscovered and discoveredError) or catalogError,
        DiscoveryFingerprint, discovered, catalog)
    local disabledSig = Accept("discovery",
        function() return DisabledAnswers(svc, catalog) end, catalogError,
        DisabledFingerprint, svc, catalog)

    -- Confirmation is semantic state too: a fresh confirmed-empty response
    -- must invalidate a cached unsynced projection even with equal contents.
    -- Only an accepted granted mirror can confirm; a rejected one confirms
    -- nothing here and keeps the current confirmation state as it is.
    local confirmation = ownedConfirmedGeneration == ownedGeneration
    if grantedAccepted then
        local distinct = 0
        if type(granted) == "table" then
            local seen = {}
            for _, entries in pairs(granted) do
                if type(entries) == "table" then
                    for i = 1, #entries do
                        local id = type(entries[i]) == "table" and tonumber(entries[i].spellId)
                        if id and catalog and catalog.rows[id] and not seen[id] then
                            seen[id], distinct = true, distinct + 1
                        end
                    end
                end
            end
        end
        local fresh = ownedRequestGeneration == ownedGeneration and type(granted) == "table"
            and (granted ~= ownedBaselineRef or GrantedSignature(granted) ~= ownedBaselineSig)
        if not (A.Level() <= 1 and distinct >= GHOST_OWNED)
            and (fresh or (ownedGeneration == 0 and distinct > 0)) then
            if not confirmation then
                ownedConfirmedGeneration = ownedGeneration
                ownedProjectionRevision = ownedProjectionRevision + 1
                dataDirty = true
            end
            ownedSeen, confirmation = true, true
        end
    end
    return {
        slots=slotsSig,
        granted=grantedSig .. "|confirmation:" .. tostring(ownedGeneration)
            .. ":" .. (confirmation and "ready" or "pending"),
        locked=lockedSig,
        discovery=discoveredSig .. "|" .. disabledSig,
        activeSlot=activeField,
    }, activeSlot, rejected, activeKnown
end

local function RefreshEchoAssociations()
    if Nexus.JournalTab and Nexus.JournalTab.RefreshAssociations then
        echoStatus.associationRefreshes = echoStatus.associationRefreshes + 1
        pcall(Nexus.JournalTab.RefreshAssociations)
    end
end

-- The character a display reuse record belongs to; nil when unreadable.
local function DisplayReuseGUID()
    if type(UnitGUID) ~= "function" then return nil end
    local ok, guid = pcall(UnitGUID, "player")
    return ok and guid or nil
end

-- `display` is true only for a display-only read (A.EchoActiveSlotGeneration).
-- Every other caller passes nothing and keeps the identical-time rule only.
local function ReconcileEchoState(markDirty, source, display)
    local hadPending = echoNotificationPending
    echoNotificationPending = false
    echoStatus.reconciliations = echoStatus.reconciliations + 1
    local now = GetTime and GetTime() or 0
    if not markDirty and not hadPending and echoSnapshot
        and echoVerifiedAt == now then
        echoStatus.cacheHits = echoStatus.cacheHits + 1
        echoStatus.equivalentFallbacks = echoStatus.equivalentFallbacks + 1
        EchoReason(tostring(source or "reconcile") .. ":cached")
        return true, false
    end
    -- Display-only reuse: the last clean display scan stands for less than
    -- ECHO_DISPLAY_REUSE_SECONDS, with no dirty or forced request, no pending
    -- notification, no scan since it, and the same ProjectEbonhold table,
    -- PerkService reference and character. It moves no generation and claims
    -- no new verification (echoVerifiedAt stays at that scan).
    local reuse = echoDisplayReuse
    if display == true and not markDirty and not hadPending and echoSnapshot
        and reuse and echoVerifiedAt == reuse.at
        and now - reuse.at >= 0 and now - reuse.at < ECHO_DISPLAY_REUSE_SECONDS
        and PE() == reuse.pe and PS() == reuse.svc
        and DisplayReuseGUID() == reuse.guid then
        echoStatus.cacheHits = echoStatus.cacheHits + 1
        EchoReason(tostring(source or "reconcile") .. ":display-reused")
        return true, false
    end
    echoDisplayReuse = nil
    local displayPE, displaySvc, displayGUID
    if display == true then
        displayPE, displaySvc, displayGUID = PE(), PS(), DisplayReuseGUID()
    end
    echoStatus.scans = echoStatus.scans + 1
    local ok, snapshot, activeSlot, rejected, activeKnown =
        pcall(CaptureEchoSnapshot)
    if not ok or type(snapshot) ~= "table" then
        -- An internal error of the capture itself (every field check is
        -- protected): nothing was read, so nothing is claimed either way.
        echoStatus.failures = echoStatus.failures + 1
        EchoReason("failure:" .. tostring(ok and "capture" or snapshot))
        return false, false
    end
    -- Presentation only (echoKnownness): a change of the active slot's
    -- knownness since the last capture, which the activeSlot field (raw nil
    -- kept as 0) cannot show. No dirty mark, field generation, status count
    -- or result changes here.
    activeKnown = activeKnown == true
    local knownness = echoGenerations.knownness
    if knownness.known ~= nil and knownness.known ~= activeKnown then
        knownness.generation = knownness.generation + 1
    end
    knownness.known = activeKnown
    -- The strict check's current verdict, field by field: rejected fields are
    -- reported as such (failures counts scans that rejected any field).
    echoRejected = {}
    local rejectedParts = {}
    for _, field in ipairs(ECHO_FIELDS) do
        local reason = type(rejected) == "table" and rejected[field] or nil
        if reason then
            echoRejected[field] = reason
            rejectedParts[#rejectedParts + 1] = field .. "=" .. tostring(reason)
        end
    end
    local rejectedText = ""
    if #rejectedParts > 0 then
        echoStatus.failures = echoStatus.failures + 1
        rejectedText = ";failure:" .. table.concat(rejectedParts, ",")
    end
    -- Only a clean display scan may be reused: a PerkService and a character
    -- were present, and no field was rejected. A failed capture (above), an
    -- unavailable snapshot or any rejected field leaves the record cleared.
    if display == true and displaySvc and displayGUID ~= nil
        and #rejectedParts == 0 then
        echoDisplayReuse = {
            at=now, pe=displayPE, svc=displaySvc, guid=displayGUID,
        }
    end
    if not echoSnapshot then
        echoSnapshot, echoActiveSlot = snapshot, activeSlot or 0
        echoVerifiedAt = now
        EchoReason(tostring(source or "baseline") .. ":baseline" .. rejectedText)
        return true, false
    end

    local changed, changedNames = {}, {}
    for _, field in ipairs(ECHO_FIELDS) do
        if echoSnapshot[field] ~= snapshot[field] then
            changed[field] = true
            changedNames[#changedNames + 1] = field
            echoGenerations[field] = echoGenerations[field] + 1
            echoStatus.fieldChanges[field] = echoStatus.fieldChanges[field] + 1
        end
    end
    echoSnapshot, echoActiveSlot = snapshot, activeSlot or 0
    echoVerifiedAt = now
    if #changedNames == 0 then
        if source == "notification" then
            echoStatus.equivalentNotifications =
                echoStatus.equivalentNotifications + 1
        else
            echoStatus.equivalentFallbacks = echoStatus.equivalentFallbacks + 1
        end
        EchoReason(tostring(source or "reconcile") .. ":equivalent" .. rejectedText)
        return true, false
    end

    echoStatus.semanticChanges = echoStatus.semanticChanges + 1
    -- A notification belongs to the change it announced, whichever reader
    -- reconciles it first: a non-dirty reader (the Orb read context) that took
    -- a pending notification keeps its dirty marking, as the poll would have.
    if markDirty or hadPending then
        if changed.slots or changed.activeSlot then
            slotsDirty = true
            echoStatus.dirtyReasons.slots = echoStatus.dirtyReasons.slots + 1
        end
        if changed.granted or changed.locked or changed.discovery then
            dataDirty = true
            echoStatus.dirtyReasons.data = echoStatus.dirtyReasons.data + 1
        end
    end
    if changed.slots or changed.activeSlot or changed.locked then
        RefreshWishlistEvidenceTransitions()
        RefreshEchoAssociations()
    end
    -- Tome states (discovery carries the disabled reading) and the target
    -- (slots, active slot) feed the Journal tome rows. Mark only; no read.
    if changed.discovery or changed.slots or changed.activeSlot then
        local journal = Nexus.JournalTab
        if journal and type(journal.Invalidate) == "function" then pcall(journal.Invalidate) end
    end
    EchoReason(tostring(source or "reconcile") .. ":" .. table.concat(changedNames, ",")
        .. rejectedText)
    return true, true
end

-- Keep the same reconciliation function and arguments. The disabled branch
-- reads no diagnostic clocks/heap and does not cache or suppress fresh reads.
do
    local reconcile = ReconcileEchoState
    ReconcileEchoState = function(...)
        local performance = Nexus.Performance
        if performance and type(performance.MeasureDiagnostic) == "function" then
            return performance.MeasureDiagnostic("echo.reconcile", reconcile, ...)
        end
        return reconcile(...)
    end
end

local function ReconcilePendingEchoState()
    if echoNotificationPending then
        return ReconcileEchoState(true, "notification")
    end
    return true, false
end

-- Rare Tome of Echo items use the stock bind-on-use popup. Pause only
-- Nexus's automatic ToggleTomeEcho traffic while that confirmation is visible
-- and for a settling window after it closes. The popup remains stock-owned;
-- inspection below is read-only. Carried bag copies are NOT a pause reason:
-- lever arming uses the Perk service's ToggleTomeEcho (a service
-- call), so an inventory "Tome of Echo" would otherwise block level-1 wishlist
-- enable/disable forever whenever one sits in bags.
--
-- Transaction boundary: the 0.2s Poll sample of StaticPopup visibility alone
-- can miss a fast bind confirm (open+accept between polls). Native bind
-- events and a StaticPopup_Show hook start the settle window immediately so
-- a skipped sample cannot leave ToggleTomeEcho running through the confirm.
local BIND_SETTLE_SECONDS = 20
local bindBoundaryInstalled = false

local function IsBindConfirmation(which, popupText)
    local key = tostring(which or ""):upper()
    local lower = tostring(popupText or ""):lower()
    if key:find("BIND", 1, true) then return true end
    return lower:find("using this item will bind it to you", 1, true) ~= nil
end

local function HoldTomeMutations()
    tomeMutationPausedUntil = math.max(tomeMutationPausedUntil,
        (GetTime() or 0) + BIND_SETTLE_SECONDS)
end

local function InstallBindTransactionBoundary()
    if bindBoundaryInstalled then return end
    bindBoundaryInstalled = true
    -- Instant edge when the client requests bind confirmation. Cover the
    -- common 3.3.5 names; pcall so a missing USE_BIND_CONFIRM does not fault.
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function()
        HoldTomeMutations()
    end)
    local events = {
        "EQUIP_BIND_CONFIRM",
        "AUTOEQUIP_BIND_CONFIRM",
        "LOOT_BIND_CONFIRM",
        "USE_BIND_CONFIRM",
    }
    for i = 1, #events do
        pcall(frame.RegisterEvent, frame, events[i])
    end
    -- USE_BIND (Tome of Echo bag use) is often StaticPopup-only with no
    -- dedicated event on 3.3.5. Hook Show so the settle window starts the
    -- instant the dialog appears, before the next Poll sample.
    if type(hooksecurefunc) == "function" then
        hooksecurefunc("StaticPopup_Show", function(which)
            if IsBindConfirmation(which, nil) then
                HoldTomeMutations()
            end
        end)
    end
end

local function VisibleBindConfirmation()
    for i = 1, 4 do
        local frame = _G["StaticPopup" .. i]
        -- IsShown ignores hidden ancestors. A retained popup beneath a hidden
        -- parent must not keep renewing a supposedly visible confirmation.
        -- Keep the conservative legacy check if visibility is unavailable.
        if frame and frame.IsShown and frame:IsShown()
            and (not frame.IsVisible or frame:IsVisible()) then
            local popupText = frame.text and frame.text.GetText
                and frame.text:GetText() or nil
            if IsBindConfirmation(frame.which, popupText) then return true end
        end
    end
    return false
end

function A.TomeMutationPaused()
    InstallBindTransactionBoundary()
    local source
    if VisibleBindConfirmation() then
        source = "popup"
        HoldTomeMutations()
    end
    local now = GetTime() or 0
    local paused = now < tomeMutationPausedUntil
    A.TomeObservationPause(source or (paused and "settling" or "clear"),
        math.max(0, tomeMutationPausedUntil - now))
    return paused
end

local function InstallHooks()
    -- Bind settle must arm before the first 0.2s Poll sample; PE hooks below
    -- may still be absent on early PEW, but StaticPopup/events are client-local.
    InstallBindTransactionBoundary()
    local pe = PE()
    if not pe then return end
    if pe.PerkUI and type(pe.PerkUI.Show) == "function"
        and not uiHooksInstalled.Show then
        hooksecurefunc(pe.PerkUI, "Show", function()
            pcall(function()
                projectionStatus.board.notifications =
                    projectionStatus.board.notifications + 1
                boardNotificationPending = true
            end)
        end)
        uiHooksInstalled.Show = true
    end
    if pe.PerkUI and type(pe.PerkUI.UpdateSinglePerk) == "function"
        and not uiHooksInstalled.UpdateSinglePerk then
        hooksecurefunc(pe.PerkUI, "UpdateSinglePerk", function()
            pcall(function()
                projectionStatus.board.notifications =
                    projectionStatus.board.notifications + 1
                boardNotificationPending = true
            end)
        end)
        uiHooksInstalled.UpdateSinglePerk = true
    end
    if pe.PerkUI and type(pe.PerkUI.ResetSelection) == "function"
        and not uiHooksInstalled.ResetSelection then
        hooksecurefunc(pe.PerkUI, "ResetSelection", function()
            pcall(selectRecovery.NoteResult, "refused", PerksTbl())
        end)
        uiHooksInstalled.ResetSelection = true
    end
    if pe.EchoJournal and type(pe.EchoJournal.NotifyNewEcho) == "function"
        and not uiHooksInstalled.NotifyNewEcho then
        hooksecurefunc(pe.EchoJournal, "NotifyNewEcho", function()
            pcall(selectRecovery.ListAccepted)
            pcall(selectRecovery.NoteResult, "accepted", PerksTbl())
        end)
        uiHooksInstalled.NotifyNewEcho = true
    end
    if pe.EchoJournal and type(pe.EchoJournal.OnDataChanged) == "function"
        and not uiHooksInstalled.OnDataChanged then
        hooksecurefunc(pe.EchoJournal, "OnDataChanged", function()
            pcall(function()
                echoStatus.notifications = echoStatus.notifications + 1
                echoNotificationPending = true
            end)
        end)
        uiHooksInstalled.OnDataChanged = true
    end
    local svc = PS()
    if not svc then return end
    if type(svc.SelectPerk) == "function"
        and not serviceHooksInstalled.SelectPerk then
        hooksecurefunc(svc, "SelectPerk", function(arg1)
            pcall(function()
                boardDirty = true
                -- An outside Select of the own unresolved Select's spell, or
                -- one whose spell cannot be read, also while that one is in
                -- flight. This post-hook cannot see whether the client
                -- accepted it, so one later rise can no longer be attributed
                -- to the own Select alone (ConfirmAwaitingGrant).
                local own = not selfCalling and selectRecovery.record
                if own then
                    local id = tonumber(arg1)
                    if id == nil or id == own.spellId then
                        own.competing = (own.competing or 0) + 1
                    else
                        -- Its flag set now means the own result already came
                        -- unread: the next result is not the own Select's.
                        local p = PerksTbl()
                        if p and tonumber(p.pendingSelectSpellId) == id then own.mixed = true end
                    end
                end
                -- A call that is not the adapter's own (selfCalling) is the
                -- player's input: the user-acting pause and the decision-log
                -- entry. Not while the adapter's own action is in flight --
                -- except an own Select held past its watchdog, whose marker
                -- the watchdog used to release here (the same rule in the
                -- three hooks below). Input never ends or settles the
                -- unresolved Select; the competing count above is separate.
                if not selfCalling and (not inFlightKind
                    or (inFlightKind == "select" and deadLatch.select)) then
                    externalActionSeen = true
                    ownedProjectionRevision = ownedProjectionRevision + 1
                    A._lastUserAction = { kind = "SelectPerk",
                        arg = tonumber(arg1), t = GetTime() }
                end
            end)
        end)
        serviceHooksInstalled.SelectPerk = true
    end
    if type(svc.BanishPerk) == "function"
        and not serviceHooksInstalled.BanishPerk then
        hooksecurefunc(svc, "BanishPerk", function(arg1)
            pcall(function()
                boardDirty = true
                -- Only a Banish the client sent gets an answer.
                local own, p = selectRecovery.record, PerksTbl()
                if own and p and p.pendingBanishIndex ~= nil then own.mixed = true end
                if not selfCalling and (not inFlightKind
                    or (inFlightKind == "select" and deadLatch.select)) then
                    externalActionSeen = true
                    A._lastUserAction = { kind = "BanishPerk",
                        arg = tonumber(arg1), t = GetTime() }
                end
            end)
        end)
        serviceHooksInstalled.BanishPerk = true
    end
    if type(svc.FreezePerk) == "function"
        and not serviceHooksInstalled.FreezePerk then
        hooksecurefunc(svc, "FreezePerk", function(arg1)
            pcall(function()
                boardDirty = true
                if not selfCalling and (not inFlightKind
                    or (inFlightKind == "select" and deadLatch.select)) then
                    externalActionSeen = true
                    A._lastUserAction = { kind = "FreezePerk",
                        arg = tonumber(arg1), t = GetTime() }
                end
            end)
        end)
        serviceHooksInstalled.FreezePerk = true
    end
    if type(svc.RequestReroll) == "function"
        and not serviceHooksInstalled.RequestReroll then
        hooksecurefunc(svc, "RequestReroll", function()
            pcall(function()
                boardDirty = true
                if not selfCalling then
                    ledger.rerollRecovery.externalEpoch =
                        ledger.rerollRecovery.externalEpoch + 1
                    externalActionSeen = true
                    A._lastUserAction = { kind = "RequestReroll",
                        t = GetTime() }
                end
            end)
        end)
        serviceHooksInstalled.RequestReroll = true
    end
end

-- Read-only. True while a client notification that the next Poll reconciles has
-- arrived: a board was shown or updated, or Echo data changed. These are set by the
-- client's own presentation of a server reply, not by this addon's sends. Changes no
-- state; the Poll still does all reading, confirming and holding.
function A.NotificationPending()
    return boardNotificationPending or echoNotificationPending
end

function A.ConsumeDirty()
    local b, s, d, static = boardDirty, slotsDirty, dataDirty, staticDirty
    local levelEvents = levelBurstStatus.pending
    if b then
        local svc = PS()
        local signature = BoardFingerprint(
            svc and SafeCall(svc.GetCurrentChoice))
        if signature ~= nil then lastBoardSig = signature end
    end
    -- A failure above leaves the pending burst intact for the next pump. Only
    -- a fully successful consume acknowledges it and publishes the current
    -- authoritative level snapshot.
    if levelEvents > 0 then
        local observedLevel = tonumber(A.Level()) or 0
        levelBurstStatus.pending = 0
        levelBurstStatus.lastLevel = observedLevel
    end
    boardDirty, slotsDirty, dataDirty, staticDirty = false, false, false, false
    -- Trailing scalar revisions are consumed only by AutomationRuntime. They
    -- keep the established three dirty returns intact and allocate no table on
    -- the direct 0.2-second poll path.
    return b, s, d, nil,
        echoGenerations.slots, echoGenerations.activeSlot,
        echoGenerations.granted, ownedProjectionRevision,
        echoGenerations.locked, lockedProjectionRevision,
        echoGenerations.discovery, leverProjectionRevision,
        static, levelEvents, levelBurstStatus.runBoundaryGeneration
end

function A.RecordLevelBurstPump(eventCount, recomputes, renders, actions)
    eventCount = math.max(0, math.floor(tonumber(eventCount) or 0))
    if eventCount == 0 then return false end
    recomputes = math.max(0, math.floor(tonumber(recomputes) or 0))
    renders = math.max(0, math.floor(tonumber(renders) or 0))
    actions = math.max(0, math.floor(tonumber(actions) or 0))
    local work = recomputes + renders + actions
    levelBurstStatus.pumps = levelBurstStatus.pumps + 1
    levelBurstStatus.recomputes = levelBurstStatus.recomputes + recomputes
    levelBurstStatus.renders = levelBurstStatus.renders + renders
    levelBurstStatus.actions = levelBurstStatus.actions + actions
    levelBurstStatus.lastEvents = eventCount
    levelBurstStatus.lastWorkPerPump = work
    if work > levelBurstStatus.maxWorkPerPump then
        levelBurstStatus.maxWorkPerPump = work
    end
    return true
end

function A.LevelBurstStats()
    return {
        events=levelBurstStatus.events,
        bursts=levelBurstStatus.bursts,
        coalesced=levelBurstStatus.coalesced,
        pending=levelBurstStatus.pending,
        queueHighWater=levelBurstStatus.queueHighWater,
        pumps=levelBurstStatus.pumps,
        recomputes=levelBurstStatus.recomputes,
        renders=levelBurstStatus.renders,
        actions=levelBurstStatus.actions,
        lastEvents=levelBurstStatus.lastEvents,
        lastLevel=levelBurstStatus.lastLevel,
        lastWorkPerPump=levelBurstStatus.lastWorkPerPump,
        maxWorkPerPump=levelBurstStatus.maxWorkPerPump,
        runBoundaryArmed=levelBurstStatus.runBoundaryArmed,
        runBoundaryGeneration=levelBurstStatus.runBoundaryGeneration,
    }
end

function A.TomeMutationResumeAt()
    local now = GetTime and GetTime() or 0
    return tomeMutationPausedUntil > now and tomeMutationPausedUntil or nil
end

function A.EchoReconcileStats()
    local out = {
        slotRequests=echoStatus.slotRequests,
        notifications=echoStatus.notifications,
        reconciliations=echoStatus.reconciliations,
        scans=echoStatus.scans,
        cacheHits=echoStatus.cacheHits,
        equivalentNotifications=echoStatus.equivalentNotifications,
        equivalentFallbacks=echoStatus.equivalentFallbacks,
        semanticChanges=echoStatus.semanticChanges,
        failures=echoStatus.failures,
        associationRefreshes=echoStatus.associationRefreshes,
        lastReason=echoStatus.lastReason,
        generations={},fieldChanges={},dirtyReasons={},projections={},
        -- Fields the strict check rejected at the last scan (field -> reason).
        rejected={},
    }
    for _, field in ipairs(ECHO_FIELDS) do
        out.generations[field] = echoGenerations[field]
        out.fieldChanges[field] = echoStatus.fieldChanges[field]
        out.rejected[field] = echoRejected[field]
    end
    out.dirtyReasons.slots = echoStatus.dirtyReasons.slots
    out.dirtyReasons.data = echoStatus.dirtyReasons.data
    for name, source in pairs(projectionStatus) do
        local copy = {}
        for field, value in pairs(source) do copy[field] = value end
        out.projections[name] = copy
    end
    return out
end

-- Allocation-free semantic revisions for the Wishlist overlay. These expose
-- only bounded scalar generations; the overlay still acquires all represented
-- data through the established defensive GameAdapter getters.
function A.PresentationRevisions()
    local catalogRevision = catalogStatus.rebuilds or 0
    local revisions = Nexus and Nexus.Revisions
    if revisions and type(revisions.Get) == "function" then
        catalogRevision = revisions.Get(revisions.CATALOG_CHANGED)
            or catalogRevision
    end
    -- The active value adds the presentation-only knownness count
    -- (echoKnownness.generation). Both only grow, so the sum changes exactly
    -- when either does, and it equals the activeSlot generation while the
    -- knownness has never changed.
    return echoGenerations.slots,
        echoGenerations.activeSlot + echoGenerations.knownness.generation,
        echoGenerations.granted, ownedProjectionRevision,
        wishlistProjectionRevision, catalogRevision,
        echoGenerations.locked, lockedProjectionRevision,
        echoGenerations.discovery, leverProjectionRevision,
        (A.Level() <= 1) and 1 or 0
end

-- The fallback calls this only every five seconds (and when a real full step
-- captures its new baseline). It may therefore perform a complete semantic
-- verification without adding that work to the direct 0.2-second Poll path.
function A.AutomationSignature()
    local svc = PS()
    local echoOk = ReconcileEchoState(false, "fallback")
    if not echoOk then return nil end
    -- MASTER-RC-001. These signature fields are IDENTITY SENTINELS: the
    -- fallback comparator tests them with a raw `~=` (SameFallbackSignature in
    -- core/AutomationRuntime.lua), and their meaning is "was the character
    -- state replaced underneath us". That only works against a stable
    -- reference. Store.State() now returns a per-content defensive snapshot
    -- whose object identity changes on every content change, so reading the
    -- sentinel from it made the five-second fallback fire on ordinary content
    -- edits it was never meant to react to -- measured as one extra
    -- post-expiry AutoLock evaluation.
    --
    -- The live row is what the sentinel always meant, so it is read through the
    -- owner's read-only entry: it changes nothing, invalidates nothing and,
    -- unlike a no-op mutator through UpdateStateV1, compares nothing (that
    -- comparison walked the whole row every five seconds).
    local _, state = UpdateStoreState(nil, true)
    if type(state) ~= "table" then state = nil end
    local settings = Store and Store.Settings and Store.Settings() or nil
    local associations = type(state) == "table" and state.loadoutWishlists or nil
    return {
        service=svc,
        level=UnitLevel and UnitLevel("player") or 0,
        slots=echoGenerations.slots,
        activeSlot=echoGenerations.activeSlot,
        granted=echoGenerations.granted,
        locked=echoGenerations.locked,
        discovery=echoGenerations.discovery,
        -- Bind-popup only (same rule as TomeMutationPaused): bag copies of a
        -- Tome of Echo must not flip the five-second automation signature.
        tomeSafety=VisibleBindConfirmation() and true or false,
        state=state,
        settings=settings,
        associations=associations,
        association=type(associations) == "table"
            and associations[echoActiveSlot] or nil,
        firstRun=type(state) == "table" and state.firstRunWishlist or nil,
    }
end

-- The Orb read path reads the game state several times a second and keeps
-- only the Echo reconciliation and its active-slot generation. It runs the
-- same reconciliation as AutomationSignature, and nothing of the rest of that
-- five-second check (the character-row comparison through the Store mutation
-- entry, the bind-popup tome-safety probe, the settings), whose results it
-- discarded.
--
-- Display-only opt-in (NX-02): only the boolean `true` (the Orb display read,
-- OrbAdapter O.Read("display")) may reuse the last clean display scan for less
-- than ECHO_DISPLAY_REUSE_SECONDS (see ReconcileEchoState). Every other value
-- (none, a number of any size or sign, NaN, infinity, a string, a table) is
-- not an opt-in: the call reconciles as before, with no caller window. A
-- generation returned through reuse is the one of that scan: retained and
-- NON-AUTHORITATIVE. No action, recovery or ownership decision may use it;
-- those read through calls with no argument, which stay fresh in every frame.
-- While only display reads run, an unnotified change reaches the Echo
-- generations (and their HUD, overlay, Journal and automation readers) up to
-- ECHO_DISPLAY_REUSE_SECONDS later than a per-refresh scan would show it.
function A.EchoActiveSlotGeneration(display)
    local echoOk
    if display == true then
        echoOk = ReconcileEchoState(false, "fallback", true)
    else
        echoOk = ReconcileEchoState(false, "fallback")
    end
    if not echoOk then return nil end
    -- An active slot the strict check rejected is unknown: no generation is
    -- handed out for it, as when the whole reconciliation failed.
    if echoRejected.activeSlot then return nil end
    return echoGenerations.activeSlot
end

-- Manual-training capture: returns and clears the last user-clicked
-- action (SelectPerk/BanishPerk/FreezePerk/RequestReroll + its argument).
function A.ConsumeUserAction()
    local ua = A._lastUserAction
    A._lastUserAction = nil
    return ua
end

function A.Init(cb, store)
    callbacks = cb or {}
    Store = store
    InstallHooks()
    ReconcileEchoState(false, "init")
    lastAutoAcceptState = A.AutoAcceptOn()
    lastRivalState = A.RivalDetected()
    local scheduler = Nexus and Nexus.Scheduler
    if scheduler and scheduler.IsInitialized and scheduler.IsInitialized()
        and type(scheduler.Every) == "function" then
        local scheduled = scheduler.Every("catalog.source-check",
            CATALOG_CHECK_INTERVAL, function() catalogVerify.Start() end)
        catalogStatus.scheduled = scheduled == true
    end
end

function A.OnEvent(event)
    if event == "PLAYER_ENTERING_WORLD" then
        pewDone = true
        boundaryAt = GetTime()
        ObserveRunBoundary()
        InstallHooks()
        A.RequestGranted()
        boardDirty, slotsDirty = true, true
        -- An own Select still unresolved at a world entry keeps its
        -- provenance (an entry is not its result); the entry is counted and
        -- starts a new early recheck burst after the settle (A.RecheckSelect).
        local own = selectRecovery.record
        if own then own.entries, own.early = own.entries + 1, 0 end
    elseif event == "PLAYER_LEVEL_UP" then
        ObserveRunBoundary()
        levelBurstStatus.events = levelBurstStatus.events + 1
        if levelBurstStatus.pending == 0 then
            levelBurstStatus.bursts = levelBurstStatus.bursts + 1
        else
            levelBurstStatus.coalesced = levelBurstStatus.coalesced + 1
        end
        levelBurstStatus.pending = levelBurstStatus.pending + 1
        if levelBurstStatus.pending > levelBurstStatus.queueHighWater then
            levelBurstStatus.queueHighWater = levelBurstStatus.pending
        end
        boardDirty = true
    end
end

-- Persist the content identity of a legacy Saved Build assignment: a bare
-- designed-slot number (1.0.5) or a table with a slot and no content key. The
-- resolver only recognizes them; Store.State() is a detached copy, so an
-- identity assigned there never reached saved data and a recycled server slot
-- then captured the association. This is not a getter. Like
-- ReconcileTomePending it runs from the poll, enters the mutation entry only
-- when a legacy shape is present, and tries again only when the slot mirror
-- has changed. It upgrades only what the live mirror shows at that slot now
-- (the resolver's own validation), checks inside the transaction that each
-- record is still the legacy shape it read (a newer explicit choice is never
-- overwritten), stamps no assignment id, and leaves first-run, locked designs
-- and every other record alone. The identity it records is the occupant of the
-- slot at that first contact; it cannot know whether the slot was reused before.
-- A table that carries its own contents or assignment id is not touched.
-- Evidence it will not write from: a slot row A.Slots() could only partly read
-- (roleSourceValid == false: the readable entries are not the row), a store
-- that cannot write durably right now (UpdateStateV1 then succeeds on a
-- transient row), or a write that did not reach the authoritative row. None of
-- those counts as an attempt: the legacy record is left as it was and the
-- upgrade is tried again after LEGACY_ASSIGNMENT_RETRY seconds, so a later
-- complete row or a store that became ready resolves it.
local legacyAssignmentsChecked = nil
local legacyAssignmentsRetryAt = 0
local LEGACY_ASSIGNMENT_RETRY = 5

local function LegacyAssignmentSlot(saved)
    if type(saved) == "number" or type(saved) == "string" then
        return tonumber(saved)
    end
    -- A table with its own contents or assignment id (a plan saved before
    -- content keys) already carries an identity of its own; it is not a bare
    -- slot reference and is left alone.
    if type(saved) == "table" and saved.key == nil
        and saved.echoes == nil and saved.assignmentId == nil then
        return tonumber(saved.slot)
    end
    return nil
end

local function ReconcileLegacyAssignments()
    if A.DIAGNOSTIC_PASSIVE then return end
    local st = Store and Store.State and Store.State()
    local links = st and st.loadoutWishlists
    if type(links) ~= "table" then return end
    -- The attempt is keyed on the slot mirror's generation and on WHICH legacy
    -- records exist: a record that appears later (a Restore) is tried at once,
    -- not only after the mirror next changes.
    local parts = legacyPartsScratch
    for i = #parts, 1, -1 do parts[i] = nil end
    for index, saved in pairs(links) do
        local wanted = LegacyAssignmentSlot(saved)
        if wanted then parts[#parts + 1] = tostring(index) .. ":" .. tostring(wanted) end
    end
    if #parts == 0 then
        legacyAssignmentsChecked = nil
        legacyAssignmentsRetryAt = 0
        return
    end
    table.sort(parts)
    local gate = tostring(Store and Store.CurrentOwnerKey and Store.CurrentOwnerKey())
        .. "|" .. tostring(NexusDB) .. "|" .. tostring(echoGenerations.slots)
        .. "|" .. table.concat(parts, ",")
    if legacyAssignmentsChecked == gate then return end
    local now = GetTime() or 0
    if now < legacyAssignmentsRetryAt then return end
    -- UpdateStateV1 falls back to a transient row (and still returns true) while
    -- the store cannot write the character's row durably; that is not a write.
    if Store and type(Store.StateWriteStatus) == "function" then
        local status = Store.StateWriteStatus()
        if type(status) ~= "table" or status.mode ~= "durable" then
            legacyAssignmentsRetryAt = now + LEGACY_ASSIGNMENT_RETRY
            return
        end
    end
    local slots = A.Slots()
    if not slots then return end
    local live = LiveWishlistCandidates(slots)
    local plan, incomplete = legacyPlanScratch, false
    for i = #plan, 1, -1 do plan[i] = nil end
    for index, saved in pairs(links) do
        local wanted = LegacyAssignmentSlot(saved)
        if wanted then
            -- The referenced row is inspected first, not only the candidates
            -- built from it: a row A.Slots() could not read (wholly or in part)
            -- yields no candidate, or one of survivors, and neither is proof of
            -- what the slot holds.
            local row = slots.bySlot and slots.bySlot[wanted]
            -- readComplete, not roleSourceValid: a row whose only "invalid"
            -- part is a well-formed refusal is read in full; its candidate
            -- holds only the wanted Echoes (a refusal is never a target), and
            -- uploads over it stay refused (refused_entries).
            if type(row) == "table" and row.readComplete == false then
                incomplete = true
            else
                for _, c in ipairs(live) do
                    if tonumber(c.slot) == wanted then
                        if type(c.key) ~= "string" or c.key == "" then
                            incomplete = true
                        else
                            -- Plan rows are rare (only while the gate is open);
                            -- recycling the row tables would need stable keys.
                            plan[#plan + 1] = {index = index, wanted = wanted,
                                slot = c.slot, key = c.key, name = c.name}
                        end
                        break
                    end
                end
            end
        end
    end
    -- Absence is only evidence while the slot mirror itself is accepted by the
    -- strict echo check: a change after that bumps the slots generation and
    -- changes the gate. Before the first snapshot, or while the slots field is
    -- rejected (e.g. another row is malformed), a record that found no slot is
    -- retried after the delay instead of being certified.
    local settled = not incomplete and echoSnapshot ~= nil
        and echoRejected.slots == nil
    if #plan == 0 then
        if settled then
            legacyAssignmentsChecked = gate
        else
            legacyAssignmentsRetryAt = now + LEGACY_ASSIGNMENT_RETRY
        end
        return
    end
    local ok = UpdateStoreState(function(state)
        local durable = state.loadoutWishlists
        if type(durable) ~= "table" then return end
        for _, item in ipairs(plan) do
            local current = durable[item.index]
            if LegacyAssignmentSlot(current) == item.wanted then
                if type(current) == "table" then
                    current.key, current.name = item.key, item.name
                else
                    durable[item.index] = {slot = item.slot, key = item.key, name = item.name}
                end
            end
        end
    end)
    -- Done only when the authoritative row now holds every identity written.
    local verified = ok and true or false
    if verified then
        local after = Store and Store.State and Store.State()
        local stored = after and after.loadoutWishlists
        for _, item in ipairs(plan) do
            local record = type(stored) == "table" and stored[item.index] or nil
            if type(record) ~= "table" or record.key ~= item.key then
                verified = false
                break
            end
        end
    end
    if verified and settled then
        legacyAssignmentsChecked = gate
    else
        legacyAssignmentsRetryAt = now + LEGACY_ASSIGNMENT_RETRY
    end
    if ok then MarkWishlistProjectionDirty() end
end

-- Main drives this from its OnUpdate (~0.2s cadence)
function A.Poll()
    local now = GetTime()
    ObserveRunBoundary()
    InstallHooks()
    ReconcilePendingBoardState()
    ReconcilePendingEchoState()
    local autoAcceptState = A.AutoAcceptOn()
    local rivalState = A.RivalDetected()
    if lastAutoAcceptState ~= nil and autoAcceptState ~= lastAutoAcceptState then
        boardDirty = true
    end
    if lastRivalState ~= nil and rivalState ~= lastRivalState then
        boardDirty = true
    end
    lastAutoAcceptState, lastRivalState = autoAcceptState, rivalState
    ResolveInFlight()
    selectRecovery.ListStale() -- its end wakes the next decision
    -- Run-data pushes do not emit an Echo-board dirty event. Detect an own
    -- reroll settlement here so a delayed server count can wake the runtime
    -- after its normal action deadline has passed. This is read-only and
    -- schedules no resend.
    local ownReroll = ledger.rerollRecovery.record
    if ownReroll and ownReroll.outcome == "waiting"
        and A.RerollOutcome(ownReroll.ordinal) == "proven" then
        dataDirty = true
    end
    ConfirmAwaitingGrant()
    WatchLatches()
    ReconcileTomePending()
    -- The passive settlement above always runs. Under a session pause this
    -- background repair waits, and the read requests below refuse.
    if not (Nexus.SessionPause and Nexus.SessionPause.IsPaused()) then ReconcileLegacyAssignments() end
    -- owned-sync retry loop: keep re-requesting granted until non-empty
    -- data has been seen at least once (handles the empty-{} window after a
    -- reset/reload); bounded so it never spins. A run boundary seen under a
    -- session pause armed no request at all: that first request is sent here
    -- once the session resumes (A.RequestGranted refuses while paused).
    if not ownedSeen and pewDone and ownedRetries < 5
        and (ownedRequestAt and (now - ownedRequestAt) > 5
            or not ownedRequestAt and ownedRequestGeneration ~= ownedGeneration) then
        A.RequestGranted()
    end
    -- Keep the active Echo Wishlist selection fresh. The player can switch
    -- which designed build is active while the addon is already running, and
    -- the old slot snapshot may otherwise leave us targeting a previous
    -- wishlist. Refresh periodically; RequestSlots() itself is rate-limited.
    if pewDone and now >= (slotsRefreshAt or 0) then
        if A.RequestSlots() then
            slotsRefreshAt = now + 5
        else
            slotsRefreshAt = now + 1
        end
    end

    -- bounded slots-sync retry: the client requests SS 540 lazily and an
    -- empty reply can be framed tab-less and silently dropped -- never an
    -- unbounded "waiting for slot data"
    if pewDone and slotsRetries < 5
        and (now - (slotsRetryAt or -99)) > 6 then
        local svc = PS()
        if svc and SafeCall(svc.GetServerBuildSlots) == nil then
            if A.RequestSlots() then
                slotsRetryAt = now
                slotsRetries = slotsRetries + 1
            end
        end
    end
    -- RequestServerBuildSlots may synchronously invoke the hooked reply path.
    -- Consume that one pending bit now so an equivalent reply settles within
    -- the same Poll while an asynchronous reply waits for the next Poll.
    ReconcilePendingEchoState()
end
