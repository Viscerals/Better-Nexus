local H=dofile('tests/prototype/harness.lua')
local T=dofile('tests/prototype/startup_support.lua');T.Load()
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local actions,sent=#H.actions,#H.sent
-- The reference pages are the optional manual: /nexus reference opens them
-- (design/current "Nexus Setup Alternative"); /nexus help opens the coach.
SlashCmdList.NEXUS('reference')
local f=assert(NexusHelpWindow)
-- A topic opens as its short article; the page's complete text is shown in
-- place by the topic's Show details button. Document() is that complete text
-- as the player reaches it (V.HelpExpand: the Show details click when the
-- details are still closed; V.HelpDocument: the shown detail parts in pool
-- order, joined at part boundaries by a line break). Short() is the short article
-- (V.HelpShort: parts 1..f.document.shortCount; f.body is part 1).
local V=dofile('tests/prototype/view_regression_support.lua')
local function Document() return V.HelpDocument(V.HelpExpand(f)) end
local function Short() return V.HelpShort(f) end
check(f:IsShown(),'reference opens before addon initialization')
check(not (_G.NexusGuidedSetup and NexusGuidedSetup:IsShown()),'reference does not open the guided setup coach')
check(type(Nexus.StartupStatus)~='function' or not Nexus.StartupStatus().coreReady,'opening the reference cannot force readiness')
check(f:GetWidth()==825 and f:GetHeight()==540,'bounded help panel (topic list beside the reading column)')
check(f:GetFrameStrata()=='DIALOG','normal parented dialog')
check(Document():find('Wishlist is a desired plan',1,true),'explain desired versus owned')
check(#H.actions==actions and #H.sent==sent,'read-only early help has no gameplay or traffic')
check(#Nexus.Help.Pages==8,'eight complete guide pages (issue #169 added Questions (FAQ), last)')
local function b(label)
 for _,x in ipairs(H.frames)do if x:GetParent()==f and x.kind=='Button' and x:GetText()==label then return x end end
 error('missing help button '..label)
end
-- Getting started leads with the first task; the topic list and reference
-- follow it. Each setup route is named by the real Options menu path, whose
-- top level holds every choice directly since native QA test.163008
-- (ui/Panel.lua MoreMenuItems; ui_review_navigation V2, guided_first_entry
-- E14 and native_qa_163008 check the labels against the real menu). Issue
-- #165: the panel's menu button reads Options (panel_options_label), so Help
-- names that visible control, never the retired bare ellipsis.
-- v23 display format (manual-opacity-v23, owner readability like Questions):
-- each reference page except Questions opens with its own localized page title
-- in the heading gold, then a blank line, then its complete text unchanged
-- except that a literal "|" (only code-owned commands hold one, as
-- "/nexus policy adaptive|released") is written "||" so the client shows it.
-- This is the exact text a reference page is expected to show; Questions keeps
-- H.FormatQuestions exactly as before.
local function Title(p)
 local seam=Nexus.Localization
 if seam and type(seam.Text)=='function' then
  local text,source=seam.Text(p.titleKey)
  if source~='unavailable' then return text end
 end
 return p.title
end
local function Reference(p) return '|cffffd100'..Title(p)..'|r\n\n'..(p.text:gsub('|','||')) end
Nexus.Help.Show('start')
local start=Document()
local startHead='|cffffd100'..Title(Nexus.Help.Pages[1])..'|r\n\n'
check(Nexus.Help.Pages[1].id=='start' and start:sub(1,#startHead)==startHead
 and start:find('Start here: Setup / Welcome opens Guided setup',1,true)==#startHead+1,
 'start page leads with its gold title, then the first task')
local first,pages=start:find('Setup / Welcome opens Guided setup',1,true),start:find('the topic list opens any page directly',1,true)
check(first and pages and first<pages,'the topic list follows the first task')
for _,route in ipairs({'(Options > Setup / Welcome)','Setup information (read only), in the Options menu,',
 'is listed there as Setup checklist and status','click Plan on the Nexus panel, then Wishlist Editor'})do
 check(start:find(route,1,true),'start page route: '..route)
end
local all='';for _,p in ipairs(Nexus.Help.Pages)do all=all..p.text..'\n' end
for _,stale in ipairs({'click ... on the Nexus panel, then Wishlist Editor','click ... on the Nexus panel, then Automation settings',
 '... > Automation settings','Hide Nexus Panel (... menu)','Setup information (read only), also under Manage'})do
 check(not all:find(stale,1,true),'no stale route: '..stale)
end
for _,stale in ipairs({'... menu','... > Manage','click ... on','the ... button','Menu and status'})do
 check(not all:find(stale,1,true),'#165: no page names the retired ellipsis control: '..stale)
end
-- Native QA test.163008: no page describes the retired Manage submenu.
check(not all:find('Manage',1,true),'no page names the retired Manage submenu')
check(all:find('click Options on the Nexus panel, then Automation settings',1,true)
 and all:find('Options > Automation settings',1,true) and all:find('Hide Nexus Panel (Options)',1,true)
 and all:find('the Options button then reads ! Options',1,true),'#165: Help routes name the visible Options control and its notice mark')
check(Nexus.Panel==nil or type(Nexus.Panel.OptionsText)~='function'
 or (Nexus.Panel.OptionsText(nil)=='Options' and Nexus.Panel.OptionsText(true)=='! Options'),
 '#165: the words Help uses are the words the panel control shows')
-- A window that stepped aside for Help (the guided coach) is told once when
-- Help closes, and not when a Help route opens another window in its place.
local returned=0
Nexus.Help.Show('rolling',function() returned=returned+1 end)
b('Close'):Click()
check(returned==1 and not f:IsShown(),'closing Help tells the window that stepped aside')
Nexus.Help.Show('start');b('Close'):Click()
check(returned==1,'a later Help close tells it nothing again')
Nexus.Help.Show('start',function() returned=returned+1 end)
b('Setup / Welcome'):Click()
check(returned==1 and not f:IsShown() and NexusGuidedSetup and NexusGuidedSetup:IsShown(),
 'a Help route takes Help\'s place without bringing the window back')
NexusGuidedSetup:Hide()
Nexus.Help.Show('start')
f.tabs[2]:Click();check(f.title:GetText():find('locked targets',1,true),'real topic list handler')
f.tabs[1]:Click();check(f.title:GetText():find('Getting started',1,true),'real topic list handler, back to the first page')
Nexus.Help.Show('orbs');check(Document():find('one Orb per replacement',1,true),'Orb instructions explain one-Orb boundary')
check(Document():find('Starting leaves ordinary Automation as it is',1,true) and not Document():find('re%-enable'),'no auto restart promise: Start changes no ordinary Automation setting')
b('Close'):Click();check(not f:IsShown(),'close works')
-- The Reference's short topics: each page opens as a heading, one Open action
-- to the real screen (labelled "In the game") and a short article; the page's
-- complete text is shown under it, in place, by Show details, and closed again
-- by Hide details or by opening another topic. One Open button serves every
-- page that has a screen; Questions has none, so there the button and its
-- label alone are hidden (orbs_help_layers needs every Help button of the
-- Orbs page visible).
local G=dofile('tests/prototype/layout_geometry_support.lua')
local DESIGN={start='Getting started',wishlists='Wishlists',rolling='Auto',sharing='Sync',
 orbs='Orbs',troubleshooting='Support',faq='Questions',about='About'}
local function Card(tag,char,line)
 for _,p in ipairs(Nexus.Help.Pages)do
  Nexus.Help.Show(p.id)
  local t=Nexus.Help.Topics[p.id]
  local screen=p.id~='faq'
  check(t and (DESIGN[p.id]==nil or t.title==DESIGN[p.id]) and (type(t.route)=='function')==screen,'design topic for '..p.id)
  check(f.topicTitle:GetText()==t.title and f.topicOpen:IsShown()==screen and f.inGame:IsShown()==screen
   and (not screen or f.topicOpen:GetText()==t.open and f.topicOpen:IsEnabled() and f.inGame:GetText()=='In the game'),
   tag..': the heading and the one action show '..p.id)
  local len=0;for _,l in ipairs(t.lines)do len=len+#l end
  check((p.id=='faq' and #t.lines==10 and len<=900 or #t.lines>=1 and #t.lines<=3 and len<=400) and len*3<#p.text,
   tag..': a few short lines beside the reference: '..p.id)
  -- The topic opens as its short article alone: its lines as paragraphs
  -- (About's first line followed by the installed build line), Questions as
  -- five questions in the heading gold, each over its answer.
  local short=Short()
  local expectedShort
  if p.id=='faq' then
   local groups={}
   for i=1,#t.lines,2 do groups[#groups+1]=t.lines[i]..'\n'..t.lines[i+1] end
   expectedShort=Nexus.Help.FormatQuestions(table.concat(groups,'\n\n'))
  elseif p.id=='about' then
   expectedShort=t.lines[1]..'\n'..Nexus.Updates.Status().installedLine..'\n\n'..t.lines[2]
  else
   expectedShort=table.concat(t.lines,'\n\n')
  end
  local parts=assert(V.HelpParts(f))
  check(short==expectedShort and #parts==f.document.shortCount and not f.detailsOpen and f.body:IsShown(),
   tag..': the topic opens as its short article alone: '..p.id)
  check(f.details:IsShown() and f.details:GetText()=='Show details',tag..': the short article offers Show details: '..p.id)
  for _,x in ipairs(H.frames)do
   if x:GetParent()==f and x.kind=='Button' and (screen or x~=f.topicOpen) then check(x:IsShown(),tag..': no hidden Help control on '..p.id) end
  end
  local root=G.Rect(f,f)
  local open,title,label,scroll=G.Rect(f.topicOpen,f),G.Rect(f.topicTitle,f),G.Rect(f.inGame,f),G.Rect(f.scroll,f)
  check((not screen or G.Inside(open,root) and G.Apart(open,title) and G.Apart(open,label) and title[4]<=open[2] and open[4]<=scroll[2])
   and title[4]<=scroll[2],tag..': the heading and the action sit above the article: '..p.id)
  check(f.body:GetHeight()>=G.Rows(f.body:GetText(),f.body:GetWidth(),char)*line,tag..': the article is tall enough for its lines: '..p.id)
  check(scroll[4]<=540-20 and scroll[4]-scroll[2]>=120,
   tag..': the article scrolls below the heading, inside the window: '..p.id,G.Text(scroll))
  -- Issue #169: the Auto page adds the current values after its complete text;
  -- the FAQ shows its complete text with gold questions and one more blank
  -- line between groups (faq_readability).
  local body=Document()
  local plain=body:gsub('|cffffd100',''):gsub('|r','')
  -- v23: a reference page is its gold title and its complete text (Reference
  -- above); the Auto page adds its current values after it; Questions is
  -- unchanged.
  local expected=p.id~='faq' and Reference(p) or nil
  check((p.id~='faq' and (body==expected or p.id=='rolling' and body:sub(1,#expected+2)==expected..'\n\n')
   or p.id=='faq' and body==Nexus.Help.FormatQuestions(p.text) and plain:gsub('\n\n\n','\n\n')==p.text) and f.body:IsShown(),
   tag..': Show details shows the complete reference below the article: '..p.id)
  check(f.detailsOpen and f.details:IsShown() and f.details:GetText()=='Hide details' and Short()==expectedShort,
   tag..': the article stays above its details, which Hide details closes: '..p.id)
  f.details:Click()
  check(not f.detailsOpen and f.details:GetText()=='Show details' and #assert(V.HelpParts(f))==f.document.shortCount
   and Short()==expectedShort,tag..': Hide details leaves the short article alone: '..p.id)
  f.details:Click()
 end
 -- Details left open on a topic are closed when another topic opens.
 check(f.detailsOpen,tag..': fixture: the last topic was left with its details open')
 f.tabs[1]:Click()
 check(not f.detailsOpen and f.details:GetText()=='Show details',tag..': another topic opens as its short article again')
end
Card('default',5.5,12)
G.UseFont({name='125%',char=8.75,line=15,size=15})
Card('125%',8.75,15)
G.UseFont(G.MODELS.default)
-- Each Open action is the real screen through its guarded route. During
-- loading the routes that need start-up say so in Help and open nothing.
local function Open(id) Nexus.Help.Show(id);f.topicOpen:Click() end
for _,id in ipairs({'wishlists','rolling','sharing'})do
 Open(id)
 check(f:IsShown() and f.note:GetText():find('after start-up finishes',1,true),'loading: the '..id..' topic waits for start-up and says so')
end
check(not (_G.NexusSettingsWindow and NexusSettingsWindow:IsShown()) and not (_G.NexusEditorFrame and NexusEditorFrame:IsShown()),
 'loading: no settings or editor window opened')
for _,route in ipairs({{'orbs','OrbPanel'},{'troubleshooting','SupportReportUI'},{'about','SupportReportUI'}})do
 local owner=Nexus[route[2]]
 check(owner and type(owner.Show)=='function','fixture: '..route[2]..' is loaded')
 local real,calls=owner.Show,0
 owner.Show=function() calls=calls+1;return true end
 Open(route[1])
 owner.Show=real
 check(calls==1 and not f:IsShown(),'the '..route[1]..' topic opens its window in Help\'s place')
end
Open('start')
check(_G.NexusGuidedSetup and NexusGuidedSetup:IsShown() and not f:IsShown(),'Getting started opens the Setup guide')
NexusGuidedSetup:Hide()
check(#H.actions==actions and #H.sent==sent,'topic cards and their routes act and send nothing')
-- design/current "Nexus Setup Alternative" (governing): Help and Setup open
-- the coach at the step you were on; the long manual is the optional
-- Reference, reached by /nexus reference (the design's alias for the changed
-- habit). So /nexus help, /nexus tutorial and /nexus guide open the coach,
-- never the dense pages, and /nexus reference opens those pages. Each
-- answers during loading; none acts or sends. The help reply announces where
-- the manual moved.
-- What one command says: its chat lines (Main's Print) and printed lines
-- (Help's refusals).
local function Heard(fn)
 local heard,real,chat={},print,#H.chat
 print=function(...) heard[#heard+1]=tostring((...));real(...) end
 local ok,err=pcall(fn);print=real;assert(ok,err)
 for i=chat+1,#H.chat do heard[#heard+1]=H.chat[i] end
 return table.concat(heard,' / ')
end
for _,command in ipairs({'help','tutorial','guide'})do
 f:Hide();if _G.NexusGuidedSetup then NexusGuidedSetup:Hide() end
 local said=Heard(function() SlashCmdList.NEXUS(command) end)
 local coach=_G.NexusGuidedSetup
 check(coach and coach:IsShown(),command..' opens the guided setup coach during loading')
 check(not f:IsShown(),command..' does not open the dense reference pages')
 check(said:find('/nexus reference',1,true)~=nil,command..' names /nexus reference for the full manual: '..said)
 check(#H.actions==actions and #H.sent==sent,command..' opens the coach without a game action or traffic')
end
NexusGuidedSetup:Hide()
SlashCmdList.NEXUS('reference');check(f:IsShown() and not NexusGuidedSetup:IsShown(),'reference reopens the reference pages after the coach')
-- When the coach cannot open (here: its window is not loaded), help says why
-- and opens nothing else: the reference pages stay the player's own choice
-- (/nexus reference, named in the reply). Updated from the earlier fallback
-- to the reference pages (composition review item 4: Help never chooses the
-- manual by itself).
f:Hide()
local realUI=Nexus.GuidedSetupUI;Nexus.GuidedSetupUI=nil
local said=Heard(function() SlashCmdList.NEXUS('help') end)
Nexus.GuidedSetupUI=realUI
check(not f:IsShown() and said:find('Guided setup is not available',1,true)~=nil and said:find('/nexus reference',1,true)~=nil,
 'help without the coach says why, names /nexus reference and opens no reference page: '..said)
check(#H.actions==actions and #H.sent==sent,'the refused help acts and sends nothing')
-- The retry: once the coach can open, the same command opens it.
said=Heard(function() SlashCmdList.NEXUS('help') end)
check(NexusGuidedSetup:IsShown() and not f:IsShown(),'help again opens the coach once it can: '..said)
NexusGuidedSetup:Hide()
local commands=Nexus.Help.Pages[6].text
check(commands:find('/nexus help or /nexus tutorial - Guided setup at your current step',1,true)
 and commands:find('/nexus guide - Guided setup',1,true) and commands:find('/nexus reference - these reference pages',1,true)
 and not commands:find('- this guide',1,true),'the command list says help, tutorial and guide open the coach and reference opens these pages')
f.tabs[1]:Click();check(f.title:GetText():find('Getting started',1,true),'the first topic list entry is the start page')
Nexus.Help.Show('troubleshooting');local text=Document()
check(text:find('Select this page',1,true) and text:find('copy pages in order',1,true),'copy pagination explained')
for _,command in ipairs({'reroll','freeze','currentlocks','prototype'})do
 local joined='';for _,p in ipairs(Nexus.Help.Pages)do joined=joined..p.text end
 check(joined:find('/nexus '..command,1,true),'document '..command)
end
check(#H.actions==actions and #H.sent==sent,'navigation through all guide pages stays passive')
print('PASS persistent pre-ready help and actual navigation handlers='..checks)
