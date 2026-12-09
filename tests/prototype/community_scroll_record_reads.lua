-- Nexus: tests/prototype/community_scroll_record_reads.lua
-- Community Builds: an ordinary scroll copied every bound row's complete
-- record (independent performance review of 9131, 2026-12-02: 20 alternating
-- real wheel notches over a 20-result page read 100 full records through
-- BuildCatalog.Get, 7,900 Echo entries and 8,750 tables, though a card draws
-- at most 12 icons).
--
-- TRACE at d6792bde. renderBuildWindow (ui/CommunityRenderer.lua) released
-- and rebound the window on each change and called LoadBuild for every row
-- (Controller.Build -> BuildCatalog.Get, a deep copy of the record).
--
-- SETUP: real TOC boot (format5_support) with 24 synthetic players
-- (leaderboard_fixture_support, the review's workload); the Community window
-- opened through its own entry, all classes and scopes, settled; its real
-- wheel script; BuildCatalog.Get counted.
-- EXPECT (fails at d6792bde): 20 alternating real notches read at most the
-- rows first shown in this publication (not every row of every window).
-- GUARD: at every notch each bound card shows a title, as many icons as its
-- record allows (at most 12 and the layout's capacity) and the "+N" count of
-- the rest; a change of the build library revision reads the rows again; a
-- click still selects the clicked card's build and the highlight follows;
-- the number of bound cards is unchanged. Not covered here: which Echoes the
-- icons show (the harness gives every spell the same texture) and Saved
-- Build mirrors or invalid rows (this fixture has none; the renderer reads
-- them live, by its code, as before).
-- Offline: synthetic widget and read counts, not native frame time.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local players={}
local alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZ'
for i=1,24 do players[i]={name='Test'..alphabet:sub(i,i),class='MAGE',variant=i,dps={dummy=40000+i*100,lk=30000+i*100}} end
local fx=L.New({players=players})
local H=F.Boot(fx:Install(F.Database({version=2})),function(h) h.playerLevel=60 end)
for _=1,600 do H.Advance(.05,.05) end

local Catalog=Nexus.BuildCatalog
local gets,counting=0,false
local get=Catalog.Get
Catalog.Get=function(...) if counting then gets=gets+1 end;return get(...) end

local CB=Nexus.CommunityBuilds
CB.Show()
local frame=assert(NexusCommunityBuildsFrame,'SETUP: the Community window')
local scroll=assert(frame._virtualListScrollFrame,'SETUP: the Community list')
local child=assert(scroll.scrollChild,'SETUP: the list child')
local function Settle()
 for _=1,5000 do
  local d=CB.DiagnosticSnapshot()
  if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then return true end
  H.Advance(.05,.05)
 end
 return false
end
if frame._classDropBtn:GetText()~='All Classes' then frame._classDropBtn:Click() end
if frame._scopeBtn:IsEnabled() then frame._scopeBtn:Click() end
check(Settle(),'SETUP: the Community projection settles')
check((tonumber(CB.VirtualStats().results) or 0)>=20,'SETUP: a 20-result page',CB.VirtualStats().results)
CB.Hide();CB.Show();Settle();CB.ScrollTo(0)

local function Plain(t) return (tostring(t or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Bound()
 local out={}
 for _,f in ipairs(H.frames) do
  if f.buildId~=nil and f.selectedHighlight and f:IsShown() and f:GetParent()==child then out[#out+1]=f end
 end
 return out
end
-- Each bound card against its live record (a fresh read, not counted).
local function CardsMatch(tag)
 local cards=Bound()
 if not check(#cards>0,tag..': cards are bound') then return 0 end
 for _,card in ipairs(cards) do
  local record=get(card.buildId)
  if type(record)=='table' then
   local echoes=record.echoes or {}
   local icons=0
   for _,ic in ipairs(card.icons) do if ic:IsShown() then icons=icons+1 end end
   local expect=math.min(#echoes,12,#card.icons)
   local extra=#echoes-icons
   local more=Plain(card.moreText:GetText())
   if not check(icons==expect,tag..': card '..tostring(card.buildId)..' shows its icons',icons..' / '..expect) then break end
   if not check(more==(extra>0 and ('+'..extra) or ''),tag..': card '..tostring(card.buildId)..' shows "+N" for the rest',more..' / '..extra) then break end
   if not check(Plain(card.title:GetText())~='',tag..': card '..tostring(card.buildId)..' has a title') then break end
  end
 end
 return #cards
end

local wheel=assert(scroll:GetScript('OnMouseWheel'))
local cardsAtTop=CardsMatch('top')
gets,counting=0,true
local positions=0
for _=1,10 do
 wheel(scroll,-1);positions=positions+1;CardsMatch('notch down '..positions)
 wheel(scroll,1);positions=positions+1;CardsMatch('notch up '..positions)
end
counting=false
print('OBSERVED','20 alternating real notches: BuildCatalog.Get calls',gets)
check(gets<=4,'20 alternating real notches read only rows first shown in this publication',gets)
check(#Bound()==cardsAtTop,'the number of bound cards is unchanged',#Bound()..' / '..cardsAtTop)

-- A build library revision drops the cached rows: the next bind reads again.
do
 local revisions=Nexus.Revisions
 local advanced=revisions and type(revisions.Advance)=='function'
 check(advanced,'SETUP: the revision owner can advance BUILD_LIBRARY_CHANGED')
 if advanced then
  revisions.Advance('BUILD_LIBRARY_CHANGED')
  gets,counting=0,true
  wheel(scroll,-1)
  counting=false
  check(gets>=#Bound()-2,'after a revision change the bound rows are read again',gets..' for '..#Bound()..' cards')
  CardsMatch('after a revision change')
  wheel(scroll,1)
 end
end

-- A click still selects the clicked card's build; the highlight follows.
do
 local cards=Bound()
 local target=cards[3] or cards[1]
 if check(target~=nil,'SETUP: a card to click') then
  -- (Card frames are pooled: keep the clicked build's ID, not the frame.)
  local id=target.buildId
  target:Click()
  Settle()
  check(CB.VirtualStats().selectedId==id,'a click selects the clicked card\'s build',tostring(CB.VirtualStats().selectedId)..' / '..tostring(id))
  local selected=nil
  for _,card in ipairs(Bound()) do if card.selectedHighlight:IsShown() then selected=card.buildId end end
  check(selected==id,'the clicked card is highlighted',tostring(selected)..' / '..tostring(id))
  wheel(scroll,-1);wheel(scroll,1)
  selected=nil
  for _,card in ipairs(Bound()) do if card.selectedHighlight:IsShown() then selected=card.buildId end end
  check(selected==id,'the highlight follows the selection across notches',tostring(selected)..' / '..tostring(id))
 end
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('community_scroll_record_reads: '..#failures..' failure(s)')
end
print('community_scroll_record_reads: ok')
