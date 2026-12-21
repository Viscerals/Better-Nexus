-- Issue #163: one discoverable Settings surface over the existing owners.
-- This window never owns a preference or writes one when opened. Its controls
-- invoke the same guarded menu callbacks that were already shipped.
--
-- Four sections by effect, on the left: Auto, Look & display, Sharing &
-- notices, Help & support. A section's page is one scrolling list. It starts
-- with a read-only "Now" box (what is in effect, said in the owners' own
-- words), and every row under it is drawn as what it is: a check box for a
-- permission that is on or off, a round mark for one choice among several, a
-- button for an action, plain text for a fact.
Nexus = Nexus or {}
local M = {}
Nexus.SettingsWindow = M

local frame, title, scroll, content, nowBox
local sectionButtons, pools = {}, {}
local selected = "auto"
-- The page is the scroll area's own width; the client's scroll bar stands to
-- its right.
local WIDTH, HEIGHT = 620, 500
local NAV_WIDTH, PAGE_LEFT, PAGE_TOP, PAGE_WIDTH = 160, 190, 50, 392
local COLUMN_GAP, GROUP_GAP, ROW_GAP, NOW_PAD, ACTION_WIDTH = 16, 14, 4, 10, 280
-- Full visible-UI localization (guide family, settings.* keys). Each visible
-- English label below is a reviewed catalog meaning, looked up through
-- Nexus.Localization when it is shown (never cached here); without the seam
-- or for a key it cannot show, the exact English beside the key is shown.
-- Section and category ids and Sync mode values are identities and are never
-- shown or translated. Rows from other owners (Panel, Theme, SyncModePolicy)
-- arrive already worded by them. Every label wraps to the width it has, so a
-- translated one is shown whole. The window title is "Nexus Options"
-- (settings.title.window), the same word as the Options menu button.
local function T(key, english)
    local seam = Nexus.Localization
    if type(seam) ~= "table" or type(seam.Text) ~= "function" then return english end
    local text, source = seam.Text(key)
    if source == "unavailable" then return english end
    return text
end
local function TF(key, args, english)
    local seam = Nexus.Localization
    if type(seam) ~= "table" or type(seam.Format) ~= "function" then return english end
    local text, source = seam.Format(key, args)
    if source == "unavailable" then return english end
    return text
end
-- A category is one owner's rows, under its own name and note. `summary` is
-- the owner's one-line statement of the current choice, where its rows do not
-- carry one.
local categories = {
    {id="automation", label="Automation", labelKey="settings.label.category_automation", note="Changing a permission uses Nexus's existing controls. Opening this page never starts Auto or spends Orbs.",
        noteKey="settings.note.category_automation"},
    {id="sync", label="Share & Sync", labelKey="settings.label.category_sync", tab="Sync", tabKey="settings.tab.sync", note="The library's Sync choices and Share use their existing explicit controls.",
        noteKey="settings.note.category_sync"},
    {id="appearance", label="Appearance", labelKey="settings.label.category_appearance", note="Style and colour change only how Nexus windows look; they do not change gameplay.",
        noteKey="settings.note.category_appearance",
        summary=function()
            local theme = Nexus.Theme
            if not (theme and type(theme.Summary) == "function") then return nil end
            local summary = tostring(theme.Summary())
            return TF("panel.menu.appearance", {summary=summary}, "Appearance: " .. summary)
        end},
    {id="language", label="Language", labelKey="settings.label.category_language", note="A language choice applies after reload or login. Some text remains English in this build.",
        noteKey="settings.note.category_language",
        summary=function()
            local panel = Nexus.Panel
            return panel and type(panel.LanguageMenuLabel) == "function" and panel.LanguageMenuLabel() or nil
        end},
    {id="display", label="Display", labelKey="settings.label.category_display", note="Display choices affect the local HUD. Server Difficulty is available only when detected.",
        noteKey="settings.note.category_display"},
    {id="notices", label="Notices", labelKey="settings.label.category_notices", note="Choose which update notices to show; this does not install or download an update.",
        noteKey="settings.note.category_notices"},
    {id="support", label="Help & Support", labelKey="settings.label.category_support", note="These views read information. Preparing a report remains a separate action inside Support.",
        noteKey="settings.note.category_support"},
}
local byId = {}
for _, entry in ipairs(categories) do byId[entry.id] = entry end

-- The sections, each the categories of one effect in the columns of its page.
-- A category id opens its section (M.Select), so the routes that name a
-- category (Options > Open Settings..., Help) keep working.
local sections = {
    {id="auto", label="Auto", labelKey="help.tab.rolling", columns={{"automation"}}},
    {id="look", label="Look & display", labelKey="settings.label.section_look",
        columns={{"appearance"}, {"display", "language"}}},
    {id="sharing", label="Sharing & notices", labelKey="settings.label.section_sharing",
        columns={{"sync", "notices"}}},
    {id="help", label="Help & Support", labelKey="settings.label.category_support", columns={{"support"}}},
}
local sectionById, sectionOf = {}, {}
for _, section in ipairs(sections) do
    sectionById[section.id] = section
    for _, column in ipairs(section.columns) do
        for _, id in ipairs(column) do sectionOf[id] = section end
    end
end

local function Plain(value)
    return tostring(value or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

-- The rows of an owner's menu. A row's `kind` is how it is drawn: `check`
-- ("toggle" for an on/off permission, "choice" for one of several) where the
-- owner ticks it, "action" where it only has a click, else "status". Its
-- `heading` is the menu title it stands under. A row that only opens a list
-- has no action of its own here: its words say the current choice (`now`),
-- and its choices follow under its hover title (else those words) unless the
-- list has a title of its own.
local function AddMenuRows(out, items, check, heading)
    for _, item in ipairs(items or {}) do
        if type(item) ~= "table" or type(item.text) ~= "string" then
        elseif item.isTitle then
            heading = Plain(item.text)
        elseif type(item.func) == "function" or item.disabled or type(item.menuList) == "table" then
            local clickable = type(item.func) == "function"
            local opens = not clickable and type(item.menuList) == "table"
            local text = Plain(item.text)
            out[#out+1] = {id=item.nexusId, text=text, route=item.nexusRoute,
                action=not item.disabled and item.func or nil,
                checked=item.checked == true, disabled=item.disabled == true, language=item.nexusLanguage,
                detail=Plain(item.tooltipText or ""), heading=heading, now=opens or nil,
                kind=(item.checked ~= nil and not item.notCheckable) and check
                    or clickable and "action" or "status"}
            if opens then AddMenuRows(out, item.menuList, check, Plain(item.tooltipTitle or text)) end
        end
    end
end

-- The rows under one Options section, chosen by the section's stable
-- identity (Panel's nexusSection), never by its shown, possibly translated,
-- title. They are read from Panel's whole list, which also holds the rows the
-- short Options menu leaves to this window.
local function MoreSection(section)
    local panel = Nexus.Panel
    if not (panel and type(panel.MoreMenuItems) == "function") then return {} end
    local out, current = {}, nil
    for _, item in ipairs(panel.MoreMenuItems(nil, true)) do
        if item.isTitle then current = item.nexusSection
        elseif current == section then AddMenuRows(out, {item}, "choice") end
    end
    return out
end

-- One of this window's own routes: a button, its explanation shown under it.
local function Route(label, fn, detail, heading)
    return {text=label, action=fn, detail=detail or "", kind="action", inline=true, heading=heading}
end

function M.Categories()
    local ids = {}
    for _, entry in ipairs(categories) do ids[#ids+1] = entry.id end
    return ids
end

function M.Sections()
    local ids = {}
    for _, section in ipairs(sections) do ids[#ids+1] = section.id end
    return ids
end

-- The shown words of a section or category (its stable id stays the identity).
local function Label(entry) return T(entry.labelKey, entry.label) end
local SYNC_MODE_KEYS = {automatic="settings.value.sync_automatic", manual="settings.value.sync_manual",
    off="settings.value.sync_off"}

-- A fresh, read-only model. No callback is invoked while it is assembled.
function M.Rows(category)
    local out, panel = {}, Nexus.Panel
    local identity = function(fn) return fn end
    if category == "automation" then
        if panel and type(panel.AutomationMenuItems) == "function" then
            AddMenuRows(out, panel.AutomationMenuItems(identity), "toggle")
        end
        -- The owner's list opens with the session's Auto state, which no row
        -- here changes.
        if out[1] and out[1].kind == "status" then out[1].now = true end
        -- A row that reports a state and whose click only opens the Wishlist
        -- Editor read as a button that was neither a switch nor plainly a
        -- link (native 99076-99079: "Lock Wishlist Echoes (autoLockEchoes):
        -- off; set in the Wishlist Editor..." in a button). Here the state is
        -- a line of text and the click is a button named for what it opens.
        -- The owner's words, state and action are unchanged; no switch is
        -- added.
        for index = #out, 1, -1 do
            local row = out[index]
            if row.route == "wishlistEditor" and row.kind == "action" then
                -- This window is drawn above the editor (DIALOG strata), so
                -- the editor opened under it with its middle covered (native
                -- fa6029fa, both languages). Once the editor is showing this
                -- window closes, as its Close does; if the editor did not
                -- open, this window stays as it is.
                local open = row.action
                table.insert(out, index + 1, {text=T("help.button.topic_wishlists", "Open Wishlist Editor"),
                    action=function()
                        open()
                        local editor = _G.NexusEditorFrame
                        if editor and type(editor.IsShown) == "function" and editor:IsShown() then M.Hide() end
                    end, detail=row.text, heading=row.heading, kind="action",
                    route="wishlistEditorOpen"})
                row.kind, row.action = "status", nil
            end
        end
    elseif category == "sync" then
        local policy = Nexus.SyncModePolicy
        local mode = policy and type(policy.Mode) == "function" and policy.Mode() or "unknown"
        local names = {automatic="Automatic", manual="Manual", off="Off"}
        local modeName = names[mode] and T(SYNC_MODE_KEYS[mode], names[mode])
            or T("settings.value.sync_unknown", "Unknown")
        local english = "Current Sync: " .. (names[mode] or "Unknown")
        -- The detail is the mode owner's display sentence (DisplayText where
        -- provided; Text stays raw English for code that compares it).
        local display = policy and (type(policy.DisplayText) == "function" and policy.DisplayText or policy.Text)
        out[#out+1] = {text=TF("settings.label.current_sync", {mode=modeName}, english), disabled=true,
            detail=type(display) == "function" and display(mode) or "", kind="status", now=true, inline=true}
        out[#out+1] = Route(T("settings.button.open_library_sync", "Open Build Library / Sync choices"), function()
            if Nexus.CommunityBuilds and type(Nexus.CommunityBuilds.Show) == "function" then
                Nexus.CommunityBuilds.Show()
            end
        end, T("settings.note.library_sync_dialog", "The library's own Sync dialog asks before applying a choice."))
        -- The saved choice to load Community Builds only on request. Off
        -- unless the player turns it on; read at the next login or reload. The
        -- same saved choice as the Build Library's own control.
        local library = Nexus.CommunityBuilds
        if library and type(library.OnRequestChoice) == "function" then
            local enabled, writable = library.OnRequestChoice()
            out[#out+1] = {id="community_on_request", kind="toggle", checked=enabled, disabled=not writable,
                text=T("settings.label.community_on_request", "Load Community Builds only when I ask"),
                detail=T("settings.note.community_on_request", "Other players' builds are not read at login: the Build Library and Leaderboard load only when you ask for them there. Your saved builds are kept and your own DPS records are still saved. Applies from the next login or /reload."),
                action=writable and function() library.ToggleOnRequestChoice() end or nil}
        end
    elseif category == "appearance" then
        local theme = Nexus.Theme
        if theme and type(theme.MenuItems) == "function" then AddMenuRows(out, theme.MenuItems(), "choice") end
    elseif category == "language" then
        if panel and type(panel.LanguageMenuItems) == "function" then
            AddMenuRows(out, panel.LanguageMenuItems(identity), "choice")
        end
    elseif category == "display" then
        -- The two local HUD choices, by their stable row identities, then the
        -- panel's own size list.
        for _, item in ipairs(MoreSection("settings")) do
            if item.id == "dps_records" or item.id == "hud_mode" then
                out[#out+1] = item
            end
        end
        if panel and type(panel.PanelSizeMenuItem) == "function" then
            AddMenuRows(out, {panel.PanelSizeMenuItem()}, "choice")
        end
    elseif category == "notices" then
        out = MoreSection("notices")
    elseif category == "support" then
        out[#out+1] = Route(T("settings.button.guided_setup", "Guided setup"), function()
            if Nexus.Help and Nexus.Help.OpenGuide then Nexus.Help.OpenGuide() end
        end, T("settings.note.guided_setup", "Opens or resumes the step-by-step coach; it never enables Auto by navigation."))
        out[#out+1] = Route(T("settings.button.welcome_information", "Welcome information"), function()
            if Nexus.QuickStart and Nexus.QuickStart.ShowSetup then Nexus.QuickStart.ShowSetup() end
        end, T("settings.note.welcome_information", "Secondary information-only Welcome; the guided coach is the separate row above."))
        -- The two diagnostic views stand under their own short title.
        local support = T("settings.tab.support", "Support")
        out[#out+1] = Route(T("settings.button.support_report", "Support report"), function()
            if Nexus.SupportReportUI and Nexus.SupportReportUI.Show then Nexus.SupportReportUI.Show() end
        end, nil, support)
        out[#out+1] = Route(T("settings.button.log_viewer", "Log viewer"), function()
            if Nexus.LogViewer and Nexus.LogViewer.Show then Nexus.LogViewer.Show() end
        end, nil, support)
    end
    if #out == 0 then
        out[1] = {text=T("settings.status.not_available", "This setting is not available yet."), disabled=true,
            kind="status"}
    end
    return out
end

-- A section's page, read once: the lines of its Now box (each category's
-- summary, then its rows that say the current state) and, per column, each
-- category with its rows.
local function SectionModel(section)
    local model = {now={}, columns={}}
    for index, column in ipairs(section.columns) do
        local groups = {}
        for _, id in ipairs(column) do
            local entry, rows = byId[id], M.Rows(id)
            local summary = entry.summary and entry.summary()
            if summary then model.now[#model.now+1] = {text=summary} end
            for _, row in ipairs(rows) do
                if row.now then model.now[#model.now+1] = row end
            end
            groups[#groups+1] = {entry=entry, rows=rows}
        end
        model.columns[index] = groups
    end
    return model
end

-- The lines of a section's read-only Now box. Reads only.
function M.Now(id)
    local section = sectionById[id]
    return section and SectionModel(section).now or {}
end

-- Re-read at click time; a row that changed while the window was open is
-- refreshed rather than accidentally invoking the next option in its place.
function M.Activate(category, index, expectedText)
    local row = M.Rows(category)[index]
    if not row or not row.action or (expectedText and row.text ~= expectedText) then
        M.Refresh()
        return false
    end
    row.action()
    M.Refresh()
    return true
end

local function StyledButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, height)
    button:SetText(text)
    if Nexus.Theme and Nexus.Theme.StyleButton then Nexus.Theme.StyleButton(button, true) end
    return button
end

local function SetRole(label, role)
    if Nexus.Theme and Nexus.Theme.StyleLabel then Nexus.Theme.StyleLabel(label, role) end
end

-- A wrapped label of its owner's own, in a Theme role.
local function WrappedLabel(owner, font, role)
    local label = owner:CreateFontString(nil, "OVERLAY", font)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    if label.SetWordWrap then label:SetWordWrap(true) end
    SetRole(label, role)
    owner._nexusFullLabel = label
    return label
end

-- The height a label needs at a width (LayoutMetrics.WrapHeight: the client's
-- wrapped height, or its conservative model).
local function WrapHeight(label, width, minimum)
    local metrics = Nexus.LayoutMetrics
    if metrics and type(metrics.WrapHeight) == "function" then
        return (metrics.WrapHeight(label, width, minimum))
    end
    label:SetWidth(width)
    label:SetHeight(minimum)
    return minimum
end

-- The height of a line shown whole (the Auto page's note), and its label's.
-- The client's wrapped reading is the line's height unless the client's own
-- measures disprove it: text wider than the line (GetStringWidth) cannot
-- stand in fewer lines than that width takes, each at least the font's size
-- high. A disproved or uncheckable reading gives way to the conservative
-- text model. Native test.99076 (English): the note was one line high and
-- cut after "Opening this pa...". Native test.99077 (Russian, ElvUI): the
-- model's three lines over the client's two left an empty band and pushed
-- the page's last row out of the first view, so a reading that stands is
-- not raised.
-- The label alone is `spare` higher than a reading that stands (the empty
-- space the page leaves under the line): the row keeps the reading, nothing
-- under it moves or is covered, and the label's last line has room where
-- the reading is a little short of what the client draws. Native test.99078
-- (English): the two-line reading stood and the note was still cut after
-- "Opening this pa..."; the Russian page fitted.
local function WholeTextHeight(label, text, width, minimum, spare)
    local height = WrapHeight(label, width, minimum)
    local metrics = Nexus.LayoutMetrics
    if not (metrics and metrics.TextRows and metrics.ConservativeText) then return height end
    local size, stringWidth
    if type(label.GetFont) == "function" then
        local ok, _, value = pcall(label.GetFont, label)
        size = ok and tonumber(value) or nil
    end
    if type(label.GetStringWidth) == "function" then
        local ok, value = pcall(label.GetStringWidth, label)
        stringWidth = ok and tonumber(value) or nil
    end
    if size and size > 0 and stringWidth and stringWidth > 0 and width > 0
        and height >= math.ceil(stringWidth / width) * size then
        label:SetHeight(height + math.max(0, tonumber(spare) or 0))
        return height
    end
    local scale = metrics.RuntimeMetrics and metrics.RuntimeMetrics() or 1
    local rows = metrics.TextRows(text, width, scale)
    local _, line = metrics.ConservativeText(scale)
    if rows > 1 and rows * line > height then
        height = rows * line
        label:SetHeight(height)
    end
    return height
end

local function HideTooltip() if GameTooltip then GameTooltip:Hide() end end
local function ShowRowTooltip(widget)
    if not GameTooltip then return end
    GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
    GameTooltip:AddLine(widget._nexusFullText or "", 1, 1, 1, true)
    if widget._nexusFullDetail and widget._nexusFullDetail ~= "" then
        GameTooltip:AddLine(widget._nexusFullDetail, 0.85, 0.85, 0.85, true)
    end
    GameTooltip:Show()
end
local function ClickRow(widget) M.Activate(widget._nexusCategory, widget._nexusIndex, widget._nexusFullText) end

-- How each kind of line is drawn. `mark` is the client's own check box or
-- round single-choice button with the label beside it; `button` a Nexus
-- button with a wrapped label; the others are plain text. `box` lines belong
-- to the Now box. `hover` shows the line's whole text and explanation. A
-- mark's label starts `drop` below the mark's top, so its first line stands
-- level with the mark.
local KINDS = {
    heading={font="GameFontNormal", role="accent"},
    subheading={font="GameFontNormalSmall", role="accent"},
    note={font="GameFontHighlightSmall", role="muted", whole=true},
    status={font="GameFontHighlight", role="text", hover=true},
    toggle={font="GameFontHighlight", role="text", mark="UICheckButtonTemplate", size=22, drop=5},
    choice={font="GameFontHighlight", role="text", mark="UIRadioButtonTemplate", size=16, drop=2},
    action={font="GameFontNormal", role="text", button=true},
    nowLabel={font="GameFontNormalSmall", role="accent", box=true},
    nowLine={font="GameFontHighlight", role="text", box=true, hover=true},
    nowNote={font="GameFontHighlightSmall", role="muted", box=true},
}

local function NewWidget(kind)
    local spec = KINDS[kind]
    local parent = spec.box and nowBox or content
    local widget, label
    if spec.mark then
        widget = CreateFrame("CheckButton", nil, parent, spec.mark)
        widget:SetSize(spec.size, spec.size)
        label = WrappedLabel(widget, spec.font, spec.role)
        label:SetPoint("TOPLEFT", widget, "TOPRIGHT", 4, -spec.drop)
    elseif spec.button then
        widget = StyledButton(parent, "", ACTION_WIDTH, 24)
        label = WrappedLabel(widget, spec.font, spec.role)
        label:SetPoint("LEFT", widget, "LEFT", 11, 0)
        label:SetJustifyV("MIDDLE")
    else
        widget = CreateFrame("Frame", nil, parent)
        label = WrappedLabel(widget, spec.font, spec.role)
        label:SetPoint("TOPLEFT", widget, "TOPLEFT", 0, 0)
        if spec.hover then widget:EnableMouse(true) end
    end
    if spec.mark or spec.button then
        widget:SetScript("OnClick", ClickRow)
        -- A disabled stock control may not deliver OnEnter. This independent
        -- overlay keeps its whole text and explanation inspectable on hover.
        local infoHover = CreateFrame("Frame", nil, widget)
        infoHover:SetPoint("TOPLEFT", widget, "TOPLEFT", 0, 0)
        infoHover:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 0, 0)
        infoHover:EnableMouse(true)
        infoHover:SetScript("OnEnter", function() ShowRowTooltip(widget) end)
        infoHover:SetScript("OnLeave", HideTooltip)
        infoHover:Hide()
        widget._nexusInfoHover = infoHover
    end
    if spec.mark or spec.button or spec.hover then
        widget:SetScript("OnEnter", ShowRowTooltip)
        widget:SetScript("OnLeave", HideTooltip)
    end
    -- This window is drawn in the client's own font objects. A Russian
    -- session draws its labels and buttons in the bundled face instead
    -- (LayoutMetrics.ApplySessionFace: nothing is read or changed in any
    -- other language).
    local metrics = Nexus.LayoutMetrics
    if metrics and type(metrics.ApplySessionFace) == "function" then metrics.ApplySessionFace(widget) end
    return widget
end

-- A language row names its language in that language. The Russian row is
-- Cyrillic in every session, so it and its hover text are drawn in the
-- bundled face (LayoutMetrics.SetLabelFace); a line that shows anything else
-- has its own font back.
local function SetFace(widget, language)
    local metrics = Nexus.LayoutMetrics
    if not (metrics and type(metrics.SetLabelFace) == "function" and type(metrics.LanguageFace) == "function") then
        return
    end
    local face = language and metrics.LanguageFace(language) or nil
    metrics.SetLabelFace(widget._nexusFullLabel, face)
    widget._nexusFace = face
end

-- Every line goes back to its pool, cleared, before a page is laid out.
local function ReleaseLines()
    for _, pool in pairs(pools) do
        for index = 1, pool.used do
            local widget = pool[index]
            widget:Hide()
            if widget._nexusInfoHover then widget._nexusInfoHover:Hide() end
            SetFace(widget, nil)
            widget._nexusFullLabel:SetText("")
            widget._nexusFullText, widget._nexusFullDetail = nil, nil
        end
        pool.used = 0
    end
end

-- One line of `kind` at (x, y) from its parent's top left, `width` wide.
-- `spare` is the empty space the caller leaves under a line shown whole.
-- Returns the line and the height it took.
local function Lay(kind, text, x, y, width, spare)
    local spec, pool = KINDS[kind], pools[kind]
    if not pool then
        pool = {used=0}
        pools[kind] = pool
    end
    pool.used = pool.used + 1
    local widget = pool[pool.used]
    if not widget then
        widget = NewWidget(kind)
        pool[pool.used] = widget
    end
    local label = widget._nexusFullLabel
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", spec.box and nowBox or content, "TOPLEFT", x, -y)
    label:SetText(text)
    local height
    if spec.mark then
        -- The label is part of the click target.
        local textWidth = width - spec.size - 4
        height = math.max(spec.size, spec.drop + WrapHeight(label, textWidth, 12))
        widget:SetHitRectInsets(0, -(textWidth + 4), 0, spec.size - height)
    elseif spec.button then
        local buttonWidth = math.min(width, ACTION_WIDTH)
        height = WrapHeight(label, buttonWidth - 22, 12) + 12
        widget:SetSize(buttonWidth, height)
    else
        height = spec.whole and WholeTextHeight(label, text, width, 12, spare) or WrapHeight(label, width, 12)
        widget:SetSize(width, height)
    end
    widget:Show()
    return widget, height
end

-- A row of a category as the control its kind says, with its whole text and
-- explanation on hover. Returns the next free y.
local function LayRow(category, index, row, x, y, width)
    local widget, height = Lay(row.kind, row.text, x, y, width)
    widget._nexusFullText, widget._nexusFullDetail = row.text, row.detail or ""
    widget._nexusCategory, widget._nexusIndex = category, index
    SetFace(widget, row.language)
    local infoHover = widget._nexusInfoHover
    if infoHover then
        if KINDS[row.kind].mark then widget:SetChecked(row.checked) end
        -- A control without an action is drawn disabled, its words muted.
        if row.action then
            widget:Enable()
        else
            widget:Disable()
            infoHover:Show()
        end
        SetRole(widget._nexusFullLabel, row.action and KINDS[row.kind].role or "muted")
    end
    y = y + height + ROW_GAP
    if row.inline and row.detail ~= "" then
        local _, noteHeight = Lay("note", row.detail, x, y, width, ROW_GAP)
        y = y + noteHeight + ROW_GAP
    end
    return y
end

-- The read-only Now box at the top of a page: a bordered, darker box of plain
-- lines, none of them a control. Returns the y the page continues at.
local function LayNow(lines)
    if #lines == 0 then
        nowBox:Hide()
        return 0
    end
    local inner = PAGE_WIDTH - 2 * NOW_PAD
    local _, height = Lay("nowLabel", T("settings.label.now", "Now"), NOW_PAD, NOW_PAD, inner)
    local y = NOW_PAD + height + ROW_GAP
    for _, line in ipairs(lines) do
        local widget
        widget, height = Lay("nowLine", line.text, NOW_PAD, y, inner)
        widget._nexusFullText, widget._nexusFullDetail = line.text, line.detail or ""
        y = y + height + ROW_GAP
        if line.inline and line.detail ~= "" then
            _, height = Lay("nowNote", line.detail, NOW_PAD, y, inner)
            y = y + height + ROW_GAP
        end
    end
    nowBox:SetSize(PAGE_WIDTH, y - ROW_GAP + NOW_PAD)
    nowBox:Show()
    return y - ROW_GAP + NOW_PAD + GROUP_GAP
end

-- One category: its name (`named`: where the page holds more than one; the
-- short one where it has one), its note, then its rows, each list under its
-- owner's title. Returns the next free y.
local function LayGroup(group, named, x, y, width)
    local entry = group.entry
    local heading, height = T(entry.tabKey or entry.labelKey, entry.tab or entry.label), nil
    if named then
        _, height = Lay("heading", heading, x, y, width)
        y = y + height + ROW_GAP
    end
    _, height = Lay("note", T(entry.noteKey, entry.note), x, y, width, ROW_GAP + ROW_GAP)
    y = y + height + ROW_GAP + ROW_GAP
    for index, row in ipairs(group.rows) do
        if not row.now then
            if row.heading and row.heading ~= heading then
                heading = row.heading
                _, height = Lay("subheading", heading, x, y + ROW_GAP, width)
                y = y + height + ROW_GAP + ROW_GAP
            end
            y = LayRow(entry.id, index, row, x, y, width)
        end
    end
    return y + GROUP_GAP
end

local function EnsureFrame()
    if frame then return frame end
    frame = CreateFrame("Frame", "NexusSettingsWindow", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetFrameStrata("DIALOG")
    if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    frame:Hide()
    if Nexus.Theme and Nexus.Theme.StyleWindow then Nexus.Theme.StyleWindow(frame, 0.96) end
    -- v28 (native 163033: the game's "Select an Echo" control, DIALOG 110,
    -- drew over this window): the window takes part in the owned-window lift
    -- (LayoutMetrics.LiftOwned on show; a refresh only re-lays an already
    -- lifted window through ReapplyOwned and never lifts an unlifted one), and
    -- a hide gives its own default levels back (once, at creation, as Help
    -- does). Levels only; the control is only read.
    frame:HookScript("OnHide", function()
        local metrics = Nexus.LayoutMetrics
        if metrics and type(metrics.RestoreOwned) == "function" then pcall(metrics.RestoreOwned, frame) end
    end)
    title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -17)
    title:SetText(T("settings.title.window", "Nexus Options"))
    if Nexus.Theme and Nexus.Theme.StyleLabel then Nexus.Theme.StyleLabel(title, "accent") end
    local close = StyledButton(frame, "X", 30, 25)
    close:SetPoint("TOPRIGHT", -12, -10)
    close:SetScript("OnClick", function() M.Hide() end)
    -- A section button holds a wrapped label of its own: a translated section
    -- name may need its second line. Its hover names the section whole, then
    -- says what each of its categories does.
    for index, section in ipairs(sections) do
        local button = StyledButton(frame, "", NAV_WIDTH, 38)
        button:SetPoint("TOPLEFT", 14, -PAGE_TOP - (index-1)*42)
        local label = WrappedLabel(button, "GameFontNormal", "text")
        label:SetPoint("LEFT", button, "LEFT", 9, 0)
        label:SetWidth(NAV_WIDTH - 18)
        label:SetHeight(30)
        label:SetJustifyV("MIDDLE")
        button:SetScript("OnClick", function() M.Select(section.id) end)
        button:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(Label(section), 1, 1, 1, true)
            for _, column in ipairs(section.columns) do
                for _, id in ipairs(column) do
                    GameTooltip:AddLine(T(byId[id].noteKey, byId[id].note), 0.85, 0.85, 0.85, true)
                end
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", HideTooltip)
        sectionButtons[index] = button
    end
    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetTexture(1, 1, 1, 0.12)
    divider:SetPoint("TOPLEFT", PAGE_LEFT - 8, -PAGE_TOP)
    divider:SetSize(1, HEIGHT - PAGE_TOP - 16)
    scroll = CreateFrame("ScrollFrame", "NexusSettingsScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", PAGE_LEFT, -PAGE_TOP)
    scroll:SetSize(PAGE_WIDTH, HEIGHT - PAGE_TOP - 16)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(PAGE_WIDTH, 1)
    scroll:SetScrollChild(content)
    -- The Now box is told apart from the controls by its own darker, bordered
    -- ground; nothing in it takes a click.
    nowBox = CreateFrame("Frame", nil, content)
    nowBox:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    nowBox:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
    nowBox:SetBackdropColor(0, 0, 0, 0.35)
    nowBox:SetBackdropBorderColor(1, 1, 1, 0.2)
    if UISpecialFrames then table.insert(UISpecialFrames, "NexusSettingsWindow") end
    local metrics = Nexus.LayoutMetrics
    if metrics and type(metrics.ApplySessionFace) == "function" then metrics.ApplySessionFace(frame) end
    return frame
end

function M.Refresh()
    if not frame then return end
    local section = sectionById[selected]
    title:SetText(T("settings.title.window", "Nexus Options"))
    for index, button in ipairs(sectionButtons) do
        button._nexusFullLabel:SetText(Label(sections[index]))
        if sections[index] == section then
            if button.LockHighlight then button:LockHighlight() end
        elseif button.UnlockHighlight then button:UnlockHighlight() end
    end
    ReleaseLines()
    local model = SectionModel(section)
    local top = LayNow(model.now)
    local columns = #model.columns
    local width = (PAGE_WIDTH - (columns-1)*COLUMN_GAP) / columns
    local named = columns > 1 or #model.columns[1] > 1
    local bottom = top
    for index, groups in ipairs(model.columns) do
        local y = top
        for _, group in ipairs(groups) do
            y = LayGroup(group, named, (index-1)*(width + COLUMN_GAP), y, width)
        end
        bottom = math.max(bottom, y)
    end
    content:SetHeight(bottom)
    scroll:UpdateScrollChildRect()
    if Nexus.Theme and Nexus.Theme.Refresh then Nexus.Theme.Refresh() end
    -- v28: a refresh of a lifted window is laid out again from its recorded
    -- defaults (no-op unless lifted).
    local metrics = Nexus.LayoutMetrics
    if metrics and type(metrics.ReapplyOwned) == "function" then pcall(metrics.ReapplyOwned, frame) end
end

-- Opens a section's page from its top, by the section's id or the id of one
-- of its categories.
function M.Select(id)
    local section = sectionById[id] or sectionOf[id]
    if not section then return false end
    selected = section.id
    if scroll then scroll:SetVerticalScroll(0) end
    M.Refresh()
    return true
end

function M.Show(category)
    EnsureFrame()
    if category and not M.Select(category) then M.Select("auto") end
    if not category then M.Refresh() end
    -- A screen too small for the window's own size shows it smaller through
    -- the shared fit helper.
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.FitToScreen then
        Nexus.LayoutMetrics.FitToScreen(frame, 20)
    end
    -- The guided setup coach (ui/GuidedSetup.lua) is a dialog of this
    -- window's strata and level, so the two would draw through each other.
    -- It gives way through its own raw hide (GuidedSetupUI.Hide): that
    -- records no first use and keeps its first-use callback, so only its
    -- deliberate Close still acknowledges first use, and first use is
    -- offered again as for any other hide. Display only.
    local coach, coachFrame = Nexus.GuidedSetupUI, _G.NexusGuidedSetup
    if coach and type(coach.Hide) == "function" and coachFrame and coachFrame.IsShown and coachFrame:IsShown() then
        pcall(coach.Hide)
    end
    -- And the rest of the setup family (QuickStart.SetupFamilyGiveWay).
    local quick = Nexus.QuickStart
    if quick and type(quick.SetupFamilyGiveWay) == "function" then pcall(quick.SetupFamilyGiveWay, "settings") end
    frame:Show()
    -- v28: over the game's shown "Select an Echo" control in this strata, this
    -- window's own frames are laid out above it (levels only; the shared
    -- family rules decide, and a refusal keeps the defaults).
    local metrics = Nexus.LayoutMetrics
    if metrics and type(metrics.LiftOwned) == "function" then pcall(metrics.LiftOwned, frame) end
    return true
end

-- The Options menu can ask for a section without depending on window internals.
function M.ShowSection(category) return M.Show(category) end

function M.Hide() if frame then frame:Hide() end end
function M.IsShown() return frame and frame:IsShown() or false end
