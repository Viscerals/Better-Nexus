-- After a refresh that failed, the Community detail panel still shows the
-- build it showed before while the selection has moved on. Its buttons read
-- the selection, so Copy opened, and Edit, Retry Share, Stop Sharing / Remove
-- and Share acted on, a build the panel was not showing.
--
-- EXPECT: with the panel showing one build and another selected, Copy hands
--   nothing to the editor and says nothing, Edit opens no dialog and Stop
--   Sharing asks nothing; the same when the refresh fails while the panel is
--   being drawn.
-- GUARD: with the panel showing the selected build, Copy hands that build to
--   the editor, and once a refresh has succeeded Edit opens its dialog for it.
-- The selected build is the player's own, so Edit and Stop Sharing would act
-- on it. Retry Share and Share take the same guard and are not exercised here
-- (they need a share in progress and a Saved Build).
-- The failed refresh is injected (the artificial card-bind fault of
-- community_scroll_same_window G7, and a fault in the panel's own drawing); no
-- natural trigger is known.
-- Synthetic services only; no game client.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local NAMES={'Alpha','Bravo','Charlie','Delta','PrototypeTester','Foxtrot'}
local players={}
for i,name in ipairs(NAMES) do
 players[i]={name=name,class='MAGE',variant=i,dps={dummy=40000+i*100,lk=30000+i*100},title='Build of '..name,
  isLocal=name=='PrototypeTester'}
end
local OWN='Build of PrototypeTester'
local fx=L.New({players=players})
local H=F.Boot(fx:Install(F.Database({version=2})),function(h) h.playerLevel=60 end)
for _=1,400 do H.Advance(.05,.05) end
local CB=Nexus.CommunityBuilds
CB.Show()
local frame=assert(NexusCommunityBuildsFrame,'Community window')
local child=assert(assert(frame._virtualListScrollFrame,'Community list').scrollChild,'Community list child')
local function Click(b) if b.kind=='CheckButton' then b:SetChecked(not b:GetChecked()) end b:Click() end
local function Settle()
 for _=1,4000 do
  local d=CB.DiagnosticSnapshot()
  if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then return d end
  H.Advance(.05,.05)
 end
end
if frame._classDropBtn:GetText()~='All Classes' then Click(frame._classDropBtn) end
if frame._scopeBtn:IsEnabled() then Click(frame._scopeBtn) end
assert(Settle(),'settled')
local function Cards()
 local out={}
 for _,f in ipairs(H.frames) do
  if f.buildId~=nil and f.selectedHighlight and f:IsShown() and f:GetParent()==child then
   out[#out+1]={frame=f,id=f.buildId,title=f.title:GetText()}
  end
 end
 return out
end
-- The card that shows a build now (the list reuses its card frames).
local function Card(id)
 for _,card in ipairs(Cards()) do
  if card.id==id then return card end
 end
end
-- A: another player's build. B: the player's own.
local A,B
for _,card in ipairs(Cards()) do
 if card.title==OWN then B=card elseif not A then A=card end
end
assert(A and B,'two cards, one of them the player\'s own build')
A.frame:Click()
assert(Settle(),'settled after the first selection')
local p=assert(frame._detailPanel,'detail panel')
local function Selected() return CB.VirtualStats().selectedId end

-- What Copy hands to the Wishlist Editor (nothing is opened or saved), and
-- what it prints.
local editor=Nexus.WishlistEditor
local realOpen=editor.OpenForCandidate
local said={}
local function Copy()
 local opened=false
 editor.OpenForCandidate=function(candidate) opened=candidate;return false end
 local realPrint=print
 said={}
 print=function(...) said[#said+1]=tostring((...)) end
 local ok,err=pcall(function() p.lockBtn:Click() end)
 print=realPrint
 editor.OpenForCandidate=realOpen
 assert(ok,tostring(err))
 return opened
end
local function Title(candidate)
 if type(candidate)~='table' then return nil end
 return candidate.title
end
local function EditOpen() return NexusEditPopup~=nil and NexusEditPopup:IsShown() end
-- Edit and Stop Sharing, clicked once each: was a dialog opened, was a question asked.
local function EditAndStopSharing()
 local popups=0
 local realPopup=StaticPopup_Show
 StaticPopup_Show=function() popups=popups+1 end
 local okEdit,errEdit=pcall(function() p.editBtn:Click() end)
 local edited=EditOpen()
 if edited then p.editBtn:Click() end
 local okDelete,errDelete=pcall(function() p.deleteBtn:Click() end)
 StaticPopup_Show=realPopup
 assert(okEdit,tostring(errEdit));assert(okDelete,tostring(errDelete))
 return edited,popups
end

-- GUARD: the panel shows the selected build, and Copy hands over that build.
check(p._nexusShownId==A.id and Selected()==A.id and p.title:GetText()==A.title,'control: the panel shows the selected build')
check(Title(Copy())==A.title,'control: Copy hands the shown, selected build to the editor')

-- 1. The next refresh fails while the cards are bound: the selection moves to
-- the player's own build, the panel keeps the earlier one.
local identity=Nexus.Identity
local real=identity.DisplaySafeText
identity.DisplaySafeText=function() error('artificial card bind failure',0) end
local own=assert(Card(B.id),'the card of the player\'s own build')
local clicked=pcall(function() own.frame:Click() end)
identity.DisplaySafeText=real
check(clicked==false and Selected()==B.id and p._nexusShownId==A.id and p:IsShown() and p.title:GetText()==A.title,
 'setup: after the failed refresh the panel still shows the earlier build and the player\'s own build is selected')
check(p.lockBtn:IsShown(),'setup: the Copy button of the shown build is still on screen')

-- EXPECT: the buttons do not act on the build the panel is not showing.
local opened=Copy()
check(opened==false,'failed refresh: Copy hands nothing to the editor: '..tostring(Title(opened)))
check(#said==0,'failed refresh: Copy says nothing about a build the panel does not show: '..tostring(said[1]))
local edited,popups=EditAndStopSharing()
check(edited==false,'failed refresh: Edit opens no dialog for the selected build the panel does not show')
check(popups==0,'failed refresh: Stop Sharing asks nothing about the selected build the panel does not show')
check(Selected()==B.id and p._nexusShownId==A.id,'failed refresh: the buttons changed neither the selection nor the panel')

-- GUARD: once a refresh succeeds the panel shows the selection, and the buttons act on it again.
for _=1,4000 do
 if p._nexusShownId==Selected() then break end
 H.Advance(.05,.05)
end
check(p._nexusShownId==B.id and p.title:GetText()==OWN,'recovered: the panel shows the selected build')
edited,popups=EditAndStopSharing()
check(edited==true and popups==1,'recovered: Edit opens its dialog and Stop Sharing asks, for the shown, selected build: '
 ..tostring(edited)..' '..tostring(popups))

-- 2. The refresh fails while the panel itself is being drawn for the new
-- selection: the panel is not yet showing that build.
local realColor=p.title.SetTextColor
p.title.SetTextColor=function() error('artificial detail render failure',0) end
local other=assert(Card(A.id),'the card of the first build')
clicked=pcall(function() other.frame:Click() end)
p.title.SetTextColor=realColor
check(clicked==false and Selected()==A.id and p.title:GetText()==OWN,
 'setup: the panel\'s own drawing failed; it still reads the earlier build and another is selected')
check(p._nexusShownId~=A.id,'failed drawing: the panel does not count as showing the build it failed to draw')
opened=Copy()
check(opened==false and #said==0,'failed drawing: Copy hands nothing to the editor: '..tostring(Title(opened)))
for _=1,4000 do
 if p._nexusShownId==Selected() then break end
 H.Advance(.05,.05)
end
check(p._nexusShownId==A.id and Title(Copy())==A.title,'recovered: Copy hands the shown, selected build to the editor')

print('PASS community_detail_actions_shown_build: '..checks..' checks')
