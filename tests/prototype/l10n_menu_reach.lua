-- Nexus: tests/prototype/l10n_menu_reach.lua
-- The Options menu's words on the stock dropdown in a pseudo session, through
-- the real click (Refs #147). One representative flow that crosses files:
--
--   ui/Panel.lua   the Options button's own OnClick script builds the item
--                  list (M.MoreMenuItems, with M.MoreWindowsItems,
--                  M.AutomationMenuItems, M.LanguageMenuItems,
--                  M.SessionMenuItems and the size rows) and hands it to
--                  M.OpenMenu,
--   ui/Theme.lua   which hands it to Theme.OpenMenu,
--   the client     Theme.OpenMenu gives the list to EasyMenu.
--
-- The A + B prototype's short menu: the Appearance, Display and Notices rows
-- are no longer on this dropdown (each has its page of the Settings window,
-- ui/SettingsWindow.lua, which reads them from M.MoreMenuItems(nil, true)),
-- and the Automation flyout holds the session's Auto state and the four
-- permissions that have a switch.
--
-- The static consumer receipt cannot follow this path (item tables in a list,
-- a module return, another file); l10n_ui_panel reads the same item lists
-- from the builders in test code, which shows that the words pass the seam
-- but not that the dropdown is ever given them. Here nothing is read from a
-- builder: the only source is what EasyMenu received from product code, so
-- tools/l10n_consumer_witness.py, which runs this file unchanged as a
-- driver, observes each row's text on the menu output.
--
-- SETUP: a real TOC boot in the pseudo session (l10n_pseudo_support), the
-- panel shown by its own entry point, and a stand-in for the client's
-- EasyMenu that only records its arguments (the harness has no dropdown). A
-- row is what the client shows for an item: an item with a text, and under a
-- row with an arrow the rows of its menuList (EasyMenu.lua 17-22 and its
-- initializer, as native_dropdown_ownership.lua models them; modelled, not
-- observed).
--
-- EXPECT:
--  E1 one click on the visible Options button gives the dropdown one list,
--     for Nexus's own menu frame, at the button, in MENU mode, and that list
--     is the very table Theme.OpenMenu was handed by the panel.
--  E2 every row at every level is marked text, whole and balanced; the only
--     rows that are not are the ones listed in DATA_ROWS, by their exact
--     bytes (a language's own name and plain percentages).
--  E3 the rows come from every builder named above (the Automation rows are
--     worded by ui/Readout.lua, a third file): one row of each is found by
--     the pseudo text of a reviewed key whose English no other key has.
-- GUARD:
--  G1 passive: the click sends nothing, takes no action and leaves the saved
--     table as it was.
--  G2 with one row's entry missing from the pack, that row, and only that
--     row, arrives as plain English and E2's scan reports it; with the entry
--     back it does not.
--  G3 without the client's EasyMenu the click gives nothing to anything.
-- Not shown here, and not counted: a row's hover fields (tooltipTitle,
-- tooltipText), which the client shows only for a hovered row; rows other
-- states add (a paused session, Auto ON, a saved language, an update notice);
-- the Plan and Explore hub menus, which open their windows directly in this
-- build; the Journal's own menu. Synthetic offline evidence only: no glyph,
-- font, fit or native claim.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
local F=dofile('tests/prototype/format5_support.lua')
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- Rows that hold no reviewed word, by their exact bytes.
local DATA_ROWS={English=true,['50%']=true,['75%']=true,['100%']=true,['125%']=true,['150%']=true}
-- One row of each builder, by a reviewed key whose English no other key has
-- (so its pseudo text names that key alone).
local BUILDERS={
 {'Options (M.MoreMenuItems)','panel.menu.auto_explained'},
 {'More help and windows (M.MoreWindowsItems)','panel.menu.reference'},
 {'Session (M.SessionMenuItems)','panel.note.pause_scope'},
 {'Language (M.LanguageMenuItems)','panel.menu.language_title'},
 {'Automation (M.AutomationMenuItems, worded by ui/Readout.lua)','readout.menu.auto_manage_tomes'},
}
local MISSING='panel.menu.auto_explained'

-- The client's EasyMenu, recording only: (menuList, menuFrame, anchor, x, y, displayMode).
local calls={}
EasyMenu=function(menuList,menuFrame,anchor,x,y,displayMode)
 calls[#calls+1]={list=menuList,frame=menuFrame,anchor=anchor,x=x,y=y,mode=displayMode}
end

-- The rows the client shows for a list, level by level.
local function Rows(list,out,level)
 out=out or {};level=level or 1
 for _,item in ipairs(list) do
  if type(item)=='table' and item.text then
   out[#out+1]={text=item.text,level=level}
   if item.hasArrow and type(item.menuList)=='table' then Rows(item.menuList,out,level+1) end
  end
 end
 return out
end

-- One session: boot, show the panel, click Options. Returns the EasyMenu
-- calls of the click, what Theme.OpenMenu was handed, and the effects.
local function Session(entries,withoutClient)
 S.InstallBootHook(nil,entries)
 local H=F.Boot(F.Database(),function(h) F.OrbService(h) end)
 assert(Nexus.Localization.ActiveLanguage()=='frFR','SETUP the pseudo session is active')
 Nexus.Panel.Show();H.Advance(1,.1)
 local button=NexusPanel and NexusPanel._menuBtn
 assert(button and button:IsVisible() and type(button:GetScript('OnClick'))=='function',
  'SETUP the Options button is visible and has its click script')
 -- A spy that calls through: which table the panel hands to Theme.
 local T=Nexus.Theme
 local realOpen,handed=T.OpenMenu,{}
 T.OpenMenu=function(items,...) handed[#handed+1]=items;return realOpen(items,...) end
 local function Effects() return '#actions='..#H.actions..' #sent='..#H.sent..' saved='..F.Serialize(NexusDB) end
 local before,first=Effects(),#calls+1
 local client=EasyMenu
 if withoutClient then EasyMenu=nil end
 button:GetScript('OnClick')(button)
 EasyMenu=client
 T.OpenMenu=realOpen
 local mine={}
 for index=first,#calls do mine[#mine+1]=calls[index] end
 return {calls=mine,handed=handed,button=button,before=before,after=Effects()}
end

-- The rows that are not wholly marked text (S.LooksUntranslated per row).
local function Unmarked(rows)
 local out={}
 for _,row in ipairs(rows) do
  if not DATA_ROWS[row.text] then
   local word=S.LooksUntranslated(row.text)
   if word or not S.IsPseudo(row.text) then out[#out+1]=row.text end
  end
 end
 return out
end

local entries=S.PseudoEntries()
local english=S.English()
local run=Session(entries)
local call=run.calls[1]
if check(#run.calls==1 and type(call.list)=='table','E1: one click gives the dropdown one list',#run.calls) then
 check(call.frame~=nil and call.frame==_G.NexusPanelMoreMenu and call.anchor==run.button and call.mode=='MENU',
  'E1: for the Nexus menu frame, at the Options button, in MENU mode',tostring(call.mode))
 check(#run.handed==1 and run.handed[1]==call.list,
  'E1: the list is the very table the panel handed to Theme.OpenMenu',#run.handed)
 local rows=Rows(call.list)
 local levels={}
 for _,row in ipairs(rows) do levels[row.level]=(levels[row.level] or 0)+1 end
 check(#rows>=45 and (levels[1] or 0)>=15 and (levels[2] or 0)>=30,'E2: fixture: the menu has its rows and submenus',
  #rows..' rows, '..tostring(levels[1])..' top, '..tostring(levels[2])..' in submenus')
 local unmarked=Unmarked(rows)
 check(#unmarked==0,'E2: every row is marked text or a listed data row ('..#unmarked..')',unmarked[1])
 local data=0
 for _,row in ipairs(rows) do if DATA_ROWS[row.text] then data=data+1 end end
 check(data>=1 and data<=6,'E2: the data rows are few and are the listed ones',data)
 for _,builder in ipairs(BUILDERS) do
  local name,key=builder[1],builder[2]
  local wanted,found,twins=entries[key],false,0
  for _,row in ipairs(rows) do if row.text==wanted then found=true end end
  for other,text in pairs(english) do if other~=key and text==english[key] then twins=twins+1 end end
  check(type(wanted)=='string' and twins==0,'E3: fixture: no other key has the English of '..key,twins)
  check(found,'E3: a row of '..name..' is on the dropdown: '..key)
 end
 check(run.before==run.after,'G1: the click sends nothing, acts on nothing and saves nothing')
end

-- G2: one entry missing from the pack.
do
 local reduced={}
 for key,text in pairs(entries) do reduced[key]=text end
 assert(reduced[MISSING]~=nil and type(english[MISSING])=='string','SETUP a key of the catalog: '..MISSING)
 reduced[MISSING]=nil
 local without=Session(reduced)
 if check(#without.calls==1,'G2: fixture: the menu opens without the entry',#without.calls) then
  local unmarked=Unmarked(Rows(without.calls[1].list))
  check(#unmarked==1 and unmarked[1]==english[MISSING],
   'G2: the row whose entry is missing, and only it, arrives as plain English and is reported',
   #unmarked..': '..tostring(unmarked[1]))
 end
 local again=Session(entries)
 check(#again.calls==1 and #Unmarked(Rows(again.calls[1].list))==0,'G2: with the entry back nothing is reported')
end

-- G3: no client menu function.
do
 local none=Session(entries,true)
 check(#none.calls==0 and #none.handed==0 and none.before==none.after,
  'G3: without EasyMenu the click gives nothing to anything',#none.calls..'/'..#none.handed)
end

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_menu_reach: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print(('PASS l10n_menu_reach builders=%d checks=%d (synthetic offline; native NOT_RUN)'):format(#BUILDERS,checks))
