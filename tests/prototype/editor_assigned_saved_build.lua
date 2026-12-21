-- Wishlist editor, design C, on a populated and assigned Saved Build: the
-- acceptance case the native runs could not show (every Saved Build of the
-- test character was empty).
--
-- Two populated Saved Builds, each with its own assigned Wishlist, and one
-- unassigned Wishlist. With the real editor, controller and adapter on a
-- synthetic server:
--   P1 opening shows the active Saved Build's Wishlist: its row of the list
--      names its Saved Build, and the selector beside the name names it too;
--   P2 looking around (every row of the list, the selector's menu opened and
--      closed) changes no assignment, uploads nothing and sends nothing;
--   P3 an edit of the assigned Wishlist, saved: one upload, to that
--      Wishlist's own slot; its Saved Build keeps it (same name, same
--      assignment, new contents); the other Saved Build's assignment and the
--      first-run plan are untouched;
--   P4 closing and reopening the editor shows the same Wishlist and Saved
--      Build;
--   P5 after a reload (logout, a fresh runtime over the same saved data and
--      the same server) the assignments are the saved ones and the editor
--      opens the same Wishlist of the same Saved Build.
-- Nothing here may spend: the Orb service raises on a spend.
-- Synthetic offline evidence only; native NOT RUN.
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('editor_assigned_saved_build')
local H,A
local E1={{spellId=201172,quality=0,stacks=1}}
local E2={{spellId=201173,quality=0,stacks=1}}
local EF={{spellId=201174,quality=0,stacks=1}}

local function Boot(o)
 Nexus=nil;NexusDB=o.db;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonholdEchoJournal=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorRail=nil
 NexusWishlistEditorLoadoutMenu=nil;NexusWishlistEditorOptionsButton=nil;NexusEditorSearch=nil
 NexusCommunityBuildsFrame=nil
 H=dofile('tests/prototype/harness.lua')
 H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Two',0,5);H.AddEcho(201174,'Echo Free',0,5)
 H.service.GetServerMaxSlots=function() return 5 end
 H.perks.serverBuildSlots=o.slots
 H.perks.serverActiveSlot=1
 ProjectEbonhold.OrbService={IsStateKnown=function()return true end,GetCharges=function()return 3 end,
  IsOfferPending=function()return false end,RequestCharges=function()end,
  ConfirmSpend=function()error('the editor must not spend')end}
 H.Boot();A=Nexus.GameAdapter
 H.Notify();A.Poll();H.Advance(1)
 for _=1,400 do
  if Nexus.StartupStatus().state~='pending' then break end
  H.Advance(.05,.05)
 end
end
local function Slots()
 return {[1]={name='One',verified=true,echoes=H and H.Clone(E1) or E1},[2]={name='Two',verified=true,echoes=E2},
  [101]={name='W-One',verified=false,echoes=E1},[102]={name='W-Two',verified=false,echoes=E2},
  [107]={name='W-Free',verified=false,echoes=EF}}
end
local function Ctx()
 local show=Nexus.WishlistEditor.Show
 for i=1,255 do local n,v=debug.getupvalue(show,i);if not n then break end
  if n=='wishlistController' then return v.EditingContext() or {} end end
 error('editor controller not found')
end
local function Assignment(slot)
 local s=Nexus.Store.State();local r=s.loadoutWishlists and s.loadoutWishlists[slot]
 return r and {name=r.name,key=r.key,id=r.assignmentId} or nil
end
local function Same(a,b) return (a==nil and b==nil) or (a~=nil and b~=nil and a.name==b.name and a.key==b.key and a.id==b.id) end
local function FirstRun() return Nexus.Store.State().firstRunWishlist end
local function Uploads() local n,last=0,nil;for _,a in ipairs(H.actions)do if a[1]=='upload' then n=n+1;last=a end end;return n,last end
local function Rail() return assert(NexusWishlistEditorRail,'the editor has no Wishlist list') end
local function Row(name)
 for _,r in ipairs(Rail().rows) do if r:IsShown() and r._label:GetText()==name then return r end end
 error('Wishlist row absent: '..name)
end
local function Marked()
 local out={}
 for _,r in ipairs(Rail().rows) do if r:IsShown() and r._mark:IsShown() then out[#out+1]=r._label:GetText() end end
 return table.concat(out,',')
end
local function Selector()
 for _,f in ipairs(NexusEditorFrame.children) do
  if f.kind=='Button' and f:IsShown() and f._arrow~=nil then return f end
 end
 error('Saved Build selector absent')
end
local function SelectorText() return V.Plain(Selector():GetText() or '') end
local function SaveButton()
 for _,text in ipairs({'Save changes','Save & assign','Save Wishlist'}) do
  for _,f in ipairs(H.frames) do
   if f.kind=='Button' and f:IsVisible() and V.Plain(f:GetText() or '')==text then return f,text end
  end
 end
 error('no Save button is shown')
end
local function SelectedRow(id)
 for _,f in ipairs(H.frames)do if f:IsVisible() and f.plus and f.data and f.data.spellId==id then return f end end
 error('visible selected row absent: '..id)
end
-- The shown state of the list for the two assigned Wishlists and the free one.
local function Shown()
 return Row('W-One')._sub:GetText()..' | '..Row('W-Two')._sub:GetText()..' | '..Row('W-Free')._sub:GetText()
end
local WANT='Saved Build: One | Saved Build: Two | Saved Build: None'
-- A table's contents as text, keys in order (the support's printable gives a
-- table's address).
local function Dump(v)
 if type(v)~='table' then return tostring(v) end
 local keys={}
 for k in pairs(v) do keys[#keys+1]=k end
 table.sort(keys,function(x,y) return tostring(x)<tostring(y) end)
 local out={}
 for _,k in ipairs(keys) do out[#out+1]=tostring(k)..'='..Dump(v[k]) end
 return '{'..table.concat(out,',')..'}'
end

local savedDb,server
C.scenario('P1-P4 the assigned Wishlist of a populated Saved Build: look, edit, save, reopen',function()
 Boot({slots=Slots()})
 for slot,pair in pairs({[1]={'W-One',E1},[2]={'W-Two',E2}}) do
  local ok,why=A.SetLoadoutWishlistIdentity(slot,pair[1],H.Clone(pair[2]));assert(ok,why)
 end
 H.Notify();A.Poll();H.Advance(1)
 local one,two=Assignment(1),Assignment(2)
 if not C.setup(one and one.name=='W-One' and two and two.name=='W-Two' and FirstRun()==nil,
  'fixture: Saved Builds One and Two each hold Echoes and have their own Wishlist; no first-run plan') then return end
 local sent,actions=#H.sent,#H.actions
 local builds=Dump(H.perks.serverBuildSlots[1])..Dump(H.perks.serverBuildSlots[2])

 -- P1
 SlashCmdList.NEXUS('editor')
 local frame=assert(NexusEditorFrame)
 C.expect(frame:IsShown() and Rail():IsVisible() and Ctx().name=='W-One' and Ctx().loadoutSlot==1,
  'P1: the editor opens W-One of the active Saved Build One',tostring(Ctx().name)..' / '..tostring(Ctx().loadoutSlot))
 C.expect(Shown()==WANT and Marked()=='W-One','P1: each row of the list names its Saved Build; the opened one is marked',Shown())
 C.expect(SelectorText():find('Saved Build: One',1,true)==1,'P1: the selector beside the name names Saved Build One',SelectorText())

 -- P2
 Row('W-Free'):Click();H.Advance(.6)
 C.guard(Ctx().name=='W-Free' and Ctx().loadoutSlot==nil,'P2: the unassigned row opens with no Saved Build')
 Row('W-Two'):Click();H.Advance(.6)
 C.expect(Ctx().name=='W-Two' and Ctx().loadoutSlot==2 and SelectorText():find('Saved Build: Two',1,true)==1,
  'P2: the other assigned row opens with its own Saved Build',SelectorText())
 Row('W-One'):Click();H.Advance(.6)
 Selector():Click()
 local menu=assert(NexusWishlistEditorLoadoutMenu,'selector menu absent')
 C.guard(menu:IsShown(),'P2: the selector opens its menu')
 Selector():Click();H.Advance(.6)
 C.guard(not menu:IsShown(),'P2: a second click closes it with nothing chosen')
 C.expect(Ctx().name=='W-One' and Ctx().loadoutSlot==1 and Shown()==WANT and Marked()=='W-One',
  'P2: back on W-One the list and the selector are as they were',Shown())
 C.expect(Same(Assignment(1),one) and Same(Assignment(2),two) and FirstRun()==nil,'P2: looking around changed no assignment')
 C.expect(Uploads()==0 and #H.sent==sent and #H.actions==actions,'P2: and uploaded, sent and did nothing',#H.actions-actions)

 -- P3
 SelectedRow(201172).plus:Click()
 local save,label=SaveButton()
 save:Click()
 if not C.setup(H.popup and H.popup.which=='WISHLISTREALIZER_UPDATE_WISHLIST','P3: fixture: '..label..' asks for confirmation',H.popup and H.popup.which) then return end
 H.AcceptPopup()
 local uploads,last=Uploads()
 if not C.expect(uploads==1 and last[2]==101,'P3: one upload, to the edited Wishlist\'s own slot',uploads..' / '..tostring(last and last[2])) then return end
 do
  local rows=H.Clone(H.perks.serverBuildSlots);rows[101]={name='W-One',verified=false,echoes=H.Clone(last[4])}
  H.perks.serverBuildSlots=rows;H.Notify();A.Poll();H.Advance(4)
 end
 local after=Assignment(1)
 -- A save writes the assignment again under a new serial (assignmentId);
 -- what the Saved Build keeps is the Wishlist, by name, with its new contents.
 C.expect(after~=nil and after.name=='W-One' and after.key~=one.key,
  'P3: Saved Build One keeps W-One, with the edited contents',after and tostring(after.name))
 C.expect(Same(Assignment(2),two),'P3: Saved Build Two\'s assignment is untouched')
 C.expect(FirstRun()==nil,'P3: no first-run plan was written')
 C.expect(Dump(H.perks.serverBuildSlots[1])..Dump(H.perks.serverBuildSlots[2])==builds,
  'P3: the Saved Builds\' own Echoes and names on the server are as before')
 C.expect(Ctx().name=='W-One' and Ctx().loadoutSlot==1 and Shown()==WANT and Marked()=='W-One'
  and SelectorText():find('Saved Build: One',1,true)==1,'P3: the list and the selector still show W-One on Saved Build One',Shown())
 C.expect(#H.sent==sent,'P3: saving sent nothing to other players',#H.sent-sent)

 -- P4
 frame:Hide();H.Advance(.6)
 SlashCmdList.NEXUS('editor');H.Advance(.6)
 C.expect(frame:IsShown() and Ctx().name=='W-One' and Ctx().loadoutSlot==1 and Shown()==WANT and Marked()=='W-One',
  'P4: closed and reopened, the editor shows W-One of Saved Build One',Shown())
 C.expect(Same(Assignment(1),after) and Same(Assignment(2),two) and Uploads()==1,'P4: reopening assigned and uploaded nothing')

 H.Fire('PLAYER_LOGOUT')
 savedDb,server=H.Clone(NexusDB),H.Clone(H.perks.serverBuildSlots)
 savedDb._after,savedDb._two=nil,nil
 C.guard(Same(Assignment(1),after) and Same(Assignment(2),two),'P4: logout leaves the assignments as saved')
 _G.__assignedAfter,_G.__assignedTwo=after,two
end)

C.scenario('P5 after a reload the assignments and the editor are the saved ones',function()
 if not C.setup(savedDb~=nil and server~=nil,'P5: fixture: the saved data and the server of P1-P4') then return end
 local after,two=_G.__assignedAfter,_G.__assignedTwo
 Boot({slots=server,db=savedDb})
 C.expect(Same(Assignment(1),after) and Same(Assignment(2),two) and FirstRun()==nil,
  'P5: the fresh runtime reads the saved assignments of both Saved Builds',Dump(Assignment(1)))
 local sent,actions=#H.sent,#H.actions
 SlashCmdList.NEXUS('editor');H.Advance(.6)
 C.expect(NexusEditorFrame:IsShown() and Ctx().name=='W-One' and Ctx().loadoutSlot==1,
  'P5: the editor opens W-One of Saved Build One',tostring(Ctx().name)..' / '..tostring(Ctx().loadoutSlot))
 C.expect(Shown()==WANT and Marked()=='W-One' and SelectorText():find('Saved Build: One',1,true)==1,
  'P5: the list and the selector name the same Saved Builds',Shown())
 C.expect(Same(Assignment(1),after) and Same(Assignment(2),two) and Uploads()==0 and #H.sent==sent and #H.actions==actions,
  'P5: opening after the reload assigned, uploaded, sent and did nothing',#H.actions-actions)
end)

C.finish('Wishlist editor design C on populated, assigned Saved Builds: look, edit, save, reopen, reload; synthetic, native NOT RUN')
