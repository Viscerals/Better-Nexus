-- An untouched install has a destination: the first-run target. No Saved
-- Build is in use and nothing is assigned, and the adapter says so positively
-- (its first-run prompt with knownUnassigned). The panel's destination facts
-- answered "none" for that state, so the setup checklist counted the
-- destination as not known. They now answer "first-run target" with no
-- Wishlist yet. A populated Saved Build with no Wishlist, which the adapter
-- also marks knownUnassigned, is still that Saved Build, never first-run.
-- Display only: nothing is read from the game for it and nothing is written.
-- Real TOC boot, panel model and setup checklist; synthetic harness.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function Plain(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Boot(slots,active)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusSetupChecklist=nil;NexusQuickStart=nil
 local H=dofile('tests/prototype/harness.lua')
 if slots then H.perks.serverBuildSlots=slots;H.perks.serverActiveSlot=active end
 H.Boot();Nexus.Panel.Show();H.Advance(2)
 return H
end
local function Checklist()
 Nexus.QuickStart.ShowChecklist()
 local out,seen={},{}
 local function walk(f)
  if not f or seen[f] then return end;seen[f]=true
  for _,r in ipairs(f.regions or {}) do if r.kind=='FontString' and r.text and r.text~='' then out[#out+1]=Plain(r.text) end end
  for _,c in ipairs(f.children or {}) do walk(c) end
 end
 walk(NexusSetupChecklist)
 Nexus.QuickStart.HideChecklist()
 return table.concat(out,' || ')
end
-- Untouched install.
local H=Boot()
local actions,sent=#H.actions,#H.sent
local m=Nexus.Panel._lastModel
local a=m.assignment
check(a.state=='unassigned' and a.knownUnassigned==true and (tonumber(m.progress.activeSlot) or 0)==0,
 'fixture: nothing assigned, no Saved Build in use, and the adapter says so positively')
local d=Nexus.Panel.DestinationFacts(m)
check(d.kind=='firstRun' and d.wishlistState=='unassigned' and d.wishlist==nil,'the destination is the first-run target with no Wishlist: '..tostring(d.kind))
local list=Checklist()
print('OBSERVED','untouched checklist: '..list:sub(1,500))
check(list:lower():find('first%-run target')~=nil,'the setup checklist names the first-run target')
check(#H.actions==actions and #H.sent==sent,'reading it sends and does nothing')
-- A populated Saved Build with no Wishlist is still that Saved Build.
H=Boot({[1]={name='Kept',verified=true,echoes={{spellId=200001,quality=1,stacks=1}}}},1)
m=Nexus.Panel._lastModel
d=Nexus.Panel.DestinationFacts(m)
print('OBSERVED','saved build: state='..tostring(m.assignment.state)..' known='..tostring(m.assignment.knownUnassigned)..' kind='..tostring(d.kind))
check(d.kind=='savedBuild' and d.slot==1,'an active Saved Build with no Wishlist stays a Saved Build destination: '..tostring(d.kind))
check(not Checklist():lower():find('first%-run target'),'and the checklist does not call it the first-run target')
-- Loading and restoring are still unknown, never guessed.
for _,state in ipairs({'loading','restoring'}) do
 local facts=Nexus.Panel.DestinationFacts({progress={activeSlot=0},assignment={state=state,knownUnassigned=true,
  note='Choose or create a wishlist to begin your first run.'}})
 check(facts.kind=='unknown','while '..state..' the destination stays unknown: '..tostring(facts.kind))
end
print('PASS panel_first_run_destination checks='..checks)
