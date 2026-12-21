-- Guided setup, Wishlist step: choosing the paste field sets a listed choice
-- aside. The footer then says nothing is selected and Continue is disabled,
-- but the step's result box still said "WHAT HAPPENED / Chosen." One rule now
-- decides what the step shows as chosen for the result box, the progress rail
-- and the checklist as well as the footer. Nothing is assigned by this step.
local V=dofile('tests/prototype/view_regression_support.lua')
local H=dofile('tests/prototype/harness.lua');H.playerLevel=80;wipe(H.db)
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end
H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Six',0,5)
H.AddEcho(201174,'Echo Free',0,5);H.AddEcho(201175,'Echo Fire',0,5)
H.service.GetServerMaxSlots=function() return 6 end
H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=201172,quality=0,stacks=1}}},
 [2]={name='Fire PvE',verified=true,echoes={{spellId=201175,quality=0,stacks=1}}},
 [3]={name='Empty three',verified=true,echoes={}},
 [106]={name='W-Six',verified=false,echoes={{spellId=201173,quality=0,stacks=1}}},
 [107]={name='W-Free',verified=false,echoes={{spellId=201174,quality=0,stacks=1}}}}
H.perks.serverActiveSlot=2
ProjectEbonhold.OrbService={IsStateKnown=function() return true end,GetCharges=function() return 0 end,
 IsOfferPending=function() return false end,RequestCharges=function() end,ConfirmSpend=function() return false end}
H.Boot()
local A=Nexus.GameAdapter;H.Notify();A.Poll();H.Advance(1)
if NexusQuickStart and NexusQuickStart:IsShown() then NexusQuickStart:Hide() end
if NexusGuidedSetup and NexusGuidedSetup:IsShown() then NexusGuidedSetup:Hide() end

local U,G=Nexus.GuidedSetupUI,Nexus.GuidedSetup
local T=Nexus.UserText.Guide
local function Find(exact,text)
 for _,c in ipairs(_G.NexusGuidedSetup.children) do
  if c.kind=='Button' and c:IsShown() then
   local t=V.Plain(c:GetText() or '')
   if (exact and t==text) or (not exact and t:find(text,1,true)) then return c end
  end
 end
end
local function Click(exact,text)local b=Find(exact,text);assert(b,'setup: button '..text);b:Click() end
local function Has(t) return V.Plain(U.VisibleText() or ''):find(t,1,true)~=nil end
local RESULT=T.outcome.observedLabel
local CHOSEN=T.words.chosen..'.'
assert(type(RESULT)=='string' and RESULT~='' and type(T.wishlist.selectedNone)=='string','setup: guide texts')

U.Show()
Click(false,'Set up Nexus')
Click(true,'Continue')
check(G.StepId()=='wishlist','the guide is on the Wishlist step')

-- Control: a listed Wishlist is chosen, and every reader says so.
Click(false,'W-Free')
check(G.State().wishlist and G.State().wishlist.name=='W-Free','control: the core holds the listed choice')
check(Has(RESULT) and Has(CHOSEN),'control: the result box says it is chosen')
check(not Has(T.wishlist.selectedNone),'control: the footer names the choice')
check(Find(true,'Continue'):IsEnabled(),'control: Continue is enabled')

-- The paste field is chosen: the listed choice is set aside on this step.
Click(true,T.wishlist.importTitle)
check(Has(T.wishlist.selectedNone),'set aside: the footer says nothing is selected')
check(not Find(true,'Continue'):IsEnabled(),'set aside: Continue is disabled')
check(not (Has(RESULT) and Has(CHOSEN)),'set aside: the result box does not say it is chosen')
check(G.State().wishlist and G.State().wishlist.name=='W-Free','set aside: the core choice is untouched')

-- Choosing the listed Wishlist again brings every reader back.
Click(false,'W-Free')
check(Has(RESULT) and Has(CHOSEN) and not Has(T.wishlist.selectedNone),'chosen again: result box and footer agree')
check(Find(true,'Continue'):IsEnabled(),'chosen again: Continue is enabled')

print('PASS guided_setup_set_aside_status: '..checks..' checks')
