-- The Wishlist editor's visible controls by state, its one Options menu and its
-- one primary action, driven through the real editor, Journal and controller.
-- Synthetic service mirrors only; no real account or game access.
local T=dofile('tests/prototype/startup_support.lua')
local NAME='DECLUTTER-PLAN'
local OTHER='DECLUTTER-OTHER'
local checks=0
local function check(ok,msg) checks=checks+1; assert(ok,msg) end
local notices={}
local rawPrint=print
print=function(...)
 local parts={}
 for i=1,select('#',...) do parts[#parts+1]=tostring((select(i,...))) end
 notices[#notices+1]=table.concat(parts,' ')
end
local function said(fragment)
 for _,line in ipairs(notices) do if line:find(fragment,1,true) then return true end end
 return false
end
local function boot(saved,slots,active)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil
 local h=dofile('tests/prototype/harness.lua')
 local create=CreateFrame
 CreateFrame=function(kind,name,parent,template)
  local f=create(kind,name,parent,template)
  if template=='UIPanelCloseButton' then
   f._testTemplateClose=true
   f:SetScript('OnClick',function(self)self:GetParent():Hide()end)
  end
  return f
 end
 h.playerLevel=1
 wipe(h.db)
 h.AddEcho(201172,'Arcane Bombardment',0,5)
 h.AddEcho(200767,'Arcane Bond',0,5)
 h.perks.serverActiveSlot=active or 0
 h.perks.serverBuildSlots=slots or {}
 NexusDB=saved
 ProjectEbonhold.OrbService={IsStateKnown=function()return true end,
  GetCharges=function()return 0 end,IsOfferPending=function()return false end,
  RequestCharges=function()end,
  ConfirmSpend=function()error('must not spend')end}
 h.Boot()
 return h
end
local H=boot()
-- M3: the editor's actions are named by their effect; a legacy label also
-- finds the action with that default intent (new label first, then legacy).
local LABELS={['Create Wishlist']={'Create & assign','Create unassigned','Create Wishlist'},
 ['Save Wishlist']={'Save & assign','Save changes','Save Wishlist'}}
local function button(text)
 for _,label in ipairs(LABELS[text] or {text})do
  for _,f in ipairs(H.frames)do
   if f.kind=='Button' and f:IsVisible() and f:GetText()==label then return f end
  end
 end
 error('visible button absent: '..text)
end
local function catalog(id)
 for _,f in ipairs(H.frames)do
  if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==id then return f end
 end
 error('visible catalog row absent: '..id)
end
local function selected(id)
 for _,f in ipairs(H.frames)do
  if f:IsVisible() and f.plus and f.data and f.data.spellId==id then return f end
 end
 error('visible selected row absent: '..id)
end
local function journal()
 if not ProjectEbonholdEchoJournal then CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent)end
 ProjectEbonholdEchoJournal:Show();Nexus.JournalTab.RefreshAssociations()
end
local function snapshot() return H.Clone(Nexus.Store.State()) end
local function populated(slot)
 local row=Nexus.GameAdapter.Slots().bySlot[slot]
 return row~=nil and #row.echoes>0
end
-- The gear of the listed row `name`. The selector names the plan wherever it is
-- the selection, and the picker then does not list it: its Journal edit
-- control is the design button.
local function pickerGear(name)
 for _,f in ipairs(H.frames)do
  if f.kind=='Button' and f.glyph and f:IsVisible() and f~=NexusAssociatedWishlistDesignButton then
   local row=f:GetParent()
   local label=row and row.nameButton and row.nameButton.text and row.nameButton.text:GetText() or ''
   if label:find(name,1,true) then return f end
  end
 end
 check(name==NAME and NexusActiveWishlistSelector.text:GetText():find(NAME,1,true),'picker gear absent: '..name)
 return NexusAssociatedWishlistDesignButton
end

-- A first-run plan made through the real editor (active slot 0 = no Saved Build).
journal();button('New Wishlist'):Click()
catalog(201172):Click()
local emptySlot
for _,f in ipairs(H.frames)do if f:IsVisible() and f.slotState=='empty' then emptySlot=f;break end end
emptySlot:Click();catalog(200767):Click()
_G.NexusWishlistNameInput:SetText(NAME)
button('Create Wishlist'):Click();H.AcceptPopup()
local mirror={[102]={name=NAME,verified=false,echoes=H.Clone(H.actions[1][4])}}
H.perks.serverBuildSlots=H.Clone(mirror);H.Notify();Nexus.GameAdapter.Poll();H.Advance(4)
local saved=H.Clone(NexusDB)

local function reopen(slot2,active)
 local slots=H.Clone(mirror)
 -- Another server Wishlist, equal contents in another slot: a distinct
 -- identity the picker lists beside the selected plan.
 slots[104]={name=OTHER,verified=false,echoes=H.Clone(mirror[102].echoes)}
 if slot2~=nil then slots[2]={name=slot2.name or '',verified=false,echoes=slot2.echoes} end
 H=boot(H.Clone(saved),slots,active or 2)
 notices={}
 return H
end
local function editViaPicker(name)
 journal()
 NexusActiveWishlistSelector:Click()
 pickerGear(name or NAME):Click()
 selected(201172).plus:Click()
end

-- The Wishlist editor's declutter (the A + B prototype, test.99072).
--
-- BEFORE (3380df34, the same walk): a new Wishlist showed 23 top-level
-- controls, an opened one 21, a new one on an empty Saved Build 22:
--   Close, Explore, Records, Plan, Help, Reference, the Saved Build and
--   Wishlist selectors, Manage, + New Wishlist, Assign..., Display Settings,
--   the name box, Import, Export, the search box, Current class only,
--   Auto-manage locked Echo slots, My Builds (game), Plan alternatives,
--   Auto-pick by rarity, and the save button with its alternative.
-- AFTER: 14, 12 and 14. Reference, Manage, Assign..., Display Settings,
-- Import, Export, Plan alternatives and Auto-pick by rarity are rows of one
-- Options menu, each with the click its button had; My Builds (game) is a
-- row there and stands beside the save button only while the captured Saved
-- Build is empty. Counted: the visible buttons, check boxes and edit boxes
-- that are direct children of the window (list rows and the locked-slot
-- cells are not).
-- Design C (test.99074) keeps those counts with other controls: the Wishlist
-- selector is gone (the saved Wishlists are a list on the left, whose rows
-- tests/prototype/editor_wishlist_list.lua drives), an opened Wishlist's name
-- is a line of text, and Help stands in the header again.
local function plain(text) return (tostring(text or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local KINDS={Button=true,CheckButton=true,EditBox=true,Slider=true}
local function controls()
 local E=_G.NexusEditorFrame
 local out,cells={},0
 for _,f in ipairs(H.frames) do
  if KINDS[f.kind] and f:GetParent()==E and f:IsVisible() then
   if f.slotState~=nil then cells=cells+1
   elseif f._testTemplateClose then out[#out+1]='[X]'
   elseif f.kind=='EditBox' then out[#out+1]='<'..tostring(f:GetName())..'>'
   elseif f.kind=='CheckButton' then
    local label=type(f.text)=='table' and f.text.GetText and f.text:GetText() or E._autoLockLabel._nexusFullText
    out[#out+1]='[ ] '..plain(label)
   else out[#out+1]=plain(f:GetText()) end
  end
 end
 table.sort(out)
 return out,cells
end
local MOVED={'Reference','Manage','Assign...','Display Settings','Import','Export','Plan alternatives',
 'Auto-pick by rarity'}
local function shows(tag,expected)
 local got,cells=controls()
 table.sort(expected)
 check(table.concat(got,' | ')==table.concat(expected,' | '),
  tag..': the visible controls are '..table.concat(expected,' | ')..'; got '..table.concat(got,' | '))
 check(cells==6,tag..': the six locked-slot cells are shown: '..cells)
 for _,label in ipairs(MOVED) do
  for _,shown in ipairs(got) do check(shown~=label,tag..': '..label..' is no longer a button of the window') end
 end
 return #got
end
local function primaries()
 local out={}
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:GetParent()==_G.NexusEditorFrame and f:IsVisible() and f._nexusPrimary and f:IsEnabled() then
   out[#out+1]=plain(f:GetText())
  end
 end
 return table.concat(out,',')
end
local function with(base,...)
 local out={}
 for _,label in ipairs(base) do out[#out+1]=label end
 for i=1,select('#',...) do out[#out+1]=(select(i,...)) end
 return out
end
local CHROME={'[X]','Explore','Plan','Help','+ New Wishlist','Options','<NexusEditorSearch>',
 '[ ] Current class only','[ ] Auto-manage locked Echo slots'}
local NEW=with(CHROME,'<NexusWishlistNameInput>')
-- An opened Wishlist's name is the Editing line, where a new one's is typed.
local function editing()
 local line=_G.NexusEditorFrame._editingName
 return line:IsVisible() and plain(line:GetText()) or nil
end
local BUILD2='Saved Build: Saved Build 2 (active)'

-- The client's menu, as far as the editor uses it: one EasyMenu call per
-- open, the stock open-menu global and the root list's visibility.
local menu
local function clientMenu()
 menu={opened=0,closed=0}
 DropDownList1=CreateFrame('Frame','DropDownList1',UIParent);DropDownList1:Hide()
 function EasyMenu(list,frame,anchor,x,y,mode)
  menu.opened=menu.opened+1;menu.list,menu.frame,menu.anchor,menu.mode=list,frame,anchor,mode
  UIDROPDOWNMENU_OPEN_MENU=frame;DropDownList1:Show()
 end
 function CloseDropDownMenus() menu.closed=menu.closed+1;DropDownList1:Hide() end
end
local function options()
 if DropDownList1:IsShown() then CloseDropDownMenus() end
 _G.NexusWishlistEditorOptionsButton:Click()
 return menu.list
end
local function row(label)
 for _,item in ipairs(options()) do if plain(item.text)==label and not item.isTitle then return item end end
 error('Options row absent: '..label)
end
local function draft()
 local picked={}
 for _,f in ipairs(H.frames) do
  if f:IsVisible() and f.plus and f.data then picked[#picked+1]=f.data.spellId..'x'..tostring(f.data.stacks) end
 end
 table.sort(picked)
 return tostring(_G.NexusWishlistNameInput:GetText())..'|'..table.concat(picked,',')
end

-- 1. A new Wishlist on the first run (no Saved Build): the routine path only.
H=boot();clientMenu();journal();button('New Wishlist'):Click();H.Advance(1)
check(shows('new, first run',with(NEW,'Saved Build: choose one','Create & assign','Create unassigned'))==13,
 'a new Wishlist shows 13 controls (23 before)')
check(primaries()=='Create & assign','new, first run: one primary action: '..primaries())

-- 2. The editor as it opens on a populated Saved Build that has a plan.
reopen({echoes={{spellId=200767,quality=0,stacks=1,locked=false}}});clientMenu()
Nexus.WishlistEditor.Show();H.Advance(1)
check(shows('opened Wishlist',with(CHROME,BUILD2,'Save changes'))==11,
 'an opened Wishlist shows 11 controls (21 before)')
check(editing()=='Editing: '..NAME and not _G.NexusWishlistNameInput:IsVisible(),
 'opened Wishlist: its name is a line of text, with no name box: '..tostring(editing()))
check(primaries()=='Save changes','opened Wishlist: one primary action: '..primaries())
do
 -- The primary carries the intent its label names, and asks first.
 selected(201172).plus:Click()
 button('Save changes'):Click()
 local p=H.popup
 check(p~=nil and p.which=='WISHLISTREALIZER_UPDATE_WISHLIST' and p.data.intent=='saveChanges',
  'Save changes asks with the Save changes intent')
 check(#H.actions==0,'and uploads nothing before the confirmation')
 StaticPopup_Hide(p.which)
end

-- 3. + New Wishlist there: the name, the Echoes, one primary and its
-- explicit alternative.
button('+ New Wishlist'):Click();H.Advance(1)
shows('new, populated Saved Build',with(NEW,BUILD2,'Create & assign','Create unassigned'))
check(editing()==nil and _G.NexusWishlistNameInput:IsVisible(),'new: the name box stands where the Editing line was')
check(primaries()=='Create & assign','new, populated: one primary action: '..primaries())
catalog(201172):Click();_G.NexusWishlistNameInput:SetText('DECLUTTER');H.Advance(1)
local held=draft()
check(held=='DECLUTTER|201172x1','the draft holds its name and its Echo: '..held)

-- 4. The Options menu: one EasyMenu call from the real button, the rows in
-- their order, and each row the click its button had.
local before=snapshot()
do
 local list=options()
 check(menu.opened==1 and menu.mode=='MENU' and menu.anchor==_G.NexusWishlistEditorOptionsButton
  and menu.frame==_G.NexusWishlistEditorOptionsMenu,'one click opens the menu from the Options button')
 local labels={}
 for i,item in ipairs(list) do labels[i]=(item.isTitle and '# ' or '')..plain(item.text) end
 check(table.concat(labels,' | ')=='Import | Export | Plan alternatives | Manage | Assign... | My Builds (game) | '
  ..'# Settings | Display Settings | Auto-pick by rarity | # Help and setup | Reference',
  'the menu holds the occasional actions: '..table.concat(labels,' | '))
 for _,item in ipairs(list) do
  check(item.isTitle or type(item.func)=='function','every row has its click: '..plain(item.text))
 end
 -- A second click on the button closes it and opens nothing.
 _G.NexusWishlistEditorOptionsButton:Click()
 check(menu.opened==1 and not DropDownList1:IsShown(),'a second click closes the menu')
 -- The hover names every row, so nothing has to be found by opening it.
 local tip={}
 local add=GameTooltip.AddLine
 GameTooltip.AddLine=function(self,text,...) tip[#tip+1]=tostring(text);return add(self,text,...) end
 _G.NexusWishlistEditorOptionsButton:GetScript('OnEnter')(_G.NexusWishlistEditorOptionsButton)
 GameTooltip.AddLine=add
 check(tip[1]=='Options' and tip[2]=='Import, Export, Plan alternatives, Manage, Assign..., My Builds (game), '
  ..'Display Settings, Auto-pick by rarity, Reference','the hover names the rows: '..tostring(tip[2]))
 check(T.Equal(before,snapshot()) and draft()==held,'opening, closing and hovering change nothing')
end
do
 -- Import and Export: the dialogs their buttons opened.
 row('Import').func()
 check(H.popup~=nil and H.popup.which=='NEXUS_IMPORT_WISHLIST' and not DropDownList1:IsShown(),
  'Import opens the import dialog and closes the menu')
 StaticPopup_Hide('NEXUS_IMPORT_WISHLIST')
 row('Export').func()
 check(H.popup~=nil and H.popup.which=='NEXUS_EXPORT_WISHLIST','Export opens the export dialog')
 StaticPopup_Hide('NEXUS_EXPORT_WISHLIST')
 -- Plan alternatives: the chooser the editor owns.
 row('Plan alternatives').func()
 check(_G.NexusFlexiblePlanChooser~=nil and _G.NexusFlexiblePlanChooser:IsShown(),'Plan alternatives opens its chooser')
 _G.NexusFlexiblePlanHide:Click()
 -- Manage: the saved-Wishlists list, under the Options button.
 local manage=row('Manage')
 check(manage.tooltipTitle=='Manage saved wishlists' and tostring(manage.tooltipText):find('with an undo',1,true)~=nil,
  'Manage keeps its hover')
 manage.func()
 local list=_G.NexusWishlistManageMenu
 check(list~=nil and list:IsShown() and list.points[1][1]=='TOPRIGHT'
  and list.points[1][2]==_G.NexusWishlistEditorOptionsButton and list.points[1][3]=='BOTTOMRIGHT',
  'Manage opens the saved-Wishlists list under the Options button')
 -- The next Options click closes that list first.
 options()
 check(not list:IsShown(),'opening Options closes the Manage list')
 -- Display Settings: the same popup, toggled.
 local display=row('Display Settings')
 check(display.tooltipTitle=='On-screen wishlist settings','Display Settings keeps its hover')
 display.func()
 check(_G.NexusDisplayPopup~=nil and _G.NexusDisplayPopup:IsShown(),'Display Settings opens its popup')
 row('Display Settings').func()
 check(not _G.NexusDisplayPopup:IsShown(),'and closes it again')
 -- Assign... and My Builds (game): the Panel's guarded game routes.
 local routes={}
 local assign,builds=Nexus.Panel.OpenAssignment,Nexus.Panel.OpenMyBuilds
 Nexus.Panel.OpenAssignment=function() routes[#routes+1]='assignment';return true end
 Nexus.Panel.OpenMyBuilds=function() routes[#routes+1]='mybuilds';return true end
 local item=row('Assign...')
 check(item.tooltipTitle=='Assign Wishlist' and tostring(item.tooltipText):find('Nothing is assigned until you choose',1,true)~=nil,
  'Assign... keeps its hover')
 item.func()
 item=row('My Builds (game)')
 check(item.tooltipTitle=='My Builds (game page)','My Builds (game) keeps its hover')
 item.func()
 Nexus.Panel.OpenAssignment,Nexus.Panel.OpenMyBuilds=assign,builds
 check(table.concat(routes,',')=='assignment,mybuilds','each opens its own route once: '..table.concat(routes,','))
 -- Auto-pick by rarity: the Journal owner is asked; the row chooses nothing itself.
 local asked=0
 local use=Nexus.JournalTab.UseRarityAutoPick
 Nexus.JournalTab.UseRarityAutoPick=function() asked=asked+1 end
 item=row('Auto-pick by rarity')
 check(item.notCheckable==nil and item.checked==false and type(item.tooltipTitle)=='string' and item.tooltipTitle~='',
  'the rarity row is a tick, off while the mode is not this destination\'s')
 item.func()
 Nexus.JournalTab.UseRarityAutoPick=use
 check(asked==1,'its click asks the Journal\'s owner once')
 -- Help (the header's button) and Reference (the menu's row): the
 -- Wishlists topic of each.
 local topics={}
 local help,reference=Nexus.Help.OpenHelp,Nexus.Help.OpenReference
 Nexus.Help.OpenHelp=function(topic) topics[#topics+1]='help:'..tostring(topic) end
 Nexus.Help.OpenReference=function(topic) topics[#topics+1]='reference:'..tostring(topic) end
 button('Help'):Click();row('Reference').func()
 Nexus.Help.OpenHelp,Nexus.Help.OpenReference=help,reference
 check(table.concat(topics,',')=='help:wishlists,reference:wishlists','Help and Reference open the Wishlists topic: '
  ..table.concat(topics,','))
 CloseDropDownMenus()
 check(_G.NexusEditorFrame:IsShown() and draft()==held,'the editor and its draft are as they were: '..draft())
 check(T.Equal(before,snapshot()) and #H.actions==0,'and no row saved, assigned or uploaded anything')
end

-- 5. Assign or save only stays the player's explicit choice, each with its
-- own intent; assignment appears as an action only once there is one.
do
 button('Create & assign'):Click()
 local p=H.popup
 check(p~=nil and p.which=='WISHLISTREALIZER_CREATE_WISHLIST' and p.data.intent=='saveAndAssign',
  'Create & assign asks with the assigning intent')
 StaticPopup_Hide(p.which)
 check(#H.actions==0 and T.Equal(before,snapshot()),'a dismissed confirmation uploads and assigns nothing')
 button('Create unassigned'):Click()
 p=H.popup
 check(p~=nil and p.which=='WISHLISTREALIZER_CREATE_WISHLIST' and p.data.intent=='saveChanges',
  'Create unassigned asks with the Save changes intent')
 H.AcceptPopup();H.Advance(4)
 local uploads=0
 for _,a in ipairs(H.actions) do if a[1]=='upload' then uploads=uploads+1 end end
 check(uploads==1 and #H.actions==1,'it uploads once')
 check(T.Equal(before.loadoutWishlists,snapshot().loadoutWishlists),'and assigns nothing')
 shows('new, saved unassigned',with(NEW,BUILD2,'Saved','Assign now...'))
 check(primaries()=='Assign now...','after an unassigned save the one enabled primary is Assign now: '..primaries())
 local assign=_G.NexusWishlistAssignNowButton
 check(assign.points[1][1]=='BOTTOMLEFT' and assign.points[1][2]==866 and assign.points[1][3]==24,
  'Assign now stands beside the save button')
end

-- 6. An empty Saved Build: assigning cannot work yet, so the window says so
-- in a line that is not cut and offers the page that makes it work.
reopen({echoes={}});clientMenu()
Nexus.WishlistEditor.Show();H.Advance(1)
catalog(201172):Click();_G.NexusWishlistNameInput:SetText('DECLUTTER-EMPTY');H.Advance(1)
check(shows('new, empty Saved Build',with(NEW,BUILD2,'Create unassigned','My Builds (game)'))==13,
 'a new Wishlist on an empty Saved Build shows 13 controls (22 before)')
check(primaries()=='Create unassigned','empty Saved Build: one primary action: '..primaries())
do
 local E=_G.NexusEditorFrame
 local line=E._saveGuideText
 check(line:IsShown() and plain(line:GetText())=='Saved Build 2 is empty: it holds no Echoes, so it cannot follow a Wishlist yet.',
  'the line under the save row says why: '..tostring(line:GetText()))
 check(line:GetWidth()==774 and line:GetStringWidth()<=line:GetWidth() and line.points[1][1]=='BOTTOMLEFT'
  and line.points[1][2]==232,
  'and has the room for its whole text, from the editing side\'s left edge ('..tostring(line:GetStringWidth())
  ..' of '..tostring(line:GetWidth())..')')
 local builds=_G.NexusWishlistEditorMyBuildsButton
 check(builds:IsShown() and builds.points[1][1]=='BOTTOMLEFT' and builds.points[1][2]==866 and builds.points[1][3]==24,
  'My Builds (game) stands beside the save button')
 local opened=0
 local open=Nexus.Panel.OpenMyBuilds
 Nexus.Panel.OpenMyBuilds=function() opened=opened+1;return true end
 local kept=draft()
 builds:Click()
 Nexus.Panel.OpenMyBuilds=open
 check(opened==1,'its click opens the game\'s My Builds page through the guarded route')
 check(draft()==kept and #H.actions==0,'and keeps the draft: '..draft())
end

-- 7. An opened Wishlist: no name box, the same menu.
reopen({echoes={{spellId=200767,quality=0,stacks=1,locked=false}}});clientMenu()
editViaPicker();H.Advance(1)
shows('opened from the Journal',with(CHROME,BUILD2,'Save changes'))
check(#options()==11,'the opened Wishlist has the same Options menu')
CloseDropDownMenus()
-- Closing the editor closes its open menu.
options()
check(DropDownList1:IsShown(),'precondition: the menu is open')
_G.NexusEditorFrame:Hide()
check(not DropDownList1:IsShown(),'the editor closes its Options menu with it')
rawPrint('PASS editor_declutter_controls checks='..checks)
