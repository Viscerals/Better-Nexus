-- Nexus: core/MainLifecycle.lua
-- Stateful boot, event routing, and ordered per-frame coordination owner.

Nexus = Nexus or {}
if type(Nexus.MainInternals) ~= "table" then Nexus.MainInternals = {} end

local Lifecycle = {}
Nexus.MainInternals.Lifecycle = Lifecycle

-- Root refusals that are purely about saved capacity: the data is complete
-- and untouched, and only the shared catalog cannot be admitted. Local tools
-- continue; every other refusal keeps the previous all-or-nothing behavior.
local CAPACITY_REFUSALS = {
    ROOT_SLOT_LIMIT=true, TOMBSTONE_SET_LIMIT=true, BARRIER_SET_LIMIT=true,
    ROOT_MAP_LIMIT=true,
}
-- Read-only view of that class. The table itself stays private; tests and
-- diagnostics read the exact membership instead of guessing it from behavior.
function Nexus.MainInternals.CapacityRefusalReasonsV1()
    local out = {}
    for reason in pairs(CAPACITY_REFUSALS) do out[#out + 1] = reason end
    table.sort(out)
    return out
end

function Lifecycle.New(options)
    options = options or {}
    local Nexus = assert(options.nexus, "MainLifecycle requires Nexus")
    local BindDependencies = assert(options.bindDependencies,
        "MainLifecycle requires dependency binding")
    local EnsureAutomation = assert(options.ensureAutomation,
        "MainLifecycle requires automation binding")
    local Print = assert(options.print, "MainLifecycle requires print")
    -- Full-UI localization, chat family: options.printText(text, source)
    -- shows a line the seam worded (candidate or base) as it is, without
    -- the UserText rewrite of raw English; without it, Print.
    local PrintText = type(options.printText) == "function" and options.printText
        or function(text) return Print(text) end
    -- The seam's text and source for a reviewed key, looked up at call time
    -- (the key itself if the seam is absent; the TOC loads it first).
    local function NoticeText(key, arguments)
        local localization = Nexus.Localization
        if type(localization) ~= "table" then return key, "base" end
        if arguments == nil then return localization.Text(key) end
        return localization.Format(key, arguments)
    end
    -- One reviewed notice (a text, or a template when arguments are given).
    -- Versions and build labels are data slots.
    local function Notice(key, arguments)
        local text, source = NoticeText(key, arguments)
        return PrintText(text, source)
    end
    local RecordError = assert(options.recordError,
        "MainLifecycle requires error recording")
    local RecordStoreError = assert(options.recordStoreError,
        "MainLifecycle requires Store error recording")
    local ErrorText = assert(options.errorText,
        "MainLifecycle requires safe error text")
    local RequestRecompute = assert(options.requestRecompute,
        "MainLifecycle requires recompute routing")
    local RefreshHud = assert(options.refreshHud,
        "MainLifecycle requires HUD refresh routing")
    local RequestFirstHud = options.requestFirstHud or RefreshHud
    local Database = assert(options.database,
        "MainLifecycle requires database access")
    local GetTime = assert(options.now, "MainLifecycle requires clock")

    local initialized = false
    local preparedDatabase
    local communityFailure
    local communityMutationTicket
    local communityReady = false
    local sharedWorldEntryPending = false
    -- Community Builds on request (the saved choice read by the Store
    -- coordinator, core/Store.lua SavedFormat.CommunityOnDemand). Deferred:
    -- the catalog serves the player's own and the shipped builds, every other
    -- saved row is held unread, and no shared service has started. Loading:
    -- the player asked for them (LoadCommunityBuilds below) and the ordinary
    -- community start-up is running. Session-only; never saved, so the next
    -- login or reload starts deferred again while the choice is saved.
    local communityDeferred, communityLoading = false, false
    -- B-03: the adapter call that raised an error during the latest world
    -- entry, {owner=, error=} (bounded one-line text), or nil. Reported by
    -- StartupStatus; session-only, never saved, never used as readiness.
    local worldEntryFailure = nil
    local rebindEvidenceDb, rebindEvidenceSource, rebindEvidenceOwner, rebindEvidenceInit
    local maintenanceFailureRecorded=false
    local syncInitialized = false
    local dpsInitialized = false
    local dependencies = nil
    -- Architecture line 1201: AuthorityBootstrapCoordinatorV1 is the sole
    -- startup sequencing owner, created here before Store.Init (line 1202).
    local bootstrapCoordinator = nil
    local bootstrapFailureRecorded = false
    -- A required owner raised an error during the one-time initialization
    -- below: {owner=, error=} (bounded one-line text). Latched for the
    -- session: Initialize is never attempted again, the start-up status is a
    -- terminal failure naming that owner, and every gate that waits for
    -- initialization stays closed. Session-only; never saved.
    local initFailure = nil
    local INIT_FAILURE_REASON = "CORE_INIT_FAILED"
    -- B-12: the present, owner-matched Store authority factory
    -- (Nexus.MainInternals.AuthorityBootstrap.New) raised an error while the
    -- coordinator was being created: {owner=, error=} (bounded one-line
    -- text). Latched for the session like initFailure: the factory is not
    -- called again, Store.Init is not called after it (its private path would
    -- call the same factory), the error is recorded once under the factory,
    -- the start-up status is a terminal failure naming it, and every gate
    -- that waits for initialization stays closed. A missing or non-matching
    -- public factory is not this failure: Store.Init's private handle still
    -- serves that case, and a pending result is never this failure either.
    -- Session-only; never saved.
    local factoryFailure = nil
    local FACTORY_FAILURE_REASON = "AUTHORITY_BOOTSTRAP_FAILED"
    -- World entry can legitimately arrive while authority is still pending,
    -- because bootstrap advances bounded work across scheduler turns.
    local worldEntryPending = false
    local bootstrapPumping = false
    local bootstrapTerminal = nil
    local STARTUP_MS, STARTUP_SLICES = 2, 32
    -- Session-only scalar observations, like lastLagElapsed below. Never saved,
    -- never used as readiness, and no samples or player content are retained.
    local startupTiming = {updates=0, slices=0, maxBatchMs=0, maxUpdateMs=0, overshoots=0,
        maxOvershootMs=0, fallbackUpdates=0}
    Nexus.startupTiming = startupTiming
    -- Last observed state of the full Sync turn gate: the exact booleans the
    -- gate below decided with, its reason, and whether a manual request
    -- owned that update's preparation. Session-only scalars for the
    -- diagnostic report, "unknown" until the gate is first reached. No
    -- history, no counter, never read by any decision.
    local syncGate = {reason="unknown", owner="unknown"}
    -- The step the existing owners are on now, with a completed/total pair
    -- only when that owner already holds both. Reads scalar state only: no
    -- pump, drift check, cursor advance or extra scan sizes a step.
    local function CurrentStep()
        local catalog=Nexus.BuildCatalog
        if not initialized then
            local okState,store=false,nil
            if bootstrapCoordinator and type(bootstrapCoordinator.State)=="function" then
                okState,store=pcall(bootstrapCoordinator.State,bootstrapCoordinator)
            end
            store=okState and store or nil
            if store=="STORE_CHAR_MIGRATION_PENDING"
                or store=="STORE_DURABLE_BUNDLE_ADMISSION_PENDING" then
                return "store-characters"
            elseif store=="STORE_COMPACTION_PENDING" or store=="STORE_FINAL_COMMIT_PENDING"
                or store=="STORE_LEGACY_DISPOSITION_PENDING"
                or store=="STORE_SERVING_PUBLICATION_PENDING" then
                return "store-finish"
            elseif store=="STORE_READY" then return "local-setup"
            elseif store~="STORE_AUTHORITY_PENDING" then return "store-validation" end
        elseif communityReady then return "complete"
        elseif communityDeferred then return "deferred" end
        local okPrep,prep=false,nil
        if catalog and type(catalog.ManualPreparationStatus)=="function" then
            okPrep,prep=pcall(catalog.ManualPreparationStatus)
        end
        if okPrep and type(prep)=="table" and prep.phase~=nil then
            return "catalog-"..tostring(prep.phase),prep.stepDone,prep.stepTotal
        end
        if not initialized then return "catalog" end
        return startupTiming.communityPhase or "community",
            startupTiming.communityProgressDone,startupTiming.communityProgressTotal
    end
    -- Read-only, session-only facts the failed Store result already holds:
    -- stage, cause, detail, owner, a bounded one-line error, the selection
    -- row, and the settings-format verdict. Reads the retained result and a
    -- pure classification only; never binds, pumps or retries.
    local function FailureFacts()
        -- A required initialization owner failed after Store readiness: the
        -- owner and its bounded error, recorded once when it failed.
        if initFailure then
            return {owner=initFailure.owner, error=initFailure.error}
        end
        -- B-12: the authority factory raised an error; recorded once.
        if factoryFailure then
            return {owner=factoryFailure.owner, error=factoryFailure.error}
        end
        local r = bootstrapTerminal
        if type(r) ~= "table" or r.state ~= "failed" then
            -- The catalog refused its root after the Store finished: the
            -- catalog's own session-only refusal record, when it matches.
            local reason = startupTiming.coreFailure
            if reason == nil then return nil end
            local catalog = Nexus.BuildCatalog
            local ok, last = false, nil
            if catalog and type(catalog.LastLimitSummary) == "function" then
                ok, last = pcall(catalog.LastLimitSummary)
            end
            if not ok or type(last) ~= "table" or last.reason ~= reason
                or last.mode ~= "admission" then
                return {component="catalog"}
            end
            -- Keys counted in each map when counting stopped: lower bounds,
            -- because the maps after the refusing one were not read.
            return {component="catalog", phase=last.phase, map=last.map,
                counter=last.counter, count=tonumber(last.count),
                limit=tonumber(last.limit), source=last.source,
                counted={overlay=tonumber(last.overlay), bundled=tonumber(last.bundled),
                    tombstone=tonumber(last.tombstone), barrier=tonumber(last.barrier),
                    builds=tonumber(last.builds)}}
        end
        local function Token(value, limit)
            if value == nil then return nil end
            local okText, text = pcall(tostring, value)
            if not okText or type(text) ~= "string" then text = "<unprintable>" end
            text = text:gsub("[%c|]", " ")
            if #text > limit then text = text:sub(1, limit) .. "..." end
            return text
        end
        local facts = {stage=Token(r.stage, 48), cause=Token(r.cause, 48),
            detail=Token(r.detail, 48), owner=Token(r.owner, 64),
            error=Token(r.error, 160), row=tonumber(r.row),
            legacyClass=Token(r.legacyClass, 32)}
        -- The refused-key measurement the Store already retained at its own
        -- refusal cursor. Scalars only, and no key, name or record content:
        -- it is copied here, never recomputed, and it never re-reads the
        -- profile. Absent for every failure that is not a key-width refusal.
        local width = type(r.keyWidth) == "table" and r.keyWidth or nil
        if width then
            facts.keyWidth = {
                path=Token(width.path, 64), depth=tonumber(width.depth),
                keyType=Token(width.keyType, 16), keyBytes=tonumber(width.keyBytes),
                valueType=Token(width.valueType, 16), limit=tonumber(width.limit),
                exception=Token(width.exception, 24),
            }
        end
        local internals = Nexus.MainInternals
        local classify = type(internals) == "table" and internals.SavedFormatClassV1
        if type(classify) == "function" then
            local ok, class, version, field = pcall(classify)
            if ok then
                facts.formatClass = Token(class, 16)
                facts.formatVersion = tonumber(version)
                facts.formatField = Token(field, 64)
            end
        end
        return facts
    end
    -- Read-only scalar snapshot. This does not pump, admit or authorize data.
    Nexus.StartupStatus = function()
        local failure=initFailure and INIT_FAILURE_REASON
            or factoryFailure and FACTORY_FAILURE_REASON
            or startupTiming.coreFailure or communityFailure
            or (bootstrapTerminal and bootstrapTerminal.state=="failed"
                and (bootstrapTerminal.detail or bootstrapTerminal.reason or "STORE_INVALID"))
        local step,stepDone,stepTotal=CurrentStep()
        -- "deferred": local start-up is complete and Community Builds wait
        -- for the player's request. Not ready, not failed and not loading.
        local held
        if communityDeferred and not failure then
            local catalog=Nexus.BuildCatalog
            if catalog and type(catalog.AdmissionScopeV1)=="function" then
                local okScope,_,_,count=pcall(catalog.AdmissionScopeV1)
                held=okScope and tonumber(count) or nil
            end
        end
        return {coreReady=initialized, state=failure and "failed"
            or communityReady and "ready"
            or communityDeferred and "deferred" or "pending",
            communityHeld=held,
            phase=not initialized and "store-validation"
                or startupTiming.communityPhase or "community",
            reason=failure, syncReady=syncInitialized, dpsReady=dpsInitialized,
            progressDone=startupTiming.communityProgressDone,
            progressTotal=startupTiming.communityProgressTotal,
            recordsSeen=startupTiming.communityRecordsSeen or 0,
            step=step,stepDone=stepDone,stepTotal=stepTotal,
            failure=FailureFacts(),
            -- B-03: a detached copy, so a status write cannot clear it.
            worldEntryFailure=worldEntryFailure and {owner=worldEntryFailure.owner,
                error=worldEntryFailure.error} or nil,
            coreSlices=startupTiming.slices or 0,
            syncGate=syncGate.reason, syncGateOwner=syncGate.owner,
            syncGateAdapterReady=syncGate.adapterReady,
            syncGateCatalogReady=syncGate.catalogReady,
            syncGateHashesReady=syncGate.hashesReady}
    end
    local MANUAL_MS, MANUAL_SLICES = 2, 32
    local manualTiming = {updates=0,slices=0,maxBatchMs=0,maxUpdateMs=0,
        overshoots=0,fallbackUpdates=0}
    Nexus.manualSyncTiming = manualTiming
    local observedManualOwner, manualUpdateActive
    local CompleteWorldEntry
    local lagWarnedAt = -math.huge
    local LAG_THRESHOLD = 1.5
    local LAG_WARN_COOLDOWN = 60
    local isolatedFailures = {
        ["LoadingStatus.Update"]={active=false,message=nil},
        ["Sync.Init"]={active=false,message=nil},
        ["Sync.OnWorldEntry"]={active=false,message=nil},
        ["Sync.OnUpdate"]={active=false,message=nil},
        ["Sync.Housekeep"]={active=false,message=nil},
        ["Sync.PumpPreparedShare"]={active=false,message=nil},
        ["Sync.PumpExplicitShare"]={active=false,message=nil},
        ["Sync.UpdatePendingRequestStatus"]={active=false,message=nil},
        ["CommunityBuilds.PumpPendingShare"]={active=false,message=nil},
        ["DpsCapture.Init"]={active=false,message=nil},
        ["DpsCapture.OnUpdate"]={active=false,message=nil},
        ["DpsCapture.OnCombatStart"]={active=false,message=nil},
        ["DpsCapture.OnCombatEnd"]={active=false,message=nil},
        ["DataRetention.Request"]={active=false,message=nil},
        -- B-03: the two adapter calls of the world-entry sequence.
        ["Adapter.OnEvent"]={active=false,message=nil},
        ["Adapter.RequestSlots"]={active=false,message=nil},
    }

    local function RunIsolatedOwner(source, callback, ...)
        local state = isolatedFailures[source]
        local ok, value, detail = pcall(callback, ...)
        if ok then
            state.active, state.message = false, nil
            return true, value, detail
        end
        local message = tostring(ErrorText(value))
        if not state.active or state.message ~= message then
            RecordError(source, value)
        end
        state.active, state.message = true, message
        return false, value
    end

    -- Architecture 3b5de54f,
    -- docs/SYNC_TRUST_CATALOG_AUTHORITY_STATE_MACHINE.md line 1206: Store.Init
    -- returns the explicit detached authority result and "a successful pcall is
    -- never interpreted as readiness". Line 1519 releases dependents only once
    -- Store authority has reached STORE_READY. Neither a completed call nor a
    -- truthy return may stand in for that result.
    local function StoreResultIsReady(result)
        return type(result) == "table" and result.state == "ready"
    end

    -- Architecture line 1206: Store.Init "returns the explicit detached result
    -- {state=\"pending\"} until the coordinator reaches STORE_READY". Pending is
    -- the ordinary startup steady state, not a fault. It withholds dependents
    -- but must never be reported as a Store error, or every login would raise
    -- one. Only a result that is neither ready nor pending is a fault.
    local function StoreResultIsPending(result)
        return type(result) == "table" and result.state == "pending"
    end

    local function StoreResultReason(result)
        if type(result) ~= "table" then return "STORE_NOT_READY" end
        return result.error or result.reason or result.state or "STORE_NOT_READY"
    end

    -- Architecture lines 1202-1204. MainLifecycle creates the coordinator
    -- before calling Store.Init, then initializes only the scheduler's
    -- bounded bootstrap-pump core. It never drives bootstrap to readiness
    -- inside an event: continuation scheduling is the scheduler's.
    local function EnsureBootstrapCoordinator(Store)
        if bootstrapCoordinator ~= nil then return bootstrapCoordinator end
        -- B-12: a factory that already raised an error is never called again.
        if factoryFailure then return nil end
        if type(Store) ~= "table" then return nil end
        -- Line 1202: MainLifecycle creates the coordinator. Line 1912 keeps the
        -- public Store inventory at nine, so the factory is reached through the
        -- Nexus.MainInternals seam rather than a Store export. The owner check
        -- binds it to this exact Store: a stub Store resolves no coordinator.
        local internals = Nexus.MainInternals
        local factory = type(internals) == "table" and internals.AuthorityBootstrap
        if type(factory) ~= "table" or type(factory.New) ~= "function"
            or factory.owner ~= Store then
            return nil
        end
        local community=Nexus.CommunityBuilds
        local ok, coordinator = pcall(factory.New,{deferAutomaticMaintenance=
            type(community)=="table" and type(community.Init)=="function"})
        if not ok then
            -- B-12: the present, owner-matched factory raised an error. Latch
            -- one terminal failure naming it and record the error once; see
            -- factoryFailure above. Only this raised-error path is latched.
            local okText, text = pcall(ErrorText, coordinator)
            if not okText or type(text) ~= "string" then text = "<unprintable>" end
            text = (text:gsub("[%c|]", " "))
            if #text > 160 then text = text:sub(1, 160) .. "..." end
            factoryFailure = {owner="AuthorityBootstrap.New", error=text}
            RecordError("AuthorityBootstrap.New", coordinator)
            return nil
        end
        if type(coordinator) ~= "table" then return nil end
        bootstrapCoordinator = coordinator
        return coordinator
    end

    -- Each call still advances exactly one existing bounded coordinator slice.
    local function PumpBootstrapSlice()
        local coordinator = bootstrapCoordinator
        if coordinator == nil then return nil end
        local ok, result = pcall(coordinator.PumpAuthorityBootstrap, coordinator)
        if not ok then
            if not bootstrapFailureRecorded then
                bootstrapFailureRecorded = true
                RecordStoreError(result)
            end
            return nil
        end
        return result
    end

    local function StartupClock()
        if type(debugprofilestop) ~= "function" then return nil end
        local ok, value = pcall(debugprofilestop)
        if not ok or type(value) ~= "number" or value ~= value
            or value < 0 or value == math.huge then return nil end
        return value
    end

    -- Native startup amendment: one shared soft deadline across all phases,
    -- plus an unconditional slice cap. Missing/broken clocks retain one slice.
    local function PumpBootstrapBatch(updateStarted)
        if bootstrapPumping then return nil end
        -- Keep the terminal result for a world-entry request that arrives
        -- after the final pump. Stopping work must not discard its refusal.
        if bootstrapTerminal then return bootstrapTerminal end
        bootstrapPumping = true
        local started = updateStarted or StartupClock()
        local previous = started
        local result
        startupTiming.updates = startupTiming.updates + 1
        for slice = 1, STARTUP_SLICES do
            result = PumpBootstrapSlice()
            startupTiming.slices = startupTiming.slices + 1
            local finished = StartupClock()
            local timed = started ~= nil and finished ~= nil
                and finished >= previous
            local elapsed = timed and (finished - started) or nil
            if timed then
                previous = finished
                startupTiming.maxBatchMs = math.max(startupTiming.maxBatchMs, elapsed)
                if elapsed > STARTUP_MS then
                    startupTiming.overshoots = startupTiming.overshoots + 1
                    startupTiming.maxOvershootMs = math.max(
                        startupTiming.maxOvershootMs, elapsed - STARTUP_MS)
                end
            else
                startupTiming.fallbackUpdates = startupTiming.fallbackUpdates + 1
            end
            if type(result) == "table"
                and (result.state == "ready" or result.state == "failed") then
                bootstrapTerminal = result
                break
            end
            if not timed or elapsed >= STARTUP_MS
                or type(result) ~= "table" or result.progressed ~= true then
                break
            end
        end
        bootstrapPumping = false
        return result
    end

    -- MASTER-RC-009. A read never binds, admits, or re-admits; on owner drift
    -- it records one explicit rebind request and refuses read-only. The
    -- scheduler turn is the dispatch point that satisfies that request, the
    -- same way it dispatches one bootstrap slice (lines 1203-1204), and it is
    -- the lifecycle rebind pump the read gate depends on. Exactly one pump per
    -- turn; never a loop, and never driven from a read.
    local function PumpAuthorityRebind()
        local catalog = Nexus.BuildCatalog
        if type(catalog) ~= "table"
            or type(catalog.RebindRequired) ~= "function"
            or type(catalog.PumpAuthorityRebindV1) ~= "function" then
            return
        end
        local okRequired, required = pcall(catalog.RebindRequired)
        if not okRequired or not required then
            rebindEvidenceDb,rebindEvidenceSource,rebindEvidenceOwner,rebindEvidenceInit=nil,nil,nil,nil
            return
        end
        -- AUTHORITY-COORDINATOR-DRIVE BEGIN. MASTER-RC-001: this scheduler
        -- turn is a coordinator dispatch point, not a dependent. It admits the
        -- evidence pool before the catalog on the rebind path, the order
        -- Catalog.Init used to enforce by driving LoadoutEvidence directly.
        -- While the catalog only resumes its in-flight candidate, the evidence
        -- pool is not re-initialized: that would discard the candidate's open
        -- evidence transaction, and the candidate would publish a root that
        -- already drifts from the evidence revision its own plan advances.
        local okWaits, waits = true, false
        if type(catalog.RebindWaitsForCandidateV1) == "function" then
            okWaits, waits = pcall(catalog.RebindWaitsForCandidateV1)
        end
        if type(catalog.PendingRebindDatabaseV1) == "function"
            and not (okWaits and waits) then
            local okTarget, target = pcall(catalog.PendingRebindDatabaseV1)
            if okTarget and type(target) == "table"
                and Nexus.LoadoutEvidence
                and type(Nexus.LoadoutEvidence.Init) == "function" then
                local evidence=Nexus.LoadoutEvidence
                local source=rawget(target,"authorityBundle") or target
                if rebindEvidenceDb~=target or rebindEvidenceSource~=source
                    or rebindEvidenceOwner~=evidence or rebindEvidenceInit~=evidence.Init then
                    -- Init discards an open evidence candidate: release an
                    -- open maintenance walk with it, so that walk restarts
                    -- instead of interning into the live pool.
                    if type(catalog.ReleaseMaintenanceForRebindV1)=="function" then
                        local okRelease,releaseError=pcall(catalog.ReleaseMaintenanceForRebindV1)
                        if not okRelease then
                            RecordError("BuildCatalog.ReleaseMaintenanceForRebindV1",releaseError)
                            return
                        end
                    end
                    local okEvidence,evidenceError=pcall(evidence.Init,target)
                    if not okEvidence then
                        RecordError("LoadoutEvidence.Init",evidenceError)
                        return
                    end
                    rebindEvidenceDb,rebindEvidenceSource=target,source
                    rebindEvidenceOwner,rebindEvidenceInit=evidence,evidence.Init
                end
            end
        end
        -- AUTHORITY-COORDINATOR-DRIVE END
        local okPump, pumpError = pcall(catalog.PumpAuthorityRebindV1)
        if not okPump then
            RecordError("BuildCatalog.PumpAuthorityRebindV1", pumpError)
        end
    end

    local function BootstrapCoordinatorIsReady()
        local coordinator = bootstrapCoordinator
        if coordinator == nil or type(coordinator.IsReady) ~= "function" then
            return false
        end
        local ok, ready = pcall(coordinator.IsReady, coordinator)
        return ok and ready == true
    end

    -- Store.Init(coordinator) binds the exact database and returns the
    -- explicit detached authority result (line 1206). A Store without the
    -- coordinator factory keeps the plain call; readiness is still decided
    -- only by StoreResultIsReady, never by the call having completed.
    local function BindStoreAuthority(Store)
        local coordinator = EnsureBootstrapCoordinator(Store)
        -- B-12: after a factory failure Store.Init is not called: without a
        -- coordinator its private path would call the same factory again.
        if factoryFailure then return false, factoryFailure.error end
        local ok, result
        if coordinator ~= nil then
            ok, result = pcall(Store.Init, coordinator)
        else
            ok, result = pcall(Store.Init)
        end
        return ok, result
    end

    local function RegisterStutterAlertProvider()
        local integration = Nexus.StutterAlertIntegration
        if integration and type(integration.Register) == "function" then
            pcall(integration.Register)
        end
    end

    -- Issue #123: the Nexus-only UI language (settings.uiLanguage; enum in
    -- data/DefaultProfile.lua). The active language is chosen once per Lua
    -- session from the admitted Store's settings: Initialize calls
    -- InitializeLanguage after Store admission and before the ordinary UI,
    -- adapter and automation initialization, and repeated Initialize or
    -- database-preparation turns never choose again. A saved change waits
    -- for the next reload or login the player asks for: nothing here reloads
    -- the UI, refreshes a view early, or reads or changes the game's own
    -- language. ui/Panel.lua gets only the read-status and set-choice
    -- callbacks below (Panel.Init); the Store's private writer stays here.
    -- Issue #141: an absent preference, or exactly the Automatic value
    -- (Localization.AUTOMATIC_PREFERENCE), means Automatic, and start-up
    -- never adds the field. Automatic and each manual ID (English included)
    -- are distinct saved choices: choosing Automatic over a manual or
    -- unsupported value saves the Automatic value through the same private
    -- writer; choosing the saved preference again writes nothing. The status
    -- reports the saved preference, the preference this session started
    -- with and the active language apart; nothing here switches the session
    -- or reads a client language.
    local languageInitialized = false
    local languageSessionOnly = nil
    local languageSettings = nil
    local languageSavedSettings = nil
    -- Issue #141: the saved preference this session started with:
    -- "automatic", an offered ID, or false (unsupported); nil before start.
    local languageStartPreference = nil
    local LANGUAGE_READY = {STORE_READY=true, STORE_MUTATION_BUILD_PENDING=true,
        STORE_MUTATION_FINAL_COMMIT_PENDING=true}

    -- The Store's settings may be a validated, mutable session projection.
    -- Use it to initialize active text, not to promise persistence.
    local function StoreLanguage(Store)
        if type(Store) ~= "table" or type(Store.Settings) ~= "function" then return nil end
        local ok, settings = pcall(Store.Settings)
        if not ok or type(settings) ~= "table" then return nil end
        return rawget(settings, "uiLanguage"), settings
    end

    -- Retain the saved source admitted at initialization independently of
    -- the Store's session projection. Reads never normalize or rewrite it.
    local function SavedLanguage()
        if languageSavedSettings then return rawget(languageSavedSettings, "uiLanguage") end
        return nil
    end

    -- One read of the Localization seam; nil when it is absent or fails.
    local function LocalizationValue(name, ...)
        local localization = Nexus.Localization
        local read = type(localization) == "table" and rawget(localization, name) or nil
        if type(read) ~= "function" then return nil end
        local ok, value = pcall(read, ...)
        if ok then return value end
        return nil
    end

    -- Issue #141: the saved value of the Automatic preference, or nil
    -- without the seam. Reads one field.
    local function AutomaticPreference()
        local localization = Nexus.Localization
        local value = type(localization) == "table"
            and rawget(localization, "AUTOMATIC_PREFERENCE") or nil
        return type(value) == "string" and value or nil
    end

    -- What a saved value means: "automatic" (absent, or exactly the
    -- Automatic value), the offered language ID it names (a manual choice),
    -- or false (unsupported: shown as English and kept as saved). Reads
    -- only; never an alias.
    local function LanguagePreference(raw)
        if raw == nil then return "automatic" end
        local automatic = AutomaticPreference()
        if automatic ~= nil and raw == automatic then return "automatic" end
        if type(raw) == "string" and LocalizationValue("EffectiveLanguage", raw) == raw then
            return raw
        end
        return false
    end

    local function InitializeLanguage(Store)
        if languageInitialized then return end
        languageInitialized = true
        local raw, settings = StoreLanguage(Store)
        languageSettings = settings
        local db = Database()
        local saved = type(db) == "table" and rawget(db, "settings") or nil
        if type(saved) == "table" and getmetatable(saved) == nil then
            languageSavedSettings = saved
        end
        local savedRaw = SavedLanguage()
        languageStartPreference = LanguagePreference(savedRaw)
        -- Issue #141: Localization starts from the session projection (raw).
        -- On a writable root that is the saved settings table itself; a
        -- read-only projection keeps only an exact language ID or the exact
        -- Automatic value and omits any other present saved value (a
        -- near-case or future ID, a number, false or a table). Such a value
        -- is not an absent preference: it is unsupported, as the start
        -- preference above says, so Localization gets the unsupported value
        -- false and shows English without starting Automatic. An absent value
        -- and the exact Automatic value still start Automatic, and an ID the
        -- projection holds is passed as before. The retained saved source is
        -- only read here: nothing is normalized or written.
        local start = raw
        if start == nil and savedRaw ~= nil and languageStartPreference ~= "automatic" then
            start = false
        end
        local localization = Nexus.Localization
        local initialize = type(localization) == "table"
            and rawget(localization, "InitializeActiveLanguage") or nil
        if type(initialize) ~= "function" then return end
        local ok, err = pcall(initialize, start)
        if not ok then RecordError("Localization.InitializeActiveLanguage", err) end
        -- A session whose language has a bundled face (Russian) draws its
        -- hover texts in it from the first one on, before any window or
        -- owned font is built (LayoutMetrics.EnsureTooltipFace). Every other
        -- session does nothing here.
        local metrics = Nexus.LayoutMetrics
        if type(metrics) == "table" and type(metrics.SessionFace) == "function"
            and type(metrics.EnsureTooltipFace) == "function" then
            local faced, face = pcall(metrics.SessionFace)
            if faced and face then pcall(metrics.EnsureTooltipFace) end
        end
    end

    -- Why a durable language choice cannot be made right now, or nil. Reads
    -- only. The menu rows use it, and ChooseLanguage asks again at the click:
    -- start-up finished; the private writer belongs to the exact Store this
    -- session was initialized with (a stub or a reloaded Store module never
    -- lends another Store's writer); no capacity refusal kept saved data
    -- unchanged; the saved root is not read-only; it is still the database
    -- this session prepared, its settings table is the admitted one the Store serves,
    -- and the bootstrap coordinator is ready on that same database.
    local function LanguageRefusal()
        if not initialized or type(dependencies) ~= "table" then return "startup" end
        local Store = dependencies.Store
        local internals = Nexus.MainInternals
        local owner = type(internals) == "table" and internals.StoreAuthorityOwner or nil
        if type(Store) ~= "table" or type(Store.Settings) ~= "function"
            or type(owner) ~= "table" or owner.owner ~= Store
            or type(owner.UpdateSettingsV1) ~= "function" then
            return "authority"
        end
        if startupTiming.coreFailure ~= nil then
            return CAPACITY_REFUSALS[startupTiming.coreFailure] and "capacity" or "startup"
        end
        local readOnly = internals.SavedRootReadOnlyV1
        if type(readOnly) ~= "function" then return "authority" end
        local okRead, class = pcall(readOnly)
        if not okRead or class ~= nil then return "read-only" end
        local db = Database()
        if type(db) ~= "table" or db ~= preparedDatabase then return "drift" end
        local settings = rawget(db, "settings")
        if type(settings) ~= "table" or getmetatable(settings) ~= nil then return "drift" end
        local okSettings, current = pcall(Store.Settings)
        if not okSettings or current ~= settings or settings ~= languageSettings then return "drift" end
        local coordinator = bootstrapCoordinator
        if coordinator ~= nil then
            local okState, state = pcall(coordinator.State, coordinator)
            local okDb, bound = pcall(coordinator.Database, coordinator)
            if not okState or not LANGUAGE_READY[state] or not okDb or bound ~= db then
                return "authority"
            end
        end
        return nil
    end

    -- The chooser's facts. Reads only; never calls the writer.
    local function LanguageStatus()
        local raw = SavedLanguage()
        local preference = LanguagePreference(raw)
        local automatic = AutomaticPreference()
        local active = LocalizationValue("ActiveLanguage")
        local saved = LocalizationValue("EffectiveLanguage", raw)
        local shown = automatic and LocalizationValue("EffectiveLanguage", automatic) or nil
        local languages = LocalizationValue("Languages")
        active = type(active) == "string" and active or "enUS"
        saved = type(saved) == "string" and saved or "enUS"
        -- preference: the saved choice ("automatic", an ID, or false for an
        -- unsupported value); activeAutomatic: this session started on
        -- Automatic; pending: the saved choice shows another language;
        -- preferencePending: the saved choice is not the one this session
        -- started with. A pending choice is never called active.
        return {active=active, saved=saved, pending=saved ~= active,
            preference=preference, automatic=preference == "automatic",
            activeAutomatic=languageStartPreference == "automatic",
            preferencePending=preference ~= languageStartPreference,
            automaticPreference=automatic,
            automaticLanguage=type(shown) == "string" and shown or "enUS",
            savedUnsupported=raw ~= nil and preference == false,
            sessionOnly=languageSessionOnly ~= nil, refusal=LanguageRefusal(),
            languages=type(languages) == "table" and languages or {}}
    end

    -- One explicit choice from the chooser, with the authority checked again
    -- here: an offered ID (a manual choice, English included) or the
    -- Automatic value. A choice that is already the saved preference is a
    -- no-op: no write (Automatic while none is saved included; English while
    -- none is saved is a manual choice and is written). Only
    -- {mode="durable"} from the writer is reported as saved; anything else is
    -- reported as it is. The active language never changes here.
    local function ChooseLanguage(id)
        local automatic = AutomaticPreference()
        local choice = automatic ~= nil and id == automatic and "automatic" or nil
        if choice == nil and type(id) == "string"
            and LocalizationValue("EffectiveLanguage", id) == id then
            choice = id
        end
        if choice == nil then return {state="refused", reason="invalid"} end
        local refusal = LanguageRefusal()
        if refusal then return {state="refused", reason=refusal} end
        local active = LocalizationValue("ActiveLanguage")
        local isAutomatic = choice == "automatic"
        local resolved = isAutomatic and LocalizationValue("EffectiveLanguage", id) or id
        if LanguagePreference(SavedLanguage()) == choice then
            return {state="unchanged", id=id, automatic=isAutomatic, resolved=resolved,
                pending=resolved ~= active}
        end
        local owner = Nexus.MainInternals.StoreAuthorityOwner
        local ok, result, why = pcall(owner.UpdateSettingsV1, "uiLanguage", id)
        if not ok then
            RecordError("StoreAuthorityOwner.UpdateSettingsV1", result)
            return {state="refused", reason="failed"}
        end
        if type(result) == "table" and result.mode == "durable" then
            if SavedLanguage() ~= id then
                return {state="unconfirmed", id=id, automatic=isAutomatic}
            end
            languageSessionOnly = nil
            return {state="saved", id=id, automatic=isAutomatic, resolved=resolved,
                pending=resolved ~= active,
                preferencePending=choice ~= languageStartPreference}
        elseif type(result) == "table" and result.mode == "session" then
            languageSessionOnly = id
            return {state="session", id=id}
        end
        return {state="refused", reason=type(why) == "string" and why or "refused"}
    end

    -- Initialization ownership. Each dependent Init below runs inside one
    -- protected call, so a raised error is recorded once under its owner and
    -- can never escape into the per-frame caller (which would retry the whole
    -- block every frame). Only a raised error counts: return values keep
    -- their existing meanings and are not inspected here.
    --
    -- OPTIONAL owners are views and notices the core never depends on
    -- (Updates, LogViewer, WishlistEditor, WishlistOverlay, Leaderboard,
    -- Nameplate, ServerStatus, CallboardStatus). Their failure is recorded and
    -- initialization continues, so a broken view cannot hold the core back.
    local function InitOptionalOwner(source, callback, ...)
        local ok, err = pcall(callback, ...)
        if not ok then RecordError(source, err) end
        return ok
    end
    -- REQUIRED owners are the bound dependencies the core runs on every frame
    -- and every action passes through: automation (Initialize; OnUpdate per
    -- frame), the game adapter (Init; Ready per frame) and the panel (Init;
    -- the Auto toggle, HUD refresh and language callbacks). A raised error
    -- latches a terminal failure naming the owner: initialization is not
    -- marked done, never attempted again, and the gates stay closed.
    local function InitRequiredOwner(source, callback, ...)
        local ok, err = pcall(callback, ...)
        if ok then return true end
        local okText, text = pcall(ErrorText, err)
        if not okText or type(text) ~= "string" then text = "<unprintable>" end
        text = (text:gsub("[%c|]", " "))
        if #text > 160 then text = text:sub(1, 160) .. "..." end
        initFailure = {owner=source, error=text}
        RecordError(source, err)
        return false
    end

    local function Initialize(updateStarted)
        if Nexus.OrbRuntime and type(Nexus.OrbRuntime.ObserveLifecycle) == "function" then
            pcall(Nexus.OrbRuntime.ObserveLifecycle)
        end
        if initialized then return true end
        -- A required owner already failed: terminal for this session.
        if initFailure then return false end
        -- B-12: the authority factory already failed: terminal as well.
        if factoryFailure then return false end
        -- The shared catalog already gave its final refusal: terminal too.
        if startupTiming.rootRefused then return false end
        dependencies = BindDependencies()
        if not dependencies then return false end

        local Store = dependencies.Store
        local Adapter = dependencies.Adapter
        local Panel = dependencies.Panel
        local Model = dependencies.Model

        local okStore, storeResult = BindStoreAuthority(Store)
        -- B-12: recorded once, under the factory, when it failed.
        if factoryFailure then return false end
        if not okStore then
            RecordStoreError(storeResult)
            return false
        end
        if not StoreResultIsReady(storeResult) then
            RecordStoreError(StoreResultReason(storeResult))
            return false
        end
        local catalog=Nexus.BuildCatalog
        local root=catalog and type(catalog.RootState)=="function" and catalog.RootState()
        if root and root.state~="ROOT_ADMITTED" then
            startupTiming.coreFailure=root.reason or root.state
            RecordStoreError(startupTiming.coreFailure)
            -- A capacity refusal is a complete, deterministic verdict on data
            -- this build leaves exactly as it found it: the saved maps hold
            -- more keys than the root admits. Local Wishlist and Echo tools do
            -- not need the shared catalog, so they continue; Community,
            -- Leaderboard and Sync stay unavailable (their own owners refuse
            -- against the same refused root), the failure and its reason stay
            -- reported, and nothing is written, evicted or migrated.
            if not CAPACITY_REFUSALS[startupTiming.coreFailure] then
                -- Any other refusal is a verdict on the saved data too, and
                -- asking again cannot change it. Only a root that is still
                -- being admitted is asked again on a later frame.
                startupTiming.rootRefused=not tostring(root.state):find("_PENDING$")
                return false
            end
        end
        -- Issue #123: once per Lua session, after Store admission and before
        -- the ordinary UI, adapter and automation initialization below.
        InitializeLanguage(Store)
        local db = Database()
        local automation = EnsureAutomation()
        if not automation then return false end
        if preparedDatabase ~= db then
            communityFailure,communityReady=nil,false
            local okLogs, initializedLogs, errLogs =
                pcall(Nexus.DiagnosticLogs.Init, db)
            if not okLogs or initializedLogs == false then
                RecordError("DiagnosticLogs.Init", okLogs and errLogs or initializedLogs)
            end
            if Nexus.Errors and Nexus.Errors.Init then
                local okErrors, initializedErrors, errErrors = pcall(Nexus.Errors.Init)
                if not okErrors or initializedErrors == false then
                    RecordError("Errors.Init", okErrors and errErrors or initializedErrors)
                end
            end
            if Nexus.Scheduler and Nexus.Scheduler.Init then
                local okScheduler, schedulerFrame = pcall(Nexus.Scheduler.Init)
                if not okScheduler or not schedulerFrame then
                    RecordError("Scheduler.Init",
                        okScheduler and "frame unavailable" or schedulerFrame)
                end
            end
            if Nexus.PeerDebug and Nexus.PeerDebug.Init then
                local okPeerDebug, peerDebugError = pcall(Nexus.PeerDebug.Init)
                if not okPeerDebug then
                    RecordError("PeerDebug.Init", peerDebugError)
                end
            end
            if Nexus.Updates and Nexus.Updates.Init then
                InitOptionalOwner("Updates.Init", Nexus.Updates.Init, {
                    -- A capacity-refused start-up leaves every saved key as it
                    -- found it, so the update module reads its stored notice
                    -- without rewriting, quarantining or removing it.
                    persist=not CAPACITY_REFUSALS[startupTiming.coreFailure],
                    -- Updates words the notice through the seam and passes
                    -- its source, so the notice is shown as worded.
                    notify=function(version, _, message, source)
                        if type(message) == "string" then
                            PrintText(message, source)
                        else
                            Notice("main.chat.update_notice_fallback", {version=tostring(version)})
                        end
                    end,
                    refresh=function()
                        if Nexus.Panel and Nexus.Panel.Refresh then Nexus.Panel.Refresh() end
                    end,
                })
            end

            if not InitRequiredOwner("AutomationRuntime.Initialize",
                automation.Initialize) then
                return false
            end
            if not InitRequiredOwner("Adapter.Init", Adapter.Init,
                {OnStatus=Print}, Store) then
                return false
            end
            if Nexus.LogViewer and Nexus.LogViewer.Init then
                InitOptionalOwner("LogViewer.Init", Nexus.LogViewer.Init,
                    options.logViewerProvider, options.clearDiagnosticLogs)
            end
            if Nexus.WishlistEditor and Nexus.WishlistEditor.Init then
                InitOptionalOwner("WishlistEditor.Init", Nexus.WishlistEditor.Init,
                    Adapter, Model)
            end
            if Nexus.WishlistOverlay and Nexus.WishlistOverlay.Init then
                InitOptionalOwner("WishlistOverlay.Init", function()
                    Nexus.WishlistOverlay.Init(Adapter, Model)
                    if db.overlayShown then Nexus.WishlistOverlay.Show() end
                end)
            end
            preparedDatabase=db
        end
        if Nexus.Leaderboard and Nexus.Leaderboard.Init then
            InitOptionalOwner("Leaderboard.Init", Nexus.Leaderboard.Init,
                Adapter, Model)
        end
        if Nexus.Performance
            and type(Nexus.Performance.InstallDefaults) == "function" then
            local okPerformance, performanceError =
                pcall(Nexus.Performance.InstallDefaults)
            if not okPerformance then
                RecordError("Performance.InstallDefaults", performanceError)
            end
        end
        if Nexus.ViewRefresh and Nexus.ViewRefresh.Init then
            local okRefresh, refreshReady = pcall(Nexus.ViewRefresh.Init)
            if not okRefresh or refreshReady == false then
                RecordError("ViewRefresh.Init",
                    okRefresh and "initialization failed" or refreshReady)
            end
        end
        if Nexus.Nameplate and Nexus.Nameplate.Init then
            InitOptionalOwner("Nameplate.Init", Nexus.Nameplate.Init)
        end
        if Nexus.ServerStatus and Nexus.ServerStatus.Init then
            InitOptionalOwner("ServerStatus.Init", Nexus.ServerStatus.Init)
        end
        if Nexus.CallboardStatus and Nexus.CallboardStatus.Init then
            InitOptionalOwner("CallboardStatus.Init", Nexus.CallboardStatus.Init)
        end
        if not InitRequiredOwner("Panel.Init", Panel.Init, {
            ToggleAuto=function()
                local enabled = automation.ToggleAuto()
                Notice(enabled and "main.chat.auto_on" or "main.chat.auto_off")
                return enabled
            end,
            RefreshDisplay=function() return RefreshHud() end,
            RequestFirstDisplay=function() return RequestFirstHud() end,
            SetAutoManageTomes=function(enabled)
                local owner = Nexus.MainInternals and Nexus.MainInternals.StoreAuthorityOwner
                if not (owner and owner.owner == Store and type(owner.UpdateSettingsV1) == "function") then
                    return false
                end
                local result = owner.UpdateSettingsV1("autoDisable", enabled)
                if not result then return false end
                RequestRecompute()
                return true
            end,
            -- Issue #123: the language chooser's two explicit callbacks.
            LanguageStatus=function() return LanguageStatus() end,
            ChooseLanguage=function(id) return ChooseLanguage(id) end,
        }) then
            return false
        end
        initialized = true
        RegisterStutterAlertProvider()
        RequestRecompute()
        local buildLabel = type(Nexus.RuntimeBuildLabel) == "function"
            and Nexus.RuntimeBuildLabel() or "source"
        local release = type(Nexus.ReleaseIdentity) == "function"
            and Nexus.ReleaseIdentity() or nil
        local privateMark = release and release.channel == "internal" and " internal" or ""
        Notice("main.chat.loaded", {version="" .. Nexus.VERSION, build=buildLabel .. privateMark})
        if Adapter.RivalDetected() then
            local text, source = NoticeText("main.chat.echo_optimizer_conflict")
            PrintText("|cffff6060" .. text .. "|r", source)
        end
        return true
    end

    -- The ordered world-entry sequence. Unchanged in content and order; it is
    -- a named routine only so it can run on the scheduler turn that reaches
    -- STORE_READY instead of only inside the event that requested it.
    -- MASTER-RC-001, architecture 1198-1206: "MainLifecycle does not initialize
    -- ordinary account registration ... while that result is pending." Ordinary
    -- (non-bootstrap) account registration is therefore MainLifecycle's to
    -- trigger, and only once the coordinator is no longer pending. It used to
    -- happen as a side effect of every Store.State() read, which made a
    -- DURABLE_READ perform a DURABLE_MUTATION (line ~1888).
    --
    -- This submits through Store's PUBLIC mutation export. MainLifecycle must
    -- never call the coordinator's private mutation entries itself:
    -- Store.RegisterCurrentCharacter() is what submits, and the coordinator owns
    -- completion.
    -- The readiness gate is CompleteWorldEntry itself: OnEvent reaches it only
    -- when the coordinator is absent or already ready, and RunUpdate only after
    -- Initialize succeeded. A second BootstrapCoordinatorIsReady() gate here
    -- would be wrong, not merely redundant -- with a Store that exposes no
    -- coordinator factory, bootstrapCoordinator is nil, and that gate would mean
    -- registration NEVER happens in that configuration. Store's own export
    -- decides submit-versus-synchronous from the coordinator IT is bound to.
    local function SubmitOrdinaryRegistration()
        local Store = dependencies and dependencies.Store
        if type(Store) ~= "table"
            or type(Store.RegisterCurrentCharacter) ~= "function" then
            return
        end
        local ok, err = pcall(Store.RegisterCurrentCharacter)
        if not ok then RecordError("Store.RegisterCurrentCharacter", err) end
    end

    -- Exactly ONE post-ready Store mutation slice per scheduler turn, before any
    -- consumer reads this frame -- the same one-slice-per-turn discipline
    -- architecture line 1204 sets for the bootstrap pump, applied to the
    -- post-ready machine. Never a loop, and never driven from a read.
    local function PumpStoreMutationSlice()
        local coordinator = bootstrapCoordinator
        if coordinator == nil
            or type(coordinator.PumpStoreMutationV1) ~= "function" then
            return
        end
        local ok, err = pcall(coordinator.PumpStoreMutationV1, coordinator)
        if not ok then RecordError("Store.PumpStoreMutationV1", err) end
    end

    -- MASTER-RC-006: a max-root catalog mutation returns an explicit pending
    -- ticket. Drive exactly one bounded construction slice per scheduler turn,
    -- before any consumer reads the catalog. The catalog owns the candidate;
    -- MainLifecycle only owns the scheduler dispatch.
    -- AUTHORITY-COORDINATOR-DRIVE BEGIN. The lifecycle scheduler advances the
    -- catalog-owned pending candidate once before dependent consumers run.
    local function PumpCatalogRootAdmissionSlice(expectedPreparation)
        local catalog = Nexus and Nexus.BuildCatalog
        if type(catalog) ~= "table"
            or type(catalog.PumpRootAdmission) ~= "function" then
            return true
        end
        local ok, result, progressed = pcall(catalog.PumpRootAdmission, expectedPreparation)
        if not ok then
            RecordError("BuildCatalog.PumpRootAdmission", result)
            return false
        end
        local root = type(catalog.RootState) == "function"
            and catalog.RootState() or nil
        if type(root) == "table" then
            return root.state == "ROOT_ADMITTED" and root.candidate ~= true, progressed == true
        end
        return not (type(result) == "table" and result.state == "pending"), progressed == true
    end
    -- AUTHORITY-COORDINATOR-DRIVE END

    -- Compatibility hashes can require a retained summary/tombstone walk and
    -- an incremental bucket sort. Advance exactly one cache-owned slice after
    -- catalog admission and before Sync consumes those hashes.
    local function PumpBuildHashCacheSlice()
        local cache = Nexus and Nexus.BuildHashCache
        if type(cache) ~= "table"
            or type(cache.Pump) ~= "function" then
            return true
        end
        local ok, ready, progressed = pcall(cache.Pump)
        if not ok then
            RecordError("BuildHashCache.Pump", ready)
            return false
        end
        -- The DPS digest is the second hash on WLRQ and in every response:
        -- it is prepared in the same slot, in bounded steps, and Sync waits
        -- for both.
        local dps = Nexus and Nexus.DpsCapture
        if type(dps) == "table" and type(dps.PumpSyncHash) == "function" then
            local dpsOk, dpsReady, dpsProgressed = pcall(dps.PumpSyncHash)
            if not dpsOk then
                RecordError("DpsCapture.PumpSyncHash", dpsReady)
                return false
            end
            return ready == true and dpsReady == true,
                progressed == true or dpsProgressed == true
        end
        return ready == true, progressed == true
    end

    -- Only the retained manual operation receives one shared allowance. A
    -- same-root catalog commit is a prerequisite; rebind/foreign work is not.
    -- This is one batch per lifecycle update, shared by all command/UI entries.
    local function PumpManualPreparationBatch(owner, preparationElapsed, preparationPumps)
        local started, previous = StartupClock(), nil
        local ready, catalogReady = false, false
        local catalog = Nexus.BuildCatalog
        local describe = catalog and catalog.ManualPreparationStatus
        if type(describe) ~= "function" then
            catalogReady = PumpCatalogRootAdmissionSlice()
            return catalogReady and PumpBuildHashCacheSlice(), catalogReady
        end
        local initial, prerequisite = describe()
        -- Starting ordinary maintenance can already consume a catalog slice.
        -- Count it in this update's shared allowance, not as a second budget.
        local priorSlices = math.max(0, initial.totalPumps - preparationPumps)
        if priorSlices > 0 then
            started = started and preparationElapsed and started-preparationElapsed or nil
            -- The initial slice can exhaust the allowance before the loop.
            -- Record its cost even when no additional slice may run.
            if preparationElapsed ~= nil then
                manualTiming.maxBatchMs = math.max(manualTiming.maxBatchMs,preparationElapsed)
                if preparationElapsed > MANUAL_MS then
                    manualTiming.overshoots = manualTiming.overshoots + 1
                end
            end
        end
        previous = started
        manualTiming.slices = manualTiming.slices + priorSlices
        for slice=1,math.max(0,MANUAL_SLICES-priorSlices) do
            local ok, _, current = RunIsolatedOwner("Sync.UpdatePendingRequestStatus",
                Nexus.Sync.UpdatePendingRequestStatus)
            if not ok or current ~= owner then break end
            local before = StartupClock()
            local timed = started ~= nil and before ~= nil and before >= previous
            if timed and before-started >= MANUAL_MS then break end
            if not timed and priorSlices+slice > 1 then break end
            local status, currentPrerequisite = describe()
            -- Even our own completed publication ends this generation's batch.
            -- The next update may prepare hashes against the new generation.
            if status.binding ~= initial.binding or status.generation ~= initial.generation then break end
            if currentPrerequisite ~= nil and currentPrerequisite ~= prerequisite then break end
            local progressed
            local ordinaryOnly = not status.ready and not status.relevant
            if status.ready then
                catalogReady = true
                ready, progressed = PumpBuildHashCacheSlice()
            elseif status.relevant then
                catalogReady, progressed = PumpCatalogRootAdmissionSlice(prerequisite)
            elseif slice == 1 then
                -- Preserve the ordinary allowance, but never accelerate a
                -- different binding, rebind or unrelated pending operation.
                catalogReady = PumpCatalogRootAdmissionSlice()
            else break end
            local observed = describe()
            manualTiming.catalogPhase, manualTiming.catalogKind = observed.phase, observed.kind
            manualTiming.catalogPumps, manualTiming.catalogWork = observed.pumps, observed.work
            manualTiming.waitReason = observed.reason
            manualTiming.slices = manualTiming.slices + 1
            local finished = StartupClock()
            timed = timed and finished ~= nil and finished >= before
            if timed then
                manualTiming.maxBatchMs = math.max(manualTiming.maxBatchMs,finished-started)
                if finished-started > MANUAL_MS then
                    manualTiming.overshoots = manualTiming.overshoots + 1
                end
                previous = finished
            else manualTiming.fallbackUpdates = manualTiming.fallbackUpdates + 1 end
            if ready or ordinaryOnly or not progressed or not timed or finished-started >= MANUAL_MS then break end
        end
        return ready, catalogReady
    end

    -- The same shared allowance when no manual request owns it. An eligible
    -- pending catalog mutation advances through several of the existing
    -- bounded slices in one update, inside ONE soft time allowance and ONE
    -- slice cap per update (MANUAL_MS / MANUAL_SLICES), counting the slices
    -- this update's ordinary maintenance already spent. Per-slice limits are
    -- unchanged, nothing else is accelerated, and a missing or invalid clock
    -- keeps the previous single slice. The loop yields at the earliest of:
    -- candidate completion or terminal failure, a binding or generation
    -- change (ownership loss, cancellation or publication), the allowance,
    -- the cap, and actual lack of progress reported by the catalog itself.
    local function PumpCatalogAdmissionBatch(preparationElapsed, preparationPumps)
        local catalog = Nexus.BuildCatalog
        local describe = catalog and catalog.ManualPreparationStatus
        if type(describe) ~= "function" then
            return PumpCatalogRootAdmissionSlice()
        end
        local initial = describe()
        -- Eligible means the pending product work and the admission that
        -- must follow it before anything can be served again. Ordinary
        -- maintenance is not accelerated: a retention or compaction walk
        -- keeps its previous single slice per update.
        if initial.kind == "maintenance" then
            return PumpCatalogRootAdmissionSlice()
        end
        local priorSlices = math.max(0,
            (initial.totalPumps or 0) - (preparationPumps or 0))
        local started = StartupClock()
        if priorSlices > 0 then
            started = started and preparationElapsed
                and started-preparationElapsed or nil
            if preparationElapsed ~= nil then
                manualTiming.driveMaxBatchMs = math.max(
                    manualTiming.driveMaxBatchMs or 0, preparationElapsed)
                if preparationElapsed > MANUAL_MS then
                    manualTiming.driveOvershoots = (manualTiming.driveOvershoots or 0) + 1
                end
            end
        end
        manualTiming.driveSlices = (manualTiming.driveSlices or 0) + priorSlices
        local catalogReady, spent = false, priorSlices
        for slice=1,MANUAL_SLICES do
            -- The cap counts every preparation slice this update has spent,
            -- whoever drove it, so no caller receives a second allowance.
            if spent >= MANUAL_SLICES then break end
            local before = StartupClock()
            local timed = started ~= nil and before ~= nil and before >= started
            if timed and before-started >= MANUAL_MS then break end
            if not timed and spent+1 > 1 then break end
            -- Nothing to admit: the owner-agreeing admitted root serves and no
            -- candidate exists. The slice would return at once and report
            -- ready, so this update records the same idle observation and
            -- pumps nothing (no status, pump result or root-state tables on
            -- every idle frame). The allowance checks above still decide first.
            if initial.ready then
                manualTiming.catalogPhase, manualTiming.catalogKind =
                    initial.phase, initial.kind
                manualTiming.catalogPumps, manualTiming.catalogWork =
                    initial.pumps, initial.work
                return true
            end
            local status = describe()
            if status.binding ~= initial.binding
                or status.generation ~= initial.generation then break end
            local progressed
            catalogReady, progressed = PumpCatalogRootAdmissionSlice()
            local observed = describe()
            manualTiming.catalogPhase, manualTiming.catalogKind =
                observed.phase, observed.kind
            manualTiming.catalogPumps, manualTiming.catalogWork =
                observed.pumps, observed.work
            manualTiming.driveSlices = (manualTiming.driveSlices or 0) + 1
            spent = math.max(spent + 1,
                (observed.totalPumps or 0) - (preparationPumps or 0))
            local finished = StartupClock()
            timed = timed and finished ~= nil and finished >= before
            if timed then
                manualTiming.driveMaxBatchMs = math.max(
                    manualTiming.driveMaxBatchMs or 0, finished-started)
                if finished-started > MANUAL_MS then
                    manualTiming.driveOvershoots = (manualTiming.driveOvershoots or 0) + 1
                end
            else
                manualTiming.driveFallbackUpdates =
                    (manualTiming.driveFallbackUpdates or 0) + 1
            end
            if catalogReady or not progressed or not timed
                or finished-started >= MANUAL_MS then break end
        end
        return catalogReady
    end

    function CompleteWorldEntry(event)
        local Adapter = dependencies.Adapter
        local Store = dependencies.Store
        -- B-03: the shared entry (retention request, Sync start or world
        -- entry with its channel join, DPS start) is owned before any adapter
        -- call below can raise an error. Before this, one error here left it
        -- unscheduled until the next loading screen while StartupStatus said
        -- ready. CompleteSharedWorldEntry still runs it once, on a later
        -- scheduler turn, and still holds it while the session is paused.
        sharedWorldEntryPending = true
        worldEntryFailure = nil
        -- The two adapter calls are isolated: an error is recorded under its
        -- owner (while that call keeps failing with the same error, a later
        -- entry does not record it again),
        -- the first one is named in StartupStatus().worldEntryFailure for this
        -- entry, and the rest of the sequence keeps its order. Return values
        -- keep their meanings and are not inspected.
        local function WorldEntryStep(source, callback, ...)
            local ok, err = RunIsolatedOwner(source, callback, ...)
            if ok or worldEntryFailure then return ok end
            local okText, text = pcall(ErrorText, err)
            if not okText or type(text) ~= "string" then text = "<unprintable>" end
            text = (text:gsub("[%c|]", " "))
            if #text > 160 then text = text:sub(1, 160) .. "..." end
            worldEntryFailure = {owner=source, error=text}
            return false
        end
        WorldEntryStep("Adapter.OnEvent", Adapter.OnEvent, event)
        -- Ordinary account registration, gated on readiness (1198-1206).
        SubmitOrdinaryRegistration()
        -- The client's own auto-accept option is changed only where the
        -- remembered prior value can be saved to restore it later. A read-only
        -- saved root keeps no such value, so start-up leaves the option as the
        -- player set it (automation still waits while it is on).
        local readOnlyRoot = Nexus.MainInternals.SavedRootReadOnlyV1
        if Store.Settings().autoPick
            and not (type(readOnlyRoot) == "function" and readOnlyRoot()) then
            Adapter.SetSoloPicker()
        end
        WorldEntryStep("Adapter.RequestSlots", Adapter.RequestSlots)
        local automation = EnsureAutomation()
        if dependencies.JournalTab then
            dependencies.JournalTab.TryInstall(automation.JournalData)
        end
    end

    local function CompleteSharedWorldEntry()
        if not communityReady or not sharedWorldEntryPending then return end
        -- Session pause (issue #171): community start-up integrity reached
        -- its safe boundary; the shared entry (retention request, Sync start
        -- or world entry with its channel join, DPS start) stays pending
        -- until the first unpaused update.
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return end
        sharedWorldEntryPending = false
        -- Retention maintenance (first observation and expiry of retention
        -- markers) runs through its own scheduler once the shared catalog is
        -- admitted, and only when retention markers exist. A request is
        -- bounded and coalesced; reads never start it.
        local catalog = Nexus.BuildCatalog
        local okStatus, catalogStatus = pcall(function()
            return catalog and type(catalog.Status)=="function" and catalog.Status() or nil
        end)
        if okStatus and type(catalogStatus)=="table"
            and (tonumber(catalogStatus.barrierCount) or 0) > 0
            and Nexus.DataRetention and type(Nexus.DataRetention.Request)=="function" then
            RunIsolatedOwner("DataRetention.Request", Nexus.DataRetention.Request,
                "shared catalog ready")
        end
        local Adapter=dependencies.Adapter
        if Nexus.Sync and Nexus.Codec then
            if not syncInitialized
                and type(Nexus.Sync.Init) == "function" then
                syncInitialized = RunIsolatedOwner("Sync.Init",
                    Nexus.Sync.Init, Nexus.Codec, Adapter)
            elseif syncInitialized
                and type(Nexus.Sync.OnWorldEntry) == "function" then
                RunIsolatedOwner("Sync.OnWorldEntry",
                    Nexus.Sync.OnWorldEntry)
            end
        end
        if Nexus.DpsCapture and not dpsInitialized
            and type(Nexus.DpsCapture.Init) == "function" then
            dpsInitialized = RunIsolatedOwner("DpsCapture.Init",
                Nexus.DpsCapture.Init, Adapter, Nexus.Sync)
        end
        if Nexus.LegacyQualificationRepair
            and Nexus.LegacyQualificationRepair.Init then
            local okRepair, repairReady, repairError = pcall(
                Nexus.LegacyQualificationRepair.Init)
            if not okRepair or repairReady == false then
                RecordError("LegacyQualificationRepair.Init",
                    okRepair and repairError or repairReady)
            end
        end
    end

    -- True while the catalog is asked for the player's own builds only.
    local function CommunityOnRequest()
        local catalog=Nexus.BuildCatalog
        if not (catalog and type(catalog.AdmissionScopeV1)=="function") then return false end
        local ok,requested=pcall(catalog.AdmissionScopeV1)
        return ok and requested=="own"
    end

    -- The one request that loads Community Builds in a deferred session. It
    -- asks the catalog for a complete admission (one ordinary rebind request,
    -- served by the scheduler turn) and hands the rest to the unchanged
    -- community start-up above. It starts nothing itself, and it is refused
    -- in every state but deferred, so no second request can restart a load.
    Nexus.MainInternals.LoadCommunityBuildsV1 = function()
        if not (initialized and communityDeferred) then return false end
        local catalog=Nexus.BuildCatalog
        if not (catalog and type(catalog.SetAdmissionScopeV1)=="function") then return false end
        local ok,err=pcall(catalog.SetAdmissionScopeV1,"full")
        if not ok then
            RecordError("BuildCatalog.SetAdmissionScopeV1",err)
            return false
        end
        communityDeferred,communityLoading=false,true
        startupTiming.communityState="loading"
        startupTiming.communityPhase=nil
        startupTiming.communityRecordsSeen=nil
        return true
    end

    -- An explicit Share of the player's own build in a deferred session needs
    -- the transport (its queue and the channel) for its announcement. This
    -- starts Sync alone, once, and is called only by the Share send seam
    -- after the local save committed (CommunityController
    -- StartOwnShareTransport): never when the saved Sync mode is Off, never
    -- while the session is paused, and never inbound work (see
    -- CommunityInboundHeldV1). Returns whether it is started.
    Nexus.MainInternals.PrepareOwnShareV1 = function()
        if not (initialized and communityDeferred) then return syncInitialized end
        if syncInitialized then return true end
        if not (Nexus.Sync and Nexus.Codec and type(Nexus.Sync.Init)=="function") then
            return false
        end
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return false end
        local policy=Nexus.SyncModePolicy
        if policy and type(policy.Mode)=="function" and policy.Mode()=="off" then return false end
        syncInitialized=RunIsolatedOwner("Sync.Init",Nexus.Sync.Init,Nexus.Codec,
            dependencies.Adapter)
        return syncInitialized
    end

    -- Inbound shared traffic is admitted only once community start-up is
    -- complete. Sync is normally started after that point, so this changes
    -- nothing for a complete start-up; it holds inbound work while Sync was
    -- started early for an own Share.
    Nexus.MainInternals.CommunityInboundHeldV1 = function()
        return not communityReady
    end

    -- The player's own DPS records are captured and saved in a deferred
    -- session too: the same owner, started once, at the settled state or the
    -- first unpaused update after it. It reads the player's own builds only;
    -- its announcements wait for the request (DpsCapture, CommunityController).
    local function StartOwnDpsCapture()
        if dpsInitialized or not communityDeferred then return end
        if not (Nexus.DpsCapture and type(Nexus.DpsCapture.Init)=="function") then return end
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return end
        dpsInitialized=RunIsolatedOwner("DpsCapture.Init",Nexus.DpsCapture.Init,
            dependencies.Adapter,Nexus.Sync)
    end

    -- One update of a deferred session: the player's own pending catalog
    -- write, an approved own Share waiting for it, and the transport turn of
    -- already admitted Share summaries. The same owners, order and allowance
    -- as the complete update below; nothing else of it runs.
    local function PumpDeferredCommunity(elapsed,preparationStarted,preparationPumps)
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then return end
        StartOwnDpsCapture()
        if dpsInitialized and Nexus.DpsCapture and dependencies.Adapter.Ready() then
            RunIsolatedOwner("DpsCapture.OnUpdate",Nexus.DpsCapture.OnUpdate,elapsed)
        end
        local finished=StartupClock()
        local preparationElapsed=preparationStarted and finished
            and finished>=preparationStarted and finished-preparationStarted or nil
        PumpCatalogAdmissionBatch(preparationElapsed,preparationPumps)
        local community=Nexus.CommunityBuilds
        if community and type(community.PumpPendingShare)=="function" then
            RunIsolatedOwner("CommunityBuilds.PumpPendingShare",community.PumpPendingShare)
        end
        if syncInitialized and Nexus.Sync and dependencies.Adapter.Ready()
            and type(Nexus.Sync.PumpExplicitShare)=="function" then
            RunIsolatedOwner("Sync.PumpExplicitShare",Nexus.Sync.PumpExplicitShare,elapsed)
        end
    end

    -- Community preparation is optional for local Wishlist/Echo use, but is
    -- still required before shared services can mutate, send, or publish.
    -- Automatic maintenance stays deferred until this job completes, retaining
    -- its cursor's stable-source assumptions. Reads never drive initialization.
    local function PumpCommunityStartup(updateStarted,preparationPumps)
        if communityReady then CompleteSharedWorldEntry();return true end
        if communityFailure or communityDeferred then return false end
        local community=Nexus.CommunityBuilds
        if not (community and type(community.Init)=="function") then
            communityReady=true
            startupTiming.communityPhase="complete"
            CompleteSharedWorldEntry()
            return true
        end
        local started=updateStarted or StartupClock()
        local previous=started
        local ticket=communityMutationTicket
        local sliceCount=0
        -- A requested load re-admits the catalog in the same timed batch the
        -- first admission used: the same slice cap and soft deadline, and one
        -- slice per update without a usable clock. That one slice may already
        -- be the rebind turn's, earlier in this update.
        local allowance=(ticket or communityLoading) and STARTUP_SLICES or 1
        if communityLoading and not started then
            local catalog=Nexus.BuildCatalog
            if catalog and type(catalog.PreparationPumpCount)=="function"
                and catalog.PreparationPumpCount()~=preparationPumps then allowance=0 end
        end
        for slice=1,allowance do
            if ticket and ticket.state~="pending" then break end
            local before=StartupClock()
            if started and before and before>=started
                and before-started>=STARTUP_MS then return false end
            local _,progressed=PumpCatalogRootAdmissionSlice()
            sliceCount=sliceCount+1
            if ticket and ticket.state~="pending" then break end
            local finished=StartupClock()
            if not progressed or not started or not finished or finished<previous
                or finished-started>=STARTUP_MS then break end
            previous=finished
        end
        -- Do not touch a cursor while an unrelated mutation is in flight.
        local catalog=Nexus.BuildCatalog
        local root=catalog and type(catalog.RootState)=="function" and catalog.RootState()
        if root and (root.state=="ROOT_ADMISSION_PENDING" or root.candidate)
            and not (ticket and ticket.state~="pending") then
            -- The catalog work may replace the root under the Community
            -- cursor. Its last position is not shown again until Init reports.
            startupTiming.communityProgressDone,startupTiming.communityProgressTotal=nil,nil
            startupTiming.communityRecordsSeen=nil
            return false
        end
        local before=StartupClock()
        if started and before and before>=started
            and before-started>=STARTUP_MS then return false end
        local ok,result=pcall(community.Init,dependencies.Adapter,dependencies.Model,
            started,math.max(0,STARTUP_SLICES-sliceCount))
        local finished=StartupClock()
        if before and finished and finished>=before then
            startupTiming.communityMaxMs=math.max(
                startupTiming.communityMaxMs or 0,finished-before)
            startupTiming.communityTotalMs=(startupTiming.communityTotalMs or 0)
                +finished-before
        end
        startupTiming.communityPhase=type(result)=="table" and result.phase or nil
        startupTiming.communityProgressDone=type(result)=="table" and result.progressDone or nil
        startupTiming.communityProgressTotal=type(result)=="table" and result.progressTotal or nil
        startupTiming.communityRecordsSeen=type(result)=="table" and result.recordsSeen or nil
        communityMutationTicket=type(result)=="table" and result.mutationTicket or nil
        if not ok or type(result)=="table" and result.state=="failed" then
            communityFailure=not ok and ErrorText(result) or result.reason
                or "COMMUNITY_STARTUP_FAILED"
            startupTiming.communityState="failed"
            RecordError("CommunityBuilds.Init",communityFailure)
            return false
        end
        if type(result)=="table" and result.state=="pending" then return false end
        communityMutationTicket=nil
        if CommunityOnRequest() then
            -- The player's own builds are prepared. Everything that needs the
            -- other players' saved rows (shared world entry, Sync, repair,
            -- retention, maintenance and hashes) waits for the request.
            communityDeferred=true
            StartOwnDpsCapture()
            startupTiming.communityState="deferred"
            startupTiming.communityProgressDone,startupTiming.communityProgressTotal=nil,nil
            return false
        end
        communityReady,communityLoading=true,false
        startupTiming.communityState="ready"
        startupTiming.communityReadyAt=GetTime()
        CompleteSharedWorldEntry()
        return true
    end

    local function OnEvent(event, arg1, arg2, arg3, arg4,
                           arg5, arg6, arg7, arg8, arg9)
        if event == "ADDON_LOADED" then
            if arg1 == "Nexus" then
                -- Before the login enter. A frame created inside that enter
                -- does not receive it.
                if Nexus.OrbRuntime and type(Nexus.OrbRuntime.ObserveLifecycle) == "function" then
                    pcall(Nexus.OrbRuntime.ObserveLifecycle)
                end
                local storeReady = false
                if Nexus.Store and Nexus.Store.Init then
                    local okStore, storeResult =
                        BindStoreAuthority(Nexus.Store)
                    storeReady = okStore and StoreResultIsReady(storeResult)
                    -- The bind slice legitimately returns pending here: the
                    -- coordinator has further slices to run and the scheduler
                    -- owns dispatching them (lines 1203-1204), so on a real
                    -- login this is the ordinary path and recording it would
                    -- raise an initialization error on every single login.
                    -- Pending is only a normal steady state when something
                    -- owns advancing it: with no coordinator, a pending result
                    -- never resolves and is still reported. Dependents stay
                    -- withheld in both cases.
                    if factoryFailure then
                        -- B-12: recorded once, under the factory owner.
                        storeReady = false
                    elseif not okStore then
                        RecordStoreError(storeResult)
                    elseif not storeReady
                        and not (StoreResultIsPending(storeResult)
                            and bootstrapCoordinator ~= nil) then
                        RecordStoreError(StoreResultReason(storeResult))
                    end
                end
                if storeReady and Nexus.DiagnosticLogs and Nexus.DiagnosticLogs.Init then
                    local okLogs, initializedLogs, errLogs =
                        pcall(Nexus.DiagnosticLogs.Init, Database())
                    if not okLogs or initializedLogs == false then
                        RecordError("DiagnosticLogs.Init",
                            okLogs and errLogs or initializedLogs)
                    end
                end
            elseif arg1 == "StutterAlert" and initialized then
                RegisterStutterAlertProvider()
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- Created during this dispatch: the new frame is not in the
            -- current event snapshot, so record the enter once here.
            local noteEnter = false
            if Nexus.OrbRuntime and type(Nexus.OrbRuntime.ObserveLifecycle) == "function" then
                local okCreated, created = pcall(Nexus.OrbRuntime.ObserveLifecycle)
                noteEnter = okCreated and created == true
            end
            -- Bootstrap advances bounded work per scheduler turn, so
            -- world entry can arrive while authority is still pending. The
            -- request is recorded and completed on the turn the coordinator
            -- reaches STORE_READY; it is never driven to readiness here.
            worldEntryPending = true
            if startupTiming.worldEnteredAt == nil then
                startupTiming.worldEnteredAt = GetTime()
            end
            -- A still-pending bootstrap is the normal startup path, not a
            -- fault, so it is not reported as a Store error here. With no
            -- coordinator (a Store stub) behaviour is unchanged: Initialize
            -- runs now and its explicit result alone decides readiness.
            if bootstrapCoordinator == nil or BootstrapCoordinatorIsReady() then
                local started=StartupClock()
                Initialize()
                if initialized then
                    worldEntryPending = false
                    CompleteWorldEntry(event)
                    startupTiming.readyAt=GetTime()
                    startupTiming.readySeconds=startupTiming.readyAt
                        - startupTiming.worldEnteredAt
                end
                local finished=StartupClock()
                if started and finished and finished>=started then
                    startupTiming.maxUpdateMs=math.max(
                        startupTiming.maxUpdateMs,finished-started)
                end
            end
            if noteEnter and Nexus.OrbRuntime
                and type(Nexus.OrbRuntime.NoteWorldEnter) == "function" then
                pcall(Nexus.OrbRuntime.NoteWorldEnter)
            end
        elseif event == "PLAYER_LEVEL_UP" then
            if initialized then dependencies.Adapter.OnEvent(event) end
        elseif event == "PLAYER_REGEN_DISABLED" then
            if initialized and dpsInitialized and Nexus.DpsCapture then
                RunIsolatedOwner("DpsCapture.OnCombatStart",
                    Nexus.DpsCapture.OnCombatStart)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if initialized and dpsInitialized and Nexus.DpsCapture then
                RunIsolatedOwner("DpsCapture.OnCombatEnd",
                    Nexus.DpsCapture.OnCombatEnd)
            end
        elseif event == "CHAT_MSG_CHANNEL" then
            if initialized and syncInitialized and Nexus.Sync then
                local want = Nexus.Sync.ChannelName()
                local bare = type(arg9) == "string" and arg9:lower() or nil
                local numbered = nil
                if type(arg4) == "string" then
                    numbered = (arg4:lower():gsub("^%s*%d+%.%s*", ""))
                end
                if bare == want or numbered == want then
                    local ok, err = pcall(Nexus.Sync.HandleNativeChannelIncoming, arg1, arg2)
                    if not ok then
                        RecordError("Sync.HandleIncoming", err)
                        Nexus.Sync.LogEvent("RX", "handler ERROR: %s", ErrorText(err))
                    end
                elseif type(arg1) == "string" and arg1:find("^WLR") then
                    Nexus.Sync.LogEvent("RX",
                        "MISMATCH arg4=%q arg9=%q (wanted %q)",
                        tostring(arg4), tostring(arg9), want)
                end
            end
        end
    end

    -- Inclusive sub-step timers inside lifecycle.update (Performance paths
    -- lifecycle.phase.*, aggregate-only). Begin returns nil while Performance
    -- is disabled or has no clock; Finish then does nothing.
    local function PhaseBegin(name)
        local performance = Nexus.Performance
        return performance and performance.Begin and performance.Begin(name) or nil
    end
    local function PhaseFinish(name, startedAt)
        if startedAt == nil then return end
        local performance = Nexus.Performance
        if performance and performance.Finish then performance.Finish(name, startedAt) end
    end

    local function RunUpdate(elapsed,updateStarted)
        if elapsed and elapsed > LAG_THRESHOLD then
            local now = GetTime and GetTime() or 0
            if now - lagWarnedAt > LAG_WARN_COOLDOWN then
                lagWarnedAt = now
                Nexus.lastLagElapsed = elapsed
            end
        end
        if not initialized then
            -- Only startup uses the amended timed batch. Rebind, maintenance,
            -- and post-ready mutation scheduling below remain one-slice paths.
            -- Dependents are released only when the coordinator itself reaches
            -- STORE_READY (line 1519), never because this call completed.
            if bootstrapCoordinator ~= nil or worldEntryPending then
                if bootstrapPumping then return end
                local result = bootstrapCoordinator and PumpBootstrapBatch(updateStarted)
                local failed = type(result) == "table"
                    and result.state == "failed"
                if worldEntryPending
                    and (failed or bootstrapCoordinator==nil or BootstrapCoordinatorIsReady()) then
                    Initialize(updateStarted)
                    if initialized then
                        worldEntryPending = false
                        CompleteWorldEntry("PLAYER_ENTERING_WORLD")
                        startupTiming.readyAt = GetTime()
                        if startupTiming.worldEnteredAt ~= nil then
                            startupTiming.readySeconds = startupTiming.readyAt
                                - startupTiming.worldEnteredAt
                        end
                    elseif failed or initFailure or factoryFailure
                        or startupTiming.rootRefused then
                        -- Terminal authority failure, a required
                        -- initialization owner failed, or (B-12) the authority
                        -- factory raised an error. The attributed reason was
                        -- recorded once; dependents stay withheld and nothing
                        -- retries (line 1519).
                        worldEntryPending = false
                    end
                end
            end
            return
        end
        local preparationPumps = 0
        local catalog = Nexus.BuildCatalog
        if catalog and type(catalog.PreparationPumpCount)=="function" then
            preparationPumps = catalog.PreparationPumpCount()
        elseif catalog and type(catalog.ManualPreparationStatus)=="function" then
            preparationPumps = catalog.ManualPreparationStatus().totalPumps
        end
        local preparationStarted = StartupClock()
        -- One authority rebind slice per scheduler turn, before any consumer
        -- reads this frame, so a character-identity change is re-proved by the
        -- coordinator rather than by a read.
        local phaseStarted = PhaseBegin("lifecycle.phase.rebind")
        PumpAuthorityRebind()
        PhaseFinish("lifecycle.phase.rebind", phaseStarted)
        -- One post-ready Store mutation slice per turn, before consumer reads.
        phaseStarted = PhaseBegin("lifecycle.phase.store")
        PumpStoreMutationSlice()
        PhaseFinish("lifecycle.phase.store", phaseStarted)
        if not communityReady then
            -- Early return before the catalog, hash and adapter gate: those
            -- three were not evaluated in this update.
            syncGate.reason, syncGate.owner = communityDeferred
                and "community-not-loaded" or "community-startup", "none"
            syncGate.adapterReady, syncGate.catalogReady, syncGate.hashesReady = nil, nil, nil
            phaseStarted = PhaseBegin("lifecycle.phase.community")
            if communityDeferred then
                PumpDeferredCommunity(elapsed,preparationStarted,preparationPumps)
            else
                PumpCommunityStartup(updateStarted,preparationPumps)
            end
            PhaseFinish("lifecycle.phase.community", phaseStarted)
            local adapter=dependencies.Adapter
            if adapter.Ready() then
                local automation=EnsureAutomation()
                if automation then automation.OnUpdate(elapsed) end
            end
            return
        end
        -- Whole-addon session pause (issue #171). The authority rebind and
        -- the Store slice above still reach their safe boundary. No routine
        -- maintenance, shared world entry, catalog or hash admission, Share
        -- pump or Sync producer runs. Retained Sync work keeps its absolute
        -- expiry (Sync.OnUpdate does only that while paused), a combat
        -- capture ends unrecorded, and automation still observes results
        -- while every action it could take refuses at its own gate.
        if Nexus.SessionPause and Nexus.SessionPause.IsPaused() then
            syncGate.reason, syncGate.owner = "session-paused", "none"
            if syncInitialized and Nexus.Sync
                and type(Nexus.Sync.UpdatePendingRequestStatus)=="function" then
                RunIsolatedOwner("Sync.UpdatePendingRequestStatus",
                    Nexus.Sync.UpdatePendingRequestStatus)
            end
            if syncInitialized and Nexus.Sync then
                RunIsolatedOwner("Sync.OnUpdate", Nexus.Sync.OnUpdate, elapsed)
            end
            if not dependencies.Adapter.Ready() then return end
            if dpsInitialized and Nexus.DpsCapture then
                RunIsolatedOwner("DpsCapture.OnUpdate",
                    Nexus.DpsCapture.OnUpdate, elapsed)
            end
            local automation = EnsureAutomation()
            if automation then automation.OnUpdate(elapsed) end
            return
        end
        phaseStarted = PhaseBegin("lifecycle.phase.maintenance")
        CompleteSharedWorldEntry()
        if bootstrapCoordinator and bootstrapCoordinator.StartAutomaticMaintenance then
            local ok,result=pcall(bootstrapCoordinator.StartAutomaticMaintenance,bootstrapCoordinator)
            if (not ok or type(result)=="table" and result.state=="failed")
                and not maintenanceFailureRecorded then
                maintenanceFailureRecorded=true
                RecordStoreError(ok and StoreResultReason(result) or result)
            end
        end
        PhaseFinish("lifecycle.phase.maintenance", phaseStarted)
        local preparationFinished = StartupClock()
        local preparationElapsed = preparationStarted and preparationFinished
            and preparationFinished >= preparationStarted
            and preparationFinished-preparationStarted or nil
        -- MASTER-W2-006/W2-008: Sync is the only frame owner that consumes
        -- catalog and compatibility-hash state, so it alone waits for the
        -- pending catalog slice and the one cache slice. DPS capture and
        -- automation keep their per-frame turn; their own catalog writes are
        -- retained pending tickets and never block the frame.
        local manualOwner
        if syncInitialized and Nexus.Sync and type(Nexus.Sync.UpdatePendingRequestStatus)=="function" then
            local ok, _, owner = RunIsolatedOwner("Sync.UpdatePendingRequestStatus",
                Nexus.Sync.UpdatePendingRequestStatus)
            if ok then manualOwner = owner end
        end
        if manualOwner then
            manualUpdateActive = true
            manualTiming.updates = manualTiming.updates + 1
            if observedManualOwner ~= manualOwner then
                observedManualOwner = manualOwner
                manualTiming.startedAt, manualTiming.readyAt, manualTiming.sentAt = GetTime(), nil, nil
            end
        end
        local catalogReady, buildHashesReady
        -- The manual batch also runs its hash slices; they are part of
        -- lifecycle.phase.catalog for that update.
        phaseStarted = PhaseBegin("lifecycle.phase.catalog")
        if manualOwner then
            buildHashesReady, catalogReady = PumpManualPreparationBatch(manualOwner, preparationElapsed, preparationPumps)
            PhaseFinish("lifecycle.phase.catalog", phaseStarted)
        else
            catalogReady = PumpCatalogAdmissionBatch(preparationElapsed,
                preparationPumps)
            PhaseFinish("lifecycle.phase.catalog", phaseStarted)
            if catalogReady then
                phaseStarted = PhaseBegin("lifecycle.phase.hashes")
                buildHashesReady = PumpBuildHashCacheSlice()
                PhaseFinish("lifecycle.phase.hashes", phaseStarted)
            end
        end
        -- Give one explicitly approved Share the next normal admission turn
        -- before Sync can start another incoming write. This does not pump or
        -- bypass catalog work. A new write invalidates the prepared hash view.
        local community = Nexus.CommunityBuilds
        local shareGate
        if community and type(community.PumpPendingShare) == "function" then
            phaseStarted = PhaseBegin("lifecycle.phase.share")
            local ok, pending, submitted = RunIsolatedOwner("CommunityBuilds.PumpPendingShare",
                community.PumpPendingShare)
            PhaseFinish("lifecycle.phase.share", phaseStarted)
            if not ok or pending then catalogReady = false end
            if not ok or pending or submitted then buildHashesReady = false end
            -- This one pump serves a pending Share and a pending local removal;
            -- the label names the shared gate, not which of the two is pending.
            shareGate = not ok and "community-operation-error"
                or pending and "community-operation-pending"
                or submitted and "community-operation-submitted" or nil
        end
        if catalogReady then
            if manualOwner and buildHashesReady and manualTiming.readyAt == nil then
                manualTiming.readyAt = GetTime()
            end
        end
        local Adapter = dependencies.Adapter
        local adapterReady = Adapter.Ready()
        syncGate.owner = manualOwner and "manual-request" or "none"
        syncGate.adapterReady = adapterReady == true
        syncGate.catalogReady, syncGate.hashesReady = catalogReady == true, buildHashesReady == true
        syncGate.reason = not adapterReady and "adapter-not-ready"
            or not (syncInitialized and Nexus.Sync) and "sync-not-initialized"
            or shareGate or not catalogReady and "catalog-not-ready"
            or not buildHashesReady and "hashes-not-ready" or "open"
        if not (adapterReady and catalogReady and buildHashesReady)
            and syncInitialized and Nexus.Sync and type(Nexus.Sync.Housekeep)=="function" then
            -- One transport turn per frame. Prepared manual Share bytes do
            -- not depend on a later catalog/hash candidate. Everything else
            -- retains the full readiness gate and passive expiry handling.
            phaseStarted = PhaseBegin("lifecycle.phase.transport")
            if adapterReady and type(Nexus.Sync.PumpPreparedShare)=="function" then
                RunIsolatedOwner("Sync.PumpPreparedShare", Nexus.Sync.PumpPreparedShare, elapsed)
            else
                RunIsolatedOwner("Sync.Housekeep", Nexus.Sync.Housekeep)
            end
            PhaseFinish("lifecycle.phase.transport", phaseStarted)
        end
        if not adapterReady then return end
        if syncInitialized and Nexus.Sync and catalogReady and buildHashesReady then
            RunIsolatedOwner("Sync.OnUpdate", Nexus.Sync.OnUpdate, elapsed)
            if manualOwner and manualTiming.sentAt==nil and type(Nexus.Sync.Stats)=="function"
                and Nexus.Sync.Stats().queueOutcome=="sent" then manualTiming.sentAt=GetTime() end
        end
        if dpsInitialized and Nexus.DpsCapture then
            RunIsolatedOwner("DpsCapture.OnUpdate",
                Nexus.DpsCapture.OnUpdate, elapsed)
        end
        -- Runtime saturation: one chat line per full category and session,
        -- when that category first refuses a change. The line names what is
        -- refused. Existing data and the Leaderboard stay available;
        -- /nexus status keeps the retained counts.
        if catalogReady then
            local catalog = Nexus.BuildCatalog
            local refused = catalog and type(catalog.SaturationRefusals) == "function"
                and catalog.SaturationRefusals() or 0
            -- The record is read only when the refusal count changed.
            if refused > 0 and refused ~= startupTiming.saturationSeen
                and type(catalog.SaturationSummary) == "function" then
                startupTiming.saturationSeen = refused
                local record = catalog.SaturationSummary() or {}
                local noticed = startupTiming.saturationNoticed or {}
                startupTiming.saturationNoticed = noticed
                for _, line in ipairs({
                    {"refusedBuilds", "main.chat.saturation_builds"},
                    {"refusedTombstones", "main.chat.saturation_tombstones"},
                    {"refusedBarriers", "main.chat.saturation_barriers"},
                    {"refusedCatalog", "main.chat.saturation_catalog"},
                }) do
                    if not noticed[line[1]] and (tonumber(record[line[1]]) or 0) > 0 then
                        noticed[line[1]] = true
                        -- Two reviewed sentences on one line, joined here.
                        local first, firstSource = NoticeText(line[2])
                        local rest, restSource = NoticeText("main.chat.saturation_still_available")
                        PrintText(first .. " " .. rest, (firstSource == "candidate"
                            or restSource == "candidate") and "candidate" or "base")
                    end
                end
            end
        end
        local automation = EnsureAutomation()
        if automation then automation.OnUpdate(elapsed) end
    end

    local function FinishStartupUpdate(started, wasStartup, ...)
        -- Presentation never drives readiness. The module throttles snapshots;
        -- any UI failure is isolated from the already executed lifecycle work.
        if Nexus.LoadingStatus and type(Nexus.LoadingStatus.Update)=="function" then
            local loadingStarted = PhaseBegin("lifecycle.loading-status")
            RunIsolatedOwner("LoadingStatus.Update",Nexus.LoadingStatus.Update)
            PhaseFinish("lifecycle.loading-status", loadingStarted)
        end
        if started ~= nil then
            local finished = StartupClock()
            if finished ~= nil and finished >= started then
                if manualUpdateActive then
                    manualTiming.maxUpdateMs = math.max(manualTiming.maxUpdateMs,finished-started)
                elseif wasStartup then
                    startupTiming.maxUpdateMs = math.max(
                        startupTiming.maxUpdateMs, finished - started)
                end
            end
        end
        return ...
    end

    local function OnUpdate(elapsed)
        -- Include dependent initialization and world-entry completion in the
        -- observed full update cost, not just the soft-budget coordinator loop.
        local started
        local wasStartup = not initialized and not bootstrapPumping
        manualUpdateActive = false
        if not bootstrapPumping then started = StartupClock() end
        local performance = Nexus and Nexus.Performance
        if performance and type(performance.Measure) == "function" then
            return FinishStartupUpdate(started, wasStartup,
                performance.Measure("lifecycle.update", RunUpdate, elapsed,started))
        end
        return FinishStartupUpdate(started, wasStartup, RunUpdate(elapsed,started))
    end

    local M = {}
    -- Explicit keep-current / preserve-legacy recovery. Pass-throughs to the
    -- bootstrap coordinator that waits on the decision; neither pumps, binds
    -- or resumes it. An error inside the coordinator is reported, not thrown.
    local function LegacyRecovery(method, ...)
        local coordinator = bootstrapCoordinator
        if coordinator == nil or type(coordinator[method]) ~= "function" then
            return {state="notWaiting"}
        end
        local ok, result = pcall(coordinator[method], coordinator, ...)
        if not ok or type(result) ~= "table" then
            -- Session memory only, as for every Store failure: a persistent
            -- diagnostic write must not touch a root that is waiting on this.
            RecordStoreError(ok and "non-table result" or result)
            return {state="failed", reason="PRESERVATION_FAILED"}
        end
        return result
    end
    function M.LegacyRecoveryStatus()
        local result = LegacyRecovery("LegacyRecoveryStatus")
        return result.state == "failed" and {state="none"} or result
    end
    function M.LegacyRecoveryOffer() return LegacyRecovery("LegacyRecoveryOffer") end
    function M.ConfirmLegacyRecovery(code)
        return LegacyRecovery("ConfirmLegacyRecovery", code)
    end

    function M.Initialize() return Initialize() end
    function M.IsInitialized() return initialized end
    function M.OnEvent(...) return OnEvent(...) end
    function M.OnUpdate(elapsed) return OnUpdate(elapsed) end
    function M.RefreshPanel()
        if not initialized or not dependencies.Adapter.Ready() then return false end
        local automation = EnsureAutomation()
        return automation
            and automation.RunFullStep("explicit", "RefreshPanel.Step") or false
    end
    return M
end
