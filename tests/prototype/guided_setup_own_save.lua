-- Guided setup: after the guide's own "Create & assign", Continue on the
-- Wishlist step no longer asks the player to pick the same destination again
-- (step 3) and to confirm the same assignment again (step 4). It opens the
-- lesson (step 5) with both steps done, and only when the Assign step would
-- read "verified" from that very save now: the save was awaited by the guide,
-- it wrote a destination, the receipt is bound to this owner, epoch and
-- session, its action token is still the destination's current token and the
-- fresh read back shows this Wishlist. Everything else walks the steps one at
-- a time as before: Create unassigned, a listed Wishlist that is merely
-- already linked (observed), a save the guide did not await, a destination
-- changed since the save (stale), a pending role choice, a read back that
-- fails, and a destination the player already chose elsewhere.
-- EXPECT fails on the parent commit; GUARD holds on both; SETUP is the fixture.
-- Real TOC boot, editor, confirmation handler, adapter and guide core; the
-- host services are the synthetic harness. Fault routers replace one adapter
-- field and are restored. No native claim.
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('guided_setup_own_save')
local H,A,G,writes
local E1={{spellId=201172,quality=0,stacks=1}}
local E2={{spellId=201175,quality=0,stacks=1}}
local E6={{spellId=201173,quality=0,stacks=1}}
local EF={{spellId=201174,quality=0,stacks=1}}
local WRITERS={'SetLoadoutWishlist','SetFirstRunWishlist','SetLoadoutWishlistIdentity','SetFirstLoadoutWishlistIdentity',
 'UpdateWishlistAssociationAfterSave','ClearLoadoutWishlist','ClearFirstRunWishlist','SetFirstRunWishlistIdentity'}
local NAMES={'ProjectEbonholdEchoJournal','EchoJournalMicroButton','NexusEditorFrame','NexusWishlistNameInput',
 'NexusActiveWishlistSelector','NexusWishlistOnlyPicker','NexusLoadoutAssociationPanel','NexusGuidedSetup',
 'NexusQuickStart','NexusQuickStartEscape','NexusPanel','NexusWishlistRolePicker','NexusWishlistRoleConfirm',
 'NexusWishlistRoleUseOwned','NexusWishlistRoleCancel','NexusWishlistSaveOnlyButton','NexusWishlistAssignNowButton'}

local function Boot(o)
 o=o or {}
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 for _,n in ipairs(NAMES) do _G[n]=nil end
 H=dofile('tests/prototype/harness.lua');H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Six',0,5)
 H.AddEcho(201174,'Echo Free',0,5);H.AddEcho(201175,'Echo Fire',0,5)
 H.service.GetServerMaxSlots=function() return 6 end
 if o.firstRun then
  H.perks.serverBuildSlots={[107]={name='W-Free',verified=false,echoes=EF}}
  H.perks.serverActiveSlot=0
 else
  H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes=E1},[2]={name='Fire PvE',verified=true,echoes=E2},
   [106]={name='W-Six',verified=false,echoes=E6},[107]={name='W-Free',verified=false,echoes=EF}}
  H.perks.serverActiveSlot=2
 end
 H.Boot();A=Nexus.GameAdapter;H.Notify();A.Poll();H.Advance(1)
 writes={}
 for _,k in ipairs(WRITERS) do local real=A[k]
  if type(real)=='function' then writes[k]=0;A[k]=function(...) writes[k]=writes[k]+1;return real(...) end end end
 if NexusQuickStart and NexusQuickStart:IsShown() then NexusQuickStart:Hide() end
 G=Nexus.GuidedSetup
end
local function Writes() local n=0;for _,c in pairs(writes) do n=n+c end;return n end
local function Uploads() local n=0;for _,a in ipairs(H.actions) do if a[1]=='upload' then n=n+1 end end;return n end
local function Stored(where)
 local s=Nexus.Store.State()
 if where=='first' then return s.firstRunWishlist end
 return s.loadoutWishlists and s.loadoutWishlists[where]
end
local function Cand(slot) for _,c in ipairs(A.GetWishlistCandidates() or {}) do if tonumber(c.slot)==slot then return c end end end
-- The editor's own button of that label, its confirmation accepted.
local function Press(label)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f:GetParent()==NexusEditorFrame and V.Plain(f:GetText() or '')==label then
   H.popup=nil;f:Click();local p=H.popup
   if p and p.which=='WISHLISTREALIZER_CREATE_WISHLIST' then H.popup=nil;StaticPopupDialogs[p.which].OnAccept(p.frame,p.data);return true end
  end
 end
 return false
end
local CODE
local function Draft(name)
 CODE=CODE or Nexus.Codec.EncodeEBH1({{spellId=201175,quality=0,stacks=1,locked=false}},'MAGE','Starter')
 Nexus.WishlistEditor.ImportEBH1String(CODE,name)
 return _G.NexusEditorFrame~=nil and NexusEditorFrame:IsShown()
end
-- The guide at its Wishlist step, as the coach opens the editor from it.
local function AtWishlistStep(await)
 G.Replay();G.SetPath('new')
 local moved=G.Next()
 if await~=false then G.AwaitSave() end
 return moved and G.StepId()=='wishlist'
end
-- Every visible text of the coach window.
local function CoachTexts()
 local out,seen={},{}
 local function vis(r) local v=r.shown;local p=r.parent;while v and p do v=p.shown;p=p.parent end;return v end
 local function walk(f)
  if not f or seen[f] then return end;seen[f]=true
  for _,r in ipairs(f.regions or {}) do
   if r.kind=='FontString' and r.text and r.text~='' and vis(r) then out[#out+1]=V.Plain(tostring(r.text)) end
  end
  for _,c in ipairs(f.children or {}) do walk(c) end
 end
 walk(_G.NexusGuidedSetup)
 return table.concat(out,' || ')
end

C.scenario('S1 own Create & assign to the active Saved Build: Continue opens the lesson',function()
 Boot()
 C.setup(AtWishlistStep(),'S1: fixture: the guide is at its Wishlist step and awaits a save')
 C.setup(Draft('Starter') and Press('Create & assign'),'S1: fixture: Create & assign was confirmed in the editor')
 C.setup(Stored(2) and Stored(2).name=='Starter' and Writes()==1,'S1: fixture: Saved Build 2 follows Starter by one write')
 local w=G.State().wishlist
 C.setup(w~=nil and w.source=='saved' and G.State().target==nil,'S1: fixture: the save is adopted and no destination was chosen in the guide')
 local writesBefore,uploads,sent=Writes(),Uploads(),#H.sent
 local moved=G.Next()
 print('OBSERVED','S1 step='..G.StepId()..' target='..tostring(G.State().target and G.State().target.destination))
 C.expect(moved and G.StepId()=='manual','S1: Continue opens the lesson (step 5), not the Saved Build step',G.StepId())
 local t=G.State().target
 C.expect(t~=nil and t.destination==2 and t.name=='Fire PvE','S1: the saved destination is the guide\'s chosen Saved Build',t and t.destination)
 local sm=G.Summary()
 C.expect(sm.target=='done' and sm.assign=='verified' and sm.wishlist=='done','S1: steps 2 to 4 read done and verified',
  tostring(sm.target)..'/'..tostring(sm.assign))
 C.guard(Writes()==writesBefore and Uploads()==uploads and #H.sent==sent,'S1: Continue writes, uploads and sends nothing')
 C.expect(G.AssignStatus().origin=='save','S1: the verification is the save receipt\'s')
 -- Both steps stay reachable and are still done.
 G.Back()
 C.expect(G.StepId()=='assign' and G.CanNext(),'S1: Back reaches the Assign step, which is done',G.StepId())
 G.Back()
 C.expect(G.StepId()=='target' and G.CanNext(),'S1: Back again reaches the Saved Build step, which is done',G.StepId())
 -- The coach window shows it.
 G.GoTo('wishlist');G.State().target=nil
 local ui=Nexus.GuidedSetupUI
 if C.setup(ui~=nil and ui.Show()==true and G.StepId()=='wishlist','S1: fixture: the coach window shows the Wishlist step') then
  local before=CoachTexts()
  C.setup(before:find('Step 2 of 7',1,true)~=nil,'S1: fixture: the window reads Step 2 of 7',before:sub(1,160))
  _G.NexusGuidedSetup.next:Click()
  local after=CoachTexts()
  print('OBSERVED','S1 window='..after:sub(1,200))
  C.expect(after:find('Step 5 of 7',1,true)~=nil,'S1: the window\'s Continue shows Step 5 of 7',after:sub(1,200))
 end
end)

C.scenario('S2 own Create & assign with no active Saved Build (first-run target)',function()
 Boot({firstRun=true})
 C.setup(AtWishlistStep(),'S2: fixture: the guide is at its Wishlist step and awaits a save')
 C.setup(Draft('Starter') and Press('Create & assign'),'S2: fixture: Create & assign was confirmed')
 C.setup(Stored('first') and Stored('first').name=='Starter','S2: fixture: the first-run target follows Starter')
 local moved=G.Next()
 local t=G.State().target
 print('OBSERVED','S2 step='..G.StepId()..' target='..tostring(t and t.destination))
 C.expect(moved and G.StepId()=='manual' and t~=nil and t.destination=='first','S2: Continue opens the lesson with the first-run target chosen',G.StepId())
 C.expect(G.Summary().assign=='verified','S2: the Assign step reads verified',G.Summary().assign)
end)

C.scenario('S3 Create unassigned walks the steps as before',function()
 Boot()
 C.setup(AtWishlistStep(),'S3: fixture: the guide awaits a save')
 C.setup(Draft('Loose') and Press('Create unassigned'),'S3: fixture: Create unassigned was confirmed')
 C.setup(G.State().wishlist~=nil and Writes()==0,'S3: fixture: the save is adopted and nothing was assigned')
 local moved=G.Next()
 C.guard(moved and G.StepId()=='target' and G.State().target==nil,'S3: Continue opens the Saved Build step with nothing chosen',G.StepId())
end)

C.scenario('S4 a listed Wishlist that is merely already linked is never skipped',function()
 Boot()
 -- A Create & assign the guide did not await (the editor opened elsewhere).
 C.setup(AtWishlistStep(false),'S4: fixture: the guide is at its Wishlist step and awaits nothing')
 C.setup(Draft('Elsewhere') and Press('Create & assign'),'S4: fixture: an unrelated Create & assign was confirmed')
 C.guard(G.State().wishlist==nil and not G.CanNext(),'S4: the unrelated save is not adopted; Continue waits')
 -- The server lists it; the player picks that row in the guide.
 local rows=H.Clone(H.perks.serverBuildSlots);rows[108]={name='Elsewhere',verified=false,echoes=H.Clone(E2)}
 H.perks.serverBuildSlots=rows;H.Notify();A.Poll();H.Advance(4)
 C.setup(Cand(108)~=nil and G.ChooseWishlist(Cand(108)),'S4: fixture: the listed Elsewhere is chosen in the guide')
 local moved=G.Next()
 print('OBSERVED','S4 step='..G.StepId())
 C.guard(moved and G.StepId()=='target' and G.State().target==nil,'S4: an observed link opens the Saved Build step as before',G.StepId())
end)

C.scenario('S5 a destination changed since the save (stale receipt) is not skipped',function()
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S5: fixture: own Create & assign')
 C.setup(A.ClearLoadoutWishlist(2)==true,'S5: fixture: another route unassigns Saved Build 2')
 local moved=G.Next()
 print('OBSERVED','S5 step='..G.StepId())
 C.guard(moved and G.StepId()=='target' and G.State().target==nil,'S5: Continue opens the Saved Build step and keeps no destination',G.StepId())
 -- Another Wishlist put there since: also stale.
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S5b: fixture: own Create & assign')
 C.setup(A.SetLoadoutWishlistIdentity(2,'W-Free',H.Clone(EF))==true,'S5b: fixture: another route assigns W-Free to Saved Build 2')
 moved=G.Next()
 C.guard(moved and G.StepId()=='target' and G.State().target==nil,'S5b: a replaced link is not skipped either',G.StepId())
end)

C.scenario('S6 a pending role choice or an unreadable read back is not skipped',function()
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S6: fixture: own Create & assign')
 local real=A.GetLoadoutWishlistState
 A.GetLoadoutWishlistState=function(...) local c,_,k=real(...);return c,'evidence-pending',k end
 local moved=G.Next()
 local step,target=G.StepId(),G.State().target
 A.GetLoadoutWishlistState=real
 print('OBSERVED','S6 roles step='..step)
 C.guard(moved and step=='target' and target==nil,'S6: locked-target roles still pending: the steps are walked',step)
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S6b: fixture: own Create & assign')
 real=A.GetLoadoutWishlistState
 A.GetLoadoutWishlistState=function() error('synthetic readback failure') end
 moved=G.Next()
 step,target=G.StepId(),G.State().target
 A.GetLoadoutWishlistState=real
 C.guard(moved and step=='target' and target==nil,'S6b: a failing read back: the steps are walked',step)
end)

C.scenario('S7 a destination the player already chose elsewhere is kept',function()
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S7: fixture: own Create & assign to Saved Build 2')
 C.setup(G.ChooseTarget(1)==true,'S7: fixture: the player chose Saved Build 1 in the guide')
 local moved=G.Next()
 local t=G.State().target
 C.guard(moved and G.StepId()=='target' and t~=nil and t.destination==1,'S7: Continue opens the Saved Build step with the player\'s choice',G.StepId())
end)

C.scenario('S8 a new world session drops the save; nothing is skipped from an earlier session',function()
 Boot()
 C.setup(AtWishlistStep() and Draft('Starter') and Press('Create & assign'),'S8: fixture: own Create & assign')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(.2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(1)
 local can=G.CanNext()
 print('OBSERVED','S8 canNext='..tostring(can)..' wishlist='..tostring(G.State().wishlist~=nil))
 C.guard(not can and G.StepId()=='wishlist','S8: after the session changed Continue waits at the Wishlist step',G.StepId())
end)

C.finish('(guided setup skips the repeated pick and confirm only after its own verified Create & assign; native NOT RUN)')
