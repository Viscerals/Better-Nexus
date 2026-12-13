-- Player report (private 9907 playtest): Copy into Editor in the Build Library
-- did nothing visible; the reason ("An unsaved Plan draft is open in another
-- workspace") was only a chat line, so the button looked dead.
-- EXPECT: while an unsaved Plan draft is set aside, the detail panel of a
--   build that can be copied says so beside the button, before and after a
--   click, and the refused click leaves the Library open.
--   With nothing unsaved set aside, Copy opens the draft in Plan (the stale
--   lock of plan_draft_lock_clean.lua, here through the real button).
-- GUARD: then the panel says nothing about a draft.
-- Real TOC boot with the synthetic leaderboard fixture; no game client, and
-- no native layout or click is claimed.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('plan_draft_block_library')
local BLOCKED='An unsaved Plan draft is open in another workspace'

local players={}
for i,name in ipairs({'Alpha','Bravo','PrototypeTester'}) do
 players[i]={name=name,class='MAGE',variant=i,dps={dummy=40000+i*100,lk=30000+i*100},title='Build of '..name,
  isLocal=name=='PrototypeTester'}
end
local fx=L.New({players=players})
local H=F.Boot(fx:Install(F.Database({version=2})),function(h) h.playerLevel=60 end)
for _=1,400 do H.Advance(.05,.05) end
local CB,W,WS=Nexus.CommunityBuilds,Nexus.WishlistEditor,Nexus.FullUIWorkspaces
local function Settle()
 for _=1,4000 do
  local d=CB.DiagnosticSnapshot()
  if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then return d end
  H.Advance(.05,.05)
 end
end
local function Click(b) if b.kind=='CheckButton' then b:SetChecked(not b:GetChecked()) end b:Click() end
-- Leave Plan for the Library and show another player's build.
local function ShowOthersBuild(tag)
 C.setup(WS.ShowExplore()==true,tag..': fixture: Explore replaced Plan')
 local frame=assert(NexusCommunityBuildsFrame,'Community window')
 if NexusEditorFrame:IsShown() then NexusEditorFrame:Hide() end
 if frame._classDropBtn:GetText()~='All Classes' then Click(frame._classDropBtn) end
 if frame._scopeBtn:IsEnabled() then Click(frame._scopeBtn) end
 assert(Settle(),'settled')
 local child=frame._virtualListScrollFrame.scrollChild
 for _,f in ipairs(H.frames) do
  if f.buildId~=nil and f.selectedHighlight and f:IsShown() and f:GetParent()==child
   and f.title:GetText()~='Build of PrototypeTester' then
   f:Click();assert(Settle(),'settled after the selection')
   return frame,assert(frame._detailPanel,'detail panel')
  end
 end
 error('no card of another player')
end
local function Note(p) return p.editState:IsShown() and V.Plain(p.editState:GetText() or '') or '' end

C.scenario('B1 a genuine block stands beside Copy into Editor',function()
 SlashCmdList.NEXUS('editor')
 W.NewWishlist()
 NexusWishlistNameInput:SetText('Only a name')
 local frame,p=ShowOthersBuild('B1')
 C.setup(p.lockBtn:IsShown() and V.Plain(p.lockBtn:GetText())=='Copy into Editor','B1: fixture: Copy into Editor is offered')
 C.expect(Note(p):find(BLOCKED,1,true)~=nil,'B1: the detail panel says why Copy is refused',Note(p))
 local realPrint=print
 print=function() end
 local ok,err=pcall(function() p.lockBtn:Click() end)
 print=realPrint
 assert(ok,err)
 C.guard(frame:IsShown() and not NexusEditorFrame:IsShown() and NexusWishlistNameInput:GetText()=='Only a name',
  'B1: the refused Copy leaves the Library open and the draft as it was')
 C.expect(Note(p):find(BLOCKED,1,true)~=nil,'B1: and the reason still stands beside the button',Note(p))
end)

C.scenario('B2 with nothing unsaved Copy opens the draft and no block is named',function()
 C.setup(WS.ShowPlan()==true and NexusEditorFrame:IsShown(),'B2: fixture: back in Plan')
 NexusWishlistNameInput:SetText('')
 local frame,p=ShowOthersBuild('B2')
 C.guard(not Note(p):find(BLOCKED,1,true),'B2: the detail panel names no block',Note(p))
 p.lockBtn:Click()
 C.expect(NexusEditorFrame:IsShown() and W.DebugDraftState().pending>0,
  'B2: Copy into Editor opens the copied draft in Plan')
end)

C.finish()
