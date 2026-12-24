-- Nexus: core/Store.lua
-- SavedVariables ownership ONLY (global: NexusDB): settings
-- plus per-character safety state. core/ may touch SavedVariables and
-- UnitName; nothing else. Main calls Store.Init() at ADDON_LOADED --
-- never earlier (the client replaces the global when the file loads).

Nexus = Nexus or {}
local Identity = assert(Nexus.Identity,
    "Nexus Identity must load before Store")
local Store = {}
Nexus.Store = Store

-- MASTER-RC-013. AuthorityBootstrapCoordinatorV1 is startup sequencing, not
-- consumer API. Architecture line 1912 fixes the public Store inventory at
-- exactly nine exports ("The nine-export public Store inventory therefore
-- remains exact"), while line 1202 requires core/MainLifecycle.lua to CREATE
-- the coordinator before calling Store.Init -- so the constructor must be
-- reachable from another module without being a Store facade export.
--
-- Nexus.MainInternals is this codebase's established internals seam for
-- exactly that shape: Lifecycle, ViewModel, AutomationRuntime, Commands and
-- Diagnostics are all registered there as factories and none of them is a
-- public export or part of any facade inventory. The coordinator factory is
-- the same shape and belongs there.
--
-- `owner` binds the factory to this exact Store module, so a stub Store never
-- resolves a real coordinator and the readiness negative controls keep their
-- meaning.
if type(Nexus.MainInternals) ~= "table" then Nexus.MainInternals = {} end
local AuthorityBootstrap = {owner=Store}
Nexus.MainInternals.AuthorityBootstrap = AuthorityBootstrap

-- MASTER-RC-001, architecture lines 1907-1912. StoreAuthorityOwnerV1 owns the
-- two COUNTED PRIVATE mutation entries the architecture names by hand:
-- `UpdateSettingsV1` and `UpdateStateV1`, "callable only by the static internal
-- caller inventory... The nine-export public Store inventory therefore remains
-- exact." They live on the internals seam for exactly that reason -- putting
-- either on the `Store` facade would break the nine-export inventory RAW-01
-- fixes, and line 1912 rejects a public alias outright.
--
-- `owner` binds them to this exact Store module, the same shape
-- AuthorityBootstrap already uses, so a stub Store resolves no writer.
local StoreAuthorityOwner = {owner=Store}
Nexus.MainInternals.StoreAuthorityOwner = StoreAuthorityOwner

-- MASTER-RC-001. Store.State returns a BOUNDED DEFENSIVE COPY, and the same
-- copy for as long as the underlying row has not changed.
--
-- Detachment alone is not sufficient: handing back a freshly allocated table on
-- every read makes every read look like a change to the product's
-- identity-based change detection (static automation caches, association churn
-- guards, refresh budgets), which rebuild on reference inequality. Measured:
-- 17 fixtures failed on exactly that, e.g. "five-second fallback rebuilt
-- unchanged static automation". A per-revision snapshot preserves BOTH
-- properties -- the caller can never reach durable state through the return,
-- and an unchanged row keeps a stable identity.
--
-- The snapshot is invalidated by revision (bumped by every UpdateStateV1), by
-- owner key, and by database identity, so a rebind or reload cannot serve a
-- stale row.
local stateRevision = 0
local stateSnapshot, stateSnapshotOwner, stateSnapshotDb, stateSnapshotRevision
local stateSnapshotSource

-- Every path that mutates a character row must call this. Verified by direct
-- search rather than assumed: the mutation paths are UpdateStateV1, the bounded
-- STORE_CHAR_MIGRATION_PENDING row work (which calls EnsureStateShape and
-- FillMissing on the live row), and the `db.chars = {}` initialization. All
-- three call it. Test fixtures that assign db.chars[...] directly are caught by
-- the source-row identity check in Store.State instead.
local function InvalidateStateSnapshot()
    stateRevision = stateRevision + 1
    stateSnapshot = nil
    stateSnapshotSource = nil
end

-- Structural equality against the cached snapshot, used to decide whether a
-- write actually changed anything the cache depends on.
local function SameAsSnapshot(left, right, seen)
    if left == right then return true end
    if type(left) ~= "table" or type(right) ~= "table" then return false end
    seen = seen or {}
    if seen[left] and seen[left][right] then return true end
    seen[left] = seen[left] or {}
    seen[left][right] = true
    for key, value in pairs(left) do
        if not SameAsSnapshot(value, right[key], seen) then return false end
    end
    for key in pairs(right) do
        if left[key] == nil then return false end
    end
    return true
end

-- MASTER-RC-001: the durable-bundle owner sources `storeData` from here, the
-- same way it sources `loadoutEvidence` from the evidence owner. Declared on
-- the internals seam so the public Store inventory stays at nine.
function AuthorityBootstrap.DurableStoreData(db)
    return AuthorityBootstrap.__storeData and AuthorityBootstrap.__storeData(db)
end

-- The metering contract, published for measurement rather than kept private, so
-- a test can assert the arithmetic instead of trusting it.
function AuthorityBootstrap.SourceBounds()
    return AuthorityBootstrap.__bounds and AuthorityBootstrap.__bounds()
end

function AuthorityBootstrap.PumpCaps()
    return AuthorityBootstrap.__caps and AuthorityBootstrap.__caps()
end

-- Versioned shape changes are additive and ordered. User preferences,
-- per-character safety state, and unknown/future fields are never rebuilt
-- merely because the shipped defaults or schema version changed.
local SETTINGS_VERSION = 2
local LEGACY_MIGRATION_NAMESPACE = "nexusStoreMigrations"
local LEGACY_MIGRATION_KEY = "wishlistRealizerDB"
local LEGACY_MIGRATION_VERSION = 1

local function DeepCopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = DeepCopy(v) end
    return out
end

local function FillMissing(target, defaults)
    if type(target) ~= "table" or type(defaults) ~= "table" then return end
    for key, default in pairs(defaults) do
        local current = target[key]
        if current == nil then
            target[key] = DeepCopy(default)
        elseif type(current) == "table" and type(default) == "table" then
            -- Lists are atomic user choices: an explicitly empty anchorNames
            -- list must not be repopulated from shipped numeric entries.
            local isList = false
            for defaultKey in pairs(default) do
                if type(defaultKey) == "number" then isList = true; break end
            end
            if not isList then FillMissing(current, default) end
        end
    end
end

local function FreshState()
    return {
        tomeTogglePending = {}, -- [leverId] = { t=sentAtTime, want=bool }
        priorAutoAccept = nil,  -- autoAcceptLoadoutEchoes before we touched it
        flagDemotions = {},     -- [flagName] = reason (runtime self-check)
        recordedPicks = {},     -- legacy: no longer written or read (#62); kept so saved data round-trips
        loadoutWishlists = {},  -- [numbered loadout slot] = stable designed-wishlist identity
    }
end

local function EnsureStateShape(state)
    if type(state) ~= "table" then return FreshState() end
    for _, field in ipairs({
        "tomeTogglePending", "flagDemotions", "recordedPicks", "loadoutWishlists",
    }) do
        if type(state[field]) ~= "table" then state[field] = {} end
    end
    return state
end

-- Returned while the real store is unusable (pre-Init call, or
-- UnitName not yet real -- addendum B5: never latch a bad char key).
-- Deliberately never merged into the persisted store.
local transientState
local transientSettings

local function NormalizeVersion(value)
    value = tonumber(value)
    if not value or value ~= value or value < 0 or value >= math.huge
        or value ~= math.floor(value) then
        return 0
    end
    return value
end

-- Saved settings formats 3 to 5 are not newer than this build. The earlier
-- Better Nexus test line (archived 58b815b) wrote them, and Good Enough Nexus
-- up to 1.96.6 (SchmidtCode/Good-Enough-Nexus 7bd6b86, core/Store.lua blob
-- f3f43e4), which forked from that line, still does. Their only migrations
-- are: 3 normalizes syncMode and the community-retention numbers, 4 adds the
-- accountCharacters ledger, 5 removes "name@unknown" ledger rows. The stored
-- shapes stay readable here. Such a marker is accepted only when the data also
-- shows those postconditions ("known"); otherwise it stays read-only
-- ("unverified"). A marker above 5 stays "future". The saved marker is never
-- lowered or rewritten, so the other version can still read the same data.
-- If SETTINGS_VERSION is ever raised to 3 or more, this range must be revisited.
local SavedFormat = {FIRST=3, LAST=5, cache=setmetatable({}, {__mode="k"}),
    SYNC_MODES={off=true, manual=true, automatic=true},
    RETENTION={"communityRetentionMaxTotal", "communityRetentionMaxPerClass",
        "communityRetentionMaxPerAuthor", "communityRetentionCharacterBest",
        "communityRetentionPersonalFingerprints",
        "communityRetentionBuildFingerprints", "communityRetentionTopPerCategory",
        "communityRetentionMinPerClassPerCategory", "communityRetentionTopAverage",
        "communityRetentionMinAveragePerClass", "communityRetentionOtherRemoteBuilds"}}

-- The first field that breaks a postcondition of the given format, or nil.
function SavedFormat.Violation(db, version)
    local settings, chars = rawget(db, "settings"), rawget(db, "chars")
    if type(settings) ~= "table" or getmetatable(settings) ~= nil then return "settings" end
    if type(chars) ~= "table" or getmetatable(chars) ~= nil then return "chars" end
    local mode = rawget(settings, "syncMode")
    if mode ~= nil and not SavedFormat.SYNC_MODES[mode] then return "settings.syncMode" end
    for _, key in ipairs(SavedFormat.RETENTION) do
        local value = rawget(settings, key)
        if value ~= nil and not (type(value) == "number" and value == value
            and value >= 0 and value < math.huge and value == math.floor(value)) then
            return "settings." .. key
        end
    end
    if version < 4 then return nil end
    local ledger = rawget(db, "accountCharacters")
    if type(ledger) ~= "table" or getmetatable(ledger) ~= nil then
        return "accountCharacters"
    end
    if version < 5 then return nil end
    local rows = 0
    for key, row in pairs(ledger) do
        rows = rows + 1
        if rows > 4096 or type(key) ~= "string" or type(row) ~= "table"
            or key:lower():match("@unknown$") then
            return "accountCharacters"
        end
    end
    return nil
end

-- Returns "supported" | "known" | "unverified" | "future", the saved version,
-- and the failing field of an unverified format. The verdict is cached per
-- database and top-level tables, so repeated reads do not walk the ledger.
function SavedFormat.Classify(db)
    if type(db) ~= "table" then return "supported", 0 end
    -- Only an ABSENT marker is an unversioned save. A present marker must be a
    -- finite whole number of 0 or more; anything else (6.5, -1, NaN, inf, any
    -- string including "5", a boolean or a table) is "malformed": kept
    -- unchanged and read-only, never coerced to 0, stamped or lowered.
    local raw = rawget(db, "settingsVersion")
    if raw ~= nil and not (type(raw) == "number" and raw == raw and raw >= 0
        and raw < math.huge and raw == math.floor(raw)) then
        return "malformed", nil, nil
    end
    local version = NormalizeVersion(raw)
    if version <= SETTINGS_VERSION then return "supported", version end
    if version < SavedFormat.FIRST or version > SavedFormat.LAST then
        return "future", version
    end
    local settings, chars = rawget(db, "settings"), rawget(db, "chars")
    local ledger = rawget(db, "accountCharacters")
    local cached = SavedFormat.cache[db]
    if cached and cached.version == version and cached.settings == settings
        and cached.chars == chars and cached.ledger == ledger then
        return cached.class, version, cached.field
    end
    local field = SavedFormat.Violation(db, version)
    local class = field and "unverified" or "known"
    SavedFormat.cache[db] = {version=version, settings=settings, chars=chars,
        ledger=ledger, class=class, field=field}
    return class, version, field
end

local function HasFutureSettingsOwner(db)
    local class = SavedFormat.Classify(db)
    return class == "future" or class == "unverified" or class == "malformed"
end

-- The player's own explicit Sync mode choice (Build Library "Sync mode...").
-- An optional account-level preference, separate from the old `syncMode`
-- field, and absent unless the player applied a choice. Not a default, not a
-- migration and not part of any format marker or its classification.
SavedFormat.CHOICE_KEY = "nexusSyncModeChoice"

-- The valid explicit choice stored in a supported (format 2 or earlier) or
-- accepted known (3-5) root, or nil. Any other root keeps its graph and its
-- current behavior exactly, so a value there is not read.
function SavedFormat.ExplicitSyncMode(db, class)
    class = class or SavedFormat.Classify(db)
    if (class ~= "supported" and class ~= "known") or type(db) ~= "table" then return nil end
    local settings = rawget(db, "settings")
    if type(settings) ~= "table" or getmetatable(settings) ~= nil then return nil end
    local choice = rawget(settings, SavedFormat.CHOICE_KEY)
    if SavedFormat.SYNC_MODES[choice] then return choice end
    return nil
end

-- Read-only: the Sync mode this build honors. The player's own valid explicit
-- choice comes first. Without one, today's rule applies unchanged: only an
-- accepted saved format 3-5 carries an inherited choice ("off" or "manual");
-- every other profile, including a dormant format-2 `syncMode`, and an absent
-- or "automatic" value keep automatic behavior. Nothing is normalized or
-- rewritten here. Internals seam, not a Store export (the public Store
-- inventory stays fixed).
function SavedFormat.SyncMode(db)
    local class = SavedFormat.Classify(db)
    local explicit = SavedFormat.ExplicitSyncMode(db, class)
    if explicit then return explicit end
    if class ~= "known" then return "automatic" end
    local settings = rawget(db, "settings")
    local mode = type(settings) == "table" and rawget(settings, "syncMode") or nil
    if mode == "off" or mode == "manual" then return mode end
    return "automatic"
end
Nexus.MainInternals.SavedSyncModeV1 = function()
    return SavedFormat.SyncMode(NexusDB)
end

-- The player's saved choice to load Community Builds only on request
-- (Settings, "Sync"). An optional account-level preference like the Sync mode
-- choice above: absent unless the player set it, never a default, and read
-- only from a plain settings table of a supported root. Any other root keeps
-- its current behavior exactly. The start-up coordinator reads it once, before
-- it admits the catalog; a change applies from the next login or reload.
SavedFormat.ON_DEMAND_KEY = "communityOnDemand"
function SavedFormat.CommunityOnDemand(db)
    if type(db) ~= "table" or SavedFormat.Classify(db) ~= "supported" then return false end
    local settings = rawget(db, "settings")
    return type(settings) == "table" and getmetatable(settings) == nil
        and rawget(settings, SavedFormat.ON_DEMAND_KEY) == true
end
-- The saved choice and whether it can be changed here (a supported root with
-- a plain settings table). Read-only.
Nexus.MainInternals.CommunityOnDemandV1 = function()
    local db = NexusDB
    local settings = type(db) == "table" and rawget(db, "settings") or nil
    return SavedFormat.CommunityOnDemand(db),
        type(settings) == "table" and getmetatable(settings) == nil
            and SavedFormat.Classify(db) == "supported"
end
-- Read-only: the settings-format verdict (class, saved number, failing
-- field) for startup diagnostics. Classification writes nothing.
Nexus.MainInternals.SavedFormatClassV1 = function()
    return SavedFormat.Classify(NexusDB)
end

-- Bounded, display-safe description of a malformed marker: its type and,
-- for a number, boolean or short string, its value. Never a table's content.
function SavedFormat.Describe(db)
    local raw
    if type(db) == "table" then raw = rawget(db, "settingsVersion") end
    local kind = type(raw)
    if kind == "number" then
        local text = raw ~= raw and "NaN" or raw == math.huge and "inf"
            or raw == -math.huge and "-inf" or string.format("%.6g", raw)
        return kind, text
    elseif kind == "boolean" then
        return kind, tostring(raw)
    elseif kind == "string" then
        local text = raw:sub(1, 16):gsub("[^%w%.%-%+ ]", "?")
        return kind, '"' .. text .. (#raw > 16 and '..."' or '"')
    end
    return kind, nil
end

local function AccountWritesAllowed(database)
    if HasFutureSettingsOwner(database) then return false end
    -- A known saved format 3-5 keeps its ledger exactly as that format wrote
    -- it; this build does not register characters into it.
    if SavedFormat.Classify(database) == "known" then return false end
    local migration = Nexus and Nexus.LegacyDataMigration
    if migration and type(migration.AccountWritesAllowed) == "function" then
        local ok, allowed = pcall(migration.AccountWritesAllowed, database)
        return ok and allowed == true
    end
    return true
end

-- ===================================================================
-- Package B authority bootstrap kernel, V1.
-- Architecture 3b5de54f, docs/SYNC_TRUST_CATALOG_AUTHORITY_STATE_MACHINE.md:
--   1200-1330  AuthorityBootstrapCoordinatorV1, the exhaustive ordered
--              selection table, StoreLegacyBindingTokenV1 /
--              StoreLegacyBindingWriterV1, and the terminal legacy class.
--   1206       Store.Init(coordinator) returns {state="pending"} until the
--              coordinator reaches STORE_READY; a successful pcall is never
--              interpreted as readiness.
--   1519       Store "enters STORE_READY and releases dependents", and only
--              after the terminal WishlistRealizerDB disposition completes.
--   1646       The exact PR #68 MainLifecycle -> Store.Init -> dependent Init
--              call graph changes and the Store.lua fall-through is removed.
--   2983-2985  The exact PR #68 LegacyDataMigration direct writer is disabled
--              before authority bootstrap.
-- ===================================================================

-- Explicit lifecycle states, grouped in one table so this file adds no
-- unnecessary file-level locals (Lua 5.1 caps them at 200).
local SS = {
    UNBOUND="STORE_UNBOUND",
    LEGACY_BIND="STORE_LEGACY_BIND_PENDING",
    CHAR_MIGRATION="STORE_CHAR_MIGRATION_PENDING",
    BUNDLE_ADMISSION="STORE_DURABLE_BUNDLE_ADMISSION_PENDING",
    AUTHORITY="STORE_AUTHORITY_PENDING",
    COMPACTION="STORE_COMPACTION_PENDING",
    FINAL_COMMIT="STORE_FINAL_COMMIT_PENDING",
    LEGACY_DISPOSITION="STORE_LEGACY_DISPOSITION_PENDING",
    SERVING_PUBLICATION="STORE_SERVING_PUBLICATION_PENDING",
    READY="STORE_READY",
    -- MASTER-RC-001: the post-ready mutation sub-machine (architecture
    -- 1580-1602). Reachable ONLY from STORE_READY.
    MUTATION_BUILD="STORE_MUTATION_BUILD_PENDING",
    MUTATION_FINAL="STORE_MUTATION_FINAL_COMMIT_PENDING",
    INVALID="STORE_INVALID",
    FUTURE_SCHEMA="STORE_READ_ONLY_FUTURE_SCHEMA",
    DISPOSITION_FAILED="STORE_LEGACY_DISPOSITION_FAILED",
    DISPOSITION_REAUTH="STORE_LEGACY_DISPOSITION_REAUTH_REQUIRED",
}
local DECISION = {
    completed=true, adoptedLegacy=true, keptCurrent=true,
    noLegacy=true, ignoredEmptyLegacy=true,
}

-- INTENTIONAL COMPATIBILITY BREAK (architecture 1200-1330). PR #68 accepted
-- metatable-backed current/legacy database tables and coercible or
-- metatable-backed marker forms. V1 rejects them fail-closed: a metatable can
-- forge presence, emptiness, or a decision, and neither bounded migration nor
-- terminal legacy deletion authority may rest on a value that cannot be
-- verified raw.
local function PlainTable(value)
    return type(value) == "table" and getmetatable(value) == nil
end

local function ExactInteger(value)
    return type(value) == "number" and value == value
        and value < math.huge and value > -math.huge
        and value == math.floor(value)
end

-- A saved root this build classifies as future, unverified or malformed is
-- read-only AS A WHOLE, not only its settings, character rows and ledger: no
-- start-up, UI control, diagnostic or catalog path adds, replaces or removes
-- anything in it (docs/SAVED_FORMAT_COMPATIBILITY.md, "Read-only saved data").
-- This table is the one owner of that verdict and of the two session-only
-- views that replace writes into such a root. It is one file-level local on
-- purpose (the Lua 5.1 local ceiling).
local ReadOnlyRoot = {
    -- Settings whose true value authorizes an automatic action. In a read-only
    -- root only an exact saved boolean true keeps one on; false, absent or any
    -- other value is off. Shipped defaults never switch one on here.
    PERMISSIONS = {
        autoPick=true, autoActivate=true, autoDisable=true, autoSave=true,
        autoBanish=true, autoReroll=true, autoFreeze=true,
        autoLockEchoes=true, communityRetentionEnabled=true,
        -- Optional leveling pick (/nexus leveling on|off). Not a shipped
        -- default: absent stays absent (OFF) and no profile is rewritten.
        autoPickLeveling=true,
    },
    -- Known settings outside the permissions whose meaning this build owns,
    -- beyond the numeric and list defaults. Anything else in the saved
    -- settings (another addon's Sync controls, unknown fields) is not copied
    -- into the settings the session runs with.
    BOOLEANS = {updateNotifications=true, useCurrentLocksForUntagged=true, rollTrace=true},
    ANCHOR_NAMES = 32, TEXT = 128, LEVER_OPT_OUTS = 4096,
    COPY_NODES = 256, COPY_DEPTH = 8,
    -- Bound of a read projection of saved records this build reads (DPS):
    -- tables and nesting. A larger saved graph is not projected.
    PROJECTION_NODES = 65536, PROJECTION_DEPTH = 12,
}

-- The class ("future", "unverified" or "malformed") of a read-only root, or nil.
function ReadOnlyRoot.Class(db)
    if type(db) ~= "table" or not HasFutureSettingsOwner(db) then return nil end
    return (SavedFormat.Classify(db))
end

-- Is `value` a valid saved value for the known setting `key`? A nil result
-- means the key is not one this build interprets in a read-only root.
function ReadOnlyRoot.Valid(key, value)
    if ReadOnlyRoot.PERMISSIONS[key] or ReadOnlyRoot.BOOLEANS[key] then
        return type(value) == "boolean"
    elseif key == "updateChannel" then
        return value == "stable" or value == "test"
    elseif key == "rollingPolicy" then
        return value == "adaptive" or value == "released"
    elseif key == "uiLanguage" then
        -- Issue #123: the Nexus-only UI language. Only an exact ID of the
        -- enum in data/DefaultProfile.lua (uiLanguages) is adopted into the
        -- detached view; any other value stays in the saved root as it is,
        -- and the session shows English.
        -- Issue #141: the Automatic value (uiLanguages.automatic) is adopted
        -- too; it is a preference, not a language ID.
        local profile = Nexus.DefaultProfile
        local languages = profile and type(profile.uiLanguages) == "table"
            and profile.uiLanguages or nil
        local enum = languages and languages.ids or nil
        if type(value) ~= "string" then return false end
        if languages and type(languages.automatic) == "string"
            and value == languages.automatic then
            return true
        end
        if type(enum) ~= "table" then return false end
        for _, id in ipairs(enum) do
            if id == value then return true end
        end
        return false
    elseif key == "lastChangelogSeen" then
        return type(value) == "string" and #value <= ReadOnlyRoot.TEXT
    elseif key == "anchorSpellId" then
        return value == nil or (ExactInteger(value) and value > 0)
    elseif key == "anchorNames" then
        if not PlainTable(value) then return false end
        local count = 0
        for index, name in pairs(value) do
            count = count + 1
            if type(index) ~= "number" or index ~= math.floor(index)
                or index < 1 or index > ReadOnlyRoot.ANCHOR_NAMES
                or type(name) ~= "string" or #name > ReadOnlyRoot.TEXT then
                return false
            end
        end
        return count == #value
    elseif key == "leverOptOut" then
        if not PlainTable(value) then return false end
        local count = 0
        for lever in pairs(value) do
            count = count + 1
            if count > ReadOnlyRoot.LEVER_OPT_OUTS
                or not (ExactInteger(lever) or type(lever) == "string") then
                return false
            end
        end
        return true
    end
    local profile = Nexus.DefaultProfile
    local default = profile and type(profile.defaultSettings) == "table"
        and profile.defaultSettings[key] or nil
    if type(default) == "number" then return ExactInteger(value) and value >= 0 end
    return nil
end

-- The value a read-only session runs with for a valid saved value: a detached
-- copy, with a lever opt-out normalized to true (any truthy saved marker keeps
-- the lever opted out).
function ReadOnlyRoot.Normalize(key, value)
    if key == "leverOptOut" then
        local out = {}
        for lever, optedOut in pairs(value) do
            if optedOut then out[lever] = true end
        end
        return out
    end
    return DeepCopy(value)
end

-- The settings a read-only session runs with, built from the saved settings
-- by explicit per-key validation. Never the saved table and never written
-- back. An invalid lever opt-out list cannot be honored, so lever automation
-- stays off rather than acting on a lever the player may have opted out of.
function ReadOnlyRoot.BuildSettings(saved)
    local profile = Nexus.DefaultProfile
    local defaults = profile and type(profile.defaultSettings) == "table"
        and profile.defaultSettings or {}
    local source = PlainTable(saved) and saved or {}
    local view = {}
    for key, default in pairs(defaults) do
        if not ReadOnlyRoot.PERMISSIONS[key] then view[key] = DeepCopy(default) end
    end
    for key in pairs(ReadOnlyRoot.PERMISSIONS) do
        view[key] = rawget(source, key) == true
    end
    for key, value in pairs(source) do
        if not ReadOnlyRoot.PERMISSIONS[key] and type(key) == "string" then
            if ReadOnlyRoot.Valid(key, value) then
                view[key] = ReadOnlyRoot.Normalize(key, value)
            elseif key == "leverOptOut" then
                view.autoActivate, view.autoDisable = false, false
            end
        end
    end
    return view
end

-- The one settings table for a read-only root, stable across reads and
-- rebuilt only when the database or its saved settings table is another one
-- (a reload or another profile never inherits this session's edits).
function ReadOnlyRoot.Settings(db)
    local current = ReadOnlyRoot.settings
    local source = rawget(db, "settings")
    if current and current.db == db and current.source == source then
        return current.view
    end
    local view = ReadOnlyRoot.BuildSettings(source)
    ReadOnlyRoot.settings = {db=db, source=source, view=view}
    return view
end

-- A detached copy of a small plain saved graph, or nil when the value is not
-- one (a metatable, a cycle, a non-scalar key, or past the node/depth bound).
-- The bound defaults to COPY_NODES/COPY_DEPTH.
function ReadOnlyRoot.BoundedCopy(value, maxNodes, maxDepth)
    maxNodes = maxNodes or ReadOnlyRoot.COPY_NODES
    maxDepth = maxDepth or ReadOnlyRoot.COPY_DEPTH
    local nodes = 0
    local function Copy(current, depth, seen)
        if type(current) ~= "table" then
            local kind = type(current)
            if kind == "string" or kind == "number" or kind == "boolean" then
                return true, current
            end
            return false
        end
        nodes = nodes + 1
        if not PlainTable(current) or seen[current]
            or depth > maxDepth or nodes > maxNodes then return false end
        seen[current] = true
        local out = {}
        for key, child in pairs(current) do
            local keyKind = type(key)
            if keyKind ~= "string" and keyKind ~= "number"
                and keyKind ~= "boolean" then return false end
            local ok, copied = Copy(child, depth + 1, seen)
            if not ok then return false end
            out[key] = copied
        end
        seen[current] = nil
        return true, out
    end
    local ok, copied = Copy(value, 1, {})
    if ok then return copied end
    return nil
end

-- The table an owner writes its own top-level keys into (presentation,
-- diagnostic histories, run status): the saved root itself, or for a
-- read-only root one session-only table bound to that root's identity. It is
-- never reachable from NexusDB, so it is never saved. Each key named in
-- `seedKeys` starts as a bounded copy of its saved value (a saved panel
-- position is still shown); the saved value itself is never touched.
function ReadOnlyRoot.Writable(db, seedKeys)
    if ReadOnlyRoot.Class(db) == nil then return db end
    local session = ReadOnlyRoot.session
    if not session or session.db ~= db then
        session = {db=db, root={}, seeded={}}
        ReadOnlyRoot.session = session
    end
    for _, key in ipairs(type(seedKeys) == "table" and seedKeys or {}) do
        if not session.seeded[key] then
            session.seeded[key] = true
            if rawget(session.root, key) == nil then
                session.root[key] = ReadOnlyRoot.BoundedCopy(rawget(db, key))
            end
        end
    end
    return session.root
end

-- Internals seam (the public Store inventory stays fixed). `db` defaults to
-- the saved root the client loaded.
Nexus.MainInternals.SavedRootReadOnlyV1 = function(db)
    if db == nil then db = NexusDB end
    return ReadOnlyRoot.Class(db)
end
Nexus.MainInternals.WritableRootV1 = function(db, seedKeys)
    if db == nil then db = NexusDB end
    return ReadOnlyRoot.Writable(db, seedKeys)
end
-- Read-only is not unreadable: for a read-only root, a detached bounded copy
-- of saved records that a reader of this build interprets (`value`, taken
-- from inside `db`), so they can still be shown. The copy is never reachable
-- from the saved root. nil for any other root, or when `value` is not a
-- plain table graph within PROJECTION_NODES/PROJECTION_DEPTH.
Nexus.MainInternals.ReadOnlyProjectionV1 = function(db, value)
    if ReadOnlyRoot.Class(db) == nil or type(value) ~= "table" then return nil end
    return ReadOnlyRoot.BoundedCopy(value, ReadOnlyRoot.PROJECTION_NODES,
        ReadOnlyRoot.PROJECTION_DEPTH)
end

-- Returns "ABSENT" | "CURRENT" | "FUTURE" | "MALFORMED", marker.
-- The exact future discriminator is a plain one-key namespace and a plain
-- marker whose raw version is finite, exact, integral, and greater than one.
-- Classification reads no other marker field before that verdict.
local function ClassifyMigrationMarker(db)
    local namespace = rawget(db, LEGACY_MIGRATION_NAMESPACE)
    if namespace == nil then return "ABSENT" end
    if not PlainTable(namespace) then return "MALFORMED" end
    local keys, only = 0, nil
    for key in pairs(namespace) do keys = keys + 1; only = key end
    local marker = rawget(namespace, LEGACY_MIGRATION_KEY)
    if marker == nil then
        return keys == 0 and "ABSENT" or "MALFORMED"
    end
    if not PlainTable(marker) then return "MALFORMED" end
    if keys ~= 1 or only ~= LEGACY_MIGRATION_KEY then return "MALFORMED" end
    local version = rawget(marker, "version")
    if ExactInteger(version) and version > LEGACY_MIGRATION_VERSION then
        return "FUTURE", marker
    end
    if version ~= LEGACY_MIGRATION_VERSION then return "MALFORMED" end
    if rawget(marker, "completed") ~= true then return "MALFORMED" end
    local decision = rawget(marker, "decision")
    if decision ~= nil and not DECISION[decision] then return "MALFORMED" end
    for key in pairs(marker) do
        if key ~= "version" and key ~= "completed" and key ~= "decision" then
            return "MALFORMED"
        end
    end
    return "CURRENT", marker
end

-- A fresh table identity is not reconstructable from durable fields, so a
-- reloaded process can never forge a previous session's request.
local function NewRequestIdentity() return {} end

-- StoreLegacyBindingTokenV1. The ordered decision table is exhaustive and
-- stops at the first matching row. Selection clears neither global.
local function SelectAuthorityDatabaseV1()
    local current, legacy = NexusDB, WishlistRealizerDB
    local token = {
        request=NewRequestIdentity(),
        currentValue=current, legacyValue=legacy,
        currentPresent=current ~= nil, legacyPresent=legacy ~= nil,
    }
    local currentPlain = PlainTable(current)
    if current ~= nil and not currentPlain then
        token.row, token.failure = 1, SS.INVALID
        return token
    end
    if currentPlain then
        if rawget(current, "authorityBundle") ~= nil then
            token.row, token.selected = 2, current
            token.decision, token.bundleDeferred = "keptCurrent", true
        else
            local class, marker = ClassifyMigrationMarker(current)
            if class == "FUTURE" then
                token.row, token.failure = 3, SS.FUTURE_SCHEMA
                return token
            elseif class == "CURRENT" then
                token.row, token.selected = 4, current
                token.decision = marker.decision or "completed"
            elseif class == "MALFORMED" then
                token.row, token.failure = 5, SS.INVALID
                return token
            end
        end
    end
    if not token.selected then
        local legacyPlain = PlainTable(legacy)
        if legacy ~= nil and not legacyPlain then
            token.row, token.failure = 6, SS.INVALID
            return token
        end
        if currentPlain and current == legacy then
            token.row, token.selected = 7, current
            token.decision = "adoptedLegacy"
        elseif currentPlain and next(current) ~= nil then
            token.row, token.selected = 8, current
            token.decision = "keptCurrent"
        elseif legacyPlain and next(legacy) ~= nil then
            if rawget(legacy, "authorityBundle") ~= nil then
                token.row, token.selected = 9, legacy
                token.decision, token.bundleDeferred = "adoptedLegacy", true
            else
                local class = ClassifyMigrationMarker(legacy)
                if class == "FUTURE" then
                    token.row, token.failure = 10, SS.FUTURE_SCHEMA
                    return token
                elseif class == "MALFORMED" then
                    token.row, token.failure = 12, SS.INVALID
                    return token
                end
                token.row = class == "CURRENT" and 11 or 13
                token.selected, token.decision = legacy, "adoptedLegacy"
            end
        elseif currentPlain then
            token.row, token.selected = 14, current
            token.decision = legacy == nil and "noLegacy" or "ignoredEmptyLegacy"
        else
            token.row, token.selected = 15, {}
            token.decision = legacy == nil and "noLegacy" or "ignoredEmptyLegacy"
        end
    end
    return token
end

-- The terminal legacy class is exactly ABSENT, SELECTED_ALIAS,
-- DISTINCT_EMPTY_PRESERVE, or FOREIGN_BLOCK. A copied identity, identity
-- replacement, nonempty table, metatable, or type drift is FOREIGN_BLOCK.
local function LegacyTerminalClass(token)
    local legacy = WishlistRealizerDB
    if legacy == nil then return "ABSENT" end
    if legacy == token.selected and NexusDB == token.selected then
        return "SELECTED_ALIAS"
    end
    if PlainTable(legacy) and next(legacy) == nil then
        return "DISTINCT_EMPTY_PRESERVE"
    end
    return "FOREIGN_BLOCK"
end

-- StoreLegacyBindingWriterV1, part one. Adopting the selected identity is the
-- only write before bounded admission. Both globals are verified before and
-- after; a mismatch enters STORE_INVALID and clears nothing.
local function BindSelectedDatabase(token)
    local selected = token.selected
    if NexusDB == selected then return true end
    local legacyBefore = WishlistRealizerDB
    NexusDB = selected
    if NexusDB ~= selected or WishlistRealizerDB ~= legacyBefore then
        return false
    end
    return true
end

-- StoreLegacyBindingWriterV1, part two: the one terminal disposition.
-- INTENTIONAL COMPATIBILITY BREAK. PR #68 cleared WishlistRealizerDB
-- unconditionally. V1 performs exactly one verified nil write, and only for
-- SELECTED_ALIAS. A distinct empty legacy table is preserved without any write
-- and grants no authority; a distinct nonempty, metatable-backed, or drifted
-- value is FOREIGN_BLOCK and fails closed for explicit reauthorization rather
-- than being silently deleted.
local function DisposeLegacyBinding(token)
    local class = token.legacyClass
    if class == "ABSENT" then
        if WishlistRealizerDB ~= nil then return false, SS.DISPOSITION_REAUTH end
        return true
    end
    if class == "SELECTED_ALIAS" then
        if WishlistRealizerDB ~= token.selected or NexusDB ~= token.selected then
            return false, SS.DISPOSITION_REAUTH
        end
        WishlistRealizerDB = nil
        if WishlistRealizerDB ~= nil then return false, SS.DISPOSITION_FAILED end
        return true
    end
    if class == "DISTINCT_EMPTY_PRESERVE" then
        local legacy = WishlistRealizerDB
        if legacy ~= token.legacyValue or not PlainTable(legacy)
            or next(legacy) ~= nil then
            return false, SS.DISPOSITION_REAUTH
        end
        return true
    end
    return false, SS.DISPOSITION_REAUTH
end

-- The exact three-field V1 marker is a durable non-authoritative receipt of
-- the selection decision. An admitted existing marker is never rewritten and a
-- future or malformed one never reaches this point.
local function PublishMigrationMarker(db, decision)
    local class = ClassifyMigrationMarker(db)
    if class ~= "ABSENT" then return class == "CURRENT" end
    local migrations = rawget(db, LEGACY_MIGRATION_NAMESPACE)
    if migrations == nil then
        migrations = {}
        db[LEGACY_MIGRATION_NAMESPACE] = migrations
    end
    migrations[LEGACY_MIGRATION_KEY] = {
        version=LEGACY_MIGRATION_VERSION,
        completed=true,
        decision=decision,
    }
    return true
end

-- ===================================================================
-- Explicit keep-current / preserve-legacy recovery.
-- A distinct, non-empty WishlistRealizerDB next to a selected current root is
-- FOREIGN_BLOCK, and start-up stops at STORE_LEGACY_DISPOSITION_PENDING. The
-- only way out is the player's explicit confirmation of the exact legacy
-- value. The legacy value is copied in full into a separate non-authoritative
-- store (one top-level key that no other owner reads), the copy is verified,
-- and only then is the legacy global released. Nothing is imported, merged or
-- deleted. The current authority and the old migration receipt are not
-- touched, and the old receipt is never read as authority for this recovery.
-- Everything runs in one synchronous call and rolls back what it added when
-- any later step fails. The session does not resume the failed lifecycle:
-- the player reloads, and the next start-up has no legacy global.
-- ===================================================================
local Preserve = {
    KEY="nexusLegacyPreservationV1", VERSION=1, SOURCE="WishlistRealizerDB",
    TABLES=65536, DEPTH=16, KEY_BYTES=256, STRING_BYTES=16384,
    BYTES=4194304, ENTRIES=4, CODE=12, KEYS=524288,
}
AuthorityBootstrap.Preserve = Preserve

-- One pass: a detached deep copy, plus a digest of a canonical key-sorted
-- serialization. A metatable, a cycle, a shared table, a function, userdata,
-- a non-finite number, or a key that is not a string, number or boolean is
-- LEGACY_NOT_PRESERVABLE. A value past a bound is PRESERVATION_CAPACITY. A
-- refusal returns the reason and a short detail naming what was hit.
function Preserve.Snapshot(value)
    if type(value) ~= "table" then
        return nil, "LEGACY_NOT_PRESERVABLE", "a value that is not a table"
    end
    if getmetatable(value) ~= nil then
        return nil, "LEGACY_NOT_PRESERVABLE", "a table with a metatable"
    end
    local tables, bytes, keyCount, a, b, h = 0, 0, 0, 1, 0, 0
    local seen = {}
    local function Feed(text)
        for index = 1, #text do
            local c = string.byte(text, index)
            a = (a + c) % 65521
            b = (b + a) % 65521
            h = (h * 31 + c) % 2147483647
        end
        bytes = bytes + #text
    end
    local function Scalar(item)
        local kind = type(item)
        if kind == "string" then
            if #item > Preserve.STRING_BYTES then
                return false, "PRESERVATION_CAPACITY", "a string over " .. Preserve.STRING_BYTES .. " bytes"
            end
            Feed("s"); Feed(tostring(#item)); Feed(":"); Feed(item)
        elseif kind == "number" then
            if item ~= item or item == math.huge or item == -math.huge then
                return false, "LEGACY_NOT_PRESERVABLE", "a number that is not finite"
            end
            Feed("n"); Feed(string.format("%.17g", item))
        elseif kind == "boolean" then
            Feed(item and "b1" or "b0")
        else
            return false, "LEGACY_NOT_PRESERVABLE", "a value of type " .. kind
        end
        return true
    end
    local function Rank(key)
        local kind = type(key)
        return kind == "boolean" and 1 or kind == "number" and 2 or 3
    end
    local function Less(x, y)
        local rx, ry = Rank(x), Rank(y)
        if rx ~= ry then return rx < ry end
        if rx == 1 then return x == false and y == true end
        return x < y
    end
    local function Copy(source, depth)
        if depth > Preserve.DEPTH then
            return nil, "PRESERVATION_CAPACITY", "more than " .. Preserve.DEPTH .. " levels"
        end
        if seen[source] then
            return nil, "LEGACY_NOT_PRESERVABLE", "a table that appears twice (shared or a cycle)"
        end
        seen[source] = true
        tables = tables + 1
        if tables > Preserve.TABLES then
            return nil, "PRESERVATION_CAPACITY", "more than " .. Preserve.TABLES .. " tables"
        end
        local keys, count = {}, 0
        for key in pairs(source) do
            if type(key) == "string" and #key > Preserve.KEY_BYTES then
                return nil, "PRESERVATION_CAPACITY", "a key over " .. Preserve.KEY_BYTES .. " bytes"
            end
            count = count + 1
            keyCount = keyCount + 1
            if keyCount > Preserve.KEYS then
                return nil, "PRESERVATION_CAPACITY", "more than " .. Preserve.KEYS .. " entries"
            end
            keys[count] = key
        end
        for index = 1, count do
            local kind = type(keys[index])
            if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
                return nil, "LEGACY_NOT_PRESERVABLE", "a key of type " .. kind
            end
        end
        table.sort(keys, Less)
        local out = {}
        Feed("{")
        for index = 1, count do
            local key = keys[index]
            local item = source[key]
            local ok, why, detail = Scalar(key)
            if not ok then return nil, why, detail end
            Feed("=")
            if type(item) == "table" then
                if getmetatable(item) ~= nil then
                    return nil, "LEGACY_NOT_PRESERVABLE", "a table with a metatable"
                end
                local copied, copyWhy, copyDetail = Copy(item, depth + 1)
                if copied == nil then return nil, copyWhy, copyDetail end
                out[key] = copied
            else
                ok, why, detail = Scalar(item)
                if not ok then return nil, why, detail end
                out[key] = item
            end
            Feed(";")
            if bytes > Preserve.BYTES then
                return nil, "PRESERVATION_CAPACITY", "more than " .. Preserve.BYTES .. " bytes in all"
            end
        end
        Feed("}")
        return out
    end
    local copied, why, detail = Copy(value, 1)
    if copied == nil then return nil, why, detail end
    return {copy=copied, tables=tables, bytes=bytes,
        digest=string.format("%04x%04x%04x%04x", b, a, math.floor(h / 65536), h % 65536)}
end

-- Exact structural equality of two bounded plain trees. A metatable, a tree
-- deeper than the bound, or any difference is false.
function Preserve.Equal(x, y, depth)
    depth = depth or 1
    if type(x) ~= type(y) then return false end
    if type(x) ~= "table" then return x == y end
    if depth > Preserve.DEPTH or getmetatable(x) ~= nil or getmetatable(y) ~= nil then
        return false
    end
    local count = 0
    for key, value in pairs(x) do
        count = count + 1
        if not Preserve.Equal(value, y[key], depth + 1) then return false end
    end
    for _ in pairs(y) do count = count - 1 end
    return count == 0
end

-- The preservation store: ABSENT, OK, FUTURE or MALFORMED. Strict on purpose:
-- any unknown shape fails closed and nothing is written to it.
function Preserve.Inspect(db)
    local store = rawget(db, Preserve.KEY)
    if store == nil then return "ABSENT" end
    if not PlainTable(store) then return "MALFORMED" end
    local version = rawget(store, "version")
    if ExactInteger(version) and version > Preserve.VERSION then return "FUTURE" end
    if version ~= Preserve.VERSION then return "MALFORMED" end
    for key in pairs(store) do
        if key ~= "version" and key ~= "entries" then return "MALFORMED" end
    end
    local entries = rawget(store, "entries")
    if not PlainTable(entries) then return "MALFORMED" end
    local count = 0
    for key, entry in pairs(entries) do
        count = count + 1
        if type(key) ~= "string" or #key ~= 16 or key:find("[^%x]")
            or not PlainTable(entry)
            or rawget(entry, "version") ~= Preserve.VERSION
            or rawget(entry, "source") ~= Preserve.SOURCE
            or rawget(entry, "digest") ~= key
            or type(rawget(entry, "tables")) ~= "number"
            or type(rawget(entry, "bytes")) ~= "number"
            or not PlainTable(rawget(entry, "value")) then
            return "MALFORMED"
        end
        for field in pairs(entry) do
            if field ~= "version" and field ~= "source" and field ~= "digest"
                and field ~= "tables" and field ~= "bytes" and field ~= "value" then
                return "MALFORMED"
            end
        end
    end
    return "OK", store, entries, count
end

-- The exact inputs a confirmation is bound to: the legacy table, the current
-- root, its authority bundle and its migration receipt, all by identity, plus
-- the receipt decision.
function Preserve.Bound(C)
    local database = C.database
    local class, marker = ClassifyMigrationMarker(database)
    return {legacy=WishlistRealizerDB, database=database,
        bundle=rawget(database, "authorityBundle"), receiptClass=class,
        receipt=marker, decision=marker and rawget(marker, "decision") or nil}
end

function Preserve.SameBound(x, y)
    return x.legacy == y.legacy and x.database == y.database
        and x.bundle == y.bundle and x.receiptClass == y.receiptClass
        and x.receipt == y.receipt and x.decision == y.decision
end

-- The token only while the coordinator waits on exactly this decision: a
-- selected current root and a FOREIGN_BLOCK legacy global.
function Preserve.Waiting(C)
    local token = C.token
    if C.state ~= SS.DISPOSITION_REAUTH or type(token) ~= "table"
        or token.legacyClass ~= "FOREIGN_BLOCK" then
        return nil
    end
    -- A future, unverified or malformed saved format is read-only AS A WHOLE
    -- (docs/SAVED_FORMAT_COMPATIBILITY.md): no key is added and nothing is
    -- released there, so there is no recovery to offer.
    if type(C.database) ~= "table" or HasFutureSettingsOwner(C.database) then return nil end
    return token
end

-- A receipt from a newer build, or a malformed one, is not read by this
-- build's recovery either: it fails closed.
function Preserve.ReceiptBlocked(C)
    local class = ClassifyMigrationMarker(C.database)
    if class == "FUTURE" or class == "MALFORMED" then return "RECEIPT_" .. class end
    return nil
end

function Preserve.Unchanged(C, token)
    return token.selected ~= nil and token.selected == token.currentValue
        and NexusDB == token.selected and C.database == token.selected
        and WishlistRealizerDB == token.legacyValue
end

-- Read-only and cheap: no digest, no offer. "waiting", "preserved" or "none".
function Preserve.Status(C)
    if C.legacyPreserved and WishlistRealizerDB == nil then return {state="preserved"} end
    if Preserve.Waiting(C) then return {state="waiting"} end
    return {state="none"}
end

-- Read-only. Never writes. Returns the state the command reports.
function Preserve.Offer(C)
    if C.legacyPreserved and WishlistRealizerDB == nil then
        return {state="preserved", code=C.legacyPreserved.code}
    end
    local token = Preserve.Waiting(C)
    if not token then return {state="notWaiting"} end
    if not Preserve.Unchanged(C, token) then
        return {state="blocked", reason="INPUT_DRIFT"}
    end
    local receipt = Preserve.ReceiptBlocked(C)
    if receipt then return {state="blocked", reason=receipt} end
    local snapshot, why, detail = Preserve.Snapshot(WishlistRealizerDB)
    if not snapshot then return {state="blocked", reason=why, detail=detail} end
    local status, _, entries, count = Preserve.Inspect(C.database)
    if status == "FUTURE" then return {state="blocked", reason="ARCHIVE_FUTURE"} end
    if status == "MALFORMED" then return {state="blocked", reason="ARCHIVE_MALFORMED"} end
    local existing = status == "OK" and entries[snapshot.digest] or nil
    if existing ~= nil and not Preserve.Equal(existing.value, snapshot.copy) then
        return {state="blocked", reason="ARCHIVE_CONFLICT"}
    end
    if existing == nil and status == "OK" and count >= Preserve.ENTRIES then
        return {state="blocked", reason="PRESERVATION_CAPACITY"}
    end
    C.legacyOffer = {bound=Preserve.Bound(C), digest=snapshot.digest}
    return {state="offer", code=snapshot.digest:sub(1, Preserve.CODE),
        tables=snapshot.tables, bytes=snapshot.bytes}
end

-- Attach one new entry. Never overwrites, merges or removes an existing one.
function Preserve.Attach(db, snapshot, undo)
    local status, store, entries = Preserve.Inspect(db)
    if status == "ABSENT" then
        store = {version=Preserve.VERSION, entries={}}
        entries = store.entries
        db[Preserve.KEY] = store
        undo.store = store
    elseif status ~= "OK" then
        return false, status == "FUTURE" and "ARCHIVE_FUTURE" or "ARCHIVE_MALFORMED"
    end
    if entries[snapshot.digest] ~= nil then return false, "ARCHIVE_CONFLICT" end
    entries[snapshot.digest] = {version=Preserve.VERSION, source=Preserve.SOURCE,
        digest=snapshot.digest, tables=snapshot.tables, bytes=snapshot.bytes,
        value=snapshot.copy}
    undo.entries, undo.key = entries, snapshot.digest
    return true
end

-- One verified nil write. The legacy table itself is never modified.
function Preserve.Dispose(legacy)
    if WishlistRealizerDB ~= legacy then return false end
    WishlistRealizerDB = nil
    return WishlistRealizerDB == nil
end

-- Puts the legacy global back first if it was cleared. Only when it is back
-- does it remove what this recovery added. If the global will not take the
-- write, the verified copy is kept (nothing is lost) and false is returned.
function Preserve.Rollback(db, undo)
    if undo.legacy ~= nil and WishlistRealizerDB == nil then
        WishlistRealizerDB = undo.legacy
        if WishlistRealizerDB == nil then return false end
    end
    if undo.entries and undo.key and undo.entries[undo.key] ~= nil then
        undo.entries[undo.key] = nil
    end
    if undo.store and rawget(db, Preserve.KEY) == undo.store then
        db[Preserve.KEY] = nil
    end
    return true
end

-- Attach, verify, re-check the inputs, dispose. Returns nil, or a reason.
function Preserve.Commit(C, snapshot, offer, undo, reuse)
    local db = C.database
    undo.legacy = WishlistRealizerDB
    if not reuse then
        local attached, why = Preserve.Attach(db, snapshot, undo)
        if not attached then return why or "PRESERVATION_FAILED" end
    end
    local status, _, entries = Preserve.Inspect(db)
    local entry = status == "OK" and entries[snapshot.digest] or nil
    if not entry or not Preserve.Equal(entry.value, snapshot.copy)
        or not Preserve.Equal(snapshot.copy, undo.legacy) then
        return "PRESERVATION_FAILED"
    end
    if not Preserve.SameBound(offer.bound, Preserve.Bound(C)) then return "INPUT_DRIFT" end
    if not Preserve.Dispose(undo.legacy) then return "DISPOSITION_FAILED" end
    return nil
end

function Preserve.Confirm(C, code)
    if C.legacyPreserved and WishlistRealizerDB == nil then
        return {state="alreadyPreserved", code=C.legacyPreserved.code}
    end
    local token = Preserve.Waiting(C)
    if not token then return {state="notWaiting"} end
    local offer = C.legacyOffer
    if not offer then return {state="failed", reason="NO_OFFER"} end
    if not Preserve.Unchanged(C, token)
        or not Preserve.SameBound(offer.bound, Preserve.Bound(C)) then
        return {state="failed", reason="INPUT_DRIFT"}
    end
    local receipt = Preserve.ReceiptBlocked(C)
    if receipt then return {state="failed", reason=receipt} end
    local legacy = WishlistRealizerDB
    local snapshot, why = Preserve.Snapshot(legacy)
    if not snapshot then return {state="failed", reason=why} end
    if snapshot.digest ~= offer.digest then return {state="failed", reason="INPUT_DRIFT"} end
    if type(code) ~= "string" or code ~= snapshot.digest:sub(1, Preserve.CODE) then
        return {state="failed", reason="CODE_MISMATCH"}
    end
    if not Preserve.Equal(snapshot.copy, legacy) then
        return {state="failed", reason="PRESERVATION_FAILED"}
    end
    local status, _, entries, count = Preserve.Inspect(C.database)
    if status == "FUTURE" then return {state="failed", reason="ARCHIVE_FUTURE"} end
    if status == "MALFORMED" then return {state="failed", reason="ARCHIVE_MALFORMED"} end
    local existing = status == "OK" and entries[snapshot.digest] or nil
    if existing ~= nil and not Preserve.Equal(existing.value, snapshot.copy) then
        return {state="failed", reason="ARCHIVE_CONFLICT"}
    end
    if existing == nil and status == "OK" and count >= Preserve.ENTRIES then
        return {state="failed", reason="PRESERVATION_CAPACITY"}
    end
    local undo = {}
    local ok, failure = pcall(Preserve.Commit, C, snapshot, offer, undo, existing ~= nil)
    if not ok then failure = "PRESERVATION_FAILED" end
    if failure ~= nil then
        local restored = Preserve.Rollback(C.database, undo)
        return {state="failed", reason=restored and failure or "ROLLBACK_INCOMPLETE"}
    end
    local shown = snapshot.digest:sub(1, Preserve.CODE)
    C.legacyPreserved = {digest=snapshot.digest, code=shown}
    return {state="preserved", code=shown, digest=snapshot.digest,
        reused=existing ~= nil, tables=snapshot.tables, bytes=snapshot.bytes}
end

-- MASTER-RC-001. Architecture line 1349: "Numeric tomeTogglePending migration
-- is incremental. No synchronous PR #68 pairs(db.chars) path remains."
-- Line 1364: "One pump admits at most 8 rows, 64 edges, 64 nodes, 2,048 graph
-- bytes, 64 cursor entries, 64 comparisons, or 2,048 compared bytes."
--
-- ONE stated exception to that byte ceiling, 2026-09-23: a single edge whose
-- KEY alone is wider than the whole slice is charged in a pump of its own, so
-- such a pump ends above 2,048 graph bytes by exactly that one edge. Without
-- it the walk could never charge that edge at all - an empty slice has no more
-- room than a full one - and start-up pumped forever without completing or
-- failing. The alternative was to refuse a key the addon itself writes, which
-- is the defect this exception exists to correct. Every other ceiling, and the
-- complete source bounds in BOUNDS, are unchanged.
--
-- The character walk is now a resumable frontier. It never enumerates the whole
-- map: Lua's next(map, cursor) resumes from the last key admitted, so a pump
-- touches only the rows it charges. A pump ends at the FIRST cap reached, and
-- the per-row numeric pending migration resumes mid-row on its own cursor, so a
-- single row with more pending levers than the edge cap cannot overrun a pump.
--
-- One file-level local is spent on purpose: the frontier is a table of
-- functions rather than several locals.
-- MASTER-RC-001, metering. Architecture lines 1356-1366 fix the complete Store
-- source bounds with exact derivations, and line 1364 the per-pump ceilings.
-- Both are written as their derivations rather than as literals, so a drift in
-- any factor is visible instead of hidden behind a constant.
local CharMigration = {
    ROWS=8, EDGES=64,
    KEY_WIDTH=183, DEPTH=6,
    -- Local native startup correction: WishlistKey serializes the complete
    -- wishlist. A normal 79-row key can be 710 bytes, not a catalog ID.
    -- The immediate lock-design map and the validated legacy relay-pair map
    -- use this bound; other character maps keep the 183-byte general rule.
    WISHLIST_KEY_WIDTH=2048,
    -- Nexus 1.19.1 also persisted a wishlist identity at
    -- chars[name].relayPairs[key] after a verified inactive save. The current
    -- runtime no longer reads that map, but must retain its bounded legacy
    -- slot-pair records when admitting an existing format-5 character row.
    -- Local native startup correction, 2026-09-23. The lock-attempt record map
    -- is keyed by the automation producer's own compound key, which EMBEDS a
    -- wishlist key, so it is routinely wider than the general rule and is NOT
    -- reachable through the lock-design exception above. Refusing it stopped
    -- start-up on a key this addon had itself written.
    --
    -- A derivation, not a literal. KeyPart(v) writes "<type>:<#text>:<text>",
    -- and AutoLockBaseKey joins KeyPart(wishlistKey), KeyPart(spellId),
    -- KeyPart(replacementToken) and, above one copy, KeyPart(copies) with "|":
    --   wishlistKey      bounded by the SAME supported width the lock-design
    --                    map uses, 2048. That is itself far above what the
    --                    producer emits: a full 79-Echo wishlist serializes to
    --                    roughly 710 bytes (see WISHLIST_KEY_WIDTH above), so
    --                    2048 is about three times the realistic maximum. A
    --                    wishlist key wider than 2048 is out of support on
    --                    both paths, not merely refused on the other one
    --   a number         Lua 5.1 prints any number in at most 21 bytes
    --   replacementToken at most MAX_LOCK_SLOTS ids joined by commas
    -- The whole compound key is therefore bounded by its own parts, not by the
    -- wishlist key alone: the prefixes and separators are counted here.
    ATTEMPT_NUMBER_TEXT=21, ATTEMPT_REPLACEMENTS=6,
    ATTEMPT_KEY_WIDTH=(6 + 1 + 4 + 1 + 2048)
        + 1 + (6 + 1 + 2 + 1 + 21)
        + 1 + (6 + 1 + 3 + 1 + (6 * 21 + 5))
        + 1 + (6 + 1 + 2 + 1 + 21),
    CAPS = {
        rows=8, edges=64, nodes=64, graphBytes=2048,
        cursorEntries=64, comparisons=64, comparedBytes=2048,
    },
    BOUNDS = {
        mapEntries = 4096,
        SGE = 4096 * 16384 + 4096 + 16384 + 2 * 16384,
        SGN = 4096 * 2000 + 4096 + 2 + 2000 + 2 * 2000,
        SGB = 4096 * 32768 + 4096 * 183 + 32768 + 2 * 32768,
        SM  = 4096 + 4096 + 64 + 32 + 2 * 16384 + 2 * 16384,
        SSC = 2 * (2048 * 11) + 64 * 6,
        SSB = 2 * 183 * ((2 * 2048 * 11) + (64 * 6)),
    },
}

-- Legacy lock designs may contain an older, larger WishlistIdentity.
-- Admit only the canonical producer shape within the existing source-row
-- graph-byte allowance. Preserve the record, not a new active wishlist.
function CharMigration.LegacyLockDesignKey(key)
    if #key > 32768 then return false end
    local previous, bytes = nil, 0
    for part in key:gmatch("[^,]+") do
        if not part:match("^[1-9]%d*:[1-9]%d*$")
            or (previous and part <= previous) then return false end
        bytes = bytes + #part + 1
        previous = part
    end
    return bytes - 1 == #key
end

function CharMigration.LegacyRelayPairValue(value)
    if type(value) ~= "table" then return false end
    local a, b = rawget(value, "slotA"), rawget(value, "slotB")
    if type(a) ~= "number" or type(b) ~= "number"
        or a < 1 or b < 1 or a >= math.huge or b >= math.huge
        or a ~= math.floor(a) or b ~= math.floor(b) then return false end
    local first = next(value)
    local second = first ~= nil and next(value, first) or nil
    return (first == "slotA" or first == "slotB")
        and (second == "slotA" or second == "slotB")
        and next(value, second) == nil
end

-- A bounded, sanitized description of ONE refused key, built from the frame
-- that refused it. It names no key, no character, no wishlist and no record
-- content: only the schema path, the measured width and the rule that applied.
-- An ALLOW-LIST of the field names this addon owns, not a shape test: a player
-- can choose a key that looks exactly like an identifier (a character name, a
-- realm, a wishlist title), and a shape test would print it into a support
-- report. A name that is not on this list is reported as its depth alone.
local SCHEMA_NAMES = {
    autoLockAttempts=true, records=true, lockDesignTargetsBySlot=true,
    relayPairs=true,
    tomeTogglePending=true, flagDemotions=true, recordedPicks=true,
    loadoutWishlists=true, wishlistRoleChoices=true, firstRunWishlist=true,
    priorAutoAccept=true,
}
local function SchemaName(value)
    if type(value) ~= "string" or not SCHEMA_NAMES[value] then return nil end
    return value
end

function CharMigration.KeyWidthFacts(work, stack, frame, key, value, keyText, limit, exception)
    local path
    if not work.settingsCharged then
        path = "settings graph"
    elseif frame.depth == 1 then
        path = "character row"
    else
        -- As many LEADING names this addon owns as the path really has, then
        -- stop. A segment that is not one of them is a key someone chose, so
        -- it is counted rather than printed.
        path = "character"
        local named = 0
        for index = 1, frame.depth - 1 do
            local name = type(stack[index]) == "table"
                and SchemaName(stack[index].key) or nil
            if not name then break end
            path = path .. "." .. name
            named = named + 1
        end
        local unnamed = (frame.depth - 1) - named
        if unnamed > 0 then
            path = path .. " (+" .. unnamed .. " unnamed level"
                .. (unnamed == 1 and "" or "s") .. ")"
        end
    end
    return {
        path=path, depth=frame.depth,
        keyType=type(key), keyBytes=#keyText,
        valueType=type(value), limit=limit, exception=exception,
    }
end

-- Charge a graph against the source bounds, RESUMABLY.
--
-- Line 1346 permits a single row to carry up to 16,384 edges while line 1364
-- admits at most 64 edges per pump, so no pump can ever charge a maximal row
-- atomically: the architecture requires intra-row resumption for the general
-- graph exactly as it does for the tomeTogglePending levers. The walk is
-- therefore an explicit frame stack carried on the work item, and a pump stops
-- AT a cap mid-row and resumes from the same frame and key.
--
-- Cycles and cross-map table aliases are invalid (line 1349), so one shared
-- visited set spans the whole source rather than one per row: a table reachable
-- twice is an alias.
function CharMigration.Open(work, value)
    if type(value) ~= "table" then return end
    if work.seen[value] then
        work.failure = "SOURCE_ALIAS_OR_CYCLE"
        return
    end
    work.seen[value] = true
    work.nodes = work.nodes + 1
    work.pumpNodes = work.pumpNodes + 1
    work.stack = work.stack or {}
    work.stack[#work.stack + 1] = {table=value, key=nil, depth=#work.stack + 1}
end

-- Advances the charge frontier. Returns "done" when the stack is empty,
-- "capped" when a per-pump ceiling was reached, or "failed".
function CharMigration.ChargeSlice(work)
    local caps = CharMigration.CAPS
    local stack = work.stack
    while stack and #stack > 0 do
        local frame = stack[#stack]
        local key, value = next(frame.table, frame.key)
        if key == nil then
            stack[#stack] = nil
        else
            local keyText = tostring(key)
            local keyLimit = CharMigration.KEY_WIDTH
            local keyException = "none"
            if work.settingsCharged and frame.depth == 2
                and stack[1].key == "lockDesignTargetsBySlot"
                and type(key) == "string" and type(value) == "table" then
                keyLimit = CharMigration.WISHLIST_KEY_WIDTH
                keyException = "lock-design"
                if #keyText > keyLimit and CharMigration.LegacyLockDesignKey(keyText) then
                    keyLimit = 32768
                end
            elseif work.settingsCharged and frame.depth == 3
                and stack[1].key == "autoLockAttempts"
                and stack[2].key == "records"
                and type(key) == "string" and type(value) == "table" then
                -- The record map of the lock-attempt bucket, and nothing else:
                -- a wide key anywhere else in the graph is still refused, and
                -- the record itself is still validated by its own owner.
                keyLimit = CharMigration.ATTEMPT_KEY_WIDTH
                keyException = "lock-attempt"
            elseif work.settingsCharged and frame.depth == 2
                and stack[1].key == "relayPairs"
                and type(key) == "string"
                and CharMigration.LegacyRelayPairValue(value) then
                -- Exact legacy owner path and two-slot record only; the same
                -- wishlist-key ceiling applies, with all graph caps intact.
                keyLimit = CharMigration.WISHLIST_KEY_WIDTH
                keyException = "legacy-relay"
            end
            if #keyText > keyLimit then
                work.failure = "SOURCE_KEY_WIDTH_EXCEEDED"
                -- Retained AT the refusal, from what this frame already holds:
                -- no rescan, no second walk, and no key, name or record content.
                work.keyWidth = CharMigration.KeyWidthFacts(
                    work, stack, frame, key, value, keyText, keyLimit, keyException)
                return "failed"
            end
            -- Do not make the wider key exceed the existing byte slice.
            -- Keep the cursor before this edge when it must wait for a pump.
            -- A key wider than the WHOLE slice is charged alone in a fresh
            -- pump instead of waiting for room that an empty slice can never
            -- have: without that, a legitimate wide key becomes an endless
            -- "capped" retry that never advances the cursor.
            if #keyText > CharMigration.KEY_WIDTH
                and work.pumpBytes > 0
                and work.pumpBytes + #keyText > caps.graphBytes then
                return "capped"
            end
            frame.key = key
            work.edges = work.edges + 1
            work.pumpEdges = work.pumpEdges + 1
            work.graphBytes = work.graphBytes + #keyText
            work.pumpBytes = work.pumpBytes + #keyText
            local kind = type(value)
            if kind == "string" then
                work.graphBytes = work.graphBytes + #value
                work.pumpBytes = work.pumpBytes + #value
            elseif kind == "number" or kind == "boolean" then
                work.graphBytes = work.graphBytes + 8
                work.pumpBytes = work.pumpBytes + 8
            elseif kind == "table" then
                if frame.depth + 1 > CharMigration.DEPTH then
                    work.failure = "SOURCE_DEPTH_EXCEEDED"
                    return "failed"
                end
                CharMigration.Open(work, value)
                if work.failure then return "failed" end
            end
            if not CharMigration.WithinBounds(work) then return "failed" end
            if work.pumpEdges >= caps.edges
                or work.pumpNodes >= caps.nodes
                or work.pumpBytes >= caps.graphBytes then
                return "capped"
            end
        end
    end
    work.stack = nil
    return "done"
end

-- Fail closed the moment any complete source bound is passed.
function CharMigration.WithinBounds(work)
    local bounds = CharMigration.BOUNDS
    if work.rows > bounds.mapEntries
        or work.edges > bounds.SGE
        or work.nodes > bounds.SGN
        or work.graphBytes > bounds.SGB
        or work.cursorEntries > bounds.SM
        or work.comparisons > bounds.SSC
        or work.comparedBytes > bounds.SSB then
        work.failure = work.failure or "SOURCE_BOUND_EXCEEDED"
        return false
    end
    return true
end

-- MASTER-RC-001, the detached StoreDataV1 wrapper. Architecture line 289 gives
-- the shape and line 1346 places its construction in
-- STORE_CHAR_MIGRATION_PENDING. Lines 1379-1383 meter it exactly:
--   SOE=9 fields, SON=6 (the table plus five numeric scalar nodes),
--   SOK=117 exact field-name bytes, SOB=18*9+8*5=202, SOP=18.
-- "Its settings, chars, and account-character child graphs are the already
-- charged admitted candidates and are referenced, not rebuilt". That reference
-- was the durable defect A-STATE-01: the wrapper is saved inside the bundle, so
-- a serializer that does not share references wrote db.settings, db.chars and
-- db.accountCharacters twice, and after the next load the bundle's copies were
-- detached duplicates that were never refreshed. The three graph fields
-- therefore carry fresh EMPTY plain tables, never the live graphs: the saved
-- graphs stay authoritative at their own top-level keys only, and the wrapper
-- keeps its nine fields, its scalar receipt (schema, revisions, settings
-- version) and its marker. The admission check below still requires each
-- graph field to be a plain table, so a wrapper of either shape is admitted by
-- this build and by every earlier build that runs that same check. The three
-- empty tables are constant extra nodes; the referenced graphs they replace
-- were never part of the SON/SOB derivation above.
--
-- An existing wrapper written by an earlier build may still hold such stale
-- copies. It is validated exactly as before and then offered onwards in the
-- same detached form (StoreData.Detached): its stale graphs are not read, not
-- written and not carried into the next bundle replacement, which the bundle
-- owner performs at its own ordinary commit. Nothing here writes the saved
-- bundle.
--
-- The three-field migration-marker candidate is charged separately as SMOE=3,
-- SMON=4, SMOK=24, SMOB=81, SMOP=6. It is a CANDIDATE: `completed` stays false
-- until the terminal legacy disposition seals at STORE_FINAL_COMMIT_PENDING,
-- which is the only place the durable marker is published.
--
-- The wrapper is offered to the bundle owner through the internals seam, never
-- as a Store facade export: architecture line 1912 fixes the public Store
-- inventory at exactly nine (MASTER-RC-013).
local StoreData = {current=nil, revision=0}

-- A-STATE-01. The wrapper this session offers to the bundle owner for an
-- admitted saved wrapper: the same validated scalar fields and a fresh copy of
-- its three-field marker, with empty detached graph fields. The saved wrapper
-- and any stale graph copies it holds are left exactly as found.
function StoreData.Detached(saved)
    local marker = rawget(saved, "migrationMarker")
    return {
        schemaVersion = rawget(saved, "schemaVersion"),
        storeRevision = rawget(saved, "storeRevision"),
        settingsRevision = rawget(saved, "settingsRevision"),
        accountRevision = rawget(saved, "accountRevision"),
        settingsVersion = rawget(saved, "settingsVersion"),
        settings = {},
        chars = {},
        accountCharacters = {},
        migrationMarker = {
            version = rawget(marker, "version"),
            completed = rawget(marker, "completed"),
            decision = rawget(marker, "decision"),
        },
    }
end

function StoreData.Build(db, token)
    local counters = Nexus and Nexus.MainInternals
        and Nexus.MainInternals.CatalogAuthorityCounters
    if not (counters and type(counters.Advance) == "function"
        and type(counters.Preflight) == "function") then
        return nil, "GENERATION_EXHAUSTED"
    end
    local bundle = token and token.bundleDeferred and type(db) == "table"
        and rawget(db, "authorityBundle") or nil
    local wrapper = PlainTable(bundle) and rawget(bundle, "storeData") or nil
    -- The empty placeholder the catalog bundle writer stores when the Store
    -- built no wrapper in that session: a build kept the saved format
    -- read-only (test.9033 and earlier treated formats 3-5 as newer). For a
    -- format this build now accepts, nothing was ever admitted, so the wrapper
    -- is built exactly as a first admission builds it (below). Every other
    -- shape keeps the full validation.
    local firstAdmission = token and token.bundleDeferred and PlainTable(wrapper)
        and next(wrapper) == nil and SavedFormat.Classify(db) == "known"
    if token and token.bundleDeferred and not firstAdmission then
        -- The third value names the failed check (session diagnostics only);
        -- the failure code itself stays STORE_INVALID.
        if not PlainTable(wrapper) then return nil, "STORE_INVALID", "STORE_DATA_ABSENT" end
        if next(wrapper) == nil then return nil, "STORE_INVALID", "STORE_DATA_EMPTY" end
        if rawget(wrapper, "schemaVersion") ~= 1 then
            return nil, "STORE_INVALID", "STORE_DATA_SCHEMA"
        end
        for _, field in ipairs({"settings", "chars", "accountCharacters", "migrationMarker"}) do
            if not PlainTable(rawget(wrapper, field)) then
                return nil, "STORE_INVALID", "STORE_DATA_FIELD:" .. field
            end
        end
        local known = {schemaVersion=true, storeRevision=true,
            settingsRevision=true, accountRevision=true, settingsVersion=true,
            settings=true, chars=true, accountCharacters=true,
            migrationMarker=true}
        for key in pairs(wrapper) do
            if not known[key] then return nil, "STORE_INVALID", "STORE_DATA_UNKNOWN_KEY" end
        end
        local marker = rawget(wrapper, "migrationMarker")
        if rawget(marker, "version") ~= 1
            or type(rawget(marker, "completed")) ~= "boolean"
            or not DECISION[rawget(marker, "decision")] then
            return nil, "STORE_INVALID", "STORE_DATA_MARKER"
        end
        for key in pairs(marker) do
            if key ~= "version" and key ~= "completed" and key ~= "decision" then
                return nil, "STORE_INVALID", "STORE_DATA_MARKER"
            end
        end
        local highest = StoreData.revision
        for _, key in ipairs({"storeRevision", "settingsRevision",
                "accountRevision"}) do
            local probe = {value=rawget(wrapper, key)}
            local exact, why = counters.Preflight({
                {owner=probe, key="value", amount=1},
            })
            if not exact then return nil, why, "STORE_DATA_REVISION:" .. key end
            highest = math.max(highest, probe.value)
        end
        StoreData.revision = highest
        -- A-STATE-01: offered onwards detached; a stale graph copy an earlier
        -- build left in the saved wrapper is never served or carried on.
        local detached = StoreData.Detached(wrapper)
        StoreData.current = {db=db, value=detached}
        return detached
    end
    local revision, why = counters.Advance(StoreData, "revision", 1)
    if not revision then return nil, why end
    local wrapper = {
        schemaVersion = 1,
        storeRevision = revision,
        settingsRevision = revision,
        accountRevision = revision,
        settingsVersion = NormalizeVersion(db.settingsVersion),
        -- A-STATE-01: empty detached tables, never db.settings, db.chars or
        -- db.accountCharacters (see the block comment above).
        settings = {},
        chars = {},
        accountCharacters = {},
        migrationMarker = {
            version = 1,
            completed = false,
            decision = tostring(token and token.decision or "current"),
        },
    }
    StoreData.current = {db=db, value=wrapper}
    return wrapper
end

-- The bundle owner asks for the exact wrapper built for the exact database it
-- is committing; anything else returns nil rather than a foreign candidate.
function StoreData.Durable(db)
    local current = StoreData.current
    if current and current.db == db then return current.value end
    return nil
end
AuthorityBootstrap.__storeData = StoreData.Durable
AuthorityBootstrap.__bounds = function()
    local out = {}
    for k, v in pairs(CharMigration.BOUNDS) do out[k] = v end
    return out
end
AuthorityBootstrap.__caps = function()
    local out = {}
    for k, v in pairs(CharMigration.CAPS) do out[k] = v end
    return out
end

function CharMigration.Begin(db, sourceVersion)
    return {db=db, sourceVersion=sourceVersion, cursor=nil,
        name=nil, pending=nil, done=false, failure=nil, seen={},
        stack=nil, settingsCharged=false,
        pumpRows=0, pumpEdges=0, pumpNodes=0, pumpBytes=0,
        rows=0, edges=0, nodes=0, graphBytes=0,
        cursorEntries=0, comparisons=0, comparedBytes=0}
end

-- Returns true when the whole frontier is complete, false while work remains.
function CharMigration.Pump(work)
    if work.failure then return true end
    if work.done then return true end
    local db = work.db
    if type(db.chars) ~= "table" then work.done = true; return true end
    local caps = CharMigration.CAPS
    -- Per-pump ledgers, reset at the start of every pump.
    work.pumpRows, work.pumpEdges = 0, 0
    work.pumpNodes, work.pumpBytes = 0, 0
    while true do
        -- Line 1347: "The settings graph has the same per-graph bounds." It is
        -- charged through the same resumable frontier, once, before the rows.
        if not work.settingsCharged then
            if work.stack == nil then
                CharMigration.Open(work, db.settings)
                if work.failure then return true end
            end
            local verdict = CharMigration.ChargeSlice(work)
            if verdict == "failed" then return true end
            if verdict == "capped" then return false end
            work.settingsCharged = true
        end
        if work.name == nil then
            local name, state = next(db.chars, work.cursor)
            if name == nil then work.done = true; return true end
            work.name, work.cursor, work.pending = name, name, nil
            -- Shape drift is filled without replacing the state table, its
            -- safety latches, or newer fields. A row carries at most 64 direct
            -- keys (line 1347), which is exactly one pump edge cap, so the fill
            -- itself stays atomic while its graph does not.
            state = EnsureStateShape(state)
            db.chars[name] = state
            FillMissing(state, FreshState())
            -- This mutates the live row in place; the read snapshot must not
            -- survive it.
            InvalidateStateSnapshot()
            work.pumpRows = work.pumpRows + 1
            -- One selected-row ordinal per admitted row (the SM dimension).
            work.rows = work.rows + 1
            work.cursorEntries = work.cursorEntries + 1
            if not CharMigration.WithinBounds(work) then return true end
            CharMigration.Open(work, state)
            if work.failure then return true end
        end
        if work.stack ~= nil then
            local verdict = CharMigration.ChargeSlice(work)
            if verdict == "failed" then return true end
            if verdict == "capped" then return false end
        end
        local state = db.chars[work.name]
        local pending = type(state) == "table" and state.tomeTogglePending or nil
        if type(pending) == "table" and work.sourceVersion < SETTINGS_VERSION then
            while true do
                local lever, value = next(pending, work.pending)
                if lever == nil then break end
                work.pending = lever
                if type(value) == "number" and value == value
                    and value < math.huge and value > -math.huge then
                    pending[lever] = { t=value, want=true }
                end
                work.pumpEdges = work.pumpEdges + 1
                if work.pumpEdges >= caps.edges then return false end
            end
        end
        work.name, work.pending = nil, nil
        if work.pumpRows >= caps.rows then return false end
    end
end

-- MASTER-RC-001: the per-character half of this migration is now driven
-- incrementally by CharMigration above. What remains here is the bounded
-- settings-level tweak, which is constant work.
local function MigratePendingToggleRecords(db, sourceVersion)
    -- v1.19.x had no qualification toggle.  Defaulting that newly introduced
    -- filter on during an upgrade can make a successfully migrated library
    -- appear empty when the legacy cache has only one DPS category per
    -- loadout.  Preserve an explicit newer preference, but let legacy users
    -- see their converted builds on first open.
    local legacyBuildFilters = type(db.buildFilters) == "table"
        and db.buildFilters or nil
    if sourceVersion == 1 and legacyBuildFilters
        and legacyBuildFilters.qualifiedOnly == nil then
        legacyBuildFilters.qualifiedOnly = false
    end
end

local MIGRATIONS = {
    [1] = function() end, -- baseline for previously unversioned saves
    [2] = MigratePendingToggleRecords,
}

local function ApplyMigrations(db)
    local version = NormalizeVersion(db.settingsVersion)
    local sourceVersion = version
    if version > SETTINGS_VERSION then return end -- future owner wins
    while version < SETTINGS_VERSION do
        local nextVersion = version + 1
        local migrate = MIGRATIONS[nextVersion]
        if migrate then migrate(db, sourceVersion) end
        version = nextVersion
        -- Stamp only after the idempotent migration completed successfully.
        db.settingsVersion = version
    end
    if db.settingsVersion ~= SETTINGS_VERSION then
        db.settingsVersion = SETTINGS_VERSION
    end
end

-- ===================================================================
-- AuthorityBootstrapCoordinatorV1 -- the sole startup sequencing owner.
-- One V1 slice per PumpAuthorityBootstrap call; a pending slice schedules
-- another pump and releases the Lua stack. Dependents are released only when
-- the coordinator itself reaches STORE_READY (architecture line 1519), never
-- because an initialization call completed and never because a pcall
-- succeeded (line 1206).
-- ===================================================================

-- Architecture line 1715: "Repeated calls with the same exact token pump the
-- same private handle." This is that handle. Store.Init keeps exactly one,
-- advances it by exactly one V1 slice per call, and replaces it only when the
-- exact durable source identity drifts -- which is a new process start, never
-- a resumption. There is no private multi-slice drive: continuation
-- scheduling belongs to the MainLifecycle scheduler (lines 1203-1204).
local privateBootstrapHandle = nil

local function OwnerCall(C, name, fn, a, b)
    local ok, value = pcall(fn, a, b)
    if ok then return true, value end
    local stage = C.state
    C.state = SS.INVALID
    C.result = {state="failed", reason="STORE_INVALID", owner=name, error=value,
        stage=stage}
    return false
end

local function BootstrapSlice(C)
    local state = C.state
    if state ~= SS.UNBOUND and NexusDB ~= C.database then
        C.state = SS.INVALID
        C.result = {state="failed", reason="STORE_INVALID", detail="SOURCE_DRIFT",
            stage=state}
        return
    end
    if state == SS.UNBOUND then
        local token = SelectAuthorityDatabaseV1()
        C.token = token
        if token.failure then
            C.state = token.failure
            C.result = {state="failed", row=token.row, stage=state,
                reason=token.failure == SS.FUTURE_SCHEMA
                    and "FUTURE_SCHEMA" or "STORE_INVALID"}
            return
        end
        if not BindSelectedDatabase(token) then
            C.state = SS.INVALID
            C.result = {state="failed", reason="STORE_INVALID",
                detail="BIND_VERIFICATION", stage=state}
            return
        end
        token.legacyClass = LegacyTerminalClass(token)
        C.database = token.selected
        C.state = SS.LEGACY_BIND
        return
    end

    if state == SS.LEGACY_BIND then
        C.futureSettingsOwner = HasFutureSettingsOwner(C.database)
        C.knownSavedFormat = SavedFormat.Classify(C.database) == "known"
        C.state = C.token.bundleDeferred and SS.BUNDLE_ADMISSION
            or SS.CHAR_MIGRATION
        return
    end

    if state == SS.CHAR_MIGRATION or state == SS.BUNDLE_ADMISSION then
        local db = C.database
        if C.futureSettingsOwner then
            C.state = SS.AUTHORITY
            return
        end
        if C.charWork == nil then
            if type(db.chars) ~= "table" then
                db.chars = {}
                InvalidateStateSnapshot()
            end
            if type(db.settings) ~= "table" then db.settings = {} end
            local profile = Nexus.DefaultProfile
            FillMissing(db.settings, profile and profile.defaultSettings or {})
            -- The source version is captured before ApplyMigrations stamps it,
            -- so the incremental pending migration still knows where it came
            -- from.
            C.charWork = CharMigration.Begin(db,
                NormalizeVersion(db.settingsVersion))
        end
        -- Exactly one bounded frontier pump per coordinator slice. The state
        -- stays STORE_CHAR_MIGRATION_PENDING until the frontier completes, so
        -- a large character map spans slices instead of one unbounded scan.
        if not CharMigration.Pump(C.charWork) then return end
        -- A source past any complete bound, or carrying a cycle, cross-map
        -- alias, over-deep graph or over-wide key, fails closed here. It is
        -- never partially admitted.
        if C.charWork.failure then
            C.state = SS.INVALID
            C.result = {state="failed", reason="STORE_INVALID",
                detail=C.charWork.failure, stage=state,
                -- Already measured at the refusal; carried, not recomputed.
                keyWidth=C.charWork.keyWidth}
            return
        end
        -- Line 1346: the completed frontier yields ONE detached StoreDataV1.
        -- The account map is NOT created here: a read-only catalog verdict must
        -- withhold the account owner entirely, and the only authorized creation
        -- site is the guarded one in STORE_COMPACTION_PENDING. The wrapper
        -- holds a detached empty table in place of every graph (A-STATE-01),
        -- so building the candidate never writes to the database.
        local storeData, storeDataWhy, storeDataCause = StoreData.Build(db, C.token)
        if not storeData then
            C.state = SS.INVALID
            C.result = {state="failed",
                reason=storeDataWhy or "GENERATION_EXHAUSTED",
                stage=state, cause=storeDataCause}
            return
        end
        C.storeData = storeData
        -- Version stamping happens only after the row work completed, which
        -- preserves "stamp only after the idempotent migration succeeded".
        ApplyMigrations(db)
        C.state = SS.AUTHORITY
        return
    end

    if state == SS.AUTHORITY then
        local db = C.database
        -- Initialization is once per coordinator/database, not once per catalog
        -- slice. Repeating Evidence.Init discards detached preparation and scans
        -- the same evidence memberships thousands of times. Catalog.Init below
        -- still resumes and validates its exact source/owner token on every pump.
        if not C.authorityOwnersInitialized then
            -- Lines 2983-2985: the exact PR #68 LegacyDataMigration direct writer
            -- is retired at load and stays inert unless this coordinator
            -- classifies the recovery input and authorizes this exact database.
            -- The classification reads only fixed top-level metadata and writes
            -- nothing, and it happens before any authority bootstrap work.
            local migration = Nexus.LegacyDataMigration
            if migration and type(migration.ClassifyLegacyWriterV1) == "function" then
                local okClass, classified = OwnerCall(C,
                    "LegacyDataMigration.ClassifyLegacyWriterV1",
                    migration.ClassifyLegacyWriterV1, db, C)
                if not okClass then return end
                C.legacyRecovery = classified
            end
            -- The evidence pool is admitted before the catalog so overlay writes
            -- can attach content-addressed references.
            -- AUTHORITY-COORDINATOR-DRIVE BEGIN. This is AuthorityBootstrapCoordinatorV1
            -- itself, the sole startup sequencing owner named at architecture
            -- lines 1207-1211. Every surface below is handed to OwnerCall by
            -- reference and invoked by the coordinator with C in hand; no
            -- dependent drives another domain here.
            if Nexus.LoadoutEvidence and Nexus.LoadoutEvidence.Init
                and not OwnerCall(C, "LoadoutEvidence.Init",
                    Nexus.LoadoutEvidence.Init, db) then
                return
            end
            -- MASTER-RC-001: open the bootstrap seal before the catalog owner is
            -- released, so a completed admission installs no public pointer while
            -- the coordinator is still short of its serving-publication state
            -- (architecture 1517-1519, 1715).
            if Nexus.BuildCatalog
                and type(Nexus.BuildCatalog.BeginBootstrapSealV1) == "function"
                and not OwnerCall(C, "BuildCatalog.BeginBootstrapSealV1",
                    Nexus.BuildCatalog.BeginBootstrapSealV1) then
                return
            end
            -- The saved choice to load Community Builds only on request: the
            -- catalog then admits the player's own and the shipped builds and
            -- holds every other saved row unread (BuildCatalog
            -- SetAdmissionScopeV1). Decided once per coordinator, before the
            -- first admission slice, and never from a read.
            if Nexus.BuildCatalog
                and type(Nexus.BuildCatalog.SetAdmissionScopeV1) == "function"
                and not OwnerCall(C, "BuildCatalog.SetAdmissionScopeV1",
                    Nexus.BuildCatalog.SetAdmissionScopeV1,
                    SavedFormat.CommunityOnDemand(db) and "own" or "full") then
                return
            end
            C.authorityOwnersInitialized = true
        end
        if Nexus.BuildCatalog and Nexus.BuildCatalog.Init then
            local ok, summary = OwnerCall(C, "BuildCatalog.Init",
                Nexus.BuildCatalog.Init, db, Nexus.BundledBuilds)
            if not ok then return end
            C.catalogSummary = summary
            -- MASTER-RC-006: the coordinator dispatches one catalog admission
            -- slice per coordinator slice. It stays in this state and exposes
            -- the domain tag used by bounded offline drivers until the exact
            -- same private handle reaches a terminal result.
            if type(summary) == "table" and summary.state == "pending" then
                return
            end
        end
        -- AUTHORITY-COORDINATOR-DRIVE END
        C.state = SS.COMPACTION
        return
    end

    if state == SS.COMPACTION then
        local db = C.database
        local readOnly = C.catalogSummary and C.catalogSummary.readOnly
        if AccountWritesAllowed(db) and not readOnly then
            db.accountCharacters = type(db.accountCharacters) == "table"
                and db.accountCharacters or {}
            if not C.accountRegistrationDone then
                if not OwnerCall(C, "Store.RegisterCurrentCharacter",
                    Store.RegisterCurrentCharacter) then
                    return
                end
                C.accountRegistrationDone = true
            end
            -- MASTER-RC-009. The current-character owner proof is an admission
            -- input, and it only became available now -- after BuildCatalog was
            -- admitted in STORE_AUTHORITY_PENDING. The coordinator owns
            -- admission (line 1201), so IT re-proves the catalog. A read must
            -- never do this, which is why the read gate now only records the
            -- request.
            --
            -- The re-proof is CONDITIONAL: one pure status read reports whether
            -- the owner proof actually drifted, and only then is a rebind
            -- driven. An ordinary login, where the identity was already
            -- available when the catalog was admitted, performs no extra
            -- admission work at all.
            local catalog = Nexus.BuildCatalog
            if catalog and type(catalog.Status) == "function"
                and type(catalog.RebindRequired) == "function"
                and type(catalog.PumpAuthorityRebindV1) == "function" then
                pcall(catalog.Status)
                if catalog.RebindRequired() then
                    -- AUTHORITY-COORDINATOR-DRIVE BEGIN. MASTER-RC-001: the
                    -- evidence pool is admitted before the catalog on the
                    -- rebind path too. Catalog.Init used to do this itself by
                    -- driving LoadoutEvidence directly, which lines 1207-1211
                    -- forbid; the coordinator owns the order instead.
                    local target = type(catalog.PendingRebindDatabaseV1)
                        == "function" and catalog.PendingRebindDatabaseV1()
                        or db
                    local evidence = Nexus.LoadoutEvidence
                    local source = type(target)=="table"
                        and (rawget(target,"authorityBundle") or target) or nil
                    if evidence and type(evidence.Init)=="function"
                        and type(target)=="table"
                        and (C.rebindEvidenceDb~=target
                            or C.rebindEvidenceSource~=source
                            or C.rebindEvidenceOwner~=evidence
                            or C.rebindEvidenceInit~=evidence.Init) then
                        if not OwnerCall(C,"LoadoutEvidence.Init",evidence.Init,target) then
                            return
                        end
                        C.rebindEvidenceDb,C.rebindEvidenceSource=target,source
                        C.rebindEvidenceOwner,C.rebindEvidenceInit=evidence,evidence.Init
                    end
                    -- AUTHORITY-COORDINATOR-DRIVE END
                    local ok, rebound = OwnerCall(C, "BuildCatalog.PumpAuthorityRebindV1",
                        catalog.PumpAuthorityRebindV1)
                    if not ok then return end
                    C.catalogSummary = type(rebound) == "table" and rebound.summary or nil
                    if type(C.catalogSummary) == "table"
                        and C.catalogSummary.state == "pending" then return end
                end
            end
        end
        -- Bounded legacy-data/DPS recovery runs only under this coordinator,
        -- and only after the current character is part of the staged
        -- snapshot -- the exact PR #68 relative order, now coordinator-owned.
        local migration = Nexus.LegacyDataMigration
        local recovery
        -- AUTHORITY-COORDINATOR-DRIVE BEGIN. This is AuthorityBootstrapCoordinatorV1
        -- itself, the sole startup sequencing owner named at architecture
        -- lines 1207-1211. Every surface below is handed to OwnerCall by
        -- reference and invoked by the coordinator with C in hand; no
        -- dependent drives another domain here.
        if migration and type(migration.Init) == "function"
            and not C.futureSettingsOwner and not C.knownSavedFormat
            and not readOnly then
            -- A known saved format 3-5 is not started through the older
            -- account/DPS converter: its commit replaces those tables without
            -- an archive. They stay as that format left them.
            local okRecovery, summary = OwnerCall(C, "LegacyDataMigration.Init",
                migration.Init, db)
            if not okRecovery then return end
            recovery = summary
        end
        -- DPS migration owns generated build references, so it must finish
        -- before compaction/retention can classify a page as unreferenced.
        local dataReady = not recovery or recovery.complete == true
        -- A read-only saved root is never converted (its legacy DPS stays as
        -- the other version left it).
        if Nexus.DpsCapture and not readOnly and dataReady
            and not C.futureSettingsOwner
            and type(Nexus.DpsCapture.MigrateLegacyLeaderboard) == "function"
            and not OwnerCall(C, "DpsCapture.MigrateLegacyLeaderboard",
                Nexus.DpsCapture.MigrateLegacyLeaderboard) then
            return
        end
        -- AUTHORITY-COORDINATOR-DRIVE END
        C.state = SS.FINAL_COMMIT
        return
    end

    if state == SS.FINAL_COMMIT then
        -- The one complete durable bundle pointer and its serving pair are
        -- written by the catalog authority owner during
        -- STORE_AUTHORITY_PENDING. This slice seals the bootstrap disposition
        -- and publishes the exact migration marker the committed bundle
        -- carries, so the durable receipt is visible before any legacy write.
        C.sealed = C.token.decision
        if not C.futureSettingsOwner then
            PublishMigrationMarker(C.database, C.sealed)
        end
        C.state = SS.LEGACY_DISPOSITION
        return
    end

    if state == SS.LEGACY_DISPOSITION then
        local disposed, failure = DisposeLegacyBinding(C.token)
        if not disposed then
            C.state = failure
            C.result = {state="failed", legacyClass=C.token.legacyClass, stage=state,
                reason=failure == SS.DISPOSITION_FAILED
                    and "LEGACY_DISPOSITION_FAILED"
                    or "LEGACY_DISPOSITION_REAUTH_REQUIRED"}
            return
        end
        C.state = SS.SERVING_PUBLICATION
        return
    end

    if state == SS.SERVING_PUBLICATION then
        -- MASTER-RC-001, architecture 1517-1519: "Only after the disposition
        -- completes does STORE_SERVING_PUBLICATION_PENDING construct/verify the
        -- replacement serving pair and perform the final currentServingRoot
        -- swap." The catalog held its admitted generation privately sealed
        -- through every earlier state; this is where it becomes public
        -- authority, and only here.
        if Nexus.BuildCatalog
            and type(Nexus.BuildCatalog.PublishSealedServingV1) == "function"
            and not OwnerCall(C, "BuildCatalog.PublishSealedServingV1",
                Nexus.BuildCatalog.PublishSealedServingV1) then
            return
        end
        C.state = SS.READY
        C.result = {state="ready", result="BOOTSTRAP_COMMITTED",
            decision=C.sealed}
        if not C.deferAutomaticMaintenance then C:StartAutomaticMaintenance() end
        return
    end
end

------------------------------------------------------------------------
-- MASTER-RC-001: the post-ready Store mutation pipeline.
--
-- Architecture 1538-1540 opens core/Store.lua's own exhaustive transition
-- table; rows 1580-1602 define this closed sub-machine. Line 4850 (DPS-01)
-- names its absence directly as a required expected-red: "a post-ready mutation
-- has no closed result/route ledger".
--
--   STORE_READY | valid RegisterCurrentCharacter, Retention, or Compaction with
--                 no active input/candidate
--       -> capture one exact StoreMutationTokenV1; MUTATION_BUILD, pending
--   MUTATION_BUILD | bounded slice incomplete          -> same state, pending
--   MUTATION_BUILD | candidate complete and token exact -> MUTATION_FINAL, pending
--   MUTATION_FINAL | complete success
--       -> STORE_READY, {state="ready", result="MUTATION_COMMITTED"}
--   MUTATION_FINAL | post-publication notification fault
--       -> STORE_READY, {state="ready", result="MUTATION_COMMITTED",
--                        notification="PENDING"}
--   MUTATION_BUILD or MUTATION_FINAL | any second mutation request
--       -> same state, {state="failed", reason="STORE_MUTATION_BUSY"}
--
-- ENTRY CONDITION. Reachable only FROM STORE_READY. The bootstrap coordinator's
-- own Store.RegisterCurrentCharacter call in STORE_COMPACTION_PENDING is a
-- bootstrap finalizer step and deliberately does NOT enter this machine.
--
-- EXPORT CEILING. RAW-01 fixes "exact Store 9, Retention 8, and Compaction 8 API
-- inventories plus two counted private Store mutation entries". This adds no
-- public Store/Retention/Compaction export.
--
-- CORRECTION (sixth consultation). The architecture's TWO COUNTED PRIVATE
-- ENTRIES are named at lines 1907-1912 and they are
-- `StoreAuthorityOwnerV1.UpdateSettingsV1` and `StoreAuthorityOwnerV1.UpdateStateV1`
-- -- "callable only by the static internal caller inventory... The nine-export
-- public Store inventory therefore remains exact". They are NOT the coordinator
-- methods below. `BeginStoreMutationV1`/`PumpStoreMutationV1` are internal
-- implementation detail of this machine and do not substitute for, or count as,
-- those two named entries. An earlier revision of this comment claimed they did;
-- it was wrong, and the claim is recorded here as withdrawn so it is not
-- reintroduced. `UpdateSettingsV1`/`UpdateStateV1` remain owed by MASTER-RC-001:
-- line 1900's "must migrate all current direct table writes to them and reject
-- any unlisted Store writer" is mandatory, in explicit contrast to line 1197's
-- conditional "if implementation adds it" wording for a genuinely optional item.
------------------------------------------------------------------------

local MUTATION_ROUTES = {
    RegisterCurrentCharacter=true, Retention=true, Compaction=true,
}

-- MASTER-RC-001: the bound post-ready mutation owner, recorded by Store.Init.
-- An ongoing RegisterCurrentCharacter submits through this coordinator instead
-- of writing durably on its own; architecture 1897-1899 says that export
-- "submits one StoreAuthorityOwnerV1 mutation and can complete only through a
-- complete bundle replacement".
local boundCoordinator

-- Forward declarations. The account-row candidate helpers are defined with the
-- other account helpers below, after CurrentIdentity/AccountRowMatchesCurrent,
-- which this pipeline is textually above.
local BuildAccountRowCandidate, CommitAccountRowCandidate

-- One immutable StoreMutationTokenV1. It pins the selected identity and the
-- durable bundle behind it, so any drift under the candidate is detectable
-- without re-deriving the source.
local function CaptureStoreMutationToken(C, route, request)
    local db = C.database
    return {
        route=route,
        requestIdentity=type(request) == "table" and request.identity or route,
        selected=db,
        globalSelected=NexusDB,
        bundle=type(db) == "table" and rawget(db, "authorityBundle") or nil,
    }
end

local function StoreMutationTokenIsExact(C, token)
    if type(token) ~= "table" or C.database ~= token.selected then return false end
    if NexusDB ~= token.globalSelected then return false end
    return type(token.selected) ~= "table"
        or rawget(token.selected, "authorityBundle") == token.bundle
end

-- Notification faults are observed through the normative catalog diagnostic
-- surface (architecture line 1721 names Status/DebugStats), never through a new
-- export and never by duplicating retry logic: the bounded replay itself is
-- already owned by BuildCatalog's NotifyBuild/ReplayPendingNotification pair
-- (MASTER-RC-015), and this only reads whether one was recorded.
local function NotificationFailureCount()
    local catalog = Nexus.BuildCatalog
    if type(catalog) ~= "table" or type(catalog.DebugStats) ~= "function" then
        return nil
    end
    local ok, stats = pcall(catalog.DebugStats)
    if not ok or type(stats) ~= "table" then return nil end
    return tonumber(stats.notificationFailures)
end

-- The bounded build slice. It allocates and proves the candidate off-state and
-- performs no durable write on any route.
local function StoreMutationBuildSlice(C, mutation)
    if mutation.route == "RegisterCurrentCharacter" then
        local candidate = BuildAccountRowCandidate(C.database)
        if not candidate then return false, "CANDIDATE_FAILED" end
        mutation.candidate = candidate
        return true
    end
    -- Retention and Compaction own their own bounded internal frontiers; the
    -- candidate this phase proves is that the route is admissible and its owner
    -- is present. Their durable work belongs to the final-commit phase, which
    -- is where their existing transactional commit already lives.
    local owner = mutation.route == "Retention" and Nexus.DataRetention
        or Nexus.DataCompaction
    if type(owner) ~= "table" then return false, "CANDIDATE_FAILED" end
    mutation.candidate = {owner=owner}
    return true
end

-- The final commit. Exactly one durable route action, then the post-publication
-- notification outcome is read.
local function StoreMutationFinalCommit(C, mutation)
    if mutation.notificationBefore == nil then
        mutation.notificationBefore = NotificationFailureCount()
    end
    local before = mutation.notificationBefore
    local committed
    if mutation.route == "RegisterCurrentCharacter" then
        committed = CommitAccountRowCandidate(C.database, mutation.candidate) ~= nil
    elseif mutation.route == "Retention" then
        local owner = mutation.candidate.owner
        if type(owner.Enforce) ~= "function" then return false, "CANDIDATE_FAILED" end
        local ok, result = pcall(owner.Enforce, C.database, "post-ready mutation")
        if not ok or type(result) ~= "table" then return false, "CANDIDATE_FAILED" end
        mutation.ownerTicket = result.mutationTicket or mutation.ownerTicket
        if result.blocked or result.readOnly or result.state == "failed" then
            return false, result.reason or "CANDIDATE_FAILED"
        end
        if result.pending == true or result.state == "pending" then return nil end
        committed = true
    else
        local owner = mutation.candidate.owner
        if type(owner.Pump) ~= "function" then return false, "CANDIDATE_FAILED" end
        local ok, result = pcall(owner.Pump)
        if not ok or type(result) ~= "table" then return false, "CANDIDATE_FAILED" end
        mutation.ownerTicket = result.mutationTicket or mutation.ownerTicket
        if result.blocked or result.readOnly or result.state == "failed" then
            return false, result.reason or "CANDIDATE_FAILED"
        end
        if result.pending == true or result.state == "pending" then return nil end
        committed = true
    end
    if not committed then return false, "CANDIDATE_FAILED" end
    local after = NotificationFailureCount()
    local faulted = before ~= nil and after ~= nil and after > before
    return true, nil, faulted
end

local function StoreMutationSlice(C)
    local mutation = C.mutation
    if not mutation then return C.result end
    local ticket = mutation.ownerTicket
    if ticket and ticket.state == "committed" and ticket.committed == true
        and ticket.database == C.database and NexusDB == C.database
        and rawget(C.database, "authorityBundle") == ticket.bundle then
        -- Only the retained owner's exact terminal receipt can advance the
        -- token after its own publication. An unrelated bundle never rebinds it.
        mutation.token.bundle = ticket.bundle
    end
    if not StoreMutationTokenIsExact(C, mutation.token) then
        C.mutation, C.state = nil, SS.READY
        C.result = {state="ready", result="SOURCE_DRIFT"}
        return C.result
    end
    if C.state == SS.MUTATION_BUILD then
        local ok, why = StoreMutationBuildSlice(C, mutation)
        if not ok then
            C.mutation, C.state = nil, SS.READY
            C.result = {state="ready", result=why}
            return C.result
        end
        C.state = SS.MUTATION_FINAL
        C.result = {state="pending", store=C.state}
        return C.result
    end
    local ok, why, faulted = StoreMutationFinalCommit(C, mutation)
    if ok == nil then
        C.result = {state="pending", store=C.state}
        return C.result
    end
    C.mutation, C.state = nil, SS.READY
    if not ok then
        C.result = {state="ready", result=why}
        return C.result
    end
    -- Architecture line 1598, literally. The mutation is committed and final;
    -- only the notification is outstanding, and its bounded replay is already
    -- scheduled by BuildCatalog.
    C.result = {state="ready", result="MUTATION_COMMITTED",
        notification=faulted and "PENDING" or nil}
    return C.result
end

function AuthorityBootstrap.New(options)
    local C = {state=SS.UNBOUND, result={state="pending", store=SS.UNBOUND}}
    C.deferAutomaticMaintenance = type(options)=="table"
        and options.deferAutomaticMaintenance==true
    -- Required Community startup owns its cursors before background maintenance
    -- can replace their serving root. Standalone Store callers retain the old
    -- immediate initialization; MainLifecycle releases this once after entry
    -- and ordinary character registration have completed.
    function C:StartAutomaticMaintenance()
        if self.automaticMaintenanceStarted then return self.result end
        if self.result.state=="failed" then return self.result end
        if self.state~=SS.READY then return {state="pending"} end
        local catalog=Nexus.BuildCatalog
        if NexusDB~=self.database
            or catalog and catalog.BoundDatabase
                and catalog.BoundDatabase()~=self.database then
            self.automaticMaintenanceStarted=true
            self.state=SS.INVALID
            self.result={state="failed",reason="STORE_INVALID",detail="SOURCE_DRIFT",stage=SS.READY}
            return self.result
        end
        local root=catalog and catalog.RootState and catalog.RootState()
        if root and (root.state~="ROOT_ADMITTED" or root.candidate) then
            return {state="pending"}
        end
        self.automaticMaintenanceStarted=true
        -- AUTHORITY-COORDINATOR-DRIVE BEGIN. The same bootstrap coordinator
        -- retains this once-only owner initialization until MainLifecycle has
        -- finished required Community startup and ordinary registration.
        -- Dependents do not call maintenance owners or their pumps directly.
        if not (self.catalogSummary and self.catalogSummary.readOnly)
            and not self.futureSettingsOwner then
            if Nexus.DataCompaction and Nexus.DataCompaction.Init
                and not OwnerCall(self,"DataCompaction.Init",
                    Nexus.DataCompaction.Init,self.database) then return self.result end
            if Nexus.DataRetention and Nexus.DataRetention.Init then
                OwnerCall(self,"DataRetention.Init",Nexus.DataRetention.Init,self.database)
            end
        end
        -- AUTHORITY-COORDINATOR-DRIVE END
        return self.result
    end
    function C:State() return self.state end
    -- Explicit keep-current / preserve-legacy recovery (see Preserve above).
    -- Coordinator methods, not Store exports: the public inventory is exact.
    function C:LegacyRecoveryStatus() return Preserve.Status(self) end
    function C:LegacyRecoveryOffer() return Preserve.Offer(self) end
    function C:ConfirmLegacyRecovery(code) return Preserve.Confirm(self, code) end
    function C:Result() return self.result end
    function C:IsReady() return self.state == SS.READY end
    function C:Database() return self.database end
    function C:Settle()
        if self.state ~= SS.READY and self.result.state ~= "failed" then
            local catalogPending = (self.state == SS.AUTHORITY or self.state == SS.COMPACTION)
                and type(self.catalogSummary) == "table"
                and self.catalogSummary.state == "pending"
            self.result = {state="pending", store=self.state,
                workDomain=catalogPending and "catalog" or nil}
        end
        return self.result
    end
    function C:PumpAuthorityBootstrap()
        if self.state == SS.READY or self.result.state == "failed" then
            return self.result
        end
        -- Detached progress signal for startup scheduling. A pending phase may
        -- advance without changing its name. Observe the existing frontier;
        -- do not expose its tables or manufacture progress from call count.
        local state, work = self.state, self.charWork
        local edges, nodes, rows, bytes = work and work.edges,
            work and work.nodes, work and work.rows, work and work.graphBytes
        local pending, charged = work and work.pending, work and work.settingsCharged
        local pumps = self.catalogSummary and self.catalogSummary.pumps
        BootstrapSlice(self)
        local result = self:Settle()
        local after = self.charWork
        result.progressed = self.state ~= state or after ~= work
            or (after ~= nil and (after.edges ~= edges or after.nodes ~= nodes
                or after.rows ~= rows or after.graphBytes ~= bytes
                or after.pending ~= pending or after.settingsCharged ~= charged))
            or (self.catalogSummary ~= nil and self.catalogSummary.pumps ~= pumps)
        return result
    end
    -- Store.Init's binding entry. Repeating it never restarts bootstrap.
    function C:BindAuthorityDatabase()
        if self.state == SS.UNBOUND then BootstrapSlice(self) end
        return self:Settle()
    end
    -- MASTER-RC-001, counted private Store mutation entry 1 of 2.
    function C:BeginStoreMutationV1(request)
        local route = type(request) == "table" and request.route or request
        if self.state == SS.MUTATION_BUILD or self.state == SS.MUTATION_FINAL then
            -- Same state; the in-flight candidate is preserved, not discarded.
            return {state="failed", reason="STORE_MUTATION_BUSY"}
        end
        if self.state ~= SS.READY then
            return {state="failed", reason="STORE_ILLEGAL_TRANSITION"}
        end
        if not MUTATION_ROUTES[route] then
            return {state="failed", reason="STORE_ILLEGAL_TRANSITION"}
        end
        self.mutation = {route=route,
            token=CaptureStoreMutationToken(self, route, request)}
        self.state = SS.MUTATION_BUILD
        self.result = {state="pending", store=self.state}
        return self.result
    end
    -- MASTER-RC-001, counted private Store mutation entry 2 of 2.
    function C:PumpStoreMutationV1()
        if self.state ~= SS.MUTATION_BUILD and self.state ~= SS.MUTATION_FINAL then
            return self.result
        end
        return StoreMutationSlice(self)
    end
    return C
end

-- "The same exact token" is the bound identity the handle already selected.
-- A handle whose selected identity is still the exact authority source is the
-- same token and is pumped further; any drift is a different token.
local function PrivateHandleTokenIsExact(handle)
    local token = handle.token
    if token == nil then return false end
    return token.selected ~= nil and NexusDB == token.selected
end

-- Store.Init(coordinator) binds the exact database and returns the explicit
-- detached result {state="pending"} until the coordinator reaches
-- STORE_READY. It performs no dependent initialization itself: the PR #68
-- fall-through is removed (line 1646) and every dependent is released by the
-- coordinator at STORE_READY (line 1519).
function Store.Init(coordinator)
    if coordinator ~= nil then
        boundCoordinator = coordinator
        return coordinator:BindAuthorityDatabase()
    end
    -- No external sequencer was supplied. Store advances exactly one private
    -- handle by exactly one V1 slice per call (line 1715). Slice-limit
    -- exhaustion is never readiness: the caller keeps receiving the explicit
    -- detached {state="pending"} result until the coordinator reaches
    -- STORE_READY (line 1206), and completed migration work is never repeated
    -- because the same handle carries the pending state forward.
    local handle = privateBootstrapHandle
    if handle ~= nil and PrivateHandleTokenIsExact(handle) then
        return handle:PumpAuthorityBootstrap()
    end
    -- Either there is no handle yet, or the exact durable source drifted under
    -- it. Both are one process start: reclassify from the exact durable
    -- source, exactly as a reload does.
    handle = AuthorityBootstrap.New()
    privateBootstrapHandle = handle
    boundCoordinator = handle
    return handle:BindAuthorityDatabase()
end

local function CurrentIdentity()
    local name = UnitName and UnitName("player") or nil
    if not name or name == "" or name == "Unknown" then return nil end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if not realm or realm == "" then realm = GetRealmName and GetRealmName() end
    realm = tostring(realm or ""):gsub("%s+", "")
    if realm == "" or realm:lower() == "unknown" then return nil end
    local ownerKey = Identity.OwnerKey(name, realm)
    if not ownerKey then return nil end
    return ownerKey, tostring(name), ownerKey:match("@(.+)$")
end

function Store.CurrentOwnerKey()
    return CurrentIdentity()
end

-- Read-only. Can StoreAuthorityOwner.UpdateStateV1 write the current
-- character's row DURABLY right now? UpdateStateV1 creates an absent row, but
-- falls back to a transient, never-persisted row (and still returns true) when
-- identity, the database, its chars container or the schema is not usable, or
-- while the bound coordinator is not serving (mode "loading"/"unavailable"
-- with reason "lifecycle" or "migration-marker" below), so
-- a caller that must persist (for example an Orb recovery receipt) checks this
-- first and verifies the row afterwards. Nothing is created or changed here.
-- Returns {mode="durable", ownerKey=, rowPresent=, carriedFrom=} or
-- {mode="loading"|"unavailable", reason="identity"|"database"|"saved-format"|
--  "migration-marker"|"container"|"row"|"lifecycle"}. "saved-format" also
-- names format ("future"|"unverified"), savedFormat, supportedFormat and, for
-- an unverified format, the first failing field. carriedFrom names the plain
-- name-keyed row the first write will copy (known saved formats 3-5 only).
function Store.StateWriteStatus()
    local db = NexusDB
    -- The saved-format verdict is a property of the root, not of the
    -- character, so it is given first: a read-only root is refused even while
    -- the identity is not known yet, never reported as merely "loading".
    if type(db) == "table" then
        local formatClass, savedFormat, field = SavedFormat.Classify(db)
        if formatClass == "future" or formatClass == "unverified"
            or formatClass == "malformed" then
            local markerType, markerText
            if formatClass == "malformed" then markerType, markerText = SavedFormat.Describe(db) end
            return {mode="unavailable", reason="saved-format", format=formatClass,
                savedFormat=savedFormat, supportedFormat=SETTINGS_VERSION,
                knownFirst=SavedFormat.FIRST, knownLast=SavedFormat.LAST, field=field,
                markerType=markerType, markerText=markerText}
        end
    end
    local ownerKey = CurrentIdentity()
    if not ownerKey then return {mode="loading", reason="identity"} end
    if type(db) ~= "table" then return {mode="unavailable", reason="database"} end
    local C = boundCoordinator
    if type(C) == "table" and type(C.State) == "function" then
        local ok, state = pcall(C.State, C)
        if not ok then return {mode="unavailable", reason="lifecycle"} end
        if state == SS.FUTURE_SCHEMA then return {mode="unavailable", reason="migration-marker"} end
        if state == SS.INVALID or state == SS.DISPOSITION_FAILED
            or state == SS.DISPOSITION_REAUTH then
            return {mode="unavailable", reason="lifecycle"}
        end
        if state ~= SS.READY and state ~= SS.MUTATION_BUILD and state ~= SS.MUTATION_FINAL then
            return {mode="loading", reason="lifecycle"}
        end
    end
    if type(db.chars) ~= "table" then return {mode="unavailable", reason="container"} end
    local row = db.chars[ownerKey]
    if row ~= nil and type(row) ~= "table" then return {mode="unavailable", reason="row"} end
    local carriedFrom, carriedRow, why
    if row == nil then carriedFrom, carriedRow, why = SavedFormat.OwnedNameRow(db, ownerKey) end
    -- UpdateStateV1 writes only the temporary row until the copy may happen.
    if why == "not-admitted" then return {mode="loading", reason="lifecycle"} end
    return {mode="durable", ownerKey=ownerKey, rowPresent=row ~= nil,
        carriedFrom=carriedFrom}
end

local function AccountRowMatchesCurrent(row, ownerKey, name)
    if row == nil then return true end
    if type(row) ~= "table" then return false end
    if row.ownerKey ~= nil
        and Identity.CanonicalOwnerKey(row.ownerKey) ~= ownerKey then return false end
    if row.name ~= nil then
        if type(row.name) ~= "string"
            or not Identity.OwnerKeyMatchesAuthor(ownerKey, row.name) then
            return false
        end
        if row.name:find("-", 1, true)
            and Identity.CanonicalOwnerFromTransport(row.name) ~= ownerKey then
            return false
        end
    end
    if row.realm ~= nil then
        if type(row.realm) ~= "string" then return false end
        local rowRealm = row.realm:lower()
        if rowRealm ~= "" and rowRealm ~= "unknown"
            and Identity.CanonicalOwnerKey(Identity.OwnerKey(name, row.realm))
                ~= ownerKey then return false end
    end
    return true
end

-- A known saved format 3-5 keeps per-character rows under the plain character
-- name (db.chars[UnitName]), not name@realm. Such a row is this character's
-- only when all of these hold: this character has no canonical row yet;
-- exactly one plain-name key matches the name (no case variants); and the
-- account ledger that format keeps names this exact name@realm and no other
-- realm for that name. Anything else is ambiguous and stays where it is,
-- unread, never merged or deleted. Returns the plain key and row, or nil,
-- nil and a reason. Reads only.
function SavedFormat.OwnedNameRow(db, ownerKey)
    if type(db) ~= "table" or not ownerKey
        or SavedFormat.Classify(db) ~= "known" then return nil end
    local chars, ledger = rawget(db, "chars"), rawget(db, "accountCharacters")
    if type(chars) ~= "table" or chars[ownerKey] ~= nil then return nil end
    local name = ownerKey:match("^([^@]+)@")
    local foundKey, found
    for key, row in pairs(chars) do
        -- A plain key only: no "@" and no "-Realm" suffix, which PlayerKey
        -- would otherwise strip and so match a character of another realm.
        if type(key) == "string" and not key:find("@", 1, true)
            and not key:find("-", 1, true) and Identity.PlayerKey(key) == name then
            if foundKey ~= nil then return nil, nil, "ambiguous-name-rows" end
            foundKey, found = key, row
        end
    end
    if type(found) ~= "table" then return nil end
    local owners = 0
    for key, row in pairs(type(ledger) == "table" and ledger or {}) do
        local canonical = Identity.CanonicalOwnerKey(key)
        if canonical and canonical:match("^([^@]+)@") == name then
            owners = owners + 1
            if canonical ~= ownerKey or not AccountRowMatchesCurrent(row, ownerKey, name) then
                return nil, nil, "ambiguous-owner"
            end
        end
    end
    if owners ~= 1 then return nil, nil, "unestablished-owner" end
    -- The bounded character pass (cycle, alias and size checks) must have
    -- admitted the rows before one is copied: only in a coordinator state
    -- after that pass, never without a coordinator or after a failure.
    local C = boundCoordinator
    local okState, state = false, nil
    if type(C) == "table" and type(C.State) == "function" then
        okState, state = pcall(C.State, C)
    end
    if not okState or not (state == SS.AUTHORITY or state == SS.COMPACTION
        or state == SS.FINAL_COMMIT or state == SS.LEGACY_DISPOSITION
        or state == SS.SERVING_PUBLICATION or state == SS.READY
        or state == SS.MUTATION_BUILD or state == SS.MUTATION_FINAL) then
        return nil, nil, "not-admitted"
    end
    return foundKey, found
end

-- Alias-preserving copy of an admitted row; the original stays untouched.
function SavedFormat.Copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for key, child in pairs(value) do
        out[SavedFormat.Copy(key, seen)] = SavedFormat.Copy(child, seen)
    end
    return out
end

-- MASTER-RC-001. The account-row mutation is split into a candidate build and a
-- durable commit so the post-ready StoreMutationTokenV1 pipeline has a real
-- STORE_MUTATION_BUILD_PENDING phase to occupy (architecture 1580-1602). The
-- build allocates and populates the replacement row OFF-STATE and writes
-- nothing; only the commit assigns. Neither is a public export: Store's public
-- inventory stays at the exact nine RAW-01 fixes.
function BuildAccountRowCandidate(database)
    local ownerKey, name, realm = CurrentIdentity()
    if not ownerKey or type(database) ~= "table"
        or not AccountWritesAllowed(database) then return nil end
    local characters = type(database.accountCharacters) == "table"
        and database.accountCharacters or nil
    local existing = characters and characters[ownerKey] or nil
    if not AccountRowMatchesCurrent(existing, ownerKey, name) then return nil end
    -- Copy off-state: the published row is never mutated in place during build.
    local row = {}
    if type(existing) == "table" then
        for key, value in pairs(existing) do row[key] = value end
    end
    row.name, row.realm = name, realm
    local class = UnitClass and select(2, UnitClass("player")) or nil
    if class and class ~= "" then row.class = tostring(class):upper() end
    local ok, stamp = pcall(function() return time and time() or 0 end)
    if ok and tonumber(stamp) and tonumber(stamp) > 0 then
        row.lastSeen = math.floor(tonumber(stamp))
    end
    return {ownerKey=ownerKey, row=row}
end

function CommitAccountRowCandidate(database, candidate)
    if type(database) ~= "table" or type(candidate) ~= "table" then return nil end
    local characters = type(database.accountCharacters) == "table"
        and database.accountCharacters or {}
    database.accountCharacters = characters
    -- Preserve the published row's IDENTITY. The build phase prepared its
    -- fields off-state; the commit applies them onto the existing table rather
    -- than replacing it. Replacing it would change observable row identity,
    -- which tests/run_conservative_account_identity.lua proves must not happen
    -- ("registration replaced the existing canonical RealmA row"). The prepared
    -- row is a superset of the existing fields, so applying it is exactly the
    -- pre-existing in-place update.
    local existing = characters[candidate.ownerKey]
    if type(existing) == "table" then
        for key, value in pairs(candidate.row) do existing[key] = value end
        return candidate.ownerKey, existing
    end
    characters[candidate.ownerKey] = candidate.row
    return candidate.ownerKey, candidate.row
end

-- Public export 3 of the exact nine, classified DURABLE_MUTATION at line ~1888.
-- Architecture 1897-1899: it "submits one StoreAuthorityOwnerV1 mutation and can
-- complete only through a complete bundle replacement".
--
-- MASTER-RC-001, sixth consultation. Post-STORE_READY this SUBMITS into the
-- coordinator's post-ready machine and performs no synchronous durable write;
-- completion happens on later scheduler turns, one slice per turn, driven by
-- core/MainLifecycle.lua. Before STORE_READY -- the bootstrap finalizer at
-- STORE_COMPACTION_PENDING, and any caller with no bound coordinator -- the
-- exact prior synchronous build-then-commit is unchanged, because the
-- post-ready machine is reachable only FROM STORE_READY.
function Store.RegisterCurrentCharacter()
    local C = boundCoordinator
    if type(C) == "table" and type(C.State) == "function"
        and type(C.BeginStoreMutationV1) == "function"
        and C:State() == SS.READY then
        return C:BeginStoreMutationV1({route="RegisterCurrentCharacter"})
    end
    local database = NexusDB
    local candidate = BuildAccountRowCandidate(database)
    if not candidate then return nil end
    return CommitAccountRowCandidate(database, candidate)
end

function Store.IsAccountOwnerKey(ownerKey)
    local canonical = Identity.CanonicalOwnerKey(ownerKey)
    if not canonical or canonical:match("@unknown$") then return false end
    local database = NexusDB
    local characters = type(database) == "table"
        and database.accountCharacters or nil
    return type(characters) == "table"
        and type(characters[canonical]) == "table"
end

function Store.IsAccountBuild(build)
    if type(build) ~= "table" then return false end
    if build.isMine == true or build.importedSavedBuild == true then return true end
    return Store.IsAccountOwnerKey(build.ownerKey)
end

function Store.AccountCharacters()
    local database = NexusDB
    return type(database) == "table"
        and type(database.accountCharacters) == "table"
        and database.accountCharacters or {}
end

function Store.SettingsVersion()
    return SETTINGS_VERSION
end

-- Live subtable; callers re-fetch rather than caching so rename migration and
-- invalid pre-init globals are never latched. A read-only saved root gets its
-- one validated session settings table (ReadOnlyRoot.Settings): the same
-- table on every read, so the UI and the runtime see the same values, and
-- never the saved table.
function Store.Settings()
    local db = NexusDB
    if db and not HasFutureSettingsOwner(db)
        and type(db.settings) == "table" then return db.settings end
    if ReadOnlyRoot.Class(db) then return ReadOnlyRoot.Settings(db) end
    if not transientSettings then
        local profile = Nexus.DefaultProfile
        transientSettings = DeepCopy(profile and profile.defaultSettings or {})
    end
    return transientSettings
end

-- Read-only status of the player's explicit Sync mode choice, for its one
-- Build Library control and its one policy caller. Internals seam
-- (Nexus.MainInternals.SyncModeChoiceV1), not a Store export. A choice can be
-- written only into an initialized, supported or accepted known root whose
-- live saved settings table is the one Store.Settings() serves; any other
-- state is refused with its reason and never gets a session-only override.
-- The token names the exact saved root and settings table (as identity text,
-- not references), so a draft opened on another root is detected as stale.
function SavedFormat.ChoiceStatus()
    local db = NexusDB
    local class, savedFormat = SavedFormat.Classify(db)
    local settings
    if type(db) == "table" then settings = rawget(db, "settings") end
    local explicit = SavedFormat.ExplicitSyncMode(db, class)
    -- Observation is separate from the applied choice: read-only formats can
    -- contain a recognized value this build deliberately does not honor.
    -- Only plain saved tables establish absence; never inspect through a
    -- metatable or stringify arbitrary saved values, including for the token.
    local dbPlain = type(db) == "table" and getmetatable(db) == nil
    local settingsPlain = type(settings) == "table" and getmetatable(settings) == nil
    local stored, storedChoice, storedChoicePresent
    local storedChoiceState = "unknown"
    if dbPlain and settingsPlain then
        stored = rawget(settings, SavedFormat.CHOICE_KEY)
        storedChoicePresent = stored ~= nil
        if stored == nil then storedChoiceState = "absent"
        elseif stored == "automatic" or stored == "manual" or stored == "off" then
            storedChoiceState, storedChoice = "recognized", stored
        else storedChoiceState = "invalid" end
    end
    local accepted = class == "supported" or class == "known"
    local legacy = class == "known" and type(settings) == "table"
        and rawget(settings, "syncMode") or nil
    if legacy ~= "off" and legacy ~= "manual" then legacy = nil end
    local status = {key=SavedFormat.CHOICE_KEY, effective=SavedFormat.SyncMode(db),
        explicit=explicit, storedInvalid=accepted and stored ~= nil and explicit == nil,
        storedChoiceState=storedChoiceState, storedChoicePresent=storedChoicePresent,
        storedChoice=storedChoice,
        inherited=legacy or "automatic", inheritedSource=legacy and "legacy" or "default",
        format=class, savedFormat=savedFormat, writable=false,
        token={db=dbPlain and tostring(db) or "uninspectable",
            settings=settingsPlain and tostring(settings) or "uninspectable"}}
    if type(db) ~= "table" then status.reason = "database"; return status end
    if not accepted then status.reason = "saved-format"; return status end
    local C = boundCoordinator
    if type(C) ~= "table" or type(C.State) ~= "function" then
        status.reason = "loading"; return status
    end
    local ok, state = pcall(C.State, C)
    if not ok or (state ~= SS.READY and state ~= SS.MUTATION_BUILD
        and state ~= SS.MUTATION_FINAL) then
        status.reason = (state == SS.INVALID or state == SS.FUTURE_SCHEMA
            or state == SS.DISPOSITION_FAILED or state == SS.DISPOSITION_REAUTH)
            and "lifecycle" or "loading"
        return status
    end
    -- The coordinator initialized exactly one saved root. Another table in
    -- NexusDB, even a valid one, is a replaced root it never bound; it treats
    -- that as drift too (BootstrapSlice, StartAutomaticMaintenance).
    local boundOk, bound = false, nil
    if type(C.Database) == "function" then boundOk, bound = pcall(C.Database, C) end
    if not boundOk or bound ~= db then
        status.reason = "replaced"; return status
    end
    if type(settings) ~= "table" or getmetatable(settings) ~= nil
        or Store.Settings() ~= settings then
        status.reason = "settings"; return status
    end
    status.writable = true
    return status
end
Nexus.MainInternals.SyncModeChoiceV1 = function()
    return SavedFormat.ChoiceStatus()
end

-- MASTER-RC-001, the counted private `UpdateSettingsV1` entry: a user control
-- changes one setting through the Store owner instead of writing a settings
-- table it found itself, and learns whether the change was saved.
-- Static caller inventory: core/WishlistController.lua UpdateStoreSetting,
-- ui/Theme.lua Choose, core/MainLifecycle.lua ChooseLanguage and the Tome
-- permission callback, and core/SyncModePolicy.lua ApplyChoice (the explicit
-- Sync mode choice, SavedFormat.CHOICE_KEY only). For that one key this entry
-- validates first and writes only durably: an invalid value is refused, and a
-- root that SavedFormat.ChoiceStatus does not report writable is refused with
-- its reason, with no session settings or transient write.
--   {mode="durable"}                      written into the saved settings
--   {mode="session", format=, savedFormat=, note=} the saved root is
--       read-only: the change applies to this session's settings only and the
--       saved data is unchanged; `note` says why in words (a value this build
--       cannot validate is refused instead)
--   {mode="session", reason="database"}    no saved root is loaded yet
--   nil, "invalid-key" | "invalid-value"   refused; nothing changed
-- The existing direct writers of the live table keep their exact behavior;
-- this entry is the route for the controls that must report the outcome.
function StoreAuthorityOwner.UpdateSettingsV1(key, value)
    if type(key) ~= "string" or key == "" then return nil, "invalid-key" end
    if key == SavedFormat.ON_DEMAND_KEY then
        -- Saved only as the player's explicit choice and only durably: true,
        -- or absent (the default). Read at the next start-up, never now.
        if value ~= nil and type(value) ~= "boolean" then return nil, "invalid-value" end
        local _, writable = Nexus.MainInternals.CommunityOnDemandV1()
        if not writable or Store.Settings() ~= rawget(NexusDB, "settings") then
            return nil, "unavailable"
        end
        rawget(NexusDB, "settings")[key] = value == true and true or nil
        return {mode="durable"}
    end
    if key == SavedFormat.CHOICE_KEY then
        if not SavedFormat.SYNC_MODES[value] then return nil, "invalid-value" end
        local status = SavedFormat.ChoiceStatus()
        if not status.writable then return nil, "unavailable", status.reason end
        rawget(NexusDB, "settings")[key] = value
        return {mode="durable"}
    end
    local db = NexusDB
    local class = ReadOnlyRoot.Class(db)
    if class then
        local valid = ReadOnlyRoot.Valid(key, value)
        if valid == nil then return nil, "invalid-key" end
        if not valid then return nil, "invalid-value" end
        local settings = ReadOnlyRoot.Settings(db)
        if value == nil then settings[key] = nil
        else settings[key] = ReadOnlyRoot.Normalize(key, value) end
        local _, savedFormat = SavedFormat.Classify(db)
        return {mode="session", format=class, savedFormat=savedFormat,
            note=savedFormat and string.format(
                "saved data format %d is kept unchanged and read-only", savedFormat)
                or "the saved data format marker is not valid, so saved data is kept unchanged and read-only"}
    end
    local settings = Store.Settings()
    settings[key] = value
    if type(db) == "table" and rawget(db, "settings") == settings then
        return {mode="durable"}
    end
    return {mode="session", reason="database"}
end

-- Per-character live subtable. The full local identity is re-read on every
-- call. Until both name and realm are proven, callers share only the transient
-- session table; transient or ambiguous short-key state is never promoted.
-- MASTER-RC-001, architecture 1907-1912: the counted private `UpdateStateV1`
-- entry. This is now the SOLE authorized writer of the per-character state row.
-- Every caller that used to mutate the table `Store.State()` returned routes
-- here instead, so the read can hand back a defensive copy without silently
-- discarding writes.
--
-- The mutator receives the owned live row and mutates it in place, which
-- preserves each migrated site's exact prior read/write semantics -- the
-- boundary amendment 10 draws. Returns `true` plus the mutator's own results, so
-- a caller can still distinguish "no Store owner reachable" from a real result.
--
-- STILL OWED, disclosed rather than silently absorbed: the architecture's
-- durable-writer table (line 392 and its adjacent StoreDataV1 row) ultimately
-- requires State/Settings/registration mutations to be *submitted* and installed
-- by the coordinator "only in a complete bundle". This entry is synchronous,
-- because amendment 10 authorizes "no behavior change beyond preserving each
-- site's existing read/write semantics through the new path", and routing every
-- wishlist and flag write through an asynchronous bundle replacement is exactly
-- such a behavior change. Consolidating the write path here is the prerequisite
-- for that later step: there is now one place to change instead of 32.
-- The row UpdateStateV1 hands its mutator, resolved from the current
-- identity, database and saved format. Returns the row, whether it is the
-- durable row (false: the transient session row), its owner key and database,
-- and whether this call created the durable row.
function StoreAuthorityOwner.ResolveStateRowV1()
    local ownerKey = CurrentIdentity()
    local db = NexusDB
    if not ownerKey or type(db) ~= "table" or HasFutureSettingsOwner(db)
        or type(db.chars) ~= "table" then
        -- Same fallback the read has always used: a transient, never-persisted
        -- row while identity or the store is not yet usable.
        transientState = EnsureStateShape(transientState)
        return transientState, false
    end
    -- A-STATE-02: the lifecycle verdict Store.StateWriteStatus gives. While
    -- the bound coordinator has not reached STORE_READY or a post-ready
    -- MUTATION_* state, or its state cannot be read, the durable row is
    -- neither created nor written and the transient session row is used, on a
    -- supported format 2 as on every other format. A call before admission
    -- therefore inserts no key into db.chars while the bounded admission walk
    -- resumes over it with next() (Lua 5.1 leaves that insertion undefined),
    -- and no row escapes that walk's charge. A true return is still not
    -- readiness: callers that must persist check StateWriteStatus or
    -- IsDurableStateRowV1. Without a bound coordinator both answers are
    -- unchanged.
    local bound = boundCoordinator
    if type(bound) == "table" and type(bound.State) == "function" then
        local okState, phase = pcall(bound.State, bound)
        if not okState or (phase ~= SS.READY and phase ~= SS.MUTATION_BUILD
            and phase ~= SS.MUTATION_FINAL) then
            transientState = EnsureStateShape(transientState)
            return transientState, false
        end
    end
    local state = db.chars[ownerKey]
    local created = state == nil
    if state == nil then
        -- Known saved format 3-5: the first write creates this character's
        -- row as a copy of its own plain-name row. The original stays.
        local fromKey, from, why = SavedFormat.OwnedNameRow(db, ownerKey)
        if from then
            state = SavedFormat.Copy(from)
            state.savedFormatCarry = {from=fromKey,
                savedFormat=NormalizeVersion(rawget(db, "settingsVersion"))}
        elseif why == "not-admitted" then
            -- Not copied before the bounded row checks ran; never pre-empted
            -- by an empty durable row either.
            transientState = EnsureStateShape(transientState)
            return transientState, false
        end
    end
    state = EnsureStateShape(state)
    db.chars[ownerKey] = state
    return state, true, ownerKey, db, created
end

function StoreAuthorityOwner.UpdateStateV1(mutator)
    if type(mutator) ~= "function" then return nil end
    local state, durable, ownerKey, db = StoreAuthorityOwner.ResolveStateRowV1()
    if not durable then return true, mutator(state) end
    -- Any authorized write invalidates the read snapshot.
    -- MASTER-RC-001. Invalidate on a real CONTENT change, not merely because
    -- the mutation route was taken. Measured: the dominant callers of this
    -- entry write nothing at all -- AutoLockBucket(false) only returns the
    -- existing sub-table, and `x = x or {}` is a no-op once initialized -- yet
    -- unconditional invalidation made every such call churn the read snapshot
    -- and rebuild every identity-based production cache. A read must not force
    -- an invalidation, which is the same rule the snapshot already applies to
    -- Store.State itself.
    local cached = (stateSnapshotOwner == ownerKey and stateSnapshotDb == db
        and stateSnapshotSource == state) and stateSnapshot or nil
    local results = {mutator(state)}
    -- #151: the reserved top-level pool key is compared by its own owner only.
    if cached == nil or not StoreAuthorityOwner.SameSnapshotV1(cached, state) then
        InvalidateStateSnapshot()
    end
    return true, unpack(results)
end

-- Read-only counterpart of UpdateStateV1 for the readers that need the LIVE
-- row rather than the detached snapshot Store.State() returns: the identity
-- sentinel of GameAdapter.AutomationSignature and the live per-slot design
-- protocol of the automation runtime. Same row resolution (and first-use
-- creation, as those readers always had through the mutation entry), no
-- mutator, and so no whole-row comparison: measured at 1.6 ms per read with a
-- 128-record role history through UpdateStateV1. A row created here
-- invalidates the snapshot once, like any other content change.
function StoreAuthorityOwner.ReadStateV1()
    local state, durable, _, _, created = StoreAuthorityOwner.ResolveStateRowV1()
    if durable and created then InvalidateStateSnapshot() end
    return true, state
end

function Store.State()
    local ownerKey = CurrentIdentity()
    local db = NexusDB
    if not ownerKey or not db or HasFutureSettingsOwner(db)
        or type(db.chars) ~= "table" then
        -- The transient row is returned LIVE and identical across calls, on
        -- purpose. It is session scratch that is "deliberately never merged
        -- into the persisted store", so it is not durable authority and the
        -- DURABLE_READ defensive-copy requirement does not reach it. An
        -- existing contract test asserts that identity directly
        -- (tests/run_store_contract_characterization.lua:34-40: repeated
        -- pre-init access must return the same table and must not create
        -- persisted state). Copying here was an over-reach beyond the ruling,
        -- caught by that test, and is not repeated.
        transientState = transientState or FreshState()
        return transientState
    end
    -- MASTER-RC-001, sixth consultation + amendment 10. All THREE violations
    -- this function carried are now repaired, and it is a pure DURABLE_READ:
    --
    --   1. the Store.RegisterCurrentCharacter() call is REMOVED. Store.State is
    --      classified DURABLE_READ and RegisterCurrentCharacter DURABLE_MUTATION
    --      (line ~1888); a read may not call, begin, pump, drain, or silently
    --      enqueue an ordinary mutation while presenting as a plain read.
    --      MASTER-RC-009's accepted exception is narrower -- it permits
    --      recording a non-authorizing rebind request, not causing an
    --      independent business mutation. Ordinary registration is now triggered
    --      by core/MainLifecycle.lua post-readiness (architecture 1198-1206).
    --   2. EnsureStateShape no longer mutates the durable row: it shapes the
    --      detached snapshot instead.
    --   3. the `db.chars[ownerKey] = state` direct durable write is REMOVED
    --      (line 392: "Never mutate a live nested bundle field"; RAW-01's RED
    --      condition for a transaction writing a nested/live authority field).
    --      The row is created and written only by
    --      StoreAuthorityOwnerV1.UpdateStateV1, the counted private entry.
    --
    -- The return is a detached defensive copy, so a caller mutating it cannot
    -- reach durable state. All 32 former write-through call sites were migrated
    -- to UpdateStateV1 under amendment 10 before this flip, so no write is
    -- silently discarded.
    local source = db.chars[ownerKey]
    if source == nil then
        -- Until the first write copies it, a known saved format shows this
        -- character's own plain-name row (read only, detached below).
        local _, from = SavedFormat.OwnedNameRow(db, ownerKey)
        source = from
    end
    if stateSnapshot ~= nil and stateSnapshotOwner == ownerKey
        and stateSnapshotDb == db and stateSnapshotRevision == stateRevision
        and stateSnapshotSource == source then
        return stateSnapshot
    end
    -- #151: the reserved top-level flexiblePlanPoolV1 key is left out of the
    -- snapshot; its owner reads it through PlanPoolReadV1's bounded copy.
    -- Every other key, and that name at any nested level, is copied exactly
    -- as before (DeepCopy itself is unchanged).
    local snapshot = source
    if type(source) == "table" then
        local poolKey = StoreAuthorityOwner.PLAN_POOL_KEY
        snapshot = {}
        for key, value in pairs(source) do
            if key ~= poolKey then snapshot[key] = DeepCopy(value) end
        end
    end
    snapshot = EnsureStateShape(snapshot)
    stateSnapshot, stateSnapshotOwner = snapshot, ownerKey
    stateSnapshotDb, stateSnapshotRevision = db, stateRevision
    stateSnapshotSource = source
    return snapshot
end

-- #151: the private local-pool seam (docs/flexible-plans/
-- LOCAL_PERSISTENCE_CONTRACT.md, "Data owner"). Internals only: the public
-- Store facade inventory is unchanged and no mutation entry is added (the pool
-- owner writes through the counted UpdateStateV1). Its constants and helpers
-- are locals of this do-block, so it adds no file-level local that stays
-- active after the block; while the block is in scope those locals still
-- count toward the compiler's limit of 200 active locals (Lua 5.1 and LuaJIT).
--   PLAN_POOL_KEY        the one reserved character-row key. Store.State and
--                        the UpdateStateV1 snapshot compare skip exactly this
--                        top-level key; the same name nested anywhere else,
--                        and every other key, is copied and compared as before.
--   PlanPoolReadV1()     pure: creates, shapes and invalidates nothing. Raw
--                        owner/root/row lookup plus a bounded detached copy of
--                        the field only; the rest of the row is never walked.
--                        Returns {mode, reason, ownerKey, root, rowPresent,
--                        carried, present, copy, refusal, detail, visited}
--                        (+format, savedFormat for a read-only root).
--   IsDurableStateRowV1  true only for the live canonical row of a writable,
--                        serving root (never the transient fallback).
--   SameSnapshotV1       the UpdateStateV1 change test.
do
    local KEY = "flexiblePlanPoolV1"
    -- Copy bounds: 16 tables two levels deep, 16 root and 257 child entries,
    -- 16 + 15 * 257 = 3,871 visits, keys strings <= 32 bytes or integers,
    -- values numbers, booleans or strings <= 64 bytes. Shape violations are
    -- MALFORMED, size bounds OVERSIZED; both stop at the first offending entry.
    local BOUND = {TABLES=16, DEPTH=2, ROOT=16, CHILD=257, VISITS=3871,
        KEY_BYTES=32, VALUE_BYTES=64}
    local SERVING = {[SS.READY]=true, [SS.MUTATION_BUILD]=true,
        [SS.MUTATION_FINAL]=true}
    local FAILED = {[SS.INVALID]="lifecycle", [SS.FUTURE_SCHEMA]="migration-marker",
        [SS.DISPOSITION_FAILED]="lifecycle", [SS.DISPOSITION_REAUTH]="lifecycle"}
    -- Root token: a Store-private serial per saved-root identity. Weak keys,
    -- so it neither keeps a database alive nor exposes a reference to it.
    local roots = setmetatable({}, {__mode="k"})
    local serial = 0
    StoreAuthorityOwner.PLAN_POOL_KEY = KEY

    local function RootToken(db)
        local token = roots[db]
        if token == nil then
            serial = serial + 1
            token = serial
            roots[db] = token
        end
        return token
    end

    -- nil: no bound coordinator (pre-init). false: its state is unreadable.
    local function Lifecycle()
        local C = boundCoordinator
        if type(C) ~= "table" or type(C.State) ~= "function" then return nil end
        local ok, state = pcall(C.State, C)
        if not ok then return false end
        return state, C
    end

    -- next/rawget only; no metamethod runs. FUTURE is decided from the raw
    -- version before any traversal.
    local function BoundedCopy(value)
        if type(value) ~= "table" then return nil, "MALFORMED", "TYPE", 0 end
        if getmetatable(value) ~= nil then return nil, "MALFORMED", "METATABLE", 0 end
        local version = rawget(value, "version")
        if ExactInteger(version) and version > 1 then return nil, "FUTURE", "VERSION", 0 end
        local work = {tables=0, visited=0, seen={}}
        local function Fail(class, detail)
            work.class, work.detail = class, detail
            return nil
        end
        local function Copy(source, depth)
            work.seen[source] = true
            work.tables = work.tables + 1
            if work.tables > BOUND.TABLES then return Fail("OVERSIZED", "TABLES") end
            local limit = depth == 1 and BOUND.ROOT or BOUND.CHILD
            local out, entries, key, item = {}, 0, nil, nil
            repeat
                key, item = next(source, key)
                if key ~= nil then
                    entries, work.visited = entries + 1, work.visited + 1
                    if entries > limit then return Fail("OVERSIZED", "ENTRIES") end
                    if work.visited > BOUND.VISITS then return Fail("OVERSIZED", "VISITS") end
                    if type(key) == "string" then
                        if #key > BOUND.KEY_BYTES then return Fail("OVERSIZED", "KEY_BYTES") end
                    elseif not ExactInteger(key) then
                        return Fail("MALFORMED", "KEY_TYPE")
                    end
                    local kind = type(item)
                    if kind == "table" then
                        if work.seen[item] then return Fail("MALFORMED", "ALIAS") end
                        if getmetatable(item) ~= nil then return Fail("MALFORMED", "METATABLE") end
                        if depth >= BOUND.DEPTH then return Fail("MALFORMED", "DEPTH") end
                        local child = Copy(item, depth + 1)
                        if child == nil then return nil end
                        out[key] = child
                    elseif kind == "string" then
                        if #item > BOUND.VALUE_BYTES then return Fail("OVERSIZED", "VALUE_BYTES") end
                        out[key] = item
                    elseif kind == "number" or kind == "boolean" then
                        out[key] = item
                    else
                        return Fail("MALFORMED", "VALUE_TYPE")
                    end
                end
            until key == nil
            return out
        end
        local copy = Copy(value, 1)
        if copy == nil then return nil, work.class, work.detail, work.visited end
        return copy, nil, nil, work.visited
    end

    function StoreAuthorityOwner.PlanPoolReadV1()
        local out = {visited=0, present=false, rowPresent=false, carried=false}
        local function Mode(mode, reason)
            out.mode, out.reason = mode, reason
            return out
        end
        local ownerKey = CurrentIdentity()
        if not ownerKey then return Mode("loading", "identity") end
        out.ownerKey = ownerKey
        local db = NexusDB
        if not PlainTable(db) then return Mode("unavailable", "database") end
        out.root = RootToken(db)
        local state, C = Lifecycle()
        if state == false then return Mode("unavailable", "lifecycle") end
        if state == nil then return Mode("loading", "lifecycle") end
        if FAILED[state] then return Mode("unavailable", FAILED[state]) end
        if not SERVING[state] then return Mode("loading", "lifecycle") end
        if C.database ~= db then return Mode("unavailable", "database") end
        local chars = rawget(db, "chars")
        if not PlainTable(chars) then return Mode("unavailable", "container") end
        local row = rawget(chars, ownerKey)
        if row ~= nil and not PlainTable(row) then return Mode("unavailable", "row") end
        out.rowPresent = row ~= nil
        local readOnly = ReadOnlyRoot.Class(db)
        if readOnly then
            out.format, out.savedFormat = readOnly, select(2, SavedFormat.Classify(db))
            Mode("readOnly", "saved-format")
        else
            local status = Store.StateWriteStatus()
            if status.mode ~= "durable" then
                return Mode(status.mode or "unavailable", status.reason)
            end
            Mode("durable", nil)
            -- Known formats 3-5: until the first write copies it, the owned
            -- plain-name row is read (only), exactly as Store.State shows it.
            if row == nil and status.carriedFrom ~= nil then
                local _, from = SavedFormat.OwnedNameRow(db, ownerKey)
                if PlainTable(from) then row, out.carried = from, true end
            end
        end
        local value
        if row ~= nil then value = rawget(row, KEY) end
        out.present = value ~= nil
        if value ~= nil then
            out.copy, out.refusal, out.detail, out.visited = BoundedCopy(value)
        end
        return out
    end

    function StoreAuthorityOwner.IsDurableStateRowV1(row)
        if not PlainTable(row) then return false end
        local ownerKey, db = CurrentIdentity(), NexusDB
        if not ownerKey or not PlainTable(db) or ReadOnlyRoot.Class(db) then return false end
        local state, C = Lifecycle()
        if not state or not SERVING[state] or C.database ~= db then return false end
        local chars = rawget(db, "chars")
        return PlainTable(chars) and rawequal(rawget(chars, ownerKey), row) or false
    end

    -- SameAsSnapshot with exactly the reserved top-level key skipped; nested
    -- levels go through SameAsSnapshot unchanged.
    function StoreAuthorityOwner.SameSnapshotV1(cached, row)
        if cached == row then return true end
        if type(cached) ~= "table" or type(row) ~= "table" then return false end
        local seen = {[cached]={[row]=true}}
        for key, value in pairs(cached) do
            if key ~= KEY and not SameAsSnapshot(value, row[key], seen) then
                return false
            end
        end
        for key in pairs(row) do
            if key ~= KEY and cached[key] == nil then return false end
        end
        return true
    end
end
