-- Player report (private 9907 playtest, level-2 character): after a Wishlist
-- was created, after + New Wishlist and after the window was closed and
-- reopened, the Build Library's Copy into Editor and the Echo Journal's Edit
-- wishlist were still refused with "An unsaved Plan draft is open in another
-- workspace". Leaving Plan for Explore or a game page set the draft aside and
-- every replacement was then refused, whether or not the draft held anything
-- unsaved.
-- A draft set aside is protected only while replacing it would lose work: a
-- typed name, an Echo choice, a copied or imported draft, or edits made since
-- the last save. A blank draft, a Wishlist opened and left as it is, and a
-- draft as it was last saved are replaced like the draft of an open Plan.
-- Categories (tests/prototype/view_regression_support.lua): EXPECT is the
-- reported defect and fails on the unpatched product; GUARD already holds
-- there and must keep holding; SETUP is the fixture.
-- Real TOC boot, adapter, controller, editor, workspace navigation and the
-- editor's own StaticPopup handlers; the host services are the synthetic
-- harness. No native click, layout or server answer is claimed.
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('plan_draft_lock_clean')
local H,A
local E1={{spellId=201172,quality=0,stacks=1}}
local E2={{spellId=201175,quality=0,stacks=1}}
local EF={{spellId=201174,quality=0,stacks=1}}
local REFUSED='An unsaved Plan draft is open in another workspace'

local function Boot()
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil;EchoJournalMicroButton=nil
 -- Named frames of an earlier boot in this process are not this boot's.
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorSwitchButton=nil
 NexusActiveWishlistSelector=nil;NexusWishlistOnlyPicker=nil;NexusWishlistAssignNowButton=nil
 NexusLoadoutAssociationPanel=nil;NexusWishlistRolePicker=nil;NexusWishlistRoleConfirm=nil
 NexusWishlistRoleUseOwned=nil;NexusWishlistRoleCancel=nil
 NexusCommunityBuildsFrame=nil;NexusLeaderboardFrame=nil;NexusSharedStartupFrame=nil
 H=dofile('tests/prototype/harness.lua')
 H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201174,'Echo Free',0,5);H.AddEcho(201175,'Echo Fire',0,5)
 H.service.GetServerMaxSlots=function() return 6 end
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes=E1},
  [107]={name='W-Free',verified=false,echoes=EF},[108]={name='W-Fire',verified=false,echoes=E2}}
 H.perks.serverActiveSlot=1
 H.Boot();A=Nexus.GameAdapter
 H.Notify();A.Poll();H.Advance(1)
 for _=1,400 do
  if Nexus.StartupStatus().state~='pending' then break end
  H.Advance(.05,.05)
 end
 SlashCmdList.NEXUS('editor')
end

local function Name(text) NexusWishlistNameInput:SetText(text) end
local function ClickCatalog(id)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==id then f:Click();return end
 end
 error('visible catalog row absent: '..id)
end
local APPLY_LABELS={['Create & assign']=true,['Create unassigned']=true,['Save & assign']=true,['Save changes']=true}
local function Save()
 local before=H.popup
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f:GetParent()==NexusEditorFrame
   and APPLY_LABELS[V.Plain(f:GetText() or '')] then
   f:GetScript('OnClick')(f,'LeftButton');break
  end
 end
 local p=H.popup
 if p==nil or p==before then return false end
 H.popup=nil
 StaticPopupDialogs[p.which].OnAccept(p.frame,p.data)
 H.Advance(5)
 return true
end
local function Uploads()
 local n=0
 for _,a in ipairs(H.actions) do if a[1]=='upload' then n=n+1 end end
 return n
end
local function Draft() return Nexus.WishlistEditor.DebugDraftState() end
local function Heard(fn)
 local heard,realPrint={},print
 print=function(...) heard[#heard+1]=tostring((...)) end
 local ok,a,b=pcall(fn)
 print=realPrint
 assert(ok,a)
 return V.Plain(table.concat(heard,' / ')),a,b
end
-- Leave Plan through the real Explore tab; the draft is set aside.
local function LeaveForExplore(tag)
 local ok,reason=Nexus.FullUIWorkspaces.ShowExplore()
 local builds=_G.NexusCommunityBuildsFrame
 if builds and builds:IsShown() and NexusEditorFrame:IsShown() then NexusEditorFrame:Hide() end
 C.setup(ok==true and builds and builds:IsShown() and not NexusEditorFrame:IsShown(),
  tag..': fixture: Explore replaced Plan',reason)
end
local function Copy()
 return Nexus.WishlistEditor.OpenForCandidate({title='Library build',echoes=H.Clone(E2)})
end
local function Saved(slot)
 for _,w in ipairs(A.GetWishlistCandidates() or {}) do
  if tonumber(w.slot)==slot then return w end
 end
 error('fixture Wishlist absent: '..slot)
end
local function SetAside() return Nexus.WishlistEditor.SuspendedPlanDraft() end

C.scenario('L1 a blank draft set aside does not refuse Copy into Editor',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 C.setup(NexusEditorFrame:IsShown() and Draft().pending==0 and NexusWishlistNameInput:GetText()=='',
  'L1: fixture: + New Wishlist left a blank draft')
 LeaveForExplore('L1')
 C.expect(SetAside()==nil,'L1: a blank draft is not reported as an unsaved draft set aside')
 local said,opened,why=Heard(Copy)
 C.expect(opened==true,'L1: Copy into Editor opens the draft',why)
 C.expect(not said:find(REFUSED,1,true),'L1: and says nothing about an unsaved Plan draft',said)
 C.expect(NexusEditorFrame:IsShown() and NexusWishlistNameInput:GetText()=='Library build'
  and Draft().pending==1,'L1: Plan shows the copied draft',NexusWishlistNameInput:GetText())
 C.guard(Uploads()==0,'L1: nothing was uploaded',Uploads())
end)

C.scenario('L2 a draft as it was just created does not refuse Copy into Editor',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 Name('Disposable test');ClickCatalog(201174)
 C.setup(Save() and Uploads()==1,'L2: fixture: the draft was created once',Uploads())
 LeaveForExplore('L2')
 C.expect(SetAside()==nil,'L2: the created draft is not reported as an unsaved draft set aside')
 local said,opened,why=Heard(Copy)
 C.expect(opened==true,'L2: Copy into Editor opens the draft',why)
 C.expect(not said:find(REFUSED,1,true),'L2: and says nothing about an unsaved Plan draft',said)
 C.guard(Uploads()==1,'L2: the copy uploads nothing',Uploads())
end)

C.scenario('L3 a Wishlist opened and left as it is does not refuse the Journal Edit of another',function()
 Boot()
 C.setup(Nexus.WishlistEditor.OpenForWishlist(Saved(107))==true and Draft().pending==1,
  'L3: fixture: W-Free is open in Plan')
 LeaveForExplore('L3')
 C.expect(SetAside()==nil,'L3: an unedited Wishlist is not reported as an unsaved draft set aside')
 local said,opened=Heard(function() return Nexus.WishlistEditor.OpenForWishlist(Saved(108)) end)
 C.expect(opened==true,'L3: Edit wishlist opens the other Wishlist')
 C.expect(not said:find(REFUSED,1,true),'L3: and says nothing about an unsaved Plan draft',said)
 C.guard(Uploads()==0,'L3: nothing was uploaded',Uploads())
end)

C.scenario('L4 a saved edit of an opened Wishlist is clean again',function()
 Boot()
 C.setup(Nexus.WishlistEditor.OpenForWishlist(Saved(107))==true,'L4: fixture: W-Free is open in Plan')
 ClickCatalog(201175)
 C.setup(Save() and Uploads()==1,'L4: fixture: the edit was saved once',Uploads())
 LeaveForExplore('L4')
 local said,opened,why=Heard(Copy)
 C.expect(opened==true,'L4: Copy into Editor opens the draft',why)
 C.expect(not said:find(REFUSED,1,true),'L4: and says nothing about an unsaved Plan draft',said)
end)

C.scenario('L5 a closed and reopened Plan does not refuse New Wishlist from another window',function()
 Boot()
 NexusEditorFrame:Hide()
 C.setup(Nexus.FullUIWorkspaces.ShowPlan()==true and NexusEditorFrame:IsShown(),'L5: fixture: Plan reopened')
 LeaveForExplore('L5')
 local said,_,why=Heard(function() return Nexus.WishlistEditor.NewWishlist() end)
 C.expect(why~='Plan draft suspended' and NexusEditorFrame:IsShown(),
  'L5: New Wishlist opens a blank draft',why)
 C.expect(not said:find(REFUSED,1,true),'L5: and says nothing about an unsaved Plan draft',said)
end)

local function Refused(tag,what)
 local before=V.printable(Draft().pending)..'/'..NexusWishlistNameInput:GetText()
 C.guard(type(SetAside())=='table',tag..': '..what..' is reported as an unsaved draft set aside')
 local said,opened,why=Heard(Copy)
 C.guard(opened==false and why=='Plan draft suspended',tag..': Copy into Editor is refused',why)
 C.guard(said:find(REFUSED,1,true)~=nil,tag..': and the refusal says why',said)
 local newOpened,newWhy=Nexus.WishlistEditor.NewWishlist()
 C.guard(newOpened==false and newWhy=='Plan draft suspended',tag..': New Wishlist is refused',newWhy)
 C.guard(V.printable(Draft().pending)..'/'..NexusWishlistNameInput:GetText()==before
  and not NexusEditorFrame:IsShown(),tag..': the draft set aside is kept as it was')
 C.guard(Nexus.FullUIWorkspaces.ShowPlan()==true and NexusEditorFrame:IsShown()
  and V.printable(Draft().pending)..'/'..NexusWishlistNameInput:GetText()==before,
  tag..': returning to Plan shows that draft')
end

C.scenario('G1 a typed name alone is protected',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 Name('Only a name')
 LeaveForExplore('G1')
 Refused('G1','a named draft')
end)

C.scenario('G2 an Echo choice is protected',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 ClickCatalog(201174)
 LeaveForExplore('G2')
 Refused('G2','a draft with an Echo')
end)

C.scenario('G3 an edit after the Create is protected',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 Name('Created then edited');ClickCatalog(201174)
 C.setup(Save() and Uploads()==1,'G3: fixture: the draft was created once',Uploads())
 ClickCatalog(201175)
 LeaveForExplore('G3')
 Refused('G3','a created draft edited since')
 C.guard(Uploads()==1,'G3: nothing more was uploaded',Uploads())
end)

C.scenario('G4 an edit of an opened Wishlist is protected',function()
 Boot()
 C.setup(Nexus.WishlistEditor.OpenForWishlist(Saved(107))==true,'G4: fixture: W-Free is open in Plan')
 ClickCatalog(201175)
 LeaveForExplore('G4')
 Refused('G4','an edited Wishlist')
 C.guard(Uploads()==0,'G4: nothing was uploaded',Uploads())
end)

C.scenario('G5 a copied draft not yet saved is protected',function()
 Boot()
 C.setup(Copy()==true and Draft().pending==1,'G5: fixture: a library build was copied into Plan')
 LeaveForExplore('G5')
 Refused('G5','a copied draft')
end)

-- The Echo Journal's chooser: the gear of a listed Wishlist asks the editor to
-- open it. A genuine block is said where the player asked (the gear's hover)
-- and the chooser stays; a draft with nothing unsaved is replaced as before.
local function JournalGear(name)
 local journal=CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent)
 journal:Show();Nexus.JournalTab.RefreshAssociations()
 NexusActiveWishlistSelector:Click()
 for _,row in ipairs(NexusWishlistOnlyPicker.children) do
  if row.gear and row:IsVisible() and row.nameButton.text:GetText():find(name,1,true) then return row.gear end
 end
 error('chooser row absent: '..name)
end
local function Hover(button)
 local lines,real={},GameTooltip.AddLine
 GameTooltip.AddLine=function(_,text) lines[#lines+1]=tostring(text) end
 local ok,err=pcall(button:GetScript('OnEnter'),button)
 GameTooltip.AddLine=real
 assert(ok,err)
 return V.Plain(table.concat(lines,' / '))
end

C.scenario('J1 a genuine block is said on the Journal gear and the chooser stays',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 Name('Only a name')
 LeaveForExplore('J1')
 local gear=JournalGear('W-Fire')
 C.expect(Hover(gear):find(REFUSED,1,true)~=nil,'J1: the gear\'s hover says why Edit is refused',Hover(gear))
 local said=Heard(function() gear:Click() end)
 C.expect(NexusWishlistOnlyPicker:IsShown(),'J1: the refused Edit leaves the chooser open')
 C.guard(said:find(REFUSED,1,true)~=nil and not NexusEditorFrame:IsShown()
  and NexusWishlistNameInput:GetText()=='Only a name','J1: the draft set aside is kept and chat says why',said)
end)

C.scenario('J2 with nothing unsaved the Journal gear opens the Wishlist',function()
 Boot()
 Nexus.WishlistEditor.NewWishlist()
 LeaveForExplore('J2')
 local gear=JournalGear('W-Fire')
 C.guard(not Hover(gear):find(REFUSED,1,true),'J2: the gear\'s hover names no block',Hover(gear))
 local said=Heard(function() gear:Click() end)
 C.expect(NexusEditorFrame:IsShown() and Draft().pending==1
  and not said:find(REFUSED,1,true),'J2: Edit wishlist opens W-Fire with its Echo',said)
 C.guard(not NexusWishlistOnlyPicker:IsShown(),'J2: and the chooser closes')
end)

C.finish()
