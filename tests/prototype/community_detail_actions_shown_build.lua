-- After a refresh that failed, the Community detail panel still shows the
-- build it showed before while the selection has moved on. Its buttons read
-- the selection, so Copy opened, and Edit, Retry Share, Stop Sharing and
-- Share acted on, a build the panel was not showing.
--
-- EXPECT: with the panel showing one build and another selected, Copy hands
--   nothing to the editor, Edit opens no dialog and Stop Sharing asks nothing.
-- GUARD: with the panel showing the selected build, Copy hands that build to
--   the editor, before the fault and again once a refresh has succeeded.
-- The failed refresh is injected (the artificial card-bind fault of
-- community_scroll_same_window G7); no natural trigger is known.
-- Synthetic services only; no game client.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local NAMES={'Alpha','Bravo','Charlie','Delta','Echo','Foxtrot'}
local players={}
for i,name in ipairs(NAMES) do
 players[i]={name=name,class='MAGE',variant=i,dps={dummy=40000+i*100,lk=30000+i*100},title='Build of '..name}
end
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
   local p=f.points[1]
   out[#out+1]={frame=f,id=f.buildId,y=p and -(tonumber(p[5]) or 0) or 0,title=f.title:GetText()}
  end
 end
 table.sort(out,function(a,b) return a.y<b.y end)
 return out
end
local cards=Cards()
assert(#cards>=2,'two cards')
local A,B=cards[1],cards[2]
A.frame:Click()
assert(Settle(),'settled after the first selection')
local p=assert(frame._detailPanel,'detail panel')
local function Selected() return CB.VirtualStats().selectedId end

-- What Copy hands to the Wishlist Editor (nothing is opened or saved).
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

-- GUARD: the panel shows the selected build, and Copy hands over that build.
check(p._nexusShownId==A.id and Selected()==A.id and p.title:GetText()==A.title,'control: the panel shows the selected build')
check(Title(Copy())==A.title,'control: Copy hands the shown, selected build to the editor')

-- The next refresh fails while the cards are bound: the selection moves on,
-- the panel keeps the earlier build.
local identity=Nexus.Identity
local real=identity.DisplaySafeText
identity.DisplaySafeText=function() error('artificial card bind failure',0) end
local clicked=pcall(function() B.frame:Click() end)
identity.DisplaySafeText=real
local moved=Selected()
check(clicked==false and moved~=A.id and p._nexusShownId==A.id and p:IsShown() and p.title:GetText()==A.title,
 'setup: after the failed refresh the panel still shows the earlier build and another build is selected')
check(p.lockBtn:IsShown(),'setup: the Copy button of the shown build is still on screen')

-- EXPECT: the buttons do not act on the build the panel is not showing.
local opened=Copy()
check(opened==false,'failed refresh: Copy hands nothing to the editor: '..tostring(Title(opened)))
check(#said==0,'failed refresh: Copy says nothing about a build the panel does not show: '..tostring(said[1]))
local popups=0
local realPopup=StaticPopup_Show
StaticPopup_Show=function(...) popups=popups+1;return realPopup and realPopup(...) end
local okEdit=pcall(function() p.editBtn:Click() end)
local okDelete=pcall(function() p.deleteBtn:Click() end)
StaticPopup_Show=realPopup
check(okEdit and not (NexusEditPopup and NexusEditPopup:IsShown()),'failed refresh: Edit opens no dialog')
check(okDelete and popups==0,'failed refresh: Stop Sharing asks nothing')
check(Selected()==moved and p._nexusShownId==A.id,'failed refresh: the buttons changed neither the selection nor the panel')

-- GUARD: once a refresh succeeds the panel shows the selection, and Copy acts on it again.
for _=1,4000 do
 if p._nexusShownId==Selected() then break end
 H.Advance(.05,.05)
end
check(p._nexusShownId==moved,'recovered: the panel shows the selected build')
check(Title(Copy())==p.title:GetText() and p.title:GetText()~=A.title,'recovered: Copy hands the shown, selected build to the editor')

print('PASS community_detail_actions_shown_build: '..checks..' checks')
