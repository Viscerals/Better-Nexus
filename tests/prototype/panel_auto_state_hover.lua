-- Player report (private 9907 playtest): with no Wishlist assigned the main
-- panel shows the words "Auto OFF" where the Auto button would be. They had no
-- hover, so nothing said why Auto could not be used.
-- EXPECT: those words have a hover that says the state and why no control is
--   offered: no Wishlist is assigned, and over an empty Saved Build what
--   assigning waits for.
-- GUARD: the hover changes nothing (Auto stays as it was, no host action),
--   and with an assigned Wishlist the Auto button stands there instead.
-- The A + B prototype, in the same three states. EXPECT (fails at 3382a5a5,
--   which had no such button): the setup view offers Set up Nexus, the one
--   primary action there unless the selected Saved Build is empty (then My
--   Builds is, as before); its click opens the guided setup on the setup
--   route and does nothing else. GUARD: with an assigned Wishlist it is not
--   shown.
-- Synthetic service mirrors only; no game client, native layout or hover.
local checks=0
local function check(ok,msg) checks=checks+1;assert(ok,msg) end
local H
local ECHO={spellId=201172,quality=0,stacks=1,locked=false}
local function boot(slots,active)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil;NexusPanel=nil
 H=dofile('tests/prototype/harness.lua')
 H.playerLevel=2
 wipe(H.db)
 H.AddEcho(201172,'Arcane Bombardment',0,5)
 H.perks.serverActiveSlot=active
 H.perks.serverBuildSlots=slots
 H.Boot()
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(2)
 Nexus.Panel.Refresh();Nexus.Panel.Show()
end
-- The shown primary buttons of the panel, by their words.
local function primaries()
 local out={}
 for _,c in ipairs(NexusPanel.children or {}) do
  if c.kind=='Button' and c:IsShown() and c._nexusPrimary==true then out[#out+1]=tostring(c:GetText()) end
 end
 table.sort(out)
 return table.concat(out,' | ')
end
local function hover()
 local hit=NexusPanel._contextAutoStateHit
 if not (hit and hit:IsShown()) then return nil end
 local lines,real={},GameTooltip.AddLine
 GameTooltip.AddLine=function(_,text) lines[#lines+1]=tostring(text) end
 hit:GetScript('OnEnter')(hit)
 GameTooltip.AddLine=real
 return table.concat(lines,' / ')
end

-- 1. The playtest's state: Saved Build 1 selected and empty, nothing assigned.
boot({[1]={name='',verified=true,echoes={}}},1)
do
 local a=Nexus.GameAdapter.AssignedWishlist()
 check(a.state=='unassigned' and a.emptySlot==true,'fixture: an empty selected Saved Build: '..tostring(a.state))
 check(NexusPanel._contextAutoState:IsShown()
  and (NexusPanel._contextAutoState:GetText():gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''))=='Auto OFF'
  and not NexusPanel._autoBtn:IsShown(),'fixture: the words stand in for the hidden Auto button')
 local before=#H.actions
 local tip=hover()
 check(tip~=nil,'the Auto words have a hover')
 check(tip:find('Auto is OFF: Nexus only recommends; you choose.',1,true),'it says the state: '..tip)
 check(tip:find('No Wishlist assigned - recommendations only',1,true),'it says why no Auto control is offered: '..tip)
 check(tip:find('Loadout 1 is empty. A Wishlist can be assigned once it holds Echoes.',1,true),
  'and what assigning waits for over the empty Saved Build: '..tip)
 check(tip:find('Options > Auto explained',1,true),'and where Auto is explained: '..tip)
 check(Nexus.Panel._lastModel.auto==false and #H.actions==before,'the hover changed nothing')
 local guide=NexusPanel._setupGuideBtn
 check(guide and guide:IsShown() and guide:GetText()=='Set up Nexus' and primaries()=='My Builds',
  'over an empty Saved Build Set up Nexus is offered and My Builds stays the one primary action: '..primaries())
end

-- 2. No Saved Build in use and nothing assigned (the first-run target).
boot({},0)
do
 local tip=hover()
 check(tip and tip:find('No Wishlist assigned - recommendations only',1,true)
  and tip:find('Assign a Wishlist to use its targets',1,true),'first run: the hover names the next step: '..tostring(tip))
 check(not tip:find('is empty',1,true),'first run: no empty Saved Build is claimed: '..tip)
 local guide=NexusPanel._setupGuideBtn
 check(guide and guide:IsShown() and guide:GetText()=='Set up Nexus' and primaries()=='Set up Nexus',
  'first run: Set up Nexus is the one primary action: '..primaries())
 local before,sent=#H.actions,#H.sent
 guide:Click()
 local G=Nexus.GuidedSetup
 check(NexusGuidedSetup and NexusGuidedSetup:IsShown() and G.StepId()=='welcome' and G.State().path=='new',
  'first run: its click opens the guided setup at Welcome with the setup route chosen: '..tostring(G.StepId())..' / '..tostring(G.State().path))
 check(#H.actions==before and #H.sent==sent and Nexus.Panel._lastModel.auto==false and not Nexus.RecomputeStats().autoEnabled,
  'first run: opening it acted on nothing, sent nothing and left Auto OFF')
 NexusGuidedSetup:Hide()
end

-- 3. An assigned Wishlist on a populated Saved Build: the Auto button itself.
boot({[1]={name='One',verified=true,echoes={ECHO}},[101]={name='Plan',verified=false,echoes={ECHO,
 {spellId=201172,quality=0,stacks=1,locked=false}}}},1)
do
 local A=Nexus.GameAdapter
 local plan
 for _,w in ipairs(A.GetWishlistCandidates() or {}) do if w.name=='Plan' then plan=w end end
 check(plan and A.SetLoadoutWishlist(1,plan.slot,plan)==true,'fixture: Plan is assigned to Saved Build 1')
 H.Advance(2);Nexus.Panel.Refresh();Nexus.Panel.Show()
 check(Nexus.GameAdapter.AssignedWishlist().state=='ready','fixture: the assignment is ready')
 -- The A + B prototype: the words keep their row beside the control, which
 -- names its click; their hover says the state and gives no no-Wishlist reason.
 local tip=hover()
 check(NexusPanel._autoBtn:IsShown() and NexusPanel._autoBtn:GetText()=='Start' and NexusPanel._contextAutoState:IsShown()
  and tip and tip:find('Auto is OFF: Nexus only recommends; you choose.',1,true) and tip:find('Options > Auto explained',1,true)
  and not tip:find('No Wishlist assigned',1,true),
  'with an assigned Wishlist the Start control stands beside the state words, whose hover says the state only: '..tostring(tip))
 check(not NexusPanel._setupGuideBtn:IsShown(),'with an assigned Wishlist the setup view and its Set up Nexus are not shown')
end
print('PASS panel_auto_state_hover checks='..checks)
