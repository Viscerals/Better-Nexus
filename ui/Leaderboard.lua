-- Nexus: ui/Leaderboard.lua
-- Clean, focused DPS leaderboard for Training Dummy, Lich King, and builds
-- that have verified records in both categories.

Nexus = Nexus or {}
local Identity = assert(Nexus.Identity,
    "Nexus Identity must load before Leaderboard")
local CandidateEvidence = assert(Nexus.CandidateEvidence,
    "CandidateEvidence must load before Leaderboard")
local M = {}
Nexus.Leaderboard = M

local frame, listChild, listScroll, detail, searchBox, classBtn, classMenu
local dummyBtn, lkBtn, combinedBtn, syncBtn, statusText, countText
local category = "lk"
local selectedKey = nil
local rowPool, activeRows = {}, {}
local Adapter
local currentRows = {}
local currentRowByKey = nil
local renderRowsWindow, applySelection, setScrollValue
local rowBinding = false
local scrollValue, scrollMax = 0, 0
local dataReady = false
local refreshDirty = true
local deferredDirty = false
local interactivePending = false
local lastDataError = nil
local viewDiagnostic = {
    publishedAt=nil,projectionCurrent=false,
    projectionPending=false,projectionError=false,
}
local virtualStats = {
    created=0, active=0, peakActive=0, results=0,
    dataRefreshes=0, statusRefreshes=0, detailRenders=0,
    dataBinds=0, scrollBinds=0, resizeBinds=0, selectionRefreshes=0,
    dataSkips=0, dataFailures=0, dirtyMarks=0, deferredRefreshes=0,
    themeTreeWalks=0, first=1, last=0, offset=0, maxOffset=0,
}

local ROW_H = 38
-- Rows shown after ranking and filtering the whole board (ViewProjections
-- applies the same limit; this copy serves the no-projection fallback).
local LEADERBOARD_DISPLAY_LIMIT = 100
local LIST_W = 590
local CLASS_COLOR = {
    DEATHKNIGHT={0.77,0.12,0.23}, DRUID={1.00,0.49,0.04}, HUNTER={0.67,0.83,0.45},
    MAGE={0.25,0.78,0.92}, PALADIN={0.96,0.55,0.73}, PRIEST={1,1,1},
    ROGUE={1,0.96,0.41}, SHAMAN={0,0.44,0.87}, WARLOCK={0.53,0.53,0.93}, WARRIOR={0.78,0.61,0.43},
}
local CLASS_LABEL = {
    DEATHKNIGHT="Death Knight", DRUID="Druid", HUNTER="Hunter", MAGE="Mage", PALADIN="Paladin",
    PRIEST="Priest", ROGUE="Rogue", SHAMAN="Shaman", WARLOCK="Warlock", WARRIOR="Warrior",
}
local CLASS_ICON = {
    DEATHKNIGHT="Interface\\Icons\\Spell_DeathKnight_IceboundFortitude",
    DRUID="Interface\\Icons\\Spell_Nature_NaturesBlessing", HUNTER="Interface\\Icons\\Ability_Hunter_BeastCall",
    MAGE="Interface\\Icons\\Spell_Frost_Frostbolt02", PALADIN="Interface\\Icons\\Spell_Holy_HolyBolt",
    PRIEST="Interface\\Icons\\Spell_Holy_PowerInfusion", ROGUE="Interface\\Icons\\Ability_BackStab",
    SHAMAN="Interface\\Icons\\Spell_Nature_Lightning", WARLOCK="Interface\\Icons\\Spell_Shadow_ShadowBolt",
    WARRIOR="Interface\\Icons\\Ability_Warrior_Charge",
}
local NEUTRAL_CLASS_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local CLASS_ORDER = {"ALL","DEATHKNIGHT","DRUID","HUNTER","MAGE","PALADIN","PRIEST","ROGUE","SHAMAN","WARLOCK","WARRIOR"}
local classFilter = "ALL"

-- Full UI localization (issues #143-#148): every word this window shows
-- comes from Nexus.Localization, looked up when it is shown. Player, realm
-- and build names, DPS figures and durations are formatted here and
-- inserted verbatim; colour codes, separators and line breaks stay in code.
-- Class codes, CLASS_LABEL and every raw reason stay the values code reads
-- and compares; only their display is looked up. English is unchanged.
local function T(key) return (Nexus.Localization.Text(key)) end
-- legacy: the exact English shown before, used only when a value is too
-- long for the template, so the English output never changes.
local function TF(key, args, legacy)
    local text, source = Nexus.Localization.Format(key, args)
    if source == "unavailable" and legacy ~= nil then return legacy end
    return text
end
local CLASS_TEXT_KEY = {
    DEATHKNIGHT="leaderboard.label.class_death_knight", DRUID="leaderboard.label.class_druid",
    HUNTER="leaderboard.label.class_hunter", MAGE="leaderboard.label.class_mage",
    PALADIN="leaderboard.label.class_paladin", PRIEST="leaderboard.label.class_priest",
    ROGUE="leaderboard.label.class_rogue", SHAMAN="leaderboard.label.class_shaman",
    WARLOCK="leaderboard.label.class_warlock", WARRIOR="leaderboard.label.class_warrior",
}
-- The shown name of a class code (nil for an unknown code).
local function ClassText(class)
    local key = CLASS_TEXT_KEY[class]
    return key and T(key) or nil
end
-- The category's name inside a sentence or a record line.
local function CategoryText(cat)
    return T(cat == "lk" and "leaderboard.value.category_lk"
        or "leaderboard.value.category_dummy")
end
-- Copy and Open refusal reasons produced in this file. The raw reason is
-- the value code keeps and compares; a listed one is shown through its key.
-- A reason from another owner (CandidateEvidence, Sync) is shown as it is.
local REASON_KEYS = {
    ["record is unavailable"]="leaderboard.reason.record_unavailable",
    ["current build authority is unavailable"]="leaderboard.reason.build_authority_unavailable",
    ["exact current build identity is unavailable"]="leaderboard.reason.current_identity_unavailable",
    ["current build identity changed"]="leaderboard.reason.current_identity_changed",
    ["record unavailable"]="leaderboard.reason.record_missing",
    ["record categories disagree"]="leaderboard.reason.categories_disagree",
    ["locked Echo evidence is unavailable"]="leaderboard.reason.locked_evidence_unavailable",
    ["The rolled Echo list is still arriving"]="leaderboard.reason.echo_list_arriving",
    ["The DPS record is missing its Echo-list identity"]="leaderboard.reason.record_missing_list_identity",
    ["The DPS record no longer matches its recorded Echo list"]="leaderboard.reason.record_list_mismatch",
    ["record categories disagree on resolved build identity"]="leaderboard.reason.categories_disagree_resolved",
    ["record and catalog identities do not match"]="leaderboard.reason.record_catalog_mismatch",
    ["record and catalog build IDs do not match"]="leaderboard.reason.record_catalog_id_mismatch",
    ["record evidence is unavailable"]="leaderboard.reason.record_evidence_unavailable",
    ["record evidence changed"]="leaderboard.reason.record_evidence_changed",
    ["exact build identity is unavailable"]="leaderboard.reason.exact_identity_unavailable",
    ["exact build identity revision is unavailable"]="leaderboard.reason.exact_revision_unavailable",
    ["exact build identity changed; refresh the record"]="leaderboard.reason.exact_identity_changed",
    ["record validation failed"]="leaderboard.reason.validation_failed",
    ["Community Builds is unavailable"]="leaderboard.reason.community_builds_unavailable",
}
local function ReasonText(raw)
    local key = type(raw) == "string" and REASON_KEYS[raw]
    if key then return T(key) end
    -- Full-UI remainder (v3): the Library's shared display words for the raw
    -- reasons of CandidateEvidence and Sync (shown, never compared).
    local internals = Nexus.CommunityInternals
    local shown = internals and type(internals.ShownReason) == "function"
        and type(raw) == "string" and internals.ShownReason(raw) or nil
    if type(shown) == "string" then return shown end
    return tostring(raw)
end
-- "Copy unavailable: <reason>" / "Open unavailable: <reason>".
local function UnavailableText(which, raw)
    local reason = ReasonText(raw)
    if which == "copy" then
        return TF("leaderboard.status.copy_unavailable", {reason=reason},
            "Copy unavailable: " .. reason)
    end
    return TF("leaderboard.status.open_unavailable", {reason=reason},
        "Open unavailable: " .. reason)
end

-- Shown in a detail view when the record's owner is not established (the
-- name itself carries no provenance text). A statement about identity only:
-- it says nothing about the record's Echoes, locked targets or DPS.
local function OwnerNotEstablished()
    return "|cff999999" .. T("leaderboard.status.owner_not_established") .. "|r"
end

local function DisplayRemoteText(value, maxBytes, allowEmpty, allowLineBreaks)
    if type(Identity.DisplaySafeText) ~= "function" then return nil end
    return Identity.DisplaySafeText(
        value, maxBytes, allowEmpty, allowLineBreaks)
end

-- The main name of a row is the character name only, as the record writes
-- it. Realm and owner stay in the row's identity fields and in its tooltip;
-- nothing here selects, matches or pairs a record.
local function RowName(row, build)
    row = type(row) == "table" and row or {}
    if type(row.displayName) == "string" and row.displayName ~= "" then
        return row.displayName
    end
    local raw = row.player
    if raw == nil and type(build) == "table" then raw = build.author end
    local text = raw ~= nil and tostring(raw) or "?"
    return DisplayRemoteText(Identity.DisplayPlayer(text) or text,
        1024, false) or T("leaderboard.value.unknown_player")
end

-- Tooltip lines that tell same-name characters apart. A realm is shown as
-- verified only for an established owner; any other realm is only stated.
local function IdentityLines(row)
    row = type(row) == "table" and row or {}
    local owner = Identity.VerifiedOwnerKey(row)
    local realm = owner and owner:match("@(.+)$")
    if realm then
        return {TF("leaderboard.tooltip.realm", {realm=DisplayRemoteText(realm, 96, false)
                or T("leaderboard.value.realm_unknown")}),
            T("leaderboard.tooltip.owner_verified")}
    end
    local stated = type(row.realm) == "string" and row.realm ~= ""
        and DisplayRemoteText(row.realm, 96, false) or nil
    return {stated and TF("leaderboard.tooltip.realm_stated", {realm=stated})
            or T("leaderboard.tooltip.realm_not_stated"),
        T("leaderboard.tooltip.owner_not_established")}
end

-- Category, class, search, and explicit Show requests are user work. They
-- must remain responsive while background Sync coalesces revision-driven
-- refreshes. The flag also lets OnUpdate recreate a projection job if a Sync
-- revision invalidates it between bounded pumps.
local function RefreshInteractive()
    interactivePending = true
    return M.RefreshData()
end

local function DiagnosticClockNow()
    if type(GetTime) ~= "function" then return nil end
    local ok, value = pcall(GetTime)
    value = ok and tonumber(value) or nil
    if not value or value ~= value or value >= math.huge
        or value <= -math.huge then return nil end
    return value
end

local function DiagnosticPublicationAge(publishedAt)
    local now = DiagnosticClockNow()
    if not now or not publishedAt then return -1 end
    local age = math.max(0, math.min(2147483647, now - publishedAt))
    return math.floor(age * 10 + 0.5) / 10
end

local function SetBackdrop(f, alpha, border)
    pcall(function()
        f:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
            tile=true,tileSize=16,edgeSize=10,insets={left=3,right=3,top=3,bottom=3}})
        f:SetBackdropColor(0.025,0.025,0.04,alpha or 0.94)
        local b = border or 0.22
        f:SetBackdropBorderColor(b,b,b+0.05,0.9)
    end)
end

local function SpellIcon(id)
    local ok, _, _, icon = pcall(GetSpellInfo, tonumber(id))
    return ok and icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function DpsText(v)
    v = tonumber(v) or 0
    if v >= 1000000 then return string.format("%.2fM", v / 1000000) end
    if v >= 1000 then return string.format("%.1fk", v / 1000) end
    return tostring(math.floor(v))
end

-- M4 (UX-14): the list is what this client knows, not a complete ranking.
local function LeaderboardScope()
    local userText = Nexus.UserText
    return userText and userText.LEADERBOARD_SCOPE or "Best known exact loadout per character"
end

local function DurationText(v)
    v = tonumber(v) or 0
    if v <= 0 then return "—" end
    return string.format("%d:%02d", math.floor(v / 60), math.floor(v % 60))
end

-- The projection indexes its published rows (rowByKey) with this encoding.
-- The selection key must use the same one, or no publication finds the
-- selected row.
local TypedIdentity = Identity.TypedIdentity

local function EvidenceIdentityKey(row)
    if type(row) ~= "table" then return "invalid" end
    local ownerKey = Identity.VerifiedOwnerKey(row)
    if ownerKey then return ownerKey end
    local player = type(row.player) == "string" and row.player:lower() or ""
    local realm = type(row.realm) == "string" and row.realm:lower() or ""
    local owner = type(row.ownerKey) == "string"
        and row.ownerKey:lower() or ""
    local claimed = type(row.claimedOwnerKey) == "string"
        and row.claimedOwnerKey:lower() or ""
    local relay = type(row.relaySender) == "string"
        and row.relaySender:lower() or ""
    if realm == "" and owner == "" and claimed == "" and relay == "" then
        return Identity.PlayerKey(row.player) or "invalid"
    end
    return "evidence:" .. TypedIdentity(player)
        .. ":" .. TypedIdentity(realm)
        .. ":" .. TypedIdentity(owner)
        .. ":" .. TypedIdentity(claimed)
        .. ":" .. TypedIdentity(relay)
end

-- Issue #21: a row's key is kept with its table. A published row is a table
-- of its publication and is never changed in place here; the projection
-- indexes the same tables by this key once (rowByKey), so the key stands for
-- as long as the table does. Asked anew, every answer established the row's
-- owner again (name, realm and owner key, validated code point by code
-- point): twice for each visible row on every bind, so on every wheel notch,
-- and twice more for each on a selection. A publication's keys go with its
-- rows (weak keys).
local recordKeys = setmetatable({}, {__mode = "k"})

local function RecordKey(row)
    if type(row) ~= "table" then return "" end
    local key = recordKeys[row]
    if not key then
        local identity = row.fingerprint or row.buildId
        key = EvidenceIdentityKey(row) .. "|" .. TypedIdentity(identity)
        recordKeys[row] = key
    end
    return key
end

local function ExactRecordKey(row)
    if type(row) ~= "table" or type(row.fingerprint) ~= "string"
        or row.fingerprint == "" then return nil end
    local player = Identity.PlayerKey(row.player)
    if not player then return nil end
    return player .. "|string:" .. row.fingerprint
end

local function CombinedRecordKey(row)
    if type(row) ~= "table" or type(row.fingerprint) ~= "string"
        or row.fingerprint == "" then return nil end
    local ownerKey = Identity.VerifiedOwnerKey(row)
    if not ownerKey then return nil end
    return ownerKey .. "|string:" .. row.fingerprint
end

local function DeepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for key, child in pairs(value) do
        out[DeepCopy(key, seen)] = DeepCopy(child, seen)
    end
    return out
end

local function CommonTypedIdentity(left, right)
    return left ~= nil and right ~= nil and type(left) == type(right)
        and tostring(left) == tostring(right) and left or nil
end

local function EvidenceRecord(row)
    row=type(row)=="table" and row or {}
    return {
        player=row.player,fingerprint=row.fingerprint,
        buildId=row.buildId,resolvedBuildId=row.resolvedBuildId,
        ownerKey=row.ownerKey,ownerVerified=row.ownerVerified==true,
        claimedOwnerKey=row.claimedOwnerKey,relaySender=row.relaySender,
        buildIdentityMismatch=row.buildIdentityMismatch,
        recordIdentityMismatch=row.recordIdentityMismatch,
        resolvedIdentityMismatch=row.resolvedIdentityMismatch,
    }
end

local function Board(cat)
    local D = Nexus.DpsCapture
    if not (D and D.GetDpsBoard) then return {} end
    local ok, rows = pcall(D.GetDpsBoard, cat)
    return ok and type(rows) == "table" and rows or {}
end

local CurrentCopyBuild

local function CombinedRows()
    local dummy, lk = Board("dummy"), Board("lk")
    local out = {}
    for _, pair in ipairs(CandidateEvidence.RealDpsPairs(dummy, lk)) do
        local drow, lrow, avg = pair.dummy, pair.lk, pair.average
            local ordinary = lrow.echoes or drow.echoes
            local locked = CandidateEvidence.ResolveLocked({
                ordinaryEchoes=ordinary,
                allowOrdinaryOverflow=true,
                buildId=CommonTypedIdentity(drow.resolvedBuildId,
                    lrow.resolvedBuildId)
                    or CommonTypedIdentity(drow.buildId,lrow.buildId),
                fingerprint=lrow.fingerprint or drow.fingerprint,
                dummyRecord=drow,lkRecord=lrow,
            })
            local ownerKey = Identity.VerifiedOwnerKey(lrow)
            out[#out+1] = {
                player=lrow.player,displayPlayer=lrow.displayPlayer,
                displayName=lrow.displayName,
                publicIdentityKey=lrow.publicIdentityKey,
                publicIdentityVerified=lrow.publicIdentityVerified,
                dps=pair.bestDps,bestDps=pair.bestDps,average=avg,
                dummyDps=drow.dps,lkDps=lrow.dps,
                dummyDuration=drow.duration, lkDuration=lrow.duration,
                level=math.max(tonumber(drow.level) or 0, tonumber(lrow.level) or 0),
                ts=math.min(tonumber(drow.ts) or 0, tonumber(lrow.ts) or 0),
                category="combined", fingerprint=lrow.fingerprint or drow.fingerprint,
                ownerKey=ownerKey,ownerVerified=true,
                dummyEvidence=EvidenceRecord(drow),
                lkEvidence=EvidenceRecord(lrow),
                echoes=ordinary,
                lockedEchoes=locked.status=="ok" and locked.lockedEchoes or nil,
                lockedEvidenceStatus=locked.status,
                lockedEvidenceReason=locked.reason,
                lockedEvidenceSource=locked.source,
                lockedFingerprint=locked.fingerprint,
                buildId=lrow.buildId or drow.buildId,
                build=select(1,CurrentCopyBuild({
                    resolvedBuildId=CommonTypedIdentity(
                        drow.resolvedBuildId,lrow.resolvedBuildId),
                    buildId=CommonTypedIdentity(drow.buildId,lrow.buildId),
                    fingerprint=CommonTypedIdentity(
                        drow.fingerprint,lrow.fingerprint),
                })) or lrow.build or drow.build,
                protocolVersion=lrow.protocolVersion or drow.protocolVersion,
                resolvedBuildId=lrow.resolvedBuildId==drow.resolvedBuildId
                    and lrow.resolvedBuildId or nil,
                resolvedFingerprintEpoch=
                    lrow.resolvedFingerprintEpoch==drow.resolvedFingerprintEpoch
                    and lrow.resolvedFingerprintEpoch or nil,
                resolvedFingerprintRevision=
                    lrow.resolvedFingerprintRevision==drow.resolvedFingerprintRevision
                    and lrow.resolvedFingerprintRevision or nil,
                resolvedIdentityMismatch=lrow.resolvedBuildId~=drow.resolvedBuildId
                    and (lrow.resolvedBuildId~=nil or drow.resolvedBuildId~=nil)
                    or lrow.resolvedFingerprintEpoch~=drow.resolvedFingerprintEpoch
                    or lrow.resolvedFingerprintRevision~=
                        drow.resolvedFingerprintRevision or nil,
                buildIdentityMismatch=lrow.buildIdentityMismatch
                    or drow.buildIdentityMismatch or nil,
                recordIdentityMismatch=lrow.recordIdentityMismatch
                    or drow.recordIdentityMismatch or nil,
                lockedEvidenceMismatch=locked.status=="conflict" or nil,
            }
    end
    table.sort(out,function(a,b)
        if a.dps ~= b.dps then return a.dps > b.dps end
        local leftPlayer, rightPlayer = tostring(a.player):lower(),
            tostring(b.player):lower()
        if leftPlayer ~= rightPlayer then return leftPlayer < rightPlayer end
        return tostring(a.publicIdentityKey or "")
            < tostring(b.publicIdentityKey or "")
    end)
    return out
end

local function ProjectionFilters()
    return {
        search=searchBox and searchBox:GetText() or "",
        classFilter=classFilter,
    }
end

local function ProjectionCurrent()
    local projections = Nexus and Nexus.ViewProjections
    return projections and type(projections.LeaderboardCurrent) == "function"
        and projections.LeaderboardCurrent(category, ProjectionFilters())
        or false
end

local function Rows()
    local projections = Nexus and Nexus.ViewProjections
    if projections and type(projections.Leaderboard) == "function" then
        local reader = projections.RequestLeaderboard or projections.Leaderboard
        local rows, summary, err = reader(
            category, ProjectionFilters())
        if type(rows) == "table" then return rows, summary end
        return nil, nil, err or "Leaderboard projection failed"
    end
    local rows = category == "combined" and CombinedRows() or Board(category)
    local query = searchBox and tostring(searchBox:GetText() or ""):lower() or ""
    local out = {}
    for _, row in ipairs(rows) do
        -- The same display limit as ViewProjections: the board is already in
        -- rank order, so the first 100 rows that pass the filters are shown.
        if #out >= LEADERBOARD_DISPLAY_LIMIT then break end
        local build = row.build or {}
        local class = type(row.resolvedClass) == "string"
            and row.resolvedClass:upper() or nil
        local classOk = classFilter == "ALL" or class == classFilter
        local searchOk = query == ""
            or tostring(row.displayPlayer or row.player or ""):lower():find(query,1,true)
            or tostring(build.title or ""):lower():find(query,1,true)
            or tostring(build.author or ""):lower():find(query,1,true)
        if classOk and searchOk then out[#out+1] = row end
    end
    return out
end

local function ReleaseRows()
    for _, r in ipairs(activeRows) do r:Hide(); r:ClearAllPoints(); rowPool[#rowPool+1] = r end
    activeRows = {}
end

local function OrdinaryComplete(row)
    if type(row) ~= "table" then return false end
    if row.ordinaryComplete == false then return false end
    local evidence = Nexus and Nexus.LoadoutEvidence
    if not (evidence and type(evidence.OrdinaryCompleteness) == "function") then
        return false
    end
    local ok, verdict = pcall(evidence.OrdinaryCompleteness, row)
    return ok and type(verdict) == "table" and verdict.complete == true
end

-- Issue #144 passivity: selecting a record only reads it; an incomplete
-- record's build is not requested by the selection.
local function SelectRow(row)
    selectedKey = RecordKey(row)
    if applySelection then applySelection(row) end
end

local function GetRow(parent)
    local r = table.remove(rowPool)
    if r then r:SetParent(parent); r:Show(); return r end
    r = CreateFrame("Button",nil,parent); virtualStats.created=virtualStats.created+1; r:SetHeight(ROW_H); r:EnableMouse(true); SetBackdrop(r,0.80)
    -- Each line box is a full line (17 px) also for a taller replacement face;
    -- the upper and lower lines of a row meet without overlapping.
    r.rank=r:CreateFontString(nil,"OVERLAY","GameFontNormal"); r.rank:SetPoint("LEFT",8,0); r.rank:SetSize(30,17); r.rank:SetJustifyH("CENTER")
    r.icon=r:CreateTexture(nil,"ARTWORK"); r.icon:SetSize(26,26); r.icon:SetPoint("LEFT",44,0)
    r.player=r:CreateFontString(nil,"OVERLAY","GameFontHighlight"); r.player:SetPoint("LEFT",80,8); r.player:SetSize(190,17); r.player:SetJustifyH("LEFT")
    r.build=r:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); r.build:SetPoint("LEFT",80,-9); r.build:SetSize(275,17); r.build:SetJustifyH("LEFT")
    r.extra=r:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); r.extra:SetPoint("RIGHT",-12,-9); r.extra:SetSize(205,17); r.extra:SetJustifyH("RIGHT")
    r.dps=r:CreateFontString(nil,"OVERLAY","GameFontNormal"); r.dps:SetPoint("RIGHT",-12,8); r.dps:SetSize(150,17); r.dps:SetJustifyH("RIGHT")
    r.sel=r:CreateTexture(nil,"BACKGROUND"); r.sel:SetAllPoints(r); r.sel:SetTexture(0.15,0.55,0.9,0.16); r.sel:Hide()
    r:SetScript("OnEnter",function(self)
        pcall(function() self:SetBackdropColor(0.08,0.09,0.14,0.96) end)
        if GameTooltip and self.data then
            local row = self.data
            pcall(function()
                GameTooltip:SetOwner(self,"ANCHOR_LEFT")
                GameTooltip:SetText(RowName(row),1,1,1)
                for _, line in ipairs(IdentityLines(row)) do
                    GameTooltip:AddLine(line,0.75,0.75,0.75)
                end
                if self.classUnavailable then
                    GameTooltip:AddLine(T("leaderboard.tooltip.class_not_supplied"),0.75,0.75,0.75)
                end
                GameTooltip:Show()
            end)
            self.tooltipShown = true
        end
    end)
    local function HideOwnTooltip(self)
        if self.tooltipShown and GameTooltip then
            pcall(function()
                if not GameTooltip.IsOwned or GameTooltip:IsOwned(self) then
                    GameTooltip:Hide()
                end
            end)
        end
        self.tooltipShown = nil
    end
    r:SetScript("OnLeave",function(self)
        pcall(function() self:SetBackdropColor(0.025,0.025,0.04,0.80) end)
        HideOwnTooltip(self)
    end)
    -- A pooled row may be hidden and rebound under the pointer.
    r:SetScript("OnHide",HideOwnTooltip)
    r:SetScript("OnClick",function(self) SelectRow(self.data) end)
    if Nexus.Theme and Nexus.Theme.StyleVirtualRow then Nexus.Theme.StyleVirtualRow(r) end
    -- A Russian session's face (LayoutMetrics.ApplySessionFace: nothing in any other language).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(r) end
    return r
end

local function ScalarPart(value)
    local text = tostring(value == nil and "" or value)
    return type(value) .. ":" .. tostring(#text) .. ":" .. text
end

local function ResolveRowLocked(row)
    if type(row) ~= "table" then
        return {status="unavailable",reason="record is unavailable",
            source="none",fingerprint="0",lockedEchoes={}}
    end
    if row.lockedEvidenceStatus then
        return {
            status=row.lockedEvidenceStatus,
            reason=tostring(row.lockedEvidenceReason or ""),
            source=tostring(row.lockedEvidenceSource or "none"),
            fingerprint=tostring(row.lockedFingerprint or "0"),
            lockedEchoes=DeepCopy(row.lockedEchoes or {}),
        }
    end
    local options = {
        ordinaryEchoes=row.echoes,
        ordinaryComplete=OrdinaryComplete(row),
        allowOrdinaryOverflow=true,
        buildId=row.resolvedBuildId or row.buildId,
        fingerprint=row.fingerprint,
        inlineLockedEchoes=row.lockedEchoes,
        inlineLockedFingerprint=row.lockedFingerprint,
    }
    if row.category == "dummy" then options.dummyRecord = row
    elseif row.category == "lk" then options.lkRecord = row end
    return CandidateEvidence.ResolveLocked(options)
end

CurrentCopyBuild = function(row)
    local catalog = Nexus and Nexus.BuildCatalog
    if type(row) ~= "table" or not (catalog
        and type(catalog.Get) == "function") then
        return nil,"current build authority is unavailable"
    end
    local buildId = row.resolvedBuildId or row.buildId
    if buildId == nil then return nil,"exact current build identity is unavailable" end
    local ok, build, provenance = pcall(catalog.Get, buildId)
    if not ok or type(build) ~= "table" then
        return nil,"current build authority is unavailable"
    end
    if build.id == nil or type(build.id) ~= type(buildId)
        or tostring(build.id) ~= tostring(buildId) then
        return nil,"current build identity changed"
    end
    if type(build.fingerprint) ~= "string" or build.fingerprint == ""
        or build.fingerprint ~= row.fingerprint then
        return nil,"current build identity changed"
    end
    local authority, authorityReason = CandidateEvidence.CurrentCopyAuthority(
        build, provenance)
    if not authority then return nil,authorityReason end
    return authority.build,authority.provenance
end

local function ResolveCopyLocked(row, dummy, lk, ordinary)
    local build, provenanceOrReason = CurrentCopyBuild(row)
    if not build then
        return {status="unavailable",reason=provenanceOrReason,source="none",
            fingerprint="0",lockedEchoes={}}
    end
    return CandidateEvidence.ResolveLocked({
        build=build,ordinaryEchoes=ordinary or row.echoes,
        allowOrdinaryOverflow=true,fingerprint=row.fingerprint,
        dummyRecord=dummy,lkRecord=lk,copyAuthorityRequired=true,
        currentProvenance=provenanceOrReason,
    })
end

-- Copy needs the current build's own locked roles (strict authority above).
-- A remote build of a verified owner whose roles were never received offers
-- one deliberate "Request full build" action instead. Known roles, a local
-- build, historical record rows and unverified identities never qualify.
local function RolesRequestTarget(row)
    local build = CurrentCopyBuild(row)
    if type(build) ~= "table" or build.isMine == true
        or build.lockedAuthorityProven == true then return nil end
    if type(build.lockedEchoes) == "table" and #build.lockedEchoes > 0 then
        return nil
    end
    for _, echo in ipairs(type(build.echoes) == "table" and build.echoes or {}) do
        if type(echo) == "table" and echo.locked then return nil end
    end
    return build.id
end

local function RolesRequestText(state, reason, name)
    if state == "pending" then
        return TF("leaderboard.status.roles_requested", {name=name},
            "Requested the full build from " .. name
            .. ". Waiting for the owner's reply...")
    elseif state == "timeout" then
        return T("leaderboard.status.roles_no_reply")
    elseif state == "offline" or state == "refused" then
        -- The Sync owner's reason, in its display words when known.
        local shown = reason and ReasonText(reason)
            or T("leaderboard.value.reason_unavailable")
        return TF("leaderboard.status.request_not_sent", {reason=shown},
            "Request not sent: " .. shown .. ".")
    end
    return T("leaderboard.status.roles_not_received")
end

local function RecordEvidenceParts(parts, label, row)
    row = type(row) == "table" and row or {}
    parts[#parts+1] = ScalarPart(label)
    parts[#parts+1] = ScalarPart(row.player)
    parts[#parts+1] = ScalarPart(row.fingerprint)
    parts[#parts+1] = ScalarPart(row.buildId)
    parts[#parts+1] = ScalarPart(row.resolvedBuildId)
    parts[#parts+1] = ScalarPart(row.ownerKey)
    parts[#parts+1] = ScalarPart(row.ownerVerified)
    parts[#parts+1] = ScalarPart(row.relaySender)
    parts[#parts+1] = ScalarPart(row.buildIdentityMismatch)
    parts[#parts+1] = ScalarPart(row.recordIdentityMismatch)
    parts[#parts+1] = ScalarPart(row.resolvedIdentityMismatch)
end

local function PreparedEvidenceRecord(seed, row)
    if type(row) ~= "table" then return nil end
    local copied = DeepCopy(row)
    copied.ownerVerified = row.ownerVerified == true
    if seed.resolvedBuildId ~= nil
        and CommonTypedIdentity(row.buildId, seed.buildId) ~= nil
        and tostring(row.fingerprint or "")
            == tostring(seed.fingerprint or "") then
        copied.resolvedBuildId = seed.resolvedBuildId
        copied.buildIdentityMismatch = seed.buildIdentityMismatch
        copied.resolvedIdentityMismatch = seed.resolvedIdentityMismatch
    end
    return copied
end

local function CurrentEvidenceRows(seed, selected)
    if selected then
        if seed.category == "combined" then
            return PreparedEvidenceRecord(seed,
                    seed.dummyEvidence or seed),
                PreparedEvidenceRecord(seed,seed.lkEvidence or seed)
        end
        local row = PreparedEvidenceRecord(seed, seed)
        return seed.category == "dummy" and row or nil,
            seed.category == "lk" and row or nil
    end
    local dps = Nexus and Nexus.DpsCapture
    if not (dps and type(dps.GetCharacterBest) == "function") then
        return CurrentEvidenceRows(seed, true)
    end
    local function Read(which)
        local expected = seed
        if seed.category == "combined" then
            if which == "dummy" then
                expected = seed.dummyEvidence or seed
            else
                expected = seed.lkEvidence or seed
            end
        end
        local expectedOwner = Identity.VerifiedOwnerKey(expected)
        if seed.category == "combined" and not expectedOwner then return nil end
        local expectedEvidence
        if not expectedOwner then
            if type(dps.EvidenceIdentityKey) ~= "function" then return nil end
            expectedEvidence = dps.EvidenceIdentityKey(expected)
            if not expectedEvidence then return nil end
        end
        local ok, value = pcall(
            dps.GetCharacterBest, which, seed.player, expectedOwner,
            expectedEvidence)
        return ok and PreparedEvidenceRecord(expected, value) or nil
    end
    if seed.category == "combined" then return Read("dummy"),Read("lk") end
    return seed.category == "dummy" and Read("dummy") or nil,
        seed.category == "lk" and Read("lk") or nil
end

local function CurrentEvidenceScalar(seed, selected)
    local dps = Nexus and Nexus.DpsCapture
    if not selected and not (dps
        and type(dps.GetCharacterBest) == "function") then
        return CurrentEvidenceScalar(seed, true)
    end
    local dummy, lk = CurrentEvidenceRows(seed, selected)
    local primary = seed.category == "dummy" and dummy
        or seed.category == "lk" and lk or (lk or dummy)
    if not primary then return nil,"record unavailable" end
    local fingerprint = primary.fingerprint
    if seed.category == "combined" and (not dummy or not lk
        or tostring(dummy.fingerprint or "") ~= tostring(lk.fingerprint or "")) then
        return nil,"record categories disagree"
    end
    local ordinary = primary.echoes or seed.echoes
    local catalog = Nexus and Nexus.BuildCatalog
    local resolvedId = seed.resolvedBuildId
    local epoch, revision, recordEpoch, recordRevision
    local recoveredAssociation = resolvedId ~= nil
        and CommonTypedIdentity(seed.buildId, resolvedId) == nil
    if recoveredAssociation and catalog
        and type(catalog.ExactFingerprintRevision) == "function" then
        epoch,revision = catalog.ExactFingerprintRevision(fingerprint)
    end
    local targetId = resolvedId or CommonTypedIdentity(
        dummy and dummy.buildId,lk and lk.buildId) or primary.buildId
    if catalog and type(catalog.RecordRevision) == "function"
        and targetId ~= nil then
        recordEpoch,recordRevision = catalog.RecordRevision(targetId)
    end
    local locked = ResolveCopyLocked(seed, dummy, lk, ordinary)
    if locked.status ~= "ok" and locked.status ~= "none" then
        return nil,locked.reason ~= "" and locked.reason
            or "locked Echo evidence is unavailable"
    end
    local parts = {
        ScalarPart(ExactRecordKey(primary)),ScalarPart(seed.category),
        ScalarPart(locked.status),ScalarPart(locked.fingerprint),
        ScalarPart(resolvedId),ScalarPart(epoch),ScalarPart(revision),
        ScalarPart(recordEpoch),ScalarPart(recordRevision),
    }
    RecordEvidenceParts(parts,"dummy",dummy)
    RecordEvidenceParts(parts,"lk",lk)
    if resolvedId ~= nil and catalog and type(catalog.GetSummary)=="function" then
        local summary = catalog.GetSummary(resolvedId)
        if type(summary)=="table" then
            parts[#parts+1]=ScalarPart(summary.id)
            parts[#parts+1]=ScalarPart(summary.fingerprint)
            parts[#parts+1]=ScalarPart(summary.ownerKey)
            parts[#parts+1]=ScalarPart(summary.ownerVerified)
            parts[#parts+1]=ScalarPart(summary.author)
            parts[#parts+1]=ScalarPart(summary.sourceSavedBuildId)
            parts[#parts+1]=ScalarPart(summary.publishedBuildId)
            parts[#parts+1]=ScalarPart(summary.recordBuildId)
        end
    end
    return table.concat(parts,"|")
end

local function CopyEvidence(row)
    if type(row)~="table" then return nil,"record is unavailable" end
    if not OrdinaryComplete(row) then
        return nil,"The rolled Echo list is still arriving"
    end
    local identity=ExactRecordKey(row)
    if not identity then return nil,"The DPS record is missing its Echo-list identity" end
    if row.recordIdentityMismatch then
        return nil,"The DPS record no longer matches its recorded Echo list"
    end
    if row.resolvedIdentityMismatch then
        return nil,"record categories disagree on resolved build identity"
    end
    if row.buildIdentityMismatch and row.resolvedBuildId == nil then
        return nil,"record and catalog identities do not match"
    end
    local build=type(row.build)=="table" and row.build or nil
    if build and type(build.fingerprint)=="string" and build.fingerprint~=""
        and build.fingerprint~=row.fingerprint then
        return nil,"record and catalog identities do not match"
    end
    if build and build.id~=nil and row.buildId~=nil
        and (type(build.id)~=type(row.buildId)
            or tostring(build.id)~=tostring(row.buildId)) then
        return nil,"record and catalog build IDs do not match"
    end
    if type(row.echoes)~="table" or #row.echoes==0 then
        return nil,"The rolled Echo list is still arriving"
    end

    local selectedDummy,selectedLk=CurrentEvidenceRows(row, true)
    local selectedPrimary=row.category=="dummy" and selectedDummy
        or row.category=="lk" and selectedLk or (selectedLk or selectedDummy)
    local locked=ResolveCopyLocked(row,selectedDummy,selectedLk,
        selectedPrimary and selectedPrimary.echoes or row.echoes)
    if locked.status ~= "ok" and locked.status ~= "none" then
        return nil,locked.reason ~= "" and locked.reason
            or "locked Echo evidence is unavailable"
    end
    local selected,selectedReason=CurrentEvidenceScalar(row, true)
    if not selected then
        return nil,selectedReason or "record evidence is unavailable"
    end
    local current,currentReason=CurrentEvidenceScalar(row, false)
    if not current then
        return nil,currentReason or "record evidence is unavailable"
    end
    if current ~= selected then return nil,"record evidence changed" end
    -- A real build title is data. Only a generated default is said in the
    -- active language, once, when this new copy is made: the editor then
    -- holds that name like any other (the player may edit it).
    local title=build and build.title
        or (row.player and TF("leaderboard.value.generated_player_loadout", {player=tostring(row.player)},
            tostring(row.player).."'s Loadout"))
        or T("leaderboard.value.generated_build")
    return CandidateEvidence.Build({
        title=title,
        ordinaryEchoes=row.echoes,
        lockedEchoes=locked.lockedEchoes,
        sourceIdentity=identity,
        selectedEvidence=selected,
        currentEvidence=function() return CurrentEvidenceScalar(row, false) end,
    })
end

local function ResolveOpenBuildId(row)
    if type(row) ~= "table" or row.resolvedIdentityMismatch then
        return nil,"exact build identity is unavailable"
    end
    if not OrdinaryComplete(row) then
        return nil,"The rolled Echo list is still arriving"
    end
    if row.resolvedBuildId ~= nil then
        local catalog=Nexus and Nexus.BuildCatalog
        if not (catalog and type(catalog.ExactFingerprintRevision)=="function"
            and row.resolvedFingerprintEpoch~=nil
            and row.resolvedFingerprintRevision~=nil) then
            return nil,"exact build identity revision is unavailable"
        end
        local epoch,revision=catalog.ExactFingerprintRevision(row.fingerprint)
        if epoch~=row.resolvedFingerprintEpoch
            or revision~=row.resolvedFingerprintRevision then
            return nil,"exact build identity changed; refresh the record"
        end
        return row.resolvedBuildId
    end
    local protocolVersion = tonumber(row.protocolVersion)
    local recovered = protocolVersion and protocolVersion == math.floor(protocolVersion)
        and protocolVersion > 0 and protocolVersion < 7
    if not recovered and not row.buildIdentityMismatch and row.buildId ~= nil then
        return row.buildId
    end
    return nil,"exact build identity is unavailable"
end

local RenderDetail

-- Detail geometry: a fixed heading, the status text and actions fixed at the
-- bottom, and between them a scrolled body exactly as tall as its measured
-- content. The status wraps in full; only past its cap (a share of the panel)
-- is it shortened, and then its tooltip carries the complete text.
local function LayoutDetail()
    local metrics = Nexus.LayoutMetrics
    if not (detail and detail.body and metrics) then return end
    local width = math.floor(tonumber(detail:GetWidth()) or 335)
    local height = math.floor(tonumber(detail:GetHeight()) or 520)
    local inner = width - 30
    local actionTop = 14 + math.max(detail.copy:GetHeight(), detail.open:GetHeight())
    local footer = actionTop + 6
    if detail.more:IsShown() then
        local moreH, capped = metrics.WrapHeight(detail.more, inner, 14,
            math.floor(height * 0.35))
        detail.more:ClearAllPoints()
        detail.more:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 14, actionTop + 6)
        detail.moreHit.capped = capped
        footer = actionTop + 6 + moreH + 6
    end
    -- The name line holds a full line also of a wider, taller face.
    local _, safeLine = metrics.ConservativeText(1)
    detail.owner:SetHeight(math.max(16, safeLine))
    local headerBottom = 39 + detail.owner:GetHeight() + 6
    local scroll, body = detail.bodyScroll, detail.body
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", detail, "TOPLEFT", 14, -headerBottom)
    scroll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -34, footer)
    local bodyW = width - 48
    body:SetWidth(bodyW)
    local y = 0
    local function Place(region, h, gap)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -y)
        y = y + h + (gap or 0)
    end
    Place(detail.record, metrics.WrapHeight(detail.record, bodyW, 42), 5)
    Place(detail.desc, metrics.WrapHeight(detail.desc, bodyW, 48), 9)
    if detail.lockedTitle:IsShown() then
        Place(detail.lockedTitle, metrics.WrapHeight(detail.lockedTitle, bodyW, 12), 2)
        for i, b in ipairs(detail.lockedIcons) do
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", body, "TOPLEFT", (i-1)*37, -y)
        end
        y = y + 32 + 16
    end
    Place(detail.echoTitle, metrics.WrapHeight(detail.echoTitle, bodyW, 12), 5)
    local columns = math.max(1, math.floor((bodyW + 7) / 29))
    local shown = 0
    for _, b in ipairs(detail.icons) do
        if b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", body, "TOPLEFT", (shown % columns) * 29,
                -(y + math.floor(shown / columns) * 26))
            shown = shown + 1
        end
    end
    y = y + math.ceil(shown / columns) * 26
    body:SetHeight(math.max(1, y))
    local range = math.max(0, y - math.max(0, height - headerBottom - footer))
    if (tonumber(scroll:GetVerticalScroll()) or 0) > range then
        scroll:SetVerticalScroll(range)
    end
end

local function SetDetailStatus(text)
    detail.more:SetText(text)
    LayoutDetail()
end

-- Button and text for the roles request state. Reads only; never sends.
local function ApplyRolesState()
    if not (detail and detail.rolesBuildId) then return end
    local state = detail.rolesState
    local text = RolesRequestText(state, detail.rolesReason,
        RowName(detail.row, detail.row and detail.row.build))
    if detail.openReason then
        text = text .. " " .. UnavailableText("open", detail.openReason)
    end
    SetDetailStatus(text)
    if state == "pending" then
        detail.copy:SetText(T("leaderboard.button.requesting"))
        detail.copy:Disable()
    else
        detail.copy:SetText(T("leaderboard.button.request_full_build"))
        detail.copy:Enable()
    end
    -- Attach the poll only while a request is pending; clear it otherwise.
    if type(detail._NexusResumeDetailUpdate) == "function" then
        detail._NexusResumeDetailUpdate()
    end
end

local function EnsureDetail(parent)
    if detail then return end
    -- The window has a fixed size, so the detail's height is stated, not
    -- derived from a second anchor.
    detail=CreateFrame("Frame",nil,parent); detail:SetSize(335,math.max(300,(tonumber(parent:GetHeight()) or 640)-120)); detail:SetPoint("TOPRIGHT",-18,-102); SetBackdrop(detail,0.90)
    detail.title=detail:CreateFontString(nil,"OVERLAY","GameFontNormalLarge"); detail.title:SetPoint("TOPLEFT",14,-14); detail.title:SetSize(305,22); detail.title:SetJustifyH("LEFT")
    detail.owner=detail:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); detail.owner:SetPoint("TOPLEFT",14,-39); detail.owner:SetSize(305,16); detail.owner:SetJustifyH("LEFT")
    -- One line each; a shortened title or name is read in full here.
    detail.headerHit=CreateFrame("Frame",nil,detail); detail.headerHit:SetPoint("TOPLEFT",detail.title,"TOPLEFT"); detail.headerHit:SetPoint("BOTTOMRIGHT",detail.owner,"BOTTOMRIGHT"); detail.headerHit:EnableMouse(true)
    detail.headerHit:SetScript("OnEnter",function(self)
        local metrics=Nexus.LayoutMetrics
        if not (metrics and (metrics.Shortened(detail.title) or metrics.Shortened(detail.owner))) then return end
        GameTooltip:SetOwner(self,"ANCHOR_BOTTOMLEFT"); GameTooltip:AddLine(tostring(detail.title:GetText() or ""),1,0.82,0,true); GameTooltip:AddLine(tostring(detail.owner:GetText() or ""),0.8,0.8,0.8,true); GameTooltip:Show()
    end)
    detail.headerHit:SetScript("OnLeave",function() GameTooltip:Hide() end)
    detail.bodyScroll=CreateFrame("ScrollFrame","NexusLeaderboardDetailScroll",detail,"UIPanelScrollFrameTemplate"); detail.bodyScroll.scrollBarHideable=1
    local body=CreateFrame("Frame",nil,detail.bodyScroll); body:SetSize(287,1); detail.bodyScroll:SetScrollChild(body); detail.body=body
    detail.record=body:CreateFontString(nil,"OVERLAY","GameFontNormal"); detail.record:SetSize(305,42); detail.record:SetJustifyH("LEFT"); detail.record:SetJustifyV("TOP")
    detail.desc=body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); detail.desc:SetSize(305,48); detail.desc:SetJustifyH("LEFT"); detail.desc:SetJustifyV("TOP")
    detail.lockedTitle=body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); detail.lockedTitle:SetText(T("leaderboard.heading.locked_echoes"))
    detail.lockedIcons={}
    for i=1,6 do
        local b=CreateFrame("Button",nil,body); b:SetSize(32,32); b.icon=b:CreateTexture(nil,"OVERLAY"); b.icon:SetAllPoints(b)
        b:SetScript("OnEnter",function(self) if self.tip then GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetHyperlink("spell:"..tostring(self.tip)); GameTooltip:Show() end end)
        b:SetScript("OnLeave",function() GameTooltip:Hide() end); b:Hide(); detail.lockedIcons[i]=b
    end
    detail.echoTitle=body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); detail.echoTitle:SetText(T("leaderboard.heading.exact_loadout"))
    detail.icons={}
    for i=1,80 do
        local b=CreateFrame("Button",nil,body); b:SetSize(22,22)
        b.icon=b:CreateTexture(nil,"ARTWORK"); b.icon:SetAllPoints(b); b.count=b:CreateFontString(nil,"OVERLAY","NumberFontNormalSmall"); b.count:SetPoint("BOTTOMRIGHT",1,-1)
        b:SetScript("OnEnter",function(self) if self.tip then GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetHyperlink("spell:"..tostring(self.tip)); GameTooltip:Show() end end)
        b:SetScript("OnLeave",function() GameTooltip:Hide() end); b:Hide(); detail.icons[i]=b
    end
    detail.more=detail:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); detail.more:SetSize(305,18); detail.more:SetJustifyH("LEFT"); detail.more:SetJustifyV("TOP")
    detail.moreHit=CreateFrame("Frame",nil,detail); detail.moreHit:SetAllPoints(detail.more); detail.moreHit:EnableMouse(true)
    detail.moreHit:SetScript("OnEnter",function(self)
        if not (self.capped and detail.more:IsShown()) then return end
        GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:AddLine(tostring(detail.more:GetText() or ""),1,1,1,true); GameTooltip:Show()
    end)
    detail.moreHit:SetScript("OnLeave",function() GameTooltip:Hide() end)
    detail.copy=CreateFrame("Button",nil,detail,"UIPanelButtonTemplate"); detail.copy:SetSize(138,24); detail.copy:SetPoint("BOTTOMLEFT",14,14); detail.copy:SetText(T("leaderboard.button.copy_into_editor"))
    -- Keep ordinary and permanently locked evidence in separate immutable
    -- pools.  Neither ordering nor a shared spell ID may redefine its role.
    detail.copy:SetScript("OnClick",function()
        -- One deliberate click sends at most one bounded request.
        if detail.rolesBuildId then
            local sync=Nexus.Sync
            if not (sync and sync.RequestLockedRoles) then return end
            local _,state,reason=sync.RequestLockedRoles(detail.rolesBuildId)
            if state=="complete" then RenderDetail(detail.row); return end
            detail.rolesState,detail.rolesReason=state,reason
            ApplyRolesState()
            return
        end
        local candidate=detail.copyCandidate
        if not candidate then return end
        if not (Nexus.WishlistEditor and Nexus.WishlistEditor.OpenForCandidate) then return end
        local validated,reason=CandidateEvidence.Validate(candidate)
        if not validated then
            detail.copyCandidate=nil
            detail.copyReason=tostring(reason or "record validation failed")
            detail.copy:Disable()
            SetDetailStatus(UnavailableText("copy",detail.copyReason))
            return
        end
        local opened=Nexus.WishlistEditor.OpenForCandidate(validated)
        if opened~=false then M.Hide() end
    end)
    detail.open=CreateFrame("Button",nil,detail,"UIPanelButtonTemplate"); detail.open:SetSize(138,24); detail.open:SetPoint("LEFT",detail.copy,"RIGHT",8,0); detail.open:SetText(T("leaderboard.button.open_build"))
    detail.open:SetScript("OnClick",function()
        local id,reason=ResolveOpenBuildId(detail.row)
        if not id or not (Nexus.CommunityBuilds
            and Nexus.CommunityBuilds.ShowBuild) then
            detail.openReason=tostring(reason or "Community Builds is unavailable")
            SetDetailStatus(UnavailableText("open",detail.openReason))
            detail.open:Disable()
            return
        end
        local opened=Nexus.CommunityBuilds.ShowBuild(id)
        if opened~=false then M.Hide() end
    end)
    detail.empty=detail:CreateFontString(nil,"OVERLAY","GameFontHighlight"); detail.empty:SetPoint("CENTER",0,15); detail.empty:SetSize(280,70); detail.empty:SetJustifyH("CENTER")
    -- While a roles request waits, re-read its status once per second (a
    -- read only). An arrived answer re-renders through the strict Copy path.
    -- The script is attached only while pending; parent hide also clears it.
    local function OnDetailUpdate(self,elapsed)
        if not self.rolesBuildId or self.rolesState~="pending" then
            self:SetScript("OnUpdate", nil)
            return
        end
        self.rolesTick=(self.rolesTick or 0)+(tonumber(elapsed) or 0)
        if self.rolesTick<1 then return end
        self.rolesTick=0
        local sync=Nexus.Sync
        if not (sync and sync.LockedRolesRequestStatus) then return end
        local state,reason=sync.LockedRolesRequestStatus(self.rolesBuildId)
        if state=="complete" then RenderDetail(self.row)
        elseif state~="pending" then
            self.rolesState,self.rolesReason=state,reason
            ApplyRolesState()
        end
    end
    detail._NexusOnDetailUpdate = OnDetailUpdate
    detail._NexusResumeDetailUpdate = function()
        if detail.rolesBuildId and detail.rolesState == "pending" then
            detail:SetScript("OnUpdate", OnDetailUpdate)
        else
            detail:SetScript("OnUpdate", nil)
        end
    end
    parent._leaderboardDetail=detail
    -- A Russian session's face (LayoutMetrics.ApplySessionFace: nothing in any other language).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(detail) end
end

RenderDetail = function(row)
    if not detail then return end
    virtualStats.detailRenders = virtualStats.detailRenders + 1
    -- A different record starts at the top of the scrolled body.
    if not row or not detail.row or RecordKey(detail.row)~=RecordKey(row) then detail.bodyScroll:SetVerticalScroll(0) end
    detail.row=row
    detail.copyCandidate=nil
    detail.copyReason=nil
    detail.openBuildId=nil
    detail.openReason=nil
    detail.rolesBuildId,detail.rolesState,detail.rolesReason=nil,nil,nil
    detail.copy:SetText(T("leaderboard.button.copy_into_editor"))
    if not row then
        for _,x in ipairs({detail.title,detail.owner,detail.record,detail.desc,detail.echoTitle,detail.more,detail.copy,detail.open,detail.lockedTitle}) do x:Hide() end
        for _,b in ipairs(detail.lockedIcons) do b:Hide() end; for _,b in ipairs(detail.icons) do b:Hide() end
        detail.bodyScroll:Hide(); detail.moreHit:Hide()
        detail.empty:Show(); return
    end
    detail.empty:Hide(); detail.bodyScroll:Show(); detail.moreHit:Show()
    for _,x in ipairs({detail.title,detail.owner,detail.record,detail.desc,detail.echoTitle,detail.more,detail.copy,detail.open}) do x:Show() end
    local b=row.build or {}; local class=type(row.resolvedClass)=="string" and row.resolvedClass:upper() or nil; local c=CLASS_COLOR[class] or {0.8,0.8,0.8}
    detail.title:SetText(DisplayRemoteText(
        b.title or T("leaderboard.value.recorded_build"),1024,false) or T("leaderboard.value.invalid_title")); detail.title:SetTextColor(c[1],c[2],c[3])
    local ownerName=RowName(row, b)
    detail.owner:SetText(class and TF("leaderboard.label.by_owner",{name=ownerName})
        or TF("leaderboard.label.by_owner_class_missing",{name=ownerName}))
    if row.category=="combined" then
        detail.record:SetText("|cff4dff80"..TF("leaderboard.status.strongest_dps",{dps=DpsText(row.dps)})
            .."|r\n"..TF("leaderboard.status.combined_breakdown",{average=DpsText(row.average),
                dummy=DpsText(row.dummyDps),lk=DpsText(row.lkDps)}))
    else
        -- M4 (UX-14/LP-14): the record's real category and only the facts it
        -- carries (fight duration, level, recorded date); a missing or zero
        -- value is left out instead of reading as "Level 0" or a dash.
        local label=CategoryText(row.category)
        local userText=Nexus.UserText
        local parts=userText and userText.RecordDetailParts and userText.RecordDetailParts({
            duration=row.duration,level=row.level,ts=row.ts}) or nil
        local facts=parts and (#parts>0 and table.concat(parts,"  •  ") or T("leaderboard.status.record_facts_missing"))
            or (DurationText(row.duration).."  •  "..TF("leaderboard.status.level",{level=tostring(tonumber(row.level) or 0)}))
        detail.record:SetText("|cff4dff80"..TF("leaderboard.value.dps",{dps=DpsText(row.dps)}).."|r  •  "..label.."\n"..facts)
    end
    local displayDescription=DisplayRemoteText(
        b.description or "",4000,true,true)
    displayDescription=(displayDescription and displayDescription~="")
        and displayDescription or T("leaderboard.status.no_description")
    -- The row's name carries no provenance text; the detail says it.
    if row.publicIdentityVerified==false then
        displayDescription=OwnerNotEstablished().."\n"..displayDescription
    end
    detail.desc:SetText(displayDescription)
    local lockedResolution=ResolveRowLocked(row)
    local locked=lockedResolution.status=="ok"
        and lockedResolution.lockedEchoes or nil
    if locked and #locked>0 then detail.lockedTitle:Show() else detail.lockedTitle:Hide() end
    -- Six icons fit the strip; a record can hold more locked rows (occupied
    -- records), and the heading counts the ones not drawn.
    local lockedMore=locked and #locked-#detail.lockedIcons or 0
    detail.lockedTitle:SetText(lockedMore>0 and TF("leaderboard.heading.locked_echoes_more",{count=tostring(lockedMore)})
        or T("leaderboard.heading.locked_echoes"))
    for i,btn in ipairs(detail.lockedIcons) do local e=locked and locked[i]; if e then btn.icon:SetTexture(SpellIcon(e.spellId)); btn.tip=e.spellId; btn:Show() else btn.tip=nil; btn:Hide() end end
    local echoes=row.echoes or b.echoes or {}; local shown=math.min(#echoes,#detail.icons); local total=0
    for _,e in ipairs(echoes) do total=total+(tonumber(e.stacks or e.count) or 1) end
    for i,btn in ipairs(detail.icons) do local e=echoes[i]; if i<=shown and e then local id=e.spellId or e.id; btn.icon:SetTexture(SpellIcon(id)); btn.tip=id; local n=tonumber(e.stacks or e.count) or 1; btn.count:SetText(n>1 and n or ""); btn:Show() else btn:Hide() end end
    local candidate,copyReason=CopyEvidence(row)
    detail.copyCandidate,detail.copyReason=candidate,copyReason
    local openBuildId,openReason=ResolveOpenBuildId(row)
    detail.openBuildId,detail.openReason=openBuildId,openReason
    SetDetailStatus(copyReason and openReason
            and (UnavailableText("copy",copyReason)
                .."; "..UnavailableText("open",openReason))
        or copyReason and UnavailableText("copy",copyReason)
        or openReason and UnavailableText("open",openReason)
        or (#echoes==0 and T("leaderboard.status.loadout_syncing")
            or TF("leaderboard.status.echo_slots",{count=tostring(total)})))
    if candidate then detail.copy:Enable() else detail.copy:Disable() end
    if openBuildId then detail.open:Enable() else detail.open:Disable() end
    -- Only when the missing current roles are the reason: the resolver then
    -- had nothing but historical record rows, which never prove Copy.
    local rolesId=not candidate
        and copyReason=="historical locked evidence is not current copy authority"
        and RolesRequestTarget(row) or nil
    if rolesId~=nil then
        local sync=Nexus.Sync
        local state,reason
        if sync and sync.LockedRolesRequestStatus then
            state,reason=sync.LockedRolesRequestStatus(rolesId)
        end
        detail.rolesBuildId=rolesId
        detail.rolesState=state~="complete" and state or nil
        detail.rolesReason=reason
        ApplyRolesState()
    end
end

local function FindSelectedRow()
    if not selectedKey then return nil end
    if currentRowByKey then return currentRowByKey[selectedKey] end
    for _, row in ipairs(currentRows) do
        if RecordKey(row) == selectedKey then return row end
    end
    return nil
end

-- The overflow cue (EnsureFrame): shown only while the list is longer than
-- its view; the thumb's length and place follow the view's share and offset,
-- and "More below" stays while rows lie below the view. Display only.
local function UpdateScrollCue(visibleH)
    local track, thumb, cue = frame and frame._scrollTrack, frame and frame._scrollThumb, frame and frame._scrollCue
    if not (track and thumb and cue) then return end
    if not (scrollMax and scrollMax > 0) then track:Hide(); thumb:Hide(); cue:Hide(); return end
    local h = tonumber(visibleH) or 440
    local size = math.max(12, math.floor(h * h / (h + scrollMax)))
    local y = math.floor((h - size) * math.min(1, math.max(0, scrollValue / scrollMax)))
    thumb:ClearAllPoints(); thumb:SetPoint("TOPLEFT", track, "TOPLEFT", 0, -y); thumb:SetHeight(size)
    track:Show(); thumb:Show()
    if scrollValue < scrollMax then cue:Show() else cue:Hide() end
end

-- #21 Stage A: what the last completed bind showed. A scroll whose window,
-- published rows, category, selection and checked-out rows all still match
-- only moves the ScrollFrame (setScrollValue has done that) and its cue. Any
-- other change, a pending refresh or a failure rebinds as before.
local boundRows = nil
local BOUND_ROW_FIELDS = {
    "rows", "active", "activeCount", "count", "visibleH", "first", "last",
    "maxOffset", "category", "selected",
}
local function BoundRowsKey(virtual, visibleH)
    return {
        rows=currentRows, active=activeRows, activeCount=#activeRows,
        count=#currentRows, visibleH=visibleH, first=virtual.first,
        last=virtual.last, maxOffset=virtual.maxOffset, category=category,
        selected=selectedKey or false,
    }
end
local function SameBoundRows(virtual, visibleH)
    if not boundRows or refreshDirty or #currentRows == 0 then return false end
    if scrollValue ~= virtual.offset or scrollMax ~= virtual.maxOffset then return false end
    local key = BoundRowsKey(virtual, visibleH)
    for _, field in ipairs(BOUND_ROW_FIELDS) do
        if key[field] ~= boundRows[field] then return false end
    end
    return true
end

local function BindRows(reason)
    if rowBinding then return end
    rowBinding = true
    local ok, err = pcall(function()
        local rowHeight = ROW_H + 2
        local visibleH = math.max(100,
            (listScroll and listScroll:GetHeight()) or 458)
        local virtual = Nexus.VirtualList.Window(
            #currentRows, rowHeight, visibleH, scrollValue, 2)
        if reason == "scroll" and SameBoundRows(virtual, visibleH) then
            -- The bound rows stay; the cue and reported offset follow the view.
            UpdateScrollCue(visibleH)
            virtualStats.offset = virtual.offset
            return
        end
        boundRows = nil
        ReleaseRows()
        for index = virtual.first, virtual.last do
            local row = currentRows[index]
            local r = GetRow(listChild)
            -- Own the checked-out row before binding so failure cleanup can
            -- reclaim partially populated widgets.
            activeRows[#activeRows+1] = r
            r:SetWidth(LIST_W)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT",0,-(index-1)*rowHeight)
            r.data=row
            local class=type(row.resolvedClass)=="string"
                and row.resolvedClass:upper() or nil
            local c=CLASS_COLOR[class] or {0.8,0.8,0.8}
            r.rank:SetText(index<=3 and "|cffffd200"..index.."|r" or tostring(index))
            r.icon:SetTexture(CLASS_ICON[class] or NEUTRAL_CLASS_ICON)
            r.classUnavailable=class==nil
            r.classLabel=class and (CLASS_LABEL[class] or class)
                or "Class not supplied"
            r.player:SetText(RowName(row))
            r.player:SetTextColor(c[1],c[2],c[3])
            local buildTitle=DisplayRemoteText(
                tostring((row.build or {}).title or T("leaderboard.value.recorded_build")),1024,false)
                or T("leaderboard.value.invalid_title")
            r.build:SetText(class and buildTitle
                or TF("leaderboard.value.title_class_missing",{title=buildTitle},
                    buildTitle.." - Class not supplied"))
            r.dps:SetText("|cff4dff80"..TF("leaderboard.value.dps",{dps=DpsText(row.dps)}).."|r")
            if category=="combined" then
                r.extra:SetText(TF("leaderboard.value.combined_row_breakdown",{average=DpsText(row.average),
                    dummy=DpsText(row.dummyDps),lk=DpsText(row.lkDps)}))
            else
                r.extra:SetText(DurationText(row.duration))
            end
            if RecordKey(row)==selectedKey then r.sel:Show() else r.sel:Hide() end
        end
        listChild:SetHeight(math.max(1,virtual.contentHeight))
        scrollMax, scrollValue = virtual.maxOffset, virtual.offset
        pcall(function() listScroll:SetVerticalScroll(scrollValue) end)
        UpdateScrollCue(visibleH)
        virtualStats.results=#currentRows
        virtualStats.active=#activeRows
        virtualStats.peakActive=math.max(virtualStats.peakActive,#activeRows)
        virtualStats.first,virtualStats.last=virtual.first,virtual.last
        virtualStats.offset,virtualStats.maxOffset=virtual.offset,virtual.maxOffset
        virtualStats.selectedVisible=false
        for index=virtual.first,virtual.last do
            if RecordKey(currentRows[index])==selectedKey then
                virtualStats.selectedVisible=true
                break
            end
        end
        if reason=="scroll" then virtualStats.scrollBinds=virtualStats.scrollBinds+1
        elseif reason=="resize" then virtualStats.resizeBinds=virtualStats.resizeBinds+1
        else virtualStats.dataBinds=virtualStats.dataBinds+1 end
        boundRows = BoundRowsKey(virtual, visibleH)
    end)
    rowBinding = false
    if not ok then
        boundRows = nil
        pcall(ReleaseRows)
        virtualStats.active=0
        virtualStats.first,virtualStats.last=1,0
        virtualStats.selectedVisible=false
        error(err)
    end
end

applySelection = function(row)
    for _, r in ipairs(activeRows) do
        if RecordKey(r.data)==selectedKey then r.sel:Show() else r.sel:Hide() end
    end
    virtualStats.selectedVisible=false
    for _, r in ipairs(activeRows) do
        if RecordKey(r.data)==selectedKey then
            virtualStats.selectedVisible=true
            break
        end
    end
    virtualStats.selectionRefreshes=virtualStats.selectionRefreshes+1
    RenderDetail(row)
end

local function MakeNavButton(parent,text,w)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate"); b:SetSize(w,22); b:SetText(text); return b
end

local function MakeTab(parent,text,w)
    local b=CreateFrame("Button",nil,parent); b:SetSize(w,24); SetBackdrop(b,0.88)
    b.text=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); b.text:SetPoint("CENTER"); b.text:SetText(text)
    b.active=b:CreateTexture(nil,"BACKGROUND"); b.active:SetPoint("BOTTOMLEFT",4,3); b.active:SetPoint("BOTTOMRIGHT",-4,3); b.active:SetHeight(2); b.active:SetTexture(1,0.82,0,0.9); b.active:Hide()
    return b
end

local function EnsureFrame()
    if frame then return frame end
    frame=CreateFrame("Frame","NexusLeaderboardFrame",UIParent); frame:SetClampedToScreen(true); if type(UISpecialFrames)=="table" then table.insert(UISpecialFrames,"NexusLeaderboardFrame") end
    -- The workspaces' common width (Plan and Explore are 1040 too), so the
    -- shared header stands at the same place in each.
    frame:SetSize(Nexus.LayoutMetrics and Nexus.LayoutMetrics.WORKSPACE_WIDTH or 1040,640); frame:SetPoint("CENTER"); frame:SetFrameStrata("DIALOG"); frame:SetFrameLevel(55); frame:EnableMouse(true); frame:SetMovable(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self) self:StartMoving() end); frame:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end); frame:Hide()
    pcall(function() frame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",tile=true,tileSize=32,edgeSize=32,insets={left=11,right=12,top=12,bottom=11}}) end)
    pcall(function() frame:SetBackdropColor(0.16,0.165,0.175,0.90) end)
    -- The workspace's own name, as its tab says (Records); the window used to
    -- carry the older "Explore / Leaderboard" heading.
    local title=frame:CreateFontString(nil,"OVERLAY","GameFontNormalLarge"); title:SetPoint("TOP",0,-14); title:SetText(T("leaderboard.title.records")); frame._title=title
    local close=CreateFrame("Button",nil,frame,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-6,-6)
    local builds=MakeNavButton(frame,T("leaderboard.button.nav_builds"),88); builds:SetPoint("TOPLEFT",18,-12); builds:SetScript("OnClick",function() M.Hide(); if Nexus.CommunityBuilds then Nexus.CommunityBuilds.Show() end end)
    local board=MakeNavButton(frame,T("leaderboard.button.nav_leaderboard"),102); board:SetPoint("LEFT",builds,"RIGHT",4,0); board:SetText("|cffffd200"..T("leaderboard.button.nav_leaderboard").."|r"); board:Disable()
    local wish=MakeNavButton(frame,T("leaderboard.button.nav_wishlists"),92); wish:SetPoint("LEFT",board,"RIGHT",4,0); wish:SetScript("OnClick",function() M.Hide(); if Nexus.WishlistEditor then Nexus.WishlistEditor.Show() end end)
    -- Help is the guided setup coach (Help.OpenHelp; native QA test.163008);
    -- Reference, at the top right clear of the centred title, is the manual's
    -- Sharing page, which covers the Leaderboard. Like the other navigation
    -- buttons each replaces this window, whose layer is above theirs; each
    -- opens a page only.
    frame._helpNav=MakeNavButton(frame,T("leaderboard.button.nav_help"),56); frame._helpNav:SetPoint("LEFT",wish,"RIGHT",4,0); frame._helpNav:SetScript("OnClick",function() if Nexus.Help and Nexus.Help.OpenHelp then Nexus.Help.OpenHelp("sharing",M.Hide) end end)
    frame._referenceNav=MakeNavButton(frame,T("leaderboard.button.nav_reference"),84); frame._referenceNav:SetPoint("TOPRIGHT",-40,-12); frame._referenceNav:SetScript("OnClick",function() if Nexus.Help and Nexus.Help.OpenReference then Nexus.Help.OpenReference("sharing",M.Hide) end end)
    if Nexus.FullUIWorkspaces then
        Nexus.FullUIWorkspaces.BindTabs(frame, "records", {
            plan = wish, builds = builds, records = board,
        }, function() if classMenu then classMenu:Hide() end end)
        Nexus.FullUIWorkspaces.ApplyHeader(frame, frame, {
            title=title, help=frame._helpNav, reference=frame._referenceNav,
        })
    end

    searchBox=CreateFrame("EditBox","NexusLeaderboardSearch",frame,"InputBoxTemplate"); searchBox:SetSize(265,22); searchBox:SetPoint("TOPLEFT",18,-50); searchBox:SetAutoFocus(false); searchBox:SetScript("OnTextChanged",RefreshInteractive)
    local ph=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); ph:SetPoint("LEFT",searchBox,"LEFT",6,0); ph:SetText(T("leaderboard.placeholder.search"))
    searchBox:SetScript("OnEditFocusGained",function() ph:Hide() end); searchBox:SetScript("OnEditFocusLost",function(self) if self:GetText()=="" then ph:Show() end end)

    classBtn=CreateFrame("Button",nil,frame); classBtn:SetSize(150,22); classBtn:SetPoint("LEFT",searchBox,"RIGHT",10,0); SetBackdrop(classBtn,0.94)
    classBtn.text=classBtn:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); classBtn.text:SetPoint("LEFT",10,0); classBtn.text:SetSize(118,14); classBtn.text:SetJustifyH("LEFT")
    classBtn.arrow=classBtn:CreateTexture(nil,"ARTWORK"); classBtn.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow"); classBtn.arrow:SetSize(12,12); classBtn.arrow:SetPoint("RIGHT",-8,0)
    classMenu=CreateFrame("Frame",nil,UIParent); classMenu:SetFrameStrata("TOOLTIP"); classMenu:SetSize(170,#CLASS_ORDER*22+8); classMenu:EnableMouse(true); classMenu:Hide(); SetBackdrop(classMenu,0.99,0.32)
    for i,k in ipairs(CLASS_ORDER) do
        local rb=CreateFrame("Button",nil,classMenu); rb:SetSize(160,22); rb:SetPoint("TOPLEFT",5,-4-(i-1)*22)
        rb.bg=rb:CreateTexture(nil,"BACKGROUND"); rb.bg:SetAllPoints(rb); rb.bg:SetTexture(0.12,0.12,0.17,0); local t=rb:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); t:SetPoint("LEFT",9,0)
        local c=CLASS_COLOR[k] or {1,0.82,0}; t:SetText(k=="ALL" and T("leaderboard.label.all_classes") or ClassText(k)); t:SetTextColor(c[1],c[2],c[3])
        rb:SetScript("OnEnter",function(self) self.bg:SetTexture(0.14,0.18,0.25,0.9) end); rb:SetScript("OnLeave",function(self) self.bg:SetTexture(0.12,0.12,0.17,0) end)
        rb:SetScript("OnClick",function() classFilter=k; classMenu:Hide(); selectedKey=nil; RefreshInteractive() end)
    end
    -- A Russian session's face (LayoutMetrics.ApplySessionFace: nothing in any other language).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(classMenu) end
    classBtn:SetScript("OnClick",function(self) if classMenu:IsShown() then classMenu:Hide() else classMenu:ClearAllPoints(); classMenu:SetPoint("TOPLEFT",self,"BOTTOMLEFT",0,-2); classMenu:Show() end end)

    syncBtn=MakeNavButton(frame,T("leaderboard.button.sync_now"),90); syncBtn:SetPoint("TOPRIGHT",-18,-50)
    syncBtn:SetScript("OnClick",function()
        classMenu:Hide()
        local S=Nexus.Sync
        if not (S and type(S.RequestSync)=="function") then return end
        local ok,reason=S.RequestSync()
        -- A reason is the Sync owner's, in its display words when known.
        if ok==nil then print("|cff7fd5ffNexus:|r "..(reason and ReasonText(reason) or T("leaderboard.chat.preparing_sync_data")))
        elseif ok then print("|cff7fd5ffNexus:|r "..(reason and ReasonText(reason) or T("leaderboard.chat.asking_for_builds")))
        else print("|cffff6060Nexus:|r "..(reason and ReasonText(reason) or T("leaderboard.chat.sync_unavailable"))) end
        M.RefreshStatus()
    end)
    -- The same Sync words as the Build Library's Sync Now and Help. Reading
    -- the saved mode writes nothing; Off and Manual are SyncModePolicy's text.
    syncBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("leaderboard.tooltip.sync_now_title"),1,1,1)
        GameTooltip:AddLine(T("leaderboard.tooltip.sync_now_asks"),0.8,0.8,0.8,true)
        local policy=Nexus.SyncModePolicy
        local mode=policy and type(policy.Mode)=="function" and policy.Mode() or nil
        local modeText=mode=="automatic" and T("leaderboard.tooltip.sync_automatic_sends")
            -- The display sentence of the mode: SyncModePolicy.DisplayText when
            -- that owner provides it, else its raw Text (unchanged English).
            or mode and type(policy.DisplayText or policy.Text)=="function"
                and (policy.DisplayText or policy.Text)(mode) or nil
        if modeText then GameTooltip:AddLine(modeText,1,0.82,0,true) end
        GameTooltip:AddLine(T("leaderboard.tooltip.sync_automatic_record_sends"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("leaderboard.tooltip.sync_sent_received_stored"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    syncBtn:SetScript("OnLeave",function() GameTooltip:Hide() end)
    dummyBtn=MakeTab(frame,T("leaderboard.tab.training_dummy"),118); dummyBtn:SetPoint("TOPLEFT",18,-82); dummyBtn:SetScript("OnClick",function() category="dummy"; selectedKey=nil; classMenu:Hide(); RefreshInteractive() end)
    lkBtn=MakeTab(frame,T("leaderboard.tab.lich_king"),100); lkBtn:SetPoint("LEFT",dummyBtn,"RIGHT",5,0); lkBtn:SetScript("OnClick",function() category="lk"; selectedKey=nil; classMenu:Hide(); RefreshInteractive() end)
    combinedBtn=MakeTab(frame,T("leaderboard.tab.both_records"),112); combinedBtn:SetPoint("LEFT",lkBtn,"RIGHT",5,0); combinedBtn:SetScript("OnClick",function() category="combined"; selectedKey=nil; classMenu:Hide(); RefreshInteractive() end)
    combinedBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:SetText(T("leaderboard.tooltip.both_records_title"))
        GameTooltip:AddLine(T("leaderboard.tooltip.both_records_rank"),1,1,1,true)
        GameTooltip:Show()
    end)
    combinedBtn:SetScript("OnLeave",function() GameTooltip:Hide() end)
    statusText=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); statusText:SetPoint("LEFT",combinedBtn,"RIGHT",12,0); statusText:SetSize(250,14); statusText:SetJustifyH("LEFT")
    countText=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); countText:SetPoint("TOPLEFT",18,-113); countText:SetSize(LIST_W,14); countText:SetJustifyH("LEFT")

    local head=CreateFrame("Frame",nil,frame); head:SetSize(LIST_W,22); head:SetPoint("TOPLEFT",18,-133); SetBackdrop(head,0.74)
    local labels={{T("leaderboard.column.rank"),8,30,"CENTER"},{T("leaderboard.column.character_loadout"),80,300,"LEFT"},{T("leaderboard.column.result"),430,145,"RIGHT"}}
    for _,x in ipairs(labels) do local t=head:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); t:SetPoint("LEFT",x[2],0); t:SetSize(x[3],14); t:SetJustifyH(x[4]); t:SetText(x[1]) end
    -- 440 units (eleven whole 40-unit rows at 640 high) above a line for the
    -- overflow cue, so the list does not end in a half-cut row.
    local clip=CreateFrame("Frame",nil,frame); clip:SetPoint("TOPLEFT",18,-158); clip:SetPoint("BOTTOMLEFT",18,42); clip:SetWidth(LIST_W); pcall(function() clip:SetClipsChildren(true) end)
    listScroll=CreateFrame("ScrollFrame",nil,clip); listScroll:SetAllPoints(clip); listScroll:EnableMouseWheel(true); listChild=CreateFrame("Frame",nil,listScroll); listChild:SetWidth(LIST_W); listChild:SetHeight(1); listScroll:SetScrollChild(listChild)
    setScrollValue=function(value,reason)
        value=tonumber(value)
        if value==math.huge then value=scrollMax end
        if not value or value~=value or value==-math.huge then value=0 end
        scrollValue=math.max(0,math.min(scrollMax,value))
        pcall(function() listScroll:SetVerticalScroll(scrollValue) end)
        if renderRowsWindow and frame and frame:IsShown() and not rowBinding then
            renderRowsWindow(reason or "scroll")
        end
    end
    -- A visible overflow cue beside the wheel-only list: a track and thumb in
    -- the gap left of the detail pane, and "More below" under the list while
    -- rows lie below the view (UpdateScrollCue). Display only.
    local track=frame:CreateTexture(nil,"ARTWORK"); track:SetTexture(1,1,1,1); track:SetVertexColor(0.3,0.3,0.36,0.8)
    track:SetPoint("TOPLEFT",clip,"TOPRIGHT",4,0); track:SetPoint("BOTTOMLEFT",clip,"BOTTOMRIGHT",4,0); track:SetWidth(4); track:Hide()
    local thumb=frame:CreateTexture(nil,"OVERLAY"); thumb:SetTexture(1,1,1,1); thumb:SetVertexColor(1,0.82,0,0.85); thumb:SetWidth(4); thumb:Hide()
    local cue=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); cue:SetPoint("TOPRIGHT",clip,"BOTTOMRIGHT",0,-6); cue:SetSize(260,12); cue:SetJustifyH("RIGHT")
    cue:SetText(T("leaderboard.status.more_below")); cue:Hide()
    frame._scrollTrack,frame._scrollThumb,frame._scrollCue=track,thumb,cue
    listScroll:SetScript("OnMouseWheel",function(_,d) setScrollValue(scrollValue-d*(ROW_H+2)*4,"scroll") end)
    listScroll:SetScript("OnSizeChanged",function()
        if renderRowsWindow and frame and frame:IsShown() and not rowBinding then
            renderRowsWindow("resize")
        end
    end)
    frame._virtualListScrollFrame=listScroll
    listScroll:SetScript("OnMouseDown",function() classMenu:Hide() end)
    EnsureDetail(frame)
    frame:SetScript("OnMouseDown",function(self) if classMenu:IsShown() then classMenu:Hide() end end)
    local pumpTicker = 0
    local PUMP_INTERVAL = 0.1
    -- Failure backoff: projection/bind errors must not retry at the 0.1s cap.
    local FAIL_BACKOFF_BASE, FAIL_BACKOFF_MAX = 0.5, 8
    local failBackoffUntil = 0
    local lastReceiving = false
    local function OnFrameUpdate(self,elapsed)
        if not self:IsShown() then return end
        local receiving = Nexus.Sync and Nexus.Sync.IsReceiving
            and Nexus.Sync.IsReceiving() or false
        local projections = Nexus and Nexus.ViewProjections
        local coldStart = not dataReady
        local now = type(GetTime) == "function" and GetTime() or 0
        -- Receive-window coalescing: publish once when the burst ends; do not
        -- rebuild on every dirty mark while Sync is still receiving.
        local receiveEnded = lastReceiving and not receiving
        lastReceiving = receiving
        if receiveEnded and refreshDirty then
            virtualStats.deferredRefreshes =
                (tonumber(virtualStats.deferredRefreshes) or 0) + 1
            failBackoffUntil = 0
            M.RefreshData()
            self._tick=(self._tick or 0)+elapsed
            if self._tick>1 then self._tick=0; M.RefreshStatus() end
            return
        end
        -- Dirty-flag gate: only request/pump while new data, a pending job,
        -- an interactive filter change, or a cold open needs work. Cap 10 Hz.
        local backingOff = now < failBackoffUntil
            and viewDiagnostic.projectionError
            and not interactivePending and not coldStart
        local needPump = (not backingOff) and (refreshDirty or interactivePending
            or viewDiagnostic.projectionPending or coldStart)
        if not needPump then
            pumpTicker = 0
        else
            pumpTicker = pumpTicker + elapsed
            if pumpTicker >= PUMP_INTERVAL then
                pumpTicker = 0
                local function NoteRefreshOutcome()
                    if viewDiagnostic.projectionError then
                        local failures = math.max(1,
                            tonumber(virtualStats.dataFailures) or 1)
                        local delay = FAIL_BACKOFF_BASE
                            * (2 ^ math.min(failures - 1, 4))
                        if delay > FAIL_BACKOFF_MAX then delay = FAIL_BACKOFF_MAX end
                        failBackoffUntil = now + delay
                    else
                        failBackoffUntil = 0
                    end
                end
                if interactivePending or viewDiagnostic.projectionPending
                    or (refreshDirty and not receiving) then
                    -- Requesting again is O(1) while the job is current and
                    -- recreates it after a represented-data revision canceled
                    -- the prior cursor. refreshDirty alone must also request
                    -- outside a receive window: MarkDataDirty clears
                    -- projectionPending. While receiving, dirty marks coalesce
                    -- until receiveEnded above (or interactive/cold work).
                    M.RefreshData()
                    NoteRefreshOutcome()
                end
                if projections and (not receiving or coldStart or interactivePending)
                    and type(projections.PumpLeaderboard) == "function" then
                    -- Populate persisted rankings even when login Sync is
                    -- already receiving. Once a last-good board exists,
                    -- receive bursts remain coalesced and publish through the
                    -- established quiet path.
                    if receiving and coldStart then
                        M.RefreshData()
                        NoteRefreshOutcome()
                    end
                    local ok, published, pumpError = pcall(projections.PumpLeaderboard)
                    if ok and published then M.RefreshData(); NoteRefreshOutcome() end
                    if ok and pumpError then M.RefreshData(); NoteRefreshOutcome() end
                end
            end
        end
        self._tick=(self._tick or 0)+elapsed
        if self._tick>1 then self._tick=0; M.RefreshStatus() end
    end
    local function PauseFrameUpdates()
        frame:SetScript("OnUpdate", nil)
        pumpTicker = 0
        failBackoffUntil = 0
        if classMenu then classMenu:Hide() end
        if detail then detail:SetScript("OnUpdate", nil) end
        local projections = Nexus and Nexus.ViewProjections
        if projections and projections.ReleaseLeaderboardSource then
            projections.ReleaseLeaderboardSource()
        end
    end
    local function ResumeFrameUpdates()
        frame:SetScript("OnUpdate", OnFrameUpdate)
        if detail and type(detail._NexusResumeDetailUpdate) == "function" then
            detail._NexusResumeDetailUpdate()
        end
    end
    frame:SetScript("OnUpdate", OnFrameUpdate)
    -- The class list is a separate UIParent frame. The close button, Escape
    -- and another Nexus window hide only this frame, so its hide closes it
    -- and clears this window's update scripts for full dormancy.
    frame:HookScript("OnHide", PauseFrameUpdates)
    frame:HookScript("OnShow", ResumeFrameUpdates)
    -- This window is drawn in the client's own font objects: a Russian session
    -- draws it in the bundled face (LayoutMetrics.ApplySessionFace: nothing is
    -- read or changed in any other language). Rows and the detail take it where
    -- they are made.
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(frame) end
    return frame
end

function M.RefreshStatus()
    if not frame or not frame:IsShown() then return end
    local S=Nexus.Sync
    syncBtn:SetText(T("leaderboard.button.sync_now"))
    if S and S.GetLeaderboardSyncStatus then
        local state,waitSeconds,pending,work=S.GetLeaderboardSyncStatus(); work=type(work)=="table" and work or {}; local receiving=tonumber(work.receiving) or 0
        -- Preparation is a session outcome, not a transport queue state. Read it
        -- with the live operation on every repaint, including reopen/selection.
        -- A terminal session can retain its last outcome, so an idle operation
        -- must not keep the temporary preparation label.
        local stats=state=="syncing" and type(S.Stats)=="function" and S.Stats() or nil
        local preparing=type(stats)=="table" and stats.preparingRequest==true
        if state=="throttled" then statusText:SetText("|cffffcc55"..TF("leaderboard.status.sync_resumes_in",{seconds=tostring(waitSeconds)}).."|r")
        elseif preparing then
            syncBtn:SetText(T("leaderboard.button.preparing_shared_data"))
            statusText:SetText("|cff7fd5ff"..T("leaderboard.status.preparing_sync_data").."|r")
        -- "receiving" only from the count of inbound transfers in flight
        -- (ux_status_composition); its English line is also the fallback.
        elseif state=="syncing" then statusText:SetText("|cff4dff80"..(receiving>0
                and TF("leaderboard.status.syncing_receiving",{count=Nexus.Localization.Count(receiving)},
                    "Syncing • "..receiving.." receiving")
                or T("leaderboard.status.syncing")).."|r")
        elseif state=="cleaning" then statusText:SetText("|cffffcc55"..T("leaderboard.status.removing_expired_requests").."|r")
        elseif state=="sending" then statusText:SetText("|cff4dff80"..T("leaderboard.status.sending_queued_work").."|r")
        else statusText:SetText("|cff888888"..LeaderboardScope().."|r") end
    else statusText:SetText("|cff888888"..LeaderboardScope().."|r") end
    -- Anchored at its right edge, the button widens left for a longer label.
    if Nexus.LayoutMetrics then Nexus.LayoutMetrics.FitButtonWidth(syncBtn,90,240) end
    virtualStats.statusRefreshes=virtualStats.statusRefreshes+1
    return true
end

function M.RefreshData()
    if not frame or not frame:IsShown() then return end
    if dataReady and not refreshDirty and ProjectionCurrent() then
        interactivePending = false
        virtualStats.dataSkips = virtualStats.dataSkips + 1
        M.RefreshStatus()
        return true
    end
    local tabs={{dummyBtn,"dummy"},{lkBtn,"lk"},{combinedBtn,"combined"}}
    for _,v in ipairs(tabs) do if category==v[2] then v[1].active:Show() else v[1].active:Hide() end; v[1].text:SetTextColor(category==v[2] and 1 or 0.82, category==v[2] and 0.82 or 0.82, category==v[2] and 0 or 0.82) end
    classBtn.text:SetText(classFilter=="ALL" and T("leaderboard.label.all_classes") or ClassText(classFilter) or classFilter)
    local nextRows, nextSummary, rowsError = Rows()
    if type(nextRows) ~= "table" then
        refreshDirty = true
        if rowsError == "pending" then
            viewDiagnostic.projectionPending = true
            viewDiagnostic.projectionError = false
            viewDiagnostic.projectionCurrent = false
            if interactivePending and countText then
                countText:SetText(T(category=="lk" and "leaderboard.status.loading_lk_records"
                    or (category=="dummy" and "leaderboard.status.loading_dummy_records"
                    or "leaderboard.status.loading_both_records")))
            end
            M.RefreshStatus()
            return false, "pending"
        end
        interactivePending = false
        viewDiagnostic.projectionPending = false
        viewDiagnostic.projectionError = true
        viewDiagnostic.projectionCurrent = false
        lastDataError = tostring(rowsError or "Leaderboard projection failed")
        virtualStats.dataFailures = virtualStats.dataFailures + 1
        M.RefreshStatus()
        return false, lastDataError
    end
    local previousRows, previousIndex, previousSelected =
        currentRows, currentRowByKey, selectedKey
    currentRows=nextRows
    currentRowByKey=type(nextSummary) == "table"
        and type(nextSummary.rowByKey) == "table"
        and nextSummary.rowByKey or nil
    local selected=FindSelectedRow()
    if not selected and selectedKey then selectedKey=nil end
    -- The scope of what is listed: the best records known here, from the
    -- shared records this client received (not a server-wide ranking).
    countText:SetText(TF(category=="lk" and "leaderboard.status.ranked_lk_records"
        or (category=="dummy" and "leaderboard.status.ranked_dummy_records"
        or "leaderboard.status.ranked_both_records"),{count=tostring(#currentRows)}))
    renderRowsWindow=BindRows
    local bound, bindError = pcall(BindRows, "data")
    if not bound then
        currentRows, currentRowByKey, selectedKey =
            previousRows, previousIndex, previousSelected
        pcall(BindRows, "restore")
        RenderDetail(FindSelectedRow())
        refreshDirty = true
        viewDiagnostic.projectionPending = false
        viewDiagnostic.projectionError = true
        viewDiagnostic.projectionCurrent = false
        lastDataError = tostring(bindError or "Leaderboard row binding failed")
        virtualStats.dataFailures = virtualStats.dataFailures + 1
        M.RefreshStatus()
        return false, lastDataError
    end
    if #currentRows==0 then
        RenderDetail(nil)
        detail.empty:SetText(category=="combined"
            and (T("leaderboard.body.no_both_records").."\n\n"..T("leaderboard.body.both_records_order"))
            or (T(category=="lk" and "leaderboard.body.no_lk_records" or "leaderboard.body.no_dummy_records")
                .."\n\n"..T("leaderboard.body.syncs_on_login")))
        if Nexus.LayoutMetrics then Nexus.LayoutMetrics.WrapHeight(detail.empty,280,70,math.max(70,detail:GetHeight()-40)) end
    else
        -- Rows are listed: an earlier category's "no records" instruction no
        -- longer applies; with nothing selected the pane says what to do.
        detail.empty:SetText(T("leaderboard.body.select_prompt"))
        if Nexus.LayoutMetrics then Nexus.LayoutMetrics.WrapHeight(detail.empty,280,70,math.max(70,detail:GetHeight()-40)) end
        RenderDetail(selected)
    end
    virtualStats.dataRefreshes=virtualStats.dataRefreshes+1
    local projections = Nexus and Nexus.ViewProjections
    if projections and type(projections.RecordBind) == "function" then
        projections.RecordBind("leaderboard")
    end
    local peerDebug = Nexus and Nexus.PeerDebug
    if peerDebug and type(peerDebug.IsEnabled) == "function"
        and peerDebug.IsEnabled() and type(peerDebug.Record) == "function" then
        pcall(peerDebug.Record, "leaderboard_publication", {
            outcome="published",rows=#currentRows,category=category,
        })
    end
    dataReady = true
    interactivePending = false
    viewDiagnostic.publishedAt = DiagnosticClockNow()
    viewDiagnostic.projectionPending = false
    viewDiagnostic.projectionError = false
    viewDiagnostic.projectionCurrent = true
    refreshDirty = false
    lastDataError = nil
    if deferredDirty then
        virtualStats.deferredRefreshes = virtualStats.deferredRefreshes + 1
        deferredDirty = false
    end
    M.RefreshStatus()
    return true
end

function M.Refresh()
    return M.RefreshData()
end

function M.MarkDataDirty()
    if not refreshDirty then
        refreshDirty = true
        virtualStats.dirtyMarks = virtualStats.dirtyMarks + 1
    end
    viewDiagnostic.projectionPending = false
    viewDiagnostic.projectionError = false
    viewDiagnostic.projectionCurrent = false
    deferredDirty = true
    return true
end

function M.Init(adapter) Adapter=adapter end
-- The detail pane with records listed and none selected: the English of
-- leaderboard.body.select_prompt, kept for existing callers.
M.SELECT_PROMPT="Select a record on the left to see its build, DPS and Echoes."
function M.Show(mode)
    local community=Nexus.CommunityBuilds
    if community and type(community.WaitForStartup)=="function"
        and community.WaitForStartup("Leaderboard",function() M.Show(mode) end) then
        return false,"pending"
    end
    EnsureFrame(); if Nexus.Panel and Nexus.Panel.AttachMenuFrame then Nexus.Panel.AttachMenuFrame(frame) end; if Nexus.Theme and Nexus.Theme.StyleWindow then Nexus.Theme.StyleWindow(frame, 0.96) end; if Nexus.Theme and Nexus.Theme.StyleTree and not frame._nexusLeaderboardTreeStyled then Nexus.Theme.StyleTree(frame); frame._nexusLeaderboardTreeStyled=true; virtualStats.themeTreeWalks=virtualStats.themeTreeWalks+1 end; if Nexus.Panel and Nexus.Panel.CloseOtherWindows then Nexus.Panel.CloseOtherWindows("NexusLeaderboardFrame") end; if mode=="lk" or mode=="dummy" or mode=="combined" then category=mode end; if Nexus.LayoutMetrics then Nexus.LayoutMetrics.FitToScreen(frame) end; frame:Show(); RefreshInteractive() end
function M.Hide() if frame then frame:Hide(); classMenu:Hide() end end
function M.Toggle(mode) if frame and frame:IsShown() then M.Hide() else M.Show(mode) end end
function M.SetCategory(mode) category=(mode=="dummy" or mode=="combined") and mode or "lk"; selectedKey=nil; RefreshInteractive() end
function M.SetClassFilter(value) classFilter=CLASS_LABEL[value] and value or "ALL"; selectedKey=nil; RefreshInteractive() end
function M.ScrollTo(offset) if not setScrollValue then return false end; setScrollValue(offset,"scroll"); return true end
function M.SelectKey(key)
    if currentRowByKey and currentRowByKey[key] then
        SelectRow(currentRowByKey[key])
        return true
    end
    for _,row in ipairs(currentRows) do
        if RecordKey(row)==key then SelectRow(row); return true end
    end
    return false
end
function M.VirtualStats()
    local out={}
    for key,value in pairs(virtualStats) do out[key]=value end
    out.selectedKey=selectedKey
    out.category=category
    out.classFilter=classFilter
    out.refreshDirty=refreshDirty
    out.interactivePending=interactivePending
    out.dataReady=dataReady
    out.lastDataError=lastDataError
    out.publishedRows=#currentRows
    out.displayedRows=#activeRows
    return out
end
function M.ResolveOpenBuildId(row)
    return ResolveOpenBuildId(row)
end
function M.DiagnosticSnapshot()
    local current = viewDiagnostic.projectionCurrent == true
    local receiving = false
    local sync = Nexus and Nexus.Sync
    if sync and type(sync.IsReceiving) == "function" then
        local ok, result = pcall(sync.IsReceiving)
        receiving = ok and result == true
    end
    local catalogCount = 0
    local catalog = Nexus and Nexus.BuildCatalog
    if catalog and type(catalog.Count) == "function" then
        local ok, result = pcall(catalog.Count)
        if ok then catalogCount = math.floor(tonumber(result) or 0) end
    end
    catalogCount = math.max(0, math.min(2147483647, catalogCount))
    local filterClass = classFilter == "ALL" and "ALL"
        or (CLASS_LABEL[classFilter] and classFilter or "UNAVAILABLE")
    local searchActive = false
    if searchBox and type(searchBox.GetText) == "function" then
        local ok, text = pcall(searchBox.GetText, searchBox)
        searchActive = ok and type(text) == "string" and text ~= "" or false
    end
    local shown = frame and frame:IsShown() or false
    local dirty = refreshDirty or not current
    local reason
    if not shown then reason = "hidden"
    elseif viewDiagnostic.projectionPending then reason = "projection-pending"
    elseif viewDiagnostic.projectionError then reason = "projection-error"
    elseif dirty and receiving and dataReady then reason = "sync-receiving"
    elseif dirty then reason = "dirty"
    elseif not dataReady then reason = "not-published"
    else reason = "none" end
    return {
        schema=1,view="leaderboard",catalogCount=catalogCount,
        requestedPage=1,publishedPage=dataReady and 1 or 0,
        pageCount=dataReady and 1 or 0,publishedRows=#currentRows,
        filterScope="all",filterClass=filterClass,
        filterCurrentClassOnly=false,filterQualifiedOnly=false,
        filterSearchActive=searchActive,filterSort="dps",
        filterCategory=(category == "dummy" or category == "combined")
            and category or "lk",
        projectionError=viewDiagnostic.projectionError == true or lastDataError ~= nil,
        projectionCurrent=current,
        projectionPending=viewDiagnostic.projectionPending == true,
        projectionDirty=dirty,savedImportPending=false,
        savedImportPhase="idle",syncReceiving=receiving,
        lastPublicationAge=DiagnosticPublicationAge(viewDiagnostic.publishedAt),
        blockedReason=reason,
    }
end
function M.IsShown() return frame and frame:IsShown() or false end
