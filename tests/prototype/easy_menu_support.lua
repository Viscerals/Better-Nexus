-- A Nexus button that opens one of the client's menus, driven as a player
-- drives it: a click on the real button (one EasyMenu call through the
-- Panel's opener), then the row's own click. The client's menu calls are
-- stood in for here only as far as those buttons use them: the list EasyMenu
-- is given, the stock open-menu global and the root list's visibility.
-- Test support only. New(name) is the menu of the button with that global name.
local M={}
local function Plain(text) return (tostring(text or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
function M.New(buttonName)
 local S={}
 local opened
 local function Install()
  if S.easy and EasyMenu==S.easy and DropDownList1==S.list then return end
  S.list=CreateFrame('Frame',nil,UIParent);S.list:Hide();DropDownList1=S.list
  S.easy=function(list,frame) opened=list;UIDROPDOWNMENU_OPEN_MENU=frame;S.list:Show() end
  EasyMenu=S.easy
  CloseDropDownMenus=function() S.list:Hide() end
 end
 -- The rows of a newly opened menu, titles included.
 function S.Rows()
  Install()
  if S.list:IsShown() then CloseDropDownMenus() end
  opened=nil
  _G[buttonName]:Click()
  return assert(opened,'the '..buttonName..' click opened no menu')
 end
 -- Whether the menu is on screen.
 function S.Open() Install();return S.list:IsShown() end
 -- The row with this plain label (colour codes removed), or nil.
 function S.Find(label)
  for _,item in ipairs(S.Rows()) do
   if not item.isTitle and Plain(item.text)==label then return item end
  end
 end
 function S.Row(label) return S.Find(label) or error('menu row absent: '..tostring(label)) end
 -- A click on that row: its own func, which closes the menu first.
 function S.Choose(label) local item=S.Row(label);item.func();return item end
 -- The row labelled with this catalog key's text in the session's language.
 function S.Key(key) return S.Row(Plain((Nexus.Localization.Text(key)))) end
 -- That row as a test drives a button: its click, and its hover as the
 -- client's list shows one (the row's tooltipTitle, then each line of its
 -- tooltipText). The row is read again on every use, as each open builds it.
 function S.Widget(key)
  local widget={}
  function widget:IsVisible() return (pcall(S.Key,key)) end
  widget.IsShown=widget.IsVisible
  function widget:Click() S.Key(key).func() end
  function widget:GetText() return Plain(S.Key(key).text) end
  function widget:GetScript(name)
   if name=='OnClick' then return function() S.Key(key).func() end end
   if name=='OnEnter' then
    return function()
     local item=S.Key(key)
     GameTooltip:SetOwner(_G[buttonName],'ANCHOR_RIGHT')
     GameTooltip:AddLine(item.tooltipTitle,1,1,1)
     for line in tostring(item.tooltipText or ''):gmatch('[^'..string.char(10)..']+') do GameTooltip:AddLine(line,1,0.82,0,true) end
     GameTooltip:Show()
    end
   end
  end
  return widget
 end
 return S
end
return M
