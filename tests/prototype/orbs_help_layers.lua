-- Real Orb Reference entry path (the manual's Orbs page over the Orb window),
-- including simultaneous Advanced controls. Native QA test.163008: the Orb
-- window's Help is the guided setup coach and the manual moved to its
-- Reference button, which keeps this layering contract; Help is checked last.
-- This checks the observed native ordering mechanism, not native pixel output.
local H=dofile('tests/prototype/orbs_support.lua');local M,O=H.M,H.O
local V=dofile('tests/prototype/view_regression_support.lua')
local function button(parent,label)
 for _,f in ipairs(H.frames)do if f.kind=='Button'and f:GetParent()==parent and f:GetText()==label then return f end end
 error('missing button: '..label)
end
local function descendant(f,parent)
 while f do if f==parent then return true end;f=f:GetParent()end
 return false
end
local function foreground(orb,help)
 assert(orb:IsShown()and help:IsShown(),'both windows must retain their intended visible state')
 assert(help:GetFrameStrata()==orb:GetFrameStrata(),'test models the actual concurrent dialog strata')
 local highest=orb:GetFrameLevel()
 for _,f in ipairs(H.frames)do
  if f:IsVisible()and descendant(f,orb)then highest=math.max(highest,f:GetFrameLevel())end
 end
 assert(help:GetFrameLevel()>highest,'Help backdrop must be above every visible Orb frame/control; Help='..help:GetFrameLevel()..' Orb max='..highest)
 assert(NexusHelpScroll:GetFrameLevel()>help:GetFrameLevel()and help.content:GetFrameLevel()>=NexusHelpScroll:GetFrameLevel(),'Help content stays above its own opaque backdrop')
 assert(help.content:GetFrameLevel()<128 and help:GetFrameLevel()<100,'keep the corrected band below the earlier high-level Help failure')
 -- The topic's short article and its Show details button are visible; the
 -- page's complete text is visible in the same layers once details are shown.
 assert(not help.detailsOpen and help.body:IsVisible()and #V.HelpShort(help)>100,'the short article remains visible')
 assert(help.details:IsVisible()and help.details:GetFrameLevel()>help:GetFrameLevel(),'Show details stays above the backdrop')
 assert(#V.HelpDocument(V.HelpExpand(help))>300 and help.parts[help.document.shortCount+1]:IsVisible()and help.details:IsVisible(),'complete body remains visible under Show details')
 help.details:Click();assert(not help.detailsOpen,'Hide details closes the complete text again')
 for _,f in ipairs(H.frames)do
  if f.kind=='Button'and f:GetParent()==help then assert(f:IsVisible()and f:GetFrameLevel()>help:GetFrameLevel(),'Help navigation stays above its backdrop')end
 end
end
local function snapshot()
 local s=M.Status()
 return {running=s.running,pending=s.pending~=nil,spent=s.spent,reserved=s.reserved,limit=s.limit,actions=#H.actions,sent=#H.sent}
end
local function unchanged(before,reason)
 local after=snapshot()
 for k,v in pairs(before)do assert(after[k]==v,reason..' changed '..k)end
end
local function open(orb)
 local before=snapshot();button(orb,'Reference'):Click();local help=assert(NexusHelpWindow)
 assert(Nexus.Help.Pages[5].id=='orbs' and not help.tabs[5]:IsEnabled() and help.title:GetText():find('Orbs / Lost Memories',1,true),
  'actual Orb Reference button opens the Orb topic')
 foreground(orb,help);unchanged(before,'Reference opening');return help
end
H.OrbPlan({{spellId=410002,quality=2,stacks=3}});O.charges=0
local orb=Nexus.OrbPanel.Show();assert(not orb.advanced:IsShown() and not orb.advancedToggle:IsShown(),'Start/Stop rework: no Advanced')
local help=open(orb);local before=snapshot()
help.tabs[6]:Click();help.tabs[1]:Click();help.tabs[5]:Click()
foreground(orb,help);unchanged(before,'Help navigation')
button(help,'Close'):Click();assert(not help:IsShown()and orb:IsShown(),'Help Close leaves the Orb panel available')
-- Reopen in both orders; creation order must not decide the window layers.
Nexus.OrbPanel.Hide();Nexus.Help.Show('orbs');Nexus.OrbPanel.Show();foreground(orb,help)
button(help,'Close'):Click();Nexus.Help.Show('orbs');foreground(orb,help);button(help,'Close'):Click()
O.charges=10;assert(M.Start(2));assert(H.Count('orb-spend')==1)
help=open(orb);before=snapshot();button(orb,'Close'):Click()
assert(not orb:IsShown()and help:IsShown()and M.Status().running,'Orb Close still hides an approved run without stopping it')
unchanged(before,'Orb Close under Help');button(help,'Close'):Click();unchanged(before,'Help Close during run')
Nexus.OrbPanel.Show();M.Pause();H.Offer();assert(H.Count('take')==0,'paused ready offer remains unselected')
Nexus.OrbPanel.Refresh();help=open(orb);before=snapshot();H.Advance(.6)
foreground(orb,help);unchanged(before,'Help and Orb timer reads with a paused ready offer')
button(help,'Close'):Click();button(orb.advanced,'Recheck'):Click();unchanged(before,'actual Recheck after Help')
M.Stop();assert(M.Status().pending and H.Count('orb-spend')==1 and H.Count('take')==0,'pending exposure retained without an extra mutation')
-- The Orb window's Help: the guided setup coach in this window's place, not
-- the manual. While an Auto warning waits, the coach refuses and says why;
-- the Orb window stays and no manual opens (Reference is its own button).
Nexus.OrbPanel.Show();before=snapshot()
local waiting=Nexus.OverwriteWarning and Nexus.OverwriteWarning.IsOpen and Nexus.OverwriteWarning.IsOpen()
button(orb,'Help'):Click()
if waiting then
 assert(not help:IsShown()and orb:IsShown()and not (NexusGuidedSetup and NexusGuidedSetup:IsShown()),
  'refused coach: the Orb window stays and Help opens no manual')
else
 assert(NexusGuidedSetup and NexusGuidedSetup:IsShown()and not help:IsShown()and not orb:IsShown(),
  'actual Orb Help button opens the guided setup coach in the Orb window\'s place, not the manual')
 Nexus.GuidedSetupUI.Hide()
end
unchanged(before,'Orb Help (coach)')
print('PASS actual Orb Reference layering/Advanced/reopen/navigation/running Close/paused ready offer/passive Recheck; Orb Help opens the coach')
