-- Nexus: ui/CommunityRenderer.lua
-- Community main/detail frame, virtual-row pool, and binding owner.

Nexus = Nexus or {}
Nexus.CommunityInternals = Nexus.CommunityInternals or {}

local Renderer = {}

-- Full UI localization (library family): every code-owned visible text of the
-- Build Library, its forms, popups and the Sync mode dialog resolves through
-- the Nexus.Localization seam at display time (looked up per call, never
-- cached at load). Build titles, descriptions, links, owner, player and Echo
-- names, saved values, codes and raw reasons from other owners are data:
-- they enter templates only through "text" slots and are never translated.
-- Codes and identity tables (mode ids, scope "mine", class tokens, sort keys)
-- keep their spelling; only the shown label is looked up.
local function T(key) return (Nexus.Localization.Text(key)) end
local function TF(key, args) return (Nexus.Localization.Format(key, args)) end
local function Count(value) return Nexus.Localization.Count(value) end

-- A StaticPopup text with the client's own "%s" argument slot: a template
-- renders its name slot as the byte 1, every literal "%" of the (possibly
-- translated) text is escaped for the client's string.format, then the marker
-- becomes "%s". A translation can never add a format directive.
local POPUP_ARG = "\1"
local function PopupText(text)
    return (tostring(text):gsub("%%", "%%%%"):gsub(POPUP_ARG, "%%s"))
end

-- Shown in a detail view when the record's owner is not established (the
-- name itself carries no provenance text). A statement about identity only:
-- it says nothing about the record's Echoes, locked targets or DPS.
local function OwnerNotEstablished()
    return "|cff999999" .. T("library.status.owner_not_established") .. "|r"
end

-- The current Sync mode, in the words Help, the Welcome and the Leaderboard
-- use. Off and Manual are core/SyncModePolicy.lua's own text (its display
-- form, DisplayText; the raw reason Text stays the compared value). Automatic
-- names what that mode may send without a click (traced in
-- docs/9020_SYNC_AND_NO_GUARANTEE.md). Reading the mode writes nothing.
local function SyncModeLine()
    local policy = Nexus and Nexus.SyncModePolicy
    if not (policy and type(policy.Mode) == "function") then return nil end
    local mode = policy.Mode()
    if mode == "automatic" then return T("sync.status.mode_automatic") end
    if type(policy.DisplayText) == "function" then return policy.DisplayText(mode) end
    return type(policy.Text) == "function" and policy.Text(mode) or nil
end


-- The one optional Sync mode choice (beside Sync Now). Opening it makes an
-- uncommitted draft of the current effective mode; selecting an option
-- changes only the draft. Cancel, X, Escape (UISpecialFrames), closing the
-- Build Library, reopening it and a stale draft discard the draft and write
-- nothing. Only Apply calls SyncModePolicy.ApplyChoice, which saves through
-- the Store owner and reports the result read back from the Store. Neither
-- opening nor Apply starts, flushes or pumps any Sync work.
-- MODES and the keys of LABEL are the saved mode identities; the shown words
-- of each mode, its help and each refusal reason come from the seam (keys
-- below), so a translated label never decides which mode is meant.
local SyncModeDialog = {
    MODES = {"automatic", "manual", "off"},
    LABEL = {automatic="sync.label.mode_automatic", manual="sync.label.mode_manual",
        off="sync.label.mode_off"},
    HELP = {
        automatic="sync.body.mode_automatic_help",
        manual="sync.body.mode_manual_help",
        off="sync.body.mode_off_help",
    },
    -- Status/result codes of SyncModePolicy (Store ChoiceStatus) to the key
    -- of their shown reason. An unlisted result is shown as its owner gave it.
    REASON = {
        database="sync.error.choice_no_database",
        ["saved-format"]="sync.error.choice_saved_format",
        loading="sync.error.choice_loading",
        lifecycle="sync.error.choice_lifecycle",
        settings="sync.error.choice_settings",
        stale="sync.error.choice_stale",
        replaced="sync.error.choice_replaced",
        ["invalid-value"]="sync.error.choice_invalid_value",
        unavailable="sync.error.choice_unavailable",
        ["not read back"]="sync.error.choice_not_read_back",
    },
}

-- The shown word of a mode identity, or nil for an unknown one.
function SyncModeDialog.Label(mode)
    local key = SyncModeDialog.LABEL[mode]
    return key and T(key) or nil
end

function SyncModeDialog.Reason(code)
    local key = SyncModeDialog.REASON[code]
    return key and T(key) or nil
end

function SyncModeDialog.Describe(status)
    if type(status) ~= "table" then
        return T("sync.status.current_unknown")
    end
    local label = SyncModeDialog.Label(status.effective) or SyncModeDialog.Label("automatic")
    if status.explicit then return TF("sync.status.current_explicit", {mode=label}) end
    if status.storedChoiceState == "recognized" then
        return TF("sync.status.current_choice_not_applied", {mode=label,
            choice=SyncModeDialog.Label(status.storedChoice) or T("sync.value.mode_unknown")})
    elseif status.storedChoiceState == "invalid" then
        return TF("sync.status.current_choice_invalid", {mode=label})
    elseif status.storedChoiceState ~= "absent" then
        return TF("sync.status.current_choice_unknown", {mode=label})
    end
    if status.inheritedSource == "legacy" then
        return TF("sync.status.current_legacy", {mode=label})
    end
    return TF("sync.status.current_default", {mode=label})
end

function SyncModeDialog.Select(mode)
    local d = SyncModeDialog.frame
    if not (d and d._draft and SyncModeDialog.LABEL[mode]) then return end
    d._draft.mode = mode
    for _, option in ipairs(d.options) do option:SetChecked(option.mode == mode) end
end

function SyncModeDialog.Ensure()
    local d = SyncModeDialog.frame
    if d then return d end
    d = CreateFrame("Frame", "NexusSyncModeDialog", UIParent)
    SyncModeDialog.frame = d
    d:SetSize(460, 430)
    d:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    d:Hide()
    pcall(function()
        d:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",
            tile=true, tileSize=32, edgeSize=32,
            insets={left=11, right=12, top=12, bottom=11}})
    end)
    d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    d.title:SetPoint("TOP", 0, -16)
    d.title:SetText(T("sync.title.mode_dialog"))
    local function Text(name, template, y, height)
        local fs = d:CreateFontString(nil, "OVERLAY", template)
        fs:SetPoint("TOPLEFT", 24, y)
        fs:SetSize(412, height)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        d[name] = fs
        return fs
    end
    Text("current", "GameFontHighlightSmall", -44, 34)
    d.options = {}
    for index, mode in ipairs(SyncModeDialog.MODES) do
        local top = -86 - (index - 1) * 74
        local option = CreateFrame("CheckButton", nil, d, "UIRadioButtonTemplate")
        option:SetSize(20, 20)
        option:SetPoint("TOPLEFT", 24, top)
        option.mode = mode
        option.label = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        option.label:SetPoint("TOPLEFT", 50, top - 2)
        option.label:SetSize(386, 17)
        option.label:SetJustifyH("LEFT")
        option.label:SetText(SyncModeDialog.Label(mode))
        option.help = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        option.help:SetPoint("TOPLEFT", 50, top - 20)
        option.help:SetSize(386, 51)
        option.help:SetJustifyH("LEFT")
        option.help:SetJustifyV("TOP")
        option.help:SetText(T(SyncModeDialog.HELP[mode]))
        option:SetScript("OnClick", function(self) SyncModeDialog.Select(self.mode) end)
        d.options[index] = option
    end
    Text("note", "GameFontDisableSmall", -312, 34):SetText(
        T("sync.note.apply_saves_only"))
    Text("result", "GameFontHighlightSmall", -350, 34)
    d.apply = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    d.apply:SetSize(84, 22)
    d.apply:SetPoint("BOTTOMRIGHT", -112, 16)
    d.apply:SetText(T("sync.button.apply"))
    d.apply:SetScript("OnClick", function() SyncModeDialog.Apply() end)
    d.cancel = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    d.cancel:SetSize(84, 22)
    d.cancel:SetPoint("BOTTOMRIGHT", -20, 16)
    d.cancel:SetText(T("sync.button.cancel"))
    d.cancel:SetScript("OnClick", function() d:Hide() end)
    d.close = CreateFrame("Button", nil, d, "UIPanelCloseButton")
    d.close:SetSize(32, 32)
    d.close:SetPoint("TOPRIGHT", -4, -4)
    d.close:SetScript("OnClick", function() d:Hide() end)
    -- Every way the window goes away discards the draft; nothing is saved.
    d:SetScript("OnHide", function(self) self._draft = nil; self._onApplied = nil end)
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "NexusSyncModeDialog")
    end
    local theme = Nexus.Theme
    if theme and theme.StyleWindow then pcall(theme.StyleWindow, d, 0.97) end
    -- Drawn in the client's own font objects: a Russian session draws it in
    -- the bundled face instead (LayoutMetrics.ApplySessionFace: nothing is read
    -- or changed in any other language).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(d) end
    return d
end

function SyncModeDialog.Open(owner, onApplied)
    local d = SyncModeDialog.Ensure()
    -- Reopening replaces the draft: the earlier one is discarded unsaved.
    if d:IsShown() then d:Hide() end
    if owner and not owner._nexusSyncModeHooked then
        owner._nexusSyncModeHooked = true
        owner:HookScript("OnHide", function()
            local dialog = SyncModeDialog.frame
            if dialog and dialog:IsShown() then dialog:Hide() end
        end)
    end
    local policy = Nexus.SyncModePolicy
    local status = policy and type(policy.Choice) == "function" and policy.Choice() or nil
    d._draft = {mode=status and status.effective or "automatic",
        token=status and status.token or nil}
    d._onApplied = onApplied
    d.current:SetText(SyncModeDialog.Describe(status))
    if status and status.writable then
        d.apply:Enable()
        d.result:SetText("")
    else
        d.apply:Disable()
        d.result:SetText(TF("sync.status.choice_not_writable", {
            reason=SyncModeDialog.Reason(status and status.reason)
                or SyncModeDialog.Reason("unavailable")}))
    end
    SyncModeDialog.Select(d._draft.mode)
    d:Show()
    return d
end

function SyncModeDialog.Apply()
    local d = SyncModeDialog.frame
    local draft = d and d:IsShown() and d._draft
    if not draft then return false, "no-draft" end
    local policy = Nexus.SyncModePolicy
    if not (policy and type(policy.ApplyChoice) == "function") then
        d.result:SetText(T("sync.status.not_saved_unavailable"))
        return false, "unavailable"
    end
    local ok, result, status = policy.ApplyChoice(draft.mode, draft.token)
    local chosen = SyncModeDialog.Label(draft.mode)
    local now = type(status) == "table" and SyncModeDialog.Label(status.effective)
        or T("sync.value.mode_unknown")
    local line
    if ok then
        line = result == "unchanged"
            and TF("sync.status.choice_unchanged", {mode=chosen})
            or TF("sync.status.choice_saved", {mode=now})
        d.current:SetText(SyncModeDialog.Describe(status))
        d._draft = {mode=status.effective, token=status.token}
        local applied = d._onApplied
        if type(applied) == "function" then pcall(applied, result, status) end
    else
        line = TF("sync.status.choice_not_saved", {
            reason=SyncModeDialog.Reason(result) or tostring(result), mode=now})
        if result == "stale" then
            d._draft = nil
            d.apply:Disable()
        end
    end
    d.result:SetText(line)
    print("|cff7fd5ffNexus:|r " .. TF("sync.chat.mode_result", {result=line}))
    return ok, result, status
end

-- The three Library confirmations: question (a template whose {name} is the
-- client's own %s argument, the build title), optional body sentence, and
-- whether the client also substitutes a second argument (the Share note).
-- The dialog's text and buttons are (re)set from the seam when it is defined
-- and before each show; arguments and data are unchanged.
local POPUP = {
    NEXUS_LOCKIN_BUILD = {question="library.popup.lockin_question",
        body="library.popup.lockin_overwrites", button1="library.button.lockin_confirm",
        button2="library.button.popup_cancel"},
    NEXUS_STOP_SHARING_BUILD = {question="library.popup.stop_sharing_question",
        body="library.popup.stop_sharing_scope", button1="library.button.stop_sharing_confirm",
        button2="library.button.popup_cancel"},
    NEXUS_SHARE_SAVED_BUILD = {question="library.popup.share_saved_question",
        note=true, button1="library.button.share_confirm",
        button2="library.button.popup_cancel"},
}
local function LocalizePopup(which)
    local dialog = type(StaticPopupDialogs) == "table" and StaticPopupDialogs[which] or nil
    local spec = POPUP[which]
    if not (type(dialog) == "table" and spec) then return end
    local text = PopupText(TF(spec.question, {name=POPUP_ARG}))
    if spec.body then text = text .. "\n" .. PopupText(T(spec.body)) end
    if spec.note then text = text .. "\n%s" end
    dialog.text, dialog.button1, dialog.button2 = text, T(spec.button1), T(spec.button2)
end

-- Class token -> key of its shown class name (one explicit table).
local CLASS_KEYS = {
    DEATHKNIGHT="library.label.class_death_knight", DRUID="library.label.class_druid",
    HUNTER="library.label.class_hunter", MAGE="library.label.class_mage",
    PALADIN="library.label.class_paladin", PRIEST="library.label.class_priest",
    ROGUE="library.label.class_rogue", SHAMAN="library.label.class_shaman",
    WARLOCK="library.label.class_warlock", WARRIOR="library.label.class_warrior",
    UNKNOWN="library.label.class_unknown",
}

-- A Share source's kind (core/CommunityController.lua sourceKind) to the key
-- of its shown label. The value itself is matched elsewhere and stays raw.
local SOURCE_KIND_KEYS = {
    ["Wishlist"]="library.label.source_kind_wishlist",
    ["Saved Build"]="library.label.source_kind_saved_build",
}

-- Sync's outcome code of a stopped Share (Retry Share detail line) to the
-- key of its shown word; an unlisted code is shown as given.
local SHARE_OUTCOME_KEYS = {
    stopped="library.value.share_outcome_stopped", expired="library.value.share_outcome_expired",
    dropped="library.value.share_outcome_dropped", rejected="library.value.share_outcome_rejected",
    reset="library.value.share_outcome_reset",
    ["throttle-exhausted"]="library.value.share_outcome_throttle_exhausted",
}

-- The Sync Now button's three states, named by the code-owned English state
-- constants RenderSyncStatus chooses between (never by shown text).
local SYNC_BUTTON_KEYS = {
    ["Preparing..."]="library.button.sync_preparing",
    ["Listening..."]="library.button.sync_listening",
    ["Sync Now"]="library.button.sync_now",
}
local function SyncButtonLabel(state)
    local key = SYNC_BUTTON_KEYS[state]
    return key and T(key) or state
end

-- The control labels the responsive layout measures (LayoutMetrics
-- Community) are the shown labels. The English table given by the caller is
-- the measured form it always had; a translated search hint (shown with its
-- trailing "...") replaces the shorter English measure only when a
-- translation is active.
local function MeasuredLabels(labels)
    labels.sync = T("library.button.sync_listening")
    labels.details = T("panel.button.details_show")
    labels.options = T("library.heading.actions")
    labels.sort = TF("library.button.sort_label", {sort=T("library.label.sort_dps")})
    local hint, source = Nexus.Localization.Text("library.placeholder.search")
    if source == "candidate" then labels.search = hint end
    return labels
end

-- A short reason from the Community controller (or this view) as shown:
-- the controller's display map when present, else the raw reason. The raw
-- reason is what code compares; this result is only printed or displayed.
-- The saved Sync mode's own refusal is shown in its display words first.
local function ShownReason(reason)
    local policy = Nexus and Nexus.SyncModePolicy
    if type(reason) == "string" and policy and type(policy.IsModeReason) == "function"
        and type(policy.DisplayReason) == "function" and policy.IsModeReason(reason) then
        return policy.DisplayReason(reason)
    end
    local internals = Nexus and Nexus.CommunityInternals
    local map = internals and internals.ShownReason
    if type(map) == "function" and type(reason) == "string" then return map(reason) end
    return reason
end

local function DisplayRemoteText(value, maxBytes, allowEmpty, allowLineBreaks)
    local identity = Nexus and Nexus.Identity
    if not (identity and type(identity.DisplaySafeText) == "function") then
        return nil
    end
    return identity.DisplaySafeText(
        value, maxBytes, allowEmpty, allowLineBreaks)
end

local function IsSavedMirror(build)
    local identity = Nexus and Nexus.Identity
    return identity and type(identity.SavedMirrorKind) == "function"
        and identity.SavedMirrorKind(build) == "saved" or false
end

local function InstallPopupDragHandle(parent)
    parent:SetMovable(true)
    local handle = CreateFrame("Frame", nil, parent)
    handle:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -6)
    handle:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -38, -6)
    handle:SetHeight(28)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() parent:StartMoving() end)
    handle:SetScript("OnDragStop", function() parent:StopMovingOrSizing() end)
    return handle
end

local function ConfigureDescriptionEdit(box, scroll, width, minimumHeight)
    box:SetMultiLine(true)
    box:SetWidth(width)
    box:SetHeight(minimumHeight)
    box:SetAutoFocus(false)
    box:SetFontObject(Nexus.LayoutMetrics
        and Nexus.LayoutMetrics.FontObject("normal")
        or "GameFontHighlightSmall")
    box:SetMaxLetters(2000)
    box:EnableMouse(true)
    box:EnableKeyboard(true)
    box._nexusDescriptionScroll = scroll
    box._nexusDescriptionMinHeight = minimumHeight
    box._nexusDescriptionWrap = math.max(1, math.floor(width / 7))
    box:SetScript("OnMouseDown", function(self, button)
        if button == nil or button == "LeftButton" then self:SetFocus() end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnTextChanged", function(self)
        local measured
        if type(self.GetStringHeight) == "function" then
            local ok, height = pcall(self.GetStringHeight, self)
            if ok and tonumber(height) and tonumber(height) > 0 then
                measured = tonumber(height) + 8
            end
        end
        if not measured then
            local lines, wrap = 0, self._nexusDescriptionWrap
            for line in (tostring(self:GetText() or "") .. "\n"):gmatch("(.-)\n") do
                lines = lines + math.max(1, math.ceil(#line / wrap))
            end
            measured = lines * 14 + 8
        end
        self:SetHeight(math.max(self._nexusDescriptionMinHeight, measured))
    end)
    box:SetScript("OnCursorChanged", function(self, _, y, _, height)
        local owner = self._nexusDescriptionScroll
        if not owner then return end
        local offset = tonumber(owner:GetVerticalScroll()) or 0
        local viewport = tonumber(owner:GetHeight()) or 0
        local cursorTop = math.max(0, -(tonumber(y) or 0))
        local cursorBottom = cursorTop + (tonumber(height) or 0)
        if cursorTop < offset then
            owner:SetVerticalScroll(cursorTop)
        elseif viewport > 0 and cursorBottom > offset + viewport then
            owner:SetVerticalScroll(cursorBottom - viewport)
        end
    end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local current = tonumber(self:GetVerticalScroll()) or 0
        self:SetVerticalScroll(math.max(0,
            current - (tonumber(delta) or 0) * 24))
    end)
    scroll:SetScrollChild(box)
end

local function ConfigureSafeEditableText(box, maxBytes, allowLineBreaks)
    local priorChanged = box:GetScript("OnTextChanged")
    box._nexusRawMaxBytes = maxBytes
    box:SetMaxLetters(maxBytes * 2)
    local function CommitRaw(self, raw, display)
        self._nexusRawText = raw
        self._nexusDisplayText = display
        if self:GetText() ~= display then
            self._nexusNormalizing = true
            self:SetText(display)
            self._nexusNormalizing = nil
        end
        if priorChanged then priorChanged(self) end
        return raw
    end
    box._NexusSetRawText = function(self, value)
        local raw = tostring(value or "")
        local display = DisplayRemoteText(raw, maxBytes, true, allowLineBreaks)
        if display == nil then
            CommitRaw(self, "", "")
            return nil
        end
        return CommitRaw(self, raw, display)
    end
    box._NexusRawText = function(self)
        local current = tostring(self:GetText() or "")
        if current ~= self._nexusDisplayText then
            local changed = self:GetScript("OnTextChanged")
            if changed then changed(self) end
        end
        return self._nexusRawText or current
    end
    box:SetScript("OnTextChanged", function(self)
        if self._nexusNormalizing then return end
        local raw = tostring(self:GetText() or ""):gsub("||", "|")
        local display = DisplayRemoteText(raw, maxBytes, true, allowLineBreaks)
        if display == nil then
            CommitRaw(self, self._nexusRawText or "",
                self._nexusDisplayText or "")
            return
        end
        CommitRaw(self, raw, display)
    end)
end

-- Detail panel geometry for its current size and font line: a fixed header,
-- the action row at the bottom (wrapping to a second row when the labels do
-- not fit one), and between them a scrolled body whose child is exactly as
-- tall as its flowed, measured content.
local function LayoutDetailPanel(p)
    local metrics = Nexus.LayoutMetrics
    if not (p and p.body and metrics) then return end
    local width = math.max(200, math.floor(tonumber(p:GetWidth()) or 500))
    local height = math.max(120, math.floor(tonumber(p:GetHeight()) or 570))
    local line = math.max(12, tonumber(p._nexusLine) or 14)
    local gap = math.max(4, tonumber(p._nexusGap) or 6)
    local inner = width - 20

    -- Clear of the class icon on the left and the close button on the right,
    -- each a full line also of a wider, taller face at the same font size.
    local _, safeLine = metrics.ConservativeText(p._nexusScale or 1)
    local titleH = math.max(20, line + 4, safeLine + 2)
    local authorH = math.max(12, line, safeLine)
    p.title:SetSize(math.max(80, inner - 82), titleH)
    p.author:SetSize(math.max(80, inner - 82), authorH)
    local headerBottom = math.max(44, 10 + titleH + 2 + authorH) + gap

    local buttonH = math.max(22, line + 8)
    for _, button in ipairs({p.lockBtn, p.retryShareBtn, p.editBtn}) do
        button:SetHeight(buttonH)
    end
    metrics.FitButtonWidth(p.lockBtn, 130, inner)
    metrics.FitButtonWidth(p.retryShareBtn, 130, inner)
    metrics.FitButtonWidth(p.editBtn, 96, inner)
    -- A Saved Build mirror hides Copy (lockBtn); its Share stands apart on
    -- the right, where Stop Sharing stands for other own builds.
    local left = {}
    if p.retryShareBtn:IsShown() then left[1] = p.retryShareBtn
    elseif p.lockBtn:IsShown() then left[1] = p.lockBtn end
    if p.editBtn:IsShown() then left[#left+1] = p.editBtn end
    local x, rows = 8, 1
    for _, button in ipairs(left) do
        local w = button:GetWidth()
        if x > 8 and x + w > width - 8 then x, rows = 8, rows + 1 end
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", x, 8 + (rows-1)*(buttonH+gap))
        x = x + w + 6
    end
    local right = p.deleteBtn:IsShown() and p.deleteBtn
        or p.shareBtn and p.shareBtn:IsShown() and p.shareBtn or nil
    if right then
        right:SetHeight(buttonH)
        local w = metrics.FitButtonWidth(right,
            right == p.deleteBtn and 104 or 130, inner)
        if x + w > width - 8 then rows = rows + 1 end
        right:ClearAllPoints()
        right:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8,
            8 + (rows-1)*(buttonH+gap))
    end
    local footer = 8 + rows*buttonH + (rows-1)*gap + gap

    -- The template's scroll bar sits to the right of the scroll frame.
    local scroll, body = p.bodyScroll, p.body
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -headerBottom)
    scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -30, footer)
    local bodyW = math.max(120, width - 40)
    body:SetWidth(bodyW)

    local y = 0
    local function Place(region, h, indent)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", body, "TOPLEFT", indent or 0, -y)
        y = y + h
    end
    local function Text(fontString, minimum)
        if not fontString:IsShown() then return end
        Place(fontString, metrics.WrapHeight(fontString, bodyW, minimum))
        y = y + gap
    end
    local function Label(fontString)
        Place(fontString, metrics.WrapHeight(fontString, bodyW, 12) + 2)
    end
    Text(p.desc, 50)
    if p.linkBox:IsShown() then
        Label(p.linkLabel)
        local save = 0
        if p.linkSaveBtn:IsShown() then
            p.linkSaveBtn:SetHeight(math.max(18, line + 4))
            save = metrics.FitButtonWidth(p.linkSaveBtn, 72, 140) + 8
        end
        p.linkBox:SetSize(math.max(80, bodyW - 8 - save), math.max(18, line + 4))
        Place(p.linkBox, p.linkBox:GetHeight(), 6)
        y = y + gap
    end
    local iconSize = p.echoIcons[1]:GetWidth()
    if p.lockedLabel:IsShown() then
        Label(p.lockedLabel)
        for i, ic in ipairs(p.lockedIcons) do
            ic:ClearAllPoints()
            ic:SetPoint("TOPLEFT", body, "TOPLEFT", (i-1)*(iconSize+6), -y)
        end
        y = y + iconSize + 4 + gap
    else
        Label(p.echoLabel)
    end
    local columns = math.max(1, math.floor((bodyW + 2) / (iconSize + 2)))
    local shown = 0
    for _, ic in ipairs(p.echoIcons) do
        if ic:IsShown() then
            local col, row = shown % columns, math.floor(shown / columns)
            ic:ClearAllPoints()
            ic:SetPoint("TOPLEFT", body, "TOPLEFT", col*(iconSize+2),
                -(y + row*(iconSize+2)))
            shown = shown + 1
        end
    end
    y = y + math.ceil(shown / columns) * (iconSize + 2) + gap
    Text(p.missingText, 14)
    y = y + gap
    Text(p.recordsTitle, 12)
    Text(p.dummyRecord, 16)
    Text(p.lkRecord, 16)
    Text(p.editState, 12)
    Text(p.detailsNote, 12)
    -- The record rows are always shown, so the last text added a trailing gap.
    y = y - gap
    body:SetHeight(math.max(1, y))

    local viewport = math.max(0, height - headerBottom - footer)
    local range = math.max(0, y - viewport)
    if (tonumber(scroll:GetVerticalScroll()) or 0) > range then
        scroll:SetVerticalScroll(range)
    end
end

local function Measure(name, callback, ...)
    local performance = Nexus and Nexus.Performance
    if performance and type(performance.Measure) == "function" then
        return performance.Measure(name, callback, ...)
    end
    return callback(...)
end

local function ClockNow()
    if type(GetTime) ~= "function" then return nil end
    local ok, value = pcall(GetTime)
    value = ok and tonumber(value) or nil
    if not value or value ~= value or value >= math.huge
        or value <= -math.huge then return nil end
    return value
end

local function PublicationAge(publishedAt)
    local now = ClockNow()
    if not now or not publishedAt then return -1 end
    local age = math.max(0, math.min(2147483647, now - publishedAt))
    return math.floor(age * 10 + 0.5) / 10
end

function Renderer.New(options)
    options = type(options) == "table" and options or {}
    local M = {}
    -- Read-only: the current Sync mode line (status and Sync Now tooltip).
    M.SyncModeLine = SyncModeLine

    local Controller = assert(options.controller,
        "CommunityRenderer requires controller intentions")
    local projectionFactory = assert(options.projection,
        "CommunityRenderer requires Community projection")
    local CandidateEvidence = assert(Nexus.CandidateEvidence,
        "CandidateEvidence must load before CommunityRenderer")

    local function ControllerInstance()
        return Controller
    end

    local function LoadBuild(id)
        return ControllerInstance().Build(id)
    end

    local function Store()
        return ControllerInstance().Builds()
    end

    local function FilterSettings()
        return ControllerInstance().Filters()
    end

    local function ProjectionContext()
        return ControllerInstance().ProjectionContext()
    end

    local function IsOwnBuild(build)
        return ControllerInstance().IsOwnBuild(build)
    end

    local function IsAdmin()
        return ControllerInstance().IsAdmin()
    end

    local function SpellIcon(spellId)
        if not spellId then
            return "Interface\\Icons\\INV_Misc_QuestionMark"
        end
        local ok, _, _, icon = pcall(GetSpellInfo, spellId)
        return (ok and icon and icon ~= "") and icon
            or "Interface\\Icons\\INV_Misc_QuestionMark"
    end

    local function DpsText(value)
        value = tonumber(value) or 0
        if value >= 1000000 then
            return string.format("%.2fM", value / 1000000)
        end
        if value >= 1000 then
            return string.format("%dk", math.floor(value / 1000))
        end
        return tostring(math.floor(value))
    end

    local function RecordBuildId(build)
        return ControllerInstance().RecordBuildId(build)
    end

    local function PublishedBuildId(build)
        local controller = ControllerInstance()
        if type(controller.PublishedBuildId) ~= "function" then return nil end
        local ok, publishedId = pcall(controller.PublishedBuildId, build)
        return ok and publishedId or nil
    end

    local function DeleteBuild(id, onComplete)
        return ControllerInstance().DeleteBuild(id, onComplete)
    end

    local function EditBuild(id, title, description, link)
        return ControllerInstance().EditBuild(
            id, title, description, link)
    end

    local pendingUploads = {}

    local function PumpPendingLockIn()
        return ControllerInstance()._PumpPendingLockIn()
    end

    local function PrepareData(force)
        local controller = ControllerInstance()
        if force and type(controller.BeginSavedLoadoutImport) == "function" then
            local started = Measure("community.saved-import",
                controller.BeginSavedLoadoutImport, true)
            -- A refused Begin did not complete an earlier failed request.
            if not started then return 0, false, false end
        end
        if type(controller.HasPendingSavedLoadoutImport) == "function"
            and controller.HasPendingSavedLoadoutImport() then
            return controller.PumpSavedLoadoutImport(25)
        end
        if force then return 0, false, false end
        return controller.ImportCurrentSavedLoadouts(false)
    end

    local function SelectedId()
        return ControllerInstance().SelectedId()
    end

    local function EnsureCommunityProjection()
        return projectionFactory()
    end

    local function SortedBuilds()
        local projection = EnsureCommunityProjection()
        if not (projection and type(projection.List) == "function") then
            error("Community projection unavailable")
        end
        local rows, summary, err = projection.List(FilterSettings())
        if type(rows) == "table" then return rows, summary end
        return nil, nil, err or "Community projection failed"
    end

    StaticPopupDialogs["NEXUS_LOCKIN_BUILD"] = {
        text = "", button1 = "", button2 = "",
        OnAccept = function(_, data)
            local accepted = ControllerInstance().AcceptLockIn(data)
            if accepted then M.Refresh() end
        end,
        timeout=0, whileDead=true, hideOnEscape=true,
    }
    LocalizePopup("NEXUS_LOCKIN_BUILD")

    -- The raw catalog codes stay codes; only the shown clause is looked up.
    local function StopSharingReason(value)
        if value == "ROOT_MUTATION_PENDING" or value == "ROOT_ADMISSION_PENDING" then
            return T("library.error.stop_sharing_catalog_preparing")
        elseif value == "REMOTE_TOMBSTONE_ORDER_UNPROVEN" then
            return T("library.error.stop_sharing_remote_unsupported")
        end
        return type(value) == "string" and value ~= "" and ShownReason(value)
            or T("library.error.stop_sharing_not_confirmed")
    end

    local function ShowStopSharingResult(ok, result)
        local outcome = type(result) == "table" and result or {}
        if outcome.localRemoved == true then
            if outcome.queueAdmitted then
                print("|cff4dff80Nexus:|r " .. T("library.chat.stop_sharing_queued"))
            elseif outcome.retryPending then
                print("|cffffc040Nexus:|r " .. T("library.chat.stop_sharing_retry_pending"))
            else
                print("|cffffc040Nexus:|r " .. TF("library.chat.stop_sharing_not_queued", {
                    reason=StopSharingReason(outcome.queueReason or "Sync unavailable")}))
            end
        elseif ok and outcome.localPending == true then
            print("|cffffc040Nexus:|r " .. T("library.chat.stop_sharing_pending"))
        elseif not ok then
            print("|cffff6060Nexus:|r " .. TF("library.chat.stop_sharing_refused", {
                reason=StopSharingReason(outcome.storageReason or outcome.queueReason or result)}))
        else
            print("|cffffc040Nexus:|r " .. T("library.chat.stop_sharing_unconfirmed"))
        end
    end

    local function FinishStopSharing(id)
        local build = LoadBuild(id)
        if not build or not IsOwnBuild(build) then
            print("|cffff6060Nexus:|r " .. T("library.chat.stop_sharing_not_yours"))
            M.Refresh()
            return
        end
        local ok, result = DeleteBuild(id, ShowStopSharingResult)
        ShowStopSharingResult(ok, result)
        M.Refresh()
    end

    local function CandidateIdentity(build)
        if type(build) ~= "table" or build.id == nil
            or type(build.fingerprint) ~= "string"
            or build.fingerprint == "" then return nil end
        return type(build.id) .. ":" .. tostring(build.id)
            .. "|" .. build.fingerprint
    end

    local function CandidatePart(value)
        local text = tostring(value == nil and "" or value)
        return type(value) .. ":" .. tostring(#text) .. ":" .. text
    end

    local function CandidateSource(build)
        local identity = CandidateIdentity(build)
        if not identity then return nil, "record identity is unavailable" end
        local authoritative, lockedReason, resolution =
            ControllerInstance().LockedEchoesForBuild(build, true)
        if lockedReason and lockedReason ~= "" then return nil,lockedReason end
        if type(resolution) ~= "table" then
            resolution = {
                status=type(authoritative)=="table" and "ok" or "none",
                reason="",source=type(authoritative)=="table" and "record" or "none",
                fingerprint=type(authoritative)=="table" and "legacy" or "0",
            }
        end
        if resolution.status ~= "ok" and resolution.status ~= "none" then
            return nil,resolution.reason ~= "" and resolution.reason
                or "locked Echo evidence is unavailable"
        end
        local ordinary, locked = {}, {}
        for _, echo in ipairs(type(build.echoes) == "table"
            and build.echoes or {}) do
            if echo and not echo.locked then ordinary[#ordinary + 1] = echo end
        end
        for _, echo in ipairs(type(authoritative) == "table"
            and authoritative or {}) do
            locked[#locked + 1] = echo
        end
        local parts = {
            CandidatePart(identity),CandidatePart(resolution.fingerprint),
            CandidatePart(resolution.status),CandidatePart(build.ownerKey),
            CandidatePart(build.ownerVerified),CandidatePart(build.isMine),
            CandidatePart(build.relaySender),CandidatePart(build.sourceSavedBuildId),
            CandidatePart(build.publishedBuildId),CandidatePart(build.recordBuildId),
            CandidatePart(build.autoDps),CandidatePart(build.importedSavedBuild),
        }
        return {
            identity=identity,ordinary=ordinary,locked=locked,
            selected=table.concat(parts,"|"),title=build.title,
        }
    end

    local function BuildCandidateEvidence(build)
        local source, sourceReason = CandidateSource(build)
        if not source then return nil,sourceReason end
        local sourceId = build.id
        return CandidateEvidence.Build({
            title=source.title,
            ordinaryEchoes=source.ordinary,
            lockedEchoes=source.locked,
            sourceIdentity=source.identity,
            selectedEvidence=source.selected,
            currentEvidence=function()
                local current = LoadBuild(sourceId)
                local now = current and CandidateSource(current) or nil
                return now and now.selected or nil
            end,
        })
    end

    StaticPopupDialogs["NEXUS_STOP_SHARING_BUILD"] = {
        text = "", button1 = "", button2 = "",
        OnShow = function(self)
            -- StaticPopup slots are shared. Raise only this confirmation above
            -- the DIALOG Library, and retain the slot's layer for later reuse.
            if self._nexusStopSharingStrata == nil then
                self._nexusStopSharingStrata = self:GetFrameStrata()
            end
            self:SetFrameStrata("FULLSCREEN_DIALOG")
        end,
        OnHide = function(self)
            local strata = self._nexusStopSharingStrata
            if strata then
                self._nexusStopSharingStrata = nil
                self:SetFrameStrata(strata)
            end
        end,
        OnAccept = function(_, data)
            if type(data) == "table" and data.id then
                FinishStopSharing(data.id)
            end
        end,
        timeout=0, whileDead=true, hideOnEscape=true, preferredIndex=3,
    }
    LocalizePopup("NEXUS_STOP_SHARING_BUILD")

    function M.LockInSelected()
        local payload = ControllerInstance().PrepareLockInSelected()
        if not payload then return end
        local displayTitle = DisplayRemoteText(payload.title, 1024, false)
            or T("library.value.this_build")
        LocalizePopup("NEXUS_LOCKIN_BUILD")
        return StaticPopup_Show(
            "NEXUS_LOCKIN_BUILD", displayTitle, nil, payload)
    end

    local CARD_HEIGHT = 88
    local ICON_SIZE = 26
    local MAX_ROW_ICONS = 12
    local ECHO_ICON_SIZE = 22

    local CLASS_COLOR = {
        DEATHKNIGHT={0.77,0.12,0.23},DRUID={1.00,0.49,0.04},
        HUNTER={0.67,0.83,0.45},MAGE={0.25,0.78,0.92},
        PALADIN={0.96,0.55,0.73},PRIEST={1.00,1.00,1.00},
        ROGUE={1.00,0.96,0.41},SHAMAN={0.00,0.44,0.87},
        WARLOCK={0.53,0.53,0.93},WARRIOR={0.78,0.61,0.43},
    }
    -- The shown class name of a class token, looked up when read; the token
    -- itself (filters, colours, icons, saved records) is never translated.
    local CLASS_LABEL = setmetatable({}, {__index=function(_, token)
        local key = CLASS_KEYS[token]
        return key and T(key) or nil
    end})
    local CLASS_ICON = {
        DEATHKNIGHT="Interface\\Icons\\Spell_DeathKnight_IceboundFortitude",
        DRUID="Interface\\Icons\\Spell_Nature_NaturesBlessing",
        HUNTER="Interface\\Icons\\Ability_Hunter_BeastCall",
        MAGE="Interface\\Icons\\Spell_Frost_Frostbolt02",
        PALADIN="Interface\\Icons\\Spell_Holy_HolyBolt",
        PRIEST="Interface\\Icons\\Spell_Holy_PowerInfusion",
        ROGUE="Interface\\Icons\\Ability_BackStab",
        SHAMAN="Interface\\Icons\\Spell_Nature_Lightning",
        WARLOCK="Interface\\Icons\\Spell_Shadow_ShadowBolt",
        WARRIOR="Interface\\Icons\\Ability_Warrior_Charge",
    }

    local frame, scrollChild, scrollFrame, scrollBar
    -- Issue #144 passivity (early review PD1-P2-1): the page the view shows.
    -- A published projection may clamp a saved page beyond the results (a
    -- saved 99 of 3 pages shows page 3). That clamp is view state only
    -- (frame._nexusPageView, keyed by the saved request it was made for);
    -- it is never saved. Explicit page actions start from this shown page.
    local function ViewPage(filters)
        local page = math.max(1, math.floor(tonumber(filters and filters.page) or 1))
        local view = frame and frame._nexusPageView
        if view and view.requested == page then return view.shown end
        return page
    end
    local detailPanel
    local searchBox, clearSearchBtn, dropPanel
    local sortToggle, sortPanel
    local syncStatusText, syncBtn, dropdownShield
    local resultText
    local prevPageBtn, nextPageBtn, pageText
    local RenderSyncStatus
    local renderBuildWindow, virtualBinding = nil, false
    local lastPublishedPageCount = 1
    local refreshDirty = false
    local viewDiagnostic = {
        publishedAt=nil,publishedPage=0,
        -- Last failure remains visible until a successful publication; pending
        -- replacement work and ordinary invalidation do not confirm recovery.
        projectionCurrent=false,projectionPending=false,projectionError=false,
        bundledCount=0,overlayCount=0,availableCount=0,
        filterMatchedCount=0,qualifyingCount=0,resultCount=0,
        displayedCount=0,searchActive=false,catalogVersion="unversioned",
        -- Matched builds the recent list of the last publication leaves out.
        olderHiddenCount=0,
    }
    local suppressSearchChange = false
    -- The Builds view's filters as chips. Only a filter in force has a chip,
    -- in this order, and a click on it takes that one filter off; a filter
    -- not in force is a row of the "+" menu after the chips. The saved filter
    -- (Controller.Filters) stays the only state: nothing is kept here.
    -- "older" is last and has no menu row. It says what the list does with
    -- the older builds: it offers them while the recent list leaves some out,
    -- says that a search includes them, and takes them off again once shown.
    local filterChips = {order={"class","qualified","mine","search","older"}, widgets={}, rows={}}
    -- "shown": the older builds are listed; "search": the recent list is
    -- chosen and a search reads past it; "offer": the recent list leaves
    -- some out; nil: no chip (Mine lists every own build, and a reader that
    -- names no choice has no recent list).
    function filterChips.OlderState(fs)
        if fs.scope == "mine" then return nil end
        if fs.recentOnly == false then return "shown" end
        if fs.recentOnly ~= true then return nil end
        if (fs.search or "") ~= "" then return "search" end
        return viewDiagnostic.olderHiddenCount > 0 and "offer" or nil
    end
    function filterChips.InForce(name, fs)
        if name == "older" then return filterChips.OlderState(fs) ~= nil end
        if name == "class" then return fs.currentClassOnly ~= false end
        -- Mine does not apply the DPS-record requirement, so it has no chip
        -- there; the saved choice is kept for the shared list.
        if name == "qualified" then
            return fs.qualifiedOnly == true and fs.scope ~= "mine"
        end
        if name == "mine" then return fs.scope == "mine" end
        return (fs.search or "") ~= ""
    end
    -- Only "older" has states that take nothing off: its offer, and its
    -- statement about a search, which is not a button.
    function filterChips.Removable(name, fs)
        return name ~= "older" or filterChips.OlderState(fs) == "shown"
    end
    function filterChips.Label(name, fs)
        if name == "older" then
            local state = filterChips.OlderState(fs)
            if state == "shown" then return T("library.label.older_builds_shown") end
            if state == "search" then return T("library.label.search_includes_older") end
            -- A whole number, formatted here (the template's text slot).
            return TF("library.button.show_older_builds",
                {count=string.format("%d", viewDiagnostic.olderHiddenCount)})
        end
        if name == "class" then
            return T(fs.classFilter and "library.button.class_current"
                or "library.button.class_loading")
        end
        if name == "qualified" then return T("library.label.require_both_records") end
        if name == "mine" then return T("library.button.scope_mine") end
        -- The player's own search words, as typed: a "|" is shown, never read
        -- as the start of a colour code.
        local query = tostring(fs.search or "")
        if Nexus.LayoutMetrics then query = Nexus.LayoutMetrics.Truncate(query, 24) end
        return '"' .. query:gsub("|", "||") .. '"'
    end
    -- The filters in force, in chip order: their names and their labels.
    function filterChips.Active(fs)
        local names, labels = {}, {}
        for _, name in ipairs(filterChips.order) do
            if filterChips.InForce(name, fs) then
                names[#names+1] = name
                labels[#labels+1] = filterChips.Label(name, fs)
            end
        end
        return names, labels
    end
    local virtualStats = {
        created=0,peakActive=0,active=0,results=0,
        dataRefreshes=0,dataFailures=0,importFailures=0,statusFailures=0,
        dataBinds=0,scrollBinds=0,resizeBinds=0,
        dirtyMarks=0,deferredRefreshes=0,periodicSkips=0,
        first=1,last=0,offset=0,maxOffset=0,
    }

    -- One failure owner exists before either the Library or Share form opens.
    -- A scoped table avoids adding frame-only locals to the renderer factory.
    do
    local FAIL_BACKOFF_BASE, FAIL_BACKOFF_MAX = 0.5, 8
    local pump = { now = 0, importHoldUntil = 0, statusHoldUntil = 0, failBackoffUntil = 0, interval = 0.1 }
    viewDiagnostic.pump = pump
    function pump.ErrorText(err)
        local errors = Nexus and Nexus.Errors
        local format = errors and errors.SafeText or tostring
        local ok, text = pcall(format, err)
        text = ok and type(text) == "string" and text or "<unprintable error>"
        local identity = Nexus and Nexus.Identity
        if identity and type(identity.Utf8Prefix) == "function" then
            return identity.Utf8Prefix(text, 300)
        end
        return text:sub(1, 300)
    end
    function pump.RecordError(source, err)
        local errors = Nexus and Nexus.Errors
        if errors and type(errors.Record) == "function" then
            pcall(errors.Record, source, err)
        end
    end
    function pump.RetainStatus(err)
        virtualStats.statusFailures = virtualStats.statusFailures + 1
        virtualStats.lastStatusError = pump.ErrorText(err)
        local now = type(GetTime) == "function" and GetTime() or 0
        local delay = FAIL_BACKOFF_BASE
            * (2 ^ math.min(virtualStats.statusFailures - 1, 4))
        pump.statusHoldUntil = now + math.min(delay, FAIL_BACKOFF_MAX)
    end
    function pump.Note()
        if viewDiagnostic.projectionError then
            local failures = math.max(1,
                tonumber(virtualStats.dataFailures) or 1)
            if failures <= (pump.failuresNoted or 0) then return end
            pump.failuresNoted = failures
            -- Only a newly observed failure reads the clock to arm its hold.
            pump.now = type(GetTime) == "function" and GetTime() or 0
            local delay = FAIL_BACKOFF_BASE
                * (2 ^ math.min(failures - 1, 4))
            if delay > FAIL_BACKOFF_MAX then delay = FAIL_BACKOFF_MAX end
            pump.failBackoffUntil = pump.now + delay
        elseif viewDiagnostic.projectionCurrent then
            pump.failBackoffUntil = 0
        end
    end
    function pump.Revisions()
        local revisions = Nexus and Nexus.Revisions
        if not (revisions and type(revisions.Get) == "function") then return 0, 0 end
        return revisions.Get("BUILD_LIBRARY_CHANGED") or 0,
            revisions.Get("DPS_CHANGED") or 0
    end
    function pump.InvalidateStalePending()
        if not viewDiagnostic.projectionPending then return end
        local build, dps = pump.Revisions()
        if build ~= pump.pendingBuildRevision or dps ~= pump.pendingDpsRevision then
            -- Only pending truth is invalidated. The failure still owns its
            -- deadline; the next permitted tick requests the current revision.
            viewDiagnostic.projectionPending = false
            viewDiagnostic.projectionCurrent = false
            refreshDirty = true
        end
    end
    function pump.RefreshContext()
        -- A new explicit request gets its own chance to run. Keep the last
        -- failure evidence until that request successfully publishes.
        pump.failBackoffUntil = 0
        refreshDirty = true
        -- The player's own filter, scope, class, search or sort change is
        -- answered at the ordinary cadence also while Sync is listening
        -- (the receive-window hold below is for data that arrives by itself);
        -- cleared when its result is published. As ui/Leaderboard.lua does.
        M._interactiveRefresh = true
        pump.failuresNoted = math.max(pump.failuresNoted or 0,
            tonumber(virtualStats.dataFailures) or 0)
        -- Status failure retains its own evidence without blocking the view.
        -- Only a view exception belongs to this explicit rethrow boundary.
        pump.Status(false, true)
        local ok, result, why = pcall(M.RenderRefresh, false, true)
        if not ok then
            pump.Retain(result)
            error(result, 0)
        end
        pump.Note()
        return result, why
    end
    -- An escaped refresh used to skip the safety ticker. Keep the error on
    -- the diagnostic the backoff already reads, and remember the message.
    function pump.Retain(err)
        refreshDirty = true
        -- A display exception cannot cancel an already requested projection.
        viewDiagnostic.projectionError = true
        viewDiagnostic.projectionCurrent = false
        virtualStats.dataFailures =
            (tonumber(virtualStats.dataFailures) or 0) + 1
        virtualStats.lastDataError = pump.ErrorText(err)
        pump.Note()
    end
    function pump.GuardedRefresh()
        local ok, err = pcall(M.RenderRefresh)
        if ok then return true end
        pump.Retain(err)
        return false
    end
    function pump.SyncStatus(receiveCount)
        local now = type(GetTime) == "function" and GetTime() or 0
        if viewDiagnostic.projectionError and now < pump.failBackoffUntil then
            return false
        end
        -- This renderer label belongs to the view owner, not the independent
        -- Share form ledger. A failed ticker must still let import work run.
        local ok, err = pcall(RenderSyncStatus, receiveCount)
        if not ok then
            pump.Retain(err)
            pump.RecordError("Community.SyncStatus", err)
        end
        return ok
    end
    function pump.Rebind(reason, explicit)
        local now = type(GetTime) == "function" and GetTime() or 0
        if not explicit and viewDiagnostic.projectionError
            and now < pump.failBackoffUntil then return false end
        local ok, err = pcall(Measure, "community.render", renderBuildWindow, reason)
        if not ok then
            pump.Retain(err)
            -- A user scroll remains immediate and preserves its exact error;
            -- repeated automatic resize notifications honor the view hold.
            if explicit then error(err, 0) end
            pump.RecordError("Community.Resize", err)
        end
        return ok
    end
    function pump.RetainImport(err)
        -- Personal import failure does not invalidate a shared publication.
        -- Keep its evidence until the import finishes, even if All publishes.
        virtualStats.importFailures = virtualStats.importFailures + 1
        virtualStats.lastImportError = pump.ErrorText(err)
        viewDiagnostic.importRetryPending = true
        pump.now = type(GetTime) == "function" and GetTime() or 0
        local delay = FAIL_BACKOFF_BASE
            * (2 ^ math.min(virtualStats.importFailures - 1, 4))
        pump.importHoldUntil = pump.now + math.min(delay, FAIL_BACKOFF_MAX)
    end
    function pump.Import(force)
        local ok, advanced, pending, started = pcall(PrepareData, force)
        if not ok then
            pump.RetainImport(advanced)
            return false, true
        end
        if started == false and viewDiagnostic.importRetryPending then
            -- Keep a failed open request alive if its source is unavailable.
            -- No new exception occurred, so do not recharge its error count.
            pump.now = type(GetTime) == "function" and GetTime() or 0
            pump.importHoldUntil = pump.now + FAIL_BACKOFF_BASE
            return true, true
        end
        viewDiagnostic.importRetryPending = false
        pump.importHoldUntil = 0
        if not pending then virtualStats.lastImportError = nil end
        return true, pending
    end
    function M.PrepareOpenImport()
        -- Keep the first bounded import unit on open, outside Refresh. The
        -- same owner contains Begin/pump failures and honors a held reopen.
        pump.now = type(GetTime) == "function" and GetTime() or 0
        if pump.now < pump.importHoldUntil then return end
        pump.Import(true)
    end
    function pump.Refresh(respectHold, propagate)
        if respectHold then
            pump.now = type(GetTime) == "function" and GetTime() or 0
            pump.Note()
        end
        if not respectHold then pump.Status(false, true) end
        local ok, result, why = pcall(M.RenderRefresh, respectHold, not respectHold)
        if not ok then
            pump.Retain(result)
            if propagate then error(result, 0) end
            pump.RecordError("Community.ControllerRefresh", result)
            return false, "failed"
        end
        pump.Note()
        return result, why
    end
    function M.Refresh()
        -- Explicit callers may request a replacement during an existing hold.
        return pump.Refresh(false, true)
    end
    function M.RefreshAutomatic()
        -- ViewRefresh retains its existing outer error-log boundary.
        return pump.Refresh(true, true)
    end
    function M.RefreshFromController()
        -- Display failure cannot abort the controller's remaining completion.
        return pump.Refresh(true, false)
    end
    end

    -- The body's laid-out widgets live in the window's scrolled content
    -- (EnsureFrame), so the client clips them to the body viewport below the
    -- header and scrolling moves them together. The content begins at the
    -- layout's scrollTop: at scroll 0 a box stands where the layout puts it
    -- in the window. The header (onWindow: the title and the navigation)
    -- stays on the window itself and never scrolls.
    local function PlaceCommunityBox(widget, box, onWindow)
        if not (widget and box) then return end
        local content = (not onWindow and frame._content) or frame
        local top = content ~= frame and (tonumber(frame._contentTop) or 0) or 0
        if widget:GetParent() ~= content then widget:SetParent(content) end
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT",content,"TOPLEFT",box.x,-(box.y - top))
        widget:SetSize(box.w,box.h)
    end

    local function AvailableSize()
        local width, height = 1040, 640
        if UIParent and type(UIParent.GetWidth) == "function" then
            local ok, value = pcall(UIParent.GetWidth,UIParent)
            value = ok and tonumber(value) or nil
            if value and value >= 700 then
                width = math.max(760,math.min(1040,value-40))
            end
        end
        if UIParent and type(UIParent.GetHeight) == "function" then
            local ok, value = pcall(UIParent.GetHeight,UIParent)
            value = ok and tonumber(value) or nil
            if value and value >= 520 then
                height = math.max(520,math.min(640,value-60))
            end
        end
        return width, height
    end

    -- The visible UI the whole window must stay inside (nil when it cannot
    -- be read). LayoutMetrics.Community gives the window height for it.
    local function ViewportSize()
        if not (UIParent and type(UIParent.GetWidth) == "function"
            and type(UIParent.GetHeight) == "function") then return nil, nil end
        local okWidth, viewportWidth = pcall(UIParent.GetWidth,UIParent)
        local okHeight, viewportHeight = pcall(UIParent.GetHeight,UIParent)
        viewportWidth = okWidth and tonumber(viewportWidth) or nil
        viewportHeight = okHeight and tonumber(viewportHeight) or nil
        if not (viewportWidth and viewportHeight and viewportWidth > 0
            and viewportHeight > 0) then return nil, nil end
        return viewportWidth, viewportHeight
    end

    -- The one route that moves the window's content: the mouse wheel over the
    -- window or its scroll bar, and dragging the bar, all come here. The
    -- offset stays inside the current layout's scroll range (0 when the
    -- whole layout fits), and the bar follows it.
    local function SetContentScroll(offset)
        local scroll = frame and frame._contentScroll
        if not scroll then return 0 end
        local layout = frame._responsiveLayout
        local range = type(layout) == "table"
            and math.max(0, tonumber(layout.scrollRange) or 0) or 0
        offset = math.floor((tonumber(offset) or 0) + 0.5)
        offset = math.max(0, math.min(range, offset))
        frame._contentOffset = offset
        scroll:SetVerticalScroll(offset)
        local bar = frame._contentBar
        if bar and bar:GetValue() ~= offset then bar:SetValue(offset) end
        return offset
    end

    -- One wheel notch: two status lines at the current font scale.
    local function ContentWheelStep()
        local layout = frame and frame._responsiveLayout
        local line = type(layout) == "table" and tonumber(layout.statusLine) or 17
        return math.max(24, 2 * line)
    end

    local function ApplyCommunityLayout(layout)
        -- The window is as tall as the layout allows on screen. The header
        -- stays at the window's top; below it the body viewport shows the
        -- content, which keeps the rest of the layout and scrolls inside it
        -- (the same scroll range: the layout less the window).
        local windowHeight = tonumber(layout.windowHeight) or layout.height
        local top = math.max(0, math.floor(tonumber(layout.scrollTop) or 0))
        frame:SetSize(layout.width,windowHeight)
        frame._contentTop = top
        local contentScroll, content = frame._contentScroll, frame._content
        if contentScroll and content then
            contentScroll:ClearAllPoints()
            contentScroll:SetPoint("TOPLEFT",frame,"TOPLEFT",0,-top)
            contentScroll:SetSize(layout.width,math.max(1,windowHeight - top))
            content:SetSize(layout.width,math.max(1,layout.height - top))
            pcall(function() contentScroll:UpdateScrollChildRect() end)
        end

        local boxes = layout.boxes
        PlaceCommunityBox(frame._titleText,boxes.title,true)
        PlaceCommunityBox(frame._navBar,boxes.nav,true)
        PlaceCommunityBox(frame._viewBuilds,boxes.viewBuilds)
        PlaceCommunityBox(frame._viewRecords,boxes.viewRecords)
        PlaceCommunityBox(searchBox,boxes.search)
        PlaceCommunityBox(sortToggle,boxes.sort)
        -- Each filter in force has the next chip box; a layout made for
        -- another set (the one kept after a failed apply) places those it has.
        local activeChips = filterChips.Active(FilterSettings())
        for index, name in ipairs(activeChips) do
            PlaceCommunityBox(filterChips.widgets[name],boxes["chip" .. index])
        end
        PlaceCommunityBox(frame._addFilterBtn,boxes.addFilter)
        PlaceCommunityBox(frame._detailsBtn,boxes.details)
        PlaceCommunityBox(syncBtn,boxes.sync)
        PlaceCommunityBox(frame._optionsBtn,boxes.options)
        PlaceCommunityBox(resultText,boxes.result)
        PlaceCommunityBox(prevPageBtn,boxes.prev)
        PlaceCommunityBox(pageText,boxes.page)
        PlaceCommunityBox(nextPageBtn,boxes.next)
        PlaceCommunityBox(syncStatusText,boxes.status)
        PlaceCommunityBox(frame._listClip,boxes.list)
        PlaceCommunityBox(frame._emptyState,boxes.emptyState)
        frame._emptyStateBox, frame._emptyListBox = boxes.emptyState, boxes.list
        if frame._fitEmptyState then frame._fitEmptyState() end
        PlaceCommunityBox(frame._emptyAction,boxes.emptyAction)
        PlaceCommunityBox(detailPanel,boxes.detail)
        if frame._searchLabel and frame._content
            and frame._searchLabel:GetParent() ~= frame._content then
            frame._searchLabel:SetParent(frame._content)
        end
        -- The shared workspace header (the same anchors as Plan and Records,
        -- from the window's own top-left) and the control rows' own fonts,
        -- after every layout.
        if Nexus.FullUIWorkspaces and Nexus.FullUIWorkspaces.ApplyHeader then
            Nexus.FullUIWorkspaces.ApplyHeader(frame, frame, {
                title=frame._titleText, help=frame._helpNav,
                reference=frame._referenceNav,
            })
        end
        if frame._nexusNormalizeFonts then frame._nexusNormalizeFonts() end
        if Nexus.FullUIWorkspaces and Nexus.FullUIWorkspaces.ApplyViewFonts then
            Nexus.FullUIWorkspaces.ApplyViewFonts(frame._workspaceViews)
        end
        -- r3 (Spec R3): on a lifted Library, walk the owned family once BEFORE
        -- the detail panel is rewritten, so a frame made since the last walk
        -- (the detail status frame made on a pending render, at the panel's
        -- level) is recorded while the panel still holds its laid-out rank.
        -- Nothing happens when the Library is not lifted.
        local liftMetrics = Nexus.LayoutMetrics
        if liftMetrics and type(liftMetrics.ReapplyOwned) == "function" then pcall(liftMetrics.ReapplyOwned, frame) end
        if detailPanel then detailPanel:SetFrameLevel(frame:GetFrameLevel() + 10) end
        -- v26: on a lifted Library that line used the lifted level; the
        -- owned family is laid out again from its recorded defaults (nothing
        -- happens otherwise). r1: this function has no local 'owner' (that
        -- is ApplyResponsiveLayout's); the helper is reached through Nexus,
        -- so this line no longer raises and cuts the layout short.
        local metrics = Nexus.LayoutMetrics
        if metrics and type(metrics.ReapplyOwned) == "function" then pcall(metrics.ReapplyOwned, frame) end
        local contentBar = frame._contentBar
        if contentBar then
            -- The bar spans the body viewport, beside the content it moves.
            contentBar:ClearAllPoints()
            contentBar:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-4,-top)
            contentBar:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-4,12)
            local range = math.max(0, tonumber(layout.scrollRange) or 0)
            contentBar:SetMinMaxValues(0,range)
            if range > 0 then contentBar:Show() else contentBar:Hide() end
        end

        if detailPanel and boxes.detail then
            local inner = math.max(120,boxes.detail.w-20)
            detailPanel._nexusLine, detailPanel._nexusGap = layout.normal, layout.gap
            detailPanel._nexusScale = layout.scale
            LayoutDetailPanel(detailPanel)
            for _, row in ipairs(detailPanel.lbDummyRows) do row:SetWidth(inner) end
            for _, row in ipairs(detailPanel.lbLKRows) do row:SetWidth(inner) end
            detailPanel.lbDummyEmpty:SetWidth(inner)
            detailPanel.lbDummyPersonal:SetWidth(inner)
            detailPanel.lbLKEmpty:SetWidth(inner)
            detailPanel.lbLKPersonal:SetWidth(inner)
        end
        if scrollChild then scrollChild:SetWidth(layout.card.width) end
        return true
    end

    function M.ApplyResponsiveLayout(force)
        local owner = Nexus.LayoutMetrics
        if not (frame and owner) then return false end
        local width, height = AvailableSize()
        local keyOk, runtimeKey = pcall(owner.RuntimeKey,
            "community",width,height)
        if not keyOk then return false end
        -- The status region's measured rows are part of the geometry: a
        -- change of rows re-lays the window once; equal rows reuse it.
        local statusRows = tonumber(frame._nexusStatusRows)
        runtimeKey = runtimeKey .. "/s" .. tostring(statusRows or 0)
        -- So are the filter chips: a filter put on or taken off, or a chip's
        -- changed label, re-lays the window once.
        local _, chipLabels = filterChips.Active(FilterSettings())
        runtimeKey = runtimeKey .. "/c" .. table.concat(chipLabels, "\031")
        -- The UI size sets the window height and scroll range
        -- (LayoutMetrics.Community), so a new UI size re-lays the window
        -- once; an unchanged one reuses it.
        local viewportWidth, viewportHeight = ViewportSize()
        runtimeKey = runtimeKey .. "/v" .. tostring(viewportWidth or 0)
            .. "x" .. tostring(viewportHeight or 0)
        if not force and frame._nexusRuntimeLayoutKey == runtimeKey then
            return false
        end
        local metricsOk, fontScale, uiScale, revision =
            pcall(owner.RuntimeMetrics)
        if not metricsOk then return false end
        local layoutOk, layout = pcall(owner.Community,{
            width=width,height=height,fontScale=fontScale,uiScale=uiScale,
            revision=revision,empty=virtualStats.results == 0,
            syncActive=Nexus.Sync and Nexus.Sync.IsReceiving
                and Nexus.Sync.IsReceiving() or false,
            results=virtualStats.results,
            statusRows=statusRows,chips=chipLabels,
            viewportWidth=viewportWidth,viewportHeight=viewportHeight,
            -- The measured labels are the shown ones (English fallback
            -- below, as the layout owner has always measured it).
            labels=MeasuredLabels({
                search="Search title, author, or description",
                sort="Sort: Highest DPS",sync="Listening...",
            }),
        })
        if not layoutOk or type(layout) ~= "table" then return false end
        local previousLayout = frame._responsiveLayout
        local applied = pcall(ApplyCommunityLayout,layout)
        if not applied then
            if type(previousLayout) == "table" then
                pcall(ApplyCommunityLayout,previousLayout)
            end
            return false
        end
        frame._nexusRuntimeLayoutKey = runtimeKey
        frame._nexusLayoutKey = layout.key
        frame._responsiveLayout = layout
        -- A new size, font or status keeps the scrolled place inside the new
        -- range (back to 0 when everything fits).
        SetContentScroll(frame._contentOffset or 0)
        return true
    end

------------------------------------------------------------------------
-- Post popup
------------------------------------------------------------------------

local postPopup, editPopup
local postTitleBox, postDescBox, editTitleBox, editDescBox
local postWishlistBtn, postClassBtn, postWishlistMenu, postClassMenu
local RefreshPostPopupPreview, EnsureShareDialog
local postTarget, seedTitle, seedDescription

local function SamePost(post)
    return postPopup:IsShown() and postTarget == post.target
        and postTitleBox:_NexusRawText() == post.rawTitle
        and postDescBox:_NexusRawText() == post.rawDescription
end

local function RenderPostButton()
    local button = postPopup._postGoBtn
    local pending = postTarget and pendingUploads[postTarget.id]
    button:SetText(T(pending and "library.button.sharing_pending"
        or postTarget and postTarget.listing and "library.button.update_shared_build"
        or postTarget and "library.button.share_saved_build"
        or "library.button.share_form_submit"))
    Nexus.LayoutMetrics.FitButtonWidth(button, 150, postPopup:GetWidth() - 32)
    if pending then button:Disable() else button:Enable() end
end

-- A new target supplies defaults only for fields the player left alone.
local function SeedPostFields(wl)
    local listing = postTarget and postTarget.listing
    if postTitleBox:_NexusRawText() == seedTitle then
        seedTitle = postTitleBox:_NexusSetRawText(listing and listing.title or wl.name or "") or ""
    end
    if postDescBox:_NexusRawText() == seedDescription then
        seedDescription = postDescBox:_NexusSetRawText(listing and listing.description or "") or ""
    end
end

local function ClearPostDescriptionFocus()
    if postDescBox and postDescBox.ClearFocus then postDescBox:ClearFocus() end
end

local function ClearEditDescriptionFocus()
    if editDescBox and editDescBox.ClearFocus then editDescBox:ClearFocus() end
end

local CLASS_PICK_ORDER = {
    "DEATHKNIGHT", "DRUID", "HUNTER", "MAGE", "PALADIN",
    "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR",
}

local function MakeDropdownMenu(parent, width)
    local menu = CreateFrame("Frame", nil, parent)
    menu:SetFrameStrata("TOOLTIP")
    menu:SetWidth(width)
    menu:SetBackdrop({
        bgFile="Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
        tile=true,tileSize=16,edgeSize=12,
        insets={left=3,right=3,top=3,bottom=3},
    })
    menu:SetBackdropColor(0.03,0.03,0.03,0.98)
    menu:Hide()
    return menu
end

-- owner: the menu to close when the row is in a scrolled list inside it.
local function AddMenuButton(menu, text, onClick, index, owner)
    local b = CreateFrame("Button", nil, menu)
    b:SetHeight(22); b:SetPoint("TOPLEFT",6,-6-(index-1)*22); b:SetPoint("TOPRIGHT",-6,-6-(index-1)*22)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    local fs = b:CreateFontString(nil,"OVERLAY",Nexus.LayoutMetrics
        and Nexus.LayoutMetrics.FontObject("normal")
        or "GameFontHighlightSmall")
    fs:SetPoint("LEFT",6,0); fs:SetPoint("RIGHT",-6,0); fs:SetJustifyH("LEFT"); fs:SetText(text)
    -- One line per row; a shortened label is complete in the row tooltip.
    if Nexus.LayoutMetrics then Nexus.LayoutMetrics.OneLineLabel(fs, b, 22) end
    b:SetScript("OnClick", function() (owner or menu):Hide(); onClick() end)
    return b
end

local function HidePostMenus()
    if postWishlistMenu then postWishlistMenu:Hide() end
    if postClassMenu then postClassMenu:Hide() end
end

local function BuildWishlistCandidates()
    return ControllerInstance().PostSourceCandidates()
end

local function WishlistLabel(wl)
    -- sourceKind is the controller's value ("Wishlist" / "Saved Build"); only
    -- its shown label is looked up, any other value is shown as given.
    local sourceKind = (wl and wl.sourceKind) or "Wishlist"
    local kindKey = SOURCE_KIND_KEYS[sourceKind]
    local kind = kindKey and T(kindKey) or DisplayRemoteText(sourceKind, 128, false)
        or T("library.label.source_kind_wishlist")
    local name = wl and DisplayRemoteText(wl.name, 1024, false) or nil
    if not name then name = TF("library.label.source_unnamed", {kind=kind}) end
    -- Stated permanent copies are not part of the 79 ordinary copies.
    local count,permanent=0,0
    for _,e in ipairs((wl and wl.echoes) or {}) do
        local copies=tonumber(e.stacks or e.count) or 1
        if e.locked==true or e.locked==1 then permanent=permanent+copies else count=count+copies end
    end
    if permanent==0 then
        for _,e in ipairs((wl and type(wl.lockedEchoes)=="table" and wl.lockedEchoes) or {}) do permanent=permanent+(tonumber(e.stacks or e.count) or 1) end
    end
    -- The counts a Share of this source would really carry (for example the
    -- saved permanent targets of an editor-made Wishlist). Read-only.
    local controller=ControllerInstance()
    local roles=type(controller.ShareSourceRoles)=="function" and controller.ShareSourceRoles(wl) or nil
    if roles then count,permanent=roles.ordinary,roles.permanent end
    if permanent>0 then
        return TF("library.menu.source_row_locked", {kind=kind, name=name,
            count=Count(count), locked=Count(permanent)})
    end
    return TF("library.menu.source_row", {kind=kind, name=name, count=Count(count)})
end

-- The controller's one sentence for the latest Share, coloured by its state.
local function ShareStatusLine()
    local controller = ControllerInstance()
    if type(controller.ShareStatusText) ~= "function" then return nil end
    local ok, state, text = pcall(controller.ShareStatusText)
    if not ok or type(text) ~= "string" then return nil end
    -- The role counts that this Share carries, so that a lost role is visible.
    local okStatus, s = pcall(controller.ShareStatus)
    if state ~= "refused" and okStatus and type(s) == "table"
        and type(s.ordinaryCopies) == "number" and type(s.permanentCopies) == "number" then
        text = text .. " " .. TF("library.status.share_roles", {
            ordinary=Count(s.ordinaryCopies), locked=Count(s.permanentCopies)})
    end
    local colour = state == "refused" and "|cffff6060"
        or (state == "preparing" or state == "stopped" or state == "saved") and "|cffffc040"
        or "|cff4dff80"
    return colour .. text .. "|r", state
end

-- M7: the detail line shown with Retry Share, from Sync's own record of the
-- stopped Share (CanRetryShare's status) and the current saved Sync mode. It
-- states the refusal and the mode as they are; showing it starts nothing.
function M.RetryStateText(status, mode)
    status = type(status) == "table" and status or {}
    local policy = Nexus.SyncModePolicy
    local reason = type(status.reason) == "string" and status.reason or nil
    -- The raw outcome code and reason decide; only their shown words change.
    local outcome = tostring(status.outcome or "stopped")
    local outcomeKey = SHARE_OUTCOME_KEYS[outcome]
    local why = outcomeKey and T(outcomeKey) or outcome
    if reason and policy and type(policy.IsModeReason) == "function" and policy.IsModeReason(reason) then
        why = TF("library.status.retry_why_mode", {outcome=why})
    elseif reason and reason ~= "" and reason ~= "none" and reason ~= outcome then
        why = TF("library.status.retry_why_reason", {outcome=why,
            reason=ShownReason((reason:gsub("%.+$", "")))})
    end
    local now = mode == "off" and T("library.status.retry_mode_off")
        or mode == "manual" and T("library.status.retry_mode_manual")
        or mode == "automatic" and T("library.status.retry_mode_automatic")
        or T("library.status.retry_mode_unknown")
    return TF("library.status.retry_last_share", {why=why, mode=now})
end

-- The result of the user's own last Share click belongs to the form. A refusal
-- stays there through every ordinary view refresh. Only a legitimate next step
-- replaces it: another Share click, another source or class, or reopening the
-- form. The latest Share of the session is shown when no refusal is held.
local postRefusal
local function SetPostRefusal(text)
    postRefusal = type(text) == "string" and text ~= "" and text or nil
end
local function PostStatusText()
    if postRefusal then return "|cffff6060" .. postRefusal .. "|r" end
    return ShareStatusLine() or ""
end

do
    local pump = viewDiagnostic.pump
    function pump.RenderStatus(onlyChanged)
        local text = PostStatusText()
        if onlyChanged and postPopup._shareStatus:GetText() == text then return false end
        postPopup._shareStatus:SetText(text)
        return true
    end
    function pump.Status(propagate, explicit, onlyChanged)
        if not (postPopup and postPopup:IsShown() and postPopup._shareStatus) then return true end
        local now = type(GetTime) == "function" and GetTime() or 0
        if not explicit and now < pump.statusHoldUntil then return false, "failed" end
        local ok, err = pcall(pump.RenderStatus, onlyChanged)
        if not ok then
            pump.RetainStatus(err)
            if propagate then error(err, 0) end
            -- Repeated retries of one active status error must not evict
            -- unrelated history. Counters and the retry deadline still advance.
            if pump.statusRecordedError ~= virtualStats.lastStatusError then
                pump.RecordError("Community.ShareStatus", err)
                pump.statusRecordedError = virtualStats.lastStatusError
            end
            return false, "failed"
        end
        -- A no-write poll says nothing about a failed setter's recovery.
        if err ~= true then return true end
        virtualStats.lastStatusError = nil
        pump.statusRecordedError = nil
        pump.statusHoldUntil = 0
        return true
    end
end

local function RefreshPostWishlistMenu()
    if not postWishlistMenu then return end
    local menu = postWishlistMenu
    -- The rows live in a list that scrolls with the mouse wheel inside the
    -- menu, so more sources than fit its 300 px never spill below it.
    if not menu._list then
        menu._scroll = CreateFrame("ScrollFrame", nil, menu)
        menu._scroll:SetPoint("TOPLEFT", 0, 0); menu._scroll:SetPoint("BOTTOMRIGHT", 0, 6)
        menu._list = CreateFrame("Frame", nil, menu._scroll)
        menu._list:SetWidth(menu:GetWidth()); menu._scroll:SetScrollChild(menu._list)
        menu._scroll:EnableMouseWheel(true)
        menu._scroll:SetScript("OnMouseWheel", function(self, delta)
            local range = math.max(0, menu._list:GetHeight() - (menu:GetHeight() - 6))
            local offset = (tonumber(self:GetVerticalScroll()) or 0) - (tonumber(delta) or 0) * 22
            self:SetVerticalScroll(math.max(0, math.min(range, offset)))
        end)
    end
    for _, child in ipairs({menu._list:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    menu._scroll:SetVerticalScroll(0)
    local candidates = BuildWishlistCandidates()
    menu._list:SetHeight(12 + math.max(1, #candidates) * 22)
    postWishlistMenu:SetHeight(math.min(300, 12 + math.max(1, #candidates) * 22))
    for i, c in ipairs(candidates) do
        AddMenuButton(menu._list, WishlistLabel(c), function()
            ControllerInstance().SetPostWishlist(c)
            SetPostRefusal(nil)                         -- another source: the refusal was about the earlier one
            postWishlistBtn:SetText(TF("library.button.source_named", {
                name=DisplayRemoteText(c.name, 1024, false) or T("library.value.source_unnamed")}))
            RefreshPostPopupPreview()
        end, i, menu)
    end
    if #candidates == 0 then
        AddMenuButton(menu._list, T("library.menu.no_sources"), function() end, 1, menu)
        postWishlistMenu:SetHeight(40)
    end
end

local function RefreshPostClassMenu()
    if not postClassMenu then return end
    for _, child in ipairs({postClassMenu:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    postClassMenu:SetHeight(12 + #CLASS_PICK_ORDER * 24)
    for i, token in ipairs(CLASS_PICK_ORDER) do
        AddMenuButton(postClassMenu, CLASS_LABEL[token], function()
            ControllerInstance().SetPostClass(token)
            SetPostRefusal(nil)
            local cc = CLASS_COLOR[token] or {1,1,1}
            postClassBtn:SetText(TF("library.button.class_named", {class=CLASS_LABEL[token]}))
            postClassBtn:GetFontString():SetTextColor(cc[1],cc[2],cc[3])
            RefreshPostPopupPreview()
        end, i)
    end
end

local function EnsurePostPopup()
    if postPopup then return postPopup end
    local share = EnsureShareDialog()
    local p = CreateFrame("Frame","NexusPostPopup",UIParent)
    p:SetSize(760, 560)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:EnableMouse(true)
    p._dragHandle = InstallPopupDragHandle(p)
    p:Hide()
    pcall(function() p:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",tile=true,tileSize=32,edgeSize=32,insets={left=11,right=12,top=12,bottom=11}}) end)

    local titleBar = p:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    titleBar:SetPoint("TOP",0,-14); titleBar:SetText(T("library.title.share_form"))
    local close = CreateFrame("Button",nil,p,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-2,-2); close:SetScript("OnClick",function()
        HidePostMenus(); ClearPostDescriptionFocus(); p:Hide()
    end)

    local tl = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); tl:SetPoint("TOPLEFT",16,-38); tl:SetText(T("library.label.share_build_title"))
    postTitleBox = CreateFrame("EditBox",nil,p,"InputBoxTemplate"); postTitleBox:SetSize(330,20); postTitleBox:SetPoint("TOPLEFT",16,-54); postTitleBox:SetAutoFocus(false)
    ConfigureSafeEditableText(postTitleBox, 80, false)
    p._postTitleBox = postTitleBox

    local dl = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); dl:SetPoint("TOPLEFT",16,-88); dl:SetText(T("library.label.share_description"))
    local descBg = CreateFrame("Frame",nil,p); descBg:SetPoint("TOPLEFT",14,-104); descBg:SetSize(334,180)
    pcall(function() descBg:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",tile=true,tileSize=16,edgeSize=12,insets={left=3,right=3,top=3,bottom=3}}); descBg:SetBackdropColor(0,0,0,0.5) end)
    local descScroll = CreateFrame("ScrollFrame","NexusPostDescriptionScroll",descBg,
        "UIPanelScrollFrameTemplate")
    descScroll:SetPoint("TOPLEFT",6,-6)
    descScroll:SetPoint("BOTTOMRIGHT",-24,6)
    postDescBox = CreateFrame("EditBox",nil,descScroll)
    ConfigureDescriptionEdit(postDescBox, descScroll, 286, 168)
    ConfigureSafeEditableText(postDescBox, 2000, true)
    p._postDescScroll = descScroll
    p._postDescBox = postDescBox

    local chooseLabel = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); chooseLabel:SetPoint("TOPLEFT",16,-302); chooseLabel:SetText(T("library.label.share_choose_source"))
    postWishlistBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate"); postWishlistBtn:SetSize(334,26); postWishlistBtn:SetPoint("TOPLEFT",16,-320); postWishlistBtn:SetText(TF("library.button.source_named", {name=T("library.value.source_select")}))
    p._postWishlistBtn = postWishlistBtn
    postWishlistMenu = MakeDropdownMenu(p,334); postWishlistMenu:SetPoint("TOPLEFT",16,-348)
    postWishlistBtn:SetScript("OnClick",function() HidePostMenus(); RefreshPostWishlistMenu(); postWishlistMenu:Show() end)

    postClassBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate"); postClassBtn:SetSize(334,26); postClassBtn:SetPoint("TOPLEFT",16,-360); postClassBtn:SetText(TF("library.button.class_named", {class=T("library.value.class_select")}))
    p._postClassBtn = postClassBtn
    postClassMenu = MakeDropdownMenu(p,334); postClassMenu:SetPoint("TOPLEFT",16,-388)
    postClassBtn:SetScript("OnClick",function() HidePostMenus(); RefreshPostClassMenu(); postClassMenu:Show() end)

    local previewLabel = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); previewLabel:SetPoint("TOPLEFT",380,-38); previewLabel:SetText(T("library.label.share_preview"))
    local previewWishlist = p:CreateFontString(nil,"OVERLAY","GameFontHighlight"); previewWishlist:SetPoint("TOPLEFT",380,-54); previewWishlist:SetSize(350,16); previewWishlist:SetJustifyH("LEFT"); p._previewWishlist=previewWishlist
    local previewClass = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); previewClass:SetPoint("TOPLEFT",380,-74); previewClass:SetSize(350,14); previewClass:SetJustifyH("LEFT"); p._previewClass=previewClass
    local previewSummary = p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); previewSummary:SetPoint("TOPLEFT",380,-92); previewSummary:SetSize(350,14); previewSummary:SetJustifyH("LEFT"); p._previewSummary=previewSummary
    local previewOrBetterNote = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); previewOrBetterNote:SetPoint("TOPLEFT",380,-108); previewOrBetterNote:SetSize(350,28); previewOrBetterNote:SetJustifyH("LEFT"); previewOrBetterNote:SetJustifyV("TOP"); previewOrBetterNote:SetWordWrap(true); previewOrBetterNote:Hide(); p._previewOrBetterNote=previewOrBetterNote
    local previewClip=CreateFrame("Frame",nil,p); previewClip:SetPoint("TOPLEFT",374,-112); previewClip:SetSize(370,390); pcall(function() previewClip:SetClipsChildren(true) end); p._previewClip=previewClip
    local previewScroll=CreateFrame("ScrollFrame",nil,previewClip); previewScroll:SetAllPoints(previewClip); previewScroll:EnableMouseWheel(true); p._previewScroll=previewScroll
    local previewChild=CreateFrame("Frame",nil,previewScroll); previewChild:SetWidth(360); previewChild:SetHeight(1); previewScroll:SetScrollChild(previewChild); p._previewChild=previewChild
    -- One row a notch, between the first and the last row of the preview.
    previewScroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, previewChild:GetHeight() - previewClip:GetHeight())
        local offset = (tonumber(self:GetVerticalScroll()) or 0) - (tonumber(delta) or 0) * 22
        self:SetVerticalScroll(math.max(0, math.min(range, offset)))
    end)
    p._previewRows={}
    for i=1,100 do
        local row=CreateFrame("Frame",nil,previewChild); row:SetSize(355,22)
        local icon=row:CreateTexture(nil,"ARTWORK"); icon:SetSize(20,20); icon:SetPoint("LEFT",0,0); row.icon=icon
        local text=row:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); text:SetPoint("LEFT",26,0); text:SetSize(325,20); text:SetJustifyH("LEFT"); row.text=text; row:Hide(); p._previewRows[i]=row
    end
    local noWishlistNote=p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall"); noWishlistNote:SetPoint("TOPLEFT",380,-112); noWishlistNote:SetSize(350,80); noWishlistNote:SetJustifyH("LEFT"); noWishlistNote:SetJustifyV("TOP"); p._noWishlistNote=noWishlistNote

    local postGoBtn=CreateFrame("Button",nil,p,"UIPanelButtonTemplate"); postGoBtn:SetSize(150,28); postGoBtn:SetPoint("BOTTOM",0,16); postGoBtn:SetText(T("library.button.share_form_submit")); p._postGoBtn=postGoBtn
    postGoBtn:SetScript("OnClick",function()
        local wishlist, class = ControllerInstance().PostDraft()
        if not wishlist or not class then print("|cffff6060Nexus:|r "..T("library.chat.share_needs_source_class")); return end
        local title, description = postTitleBox:_NexusRawText(), postDescBox:_NexusRawText()
        local ok,value,outcome,post=ControllerInstance().PostCurrentWishlist(
            title, description, wishlist, class, postTarget)
        if post then
            post.rawTitle, post.rawDescription = title, description
            HidePostMenus()
            SetPostRefusal(nil)
            share.Confirm(post.target.id, post)
            return
        end
        if not ok then
            -- The form, its draft and its source stay. A retained earlier
            -- Share keeps its own sentence; a refusal states its reason.
            -- The refusal is shown in its display words; the controller's
            -- raw value is what it compares.
            print("|cffff6060Nexus:|r "..tostring(ShownReason(value)))
            SetPostRefusal(not outcome and tostring(ShownReason(value)) or nil)
            viewDiagnostic.pump.Status(true, true)
            return
        end
        SetPostRefusal(nil)
        -- One sentence, from the same owner that the status line reads.
        print("Nexus: "..(ShareStatusLine() or T("library.chat.share_accepted")))
        ClearPostDescriptionFocus(); p:Hide(); M.Refresh()
    end)
    -- The open form follows its Share by itself: queued -> sent, a retry, a
    -- terminal stop. A passive read twice a second, only while the form is
    -- shown; it does not depend on the Community window, a view refresh, Sync
    -- housekeeping or a receive window.
    local statusElapsed=0
    local function OnPostStatusUpdate(_,elapsed)
        statusElapsed=statusElapsed+(tonumber(elapsed) or 0)
        if statusElapsed<0.5 then return end
        statusElapsed=0
        viewDiagnostic.pump.Status(false, false, true)
    end
    p:SetScript("OnUpdate", OnPostStatusUpdate)
    p:HookScript("OnHide", function(self)
        postTarget = nil
        share.Retire(true)
        self:SetScript("OnUpdate", nil)
        statusElapsed = 0
    end)
    p:HookScript("OnShow", function(self)
        self:SetScript("OnUpdate", OnPostStatusUpdate)
    end)
    local shareStatus=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); shareStatus:SetPoint("TOPLEFT",16,-396); shareStatus:SetSize(334,96); shareStatus:SetJustifyH("LEFT"); shareStatus:SetJustifyV("TOP"); p._shareStatus=shareStatus
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplyFontTree then
        Nexus.LayoutMetrics.ApplyFontTree(p,"normal")
    end
    postPopup=p; return p
end

local function EchoDisplayName(spellId)
    return ControllerInstance().EchoDisplayName(spellId)
end

RefreshPostPopupPreview = function()
    if not postPopup or not postPopup:IsShown() then return end
    viewDiagnostic.pump.Status(true, true)
    local wl, selectedClass = ControllerInstance().PostDraft()
    postTarget = ControllerInstance().SavedPostTarget(wl, selectedClass)
    RenderPostButton()
    local echoes = ControllerInstance().WishlistEchoes(wl)
    if not wl or not echoes or #echoes==0 then
        for _,row in ipairs(postPopup._previewRows or {}) do row:Hide() end
        postPopup._noWishlistNote:SetText("|cffff6060"..T("library.status.share_no_source").."|r\n\n"..T("library.body.share_choose_source"))
        postPopup._noWishlistNote:Show(); postPopup._previewWishlist:SetText(""); postPopup._previewSummary:SetText(""); postPopup._previewClass:SetText(""); if postPopup._previewOrBetterNote then postPopup._previewOrBetterNote:SetText(""); postPopup._previewOrBetterNote:Hide() end; postPopup._postGoBtn:Disable(); return
    end
    postPopup._noWishlistNote:Hide()
    SeedPostFields(wl)
    local wishlistName = DisplayRemoteText(wl.name, 1024, false)
        or T("library.value.unnamed_wishlist")
    local classToken=selectedClass or ControllerInstance().InferBuildClass(echoes) or ""
    postPopup._previewWishlist:SetText("|cffffd200"..wishlistName.."|r")
    -- The rows and role counts that a Share of this source carries. The
    -- permanent rows of an editor-made Wishlist are not in its server copy.
    local roles, rolesWhy = nil, nil
    if type(ControllerInstance().ShareSourceRoles) == "function" then
        roles, rolesWhy = ControllerInstance().ShareSourceRoles(wl)
    end
    if roles then
        postPopup._previewSummary:SetText("|cff888888"..TF("library.status.share_preview_roles", {
            ordinary=Count(roles.ordinary), locked=Count(roles.permanent)}).."|r")
        -- The settled lists, not the raw source rows: on the >79 path the
        -- source rows also contain the copies that become permanent.
        local shown = {}
        for _, e in ipairs(roles.ordinaryEchoes or {}) do
            shown[#shown + 1] = {spellId=e.spellId, stacks=e.stacks}
        end
        for _, e in ipairs(roles.lockedEchoes or {}) do
            shown[#shown + 1] = {spellId=e.spellId, stacks=e.stacks, locked=true}
        end
        echoes = shown
    else
        postPopup._previewSummary:SetText("|cffff6060"..T("library.status.share_roles_unsettled").."|r")
    end
    if postPopup._previewOrBetterNote and postPopup._previewClip then
        if roles and roles.orBetterDropped then
            postPopup._previewOrBetterNote:SetText("|cffffb040"..T("library.status.share_or_better_omitted").."|r")
            postPopup._previewOrBetterNote:Show()
            postPopup._previewClip:ClearAllPoints()
            postPopup._previewClip:SetPoint("TOPLEFT",374,-142)
            postPopup._previewClip:SetSize(370,360)
        else
            postPopup._previewOrBetterNote:SetText("")
            postPopup._previewOrBetterNote:Hide()
            postPopup._previewClip:ClearAllPoints()
            postPopup._previewClip:SetPoint("TOPLEFT",374,-112)
            postPopup._previewClip:SetSize(370,390)
        end
    end
    local cc=CLASS_COLOR[(classToken or ""):upper()] or {1,1,1}; postPopup._previewClass:SetTextColor(cc[1],cc[2],cc[3]); postPopup._previewClass:SetText(TF("library.label.share_posting_as", {class=CLASS_LABEL[(classToken or ""):upper()] or classToken or T("library.value.class_select")}))
    local child=postPopup._previewChild
    for i,row in ipairs(postPopup._previewRows or {}) do
        local e=echoes[i]
        if e then row:ClearAllPoints(); row:SetPoint("TOPLEFT",child,"TOPLEFT",0,-(i-1)*22); row.icon:SetTexture(SpellIcon(e.spellId)); local stacks=tonumber(e.stacks) or 1; local suffix=(stacks>1 and ("  x"..stacks) or "")..((e.locked==true or e.locked==1) and ("  "..T("library.label.preview_locked_suffix")) or ""); row.text:SetText(string.format("%02d. %s%s",i,EchoDisplayName(e.spellId),suffix)); row:Show() else row:Hide() end
    end
    child:SetHeight(math.max(1,#echoes*22)); pcall(function() postPopup._previewScroll:SetVerticalScroll(0) end)
end

function M.ShowPostBuild()
    EnsurePostPopup()
    if postPopup:IsShown() then
        HidePostMenus(); ClearPostDescriptionFocus(); postPopup:Hide(); return
    end
    SetPostRefusal(nil)                                 -- reopening the form is a new start
    local candidates=BuildWishlistCandidates(); local wl=candidates[1]
    -- Saved Builds belong to this character. Only infer a Wishlist's class.
    local selectedClass = wl and wl.sourceKind == "Saved Build" and ""
        or ControllerInstance().InferBuildClass(ControllerInstance().WishlistEchoes(wl) or {}) or ""
    if selectedClass == "" and UnitClass then
        local _, classToken = UnitClass("player")
        selectedClass = (classToken and classToken ~= "UNKNOWN") and tostring(classToken) or ""
    end
    -- A Share whose local save failed gives its approved draft back unchanged.
    local failedTitle, failedDescription, failedSource, failedClass
    if type(ControllerInstance().FailedShareDraft) == "function" then
        failedTitle, failedDescription, failedSource, failedClass =
            ControllerInstance().FailedShareDraft()
    end
    if failedTitle then
        wl, selectedClass = failedSource or wl, failedClass or selectedClass
    end
    ControllerInstance().BeginPostDraft(wl, selectedClass)
    seedTitle = postTitleBox:_NexusSetRawText(failedTitle or "")
    seedDescription = postDescBox:_NexusSetRawText(failedDescription or "")
    if failedTitle then seedTitle, seedDescription = nil, nil end
    postDescBox:SetCursorPosition(0)
    postPopup._postDescScroll:SetVerticalScroll(0)
    local displayWishlistName = wl and DisplayRemoteText(
        wl.name, 1024, false) or nil
    postWishlistBtn:SetText(TF("library.button.source_named", {name=displayWishlistName
        or T("library.value.source_select")}))
    if selectedClass ~= "" then
        local cc = CLASS_COLOR[selectedClass:upper()] or {1,1,1}
        postClassBtn:SetText(TF("library.button.class_named", {class=CLASS_LABEL[selectedClass:upper()] or selectedClass}))
        pcall(function() postClassBtn:GetFontString():SetTextColor(cc[1],cc[2],cc[3]) end)
    else
        postClassBtn:SetText(TF("library.button.class_named", {class=T("library.value.class_select")}))
    end
    postPopup:ClearAllPoints(); postPopup:SetPoint("CENTER"); postPopup:Show(); RefreshPostPopupPreview()
end

function M.TogglePostPopup(anchor) M.ShowPostBuild() end

------------------------------------------------------------------------
-- Edit popup
------------------------------------------------------------------------

local editEchoBtn, editLockText

local function EnsureEditPopup()
    if editPopup then return editPopup end
    local p = CreateFrame("Frame","NexusEditPopup",UIParent)
    p:SetSize(360,282); p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:EnableMouse(true); p:Hide()
    p._dragHandle = InstallPopupDragHandle(p)

    local title = p:CreateFontString(nil,"OVERLAY","GameFontNormal")
    title:SetPoint("TOP",0,-12); title:SetText(T("library.title.edit_form"))

    local close = CreateFrame("Button",nil,p,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-2,-2); close:SetScript("OnClick",function()
        ClearEditDescriptionFocus()
        p:Hide()
        ControllerInstance().ClearEditDraft()
    end)

    local tl = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    tl:SetPoint("TOPLEFT",16,-36); tl:SetText(T("library.label.edit_title"))
    editTitleBox = CreateFrame("EditBox",nil,p,"InputBoxTemplate")
    editTitleBox:SetSize(310,20); editTitleBox:SetPoint("TOPLEFT",20,-52); editTitleBox:SetAutoFocus(false)
    ConfigureSafeEditableText(editTitleBox, 80, false)
    p._editTitleBox = editTitleBox

    local dl = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    dl:SetPoint("TOPLEFT",16,-80); dl:SetText(T("library.label.edit_description"))
    local descBg = CreateFrame("Frame",nil,p)
    descBg:SetPoint("TOPLEFT",18,-96); descBg:SetSize(324,86)
    pcall(function()
        descBg:SetBackdrop({ bgFile="Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
            tile=true,tileSize=16,edgeSize=12, insets={left=3,right=3,top=3,bottom=3} })
        descBg:SetBackdropColor(0,0,0,0.5)
    end)
    local descScroll = CreateFrame("ScrollFrame","NexusEditDescriptionScroll",descBg,
        "UIPanelScrollFrameTemplate")
    descScroll:SetPoint("TOPLEFT",6,-6)
    descScroll:SetPoint("BOTTOMRIGHT",-24,6)
    editDescBox = CreateFrame("EditBox",nil,descScroll)
    ConfigureDescriptionEdit(editDescBox, descScroll, 278, 74)
    ConfigureSafeEditableText(editDescBox, 2000, true)
    p._editDescScroll = descScroll
    p._editDescBox = editDescBox

    editLockText = p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    editLockText:SetPoint("TOPLEFT",18,-190)
    -- Up to three lines of a 16 px face, above the action row.
    editLockText:SetSize(324,52)
    editLockText:SetJustifyH("LEFT")
    editLockText:SetJustifyV("TOP")
    p._editLockText = editLockText

    editEchoBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    -- The two actions stay 10 px apart (they used to overlap by 4 px).
    editEchoBtn:SetSize(202,22)
    editEchoBtn:SetPoint("BOTTOMLEFT",18,16)
    editEchoBtn:SetText(T("library.button.edit_use_active_wishlist"))
    p._editEchoBtn = editEchoBtn
    editEchoBtn:SetScript("OnClick",function()
        local draft = ControllerInstance().EditDraft()
        if not draft then return end
        local droppedOrBetter = type(ControllerInstance().ActiveWishlistHasOrBetter) == "function"
            and ControllerInstance().ActiveWishlistHasOrBetter() or false
        local ok, result = ControllerInstance().UpdateFromWishlist(draft.id)
        if ok then
            print("|cff4dff80Nexus:|r "..TF("library.chat.edit_echoes_replaced", {count=Count(result)}))
            if droppedOrBetter then
                print("|cffff9040Nexus:|r "..T("library.status.share_or_better_omitted"))
            end
            ControllerInstance().ClearEditDraft()
            ClearEditDescriptionFocus(); p:Hide(); M.Refresh()
        else
            print("|cffff6060Nexus:|r " .. tostring(ShownReason(result)))
        end
    end)

    local saveBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    saveBtn:SetSize(112,22); saveBtn:SetPoint("BOTTOMRIGHT",-18,16); saveBtn:SetText(T("library.button.edit_save_details"))
    p._saveBtn = saveBtn
    saveBtn:SetScript("OnClick",function()
        local description = editDescBox:_NexusRawText()
        -- A stored description the box could not seed is unchanged while the
        -- box stays empty: no description is submitted and the stored one is
        -- kept. Text the owner types replaces it under the usual rules.
        if p._nexusDescriptionUnseeded and description == "" then
            description = nil
        end
        if not ControllerInstance().UpdateEditDraft(
            editTitleBox:_NexusRawText(), description) then return end
        local ok, err, outcome = ControllerInstance().CommitEditDraft()
        if ok then print("|cff4dff80Nexus:|r " .. tostring(outcome and outcome.message or T("library.chat.edit_saved_locally"))); ClearEditDescriptionFocus(); p:Hide(); M.Refresh()
        else print("|cffff6060Nexus:|r "..tostring(ShownReason(err))) end
    end)
    pcall(function()
        p:SetBackdrop({ bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",
            tile=true,tileSize=32,edgeSize=32, insets={left=11,right=12,top=12,bottom=11} })
    end)
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplyFontTree then
        Nexus.LayoutMetrics.ApplyFontTree(p,"normal")
    end
    editPopup = p; return p
end

function M.ToggleEditPopup(id)
    EnsureEditPopup()
    if editPopup:IsShown() then
        ClearEditDescriptionFocus()
        editPopup:Hide()
        ControllerInstance().ClearEditDraft()
        return
    end
    local prepared = ControllerInstance().PrepareEditDraft(id)
    if not prepared then return end
    -- Retain the established frame projection for compatibility; the
    -- controller draft remains the sole authoritative edit-session state.
    editPopup._editingId = id
    if prepared.locked then
        editEchoBtn:Disable()
        editLockText:SetText("|cffffd200"..T("library.status.echo_list_read_only").."|r "..T("library.note.edit_share_new_for_echoes"))
    else
        editEchoBtn:Enable()
        editLockText:SetText(T("library.note.edit_can_replace_echoes"))
    end
    editTitleBox:_NexusSetRawText(prepared.title)
    editTitleBox:HighlightText(0, 0)
    -- The box holds 2000 bytes; a longer stored description is not seeded.
    editPopup._nexusDescriptionUnseeded = editDescBox:_NexusSetRawText(
        prepared.description) == nil and prepared.description ~= "" or nil
    editDescBox:SetCursorPosition(#editDescBox:GetText())
    editPopup._editDescScroll:SetVerticalScroll(0)
    editPopup:ClearAllPoints(); editPopup:SetPoint("CENTER")
    editPopup:Show()
    if editPopup._nexusDescriptionUnseeded then
        print("|cffffd200Nexus:|r "..T("library.chat.edit_description_unseeded"))
    end
end

local function EnsureDetailPanel(parent)
    if detailPanel then return detailPanel end
    local p = CreateFrame("Frame", nil, parent)
    -- The selected build, when it is the one this panel shows. After a
    -- refresh that failed the panel still shows the earlier build: its
    -- buttons then act on nothing, as Save Link does.
    local function ShownSelected()
        local selected = SelectedId()
        if selected ~= nil and p._nexusShownId == selected then return selected end
        return nil
    end
    p:SetSize(500, 570)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", 520, -60)
    p:SetFrameLevel(parent:GetFrameLevel() + 2)
    p:Hide()

    pcall(function()
        p:SetBackdrop({
            bgFile="Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
            tile=true, tileSize=16, edgeSize=12,
            insets={left=3,right=3,top=3,bottom=3},
        })
        p:SetBackdropColor(0,0,0,0.9)
    end)

    p.classIcon = p:CreateTexture(nil,"ARTWORK")
    p.classIcon:SetSize(34,34)
    p.classIcon:SetPoint("TOPLEFT",10,-10)
    p.classIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")

    p.title = p:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    p.title:SetPoint("TOPLEFT",p.classIcon,"TOPRIGHT",8,-1)
    p.title:SetSize(390,20)
    p.title:SetJustifyH("LEFT")

    p.closeBtn = CreateFrame("Button", nil, p, "UIPanelCloseButton")
    p.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    p.closeBtn:SetScript("OnClick", function()
        ControllerInstance().ClearSelection()
        M.Refresh()
    end)

    p.author = p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.author:SetPoint("TOPLEFT",p.title,"BOTTOMLEFT",0,-2)
    p.author:SetSize(350,12)
    p.author:SetJustifyH("LEFT")

    -- The title and byline keep one line each; a shortened one is read in
    -- full from this tooltip.
    p.headerHit = CreateFrame("Frame", nil, p)
    p.headerHit:SetPoint("TOPLEFT", p.title, "TOPLEFT")
    p.headerHit:SetPoint("BOTTOMRIGHT", p.author, "BOTTOMRIGHT")
    p.headerHit:EnableMouse(true)
    p.headerHit:SetScript("OnEnter", function(self)
        local title, author = p.title:GetText(), p.author:GetText()
        local metrics = Nexus.LayoutMetrics
        if not (metrics and (metrics.Shortened(p.title)
            or metrics.Shortened(p.author))) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(tostring(title or ""), 1, 0.82, 0, true)
        GameTooltip:AddLine(tostring(author or ""), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    p.headerHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Everything between the header and the action row scrolls in a
    -- measured body (LayoutDetailPanel), so a short responsive panel keeps
    -- the records and the Details! note inside it.
    local bodyScroll = CreateFrame("ScrollFrame", "NexusCommunityDetailScroll", p,
        "UIPanelScrollFrameTemplate")
    bodyScroll.scrollBarHideable = 1
    local body = CreateFrame("Frame", nil, bodyScroll)
    body:SetSize(440, 1)
    bodyScroll:SetScrollChild(body)
    p.bodyScroll, p.body = bodyScroll, body

    p.desc = body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.desc:SetSize(350,50)
    p.desc:SetJustifyH("LEFT")
    p.desc:SetJustifyV("TOP")

    -- "Build Link" — a copyable URL field. The admin (or original author)
    -- can paste a URL (a page for Vook's Addon, video, sim link, etc.) and viewers
    -- get a box they can copy out in one click. Field is hidden when empty.
    local linkLabel = body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    linkLabel:SetText("|cff888888"..T("library.label.discord_link").."|r")
    p.linkLabel = linkLabel

    local linkBox = CreateFrame("EditBox",nil,body,"InputBoxTemplate")
    linkBox:SetSize(382,18)
    linkBox:SetAutoFocus(false)
    ConfigureSafeEditableText(linkBox, 2048, true)
    linkBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    linkBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if p.linkSaveBtn and p.linkSaveBtn:IsShown() then p.linkSaveBtn:Click() end
    end)
    -- Make the link reliably copyable on 3.3.5: click focuses and selects all.
    linkBox:SetScript("OnMouseUp", function(self)
        self:SetFocus()
        pcall(function() self:HighlightText() end)
    end)
    linkBox:SetScript("OnEditFocusGained", function(self)
        pcall(function() self:HighlightText() end)
    end)
    p.linkBox = linkBox

    -- Owner-only Save button for the link
    local linkSaveBtn = CreateFrame("Button",nil,body,"UIPanelButtonTemplate")
    linkSaveBtn:SetSize(72,18)
    linkSaveBtn:SetPoint("LEFT",linkBox,"RIGHT",8,0)
    linkSaveBtn:SetText(T("library.button.save_link"))
    linkSaveBtn:SetScript("OnClick", function()
        local link = linkBox:_NexusRawText():gsub("^%s+",""):gsub("%s+$","")
        local selected = SelectedId()
        if linkBox._nexusBoundBuildId ~= selected then return end
        local build = selected and LoadBuild(selected)
        if not build or not IsOwnBuild(build) then return end
        local ok, err, outcome = EditBuild(
            selected, build.title, build.description, link)
        if ok then
            print("|cff4dff80Nexus:|r " .. tostring(outcome and outcome.message or T("library.chat.edit_saved_locally")))
            M.Refresh()
        else
            print("|cffff6060Nexus:|r " .. tostring(ShownReason(err)))
        end
    end)
    linkSaveBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.save_link_title"),0.9,0.9,0.9,true)
        GameTooltip:AddLine(T("library.tooltip.save_link_copy_hint"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    linkSaveBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.linkSaveBtn = linkSaveBtn

    p.echoLabel = body:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    p.echoLabel:SetText(T("library.label.detail_echoes"))

    -- Locked echo row (permanent baseline): six icons; the label counts any
    -- further locked rows
    p.lockedLabel = body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.lockedLabel:SetText(T("library.label.detail_locked_echoes"))

    p.lockedIcons = {}
    for i = 1, 6 do
        local ic = body:CreateTexture(nil,"ARTWORK")
        ic:SetSize(ECHO_ICON_SIZE+4, ECHO_ICON_SIZE+4)
        ic:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        ic:Hide()
        p.lockedIcons[i] = ic
    end

    -- echo icon grid: up to 80 icons, as many columns as the body width holds
    p.echoIcons = {}
    for i = 1, 80 do
        local ic = body:CreateTexture(nil,"ARTWORK")
        ic:SetSize(ECHO_ICON_SIZE, ECHO_ICON_SIZE)
        ic:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        ic:Hide()
        p.echoIcons[i] = ic
    end

    p.missingText = body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.missingText:SetSize(470,14)
    p.missingText:SetJustifyH("LEFT")
    p.missingText:SetJustifyV("TOP")

    -- Compact record summary. Full rankings live in the dedicated Leaderboard.
    p.recordsTitle = body:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    p.recordsTitle:SetJustifyH("LEFT")
    p.recordsTitle:SetText(T("library.heading.best_records"))

    p.dummyRecord = body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.dummyRecord:SetSize(470,16)
    p.dummyRecord:SetJustifyH("LEFT")
    p.dummyRecord:SetJustifyV("TOP")

    p.lkRecord = body:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.lkRecord:SetSize(470,16)
    p.lkRecord:SetJustifyH("LEFT")
    p.lkRecord:SetJustifyV("TOP")

    -- Legacy row widgets are retained but hidden for saved UI compatibility.
    -- DPS section: Training Dummy
    local dummyHeader = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    dummyHeader:SetPoint("TOPLEFT",10,-302)
    dummyHeader:SetText("|cffffd200Training Dummy - Best DPS|r")

    p.lbDummyRows = {}
    for i = 1, 5 do
        local row = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        row:SetPoint("TOPLEFT",10,-318-(i-1)*16)
        row:SetSize(440,14); row:SetJustifyH("LEFT"); row:Hide()
        p.lbDummyRows[i] = row
    end
    p.lbDummyEmpty = p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.lbDummyEmpty:SetPoint("TOPLEFT",10,-318)
    p.lbDummyEmpty:SetSize(440,14)
    p.lbDummyEmpty:SetText("|cff666666No recorded DPS yet -- hit a training dummy|r")

    p.lbDummyPersonal = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.lbDummyPersonal:SetPoint("TOPLEFT",10,-402)
    p.lbDummyPersonal:SetSize(440,14); p.lbDummyPersonal:SetJustifyH("LEFT")
    p.lbDummyPersonal:Hide()

    -- DPS section: Lich King
    local lkHeader = p:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    lkHeader:SetPoint("TOPLEFT",10,-422)
    lkHeader:SetText("|cffffd200Lich King - Best DPS|r")

    p.lbLKRows = {}
    for i = 1, 5 do
        local row = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        row:SetPoint("TOPLEFT",10,-438-(i-1)*16)
        row:SetSize(440,14); row:SetJustifyH("LEFT"); row:Hide()
        p.lbLKRows[i] = row
    end
    p.lbLKEmpty = p:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.lbLKEmpty:SetPoint("TOPLEFT",10,-438)
    p.lbLKEmpty:SetSize(440,14)
    p.lbLKEmpty:SetText("|cff666666No Lich King results yet|r")

    p.lbLKPersonal = p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    p.lbLKPersonal:SetPoint("TOPLEFT",10,-522)
    p.lbLKPersonal:SetSize(440,14); p.lbLKPersonal:SetJustifyH("LEFT")
    p.lbLKPersonal:Hide()

    dummyHeader:Hide()
    lkHeader:Hide()
    p.lbDummyEmpty:Hide()
    p.lbDummyPersonal:Hide()
    p.lbLKEmpty:Hide()
    p.lbLKPersonal:Hide()
    for _, row in ipairs(p.lbDummyRows) do row:Hide() end
    for _, row in ipairs(p.lbLKRows) do row:Hide() end

    -- Details! availability note (shown once at bottom if not installed)
    p.detailsNote = body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.detailsNote:SetSize(470,12)
    p.detailsNote:SetJustifyH("LEFT")
    p.detailsNote:SetJustifyV("TOP")
    p.detailsNote:SetText("|cff666666"..T("library.note.install_details").."|r")

    p.editState = body:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    p.editState:SetSize(470,26)
    p.editState:SetJustifyH("LEFT")
    p.editState:SetJustifyV("TOP")
    p.editState:Hide()

    -- buttons row
    -- Single consolidated action for the common case: opens the build as a
    -- draft in the Wishlist Editor (name pre-filled from the build's title)
    -- instead of applying immediately -- WishlistEditor.OpenForCandidate ->
    -- LoadPendingEchoes already knows how to split a build's Echoes into
    -- normal picks vs. designed locked slots (using each echo's `locked`
    -- flag). b.echoes' own flags aren't always reliable ground truth though
    -- (see the OnClick handler below), so this resolves against the DPS
    -- record's own lockedEchoes first, same as the display just above it --
    -- carrying locked-Echo intent over whether the source was another
    -- player's build or your own. It only ever makes a draft: a mirror of
    -- your OWN server Saved Build hides it and offers Share as a separate,
    -- confirmed action instead (p.shareBtn below).
    p.lockBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    p.lockBtn:SetSize(130,22)
    p.lockBtn:SetPoint("BOTTOMLEFT",8,8)
    p.lockBtn:SetText(T("library.button.copy_into_editor"))
    p.lockBtn:SetScript("OnClick", function()
        local selected = ShownSelected()
        if not selected then return end
        local projection = EnsureCommunityProjection()
        local detail = projection
            and projection.Detail(selected, ProjectionContext()) or nil
        local b = detail and detail.build or nil
        if not b then
            print("|cffff6060Nexus:|r "..T("library.chat.copy_unavailable_arriving"))
            return
        end
        -- Copy never shares. A mirror's Share is p.shareBtn and its confirmation.
        if IsSavedMirror(b) then return end
        if type(b.echoes) ~= "table" or #b.echoes == 0 then
            ControllerInstance().RequestLoadout(selected)
            print("|cff7fd5ffNexus:|r "..T("library.chat.build_still_syncing"))
            return
        end
        if Nexus.WishlistEditor and Nexus.WishlistEditor.OpenForCandidate then
            local candidate, candidateReason = BuildCandidateEvidence(b)
            if not candidate then
                print("|cffff6060Nexus:|r "..TF("library.chat.copy_unavailable_reason", {
                    reason=tostring(ShownReason(candidateReason))}))
                return
            end
            local validated, validationReason =
                CandidateEvidence.Validate(candidate)
            if not validated then
                print("|cffff6060Nexus:|r "..TF("library.chat.copy_unavailable_reason", {
                    reason=tostring(ShownReason(validationReason))}))
                return
            end
            local opened = Nexus.WishlistEditor.OpenForCandidate(validated)
            if opened ~= false then parent:Hide() else M.Refresh() end
        end
    end)
    p.lockBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.copy_title"),0.9,0.9,0.9,true)
        -- Two hover lines of one English sentence: one key each, as shown.
        GameTooltip:AddLine(T("library.tooltip.copy_opens_draft"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("library.tooltip.copy_locked_slots"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("library.tooltip.copy_draft_only"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    p.lockBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    p.editBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    p.editBtn:SetSize(96,22)
    p.editBtn:SetPoint("LEFT",p.lockBtn,"RIGHT",6,0)
    p.editBtn:SetText(T("library.button.edit_build"))
    p.editBtn:SetScript("OnClick", function()
        local selected = ShownSelected()
        if selected then M.ToggleEditPopup(selected) end
    end)

    p.retryShareBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    p.retryShareBtn:SetSize(130,22)
    p.retryShareBtn:SetPoint("BOTTOMLEFT",8,8)
    p.retryShareBtn:SetText(T("library.button.retry_share"))
    p.retryShareBtn:Hide()
    p.retryShareBtn:SetScript("OnClick", function(self)
        if self._nexusRetryConsumed then return end
        local selected = ShownSelected()
        if not selected then return end
        self._nexusRetryConsumed = true
        self:Disable()
        local controller = ControllerInstance()
        local ok, why, outcome
        if type(controller.RetryShare) == "function" then
            -- The context this Retry was shown in (see the detail refresh):
            -- a click after the player, saved data or catalog changed queues
            -- nothing.
            ok, why, outcome = controller.RetryShare(selected, self._nexusRetryContext)
        else
            ok, why = false, "not retryable"
        end
        outcome = type(outcome) == "table" and outcome or {}
        local build = LoadBuild(selected)
        local name = "'" .. tostring(build and (build.displayTitle or DisplayRemoteText(
            build.title or T("library.value.this_build"), 1024, false)) or T("library.value.this_build")) .. "'"
        local policy = Nexus.SyncModePolicy
        if ok and outcome.retryPending then
            print("|cffffc040Nexus:|r " .. TF("library.chat.retry_waiting", {name=name}))
        elseif ok then
            print("|cff4dff80Nexus:|r " .. TF("library.chat.retry_queued", {name=name}))
        else
            -- The saved mode's own refusal is stated as it is (the existing
            -- CanRetryShare/mode rules; showing it enables nothing).
            if policy and type(policy.IsModeReason) == "function" and policy.IsModeReason(why) then
                print("|cffffc040Nexus:|r " .. TF("library.chat.retry_mode_refused", {name=name,
                    reason=tostring(ShownReason(why))}))
            else
                print("|cffff6060Nexus:|r " .. TF("library.chat.retry_failed", {name=name,
                    reason=tostring(ShownReason((tostring(why or "not retryable"):gsub("%.+$", ""))))}))
            end
            self._nexusRetryConsumed = false
            M.Refresh()
        end
    end)
    p.retryShareBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.retry_title"),0.9,0.9,0.9,true)
        GameTooltip:AddLine(T("library.tooltip.retry_click_only"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("library.tooltip.retry_mode_decides"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    p.retryShareBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    p.deleteBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    p.deleteBtn:SetSize(104,22)
    p.deleteBtn:SetPoint("BOTTOMRIGHT",-8,8)
    p.deleteBtn:SetText(T("library.button.delete"))
    p.deleteBtn:SetScript("OnClick", function()
        local selected = ShownSelected()
        local build = selected and LoadBuild(selected)
        if build and IsOwnBuild(build) then
            local displayTitle = build.displayTitle or DisplayRemoteText(
                build.title or T("library.value.this_build"), 1024, false) or T("library.value.this_build")
            LocalizePopup("NEXUS_STOP_SHARING_BUILD")
            StaticPopup_Show("NEXUS_STOP_SHARING_BUILD",
                displayTitle, nil, {id=selected})
        elseif selected then
            local ok, err = DeleteBuild(selected)
            if not ok then print("|cffff6060Nexus:|r " .. tostring(ShownReason(err))) end
            M.Refresh()
        end
    end)

    local share = EnsureShareDialog()
    parent:HookScript("OnHide", function() share.Retire(false) end)
    p.shareBtn = CreateFrame("Button",nil,p,"UIPanelButtonTemplate")
    p.shareBtn:SetSize(130,22)
    p.shareBtn:SetPoint("BOTTOMRIGHT",-8,8)
    p.shareBtn:SetText(T("library.button.share_saved_build"))
    p.shareBtn:Hide()
    p.shareBtn:SetScript("OnClick", function() share.Confirm(ShownSelected()) end)
    p.shareBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.share_saved_title"),0.9,0.9,0.9,true)
        GameTooltip:AddLine(T("library.tooltip.share_saved_body"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("library.tooltip.share_saved_not_copy"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    p.shareBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    parent._detailPanel = p
    detailPanel = p
    -- Drawn in the client's own font objects: a Russian session draws it in
    -- the bundled face instead (LayoutMetrics.ApplySessionFace: nothing is read
    -- or changed in any other language).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(p) end
    return p
end

-- The form and Library can open and close independently. Only the latest
-- confirmation is live, and only while its own window stays open.
local shareDialog
EnsureShareDialog = function()
    if shareDialog then return shareDialog end
    local share = {}
    local approver, approvedPost
    local function ClearApproval()
        approver._nexusShareApproval = nil
        approver, approvedPost = nil, nil
    end

    local function ShareIdentity(id)
        local build, listing, title, description = ControllerInstance().SavedShareDetails(id)
        if not build then return nil end
        local parts = {CandidatePart(build.id), CandidatePart(build.ownerKey),
            CandidatePart(build.title),
            CandidatePart(build.userDescription or build.description),
            CandidatePart(title), CandidatePart(description),
            CandidatePart(listing and listing.id), CandidatePart(listing and listing.lastModified),
            CandidatePart(listing and listing.title), CandidatePart(listing and listing.description),
            CandidatePart(listing and listing.link)}
        for _, list in ipairs({build.echoes, build.lockedEchoes}) do
            parts[#parts + 1] = "#"
            for _, e in ipairs(type(list) == "table" and list or {}) do
                parts[#parts + 1] = CandidatePart(e.spellId or e.id)
                    .. CandidatePart(e.quality)
                    .. CandidatePart(e.stacks or e.count or 1)
                    .. CandidatePart(e.locked == true)
            end
        end
        return table.concat(parts, "|"), listing, title
    end

    local function ConfirmedShare(data)
        if type(data) ~= "table" or data.id == nil or data.used then return end
        data.used = true
        local id = data.id
        if pendingUploads[id] then return end
        local displayTitle = tostring(data.title or T("library.value.saved_build"))
        if data.retired or not approver or approver._nexusShareApproval ~= data then
            print("|cffffc040Nexus:|r " .. TF("library.chat.share_cancelled_retired", {name=displayTitle}))
            viewDiagnostic.pump.Refresh(false, false)
            return
        end
        local post = approvedPost
        ClearApproval()
        if post and not SamePost(post) or not post and not frame:IsShown()
            or ShareIdentity(id) ~= data.identity then
            print("|cffffc040Nexus:|r " .. TF("library.chat.share_cancelled_changed", {name=displayTitle}))
            -- The cancellation is final before display work. As the synchronous
            -- Finish, its explicit refresh keeps a display failure in the view
            -- ledger instead of rethrowing it through the confirmation.
            viewDiagnostic.pump.Refresh(false, false)
            return
        end
        local operation = {id=id,done=false}
        -- `admission` is the controller's actual queue result for the saved
        -- listing: queued (not sent), or the final refusal and its reason.
        local function Finish(ok, value, ticket, admission)
            if operation.done then return end
            if ticket and (pendingUploads[id] ~= operation
                or operation.ticket ~= ticket) then return end
            operation.done = true
            if pendingUploads[id] == operation then pendingUploads[id] = nil end
            if ok then
                local policy = Nexus.SyncModePolicy
                local reason = type(admission) == "table" and admission.queueReason or nil
                -- The listing's DPS-best hand-off is admitted on its own; a
                -- refusal of the summary says nothing about it.
                local linked = type(admission) == "table" and admission.linkedDps or nil
                local linkedText = linked == "queued"
                    and " " .. T("library.chat.share_linked_dps_queued")
                    or linked == "unknown" and " " .. T("library.chat.share_linked_dps_unknown")
                    or ""
                if type(admission) ~= "table" then
                    -- A completion that reports no queue result claims none.
                    print("|cff4dff80Nexus:|r " .. TF("library.chat.share_saved_unreported", {name=displayTitle}))
                elseif admission.queueAdmitted == true then
                    print("|cff4dff80Nexus:|r " .. TF("library.chat.share_saved_queued", {name=displayTitle})
                        .. linkedText)
                elseif policy and type(policy.Text) == "function"
                    and reason ~= nil and reason == policy.Text("off") then
                    print("|cffffc040Nexus:|r " .. TF("library.chat.share_saved_mode_off", {name=displayTitle}) .. linkedText)
                else
                    print("|cffffc040Nexus:|r " .. TF("library.chat.share_saved_not_queued", {name=displayTitle,
                        reason=tostring(ShownReason((tostring(reason or "Sync unavailable"):gsub("%.+$", ""))))})
                        .. linkedText)
                end
            else
                local busy = value == "ROOT_MUTATION_PENDING" or value == "ROOT_ADMISSION_PENDING"
                    or value == "MAINTENANCE_ACTIVE"
                local reason = busy and T("library.error.stop_sharing_catalog_preparing")
                    or tostring(ShownReason((tostring(value):gsub("%.+$", ""))))
                if post and SamePost(post) then SetPostRefusal(reason) end
                print("|cffff6060Nexus:|r " .. TF("library.chat.share_not_shared", {name=displayTitle,
                    reason=reason}))
            end
            if ok and post and SamePost(post) then
                ClearPostDescriptionFocus()
                postPopup:Hide()
            elseif postPopup and postPopup:IsShown() and postTarget and postTarget.id == id then
                if ok then
                    local wl, class = ControllerInstance().PostDraft()
                    local target = ControllerInstance().SavedPostTarget(wl, class, postTarget)
                    if target and target.publicId == value and target.listing then
                        local sameDraft = post and post.target == postTarget
                        postTarget = target
                        if sameDraft then
                            -- Even edits back to the previous seeds must stay.
                            seedTitle, seedDescription = post.rawTitle, post.rawDescription
                        else
                            SeedPostFields(wl)
                        end
                    end
                end
                RenderPostButton()
            end
            -- The outcome above is final before any display work. A ticket
            -- completion runs inside catalog completion: it honors an existing
            -- view hold and keeps display failure in the view ledger. The
            -- synchronous result keeps its immediate explicit refresh, whose
            -- failure the same owner retains and records instead of rethrowing.
            if operation.ticket ~= nil then
                M.RefreshFromController()
            else
                viewDiagnostic.pump.Refresh(false, false)
            end
        end
        local ok, value, ticket, admission = ControllerInstance().PublishImportedBuild(id, Finish, post)
        if ok == nil and value == "ROOT_MUTATION_PENDING" and type(ticket) == "table" then
            operation.ticket = ticket
            pendingUploads[id] = operation
            if post then RenderPostButton() end
            if detailPanel and SelectedId() == id then
                detailPanel.shareBtn:SetText(T("library.button.sharing_pending"))
                detailPanel.shareBtn:Disable()
            end
            print("|cff7fd5ffNexus:|r " .. TF("library.chat.share_preparing", {name=displayTitle}))
        else
            Finish(ok == true, value, nil, admission)
        end
    end

    StaticPopupDialogs["NEXUS_SHARE_SAVED_BUILD"] = {
        text = "", button1 = "", button2 = "",
        OnShow = function(self)
            -- Above the Library or its FULLSCREEN_DIALOG form. Restore the
            -- shared popup slot's own layer on hide.
            if self._nexusShareStrata == nil then
                self._nexusShareStrata = self:GetFrameStrata()
            end
            self:SetFrameStrata(approvedPost and "TOOLTIP" or "FULLSCREEN_DIALOG")
        end,
        OnHide = function(self)
            local strata = self._nexusShareStrata
            if strata then
                self._nexusShareStrata = nil
                self:SetFrameStrata(strata)
            end
            -- A hidden confirmation is retired. The client runs Accept before
            -- it hides the dialog, so this never cancels an Accept.
            local data = self.data
            if type(data) == "table" then
                data.retired = true
                if approver and approver._nexusShareApproval == data then ClearApproval() end
            end
        end,
        OnAccept = function(_, data) ConfirmedShare(data) end,
        timeout=0, whileDead=true, hideOnEscape=true, preferredIndex=3,
    }
    LocalizePopup("NEXUS_SHARE_SAVED_BUILD")
    function share.Retire(form)
        if not approver or form ~= (approvedPost ~= nil) then return end
        approver._nexusShareApproval.retired = true
        ClearApproval()
        if type(StaticPopup_Visible) == "function"
            and StaticPopup_Visible("NEXUS_SHARE_SAVED_BUILD") then
            StaticPopup_Hide("NEXUS_SHARE_SAVED_BUILD")
        end
    end

    function share.Confirm(selected, post)
        if selected == nil or pendingUploads[selected] then return end
        local identity, listing, title = ShareIdentity(selected)
        if post then
            -- A first standalone Share can have a verified slot but no
            -- mirror yet. The controller rechecks that slot on Accept.
            listing, title = post.target.listing, post.title
        elseif not identity then
            print("|cffff6060Nexus:|r " .. T("library.chat.share_not_own_saved_build"))
            M.Refresh()
            return
        end
        local displayTitle = DisplayRemoteText(title, 1024, false) or T("library.value.saved_build")
        local priorTitle = listing and DisplayRemoteText(listing.title, 1024, false)
        local policy = Nexus.SyncModePolicy
        local off = policy and type(policy.Mode) == "function"
            and policy.Mode() == "off"
        -- What Share does, in order: the local save, then a summary queued
        -- only if the saved mode and its size admit it. The summary carries
        -- no Echo list or description; the full listing can be sent in
        -- answers. core/SyncWire.lua Route picks the route of each answer
        -- packet: an addon whisper is possible only to a requester whose
        -- negotiated handshake is still current, and only while the saved
        -- mode permits handshakes and the packet is eligible and small
        -- enough for it; otherwise the packet may go on the shared Sync
        -- channel, where other Nexus users may keep a valid copy.
        -- Negotiation alone does not decide the route, and the packets of
        -- one answer can take different routes.
        -- The listing is listed with the character name, realm and class
        -- (M7 identity disclosure).
        -- After the local commit the controller also hands the listing ID to
        -- DpsCapture.BroadcastBestForBuild, whether or not the summary was
        -- queued: in Automatic a linked character-best record may be sent.
        -- The note states these paths; it changes none of them.
        -- M7 (review38 B01/N01) is kept as history: its sentence that the
        -- listing is listed with the character name, realm and class stays.
        -- Its requester-only scoping of the listing's Echo list and its
        -- "DPS record you hold for this exact build" sentence are superseded
        -- by the D2/D3 paths stated above.
        -- One key per sentence, joined with the English single spaces. The
        -- first sentence has two forms (update / new listing), chosen as before.
        local note = T(listing and "library.popup.share_note_saves_update"
            or "library.popup.share_note_saves_new")
            .. " " .. T("library.popup.share_note_summary")
            .. " " .. T("library.popup.share_note_listed_with")
            .. " " .. T("library.popup.share_note_automatic_dps")
            .. " " .. T("library.popup.share_note_no_recall")
            .. " " .. T("library.popup.share_note_no_receipt")
            .. (off and " " .. T("library.popup.share_note_mode_off") or "")
        if priorTitle and priorTitle ~= displayTitle then
            note = T("library.label.share_build_title") .. " " .. displayTitle .. "\n" .. note
        end
        if approver then ClearApproval() end
        local approval = {id=selected,identity=identity,title=displayTitle}
        approver, approvedPost = post and postPopup or detailPanel, post
        approver._nexusShareApproval = approval
        LocalizePopup("NEXUS_SHARE_SAVED_BUILD")
        StaticPopup_Show("NEXUS_SHARE_SAVED_BUILD", priorTitle or displayTitle, note, approval)
    end
    shareDialog = share
    return share
end

-- A selected build that cannot be shown gets an explicit state in place of
-- the detail, never a blank panel: still loading, or why it is unavailable.
-- Each status kind (a code: pending, unavailable, invalid, incomplete, none)
-- names the keys of its heading and body; the shown words come from the seam
-- when the status is shown. Not-in-library and invalid share one heading.
local DETAIL_STATUS = {
    pending={"library.heading.detail_loading", "library.body.detail_loading"},
    unavailable={"library.heading.detail_unavailable", "library.body.detail_not_in_library"},
    invalid={"library.heading.detail_unavailable", "library.body.detail_invalid"},
    incomplete={"library.heading.detail_incomplete", "library.body.detail_incomplete"},
    -- No build selected: what the area is for, in place of an empty space.
    none={"library.heading.no_selection", "library.body.no_selection"},
}

-- The status card's body at the card's inner width, as tall as its wrapped
-- text needs (LayoutMetrics.WrapHeight, never below the conservative text
-- model). The width is the detail box's own, which the layout sets; the card
-- only covers that box. Native test.99076: placed by its two top anchors
-- alone the body stayed one line and was cut with "..." in English and in
-- Russian.
local STATUS_PAD = 16
local function FitDetailStatus(status)
    local width = math.max(120, (tonumber(status._nexusBox:GetWidth()) or 0) - 2 * STATUS_PAD)
    local metrics = Nexus.LayoutMetrics
    if not (metrics and metrics.WrapHeight) then status.text:SetWidth(width); return end
    local height = metrics.WrapHeight(status.text, width, 14)
    if metrics.TextRows and metrics.ConservativeText then
        local scale = metrics.RuntimeMetrics and metrics.RuntimeMetrics() or 1
        local _, line = metrics.ConservativeText(scale)
        height = math.max(height, metrics.TextRows(status.text:GetText() or "", width, scale) * line)
    end
    status.text:SetHeight(height)
end

local function ShowDetailStatus(kind)
    local p = detailPanel
    if not p then return end
    local status = p._nexusStatus
    if not status then
        status = CreateFrame("Frame", nil, p:GetParent())
        status:SetAllPoints(p)
        status:SetFrameLevel(p:GetFrameLevel())
        pcall(function()
            status:SetBackdrop({
                bgFile="Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
                tile=true, tileSize=16, edgeSize=12,
                insets={left=3,right=3,top=3,bottom=3},
            })
            status:SetBackdropColor(0.04,0.04,0.06,0.95)
        end)
        status.title = status:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        status.title:SetPoint("TOPLEFT", STATUS_PAD, -STATUS_PAD)
        status.title:SetPoint("TOPRIGHT", -STATUS_PAD, -STATUS_PAD)
        status.title:SetJustifyH("LEFT")
        status.text = status:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        status.text:SetPoint("TOPLEFT", status.title, "BOTTOMLEFT", 0, -10)
        status.text:SetJustifyH("LEFT")
        status.text:SetJustifyV("TOP")
        if status.text.SetWordWrap then status.text:SetWordWrap(true) end
        -- The card follows the detail box; its text follows the card.
        status:SetScript("OnSizeChanged", FitDetailStatus)
        status._nexusBox = p
        p._nexusStatus = status
        -- A Russian session's face (LayoutMetrics.ApplySessionFace).
        if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(status) end
    end
    local text = DETAIL_STATUS[kind] or DETAIL_STATUS.unavailable
    status.kind = DETAIL_STATUS[kind] and kind or "unavailable"
    status.title:SetText(T(text[1]))
    status.text:SetText(T(text[2]))
    p._nexusShownId = nil
    p:Hide()
    status:Show()
    FitDetailStatus(status)
end

local function HideDetailStatus()
    local status = detailPanel and detailPanel._nexusStatus
    if status then status.kind = nil; status:Hide() end
end

-- listPending: the build list is not published yet, so an unavailable
-- selected build is reported as loading (or keeps its shown detail).
local function RefreshDetailPanel(buildId, listPending)
    if not detailPanel then return end
    if buildId == nil then
        detailPanel._nexusShownId = nil
        ShowDetailStatus("none"); return
    end
    local projection = EnsureCommunityProjection()
    local detail, build
    if projection then
        local err, why
        detail, err, why = projection.Detail(buildId, ProjectionContext())
        if not detail then
            if err ~= nil then error(err, 0) end
            if listPending and detailPanel:IsShown()
                and detailPanel._nexusShownId == buildId then return end
            ShowDetailStatus(listPending and "pending" or why or "unavailable")
            return
        end
        build = detail.build
    else
        build = LoadBuild(buildId)
    end
    if not build then
        ShowDetailStatus(listPending and "pending" or "unavailable")
        return
    end
    HideDetailStatus()
    if detailPanel._nexusShownId ~= buildId and detailPanel.bodyScroll then
        detailPanel.bodyScroll:SetVerticalScroll(0)
    end
    -- Shown only once drawn: set again at the end of this function.
    detailPanel._nexusShownId = nil

    local c = CLASS_COLOR[(build.class or ""):upper()] or {1,1,1}
    detailPanel.title:SetTextColor(c[1],c[2],c[3])
    detailPanel.title:SetText(build.displayTitle
        or DisplayRemoteText(build.title or "", 1024, true) or T("library.value.invalid_title"))
    if detailPanel.classIcon then
        detailPanel.classIcon:SetTexture(CLASS_ICON[(build.class or ""):upper()] or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    local displayAuthor = build.displayAuthor or DisplayRemoteText(
        build.author or "?", 1024, false) or T("library.value.owner_unknown")
    detailPanel.author:SetText(TF("library.label.by_owner", {name=displayAuthor}))
    local displayDescription = build.displayDescription
        or DisplayRemoteText(build.description or "", 4000, true, true)
    displayDescription = (displayDescription ~= "" and displayDescription)
        or "|cff666666" .. T("library.value.no_description") .. "|r"
    -- The byline carries no provenance text; the detail says it.
    if build.publicIdentityVerified == false then
        displayDescription = OwnerNotEstablished() .. "\n" .. displayDescription
    end
    detailPanel.desc:SetText(displayDescription)

    -- Link field: always show the box so anyone can copy; only show Save
    -- button for the build's owner. Hide label/box entirely when there's no
    -- link and the viewer isn't the owner (avoids empty-box clutter).
    local hasLink, ownThis
    if detail then
        hasLink, ownThis = detail.hasLink, detail.canSaveLink
    else
        hasLink = type(build.link) == "string" and build.link ~= ""
        ownThis = IsOwnBuild(build) or IsAdmin()
    end
    if detailPanel.linkBox then
        if hasLink or ownThis then
            local linkBox = detailPanel.linkBox
            local stored = build.link or ""
            -- An unsaved owner edit of this same build's link survives a
            -- refresh: the field still holds neither the link it was last
            -- given nor the stored link. Another build, or a build this
            -- character may no longer edit, gets the stored link.
            local current = linkBox._nexusBoundBuildId == build.id
                and linkBox:_NexusRawText() or nil
            local draft = ownThis and current ~= nil
                and current ~= linkBox._nexusSeededLink and current ~= stored
            detailPanel.linkLabel:Show()
            linkBox:Show()
            linkBox._nexusBoundBuildId = build.id
            if not draft then
                linkBox._nexusSeededLink = linkBox:_NexusSetRawText(stored) or ""
            end
            if ownThis then
                detailPanel.linkSaveBtn:Show()
            else
                detailPanel.linkSaveBtn:Hide()
            end
        else
            detailPanel.linkBox._nexusBoundBuildId = nil
            detailPanel.linkLabel:Hide()
            detailPanel.linkBox:Hide()
            detailPanel.linkSaveBtn:Hide()
        end
    end

    -- Locked echoes come from the same category-aware resolver used by Copy.
    -- That owner already handles an inline build fallback when no DPS record
    -- exists; bypassing it here would hide a conflict or malformed claim.
    local lockedEchoes = detail and detail.lockedEchoes or nil
    if not detail then
        lockedEchoes = ControllerInstance().LockedEchoesForBuild(build)
    end
    if detailPanel.lockedIcons then
        if lockedEchoes and #lockedEchoes > 0 then
            -- A record can hold more locked rows (occupied records) than the
            -- six icons; the label counts the ones not drawn.
            local more = #lockedEchoes - #detailPanel.lockedIcons
            detailPanel.lockedLabel:SetText(more > 0
                and TF("library.label.detail_locked_echoes_more", {count=Count(more)})
                or T("library.label.detail_locked_echoes"))
            detailPanel.lockedLabel:Show()
            detailPanel.echoLabel:Hide()
            for i, ic in ipairs(detailPanel.lockedIcons) do
                local e = lockedEchoes[i]
                if e then ic:SetTexture(SpellIcon(e.spellId or e.id)); ic:Show()
                else ic:Hide() end
            end
        else
            detailPanel.lockedLabel:Hide()
            detailPanel.echoLabel:Show()
            for _, ic in ipairs(detailPanel.lockedIcons) do ic:Hide() end
        end
    end

    -- echo icons
    local echoes = detail and detail.echoes or build.echoes or {}
    local hasLoadout = detail and detail.hasLoadout or false
    if not detail then
        hasLoadout = type(build.echoes) == "table" and #build.echoes > 0
    end
    local missing = detail and detail.missing or 0
    local totalSlots = detail and detail.totalSlots or 0
    local bySpell = {}
    if not detail then
        bySpell = ProjectionContext().ownedBySpell or {}
    end
    -- Issue #144 passivity: drawing the detail never requests a loadout;
    -- only the explicit Copy / lock-in actions do.
    for i, ic in ipairs(detailPanel.echoIcons) do
        local e = echoes[i]
        if e then
            ic:SetTexture(SpellIcon(e.spellId))
            local isMissing
            if detail then
                isMissing = e.missing
            else
                isMissing = (tonumber(bySpell[e.spellId]) or 0)
                    < (tonumber(e.stacks) or 1)
            end
            if isMissing then
                if not detail then missing=missing+1 end
                pcall(function() ic:SetVertexColor(0.4,0.4,0.4) end)
            else
                pcall(function() ic:SetVertexColor(1,1,1) end)
            end
            ic:Show()
        else ic:Hide() end
    end
    if hasLoadout then
        if not detail then
            for _, e in ipairs(echoes) do
                totalSlots = totalSlots
                    + (tonumber(e.stacks or e.count) or 1)
            end
        end
        detailPanel.missingText:SetText("|cff888888" .. TF("library.status.detail_echo_total",
            {count=Count(totalSlots)}) .. "|r  --  |cffff9040" .. TF("library.status.detail_echo_missing",
            {count=Count(missing)}) .. "|r")
    else
        detailPanel.missingText:SetText("|cffffd200" .. T("library.status.detail_receiving_echoes") .. "|r")
    end

    local mine, admin, loadoutLocked
    if detail then
        mine, admin, loadoutLocked = detail.mine,
            detail.admin, detail.loadoutLocked
    else
        mine, admin, loadoutLocked = IsOwnBuild(build),
            IsAdmin(), ControllerInstance().HasLeaderboardRecord(build)
    end
    if mine then
        detailPanel.editBtn:Show()
        if IsSavedMirror(build) then
            detailPanel.deleteBtn:Hide()
        else
            detailPanel.deleteBtn:Show()
            detailPanel.deleteBtn:SetText(T("library.button.stop_sharing"))
        end
    elseif admin then
        detailPanel.editBtn:Hide()
        detailPanel.deleteBtn:Show()
        detailPanel.deleteBtn:SetText(T("library.button.remove_shared_record"))
    else
        detailPanel.editBtn:Hide()
        detailPanel.deleteBtn:Hide()
    end

    if detail then
        if detail.editState then
            detailPanel.editState:SetText(detail.editState)
            detailPanel.editState:Show()
        else
            detailPanel.editState:Hide()
        end
    elseif IsSavedMirror(build) then
        local state = T(PublishedBuildId(build)
            and "library.status.edit_state_shared_listing"
            or "library.status.edit_state_saved_build")
        detailPanel.editState:SetText(state)
        detailPanel.editState:Show()
    elseif mine and loadoutLocked then
        detailPanel.editState:SetText("|cffffd200" .. T("library.status.echo_list_read_only") .. "|r "
            .. T("library.status.edit_state_title_editable"))
        detailPanel.editState:Show()
    elseif mine then
        detailPanel.editState:SetText(T("library.status.edit_state_own_build"))
        detailPanel.editState:Show()
    else
        detailPanel.editState:Hide()
    end

    local controller = ControllerInstance()
    local retryable, _, retryStatus = false, nil, nil
    if mine and type(controller.CanRetryShare) == "function" then
        retryable, _, retryStatus = controller.CanRetryShare(build.id)
    end
    if retryable then
        local generation = retryStatus and retryStatus.generation or 0
        if detailPanel.retryShareBtn._nexusRetryGeneration ~= generation then
            detailPanel.retryShareBtn._nexusRetryGeneration = generation
            detailPanel.retryShareBtn._nexusRetryConsumed = false
        end
        if detailPanel.retryShareBtn._nexusRetryConsumed then
            detailPanel.retryShareBtn:Disable()
        else
            detailPanel.retryShareBtn:Enable()
        end
        -- The click acts in the context drawn here (RetryShare refuses a
        -- changed player, saved data or catalog), and the reason Retry is
        -- offered is stated, with the current mode.
        detailPanel.retryShareBtn._nexusRetryContext = type(controller.RetryShareContext) == "function"
            and controller.RetryShareContext() or nil
        local policy = Nexus.SyncModePolicy
        local mode = policy and type(policy.Mode) == "function" and policy.Mode() or nil
        detailPanel.editState:SetText(M.RetryStateText(retryStatus, mode))
        detailPanel.editState:Show()
        detailPanel.lockBtn:Hide()
        detailPanel.shareBtn:Hide()
        detailPanel.retryShareBtn:Show()
    else
        detailPanel.retryShareBtn:Hide()
        -- A mirror offers no draft Copy; your own mirror offers Share apart.
        if IsSavedMirror(build) then
            detailPanel.lockBtn:Hide()
            if mine then detailPanel.shareBtn:Show() else detailPanel.shareBtn:Hide() end
        else
            detailPanel.shareBtn:Hide()
            detailPanel.lockBtn:Show()
        end
        detailPanel.retryShareBtn._nexusRetryGeneration = nil
        detailPanel.retryShareBtn._nexusRetryConsumed = false
        detailPanel.retryShareBtn._nexusRetryContext = nil
    end
    -- Copy into Editor would replace an unsaved Plan draft, which the editor
    -- refuses: the reason stands beside the button, not only in chat.
    local editor = Nexus.WishlistEditor
    if hasLoadout and detailPanel.lockBtn:IsShown() and editor and editor.SuspendedPlanDraft
        and editor.SuspendedPlanDraft() then
        detailPanel.editState:SetText("|cffffd200" .. T("editor.chat.plan_draft_suspended") .. "|r")
        detailPanel.editState:Show()
    end
    if IsSavedMirror(build) then
        local pending = pendingUploads[SelectedId()] ~= nil
        detailPanel.shareBtn:SetText(pending and T("library.button.sharing_pending")
            or detail and detail.shareText
            or T(PublishedBuildId(build) and "library.button.update_shared_build" or "library.button.share_saved_build"))
        if pending then detailPanel.shareBtn:Disable() else detailPanel.shareBtn:Enable() end
    elseif detail then
        detailPanel.lockBtn:SetText(detail.actionText)
    else
        detailPanel.lockBtn:SetText(T(not hasLoadout and "library.button.request_full_echo_list" or "library.button.copy_into_editor"))
    end

    -- DPS leaderboards
    local hasDetails = detail and detail.detailsAvailable or false
    if not detail then
        hasDetails = ProjectionContext().detailsAvailable
    end

    local function RecordText(label, rows, personal)
        local top = rows and rows[1]
        local best = top and DpsText(top.dps) or "—"
        local holder = top and (top.displayPlayer or DisplayRemoteText(
            tostring(top.player or T("library.value.player_unknown")), 1024, false) or T("library.value.player_unknown"))
            or T("library.value.no_record_yet")
        local yours = personal and DpsText(personal.dps) or "—"
        return string.format("|cffffffff%s|r  |cffffd200%s|r |cff888888%s|r   |cff66ff99%s|r",
            label, best, holder, TF("library.label.your_best", {dps=yours}))
    end

    if detail then
        detailPanel.dummyRecord:SetText(detail.dummyRecord)
        detailPanel.lkRecord:SetText(detail.lkRecord)
    else
        local recordId = RecordBuildId(build)
        local dummyLb = ControllerInstance().Leaderboard(
            recordId, "dummy") or {}
        local dummyPB = ControllerInstance().PersonalBest(
            recordId, "dummy")
        local lkLb = ControllerInstance().Leaderboard(
            recordId, "lk") or {}
        local lkPB = ControllerInstance().PersonalBest(recordId, "lk")
        detailPanel.dummyRecord:SetText(RecordText(T("library.label.category_dummy"), dummyLb, dummyPB))
        detailPanel.lkRecord:SetText(RecordText(T("library.label.category_lich_king"), lkLb, lkPB))
    end

    for _, row in ipairs(detailPanel.lbDummyRows) do row:Hide() end
    for _, row in ipairs(detailPanel.lbLKRows) do row:Hide() end
    detailPanel.lbDummyEmpty:Hide(); detailPanel.lbDummyPersonal:Hide()
    detailPanel.lbLKEmpty:Hide(); detailPanel.lbLKPersonal:Hide()

    -- Show/hide the "install Details!" note
    if detailPanel.detailsNote then
        if hasDetails then detailPanel.detailsNote:Hide()
        else detailPanel.detailsNote:Show() end
    end

    LayoutDetailPanel(detailPanel)
    detailPanel:Show()
    detailPanel._nexusShownId = buildId
end

------------------------------------------------------------------------
-- Card pool (reuse pre-built frames to avoid GC churn during scroll)
------------------------------------------------------------------------

local cardPool = {}   -- reusable card frames
local activeCards = {}  -- currently visible cards

local function GetCard(parent)
    if #cardPool > 0 then
        local c = table.remove(cardPool)
        c:SetParent(parent)
        c:Show()
        return c
    end

    local card = CreateFrame("Button", nil, parent)
    virtualStats.created = virtualStats.created + 1
    card:SetHeight(CARD_HEIGHT)
    card:EnableMouse(true)

    pcall(function()
        card:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 10,
            insets = { left=3, right=3, top=3, bottom=3 },
        })
        card:SetBackdropColor(0.035, 0.035, 0.045, 0.94)
        card:SetBackdropBorderColor(0.24, 0.24, 0.28, 0.9)
    end)

    card.selectedHighlight = card:CreateTexture(nil, "BACKGROUND")
    card.selectedHighlight:SetAllPoints(card)
    pcall(function() card.selectedHighlight:SetTexture(0.18, 0.38, 0.62, 0.22) end)
    card.selectedHighlight:Hide()

    card.classIcon = card:CreateTexture(nil, "ARTWORK")
    card.classIcon:SetSize(30, 30)
    card.classIcon:SetPoint("TOPLEFT", 10, -9)
    card.classIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")

    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    card.title:SetPoint("TOPLEFT", card.classIcon, "TOPRIGHT", 8, 0)
    card.title:SetSize(250, 16)
    card.title:SetJustifyH("LEFT")

    card.author = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.author:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -2)
    card.author:SetSize(245, 12)
    card.author:SetJustifyH("LEFT")

    card.destination = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.destination:SetPoint("TOPLEFT", card.author, "BOTTOMLEFT", 0, -2)
    card.destination:SetSize(310, 12)
    card.destination:SetJustifyH("LEFT")

    card.echoCount = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.echoCount:SetPoint("TOPRIGHT", -12, -9)
    card.echoCount:SetSize(178, 14)
    card.echoCount:SetJustifyH("RIGHT")

    card.dpsBreakdown = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.dpsBreakdown:SetPoint("TOPRIGHT", card.echoCount, "BOTTOMRIGHT", 0, -2)
    card.dpsBreakdown:SetSize(220, 12)
    card.dpsBreakdown:SetJustifyH("RIGHT")
    card.dpsBreakdown:SetText("")

    card.icons = {}
    for i = 1, MAX_ROW_ICONS do
        local ic = card:CreateTexture(nil, "ARTWORK")
        ic:SetSize(ICON_SIZE, ICON_SIZE)
        ic:SetPoint("BOTTOMLEFT", 10 + (i-1)*(ICON_SIZE+2), 9)
        ic:Hide()
        card.icons[i] = ic
    end

    card.moreText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.moreText:SetPoint("LEFT", card.icons[MAX_ROW_ICONS], "RIGHT", 6, 0)
    card.moreText:SetText("")

    card.mineBadge = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.mineBadge:SetPoint("BOTTOMRIGHT", -64, 13)
    card.mineBadge:SetSize(70, 12)
    card.mineBadge:SetJustifyH("RIGHT")
    card.mineBadge:Hide()

    card.addBtn = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    card.addBtn:SetSize(52, 22)
    card.addBtn:SetPoint("BOTTOMRIGHT", -8, 7)
    card.addBtn:SetText(T("library.button.view_build"))
    card.addBtn:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        if parent.buildId then
            ControllerInstance().Select(parent.buildId)
            M.Refresh()
        end
    end)
    card.addBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.view_build_title"), 1,1,1)
        GameTooltip:AddLine(T("library.tooltip.view_build_body"), 0.8,0.8,0.8, true)
        GameTooltip:Show()
    end)
    card.addBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    card:SetScript("OnEnter", function(self)
        if not self.buildId then return end
        pcall(function()
            self:SetBackdropColor(0.07, 0.08, 0.11, 0.98)
            self:SetBackdropBorderColor(0.45, 0.55, 0.7, 1)
        end)
        -- The complete title, and the complete owner and status line (the
        -- row cuts it at its width), on the card's own hover, so no hover
        -- area covers the card's click.
        local cutTitle = self._fullTitle and self._displayTitle ~= self._fullTitle
        local owner, cutOwner = self._fullAuthor, false
        if owner and self.author then
            local okW, textW = pcall(self.author.GetStringWidth, self.author)
            local boxW = tonumber(self.author:GetWidth()) or 0
            cutOwner = okW and tonumber(textW) ~= nil and boxW > 0 and tonumber(textW) > boxW + 0.5
        end
        if cutTitle or cutOwner then
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(self._fullTitle or "",1,0.82,0,true)
            if cutOwner then GameTooltip:AddLine(owner,1,1,1,true) end
            GameTooltip:AddLine(
                T("library.tooltip.row_open_for_full"),
                0.8,0.8,0.8,true)
            GameTooltip:Show()
        end
    end)
    card:SetScript("OnLeave", function(self)
        pcall(function()
            self:SetBackdropColor(0.035, 0.035, 0.045, 0.94)
            self:SetBackdropBorderColor(0.24, 0.24, 0.28, 0.9)
        end)
        GameTooltip:Hide()
    end)
    card:SetScript("OnClick", function(self)
        if not self.buildId then return end
        ControllerInstance().Select(self.buildId)
        M.Refresh()
    end)
    if Nexus.Theme and Nexus.Theme.StyleVirtualRow then
        Nexus.Theme.StyleVirtualRow(card, {card.addBtn})
    end
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplyFontTree then
        Nexus.LayoutMetrics.ApplyFontTree(card,"normal")
    end
    return card
end

local function ReleaseCard(card)
    card:Hide()
    card:ClearAllPoints()
    card:SetParent(nil)
    cardPool[#cardPool+1] = card
end

local function ReleaseAllCards()
    for _, c in ipairs(activeCards) do ReleaseCard(c) end
    activeCards = {}
end

------------------------------------------------------------------------
-- Class header frames
------------------------------------------------------------------------

local headerPool = {}
local activeHeaders = {}

local function GetHeader(parent)
    if #headerPool > 0 then
        local h = table.remove(headerPool)
        h:SetParent(parent); h:Show(); return h
    end
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(22)
    h.label = h:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    h.label:SetPoint("BOTTOMLEFT",2,-2)
    h.sep = h:CreateTexture(nil,"ARTWORK")
    h.sep:SetHeight(1)
    h.sep:SetPoint("BOTTOMLEFT",h,"BOTTOMLEFT",0,0)
    h.sep:SetPoint("BOTTOMRIGHT",h,"BOTTOMRIGHT",0,0)
    pcall(function() h.sep:SetTexture(0.4,0.4,0.4,0.6) end)
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplyFontTree then
        Nexus.LayoutMetrics.ApplyFontTree(h,"normal")
    end
    return h
end
local function ReleaseHeader(h)
    h:Hide(); h:ClearAllPoints(); h:SetParent(nil)
    headerPool[#headerPool+1] = h
end
local function ReleaseAllHeaders()
    for _, h in ipairs(activeHeaders) do ReleaseHeader(h) end
    activeHeaders = {}
end

------------------------------------------------------------------------
-- Main frame construction
------------------------------------------------------------------------

local function EnsureFrame()
    if frame then return frame end

    -- Main browser window: list and detail panel live together in one surface.
    frame = CreateFrame("Frame","NexusCommunityBuildsFrame",UIParent)
    frame:SetClampedToScreen(true)
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "NexusCommunityBuildsFrame")
    end
    frame:SetSize(1040,640)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(50)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local retryTicker, statusTicker, dataTicker, pumpTicker = 0, 0, 0, 0
    local lastReceiving = false
    local pump = viewDiagnostic.pump
    -- Named so Hide can detach it. Hidden frames already skip OnUpdate in
    -- 3.3.5a; clearing the script makes dormancy explicit and prevents any
    -- accidental re-Show of a child from keeping this pump alive.
    local function OnFrameUpdate(self,elapsed)
        if not self:IsShown() then return end
        local controller = ControllerInstance()
        local receivingNow = Nexus.Sync and Nexus.Sync.IsReceiving
            and Nexus.Sync.IsReceiving() or false
        local now = type(GetTime) == "function" and GetTime() or 0
        pump.now = now
        pump.InvalidateStalePending()
        if viewDiagnostic.projectionError and (tonumber(virtualStats.dataFailures) or 0)
            > (pump.failuresNoted or 0) then pump.Note() end
        retryTicker = retryTicker + elapsed
        if retryTicker >= 0.5 then
            retryTicker = 0
            PumpPendingLockIn()
        end

        -- Keep the live sync label responsive without rebuilding and sorting
        -- the entire build library every half second. The old full refresh was
        -- especially expensive with 100+ builds because it also resolved DPS
        -- records, recreated every card and recursively restyled the frame.
        local receiveEnded = false
        statusTicker = statusTicker + elapsed
        if statusTicker >= 0.25 then
            statusTicker = 0
            local receiveCount = Nexus.Sync and Nexus.Sync.LastSyncNewCount and Nexus.Sync.LastSyncNewCount() or 0
            -- Also on the first tick after a receive window ends: a window
            -- that got no answer leaves nothing dirty, so no refresh below
            -- states that it ended ("Sync Now" again).
            if (receivingNow or lastReceiving) and syncStatusText and Nexus.Sync
                and RenderSyncStatus then
                pump.SyncStatus(receiveCount)
            end

            -- Build/DPS revisions mark the view dirty while Sync is active.
            -- Publish once when that burst ends; changing the live count alone
            -- is status work and must not rebuild the catalog.
            receiveEnded = lastReceiving and not receivingNow
            lastReceiving = receivingNow
            -- v26: the game's "Select an Echo" control shown or gone while the
            -- Library is open. Reads only that control; walks the Library's
            -- own frames only when its state changed.
            local metrics = Nexus.LayoutMetrics
            if metrics and type(metrics.RecheckOwned) == "function" then pcall(metrics.RecheckOwned, self) end
        end

        local importPending = type(controller.HasPendingSavedLoadoutImport) == "function"
            and controller.HasPendingSavedLoadoutImport()
        if not importPending and not viewDiagnostic.importRetryPending then
            virtualStats.lastImportError = nil
            pump.importHoldUntil = 0
        end
        local importDue = (importPending or viewDiagnostic.importRetryPending)
            and pump.now >= pump.importHoldUntil
        -- Due import work runs first; All can publish committed shared data
        -- at the ordinary cadence while that personal import remains pending.
        -- A receive transition is not evidence that a failed view recovered.
        if receiveEnded and refreshDirty and not importDue
            and not (viewDiagnostic.projectionError and now < pump.failBackoffUntil) then
            virtualStats.deferredRefreshes =
                virtualStats.deferredRefreshes + 1
            if pump.GuardedRefresh() then pump.Note(); return end
        end

        -- A saved import is a short state machine and has to advance on the
        -- frame that needs it; a 10 Hz cap drops slot writes. Ordinary
        -- refresh and projection work stay on that cadence. A failure is
        -- recorded before any replacement request, and a contained error
        -- backs off without stopping a healthy import.
        -- Receive-window coalescing: while Sync is receiving, hold dirty
        -- republish (except a gated cold open) until the window ends above.
        if importDue then
            local imported, pending = pump.Import(viewDiagnostic.importRetryPending)
            if imported then
                if not pending and not (viewDiagnostic.projectionError
                    and pump.now < pump.failBackoffUntil)
                    and pump.GuardedRefresh() then pump.Note() end
            end
        end
        local coldStart = virtualStats.dataBinds == 0
        local backingOff = pump.now < pump.failBackoffUntil
            and viewDiagnostic.projectionError
        -- Mine has no projection request while its personal import waits.
        -- Retained All work must not advance or charge its failure to Mine.
        local mineImportWaiting = (importPending or viewDiagnostic.importRetryPending)
            and FilterSettings().scope == "mine"
        local needProjection = (not backingOff) and (not mineImportWaiting) and (refreshDirty
            or viewDiagnostic.projectionPending or coldStart)
        if not needProjection then
            pumpTicker = 0
        else
            pumpTicker = pumpTicker + elapsed
            if pumpTicker >= pump.interval then
                pumpTicker = 0
                if ((not importPending and not viewDiagnostic.importRetryPending)
                    or FilterSettings().scope ~= "mine") and refreshDirty
                    and not viewDiagnostic.projectionPending
                    and (not receivingNow or M._interactiveRefresh) then
                    -- MarkDataDirty invalidates stale pending; request a job
                    -- before PumpBuilds can advance one.
                    if pump.GuardedRefresh() then pump.Note() end
                end
                local projections = Nexus and Nexus.ViewProjections
                if projections and (not receivingNow or coldStart or M._interactiveRefresh)
                    and type(projections.PumpBuilds) == "function" then
                    -- A receive window may already be active when the browser
                    -- first opens. Keep that cold persisted projection moving
                    -- at the ordinary cadence, but retain an existing
                    -- last-good publication until the burst becomes quiet.
                    if receivingNow and coldStart and not (FilterSettings().scope == "mine"
                        and (importPending or viewDiagnostic.importRetryPending)) then
                        if pump.GuardedRefresh() then pump.Note() end
                    end
                    -- A refresh above may have just failed in this callback.
                    -- Recheck its new hold before advancing the retained job.
                    backingOff = viewDiagnostic.projectionError
                        and pump.now < pump.failBackoffUntil
                    if not backingOff then
                        local ok, published, pumpError = pcall(projections.PumpBuilds)
                        if not ok then
                            pump.Retain(published)
                        elseif published then
                            viewDiagnostic.projectionPending = false
                            if pump.GuardedRefresh() then pump.Note() end
                        elseif pumpError then
                            -- PumpBuilds cancelled this failed job. Retain the
                            -- failure now; ordinary replacement waits for its hold.
                            viewDiagnostic.projectionPending = false
                            pump.Retain(pumpError)
                        end
                    end
                end
            end
        end

        -- Cheap safety probe for missed invalidations. An unchanged tick does
        -- not request/copy the cached projection or sort/rebind any rows.
        dataTicker = dataTicker + elapsed
        if dataTicker >= 8.0 then
            dataTicker = 0
            local projection = EnsureCommunityProjection()
            local current = nil
            if projection and type(projection.ListCurrent) == "function" then
                local ok, result = pcall(projection.ListCurrent,
                    FilterSettings())
                if ok then current = result end
            else
                local projections = Nexus and Nexus.ViewProjections
                if projections and type(projections.BuildsCurrent) == "function" then
                    local ok, result = pcall(projections.BuildsCurrent,
                        FilterSettings())
                    if ok then current = result end
                end
            end
            local receiving = Nexus.Sync and Nexus.Sync.IsReceiving
                and Nexus.Sync.IsReceiving() or false
            -- Preserve the result of work the safety probe already performed.
            -- This keeps diagnostics truthful during a receive window even if
            -- the normal revision notification was missed, without adding a
            -- second currentness read to DiagnosticSnapshot.
            if current ~= true then
                viewDiagnostic.projectionCurrent = false
            end
            -- A missing/failing dirty probe must retain the old safe behavior:
            -- attempt the refresh instead of treating an unknown state as
            -- current forever. An active failure hold already owns the retry,
            -- so this observation must not clear that error.
            local holdingFailure = viewDiagnostic.projectionError
                and now < pump.failBackoffUntil
            if holdingFailure then
                virtualStats.periodicSkips = virtualStats.periodicSkips + 1
            elseif not receiving and (refreshDirty or current ~= true) then
                local refreshOk, refreshErr = pcall(M.RenderRefresh)
                if refreshOk then pump.Note()
                else pump.Retain(refreshErr) end
            else
                virtualStats.periodicSkips = virtualStats.periodicSkips + 1
            end
        end
    end
    local function PauseFrameUpdates()
        frame:SetScript("OnUpdate", nil)
        retryTicker, statusTicker, dataTicker, pumpTicker = 0, 0, 0, 0
        -- Hiding pauses work; pending-only reopening cannot prove recovery.
        -- Keep every failure deadline with its independent owner.
        pump.now = 0
        frame._CloseDropdowns()
        HidePostMenus()
        -- v26: a lifted Library takes its own default levels back.
        local metrics = Nexus.LayoutMetrics
        if metrics and type(metrics.RestoreOwned) == "function" then pcall(metrics.RestoreOwned, frame) end
    end
    local function ResumeFrameUpdates()
        frame:SetScript("OnUpdate", OnFrameUpdate)
    end
    frame:SetScript("OnUpdate", OnFrameUpdate)
    frame:Hide()
    frame:HookScript("OnHide", PauseFrameUpdates)
    -- A click whose result was not published before the window hid is not
    -- carried into the next open (and a later receive window).
    frame:HookScript("OnHide", function() M._interactiveRefresh = nil end)
    frame:HookScript("OnShow", ResumeFrameUpdates)

    pcall(function()
        frame:SetBackdrop({
            bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",
            tile=true, tileSize=32, edgeSize=32,
            insets={left=11,right=12,top=12,bottom=11},
        })
    end)
    pcall(function() frame:SetBackdropColor(0.16,0.165,0.175,0.90) end)

    -- Scrolled content ----------------------------------------------------
    -- Every laid-out widget below the header is placed in this content
    -- (PlaceCommunityBox); the title and navigation stay on the window. The
    -- viewport starts below the header (ApplyCommunityLayout); the window is
    -- as tall as the visible UI allows (LayoutMetrics.Community
    -- windowHeight), and when the layout is taller the content scrolls: the
    -- mouse wheel over the body and the bar at its right edge move it
    -- (SetContentScroll). The bar is shown only while there is something to
    -- scroll.
    local contentScroll = CreateFrame("ScrollFrame",nil,frame)
    contentScroll:SetPoint("TOPLEFT",frame,"TOPLEFT",0,0)
    contentScroll:SetSize(1040,640)
    contentScroll:EnableMouseWheel(true)
    local content = CreateFrame("Frame",nil,contentScroll)
    content:SetSize(1040,640)
    contentScroll:SetScrollChild(content)
    frame._contentScroll, frame._content, frame._contentOffset = contentScroll, content, 0
    local contentBar = CreateFrame("Slider",nil,frame)
    contentBar:SetOrientation("VERTICAL")
    contentBar:SetWidth(16)
    contentBar:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-4,-40)
    contentBar:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-4,12)
    contentBar:SetMinMaxValues(0,0)
    contentBar:SetValueStep(1)
    contentBar:SetValue(0)
    contentBar:EnableMouseWheel(true)
    contentBar:SetFrameLevel(frame:GetFrameLevel() + 20)
    pcall(function()
        contentBar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
        local thumb = contentBar:GetThumbTexture()
        if thumb then thumb:SetSize(16,24) end
        contentBar:SetBackdrop({
            bgFile="Interface\\Buttons\\UI-SliderBar-Background",
            edgeFile="Interface\\Buttons\\UI-SliderBar-Border",
            tile=true, tileSize=8, edgeSize=8,
            insets={left=3,right=3,top=6,bottom=6},
        })
    end)
    contentBar:Hide()
    frame._contentBar = contentBar
    contentBar:SetScript("OnValueChanged",function(_,value)
        SetContentScroll(value)
    end)
    local function WheelContent(_,delta)
        SetContentScroll((frame._contentOffset or 0)
            - (tonumber(delta) or 0) * ContentWheelStep())
    end
    contentScroll:SetScript("OnMouseWheel",WheelContent)
    contentBar:SetScript("OnMouseWheel",WheelContent)

    -- Title bar ---------------------------------------------------------
    local titleText = frame:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    titleText:SetPoint("TOP",0,-12)
    titleText:SetJustifyH("CENTER")
    frame._titleText = titleText
    titleText:SetText(T("library.title.window"))

    local closeBtn = CreateFrame("Button",nil,frame,"UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT",-6,-6)
    -- It stays at the window's corner, above the scrolled content.
    closeBtn:SetFrameLevel(frame:GetFrameLevel() + 20)

    -- A single click-away layer and one-open-menu rule make every selector
    -- behave like the same control instead of three unrelated popup frames.
    dropdownShield = CreateFrame("Button","NexusBuildDropdownShield",UIParent)
    dropdownShield:SetAllPoints(UIParent)
    dropdownShield:SetFrameStrata("DIALOG")
    dropdownShield:SetFrameLevel(frame:GetFrameLevel() - 1)
    dropdownShield:EnableMouse(true)
    dropdownShield:Hide()

    local function CloseDropdowns()
        if dropPanel then dropPanel:Hide() end
        if sortPanel then sortPanel:Hide() end
        if frame._optionsPanel then frame._optionsPanel:Hide() end
        if dropdownShield then dropdownShield:Hide() end
    end
    dropdownShield:SetScript("OnClick", CloseDropdowns)

    -- above: the menu opens upward (the Sync strip is at the window's foot).
    local function OpenDropdown(panel, anchor, above)
        local wasShown = panel and panel:IsShown()
        CloseDropdowns()
        if wasShown or not panel then return end
        panel:ClearAllPoints()
        if above then
            panel:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 3)
        else
            panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -3)
        end
        panel:SetFrameStrata("TOOLTIP")
        panel:SetFrameLevel(dropdownShield:GetFrameLevel() + 2)
        dropdownShield:Show()
        panel:Show()
    end

    local function StyleDropdownPanel(panel)
        panel:EnableMouse(true)
        panel:Hide()
        pcall(function()
            panel:SetBackdrop({
                bgFile="Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
                tile=true, tileSize=16, edgeSize=12,
                insets={left=4,right=4,top=4,bottom=4},
            })
            panel:SetBackdropColor(0.02,0.02,0.025,0.99)
            panel:SetBackdropBorderColor(0.55,0.45,0.22,1)
        end)
    end

    local function AddDropdownRow(panel, entry, index, width, selectedFn, onSelect, color)
        local item = entry
        local row = CreateFrame("Button",nil,panel)
        row:SetSize(width - 10,24)
        row:SetPoint("TOPLEFT",5,-(5+(index-1)*24))
        row:EnableMouse(true)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        local check = row:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
        check:SetPoint("LEFT",7,0)
        check:SetText(">")
        local label = row:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        label:SetPoint("LEFT",check,"RIGHT",7,0)
        label:SetPoint("RIGHT",row,"RIGHT",-8,0)
        label:SetJustifyH("LEFT")
        label:SetText(item.label)
        if color then label:SetTextColor(color[1],color[2],color[3]) end
        row._entry, row._check, row._label = item, check, label
        row:SetScript("OnClick",function()
            onSelect(item)
            CloseDropdowns()
            pump.RefreshContext()
        end)
        panel._rows = panel._rows or {}
        panel._rows[#panel._rows+1] = row
        row._selectedFn = selectedFn
        return row
    end

    local function RefreshDropdown(panel)
        if not panel or not panel._rows then return end
        for _, row in ipairs(panel._rows) do
            local selected = row._selectedFn and row._selectedFn(row._entry)
            if selected then
                row._check:Show()
                row._label:SetTextColor(1,0.82,0.2)
            else
                row._check:Hide()
                local key = row._entry and row._entry.key
                local c = key and CLASS_COLOR[key]
                if c then row._label:SetTextColor(c[1],c[2],c[3])
                else row._label:SetTextColor(0.92,0.92,0.92) end
            end
        end
    end
    frame._CloseDropdowns = CloseDropdowns
    frame._RefreshDropdown = RefreshDropdown

    -- A plain menu row (no check mark): the "+" filter and Actions menus.
    -- Its click closes the menu first, then acts.
    local function AddMenuRow(panel, label, index, width, onClick)
        local row = CreateFrame("Button",nil,panel)
        row:SetSize(width - 10,24)
        row:SetPoint("TOPLEFT",5,-(5+(index-1)*24))
        row:EnableMouse(true)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row._label = row:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        row._label:SetPoint("LEFT",row,"LEFT",9,0)
        row._label:SetPoint("RIGHT",row,"RIGHT",-8,0)
        row._label:SetJustifyH("LEFT")
        row._label:SetText(label)
        row:SetScript("OnClick",function()
            CloseDropdowns()
            onClick()
        end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        return row
    end

    local function StyleSelectorButton(button)
        button:SetNormalFontObject("GameFontHighlightSmall")
        button:SetHighlightFontObject("GameFontNormalSmall")
        button:SetPushedTextOffset(0, -1)
        if not button._arrow then
            local arrow = button:CreateTexture(nil, "OVERLAY")
            arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
            arrow:SetSize(12, 12)
            arrow:SetPoint("RIGHT", button, "RIGHT", -7, 0)
            arrow:SetTexCoord(0, 1, 0, 1)
            button._arrow = arrow
        end
        local fs = button:GetFontString()
        if fs then
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", button, "LEFT", 9, 0)
            fs:SetPoint("RIGHT", button, "RIGHT", -22, 0)
            fs:SetJustifyH("CENTER")
        end
        pcall(function()
            button:SetBackdrop({
                bgFile="Interface\\Buttons\\WHITE8X8",
                edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
                tile=false, edgeSize=10,
                insets={left=2,right=2,top=2,bottom=2},
            })
            button:SetBackdropColor(0.025,0.03,0.04,0.96)
            button:SetBackdropBorderColor(0.38,0.38,0.42,0.95)
        end)
        button:SetScript("OnEnter", function(self)
            pcall(function() self:SetBackdropBorderColor(0.9,0.72,0.25,1) end)
        end)
        button:SetScript("OnLeave", function(self)
            pcall(function() self:SetBackdropBorderColor(0.38,0.38,0.42,0.95) end)
            GameTooltip:Hide()
        end)
    end

    -- The shared header: the Plan and Explore tabs, then Help; Reference
    -- stands at the right (FullUIWorkspaces.ApplyHeader places them).
    local navBar = CreateFrame("Frame",nil,frame)
    navBar:SetSize(332,24)
    navBar:SetPoint("TOPLEFT",18,-12)
    frame._navBar = navBar

    local exploreTab = CreateFrame("Button",nil,navBar,"UIPanelButtonTemplate")
    exploreTab:SetSize(110,22)
    exploreTab:SetPoint("LEFT",0,0)
    exploreTab:SetText("|cffffd200Build Library|r")
    exploreTab:Disable()

    local wishlistBtn = CreateFrame("Button",nil,navBar,"UIPanelButtonTemplate")
    wishlistBtn:SetSize(98,22)
    wishlistBtn:SetPoint("LEFT",exploreTab,"RIGHT",4,0)
    wishlistBtn:SetText("Wishlists")
    wishlistBtn:SetScript("OnClick",function()
        CloseDropdowns()
        frame:Hide()
        if Nexus.WishlistEditor then Nexus.WishlistEditor.Show() end
    end)

    -- Help is the guided setup coach (Help.OpenHelp; native QA test.163008);
    -- Reference beside it is the manual's Sharing page. Like the other
    -- navigation buttons each replaces this window, whose layer is above
    -- theirs; each opens a page only and shares, sends or changes nothing.
    frame._helpNav = CreateFrame("Button",nil,navBar,"UIPanelButtonTemplate")
    frame._helpNav:SetSize(56,22)
    frame._helpNav:SetPoint("LEFT",wishlistBtn,"RIGHT",4,0)
    frame._helpNav:SetText(T("library.button.help"))
    frame._helpNav:SetScript("OnClick",function()
        if Nexus.Help and Nexus.Help.OpenHelp then
            Nexus.Help.OpenHelp("sharing",function() CloseDropdowns(); frame:Hide() end)
        end
    end)
    frame._referenceNav = CreateFrame("Button",nil,navBar,"UIPanelButtonTemplate")
    frame._referenceNav:SetSize(84,22)
    frame._referenceNav:SetPoint("LEFT",frame._helpNav,"RIGHT",4,0)
    frame._referenceNav:SetText(T("library.button.reference"))
    frame._referenceNav:SetScript("OnClick",function()
        if Nexus.Help and Nexus.Help.OpenReference then
            Nexus.Help.OpenReference("sharing",function() CloseDropdowns(); frame:Hide() end)
        end
    end)

    -- Explore's two views. Builds is this window; Records opens the
    -- Leaderboard in its place, as the former Leaderboard tab did.
    frame._viewBuilds = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    frame._viewBuilds:SetSize(96,22)
    frame._viewBuilds:SetPoint("TOPLEFT",18,-50)
    frame._viewBuilds:Disable()
    frame._viewRecords = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    frame._viewRecords:SetSize(96,22)
    frame._viewRecords:SetPoint("LEFT",frame._viewBuilds,"RIGHT",4,0)
    frame._viewRecords:SetScript("OnClick",function()
        CloseDropdowns()
        frame:Hide()
        if Nexus.Leaderboard then Nexus.Leaderboard.Show() end
    end)
    if Nexus.FullUIWorkspaces then
        Nexus.FullUIWorkspaces.BindTabs(frame, "builds", {
            plan = wishlistBtn, builds = exploreTab,
        }, CloseDropdowns)
        Nexus.FullUIWorkspaces.BindViews(frame, "builds", {
            builds = frame._viewBuilds, records = frame._viewRecords,
        }, CloseDropdowns)
    end

    -- Search and sort ---------------------------------------------------
    searchBox = CreateFrame("EditBox","NexusBuildsSearch",frame,"InputBoxTemplate")
    frame._searchBox = searchBox
    searchBox:SetSize(165,22)
    searchBox:SetPoint("TOPLEFT",20,-78)
    searchBox:SetAutoFocus(false)
    searchBox:SetText(FilterSettings().search or "")
    searchBox:SetScript("OnTextChanged",function(self)
        if clearSearchBtn then
            if (self:GetText() or "") ~= "" then clearSearchBtn:Show()
            else clearSearchBtn:Hide() end
        end
        if suppressSearchChange then return end
        ControllerInstance().SetFilter("search", self:GetText() or "")
        pump.RefreshContext()
    end)
    local searchLabel = frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    frame._searchLabel = searchLabel
    searchLabel:SetPoint("LEFT",searchBox,"LEFT",6,0)
    searchLabel:SetText(T("library.placeholder.search"))
    searchBox:SetScript("OnEditFocusGained",function() searchLabel:Hide(); CloseDropdowns() end)
    searchBox:SetScript("OnEditFocusLost",function(self)
        if self:GetText() == "" then searchLabel:Show() end
    end)
    if (FilterSettings().search or "") ~= "" then searchLabel:Hide() end

    clearSearchBtn = CreateFrame("Button",nil,searchBox,"UIPanelButtonTemplate")
    frame._clearSearchBtn = clearSearchBtn
    clearSearchBtn:SetSize(82,18)
    clearSearchBtn:SetPoint("RIGHT",searchBox,"RIGHT",-2,0)
    clearSearchBtn:SetText(T("library.button.clear_search"))
    pcall(function() searchBox:SetTextInsets(6,86,0,0) end)
    if (FilterSettings().search or "") == "" then clearSearchBtn:Hide() end
    local function ClearSearch()
        local filters = FilterSettings()
        local requestedPage = ViewPage(filters)
        ControllerInstance().SetFilter("search", "")
        suppressSearchChange = true
        searchBox:SetText("")
        suppressSearchChange = false
        ControllerInstance().SetFilter("page", requestedPage)
        searchLabel:Show()
        clearSearchBtn:Hide()
        pump.RefreshContext()
    end
    clearSearchBtn:SetScript("OnClick",ClearSearch)

    -- key: the saved sort mode (a code); label: its shown name.
    local sorts={{key="dps",label=T("library.label.sort_dps")},{key="recent",label=T("library.label.sort_recent")},
        {key="title",label=T("library.label.sort_title")}}
    sortToggle = CreateFrame("Button",nil,frame)
    sortToggle:SetSize(126,22)
    sortToggle:SetPoint("LEFT",searchBox,"RIGHT",6,0)
    frame._sortToggle = sortToggle
    StyleSelectorButton(sortToggle)
    sortPanel = CreateFrame("Frame","NexusBuildSortPanel",UIParent)
    sortPanel:SetSize(134,#sorts*24+10)
    StyleDropdownPanel(sortPanel)
    for i,entry in ipairs(sorts) do
        AddDropdownRow(sortPanel,entry,i,134,
            function(item) return (FilterSettings().sortMode or "dps") == item.key end,
            function(item)
                ControllerInstance().SetFilter("sortMode", item.key)
            end)
    end
    sortToggle:SetScript("OnClick",function(self) OpenDropdown(sortPanel,self) end)
    sortToggle:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.sort_title"),1,1,1)
        GameTooltip:AddLine(T("library.tooltip.sort_body"),0.8,0.8,0.8,true)
        GameTooltip:Show()
    end)
    sortToggle:SetScript("OnLeave",function() GameTooltip:Hide() end)

    -- Filters -------------------------------------------------------------
    -- The class, the DPS-record requirement and the Mine scope keep their
    -- saved choices and their explanations; each is a chip while in force
    -- and a row of the "+" menu while it is not.

    local filterTips = {
        class = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(T("library.button.class_current"),1,0.82,0.2)
            GameTooltip:AddLine(T("library.tooltip.class_filter"),0.8,0.8,0.8,true)
            GameTooltip:Show()
        end,
        qualified = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(T("library.label.require_both_records"),1,0.82,0.2)
            GameTooltip:AddLine(T("library.tooltip.require_both_records"),0.8,0.8,0.8,true)
            GameTooltip:AddLine(T("library.tooltip.require_both_records_scope"),0.8,0.8,0.8,true)
            GameTooltip:Show()
        end,
        mine = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(T("library.button.scope_mine"),1,0.82,0.2)
            GameTooltip:AddLine(T("library.tooltip.scope_mine"),0.8,0.8,0.8,true)
            GameTooltip:AddLine(T("library.tooltip.scope_mine_not_my_builds"),0.65,0.65,0.65,true)
            GameTooltip:Show()
        end,
        search = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(T("library.button.clear_search"),1,0.82,0.2)
            GameTooltip:Show()
        end,
        all = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(T("library.button.scope_all"),1,0.82,0.2)
            GameTooltip:AddLine(T("library.tooltip.scope_all"),0.8,0.8,0.8,true)
            GameTooltip:Show()
        end,
        older = function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:AddLine(filterChips.Label("older", FilterSettings()),1,0.82,0.2)
            GameTooltip:AddLine(T("library.tooltip.recent_list"),0.8,0.8,0.8,true)
            GameTooltip:Show()
        end,
    }
    -- The saved filter a chip (off) or a menu row (on) stands for. The
    -- search has only its chip; the box itself puts it on. "allClasses" and
    -- "all" are the menu's All Classes and All Shared rows: the other
    -- choice of the class filter and of Mine, by name.
    local function ToggleFilter(name, on)
        if name == "search" then ClearSearch(); return end
        local controller = ControllerInstance()
        if name == "class" then controller.SetFilter("currentClassOnly", on)
        elseif name == "allClasses" then controller.SetFilter("currentClassOnly", false)
        elseif name == "qualified" then controller.SetFilter("qualifiedOnly", on)
        -- The one chip both ways: back to the recent list once the older
        -- builds are shown, and to them from its offer.
        elseif name == "older" then
            controller.SetFilter("recentOnly",
                filterChips.OlderState(controller.Filters()) == "shown")
        elseif name == "all" then controller.SetFilter("scope", "all")
        else controller.SetFilter("scope", on and "mine" or "all") end
        controller.ClearSelection()
        CloseDropdowns()
        pump.RefreshContext()
    end
    for _, name in ipairs(filterChips.order) do
        local chip = CreateFrame("Button",nil,frame)
        chip:SetSize(120,22)
        StyleSelectorButton(chip)
        -- A chip has no menu: its label ends in the remove mark instead.
        chip._arrow:Hide()
        chip:SetScript("OnClick",function() ToggleFilter(name, false) end)
        chip:SetScript("OnEnter",filterTips[name])
        chip:Hide()
        filterChips.widgets[name] = chip
    end
    frame._filterChips = filterChips.widgets

    -- "+" names no filter of its own: its menu rows carry the filters'
    -- names and explanations.
    frame._addFilterBtn = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    frame._addFilterBtn:SetSize(28,22)
    frame._addFilterBtn:SetText("+")
    -- The established named frame of the former class list is this menu.
    dropPanel = CreateFrame("Frame","NexusClassDropPanel",UIParent)
    StyleDropdownPanel(dropPanel)
    filterTips.allClasses = filterTips.class
    for index, name in ipairs({"class","qualified","mine","allClasses","all"}) do
        local row = AddMenuRow(dropPanel, "", index, 190,
            function() ToggleFilter(name, true) end)
        row:SetScript("OnEnter",filterTips[name])
        filterChips.rows[name] = row
    end
    frame._addFilterRows = filterChips.rows
    -- The bare "+" says on hover what its menu holds now.
    frame._addFilterBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.heading.browse_builds"),1,0.82,0.2)
        for _, name in ipairs({"class","qualified","mine","allClasses","all"}) do
            local row = filterChips.rows[name]
            if row:IsShown() then
                GameTooltip:AddLine(row._label:GetText(),0.8,0.8,0.8,true)
            end
        end
        GameTooltip:Show()
    end)
    frame._addFilterBtn:SetScript("OnLeave",function() GameTooltip:Hide() end)
    -- A menu as wide as its longest shown row label needs, and at least
    -- `minimum`: 5 px of panel inset and the row's own 9 and 8 px each side.
    -- wrapping, limit: one row whose label may wrap, and the room the menu
    -- has. That row widens the menu only up to the room; the other rows'
    -- labels are never narrowed.
    function filterChips.FitMenu(panel, rows, minimum, wrapping, limit)
        local width, wrapped = minimum, 0
        for _, row in pairs(rows) do
            if row:IsShown() then
                local need = math.ceil((tonumber(row._label:GetStringWidth()) or 0) + 27
                    + (row._labelInset or 0))
                if row == wrapping then wrapped = need else width = math.max(width, need) end
            end
        end
        width = math.max(width, math.min(wrapped, math.floor(limit or wrapped)))
        panel:SetWidth(width)
        for _, row in pairs(rows) do row:SetWidth(width - 10) end
    end
    frame._addFilterBtn:SetScript("OnClick",function(self)
        filterChips.FitMenu(dropPanel, filterChips.rows, 190)
        OpenDropdown(dropPanel,self)
    end)
    -- Chips and menu rows for the current saved filters. A filter the
    -- current scope does not apply (the DPS-record requirement in Mine) has
    -- neither. The class filter and Mine, while in force, have their other
    -- choice in the menu by name too (All Classes, All Shared), beside the
    -- chip that takes them off; so the menu always has a row.
    function filterChips.Refresh(fs)
        local shown = 0
        for _, name in ipairs(filterChips.order) do
            local chip, row = filterChips.widgets[name], filterChips.rows[name]
            local inForce = filterChips.InForce(name, fs)
            if inForce then
                chip:SetText(filterChips.Label(name, fs)
                    .. (filterChips.Removable(name, fs) and "  |cffff8080x|r" or ""))
                -- What a search includes is a statement, not a choice.
                if name == "older" and filterChips.OlderState(fs) == "search" then
                    chip:Disable()
                else
                    chip:Enable()
                end
                chip:Show()
            else
                chip:Hide()
            end
            if row then
                if inForce or (name == "qualified" and fs.scope == "mine") then
                    row:Hide()
                else
                    row._label:SetText(filterChips.Label(name, fs))
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT",5,-(5+shown*24))
                    row:Show()
                    shown = shown + 1
                end
            end
        end
        local function Offer(row, offered, label)
            if not offered then row:Hide(); return end
            row._label:SetText(label)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT",5,-(5+shown*24))
            row:Show()
            shown = shown + 1
        end
        Offer(filterChips.rows.allClasses, fs.currentClassOnly ~= false,
            T("library.button.class_all"))
        Offer(filterChips.rows.all, fs.scope == "mine", T("library.button.scope_all"))
        dropPanel:SetHeight(shown*24+10)
    end

    -- Sync strip ----------------------------------------------------------
    -- One strip under the list for the same Sync as before: its state text,
    -- the counters on request (Show details), Sync Now, and the Actions
    -- menu with the Sync mode choice and Share Build.
    local function RequestSyncNow()
        CloseDropdowns()
        local ok, err, available = ControllerInstance().RequestSync()
        if not available then return end
        if ok == nil then
            syncBtn:SetText(T("library.button.sync_preparing"))
            print("|cff7fd5ffNexus:|r " .. tostring(err and ShownReason(err) or T("library.chat.sync_preparing")))
        elseif ok then print("|cff7fd5ffNexus:|r " .. T("library.chat.sync_asking"))
        else print("|cffff6060Nexus:|r "..tostring(ShownReason(err))) end
    end
    syncBtn = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    syncBtn:SetSize(88,22)
    frame._syncBtn = syncBtn
    syncBtn:SetText(T("library.button.sync_now"))
    syncBtn:SetScript("OnClick",RequestSyncNow)
    syncBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.button.sync_now"),1,1,1)
        GameTooltip:AddLine(T("library.tooltip.sync_now"),0.8,0.8,0.8,true)
        local modeText = M.SyncModeLine()
        if modeText then GameTooltip:AddLine(modeText,1,0.82,0,true) end
        GameTooltip:AddLine(T("library.tooltip.sync_now_automatic_dps"),0.7,0.7,0.7,true)
        GameTooltip:AddLine(T("library.tooltip.sync_now_terms"),0.7,0.7,0.7,true)
        GameTooltip:Show()
    end)
    syncBtn:SetScript("OnLeave",function() GameTooltip:Hide() end)

    -- The counters (bundled, overlay, available, shown, results) are part
    -- of the strip's text only while Show details is on. View state only.
    frame._detailsBtn = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    frame._detailsBtn:SetSize(96,22)
    frame._detailsBtn:SetText(T("panel.button.details_show"))
    frame._detailsBtn:SetScript("OnClick",function()
        CloseDropdowns()
        frame._syncDetailsShown = not frame._syncDetailsShown
        RenderSyncStatus()
    end)

    frame._optionsBtn = CreateFrame("Button",nil,frame)
    frame._optionsBtn:SetSize(88,22)
    -- A button has no label region until its first SetText, so the label
    -- anchors of StyleSelectorButton reached nothing here and the label sat
    -- centred across the whole button, under the arrow. Actions gets its
    -- label region first, and that region ends where the arrow begins.
    frame._optionsBtn._label = frame._optionsBtn:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    frame._optionsBtn:SetFontString(frame._optionsBtn._label)
    StyleSelectorButton(frame._optionsBtn)
    frame._optionsBtn._label:ClearAllPoints()
    frame._optionsBtn._label:SetPoint("LEFT",frame._optionsBtn,"LEFT",9,0)
    frame._optionsBtn._label:SetPoint("RIGHT",frame._optionsBtn._arrow,"LEFT",-3,0)
    frame._optionsBtn._label:SetJustifyH("CENTER")
    frame._optionsBtn:SetText(T("library.heading.actions"))
    frame._optionsPanel = CreateFrame("Frame","NexusBuildOptionsPanel",UIParent)
    frame._optionsPanel:SetSize(190,3*24+10)
    StyleDropdownPanel(frame._optionsPanel)
    frame._optionsBtn:SetScript("OnClick",function(self)
        -- The menu opens leftwards from this button and stays inside the
        -- Library: when the saved choice's label is longer than that room
        -- (Russian at the largest font scale), it wraps in a taller row.
        local row, layout = frame._onRequestBtn, frame._responsiveLayout
        local box = layout and layout.boxes and layout.boxes.options
        row._paint()
        row._label:SetWidth(0)
        filterChips.FitMenu(frame._optionsPanel,
            {frame._modeBtn, frame._postBtn, row}, 190, row, box and box.x + box.w)
        row._label:SetWidth(row:GetWidth() - 35)
        row:SetHeight(math.max(24, math.ceil(tonumber(row._label:GetStringHeight()) or 0) + 8))
        frame._optionsPanel:SetHeight(2*24 + row:GetHeight() + 10)
        OpenDropdown(frame._optionsPanel,self,true)
    end)
    -- The one Sync mode choice. Opening it is a draft only.
    frame._modeBtn = AddMenuRow(frame._optionsPanel, T("library.button.sync_mode"), 1, 190,
        function() M.OpenSyncModeChoice() end)
    frame._modeBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("sync.title.mode_dialog"),1,1,1)
        GameTooltip:AddLine(T("library.tooltip.sync_mode"),0.8,0.8,0.8,true)
        GameTooltip:Show()
    end)
    local postBtn = AddMenuRow(frame._optionsPanel, T("library.button.share_build"), 2, 190,
        function() M.ShowPostBuild() end)
    frame._postBtn = postBtn
    postBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("library.tooltip.share_build_title"),1,1,1)
        GameTooltip:AddLine(T("library.tooltip.share_build_body"),0.8,0.8,0.8,true)
        GameTooltip:Show()
    end)

    -- The saved choice to load Community Builds only on request, as a check
    -- box row: the same setting as the Options row (CommunityBuilds
    -- OnRequestChoice). It applies from the next login or reload, which the
    -- hover and the chat line on turning it on say.
    local onRequestBtn = AddMenuRow(frame._optionsPanel,
        T("settings.label.community_on_request"), 3, 190,
        function() Nexus.CommunityBuilds.ToggleOnRequestChoice(true) end)
    frame._onRequestBtn = onRequestBtn
    onRequestBtn._labelInset = 18
    onRequestBtn._label:ClearAllPoints()
    onRequestBtn._label:SetPoint("LEFT",onRequestBtn,"LEFT",27,0)
    onRequestBtn._box = onRequestBtn:CreateTexture(nil,"ARTWORK")
    onRequestBtn._box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    onRequestBtn._box:SetSize(18,18)
    onRequestBtn._box:SetPoint("LEFT",onRequestBtn,"LEFT",5,0)
    onRequestBtn._check = onRequestBtn:CreateTexture(nil,"OVERLAY")
    onRequestBtn._check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    onRequestBtn._check:SetSize(18,18)
    onRequestBtn._check:SetPoint("CENTER",onRequestBtn._box,"CENTER",0,0)
    function onRequestBtn._paint()
        local enabled, writable = Nexus.CommunityBuilds.OnRequestChoice()
        if enabled then onRequestBtn._check:Show() else onRequestBtn._check:Hide() end
        if writable then onRequestBtn:Enable() else onRequestBtn:Disable() end
    end
    onRequestBtn:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine(T("settings.label.community_on_request"),1,1,1)
        GameTooltip:AddLine(T("settings.note.community_on_request"),0.8,0.8,0.8,true)
        GameTooltip:Show()
    end)

    resultText = frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    resultText:SetPoint("TOPLEFT",20,-108)
    resultText:SetSize(180,16)
    resultText:SetJustifyH("LEFT")
    frame._resultText = resultText

    prevPageBtn = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    prevPageBtn:SetSize(48,20)
    prevPageBtn:SetPoint("TOPLEFT",202,-104)
    prevPageBtn:SetText(T("library.button.page_prev"))
    frame._prevPageBtn = prevPageBtn
    prevPageBtn:SetScript("OnClick",function()
        local page = ViewPage(FilterSettings())
        if page <= 1 then return end
        ControllerInstance().SetFilter("page", page - 1)
        if scrollBar then scrollBar.value = 0 end
        pump.RefreshContext()
    end)

    pageText = frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    pageText:SetPoint("TOPLEFT",254,-108)
    pageText:SetSize(62,16)
    pageText:SetJustifyH("CENTER")
    frame._pageText = pageText

    nextPageBtn = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    nextPageBtn:SetSize(48,20)
    nextPageBtn:SetPoint("TOPLEFT",320,-104)
    nextPageBtn:SetText(T("library.button.page_next"))
    frame._nextPageBtn = nextPageBtn
    nextPageBtn:SetScript("OnClick",function()
        ControllerInstance().SetFilter("page", ViewPage(FilterSettings()) + 1)
        if scrollBar then scrollBar.value = 0 end
        pump.RefreshContext()
    end)

    syncStatusText = frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    frame._syncStatusText = syncStatusText
    syncStatusText:SetPoint("TOPLEFT",378,-108)
    syncStatusText:SetSize(632,14)
    syncStatusText:SetJustifyH("LEFT")
    -- The responsive layout sizes this region to the rows its text needs.
    syncStatusText:SetJustifyV("TOP")
    -- Diagnostics (the catalog version) are on hover, not in the line
    -- (RenderSyncStatus sets the full text).
    if Nexus.LayoutMetrics and type(Nexus.LayoutMetrics.FullTextTooltip) == "function" then
        frame._syncStatusHit = Nexus.LayoutMetrics.FullTextTooltip(syncStatusText, frame)
    end

    -- Left: scrollable card list -----------------------------------------
    -- Clip region (SetClipsChildren is retail-only on 3.3.5 -- same class
    -- of API as SetColorTexture; wrap defensively so everything below still
    -- gets created even if this call throws)
    local listClip = CreateFrame("Frame",nil,frame)
    listClip:SetPoint("TOPLEFT",20,-130)
    listClip:SetPoint("BOTTOMLEFT",20,20)
    listClip:SetWidth(480)
    frame._listClip = listClip
    pcall(function() listClip:SetClipsChildren(true) end)

    scrollFrame = CreateFrame("ScrollFrame",nil,listClip)
    scrollFrame:SetAllPoints(listClip)
    scrollFrame:EnableMouseWheel(true)

    scrollChild = CreateFrame("Frame",nil,scrollFrame)
    scrollChild:SetWidth(460)
    scrollChild:SetHeight(1)     -- set dynamically in Refresh
    scrollFrame:SetScrollChild(scrollChild)

    -- Simple scroll offset tracking -- no template, no SetVerticalScroll,
    -- just keep an offset and SetVerticalScroll via pcall (different API
    -- names across WoW versions).
    scrollBar = { value = 0, min = 0, max = 0 }  -- plain table, no template
    local function SetScroll(val)
        val = math.max(scrollBar.min, math.min(scrollBar.max, val))
        scrollBar.value = val
        pcall(function() scrollFrame:SetVerticalScroll(val) end)
        if renderBuildWindow and frame and frame:IsShown()
            and not virtualBinding then
            pump.Rebind("scroll", true)
        end
    end
    scrollBar.SetValue = function(_, val) SetScroll(val) end
    scrollBar.GetValue = function(_) return scrollBar.value end
    scrollBar.SetMinMaxValues = function(_, mn, mx) scrollBar.min = mn; scrollBar.max = mx end
    scrollBar.GetMinMaxValues = function(_) return scrollBar.min, scrollBar.max end

    scrollFrame:SetScript("OnMouseWheel",function(_,delta)
        SetScroll(scrollBar.value - delta * CARD_HEIGHT * 3)
    end)
    scrollFrame:SetScript("OnSizeChanged", function()
        if renderBuildWindow and frame and frame:IsShown()
            and not virtualBinding then
            pump.Rebind("resize", false)
        end
    end)
    frame._virtualListScrollFrame = scrollFrame

    local emptyState = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyState:SetPoint("TOPLEFT", listClip, "TOPLEFT", 20, 34)
    emptyState:SetSize(400, 80)
    emptyState:SetJustifyH("CENTER")
    emptyState:SetJustifyV("TOP")
    if emptyState.SetWordWrap then emptyState:SetWordWrap(true) end
    emptyState:Hide()
    frame._emptyState = emptyState
    -- The empty list's message is as tall as its wrapped text needs, from the
    -- layout's box down to the foot of the list (LayoutMetrics.WrapHeight,
    -- never below the conservative text model, as the status card beside
    -- it). Under the empty library's Sync Now the layout's box stands: that
    -- message is short and the button is placed under the box. Native
    -- test.99077 (Russian, ElvUI): the filter's explanation was longer than
    -- the fixed box and was cut with "..." while the card beside it wrapped.
    frame._fitEmptyState = function()
        local box, list = frame._emptyStateBox, frame._emptyListBox
        local metrics = Nexus.LayoutMetrics
        if not (box and list and emptyState:IsShown() and metrics and metrics.WrapHeight) then return end
        if frame._emptyAction and frame._emptyAction:IsShown() then
            emptyState:SetSize(box.w, box.h)
            return
        end
        local height = metrics.WrapHeight(emptyState, box.w, box.h)
        if metrics.TextRows and metrics.ConservativeText then
            local scale = metrics.RuntimeMetrics and metrics.RuntimeMetrics() or 1
            local _, line = metrics.ConservativeText(scale)
            height = math.max(height, metrics.TextRows(emptyState:GetText() or "", box.w, scale) * line)
        end
        local room = list.y + list.h - box.y
        emptyState:SetHeight(math.max(box.h, math.min(height, room)))
    end
    -- The empty library's way out, in the list itself: the same Sync Now
    -- as the strip's. A list that filters emptied names those filters
    -- instead; their chips stand above it.
    frame._emptyAction = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
    frame._emptyAction:SetSize(150,22)
    frame._emptyAction:SetText(T("library.button.sync_now"))
    frame._emptyAction:Hide()
    frame._emptyAction:SetScript("OnClick",RequestSyncNow)
    frame._emptyAction:SetScript("OnEnter",syncBtn:GetScript("OnEnter"))
    frame._emptyAction:SetScript("OnLeave",syncBtn:GetScript("OnLeave"))

    -- Right: detail panel ------------------------------------------------
    EnsureDetailPanel(frame)
    frame._detailPanel = detailPanel
    detailPanel:ClearAllPoints()
    detailPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", 520, -130)
    detailPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -20, 20)
    detailPanel:SetFrameLevel(frame:GetFrameLevel() + 10)

    -- One face and size for the control rows and the Sync strip: every
    -- control's label, in each button state (normal, hover, disabled), the
    -- search text and its hint, the menu rows and the page line use the Nexus
    -- normal font (it follows the Nexus font scale). Set per widget, after
    -- the window-wide font pass, so a template's state change cannot bring
    -- back a different size. No
    -- game font object and no other window is changed; the templates,
    -- handlers, Sync and sharing controls are untouched.
    local controlRows = {
        buttons={sortToggle,frame._addFilterBtn,frame._detailsBtn,syncBtn,
            frame._optionsBtn,frame._emptyAction,prevPageBtn,nextPageBtn,
            clearSearchBtn},
        texts={searchBox,searchLabel,resultText,pageText,
            frame._modeBtn._label,postBtn._label,frame._onRequestBtn._label},
    }
    for _, name in ipairs(filterChips.order) do
        controlRows.buttons[#controlRows.buttons+1] = filterChips.widgets[name]
        local row = filterChips.rows[name]
        if row then controlRows.texts[#controlRows.texts+1] = row._label end
    end
    frame._nexusControlFonts = controlRows
    frame._nexusNormalizeFonts = function()
        local LM = Nexus.LayoutMetrics
        if not (LM and LM.FontObject) then return false end
        local normal = LM.FontObject("normal")
        for _, button in ipairs(controlRows.buttons) do
            for _, setter in ipairs({"SetNormalFontObject","SetHighlightFontObject",
                "SetDisabledFontObject"}) do
                if type(button[setter]) == "function" then pcall(button[setter], button, normal) end
            end
            local label = type(button.GetFontString) == "function" and button:GetFontString()
            if label then pcall(label.SetFontObject, label, normal) end
        end
        for _, text in ipairs(controlRows.texts) do pcall(text.SetFontObject, text, normal) end
        return true
    end

    -- Style the static browser controls once. Dynamic cards are created from
    -- an already dark template and do not need a full recursive restyle on
    -- every refresh.
    if Nexus.Theme then Nexus.Theme.StyleTree(frame) end
    M.ApplyResponsiveLayout(true)
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplyFontTree then
        Nexus.LayoutMetrics.ApplyFontTree(frame,"normal")
        Nexus.LayoutMetrics.ApplyFontTree(dropPanel,"normal")
        Nexus.LayoutMetrics.ApplyFontTree(sortPanel,"normal")
        Nexus.LayoutMetrics.ApplyFontTree(frame._optionsPanel,"normal")
        frame._nexusOwnedFonts = true
        -- The window-wide pass above reached the header and the rows too;
        -- give them back their own fonts.
        frame._nexusNormalizeFonts()
        if Nexus.FullUIWorkspaces and Nexus.FullUIWorkspaces.ApplyHeader then
            Nexus.FullUIWorkspaces.ApplyHeader(frame, frame, {
                title=frame._titleText, help=frame._helpNav,
                reference=frame._referenceNav,
            })
        end
    end
    return frame
end


function M.GetSelectedBuildForPanel()
    if not frame or not frame:IsShown() then return nil end
    return ControllerInstance().SelectedBuild()
end

function M.GetSelectedBuildForPanelKey()
    if not frame or not frame:IsShown() then return nil, 0, 0 end
    return ControllerInstance().SelectedBuildKey()
end

function M.VirtualStats()
    local out = {}
    for key, value in pairs(virtualStats) do out[key] = value end
    out.selectedId = SelectedId()
    out.refreshDirty = refreshDirty
    out.savedImport = ControllerInstance().SavedImportStats()
    return out
end

local function ReadViewStatus()
    local controller = ControllerInstance()
    if not (controller and type(controller.ViewDiagnosticState) == "function") then
        return {}
    end
    local ok, value = pcall(controller.ViewDiagnosticState)
    return ok and type(value) == "table" and value or {}
end

RenderSyncStatus = function(receiveCount)
    if not (syncStatusText and Nexus and Nexus.Sync) then return end
    local sync = Nexus.Sync
    local published = viewDiagnostic.publishedPage > 0
    local base = published and {} or ReadViewStatus()
    local bundled = published and viewDiagnostic.bundledCount
        or (base.bundledCount or 0)
    local overlay = published and viewDiagnostic.overlayCount
        or (base.overlayCount or 0)
    local available = published and viewDiagnostic.availableCount
        or (base.availableCount or 0)
    local shown = viewDiagnostic.displayedCount or 0
    local results = viewDiagnostic.resultCount or 0
    local version = published and viewDiagnostic.catalogVersion
        or (base.catalogVersion or "unversioned")
    local receiving = type(sync.IsReceiving) == "function"
        and sync.IsReceiving() == true
    -- The counters line: what this client holds and lists. It is in the
    -- strip only while Show details is on, and always in the hover.
    local countsLine
    if receiving then
        receiveCount = tonumber(receiveCount)
            or (type(sync.LastSyncNewCount) == "function"
                and tonumber(sync.LastSyncNewCount())) or 0
        local remaining = type(sync.ReceiveTimeLeft) == "function"
            and tonumber(sync.ReceiveTimeLeft()) or 0
        -- M5R-NB18: IsReceiving is the window in which answers are accepted
        -- (a time, not evidence that anything arrives), so it is "listening
        -- for answers"; "new" is what this client stored. Reception in
        -- progress is the Leaderboard's "N receiving" (inbound transfers).
        local line, source = TF("library.status.sync_listening", {
            seconds=Count(math.ceil(math.max(0,remaining))), new=Count(receiveCount),
            bundled=Count(bundled), overlay=Count(overlay), available=Count(available),
            shown=Count(shown), results=Count(results)})
        if source == "unavailable" then
            -- The code-owned English row when even the English template
            -- cannot render (a count the seam refuses, such as a fraction).
            line = string.format(
                "Listening for answers %ds (%d new); %d bundled + %d overlay; %d available; %d shown of %d results",
                math.ceil(math.max(0,remaining)),receiveCount,bundled,overlay,
                available,shown,results)
        end
        countsLine = "|cff4dff80" .. line .. "|r"
    else
        local stats = type(sync.Stats) == "function" and sync.Stats() or {}
        local received = type(stats) == "table"
            and (tonumber(stats.received) or 0) or 0
        local added = type(sync.LastSyncNewCount) == "function"
            and (tonumber(sync.LastSyncNewCount()) or 0) or 0
        -- The catalog version is a diagnostic: it is on hover (below), not
        -- in the line.
        local counts = {bundled=Count(bundled), overlay=Count(overlay), available=Count(available),
            shown=Count(shown), results=Count(results)}
        if received > 0 then
            counts.added = Count(added)
            countsLine = "|cff888888" .. TF("library.status.sync_counts_added", counts) .. "|r"
        else
            countsLine = "|cff888888" .. TF("library.status.sync_counts_idle", counts) .. "|r"
        end
    end
    local syncStats = type(sync.Stats) == "function" and sync.Stats() or {}
    local preparing = syncStats.preparingRequest == true
    -- Preparing is a state, not a counter: it is stated with details off too.
    if preparing then countsLine = "|cff7fd5ff" .. T("library.status.sync_preparing") .. "|r" end
    local lines = {}
    -- The latest Share of this session keeps its own line here, so its state
    -- is still stated after the form or this window is closed and reopened.
    lines[#lines+1] = ShareStatusLine()
    -- The current Sync mode is stated in every mode, with what it does.
    local modeText = SyncModeLine()
    if modeText then lines[#lines+1] = "|cffffd100" .. modeText .. "|r" end
    local rest = table.concat(lines, "\n")
    local full = rest ~= "" and (countsLine .. "\n" .. rest) or countsLine
    local detailsShown = frame and frame._syncDetailsShown == true
    syncStatusText:SetText((detailsShown or preparing) and full or rest)
    if frame and frame._detailsBtn then
        frame._detailsBtn:SetText(T(detailsShown and "panel.button.details_hide"
            or "panel.button.details_show"))
    end
    if syncBtn then syncBtn:SetText(SyncButtonLabel(preparing and "Preparing..."
        or receiving and "Listening..." or "Sync Now")) end
    -- On hover: the whole line and its diagnostics (LayoutMetrics
    -- FullTextTooltip reads _nexusFullText).
    syncStatusText._nexusFullText = full
        .. "\n|cff888888" .. TF("library.tooltip.catalog_version", {version=tostring(version)}) .. "|r"
    -- The status region holds every row of this text. Its rows are measured
    -- against the width the layout gave it; only a change of rows re-lays
    -- the window (once), so ordinary refreshes reuse the current geometry.
    local metrics = Nexus.LayoutMetrics
    local layout = frame and frame._responsiveLayout
    local box = type(layout) == "table" and layout.boxes and layout.boxes.status
    if box and metrics and type(metrics.CommunityStatusRows) == "function" then
        local rows = metrics.CommunityStatusRows(syncStatusText:GetText(),
            box.w, layout.scale)
        if rows ~= frame._nexusStatusRows then
            frame._nexusStatusRows = rows
            M.ApplyResponsiveLayout(true)
        end
    end
end

-- The Sync mode choice beside Sync Now. A successful Apply only re-renders
-- this view's status line so it states the new mode; it requests nothing.
function M.OpenSyncModeChoice()
    return SyncModeDialog.Open(frame, function()
        if frame and frame:IsShown() then RenderSyncStatus() end
    end)
end

function M.DiagnosticSnapshot()
    local base = ReadViewStatus()
    local current = viewDiagnostic.projectionCurrent == true
    local receiving = false
    local sync = Nexus and Nexus.Sync
    if sync and type(sync.IsReceiving) == "function" then
        local ok, value = pcall(sync.IsReceiving)
        receiving = ok and value == true
    end
    local shown = frame and frame:IsShown() or false
    local dirty = refreshDirty or not current
    local reason
    if not shown then reason = "hidden"
    elseif viewDiagnostic.projectionError then reason = "projection-error"
    elseif base.filterScope == "mine" and (base.savedImportPending
        or viewDiagnostic.importRetryPending) then
        reason = virtualStats.lastImportError ~= nil
            and "saved-import-error" or "saved-import"
    elseif viewDiagnostic.projectionPending then reason = "projection-pending"
    elseif dirty and receiving and viewDiagnostic.publishedPage > 0 then
        reason = "sync-receiving"
    elseif dirty then reason = "dirty"
    elseif viewDiagnostic.publishedPage == 0 then reason = "not-published"
    else reason = "none" end
    local shownSearch = base.filterSearchActive == true
    if viewDiagnostic.publishedPage > 0 then shownSearch = viewDiagnostic.searchActive end
    return {
        schema=1,view="community",
        catalogCount=base.catalogCount or 0,
        bundledCount=viewDiagnostic.publishedPage > 0
            and viewDiagnostic.bundledCount or (base.bundledCount or 0),
        overlayCount=viewDiagnostic.publishedPage > 0
            and viewDiagnostic.overlayCount or (base.overlayCount or 0),
        availableCount=viewDiagnostic.publishedPage > 0
            and viewDiagnostic.availableCount or (base.availableCount or 0),
        filterMatchedCount=viewDiagnostic.filterMatchedCount,
        qualifyingCount=viewDiagnostic.qualifyingCount,
        -- A player's own change waiting for its publication (read-only).
        interactivePending=M._interactiveRefresh == true,
        resultCount=viewDiagnostic.resultCount,
        displayedCount=viewDiagnostic.displayedCount,
        searchActive=shownSearch,
        catalogVersion=viewDiagnostic.publishedPage > 0
            and viewDiagnostic.catalogVersion
            or (base.catalogVersion or "unversioned"),
        requestedPage=base.requestedPage or 1,
        publishedPage=viewDiagnostic.publishedPage,
        pageCount=viewDiagnostic.publishedPage > 0
            and lastPublishedPageCount or 0,
        publishedRows=viewDiagnostic.publishedPage > 0
            and virtualStats.results or 0,
        filterScope=base.filterScope or "all",
        filterClass=base.filterClass or "UNAVAILABLE",
        filterCurrentClassOnly=base.filterCurrentClassOnly ~= false,
        filterQualifiedOnly=base.filterQualifiedOnly == true,
        filterSearchActive=base.filterSearchActive == true,
        filterSort=base.filterSort or "dps",filterCategory="builds",
        projectionError=viewDiagnostic.projectionError == true,
        projectionCurrent=current,projectionPending=
            viewDiagnostic.projectionPending == true,
        projectionDirty=dirty,savedImportPending=
            base.savedImportPending == true,
        savedImportPhase=base.savedImportPhase or "unknown",
        savedImportError=virtualStats.lastImportError ~= nil,
        shareStatusError=virtualStats.lastStatusError ~= nil,
        syncReceiving=receiving,
        lastPublicationAge=PublicationAge(viewDiagnostic.publishedAt),
        blockedReason=reason,
    }
end

function M.MarkDataDirty()
    if not refreshDirty then
        refreshDirty = true
        virtualStats.dirtyMarks = virtualStats.dirtyMarks + 1
    end
    viewDiagnostic.pump.InvalidateStalePending()
    viewDiagnostic.projectionCurrent = false
    -- Data churn does not erase a failure or release its retry deadline.
    return true
end

function M.ScrollTo(offset)
    if not scrollBar then return false end
    scrollBar:SetValue(tonumber(offset) or 0)
    return true
end

------------------------------------------------------------------------
-- Refresh  (called every tick while open, and whenever data changes)
------------------------------------------------------------------------

function M.RenderRefresh(respectHold, statusAlreadyRefreshed)
    viewDiagnostic.pump.InvalidateStalePending()
    -- Status has its own failure owner. Automatic label failure cannot block
    -- independent Library work, including before/without main frame creation.
    if not statusAlreadyRefreshed then viewDiagnostic.pump.Status(false, false) end
    if respectHold and viewDiagnostic.projectionError
        and viewDiagnostic.pump.now < viewDiagnostic.pump.failBackoffUntil then
        return false, "failed"
    end
    if not frame or not frame:IsShown() then return end
    M.ApplyResponsiveLayout(false)

    -- Update control labels
    local fs = FilterSettings()
    filterChips.Refresh(fs)
    if sortToggle then
        if fs.sortMode == "class" or not fs.sortMode then fs.sortMode = "dps" end
        local labels={dps="library.label.sort_dps",recent="library.label.sort_recent",title="library.label.sort_title"}
        sortToggle:SetText(TF("library.button.sort_label", {sort=T(labels[fs.sortMode] or labels.dps)}))
        sortToggle:Show()
    end
    if frame._RefreshDropdown then frame._RefreshDropdown(sortPanel) end

    -- A page click is cheap state too. Show the requested page immediately
    -- while retaining both the last-good rows and their last published bound
    -- until the deferred projection can clamp and publish the new result.
    local requestedPage = ViewPage(fs)
    local visiblePageCount = math.max(requestedPage, lastPublishedPageCount)
    if pageText then
        pageText:SetText(string.format("%d / %d", requestedPage,
            visiblePageCount))
    end
    if prevPageBtn and nextPageBtn then
        if requestedPage > 1 then prevPageBtn:Enable()
        else prevPageBtn:Disable() end
        if requestedPage < visiblePageCount then nextPageBtn:Enable()
        else nextPageBtn:Disable() end
    end

    -- Import/projection work may be deferred for many frames. Keep the cheap
    -- filter, scope, sort, and page controls truthful before that gate so the
    -- visible browser never looks frozen while its last-good rows stay bound.
    local controller = ControllerInstance()
    local importPending = type(controller.HasPendingSavedLoadoutImport) == "function"
        and controller.HasPendingSavedLoadoutImport()
    -- Show may finish the real import before the next frame callback.
    if not importPending and not viewDiagnostic.importRetryPending then
        virtualStats.lastImportError = nil
    end
    if fs.scope == "mine" and (importPending or viewDiagnostic.importRetryPending) then
        refreshDirty = true
        -- The rows still shown are the last published ones, not the result
        -- of the current filters.
        -- Still a source literal (help_action_first lints it; see Stop Sharing).
        if resultText then resultText:SetText("|cff7fd5ff" .. T("library.status.updating_results") .. "|r") end
        frame._emptyState:Hide()
        frame._emptyAction:Hide()
        frame._resultsStale = true
        viewDiagnostic.projectionPending = false
        viewDiagnostic.projectionCurrent = false
        RenderSyncStatus()
        RefreshDetailPanel(SelectedId(), true)
        return false, "pending"
    end

    local pendingBuildRevision, pendingDpsRevision = viewDiagnostic.pump.Revisions()
    local builds, projectionSummary, projectionError =
        Measure("community.projection", SortedBuilds)
    -- Record the real request result before any host label can throw.
    viewDiagnostic.projectionPending = type(builds) ~= "table"
        and projectionError == "pending"
    if viewDiagnostic.projectionPending then
        viewDiagnostic.pump.pendingBuildRevision = pendingBuildRevision
        viewDiagnostic.pump.pendingDpsRevision = pendingDpsRevision
    end
    if type(builds) ~= "table" then
        if projectionError == "pending" then
            refreshDirty = true
            if resultText then resultText:SetText("|cff7fd5ff" .. T("library.status.updating_results") .. "|r") end
            -- "No builds match the current ... filters" belongs to the last
            -- published result, not to the filters now being prepared.
            frame._emptyState:Hide()
            frame._emptyAction:Hide()
            -- Until the next publication (a scroll or resize re-binds the
            -- last rows, but must not show their empty text again).
            frame._resultsStale = true
            viewDiagnostic.projectionPending = true
            viewDiagnostic.projectionCurrent = false
            RenderSyncStatus()
            RefreshDetailPanel(SelectedId(), true)
            return false, "pending"
        end
        refreshDirty = true
        viewDiagnostic.projectionPending = false
        viewDiagnostic.projectionError = true
        viewDiagnostic.projectionCurrent = false
        virtualStats.dataFailures = virtualStats.dataFailures + 1
        virtualStats.lastDataError = viewDiagnostic.pump.ErrorText(projectionError or "Community projection failed")
        -- Retain this actual projection failure before any further label
        -- attempt; a secondary presentation fault must not bypass its hold.
        viewDiagnostic.pump.Note()
        return false, projectionError
    end
    -- The clamp is view state only (ViewPage); nothing is saved here.
    if projectionSummary then
        local requested = math.max(1, math.floor(tonumber(fs.page) or 1))
        frame._nexusPageView = requested ~= projectionSummary.page
            and {requested = requested, shown = projectionSummary.page} or nil
        fs.page = projectionSummary.page
    end
    if projectionSummary then
        viewDiagnostic.bundledCount = math.max(0,math.floor(tonumber(
            projectionSummary.bundledCount) or 0))
        viewDiagnostic.overlayCount = math.max(0,math.floor(tonumber(
            projectionSummary.overlayCount) or 0))
        viewDiagnostic.availableCount = math.max(0,math.floor(tonumber(
            projectionSummary.availableCount) or 0))
        viewDiagnostic.filterMatchedCount = math.max(0,math.floor(tonumber(
            projectionSummary.filterMatchedCount) or 0))
        viewDiagnostic.qualifyingCount = math.max(0,math.floor(tonumber(
            projectionSummary.qualifyingCount) or 0))
        viewDiagnostic.resultCount = math.max(0,math.floor(tonumber(
            projectionSummary.resultCount) or 0))
        viewDiagnostic.displayedCount = math.max(0,math.floor(tonumber(
            projectionSummary.displayedCount) or #builds))
        viewDiagnostic.searchActive = projectionSummary.searchActive == true
        local olderHidden = math.max(0,math.floor(tonumber(
            projectionSummary.olderHiddenCount) or 0))
        if olderHidden ~= viewDiagnostic.olderHiddenCount then
            -- The older-builds chip carries this count: it and the row it
            -- stands in follow the publication that changed it.
            viewDiagnostic.olderHiddenCount = olderHidden
            filterChips.Refresh(fs)
            M.ApplyResponsiveLayout(false)
        end
        viewDiagnostic.catalogVersion = tostring(
            projectionSummary.catalogVersion or "unversioned"):sub(1,64)
    end
    RenderSyncStatus()
    lastPublishedPageCount = math.max(1,
        tonumber(projectionSummary and projectionSummary.pageCount) or 1)
    if pageText and projectionSummary then
        pageText:SetText(string.format("%d / %d",
            projectionSummary.page or 1, projectionSummary.pageCount or 1))
    end
    if prevPageBtn and nextPageBtn then
        local page = projectionSummary and projectionSummary.page or 1
        local pageCount = projectionSummary and projectionSummary.pageCount or 1
        if page > 1 then prevPageBtn:Enable() else prevPageBtn:Disable() end
        if page < pageCount then nextPageBtn:Enable() else nextPageBtn:Disable() end
    end
    frame._resultsStale = false
    if resultText then
        local first = projectionSummary and projectionSummary.first or 0
        local last = projectionSummary and projectionSummary.last or #builds
        local total = projectionSummary and projectionSummary.filteredTotal or #builds
        resultText:SetText("|cffd8c7a0" .. TF("library.status.showing_range", {
            first=Count(first), last=Count(last), total=Count(total)}) .. "|r")
    end
    -- #21 Stage A: what the last completed bind of THIS publication showed.
    -- A scroll whose window, rows, data revisions, selection, layout and
    -- checked-out cards all still match only moves the ScrollFrame, which
    -- SetScroll has already done. Any other change, or any failure, rebinds.
    local boundWindow = nil
    local BOUND_FIELDS = {
        "cards", "active", "count", "visibleH", "first", "last", "maxOffset",
        "layout", "selected", "stale", "buildRevision", "dpsRevision",
    }
    local function BoundWindowKey(virtual, visibleH)
        local buildRevision, dpsRevision = viewDiagnostic.pump.Revisions()
        return {
            cards=activeCards, active=#activeCards, count=#builds,
            visibleH=visibleH, first=virtual.first, last=virtual.last,
            maxOffset=virtual.maxOffset,
            layout=frame and frame._responsiveLayout or false,
            selected=SelectedId() or false,
            stale=frame and frame._resultsStale or false,
            buildRevision=buildRevision, dpsRevision=dpsRevision,
        }
    end
    local function SameBoundWindow(virtual, visibleH)
        if not boundWindow or refreshDirty or #builds == 0 then return false end
        if not (scrollBar and scrollBar.value == virtual.offset) then return false end
        local key = BoundWindowKey(virtual, visibleH)
        for _, field in ipairs(BOUND_FIELDS) do
            if key[field] ~= boundWindow[field] then return false end
        end
        return true
    end
    -- An ordinary row's card data for this publication (independent
    -- performance review of 9131: each window change copied every bound
    -- row's complete record, all its Echoes, through BuildCatalog.Get). An
    -- ordinary record is read once per publication and kept here as a
    -- private shallow copy whose Echo list is cut to the icons a card can
    -- show (MAX_ROW_ICONS), with the whole count in _nexusEchoTotal. Saved
    -- Build mirrors and invalid rows are read live on every bind, as before
    -- (their destination and projection are not a function of the ID). The
    -- copies belong to this closure (a new publication starts empty) and are
    -- dropped when the build library revision changes; nothing else reads
    -- them. Clicks, the tooltip, selection and the detail panel read by ID.
    local rowData, rowDataRevision = {}, nil
    local function OrdinaryRowData(projected)
        local identity = Nexus and Nexus.Identity
        if not (identity and type(identity.SavedMirrorKind) == "function"
            and identity.SavedMirrorKind(projected) == "ordinary") then
            return nil
        end
        local buildRevision = viewDiagnostic.pump.Revisions()
        if rowDataRevision ~= buildRevision then
            rowData, rowDataRevision = {}, buildRevision
        end
        local cached = rowData[projected.id]
        if cached ~= nil then return cached or nil end
        local full = LoadBuild(projected.id)
        if type(full) ~= "table" or identity.SavedMirrorKind(full) ~= "ordinary" then
            -- Not an ordinary record after all: always read live.
            rowData[projected.id] = false
            return nil
        end
        local data = {}
        for key, value in pairs(full) do
            if key ~= "echoes" then data[key] = value end
        end
        local echoes = type(full.echoes) == "table" and full.echoes or {}
        data.echoes = {}
        for i = 1, math.min(#echoes, MAX_ROW_ICONS) do data.echoes[i] = echoes[i] end
        data._nexusEchoTotal = #echoes
        rowData[projected.id] = data
        return data
    end
    renderBuildWindow = function(reason)
        if virtualBinding then return end
        virtualBinding = true
        local ok, err = pcall(function()
    local rowHeight = CARD_HEIGHT + 4
    local visibleH = math.max(100,
        (scrollFrame and scrollFrame:GetHeight()) or 458)
    local virtual = Nexus.VirtualList.Window(
        #builds, rowHeight, visibleH,
        scrollBar and scrollBar.value or 0, 2)
    if reason == "scroll" and SameBoundWindow(virtual, visibleH) then
        -- The bound cards stay; only the reported offset follows the view.
        virtualStats.offset = virtual.offset
        return
    end
    boundWindow = nil
    ReleaseAllCards()
    ReleaseAllHeaders()
    local cardLayout = frame and frame._responsiveLayout
        and frame._responsiveLayout.card or {
            width=460,titleWidth=250,dpsWidth=178,contentWidth=428,
            gap=6,iconCapacity=12,
        }

    local yOffset = (virtual.first - 1) * rowHeight
    local lastClass = "__none__"
    local showHeaders = false

    for index = virtual.first, virtual.last do
        local projected = builds[index]
        local b = OrdinaryRowData(projected) or LoadBuild(projected.id) or projected
        b.displayAuthor = projected.displayAuthor
        b.displayTitle = projected.displayTitle
        b.displayDescription = projected.displayDescription
        b.publicIdentityKey = projected.publicIdentityKey
        b.publicIdentityVerified = projected.publicIdentityVerified
        b._nexusDps = projected._nexusDps
        b._nexusBestDps = projected._nexusBestDps
        b._nexusQualified = projected._nexusQualified
        b._nexusQualification = projected._nexusQualification
        local bClass = (b.class or "UNKNOWN"):upper()
        if bClass == "" then bClass = "UNKNOWN" end

        -- Class header when sorted by class and not filtered
        if showHeaders and bClass ~= lastClass then
            lastClass = bClass
            local h = GetHeader(scrollChild)
            h:SetWidth(cardLayout.width)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yOffset)
            local c = CLASS_COLOR[bClass] or {0.8,0.8,0.8}
            h.label:SetTextColor(c[1],c[2],c[3])
            h.label:SetText(CLASS_LABEL[bClass] or bClass)
            activeHeaders[#activeHeaders+1] = h
            yOffset = yOffset + 26
        end

        -- Build card
        local card = GetCard(scrollChild)
        -- Check cards into the active set before binding data so the failure
        -- path can always reclaim a partially bound card.
        activeCards[#activeCards+1] = card
        card:SetWidth(cardLayout.width)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yOffset)
        card.buildId = b.id

        -- Selection highlight
        if b.id == SelectedId() then
            card.selectedHighlight:Show()
        else
            card.selectedHighlight:Hide()
        end

        -- Use a stable class-themed icon instead of a question mark.
        pcall(function() card.classIcon:SetTexture(CLASS_ICON[bClass] or "Interface\\Icons\\INV_Misc_QuestionMark") end)

        -- Title (class colored)
        local c = CLASS_COLOR[bClass] or {1,1,1}
        card.title:SetTextColor(c[1],c[2],c[3])
        card.title:SetWidth(cardLayout.titleWidth)
        card.author:SetWidth(cardLayout.titleWidth)
        card.destination:SetWidth(math.max(80,cardLayout.width-80))
        card.echoCount:SetWidth(cardLayout.dpsWidth)
        card.dpsBreakdown:SetWidth(cardLayout.dpsWidth)
        local rawTitle = tostring(b.title or "")
        local fullTitle = b.displayTitle
            or (Nexus.Identity and Nexus.Identity.DisplaySafeText
                and Nexus.Identity.DisplaySafeText(rawTitle, 1024, true))
            or T("library.value.invalid_title")
        local titleChars = math.max(12,math.floor(cardLayout.titleWidth
            / (6 * ((frame._responsiveLayout and frame._responsiveLayout.scale)
                or 1))))
        local truncatedTitle = Nexus.LayoutMetrics
            and Nexus.LayoutMetrics.Truncate(rawTitle,titleChars) or rawTitle
        local displayTitle = Nexus.Identity and Nexus.Identity.DisplaySafeText
            and Nexus.Identity.DisplaySafeText(truncatedTitle, 1024, true)
            or T("library.value.invalid_title")
        card._fullTitle,card._displayTitle = fullTitle,displayTitle
        card.title:SetText(displayTitle)
        -- The owner part of the author line (who, and whether the owner is
        -- established), reused by an incomplete build's waiting line below.
        local identityTag = ""
        do
            local ownerTag = ""
            if IsSavedMirror(b) then ownerTag = "  |cff66ccff" .. T("library.label.row_saved_build") .. "|r"
            elseif IsOwnBuild(b) then ownerTag = "  |cffffd200" .. T("library.label.row_your_build") .. "|r" end
            local qualityTag = ""
            if b._nexusQualified == false then
                qualityTag = qualityTag .. "  |cffffa040" .. T("library.label.row_missing_dps_record") .. "|r"
            end
            if bClass == "UNKNOWN" then
                qualityTag = qualityTag .. "  |cffaaaaaa" .. T("library.label.row_class_not_supplied") .. "|r"
            end
            -- M4 (UX-14): a shared row whose owner the presentation layer did
            -- not establish says so on the row itself (the detail already
            -- carries the same note). Display only; no owner inference.
            identityTag = ownerTag
            if b.publicIdentityVerified == false and ownerTag == "" then
                qualityTag = qualityTag .. "  |cff999999" .. T("library.label.row_owner_not_established") .. "|r"
                identityTag = "  |cff999999" .. T("library.label.row_owner_not_established") .. "|r"
            end
            local displayAuthor = b.displayAuthor
                or (Nexus.Identity and Nexus.Identity.DisplaySafeText
                    and Nexus.Identity.DisplaySafeText(
                        b.author or "?", 1024, false))
                or T("library.value.owner_unknown")
            card.author:SetText(TF("library.label.by_owner", {name=displayAuthor})..ownerTag..qualityTag)
        end
        if IsSavedMirror(b) then
            if b.destinationWishlistName then
                local displayText = Nexus and Nexus.Identity
                    and Nexus.Identity.DisplaySafeText
                local destinationName = displayText
                    and displayText(b.destinationWishlistName, 1024, false)
                    or T("library.value.wishlist")
                -- M4 (UX-13): the Wishlist's copies found in this Saved
                -- Build (CommunityController EchoProgress), a different unit
                -- from run or planned copies. An unknown total is said as
                -- unavailable, never replaced by a guessed 79.
                local userText = Nexus and Nexus.UserText
                local count = userText and userText.CountText
                    and userText.CountText("savedBuild", b.destinationProgress, b.destinationTotal)
                    or T("library.status.row_wishlist_copies_unavailable")
                card.destination:SetText(string.format("|cffffd200%s|r %s  |cff66ff99%s|r",
                    T("library.label.row_assigned_wishlist"), destinationName, count))
            else
                card.destination:SetText("|cff999999" .. T("library.label.row_no_wishlist_assigned") .. "|r")
            end
            card.destination:Show()
        else
            card.destination:SetText("")
            card.destination:Hide()
        end

        -- Echo icons
        local echoes = b.echoes or {}
        -- A cached ordinary row keeps only the icons a card shows; its whole
        -- count is _nexusEchoTotal.
        local echoTotal = b._nexusEchoTotal or #echoes
        local shown = math.min(#echoes,MAX_ROW_ICONS,
            cardLayout.iconCapacity or MAX_ROW_ICONS)
        for i, ic in ipairs(card.icons) do
            if i <= shown then
                ic:SetTexture(SpellIcon(echoes[i].spellId))
                pcall(function() ic:SetVertexColor(1,1,1) end)
                ic:Show()
            else
                ic:Hide()
            end
        end
        local extra = echoTotal - shown
        card.moreText:ClearAllPoints()
        card.moreText:SetPoint("LEFT",card.icons[math.max(1,shown)],"RIGHT",6,0)
        card.moreText:SetText(extra > 0 and ("|cffff9040+"..extra.."|r") or "")
        if echoTotal > 0 then
            do
                -- Public Community rows already carry the revision-scoped
                -- dual-record summary. Never fall back to per-build DPS reads
                -- from the renderer if that projection invariant is broken.
                local dps = b._nexusDps or {
                    dummy=0,lk=0,best=0,average=0,count=0,
                }
                if dps.count == 2 then
                    -- M4 (UX-14): the headline is one category's record, so it
                    -- names that category (the best single record decides it).
                    local headline = T(dps.lk > dps.dummy and "library.label.category_lich_king"
                        or dps.dummy > dps.lk and "library.label.row_category_dummy"
                        or "library.label.row_both_records")
                    card.echoCount:SetText(string.format(
                        "|cff4dff80%s|r |cff999999(%s)|r",
                        TF("library.label.row_best_dps", {dps=DpsText(dps.best)}), headline))
                    card.dpsBreakdown:SetText(string.format(
                        "%s  |cff777777•|r  %s  |cff777777•|r  %s",
                        TF("library.label.row_dps_dummy", {dps=DpsText(dps.dummy)}),
                        TF("library.label.row_dps_lich_king", {dps=DpsText(dps.lk)}),
                        TF("library.label.row_dps_average", {dps=DpsText(dps.average)})))
                elseif dps.dummy > 0 then
                    card.echoCount:SetText("|cff4dff80" .. TF("library.label.row_dps", {dps=DpsText(dps.dummy)}) .. "|r")
                    card.dpsBreakdown:SetText(T("library.label.category_dummy"))
                elseif dps.lk > 0 then
                    card.echoCount:SetText("|cff4dff80" .. TF("library.label.row_dps", {dps=DpsText(dps.lk)}) .. "|r")
                    card.dpsBreakdown:SetText(T("library.label.category_lich_king"))
                else
                    card.echoCount:SetText("|cff777777" .. T("library.label.row_no_dps_record") .. "|r")
                    card.dpsBreakdown:SetText("")
                end
            end
        else
            card.echoCount:SetText("|cffffd200" .. T("library.status.row_syncing_loadout") .. "|r")
            card.dpsBreakdown:SetText("")
            card.title:SetTextColor(0.65,0.65,0.65)
            local displayAuthor = b.displayAuthor
                or (Nexus.Identity and Nexus.Identity.DisplaySafeText
                    and Nexus.Identity.DisplaySafeText(
                        b.author or "?", 1024, false))
                or T("library.value.owner_unknown")
            card.author:SetText(TF("library.label.by_owner", {name=displayAuthor})..identityTag
                .."  |cff777777" .. T("library.status.row_waiting_for_echoes") .. "|r")
        end
        -- The hover's full owner and status line is the line as finally
        -- shown (after every branch above), so a reused row never carries
        -- an earlier build's or branch's text.
        card._fullAuthor = card.author:GetText()

        card.mineBadge:Hide()
        card.addBtn:SetText(T("library.button.view_build"))
        card.addBtn:SetSize(52,22)
        card.addBtn:Show()
        card.record = nil

        yOffset = yOffset + rowHeight
    end

    -- Empty state
    if #builds == 0 then
        local total = projectionSummary and projectionSummary.total or 0
        if not projectionSummary then
            -- The bounded whole-collection read says whether it is complete;
            -- an incomplete read is not a count of zero.
            local map, complete = Store()
            if complete then
                for _ in pairs(map) do total=total+1 end
            else
                total = nil
            end
        end
        -- Unknown (incomplete read), empty catalog and no match stay
        -- distinct. Only the empty catalog has an action here (Sync Now); a
        -- list that filters emptied names them, as their chips above do.
        local msg, offerSync = nil, false
        if total == nil then
            msg = T("library.status.list_unreadable")
        elseif total == 0 then
            msg = T("library.heading.list_empty") .. "\n\n" .. T("library.body.list_empty")
            -- While answers are awaited the strip's own button says so.
            local sync = Nexus and Nexus.Sync
            offerSync = not (sync and type(sync.IsReceiving) == "function"
                and sync.IsReceiving() == true)
        elseif projectionSummary and (tonumber(projectionSummary.filterMatchedCount) or 0) > 0
            and (tonumber(projectionSummary.olderHiddenCount) or 0) == 0 then
            -- Scope, class and search matched builds; only the DPS-records
            -- requirement left none. The empty list names that filter with
            -- its own explanation instead of four possible filters.
            msg = T("leaderboard.body.no_both_records") .. "\n\n|cffffd200"
                .. T("library.label.require_both_records") .. "|r\n" .. T("library.tooltip.require_both_records")
        else
            -- The filters in force are named, as their chips name them.
            -- The older-builds chip is named only as its offer: its other
            -- states narrow nothing.
            local filters = FilterSettings()
            local names, labels = filterChips.Active(filters)
            if names[#names] == "older" and filterChips.OlderState(filters) ~= "offer" then
                labels[#labels] = nil
            end
            msg = T("library.status.list_no_match")
            if #labels > 0 then
                msg = msg .. "\n\n|cffffd200" .. table.concat(labels, "\n") .. "|r"
            end
        end
        if not frame._resultsStale then
            frame._emptyState:SetText(msg)
            frame._emptyState:Show()
            if offerSync then frame._emptyAction:Show() else frame._emptyAction:Hide() end
            if frame._fitEmptyState then frame._fitEmptyState() end
        end
        scrollChild:SetHeight(80)
        scrollBar:SetMinMaxValues(0,0)
        scrollBar.value = 0
        pcall(function() scrollFrame:SetVerticalScroll(0) end)
        -- No results: the list's own empty message speaks; the detail area
        -- is left clear rather than asking for a selection from no rows.
        if detailPanel then detailPanel._nexusShownId = nil; detailPanel:Hide() end
        HideDetailStatus()
    else
        frame._emptyState:Hide()
        frame._emptyAction:Hide()
        scrollChild:SetHeight(math.max(virtual.contentHeight, 10))
        scrollBar:SetMinMaxValues(0, virtual.maxOffset)
        scrollBar.value = virtual.offset
        pcall(function() scrollFrame:SetVerticalScroll(virtual.offset) end)
    end
    virtualStats.results = #builds
    virtualStats.active = #activeCards
    virtualStats.peakActive = math.max(virtualStats.peakActive, #activeCards)
    virtualStats.first, virtualStats.last = virtual.first, virtual.last
    virtualStats.offset, virtualStats.maxOffset = virtual.offset, virtual.maxOffset
    virtualStats.selectedVisible = false
    for index = virtual.first, virtual.last do
        if builds[index] and builds[index].id == SelectedId() then
            virtualStats.selectedVisible = true
            break
        end
    end
    if reason == "scroll" then
        virtualStats.scrollBinds = virtualStats.scrollBinds + 1
    elseif reason == "resize" then
        virtualStats.resizeBinds = virtualStats.resizeBinds + 1
    else
        virtualStats.dataBinds = virtualStats.dataBinds + 1
    end
    boundWindow = BoundWindowKey(virtual, visibleH)
        end)
        virtualBinding = false
        if not ok then
            boundWindow = nil
            pcall(ReleaseAllCards)
            pcall(ReleaseAllHeaders)
            virtualStats.active = 0
            virtualStats.first, virtualStats.last = 1, 0
            virtualStats.selectedVisible = false
            error(err, 0)
        end
    end
    Measure("community.render", renderBuildWindow, "data")
    virtualStats.dataRefreshes = virtualStats.dataRefreshes + 1
    local projections = Nexus and Nexus.ViewProjections
    if projections and type(projections.RecordBind) == "function" then
        projections.RecordBind("builds")
    end
    local peerDebug = Nexus and Nexus.PeerDebug
    if peerDebug and type(peerDebug.IsEnabled) == "function"
        and peerDebug.IsEnabled() and type(peerDebug.Record) == "function" then
        pcall(peerDebug.Record, "community_publication", {
            outcome="published",rows=#builds,
            page=projectionSummary and projectionSummary.page or 1,
        })
        local selected = type(peerDebug.SelectedBuild) == "function"
            and peerDebug.SelectedBuild() or nil
        if selected then
            local included = false
            for index = 1, math.min(#builds, 200) do
                if builds[index] and builds[index].id == selected then
                    included = true
                    break
                end
            end
            local reason
            if not included and type(projections.ExplainBuild) == "function" then
                local ok, explained = pcall(projections.ExplainBuild,
                    selected, FilterSettings())
                if ok then reason = explained end
            end
            pcall(peerDebug.Record, "community_result", {
                id=selected,outcome=included and "included" or "outside_page",
                rows=#builds,page=projectionSummary and projectionSummary.page or 1,
                reason=reason,
            })
        end
    end

    -- Detail panel
    RefreshDetailPanel(SelectedId())

    viewDiagnostic.publishedAt = ClockNow()
    viewDiagnostic.publishedPage = math.max(1, math.floor(tonumber(
        projectionSummary and projectionSummary.page) or requestedPage))
    viewDiagnostic.projectionPending = false
    viewDiagnostic.projectionError = false
    viewDiagnostic.projectionCurrent = true
    virtualStats.lastDataError = nil
    refreshDirty = false
    M._interactiveRefresh = nil
    -- v26: cards and headers this render made or reused on a lifted Library
    -- are recorded (from their parent's default) and laid out with it now,
    -- so a pooled frame never carries a lifted level as its default.
    local metrics = Nexus.LayoutMetrics
    if frame and metrics and type(metrics.ReapplyOwned) == "function" then pcall(metrics.ReapplyOwned, frame) end
    return true
end


    function M.SetViewMode(mode)
        if mode == "dummy" or mode == "lk" then
            if frame then frame:Hide() end
            if Nexus.Leaderboard then Nexus.Leaderboard.Show(mode) end
            return
        end
        M.Refresh()
    end

    function M.Show()
        Measure("community.frame.ensure", EnsureFrame)
        M.PrepareOpenImport()
        M.ApplyResponsiveLayout(false)
        if Nexus.Panel and Nexus.Panel.AttachMenuFrame then
            Nexus.Panel.AttachMenuFrame(frame)
        end
        if Nexus.Theme and Nexus.Theme.StyleWindow then
            Nexus.Theme.StyleWindow(frame, 0.96)
        end
        if Nexus.Panel and Nexus.Panel.CloseOtherWindows then
            Nexus.Panel.CloseOtherWindows("NexusCommunityBuildsFrame")
        end
        -- v23 (native 163028): the Support report page shares this window's
        -- DIALOG level 50 and would draw through it, so the window opened last
        -- is the one shown. Its own public Hide is display only: the copied
        -- summary, notes and stored report stay as they are.
        local support = Nexus.SupportReportUI
        if support and type(support.Hide) == "function" then pcall(support.Hide) end
        frame:Show()
        M.Refresh()
        -- v26 (native X1): over the game's shown "Select an Echo" control in
        -- this strata, the Library's own frames are laid out above it
        -- (levels only; its FULLSCREEN_DIALOG forms and TOOLTIP menus stay).
        local metrics = Nexus.LayoutMetrics
        if metrics and type(metrics.LiftOwned) == "function" then pcall(metrics.LiftOwned, frame) end
    end

    function M.Hide()
        if not frame then return end
        -- Hide drives PauseFrameUpdates (OnHide): OnUpdate cleared, menus shut.
        -- Share/Edit popups are separate UIParent frames and keep their own
        -- lifetime so an in-flight Share status line can finish while closed.
        frame:Hide()
    end

    function M.IsShown()
        return frame and frame:IsShown() or false
    end

    return M
end

Nexus.CommunityInternals.Renderer = Renderer
