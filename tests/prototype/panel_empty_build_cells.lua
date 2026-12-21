-- A low-level character whose active Saved Build is empty and has nothing
-- assigned: what the panel and the Orb window say.
-- Native finding (first-time-player walkthrough, stock English UI,
-- test.9901-7f69f943, level 2, empty "Loadout 1", Auto OFF): the panel said
-- "Build: The selected Saved Build" and "Wishlist: Refused", though nothing
-- had been asked for and the Saved Build has a number and a name; the Orb
-- window said "Loadout 1 is empty. A Wishlist can be assigned once it holds
-- Echoes." three times (under the Wishlist row, on the Start line and in the
-- status box).
-- EXPECT (each fails on the parent):
--  P1 the Build cell names the empty Saved Build by number and name;
--  P2 the Wishlist cell says none is assigned, not that one was refused;
--  O1 the Orb window says the empty-Saved-Build reason once, beside Start.
-- GUARD (hold on the parent):
--  P3 the panel still says the Saved Build is empty and when a Wishlist can
--     be assigned, and still marks the header [Empty];
--  P4 the wording function's contract (UserText.DestinationFields): a
--     Wishlist named beside an empty Saved Build keeps its refusal, with
--     its reason on the long form, and so does an editor's captured one.
--     The main panel passes no name for an empty Saved Build, so in the
--     product these words are reached through the Wishlist Editor;
--  P5 a stated unavailable or restoring assignment beside an empty Saved
--     Build is not said as "None assigned";
--  O2 Start stays disabled and Stop, Help, Reference and Close stay;
--  O3 a different reason is not dropped: with Nexus paused the Start line
--     gives the pause and the line under the Wishlist row keeps the empty
--     Saved Build.
-- Synthetic offline evidence only; no client was read.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local NOTE='Loadout 1 is empty. A Wishlist can be assigned once it holds Echoes.'
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusOrbPanel=nil
local H=dofile('tests/prototype/harness.lua')
H.playerLevel=2
H.perks.serverBuildSlots={[1]={name='Loadout 1',verified=true,echoes={}}}
H.perks.serverActiveSlot=1
ProjectEbonhold.OrbService={IsStateKnown=function() return true end,GetCharges=function() return 0 end,
 IsOfferPending=function() return false end,RequestCharges=function() end,ConfirmSpend=function() return false end}
H.Boot()
Nexus.Panel.Show();H.Advance(2)
local function visible(r) local v=r.shown;local p=r.parent;while v and p do v=p.shown;p=p.parent end;return v end
local function plain(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Texts(frame)
 local out,seen={},{}
 local function walk(f)
  if not f or seen[f] then return end;seen[f]=true
  for _,r in ipairs(f.regions or {}) do
   if r.kind=='FontString' and r.text and r.text~='' and visible(r) then out[#out+1]=plain(r.text) end
  end
  for _,c in ipairs(f.children or {}) do walk(c) end
 end
 walk(frame)
 return out
end
local function count(list,needle)
 local n=0
 for _,text in ipairs(list) do
  local from=1
  while true do
   local a,b=text:find(needle,from,true)
   if not a then break end
   n=n+1;from=b+1
  end
 end
 return n
end
local function has(list,exact) for _,text in ipairs(list) do if text==exact then return true end end return false end

-- The panel.
local panel=Texts(NexusPanel)
local all=table.concat(panel,' || ')
print('OBSERVED','panel='..all)
check(has(panel,'#1 Loadout 1'),'P1: the Build cell names the empty Saved Build by number and name: '..all)
check(count(panel,'The selected Saved Build')==0 and not has(panel,'Selected'),'P1: no "The selected Saved Build" stand-in: '..all)
check(has(panel,'None') and count(panel,'Refused')==0,'P2: the Wishlist cell says none is assigned, not refused: '..all)
check(count(panel,NOTE)==1 and count(panel,'[Empty]')==1,'P3: the panel still says the Saved Build is empty, once, and marks the header: '..all)

-- The words themselves: the refusal is kept where a Wishlist is named.
local function F(d)
 local fields=Nexus.UserText.DestinationFields(d)
 for _,field in ipairs(fields.fields or fields) do
  if field.key=='wishlist' then return {wishlist=field.value,wishlistCompact=field.compact,wishlistMinimum=field.minimum} end
 end
 error('no wishlist field')
end
local none=F({kind='savedBuild',empty=true,slot=1,name='Loadout 1'})
local named=F({kind='savedBuild',empty=true,slot=1,name='Loadout 1',wishlist='Plan A'})
local captured=F({kind='savedBuild',empty=true,slot=1,name='Loadout 1',captured=true})
print('OBSERVED','none='..tostring(none.wishlist)..' | '..tostring(none.wishlistCompact)..' | '..tostring(none.wishlistMinimum))
print('OBSERVED','named='..tostring(named.wishlist)..' | '..tostring(named.wishlistCompact)..' | '..tostring(named.wishlistMinimum))
check(none.wishlist=='None assigned' and none.wishlistCompact=='None' and none.wishlistMinimum=='-',
 'P2: nothing named beside an empty Saved Build: none assigned at every length')
check(named.wishlistCompact=='Refused: Plan A' and named.wishlistMinimum=='!'
 and named.wishlist=='Plan A - no valid assignment (the Saved Build holds no Echoes)',
 'P4: a named Wishlist beside an empty Saved Build keeps its refusal and its reason: '..tostring(named.wishlist))
check(captured.wishlistCompact=='Refused' and captured.wishlistMinimum=='!'
 and captured.wishlist=='No valid assignment (the Saved Build holds no Echoes)',
 'P4: an editor\'s captured empty Saved Build keeps its refusal: '..tostring(captured.wishlist))

for _,state in ipairs({'unavailable','restoring','assigned'}) do
 local stated=F({kind='savedBuild',empty=true,slot=1,name='Loadout 1',wishlistState=state})
 check(stated.wishlistCompact=='Refused' and stated.wishlistMinimum=='!',
  'P5: a stated '..state..' beside an empty Saved Build is not said as none assigned: '..tostring(stated.wishlistCompact))
end
check(F({kind='savedBuild',empty=true,slot=1,name='Loadout 1',wishlistState='unassigned'}).wishlistCompact=='None',
 'P2: a stated unassigned beside an empty Saved Build is none assigned')

-- The Orb window.
SlashCmdList.NEXUS('orbs');H.Advance(.5);Nexus.OrbPanel.Refresh()
local f=NexusOrbPanel
local orb=Texts(f)
print('OBSERVED','orb='..table.concat(orb,' || '))
check(count(orb,NOTE)==1,'O1: the empty-Saved-Build reason is said once ('..count(orb,NOTE)..')')
check(plain(f.startWhy:GetText())=='Start: '..NOTE,'O1: it is said beside Start: '..tostring(f.startWhy:GetText()))
check(plain(f.status:GetText())=='Not started','O1: the status box keeps its headline: '..tostring(f.status:GetText()))
check(plain(f.plan:GetText())=='Assigned Wishlist: none','O1: the Wishlist row is unchanged: '..tostring(f.plan:GetText()))
check(f.start:IsShown() and not f.start:IsEnabled() and f.stop:IsShown() and f.help:IsShown()
 and f.reference:IsShown(),'O2: Start is shown disabled; Stop, Help and Reference stay')
-- (That the rows close up over a dropped copy is held by
-- visual_workspaces_163009 W5c, "with a refused Start".)

-- A different reason is kept beside the empty-Saved-Build note.
SlashCmdList.NEXUS('pause');H.Advance(.5);Nexus.OrbPanel.Refresh()
orb=Texts(f)
print('OBSERVED','paused orb='..table.concat(orb,' || '))
check(plain(f.startWhy:GetText())=='Start: Nexus is paused for this session. Resume Nexus first.',
 'O3: paused: the Start line gives the pause: '..tostring(f.startWhy:GetText()))
check(plain(f.targets:GetText())==NOTE and count(orb,NOTE)>=1,
 'O3: paused: the line under the Wishlist row keeps the empty Saved Build: '..tostring(f.targets:GetText()))
check(count(orb,'Nexus is paused for this session. Resume Nexus first.')==1,'O3: paused: the pause is said once')
SlashCmdList.NEXUS('resume')
print('PASS panel_empty_build_cells checks='..checks)
