-- Nexus: core/MainViewModel.lua
-- Pure progress and immutable HUD display-model projection owner.

Nexus = Nexus or {}
if type(Nexus.MainInternals) ~= "table" then Nexus.MainInternals = {} end

local ViewModel = {}
Nexus.MainInternals.ViewModel = ViewModel

local QUALITY_NAMES = { [0]="Common", [1]="Uncommon", [2]="Rare", [3]="Epic", [4]="Legendary" }
-- Full-UI localization, chat family: the reviewed key of each quality label
-- (QUALITY_NAMES keeps the English, shown when the seam is absent). The
-- seam is looked up at call time. Echo, family and build names are data.
local QUALITY_KEYS = {
    [0]="main.value.quality_common", [1]="main.value.quality_uncommon",
    [2]="main.value.quality_rare", [3]="main.value.quality_epic",
    [4]="main.value.quality_legendary",
}
local function SeamText(key, english)
    local localization = Nexus.Localization
    if type(localization) ~= "table" or type(localization.Text) ~= "function" then return english end
    local text, source = localization.Text(key)
    if source == "unavailable" then return english end
    return text
end
-- A quality's label, or nil for a quality without one.
local function QualityLabel(quality)
    local english = QUALITY_NAMES[quality]
    if english == nil then return nil end
    return SeamText(QUALITY_KEYS[quality], english)
end
local function QualityName(quality)
    return QualityLabel(quality) or ("q" .. quality)
end
-- The label of an Echo the catalog does not name: "spell <id>".
local function UnknownSpell(id)
    local english = "spell " .. tostring(id)
    local localization = Nexus.Localization
    if type(localization) ~= "table" or type(localization.Format) ~= "function" then return english end
    local text, source = localization.Format("main.value.unknown_spell", {id=tostring(id)})
    if source == "unavailable" then return english end
    return text
end

-- Tables created by Copy in this session, for every view model. Observational
-- only (HUD snapshot statistics); it never changes a result.
local copiedTables = 0

local function Copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    copiedTables = copiedTables + 1
    seen[value] = out
    for key, child in pairs(value) do
        out[Copy(key, seen)] = Copy(child, seen)
    end
    return out
end

local function Equal(left, right, leftSeen, rightSeen)
    if left == right then return true end
    if type(left) ~= type(right) or type(left) ~= "table" then return false end
    leftSeen, rightSeen = leftSeen or {}, rightSeen or {}
    local paired = leftSeen[left]
    if paired then return paired == right end
    local reverse = rightSeen[right]
    if reverse then return reverse == left end
    leftSeen[left], rightSeen[right] = right, left
    for key, value in pairs(left) do
        if not Equal(value, right[key], leftSeen, rightSeen) then return false end
    end
    for key in pairs(right) do
        if left[key] == nil then return false end
    end
    return true
end

-- Display only: a character name the caller already read. Only a nonempty
-- string other than the client's Unknown placeholder is kept; anything else
-- is nil (not known). It is never identity, owner or Store authority.
local function DisplayCharacter(value)
    if type(value) ~= "string" or value == "" or value == "Unknown" then
        return nil
    end
    if type(UNKNOWNOBJECT) == "string" and value == UNKNOWNOBJECT then
        return nil
    end
    return value
end

local function ActiveSlotRow(slots)
    if not slots or slots.activeSlot == 0 then return nil end
    local row = slots.bySlot[slots.activeSlot]
    if row and row.verified and row.verifiedFieldPresent and not row.suspectParse then
        return row
    end
    return nil
end

local function LockOnlyFamilies(plan, wishlist)
    local out = {}
    if type(plan) ~= "table" or type(plan.wishedFamilies) ~= "table" then return out end
    local realFamilies = (type(wishlist) == "table" and wishlist.byFamily) or {}
    for family in pairs(plan.wishedFamilies) do
        if not realFamilies[family] then out[family] = true end
    end
    return out
end

function ViewModel.New(options)
    options = options or {}
    local Ratchet = assert(options.ratchet, "MainViewModel requires Ratchet")
    local Model = options.model or Nexus.Model
    local WishlistModel = assert(options.wishlistModel,
        "MainViewModel requires WishlistModel")
    local stats = {builds=0,refreshes=0,rebuilds=0,skipped=0}
    local lastHudInput, lastHudModel = nil, nil
    local M = {}

    function M.Copy(value)
        return Copy(value)
    end

    function M.ActiveSlotRow(slots)
        return ActiveSlotRow(slots)
    end

    function M.WishlistProgress(plan, owned, catalog, lockOnlyFamilies,
        lockedOwned, designTargets, wishlist)
        local stackTotal, stackCount, missing, toLock = 0, 0, {}, {}
        if type(plan) ~= "table" or type(plan.wishedFamilies) ~= "table" then
            return 0, 0, missing, toLock
        end
        lockOnlyFamilies = lockOnlyFamilies or {}
        local targets = type(plan.targets) == "table" and plan.targets or {}
        local byFamily = (type(owned) == "table" and owned.byFamily) or {}
        local bySpell = (type(owned) == "table" and owned.bySpell) or {}
        local trustedLocked = WishlistModel.LockedProjection(lockedOwned, catalog)
            or {synced=false,bySpell={},byFamily={}}
        local lockedByFamily = trustedLocked.byFamily
        local lockedBySpell = trustedLocked.bySpell

        local seenToLock = {}
        local targetEntries = type(designTargets) == "table"
            and WishlistModel.TargetMapEntries(designTargets, catalog) or nil
        if targetEntries then
            local rows = catalog and catalog.rows or {}
            for _, target in ipairs(targetEntries) do
                local id, want = target.spellId, target.copies
                local have = trustedLocked.synced
                    and (tonumber(lockedBySpell[id]) or 0) or 0
                if id and want and not seenToLock[id]
                    and have < want then
                    local row = rows[id]
                    local remaining = want - have
                    toLock[#toLock + 1] = tostring((row and row.name)
                        or UnknownSpell(id))
                        .. (remaining > 1 and (" ×" .. remaining) or "")
                    seenToLock[id] = true
                end
            end
        end

        local explicitRoles, hasOrBetter = false, false
        local entries = type(wishlist) == "table" and wishlist.entries or nil
        for _, entry in ipairs(type(entries) == "table" and entries or {}) do
            if type(entry) == "table" then
                if type(entry.locked) == "boolean"
                    or entry.sourceRole == "ordinary"
                    or entry.sourceRole == "locked" then
                    explicitRoles = true
                end
                if entry.orBetter == true and entry.locked ~= true then
                    hasOrBetter = true
                end
                if explicitRoles and hasOrBetter then break end
            end
        end
        if (explicitRoles or hasOrBetter) and Model
            and type(Model.WishlistEntryProgress) == "function" then
            local exact = Model.WishlistEntryProgress(entries, owned, trustedLocked, catalog, targetEntries)
            local missingBySpell, lockMissingBySpell = {}, {}
            for _, row in ipairs(exact.rows) do
                if row.primary and row.locked then
                    if row.remaining > 0 and row.spellId then
                        lockMissingBySpell[row.spellId] =
                            (lockMissingBySpell[row.spellId] or 0) + row.remaining
                    end
                elseif row.primary then
                    if row.remaining > 0 and row.spellId then
                        missingBySpell[row.spellId] =
                            (missingBySpell[row.spellId] or 0) + row.remaining
                    end
                end
            end
            stackTotal = exact.ordinaryWant
            stackCount = exact.ordinaryHave
            local function ExactLabel(id, remaining)
                local row = catalog and catalog.rows and catalog.rows[id]
                local label = tostring((row and row.name)
                    or UnknownSpell(id))
                local quality = row and tonumber(row.quality)
                if quality ~= nil then
                    label = label .. " (" .. QualityName(quality) .. ")"
                end
                if remaining > 1 then label = label .. " ×" .. remaining end
                return label
            end
            for id, remaining in pairs(missingBySpell) do
                missing[#missing + 1] = ExactLabel(id, remaining)
            end
            for id, remaining in pairs(lockMissingBySpell) do
                if not seenToLock[id] then
                    toLock[#toLock + 1] = ExactLabel(id, remaining)
                    seenToLock[id] = true
                end
            end
            table.sort(missing)
            table.sort(toLock)
            return stackCount, stackTotal, missing, toLock, exact
        end

        for family in pairs(plan.wishedFamilies) do
            local target = targets[family]
            local exact = Ratchet.TargetExact(target)
            local have, want = Ratchet.ExactCoverage(exact, bySpell)
            local lockedHave = Ratchet.ExactCoverage(exact, lockedBySpell)
            if want <= 0 then
                want = (type(target) == "table" and tonumber(target.targetStacks)) or 1
                have = math.min(tonumber(byFamily[family]) or 0, want)
                lockedHave = tonumber(lockedByFamily[family]) or 0
            end
            if lockedHave >= want then
                -- Permanently locked exact coverage leaves the active target.
            elseif lockOnlyFamilies[family] then
                -- Designed locks do not consume the rolled-wishlist stack cap.
            else
                stackTotal = stackTotal + want
                stackCount = stackCount + have
                if have < want then
                    local name = catalog and catalog.familyName
                        and catalog.familyName[family]
                    local remain = want - have
                    local tiers = type(target) == "table" and target.qualityTiers
                    if tiers and #tiers > 1 then
                        local parts = {}
                        for _, tier in ipairs(tiers) do
                            local ownedTier = tier.spellId
                                and (tonumber(bySpell[tier.spellId]) or 0) or 0
                            local tierRemain = math.max(0,
                                (tonumber(tier.n) or 0) - ownedTier)
                            if tierRemain > 0 then
                                parts[#parts + 1] = QualityName(tier.q) .. ":×" .. tierRemain
                            end
                        end
                        local label = tostring(name or family) .. " ×" .. remain
                        if #parts > 0 then label = label .. " (" .. table.concat(parts, " ") .. ")" end
                        missing[#missing + 1] = label
                    else
                        missing[#missing + 1] = tostring(name or family)
                            .. (remain > 1 and (" ×" .. remain) or "")
                    end
                end
            end
        end
        table.sort(missing)
        table.sort(toLock)
        return stackCount, stackTotal, missing, toLock
    end

    function M.LoadoutCoverage(activeRow, plan, catalog)
        if type(activeRow) ~= "table" or type(activeRow.echoes) ~= "table"
            or type(plan) ~= "table" or type(plan.wishedFamilies) ~= "table" then
            return {}, nil, {}
        end
        local targets = type(plan.targets) == "table" and plan.targets or {}
        local bySpell, locked = {}, {}
        for index = 1, #activeRow.echoes do
            local echo = activeRow.echoes[index]
            local family = echo and echo.family
            local id = echo and tonumber(echo.spellId)
            if family and id and plan.wishedFamilies[family] then
                bySpell[id] = (bySpell[id] or 0) + (tonumber(echo.stacks) or 1)
                if echo.locked then
                    local row = catalog and catalog.rows and catalog.rows[id]
                    locked[#locked + 1] = (row and row.name) or UnknownSpell(id)
                end
            end
        end
        local stackTotal, stackCount, missing = 0, 0, {}
        for family in pairs(plan.wishedFamilies) do
            local target = targets[family]
            local exact = Ratchet.TargetExact(target)
            local have, want = Ratchet.ExactCoverage(exact, bySpell)
            if want <= 0 then
                want = (type(target) == "table" and tonumber(target.targetStacks)) or 1
                have = 0
            end
            stackTotal = stackTotal + want
            stackCount = stackCount + have
            if have < want then
                local name = catalog and catalog.familyName
                    and catalog.familyName[family]
                missing[#missing + 1] = name or family
            end
        end
        table.sort(missing)
        table.sort(locked)
        return missing, {stackCount=stackCount,stackTotal=stackTotal}, locked
    end

    function M.TomeEchoes(wishlistEchoes, designTargets, catalog)
        local out, seen = {}, {}
        for _, echo in ipairs(wishlistEchoes or {}) do
            out[#out + 1] = echo
            local id = tonumber(echo and (echo.spellId or echo.id))
            if id then seen[id] = true end
        end
        local targetEntries = type(designTargets) == "table"
            and WishlistModel.TargetMapEntries(designTargets, catalog) or nil
        if targetEntries then
            for _, target in ipairs(targetEntries) do
                local id, copies = target.spellId, target.copies
                if id and copies and not seen[id] then
                    out[#out + 1] = {spellId=id}
                    seen[id] = true
                end
            end
        end
        return out
    end

    function M.BuildProgress(input)
        input = type(input) == "table" and input or {}
        local plan, owned, slots, catalog = input.plan, input.owned,
            input.slots, input.catalog
        local wishlist = input.wishlist
        local lockOnly = LockOnlyFamilies(plan, wishlist)
        local runStacks, total, missing, toLock, exactProgress = M.WishlistProgress(
            plan, owned, catalog, lockOnly, input.lockedOwned,
            input.designTargets, wishlist)
        local activeRow = ActiveSlotRow(slots)
        local loadoutMissing, loadoutStacks, locked = M.LoadoutCoverage(
            activeRow, plan, catalog)

        local shed = {}
        if type(plan) == "table" and type(owned) == "table"
            and type(owned.bySpell) == "table" then
            local wantedExact, lockedExact = Ratchet.WantedExact(plan), {}
            local reserved = type(exactProgress) == "table"
                and type(exactProgress.reservedBySpell) == "table"
                and exactProgress.reservedBySpell or nil
            if type(activeRow) == "table" and type(activeRow.echoes) == "table" then
                for _, echo in ipairs(activeRow.echoes) do
                    if echo.locked and tonumber(echo.spellId) then
                        local id = tonumber(echo.spellId)
                        lockedExact[id] = (lockedExact[id] or 0)
                            + math.max(1, tonumber(echo.stacks or echo.count or echo.stack) or 1)
                    end
                end
            end
            for id, count in pairs(owned.bySpell) do
                local keep = math.max(tonumber(wantedExact[id]) or 0,
                    tonumber(reserved and reserved[id]) or 0,
                    tonumber(lockedExact[id]) or 0)
                local shedCount = math.max(0, (tonumber(count) or 0) - keep)
                if shedCount > 0 then
                    local row = catalog and catalog.rows and catalog.rows[id]
                    local name = row and row.name or UnknownSpell(id)
                    local quality = row and tonumber(row.quality)
                    local qualityLabel = quality ~= nil and QualityLabel(quality) or nil
                    shed[#shed + 1] = tostring(name)
                        .. (qualityLabel and (" (" .. qualityLabel .. ")") or "")
                        .. (shedCount > 1 and (" ×" .. shedCount) or "")
                end
            end
            table.sort(shed)
        end

        local echoes = wishlist and (wishlist.echoes or wishlist.entries) or nil
        return {
            owned=runStacks,total=total,missing=missing,
            lockedOwned=exactProgress and exactProgress.lockedHave or nil,
            lockedTotal=exactProgress and exactProgress.lockedWant or nil,
            wishlistRows=exactProgress and Copy(exactProgress.rows) or nil,
            unknownTomes=Copy(type(input.unknownTomes) == "table"
                and input.unknownTomes or {}),
            loadoutMissing=loadoutMissing,loadoutStacks=loadoutStacks,
            locked=locked,shed=shed,toLock=toLock,
            wishlistName=wishlist and ((wishlist.name ~= "" and wishlist.name)
                or SeamText("main.value.unnamed_wishlist", "(unnamed)")) or nil,
            activeSlot=activeRow and tonumber(activeRow.slot) or 0,
            -- M4 (UX-04): the same verified active row's name, projected for
            -- the shared destination presentation; nothing new is read.
            activeSlotName=activeRow and activeRow.name or nil,
            matchedBuildId=input.matchedBuildId,previewBuildId=input.previewBuildId,
            dpsEchoes=Copy(echoes),
            isCommunityPreview=input.previewBuildId and true or false,
        }
    end

    function M.BuildHudDisplayModel(input)
        input = type(input) == "table" and input or {}
        stats.builds = stats.builds + 1
        if lastHudInput and Equal(input, lastHudInput) then
            stats.skipped = stats.skipped + 1
            return Copy(lastHudModel)
        end
        -- One private snapshot of the complete input. It is never mutated or
        -- handed out. The retained model shares its subtables and only writes
        -- to tables created here; callers receive a separate complete copy.
        local snapshot = Copy(input)
        local out = {}
        for key, value in pairs(type(snapshot.base) == "table" and snapshot.base or {}) do
            out[key] = value
        end
        out.status = snapshot.status
        out.assignment = snapshot.assignment
        -- Set on every rebuild, nil when not known: neither a base field nor
        -- an earlier character stands in for the current one.
        out.character = DisplayCharacter(snapshot.character)
        if out.level == nil then out.level = snapshot.level or 0 end
        local notice = snapshot.updateNotice
        if notice then
            local shown = {}
            for key, value in pairs(notice) do shown[key] = value end
            shown.releaseUrl = snapshot.releaseUrl
            notice = shown
        end
        out.updateNotice = notice
        out.serverStatus = snapshot.useServerStatus and snapshot.serverStatus or nil
        out.bestDps = type(snapshot.bestDps) == "table" and snapshot.bestDps or {
            dummy=nil,lk=nil,info=nil,
        }
        local progress = {}
        if type(out.progress) == "table" then
            for key, value in pairs(out.progress) do progress[key] = value end
        end
        out.progress = progress
        progress.performance = type(snapshot.performance) == "table"
            and snapshot.performance or {dummy={},lk={}}
        lastHudInput = snapshot
        lastHudModel = out
        stats.rebuilds = stats.rebuilds + 1
        return Copy(out)
    end

    function M.NoteRefresh()
        stats.refreshes = stats.refreshes + 1
    end

    function M.Stats()
        local out = Copy(stats)
        out.copiedTables = copiedTables
        return out
    end

    return M
end
