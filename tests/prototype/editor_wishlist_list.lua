-- Wishlist editor, design C (private A + B prototype): the saved Wishlists
-- stand in a list on the left for as long as the editor is open, and the
-- opened one's detail is beside it. The Wishlist dropdown is gone: a row of
-- the list opens its Wishlist, "+ New Wishlist" under the list starts a
-- draft, and the Saved Build selector stands beside the name.
--
-- What this pins, with the real editor, controller and adapter on a
-- synthetic server:
--   1. no saved Wishlist: the heading, the draft's own row (it follows the
--      typed name and takes no click), the "none saved" line, New Wishlist;
--   2. an assigned and an unassigned Wishlist: each row names its Saved
--      Build, the opened one is marked, the name's place says what is
--      edited, and the Saved Build selector stays in the name's row;
--   3. switching the Saved Build with the real selector menu, and creating
--      an unassigned Wishlist: the list follows, nothing else is assigned;
--   4. thirty Wishlists: one page of rows and a pager, the wheel moves a row
--      at a time and stops at both ends, a refresh or a row's click leaves
--      the list where it is, and a Wishlist opened from outside the shown
--      rows is brought into view;
--   5. every part of the window apart from the others and inside it, with a
--      new draft and an opened Wishlist, at each text-size model and on a
--      1024 px UI;
--   6. the draft guard: with an unsaved Plan draft set aside, a row of the
--      list and New Wishlist replace nothing;
--   7. each of the six language packs, Russian with its exact words: the
--      list's texts are the pack's entries of the keys the dropdown used,
--      and long Cyrillic names and longer translations are cut at their
--      line and whole on its hover, or wrap inside their row.
-- Looking, hovering, scrolling and switching upload and assign nothing.
-- Text widths come from tests/prototype/layout_geometry_support.lua (the
-- 16 px face is the model of a replacement UI font); native pixel fit and
-- ElvUI's own skin are NOT TESTED here.
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local H,A
local E1={{spellId=201172,quality=0,stacks=1}}
local E2={{spellId=201173,quality=0,stacks=1}}
local EF={{spellId=201174,quality=0,stacks=1}}

local function Boot(o)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonholdEchoJournal=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorRail=nil
 NexusWishlistEditorLoadoutMenu=nil;NexusWishlistEditorOptionsButton=nil;NexusEditorSearch=nil
 NexusCommunityBuildsFrame=nil
 H=dofile('tests/prototype/harness.lua')
 if o.font then G.UseFont(o.font) end
 -- A saved language choice, as the client's saved settings would hold it.
 if o.language then NexusDB={settings={uiLanguage=o.language}} end
 H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Two',0,5);H.AddEcho(201174,'Echo Free',0,5)
 H.service.GetServerMaxSlots=function() return 5 end
 H.perks.serverBuildSlots=o.slots
 H.perks.serverActiveSlot=o.active or 0
 ProjectEbonhold.OrbService={IsStateKnown=function()return true end,GetCharges=function()return 0 end,
  IsOfferPending=function()return false end,RequestCharges=function()end,
  ConfirmSpend=function()error('editing must not spend')end}
 H.Boot();A=Nexus.GameAdapter
 H.Notify();A.Poll();H.Advance(1)
 for _=1,400 do
  if Nexus.StartupStatus().state~='pending' then break end
  H.Advance(.05,.05)
 end
end
-- Two Saved Builds; W-One is assigned to the first, W-Free to none.
local function Slots2()
 return {[1]={name='One',verified=true,echoes=H and H.Clone(E1) or E1},[2]={name='Two',verified=true,echoes=E2},
  [101]={name='W-One',verified=false,echoes=E1},[107]={name='W-Free',verified=false,echoes=EF}}
end
local function Assign(slot,name,echoes)
 local ok,why=A.SetLoadoutWishlistIdentity(slot,name,H.Clone(echoes));assert(ok,why)
 H.Notify();A.Poll();H.Advance(1)
end
-- The editor's own controller (no public handle): its editing context.
local function Ctx()
 local show=Nexus.WishlistEditor.Show
 for i=1,255 do local n,v=debug.getupvalue(show,i);if not n then break end
  if n=='wishlistController' then return v.EditingContext() or {} end end
 error('editor controller not found')
end
local function Uploads() local n,last=0,nil;for _,a in ipairs(H.actions)do if a[1]=='upload' then n=n+1;last=a end end;return n,last end
local function Assignments() return V.printable(Nexus.Store.State().loadoutWishlists)..'/'..V.printable(Nexus.Store.State().firstRunWishlist) end
local function Rail() return assert(NexusWishlistEditorRail,'the editor has no Wishlist list') end
-- The saved Wishlists' rows as shown, top to bottom (not the draft's row or the pager).
local function Rows()
 local out={}
 for _,r in ipairs(Rail().rows) do if r:IsShown() then out[#out+1]=r end end
 return out
end
local function Row(name)
 for _,r in ipairs(Rows()) do if r._label:GetText()==name then return r end end
 error('Wishlist row absent: '..name)
end
local function Marked()
 local out={}
 for _,r in ipairs(Rows()) do if r._mark:IsShown() then out[#out+1]=r._label:GetText() end end
 return table.concat(out,',')
end
local function Button(text)
 for _,f in ipairs(H.frames)do
  if f.kind=='Button' and f:IsVisible() and V.Plain(f:GetText() or '')==text then return f end
 end
 error('visible button absent: '..text)
end
-- New Wishlist in any language: the editor's own button under the list.
local function NewButton()
 for _,f in ipairs(NexusEditorFrame.children) do
  if f.kind=='Button' and f:IsShown() and tostring(f:GetText() or ''):find('+ ',1,true)==1 then return f end
 end
 error('New Wishlist button absent')
end
-- The Saved Build selector, found by its structure (the editor's one
-- button with a dropdown arrow), not by its words.
local function Selector()
 for _,f in ipairs(NexusEditorFrame.children) do
  if f.kind=='Button' and f:IsShown() and f._arrow~=nil then return f end
 end
 error('Saved Build selector absent')
end
local function ChooseSavedBuild(slot)
 Selector():Click()
 local menu=assert(NexusWishlistEditorLoadoutMenu,'selector menu absent')
 local row=assert(menu:IsShown() and menu.rows[slot],'selector row absent: '..slot)
 row:GetScript('OnMouseDown')(row,'LeftButton')
 H.Advance(.6)
 check(not menu:IsShown(),'choosing Saved Build '..slot..' closes the selector menu')
end
local function Tooltip(region)
 local tip,lines=GameTooltip,nil
 local saved={SetOwner=tip.SetOwner,AddLine=tip.AddLine,Show=tip.Show,Hide=tip.Hide}
 tip.SetOwner=function() lines={} end
 tip.AddLine=function(_,t) if lines then lines[#lines+1]=tostring(t) end end
 tip.Show=function() end;tip.Hide=function() end
 region:GetScript('OnEnter')(region);region:GetScript('OnLeave')(region)
 for k,v in pairs(saved) do tip[k]=v end
 return lines or {}
end
local function Heard(fn)
 local heard,realPrint={},print
 print=function(...) heard[#heard+1]=tostring((...)) end
 local ok,why=pcall(fn)
 print=realPrint
 assert(ok,why)
 return V.Plain(table.concat(heard,' / '))
end

-- 1. No saved Wishlist.
Boot({slots={},active=0})
SlashCmdList.NEXUS('editor')
local frame=assert(NexusEditorFrame)
local rail=Rail()
check(frame:IsShown() and rail:IsVisible() and rail:GetParent()==frame,'the Wishlist list shows with the editor, as part of it')
check(rail._heading:GetText()=='Wishlists','the list is headed Wishlists: '..tostring(rail._heading:GetText()))
local headingTip=Tooltip(rail._headingHit)
check(headingTip[1]=='Wishlists' and headingTip[2]=='Choose wishlist to edit' and headingTip[3]==nil,
 'the heading\'s hover says what the list is for, in the dropdown button\'s words: '..table.concat(headingTip,' / '))
local draft=rail.draftRow
check(draft:IsShown() and draft._label:GetText()=='New Wishlist' and draft._sub:GetText()=='Draft - not saved' and draft._mark:IsShown(),
 'a new draft has the first, marked row: New Wishlist / Draft - not saved')
check(draft:GetScript('OnClick')==nil,'the draft\'s row takes no click')
local rows=Rows()
check(#rows==1 and rows[1]._label:GetText()=='No saved wishlists found' and not rows[1]:IsEnabled()
 and rows[1]:GetScript('OnClick')==nil and not rows[1]._mark:IsShown(),'with nothing saved, one plain line says so')
check(not rail.pager:IsShown(),'and there is no pager')
check(Button('+ New Wishlist'):GetParent()==frame,'New Wishlist stands in the editor, under the list')
check(NexusWishlistNameInput:IsVisible() and not frame._editingName:IsShown(),'a new draft shows the name box')
local before,actions=Assignments(),#H.actions
NexusWishlistNameInput:SetText('  Fire plan ');H.Advance(1)
check(draft._label:GetText()=='Fire plan','the draft\'s row follows the typed name: '..tostring(draft._label:GetText()))
local tip=Tooltip(draft)
check(tip[1]=='Fire plan' and tip[2]=='Draft - not saved' and tip[3]=='New Wishlist  -  choose another' and tip[4]==nil,
 'and its hover repeats both lines and, as the dropdown button read for a new Wishlist, says another can be chosen: '..table.concat(tip,' / '))
NexusWishlistNameInput:SetText('');H.Advance(1)
check(draft._label:GetText()=='New Wishlist','an emptied name is New Wishlist again')
draft:Click();rows[1]:Click();H.Advance(1)
check(Ctx().name==nil and #H.actions==actions and Assignments()==before,'clicking either line changes nothing')

-- 2. An assigned and an unassigned Wishlist.
Boot({slots=Slots2(),active=1})
Assign(1,'W-One',E1)
SlashCmdList.NEXUS('editor')
frame,rail=NexusEditorFrame,Rail()
before,actions=Assignments(),#H.actions
check(Ctx().name=='W-One' and Ctx().loadoutSlot==1,'fixture: the editor opens W-One of Saved Build One')
check(not rail.draftRow:IsShown(),'an opened Wishlist has no draft row')
rows=Rows()
check(#rows==2 and not rail.pager:IsShown(),'both saved Wishlists are listed, without a pager')
local one,free=Row('W-One'),Row('W-Free')
check(one._sub:GetText()=='Saved Build: One','the assigned row names its Saved Build: '..tostring(one._sub:GetText()))
check(free._sub:GetText()=='Saved Build: None','the unassigned row says so: '..tostring(free._sub:GetText()))
check(Marked()=='W-One','only the opened Wishlist is marked: '..Marked())
check(not NexusWishlistNameInput:IsVisible() and frame._editingName:IsShown() and frame._editingName:GetText()=='Editing: W-One',
 'the name\'s place says what is edited: '..tostring(frame._editingName:GetText()))
check(V.Plain(Selector():GetText()):find('Saved Build: One',1,true)==1,'the selector names Saved Build One: '..tostring(Selector():GetText()))
tip=Tooltip(one)
check(tip[1]=='W-One' and tip[2]=='Saved Build: One' and tostring(tip[3]):find('Editing: the Wishlist opened in this editor',1,true)
 and tip[4]==nil,'the opened row\'s hover says it is the one edited, and offers no switch')
tip=Tooltip(free)
check(tip[1]=='W-Free' and tip[3]=='Switch wishlist' and tip[4]=='Open a different saved wishlist in this editor.' and tip[5]==nil,
 'another row\'s hover says what its click does, under the dropdown\'s own heading: '..table.concat(tip,' / '))
free:Click();H.Advance(.6)
check(Ctx().name=='W-Free' and Ctx().loadoutSlot==nil,'a row\'s click opens its Wishlist, with no Saved Build')
check(Marked()=='W-Free' and frame._editingName:GetText()=='Editing: W-Free','the mark and the name line follow: '..Marked())
check(rail:IsVisible() and #Rows()==2,'and the list stays as it was')
Row('W-One'):Click();H.Advance(.6)
check(Ctx().name=='W-One' and Ctx().loadoutSlot==1 and Marked()=='W-One','the assigned row opens W-One with its Saved Build')

-- 3. The Saved Build selector, New Wishlist, and a created Wishlist.
ChooseSavedBuild(2)
check(Ctx().name==nil and V.Plain(Selector():GetText()):find('Saved Build: Two',1,true)==1,
 'an empty Saved Build opens a new draft for it: '..tostring(Selector():GetText()))
check(rail.draftRow:IsShown() and Marked()=='' and #Rows()==2 and NexusWishlistNameInput:IsVisible() and not frame._editingName:IsShown(),
 'the draft has the first row, and no saved Wishlist is marked')
ChooseSavedBuild(1)
check(Ctx().name=='W-One' and Marked()=='W-One' and not rail.draftRow:IsShown(),'choosing Saved Build One opens its Wishlist again')
Button('+ New Wishlist'):Click();H.Advance(.6)
check(Ctx().name==nil and rail.draftRow:IsShown() and Marked()=='' and NexusWishlistNameInput:GetText()=='',
 'New Wishlist starts an empty draft')
check(#H.actions==actions and Assignments()==before,'opening, hovering and switching upload and assign nothing')
NexusWishlistNameInput:SetText('Fresh plan')
for _,f in ipairs(H.frames)do if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==201174 then f:Click();break end end
Button('Create unassigned'):Click()
check(H.popup and H.popup.which=='WISHLISTREALIZER_CREATE_WISHLIST','Create unassigned asks for confirmation')
H.AcceptPopup()
local uploads,last=Uploads()
check(uploads==1,'the created Wishlist is uploaded once')
do
 local server=H.Clone(H.perks.serverBuildSlots);server[108]={name=last[3],verified=false,echoes=H.Clone(last[4])}
 H.perks.serverBuildSlots=server;H.Notify();A.Poll();H.Advance(4)
end
check(#Rows()==3 and Row('Fresh plan')._sub:GetText()=='Saved Build: None','the created Wishlist is listed, unassigned')
check(Assignments()==before,'and no Saved Build\'s assignment changed')

-- 4. Thirty Wishlists.
local function Crowd(font)
 local slots={[1]={name='One',verified=true,echoes=E1},[2]={name='Two',verified=true,echoes=E2}}
 for i=1,30 do
  slots[100+i]={name=('W-%02d'):format(i),verified=false,echoes={{spellId=201172+(i%3),quality=0,stacks=1+math.floor(i/3)}}}
 end
 Boot({slots=slots,active=1,font=font})
 Assign(1,'W-01',slots[101].echoes)
 SlashCmdList.NEXUS('editor')
 frame,rail=NexusEditorFrame,Rail()
end
local function First() return Rows()[1]._label:GetText() end
local function Last() local r=Rows();return r[#r]._label:GetText() end
Crowd(G.MODELS.default)
check(Ctx().name=='W-01','fixture: W-01 is open')
before,actions=Assignments(),#H.actions
check(#Rows()==14 and First()=='W-01' and Last()=='W-14','fourteen rows fill the list: '..First()..' to '..Last())
check(rail.pager:IsShown() and rail.pager._label:GetText():find('1-14 of 30',1,true)~=nil,
 'the last place is the pager: '..tostring(rail.pager._label:GetText()))
rail:GetScript('OnMouseWheel')(rail,1)
check(First()=='W-01','the wheel stops at the first row')
rail:GetScript('OnMouseWheel')(rail,-1)
check(First()=='W-02' and Last()=='W-15' and rail.pager._label:GetText():find('2-15 of 30',1,true)~=nil,
 'the wheel moves the list one row: '..First()..' to '..Last())
do local r=Rows()[3];r:GetScript('OnMouseWheel')(r,-1) end
check(First()=='W-03','the wheel over a row moves the list too')
check(Marked()=='','the opened Wishlist is above the shown rows: no shown row is marked')
Nexus.WishlistEditor.Refresh();H.Advance(5)
check(First()=='W-03','a refresh leaves the list where it is')
Row('W-10'):Click();H.Advance(.6)
check(Ctx().name=='W-10' and Marked()=='W-10' and First()=='W-03','a shown row\'s click opens it without moving the list')
for _=1,40 do rail:GetScript('OnMouseWheel')(rail,-1) end
check(First()=='W-17' and Last()=='W-30','the wheel stops at the last row: '..First()..' to '..Last())
check(rail.pager._label:GetText():find('17-30 of 30',1,true)~=nil,'and the pager says so: '..tostring(rail.pager._label:GetText()))
rail.pager:Click()
check(First()=='W-01' and Marked()=='W-10','the pager at the end comes round to the first rows; W-10 is still marked')
-- A Wishlist opened from outside the shown rows (as the Journal or the
-- Saved Build selector opens one) is brought into view.
do
 local target
 for _,c in ipairs(A.GetWishlistCandidates()) do if c.name=='W-25' then target=c end end
 assert(Nexus.WishlistEditor.OpenForWishlist(assert(target,'fixture: W-25'),nil));H.Advance(.6)
end
check(Ctx().name=='W-25' and Marked()=='W-25','W-25, opened from outside, is shown and marked: '..First()..' to '..Last())
Button('+ New Wishlist'):Click();H.Advance(.6)
check(rail.draftRow:IsShown() and #Rows()==13 and rail.pager:IsShown(),'a new draft takes the first place: thirteen rows and the pager')
check(#rail.rows<=14,'no more rows are built than the list has places: '..#rail.rows)
check(#H.actions==actions and Assignments()==before,'scrolling, paging and opening upload and assign nothing')

-- 5. Layout: every part apart from the others and inside the window.
local function Parts()
 local parts={}
 local function Add(name,region) if region and region:IsShown() then parts[#parts+1]={name,G.Rect(region,frame),region} end end
 Add('the Wishlist list',rail) -- New Wishlist stands inside it, under its rows
 Add('the name box',NexusWishlistNameInput)
 Add('the Editing line',frame._editingName)
 Add('the Saved Build selector',Selector())
 Add('Options',NexusWishlistEditorOptionsButton)
 Add('the search box',NexusEditorSearch)
 Add('the Echo list header',frame._listHeader)
 Add('the Echo list',frame._leftArea)
 Add('the chosen Echoes',frame._pickArea)
 Add('the destination row',frame._destinationRow)
 Add('the step line',frame._saveGuideText)
 Add('the save-only button',frame._saveOnlyBtn)
 return parts
end
local function VerifyLayout(label)
 local window=G.Rect(frame,frame)
 local parts=Parts()
 for i,p in ipairs(parts) do
  check(G.Inside(p[2],window),label..': '..p[1]..' '..G.Text(p[2])..' is inside the window')
  for j=i+1,#parts do
   check(G.Apart(p[2],parts[j][2]),label..': '..p[1]..' '..G.Text(p[2])..' and '..parts[j][1]..' '..G.Text(parts[j][2])..' are apart')
  end
 end
 local box=G.Rect(rail,frame)
 local newButton=G.Rect(NewButton(),frame)
 check(G.Inside(newButton,box),label..': New Wishlist '..G.Text(newButton)..' is inside the list '..G.Text(box))
 local lines={}
 if rail.draftRow:IsShown() then lines[#lines+1]=rail.draftRow end
 for _,r in ipairs(Rows()) do lines[#lines+1]=r end
 if rail.pager:IsShown() then lines[#lines+1]=rail.pager end
 for i,r in ipairs(lines) do
  local rect=G.Rect(r,frame)
  check(G.Inside(rect,box) and G.Apart(rect,newButton),label..': list line '..i..' '..G.Text(rect)..' is inside the list and above New Wishlist')
  check(G.Apart(rect,G.Rect(rail._heading,frame)),label..': list line '..i..' is below the heading')
  for j=i+1,#lines do check(G.Apart(rect,G.Rect(lines[j],frame)),label..': list lines '..i..' and '..j..' are apart') end
  for _,fs in ipairs({r._label,r._sub}) do
   check(G.Inside(G.Rect(fs,frame),rect) and fs:GetHeight()>=G.model.line,label..': list line '..i..' keeps a whole text line inside it')
  end
 end
 -- The detail's first row, left to right: the name, the selector, Options.
 local name=G.Rect(NexusWishlistNameInput:IsShown() and NexusWishlistNameInput or frame._editingName,frame)
 local selector,options=G.Rect(Selector(),frame),G.Rect(NexusWishlistEditorOptionsButton,frame)
 check(box[3]<=name[1] and name[3]<=selector[1] and selector[3]<=options[1],
  label..': the list, the name, the Saved Build selector and Options stand left to right')
 check(selector[2]<name[4] and name[2]<selector[4] and selector[2]<options[4] and options[2]<selector[4],
  label..': and the three share one row')
 print('EDITOR_WISHLIST_LIST',label,'list',G.Text(box),'lines',#lines,'name',G.Text(name),'selector',G.Text(selector))
end
for _,model in ipairs({G.MODELS.default,G.MODELS.px16,G.MODELS.small,G.MODELS.double}) do
 Crowd(model)
 VerifyLayout(model.name..' / opened')
 Button('+ New Wishlist'):Click();H.Advance(.6)
 NexusWishlistNameInput:SetText(string.rep('W',48));H.Advance(1)
 VerifyLayout(model.name..' / new draft')
end
-- A 1024 px UI: the window is scaled to fit, the arrangement is the same.
do
 Crowd(G.MODELS.default)
 local w,h=UIParent:GetWidth(),UIParent:GetHeight()
 frame:Hide();UIParent:SetSize(1024,768);Nexus.WishlistEditor.Show()
 local s=frame:GetScale()
 check(frame:IsShown() and s<1 and frame:GetWidth()*s<=1024,'a 1024 px UI scales the window to fit: '..s)
 VerifyLayout('1024 px UI / opened')
 frame:Hide();UIParent:SetSize(w,h)
end

-- 6. The draft guard, through the list's own controls.
Boot({slots=Slots2(),active=1})
Assign(1,'W-One',E1)
SlashCmdList.NEXUS('editor')
frame,rail=NexusEditorFrame,Rail()
Button('+ New Wishlist'):Click();H.Advance(.6)
NexusWishlistNameInput:SetText('Unsaved plan')
for _,f in ipairs(H.frames)do if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==201174 then f:Click();break end end
local row,newButton=Row('W-Free'),Button('+ New Wishlist')
do
 local ok,reason=Nexus.FullUIWorkspaces.ShowExplore()
 local builds=NexusCommunityBuildsFrame
 if builds and builds:IsShown() and frame:IsShown() then frame:Hide() end
 check(ok==true and builds and builds:IsShown() and not frame:IsShown(),'fixture: Explore replaced Plan: '..tostring(reason))
end
check(type(Nexus.WishlistEditor.SuspendedPlanDraft())=='table','fixture: the unsaved draft is set aside')
local REFUSED='An unsaved Plan draft is open in another workspace'
local said=Heard(function() row:GetScript('OnClick')(row,'LeftButton') end)
check(said:find(REFUSED,1,true)~=nil and Ctx().name==nil and not frame:IsShown(),'a row of the list replaces nothing and says why: '..said)
said=Heard(function() newButton:GetScript('OnClick')(newButton,'LeftButton') end)
check(said:find(REFUSED,1,true)~=nil and NexusWishlistNameInput:GetText()=='Unsaved plan' and not frame:IsShown(),
 'New Wishlist replaces nothing and says why: '..said)
check(Nexus.FullUIWorkspaces.ShowPlan()==true and frame:IsShown() and NexusWishlistNameInput:GetText()=='Unsaved plan'
 and rail.draftRow:IsShown() and rail.draftRow._label:GetText()=='Unsaved plan','back in Plan, the draft and its row are as they were')
check(Uploads()==0,'nothing was uploaded')

-- 7. The six language packs. Every text of the list is the session pack's
-- own entry of the key the dropdown used (none is new, none is English left
-- behind), with long Cyrillic Wishlist and Saved Build names, at the default
-- text size and at the 16 px face. A line that does not fit is cut at its
-- box and whole on its hover; the range of the pager and the "none saved"
-- line wrap onto the row's second line before they are cut.
local ENGLISH=dofile('tests/prototype/l10n_pseudo_support.lua').English()
local RUSSIAN={['editor.button.wishlists_nav']='\208\146\208\184\209\136\208\187\208\184\209\129\209\130\209\139',['editor.button.new_wishlist']='\208\157\208\190\208\178\209\139\208\185 \208\178\208\184\209\136\208\187\208\184\209\129\209\130',
 ['guide.label.word_draft']='\208\167\208\181\209\128\208\189\208\190\208\178\208\184\208\186 - \208\189\208\181 \209\129\208\190\209\133\209\128\208\176\208\189\209\145\208\189',['editor.menu.switch_saved_build_none']='Saved Build: \208\189\208\181\209\130',
 ['editor.menu.switch_empty']='\208\161\208\190\209\133\209\128\208\176\208\189\209\145\208\189\208\189\209\139\208\181 \208\178\208\184\209\136\208\187\208\184\209\129\209\130\209\139 \208\189\208\181 \208\189\208\176\208\185\208\180\208\181\208\189\209\139',['editor.label.wishlist_name']='\208\157\208\176\208\183\208\178\208\176\208\189\208\184\208\181 \209\129\208\191\208\184\209\129\208\186\208\176:'}
local TRANSLATED={'editor.button.wishlists_nav','editor.button.new_wishlist','guide.label.word_draft',
 'editor.menu.switch_empty','editor.menu.switch_more','editor.menu.pager_next','editor.button.editing',
 'editor.tooltip.switch_body','editor.tooltip.switch_editing','editor.label.wishlist_name',
 'editor.tooltip.switch_heading','editor.button.wishlist_choose','editor.button.new_wishlist_choose'}
local LONG_PLAN='\208\158\208\179\208\189\208\181\208\189\208\189\209\139\208\185 \208\188\208\176\208\179: \209\128\208\181\208\185\208\180\208\190\208\178\209\139\208\185 \208\177\208\184\208\187\208\180 \208\189\208\176 \208\191\208\190\209\129\208\187\208\181\208\180\208\189\208\181\208\179\208\190 \208\177\208\190\209\129\209\129\208\176'
local LONG_BUILD='\208\158\209\129\208\189\208\190\208\178\208\189\208\190\208\185 \208\189\208\176\208\177\208\190\209\128 \208\180\208\187\209\143 \209\128\208\181\208\185\208\180\208\190\208\178 \208\184 \208\191\208\190\208\180\208\183\208\181\208\188\208\181\208\187\208\184\208\185'
local function Wide(text) return G.Length(G.Visible(text))*G.model.char end
local function Languages(language)
 local L=Nexus.Localization
 local tag=language..' / '..G.model.name..': '
 check(L.ActiveLanguage()==language,tag..'fixture: the session language')
 for _,key in ipairs(TRANSLATED) do
  check(L.Text(key)~=ENGLISH[key],tag..key..' has the pack\'s own entry')
 end
 if language=='ruRU' then
  for key,text in pairs(RUSSIAN) do check(L.Text(key)==text,tag..key..' is the reviewed Russian: '..L.Text(key)) end
 end
 return L,tag
end
local function WholeOnHover(tag,what,row)
 local tip=Tooltip(row)
 check(tip[1]==row._label:GetText(),tag..what..' repeats its first line whole on its hover')
 local sub=row._sub:GetText()
 if sub and sub~='' then check(tip[2]==sub,tag..what..' repeats its second line whole on its hover') end
 return tip
end
for _,language in ipairs({'ruRU','frFR','deDE','esES','plPL','ptBR'}) do
 for _,model in ipairs({G.MODELS.default,G.MODELS.px16}) do
  -- Twenty Wishlists; the first is assigned to a long-named Saved Build.
  local slots={[1]={name=LONG_BUILD,verified=true,echoes=E1},[2]={name='Two',verified=true,echoes=E2}}
  for i=1,20 do
   slots[100+i]={name=i==1 and LONG_PLAN or ('W-%02d'):format(i),verified=false,
    echoes={{spellId=201172+(i%3),quality=0,stacks=1+math.floor(i/3)}}}
  end
  Boot({slots=slots,active=1,font=model,language=language})
  local L,tag=Languages(language)
  Assign(1,LONG_PLAN,slots[101].echoes)
  SlashCmdList.NEXUS('editor')
  frame,rail=NexusEditorFrame,Rail()
  before,actions=Assignments(),#H.actions
  check(Ctx().name==LONG_PLAN,tag..'fixture: the long-named Wishlist is open')
  -- The heading and New Wishlist.
  local heading=L.Text('editor.button.wishlists_nav')
  check(rail._heading:GetText()==heading and Wide(heading)<=rail._heading:GetWidth(),
   tag..'the heading is the pack\'s and fits its line: '..heading)
  local tip=Tooltip(rail._headingHit)
  check(tip[1]==heading and tip[2]==L.Text('editor.button.wishlist_choose') and tip[3]==nil,
   tag..'the heading\'s hover is the pack\'s own two entries: '..table.concat(tip,' / '))
  local newButton=NewButton()
  check(newButton:GetText()=='+ '..L.Text('editor.button.new_wishlist'),tag..'New Wishlist is the pack\'s entry: '..tostring(newButton:GetText()))
  local newFits=Wide(newButton:GetText())<=178
  check(newFits or language~='ruRU',tag..'the Russian New Wishlist label fits its button')
  -- The opened row: the long name is cut, the Saved Build line is the pack's.
  local opened=Rows()[1]
  check(opened._label:GetText()==LONG_PLAN and opened._mark:IsShown() and Wide(LONG_PLAN)>opened._label:GetWidth(),
   tag..'fixture: the opened row\'s long name does not fit its line')
  check(opened._sub:GetText()==L.Format('editor.menu.switch_saved_build',{name=LONG_BUILD}),
   tag..'the Saved Build line is the pack\'s template with the name as given: '..tostring(opened._sub:GetText()))
  tip=WholeOnHover(tag,'the opened row',opened)
  check(tip[3]==L.Text('editor.tooltip.switch_editing') and tip[4]==nil,tag..'and says it is the one edited, in the session language')
  local other=Rows()[2]
  check(other._sub:GetText()==L.Text('editor.menu.switch_saved_build_none'),tag..'an unassigned row says so in the session language')
  tip=WholeOnHover(tag,'another row',other)
  check(tip[3]==L.Text('editor.tooltip.switch_heading') and tip[4]==L.Text('editor.tooltip.switch_body') and tip[5]==nil,
   tag..'and what its click does, under the dropdown\'s heading, in the session language')
  check(frame._editingName:GetText()==L.Format('editor.button.editing',{name=LONG_PLAN}),
   tag..'the Editing line is the pack\'s template: '..tostring(frame._editingName:GetText()))
  tip=Tooltip(frame._editingHit)
  check(tip[1]==frame._editingName:GetText() and tip[2]==L.Text('editor.tooltip.switch_editing'),
   tag..'and its hover has the whole line and what Editing means')
  -- The pager: the range is whole, on one line or on both.
  local pager,perPage=rail.pager,#Rows()
  local more=L.Format('editor.menu.switch_more',{first=L.Count(1),last=L.Count(perPage),total=L.Count(20)})
  local nextLine=L.Format('editor.menu.pager_next',{count=L.Count(20-perPage)})
  check(pager:IsShown() and pager._label:GetText()==more,tag..'the pager\'s range is the pack\'s template: '..tostring(pager._label:GetText()))
  local lines=G.Rows(more,pager._label:GetWidth(),G.model.char)
  check(lines*G.model.line<=pager._label:GetHeight(),tag..'and is whole in its '..lines..' line(s): '..more)
  tip=Tooltip(pager)
  if lines==1 then
   check(pager._sub:GetText()==nextLine,tag..'with what a click shows under it: '..tostring(pager._sub:GetText()))
  else
   check(pager._sub:GetText()=='' and tip[2]==nextLine,tag..'with what a click shows on its hover')
  end
  check(tip[1]==more,tag..'the pager\'s hover repeats the range whole')
  VerifyLayout(language..' / '..model.name..' / opened')
  -- A new draft: the draft's row, the numbered name label and its box.
  newButton:Click();H.Advance(.6)
  local draft=rail.draftRow
  check(draft:IsShown() and draft._label:GetText()==L.Text('editor.button.new_wishlist')
   and draft._sub:GetText()==L.Text('guide.label.word_draft'),tag..'the draft\'s row is the pack\'s two entries')
  tip=WholeOnHover(tag,'the draft\'s row',draft)
  check(tip[3]==L.Text('editor.button.new_wishlist_choose') and tip[4]==nil,
   tag..'and says another can be chosen, in the session language: '..tostring(tip[3]))
  NexusWishlistNameInput:SetText(LONG_PLAN);H.Advance(1)
  check(draft._label:GetText()==LONG_PLAN,tag..'and follows a typed Cyrillic name as given')
  local nameLabel
  for _,region in ipairs(frame.regions) do
   if region.kind=='FontString' and region:IsShown() and region:GetText()=='1. '..L.Text('editor.label.wishlist_name') then nameLabel=region end
  end
  check(nameLabel~=nil,tag..'the name label is the pack\'s, numbered')
  local label,box,selector=G.Rect(nameLabel,frame),G.Rect(NexusWishlistNameInput,frame),G.Rect(Selector(),frame)
  check(Wide(nameLabel:GetText())<=nameLabel:GetWidth() and label[3]<=box[1] and box[3]<=selector[1] and box[3]-box[1]>=120,
   tag..'the whole name label, a name box of at least 120 units and the selector stand in a row: '..G.Text(label)..' '..G.Text(box))
  VerifyLayout(language..' / '..model.name..' / new draft')
  check(#H.actions==actions and Assignments()==before,tag..'nothing was uploaded or assigned')
  print('EDITOR_WISHLIST_LIST',language,model.name,'pager lines',lines,'New Wishlist label',newFits and 'fits' or 'cut, whole on hover')
  -- No saved Wishlist: the line wraps onto the row's second line.
  Boot({slots={},active=0,font=model,language=language})
  L,tag=Languages(language)
  SlashCmdList.NEXUS('editor')
  frame,rail=NexusEditorFrame,Rail()
  local none=Rows()[1]
  local empty=L.Text('editor.menu.switch_empty')
  check(none._label:GetText()==empty and none._sub:GetText()=='',tag..'the "none saved" line is the pack\'s: '..tostring(none._label:GetText()))
  lines=G.Rows(empty,none._label:GetWidth(),G.model.char)
  check(lines*G.model.line<=none._label:GetHeight() and G.Inside(G.Rect(none._label,frame),G.Rect(none,frame)),
   tag..'and is whole in its '..lines..' line(s) inside its row')
  check(Tooltip(none)[1]==empty,tag..'and whole on its hover')
 end
end

print('PASS editor_wishlist_list checks='..checks)
