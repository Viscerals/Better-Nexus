-- #163: Plan and Explore are a tabbed collection of the real Nexus windows.
-- Explore is one workspace with two views, Builds (the Build Library) and
-- Records (the Leaderboard), switched inside it. The existing Wishlist,
-- Build Library and Leaderboard controllers continue to own their state and
-- explicit Save, Sync, assignment and sharing actions.
local Nexus = Nexus
local M = {}
Nexus.FullUIWorkspaces = M

-- Full visible-UI localization (guide family, workspace.* keys). Each visible
-- English label and detail is a reviewed catalog meaning, looked up through
-- Nexus.Localization when it is shown (never cached here); without the seam
-- or for a key it cannot show, the exact English beside the key is shown.
-- Workspace kinds and the reasons this module returns stay raw identities;
-- only their chat display is translated (M.ReasonText).
local function T(key, english)
    local seam = Nexus.Localization
    if type(seam) ~= "table" or type(seam.Text) ~= "function" then return english end
    local text, source = seam.Text(key)
    if source == "unavailable" then return english end
    return text
end

local descriptions = {
    plan = { label = "Plan", detail = "Wishlist Editor: choose Echoes and edit a plan. Nothing is saved or assigned by opening this tab.",
        labelKey = "workspace.tab.plan", detailKey = "workspace.tooltip.plan" },
    builds = { label = "Explore", detail = "Build Library: browse builds. Sharing, importing and Sync require their own controls.",
        labelKey = "workspace.tab.explore", detailKey = "workspace.tooltip.explore" },
    records = { label = "Records", detail = "Explore DPS records in the Leaderboard. Sync requires its own button.",
        labelKey = "workspace.tab.records", detailKey = "workspace.tooltip.records" },
}
-- Explore's Builds view: the Explore tab's own explanation under the word
-- the Records view already used for it.
local buildsView = { label = "Builds", detail = descriptions.builds.detail,
    labelKey = "leaderboard.button.nav_builds", detailKey = descriptions.builds.detailKey }

-- The display words of this module's own refusal reasons (returned raw to
-- callers, which may compare them). A reason from another owner (an editor
-- or a window's Show) is shown as that owner worded it.
local REASON_KEYS = {
    ["wishlist editor unavailable"] = "workspace.error.plan_unavailable",
    ["leaderboard unavailable"] = "workspace.error.records_unavailable",
    ["build library unavailable"] = "workspace.error.library_unavailable",
    ["unknown Explore view"] = "workspace.error.unknown_explore_view",
    ["unknown workspace"] = "workspace.error.unknown_workspace",
    ["workspace did not open"] = "workspace.error.did_not_open",
    ["workspace unavailable"] = "workspace.error.unavailable",
    ["Plan draft protection is unavailable"] = "workspace.error.draft_protection_unavailable",
    ["Plan action unavailable"] = "workspace.error.plan_action_unavailable",
    ["Plan action refused"] = "workspace.error.plan_action_refused",
}
function M.ReasonText(reason)
    local raw = tostring(reason)
    local key = REASON_KEYS[raw]
    if key then return T(key, raw) end
    return raw
end

local function BindTip(button, item)
    if not button.HookScript or button._nexusWorkspaceTip then return end
    button._nexusWorkspaceTip = true
    button:HookScript("OnEnter", function(self)
        -- LoadingStatus owns the pending-data explanation here.
        if not GameTooltip or self._nexusDataLoading then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(T(item.labelKey, item.label), 1, .82, .2)
        GameTooltip:AddLine(T(item.detailKey, item.detail), .8, .8, .8, true)
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
end

-- One labelled choice of a row: the one in force is gold and keeps its own
-- handler (its window disables it); every other one navigates.
local function BindChoice(frame, button, item, key, isActive, beforeLeave)
    local label = T(item.labelKey, item.label)
    button:SetText(isActive and "|cffffd200" .. label .. "|r" or label)
    if not isActive then
        button:SetScript("OnClick", function()
            M.NavigateFrom(frame, key, beforeLeave)
        end)
    end
    BindTip(button, item)
end

-- Keep the existing buttons and their handlers. This preserves the local
-- close/dropdown cleanup and LoadingStatus hooks installed by each window.
-- The tabs are Plan and Explore; both of Explore's views (active "builds" or
-- "records") stand under the Explore tab. A window's former Records tab,
-- when it still passes one, is not shown: Records is BindViews' switch.
function M.BindTabs(frame, active, buttons, beforeLeave)
    if not (frame and type(buttons) == "table") then return false end
    if not descriptions[active] then return false end
    if not (buttons.plan and buttons.builds) then return false end
    local group = active == "plan" and "plan" or "builds"
    for _, key in ipairs({"plan", "builds"}) do
        BindChoice(frame, buttons[key], descriptions[key], key, key == group, beforeLeave)
    end
    if buttons.records then buttons.records:Hide() end
    frame._workspaceTabs = buttons
    frame._workspaceGroup = active == "plan" and "Plan" or "Explore"
    return true
end

-- Explore's own switch between its two views. Each view stays the window
-- its controller owns; the switch opens the other one in this one's place
-- (NavigateFrom) and requests nothing.
function M.BindViews(frame, active, buttons, beforeLeave)
    if not (frame and type(buttons) == "table") then return false end
    if not (active == "builds" or active == "records") then return false end
    if not (buttons.builds and buttons.records) then return false end
    BindChoice(frame, buttons.builds, buildsView, "builds", active == "builds", beforeLeave)
    BindChoice(frame, buttons.records, descriptions.records, "records",
        active == "records", beforeLeave)
    frame._workspaceViews = buttons
    frame._workspaceView = active
    return true
end

-- The shared header (LayoutMetrics.WorkspaceHeader): each workspace places
-- its tabs, Help, Reference and title at the same measured anchors from its
-- own top-left (root: the window; Explore's header stays on the window
-- above its scrolled body), so the tabs and title stand still when the
-- workspace changes and while a body scrolls. parts.views places Explore's
-- Builds / Records switch too (the Records view; the Builds view lays its
-- switch out with its scrolled body, at the same boxes). Labels, handlers
-- and loading hooks stay with BindTabs and each window. A button's label
-- and the title get their template fonts per widget, after any window-wide
-- font pass; no shared font object is changed.
local function TemplateFont(button)
    local label = button and type(button.GetFontString) == "function"
        and button:GetFontString() or nil
    if label and type(label.SetFontObject) == "function" then
        pcall(label.SetFontObject, label, "GameFontNormal")
    end
end

-- The Builds / Records switch in the header's own fonts, in both views: the
-- client's template font, and in a Russian session the bundled face.
function M.ApplyViewFonts(views)
    if type(views) ~= "table" then return end
    local LM = Nexus.LayoutMetrics
    for _, key in ipairs({"builds", "records"}) do
        TemplateFont(views[key])
        if LM and type(LM.ApplySessionFace) == "function" then
            LM.ApplySessionFace(views[key])
        end
    end
end

function M.ApplyHeader(frame, root, parts)
    local LM = Nexus.LayoutMetrics
    if not (frame and type(parts) == "table" and LM
        and type(LM.WorkspaceHeader) == "function") then return nil end
    root = root or frame
    local header = LM.WorkspaceHeader(tonumber(root:GetWidth())
        or tonumber(frame:GetWidth()))
    local function Place(widget, box, fromRight)
        if not (widget and box) then return end
        widget:ClearAllPoints()
        if fromRight then
            widget:SetPoint("TOPRIGHT", root, "TOPRIGHT",
                box.x + box.w - header.width, -box.y)
        else
            widget:SetPoint("TOPLEFT", root, "TOPLEFT", box.x, -box.y)
        end
        widget:SetSize(box.w, box.h)
    end
    local tabs = parts.tabs or frame._workspaceTabs or {}
    for _, key in ipairs(header.order) do
        Place(tabs[key], header.boxes[key])
        TemplateFont(tabs[key])
    end
    local views = parts.views
    if views then
        Place(views.builds, header.boxes.viewBuilds)
        Place(views.records, header.boxes.viewRecords)
    end
    Place(parts.help, header.boxes.help)
    TemplateFont(parts.help)
    Place(parts.reference, header.boxes.reference, true)
    TemplateFont(parts.reference)
    local title = parts.title
    if title then
        Place(title, header.boxes.title)
        if type(title.SetFontObject) == "function" then
            pcall(title.SetFontObject, title, "GameFontNormalLarge")
        end
        title:SetJustifyH("LEFT")
        if type(title.SetWordWrap) == "function" then
            pcall(title.SetWordWrap, title, false)
        end
    end
    -- The header's tabs, Help, Reference and title were just given the
    -- client's template fonts again. A Russian session draws them, in every
    -- state of a tab (the open one, a disabled one, hover), in the bundled
    -- face (LayoutMetrics.ApplySessionFace: nothing is read or changed in any
    -- other language).
    if type(LM.ApplySessionFace) == "function" then
        for _, key in ipairs(header.order) do LM.ApplySessionFace(tabs[key]) end
        LM.ApplySessionFace(parts.help)
        LM.ApplySessionFace(parts.reference)
        LM.ApplySessionFace(title)
    end
    M.ApplyViewFonts(views)
    frame._workspaceHeader = header
    return header
end

-- Navigation keeps the place: the destination opens with its top-left
-- corner where the window it replaces had its own (the shared header then
-- puts its tabs where the player's were), in screen units, so a different
-- window scale or a dragged window is followed. The result is kept on
-- screen; a UI size too small to judge is not clamped. Nothing is saved.
function M.CapturePlace(frame)
    if not (frame and frame.IsShown and frame:IsShown()
        and type(frame.GetLeft) == "function" and type(frame.GetTop) == "function") then
        return nil
    end
    local okL, left = pcall(frame.GetLeft, frame)
    local okT, top = pcall(frame.GetTop, frame)
    local okS, scale = pcall(frame.GetEffectiveScale, frame)
    left, top = okL and tonumber(left), okT and tonumber(top)
    scale = okS and tonumber(scale) or 1
    if not (left and top and scale and scale > 0) then return nil end
    return {left=left * scale, top=top * scale}
end

function M.RestorePlace(frame, place)
    if not (frame and type(place) == "table" and tonumber(place.left)
        and tonumber(place.top) and UIParent) then return false end
    local okS, scale = pcall(frame.GetEffectiveScale, frame)
    scale = okS and tonumber(scale) or 1
    if not (scale and scale > 0) then return false end
    local x, y = place.left / scale, place.top / scale
    local okU, uiScale = pcall(UIParent.GetEffectiveScale, UIParent)
    uiScale = okU and tonumber(uiScale) or 1
    local uiW, uiH = tonumber(UIParent:GetWidth()) or 0, tonumber(UIParent:GetHeight()) or 0
    local screenW, screenH = uiW * uiScale / scale, uiH * uiScale / scale
    local w, h = tonumber(frame:GetWidth()) or 0, tonumber(frame:GetHeight()) or 0
    if uiW >= 640 and uiH >= 480 then
        x = math.max(0, math.min(x, screenW - w))
        y = math.min(screenH, math.max(y, h))
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    return true
end

local function Open(owner, frameName, unavailable)
    if not (owner and type(owner.Show) == "function") then return false, unavailable end
    local ok, reason = owner.Show()
    if ok == false then
        -- CommunityBuilds.WaitForStartup opens its own guarded loading window
        -- and closes all other Nexus windows before it returns "pending".
        -- Report that visible transition truthfully to our callers. Its
        -- enabled "Use local Wishlists" control returns to Plan when the
        -- local store is ready; a close button also remains available.
        local loading = _G.NexusSharedStartupFrame
        if reason == "pending" and loading and loading.IsShown and loading:IsShown() then
            return true, "loading"
        end
        return false, reason
    end
    local frame = _G[frameName]
    if frame and frame.IsShown and frame:IsShown() then return true end
    return false, reason or "workspace did not open"
end

function M.ShowPlan()
    return Open(Nexus.WishlistEditor, "NexusEditorFrame", "wishlist editor unavailable")
end

function M.ShowExplore(view)
    local plan = _G.NexusEditorFrame
    if plan and plan.IsShown and plan:IsShown() then
        local editor = Nexus.WishlistEditor
        if not (editor and type(editor.SuspendForWorkspace) == "function") then
            return false, "Plan draft protection is unavailable"
        end
        local allowed, reason = editor.SuspendForWorkspace()
        if not allowed then return false, reason end
    end
    local ok, reason
    if view == "records" then
        ok, reason = Open(Nexus.Leaderboard, "NexusLeaderboardFrame", "leaderboard unavailable")
    elseif view ~= nil and view ~= "builds" then
        ok, reason = false, "unknown Explore view"
    else
        ok, reason = Open(Nexus.CommunityBuilds, "NexusCommunityBuildsFrame", "build library unavailable")
    end
    if not ok and plan and plan:IsShown() and Nexus.WishlistEditor
        and type(Nexus.WishlistEditor.CancelWorkspaceSuspend) == "function" then
        Nexus.WishlistEditor.CancelWorkspaceSuspend()
    end
    return ok, reason
end

function M.Show(kind)
    if kind == "plan" or kind == "wishlists" then return M.ShowPlan() end
    if kind == "explore" or kind == "builds" then return M.ShowExplore() end
    if kind == "records" then return M.ShowExplore("records") end
    return false, "unknown workspace"
end

-- The Plan actions retain the Panel's existing guarded game routes. Opening
-- the Journal is navigation; choosing a Wishlist there remains a separate
-- explicit assignment. A failed native open keeps the editor and draft.
function M.OpenPlanAction(kind)
    local panel = Nexus.Panel
    local route = kind == "assignment" and "OpenAssignment"
        or kind == "mybuilds" and "OpenMyBuilds" or nil
    if not (route and panel and type(panel[route]) == "function") then
        return false, "Plan action unavailable"
    end
    local editor, plan = Nexus.WishlistEditor, _G.NexusEditorFrame
    if plan and plan.IsShown and plan:IsShown() then
        if not (editor and type(editor.SuspendForWorkspace) == "function") then
            return false, "Plan draft protection is unavailable"
        end
        local allowed, reason = editor.SuspendForWorkspace()
        if not allowed then return false, reason end
    end
    local opened, reason = panel[route]()
    if plan and plan.IsShown and plan:IsShown()
        and editor and type(editor.CancelWorkspaceSuspend) == "function" then
        editor.CancelWorkspaceSuspend()
    end
    if opened == false then return false, reason or "Plan action refused" end
    return true
end

-- Ask the destination owner to navigate. A shared-data view can replace this
-- window with its own visible loading surface; that is a valid transition,
-- not proof the shared view opened. If no destination or loading surface opens,
-- the current window remains. Each destination still owns its filters,
-- scroll position and confirmation behavior.
function M.NavigateFrom(source, kind, beforeLeave)
    local names = {
        plan = "NexusEditorFrame",
        builds = "NexusCommunityBuildsFrame",
        records = "NexusLeaderboardFrame",
    }
    if not names[kind] then return false, "unknown workspace" end
    if type(beforeLeave) == "function" then beforeLeave() end
    -- Read before the destination opens: opening closes the other windows.
    local place = M.CapturePlace(source)
    local ok, reason = M.Show(kind)
    if ok == false then
        if type(print) == "function" then
            print("|cffffd200Nexus:|r " .. M.ReasonText(reason or "workspace unavailable"))
        end
        return false, reason
    end
    if reason == "loading" then return true, reason end
    local destination = _G[names[kind]]
    if not (destination and destination.IsShown and destination:IsShown()) then
        return false, reason or "workspace did not open"
    end
    if place and source ~= destination then M.RestorePlace(destination, place) end
    if source and source ~= destination and source.IsShown and source:IsShown() then
        source:Hide()
    end
    return true
end
