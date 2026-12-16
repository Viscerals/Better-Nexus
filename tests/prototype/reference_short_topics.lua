-- Nexus: tests/prototype/reference_short_topics.lua
-- Reference option A, the approved short copy. Before (e3327a10): every topic
-- opened with a two-line card and, straight under it, its complete manual
-- page (7,003 English words over eight topics); About stood before
-- Questions; Questions opened as fifteen answers.
--
-- EXPECT (fails at e3327a10): in every shipped language the list runs Start,
-- Wishlists, Auto, Sharing & Sync, Orbs, Problems & reports, FAQ, About under
-- a Reference label, and the Wishlists and About topics are headed by those
-- words; a topic opens as its short article
-- only (the language's own lines, a few sentences), with Show details under
-- it inside the scrolling text; that click shows the page's complete text
-- under the unchanged short article without moving the view, Hide details
-- takes it away again, and another topic opens short; Questions opens as
-- five questions; About shows the installed build line of /nexus update; the
-- Auto overwrite, Sync privacy, Orb spending and redraw, and Stop-not-close
-- notes are in the short articles; every new or reworded text has its own
-- entry in each language pack.
-- GUARD: each Open action still calls its existing route once and Questions
-- has none; the labels and buttons fit at the default face and at a 16 px
-- face (the widest are Russian and Polish); nothing is written, acted on or
-- sent.
-- NOT COVERED, by decision: the approved preview gives each topic one name
-- (Getting started, Orbs / Lost Memories, Questions in the list; Sharing &
-- Sync, Orbs / Lost Memories, Problems & reports as headings). Ten of those
-- list and heading meanings are bound to pinned entry-review records
-- (docs/localization/RELEASE_LANGUAGES.json, legitimately_identical), which
-- this change does not rewrite; they keep their words.
-- Real TOC boots (format5_support), real slash command and window; synthetic
-- font models. No game client: glyphs, pixel fit and wrapping are native
-- evidence this does not give. The translations are drafts, not
-- language-reviewed.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('reference_short_topics')

local LANGUAGES={'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}
local MODELS={G.MODELS.default,G.MODELS.px16}
local ORDER={'start','wishlists','rolling','sharing','orbs','troubleshooting','faq','about'}
local LABELS={start='Start',wishlists='Wishlists',rolling='Auto',sharing='Sharing & Sync',
 orbs='Orbs',troubleshooting='Problems & reports',faq='FAQ',about='About'}
local HEADINGS={start='Getting started',wishlists='Wishlists',rolling='Auto',sharing='Sync',
 orbs='Orbs',troubleshooting='Support',faq='Questions',about='About'}
local ROUTES={start={'OpenGuide'},wishlists={'OpenEditor'},rolling={'OpenSettings','automation'},
 sharing={'OpenSettings','sync'},orbs={'OpenOrbs'},troubleshooting={'OpenSupport'},about={'OpenLogs'}}
-- The approved English, restated here independently of ui/Help.lua.
local ENGLISH={
 start={'Choose a Wishlist, assign it to a Saved Build, then read your first recommendation.',
  'Opening the setup guide changes nothing.'},
 wishlists={'A Wishlist holds up to 79 rolled Echoes and 6 locked Echoes. Use Create & assign to link it to a Saved Build.',
  'If the Saved Build is empty, save the Wishlist unassigned and link it later.'},
 rolling={'Auto starts off each session. Turn it on from the Nexus panel.',
  "Auto can overwrite your active Saved Build. That can't be undone. Auto never starts an Orb run."},
 sharing={'Automatic can send requests, replies, and eligible DPS records with their Echoes. Manual sends only what you start. Off sends nothing.',
  "Sharing can't be undone on another player's copy."},
 orbs={"Press Stop to end a run. Closing the window doesn't stop it.",
  "Start spends Orbs until the Wishlist is complete, the run can't continue, or you press Stop. Redraws can cost extra Orbs."},
 troubleshooting={'Type /nexus report before reloading, then choose Copy summary.','Send report files privately.'},
 faq={'What do I do next?',
  "Set up Nexus if you haven't yet: the guide takes you through choosing a Wishlist and the Saved Build that follows it. Otherwise, follow the step the Nexus panel shows.",
  'How do I assign a Wishlist to a Saved Build?',
  'Save the Wishlist, then choose the Saved Build it should follow. A Saved Build that holds no Echoes cannot be assigned yet.',
  'Why is Auto OFF?','Auto starts OFF each session. Turn it on from the Nexus panel.',
  'What does Nexus send to other players?',
  'With Sync on Automatic: login requests, answers to other players, and your best DPS with its Echoes. On a loadout you have not shared before, a first best waits until both character bests are on that exact loadout or you share it. Off sends nothing. With Load Community Builds only when I ask on, no requests go out until you load Community Builds.',
  "Why can't I start an Orb run?",
  "Assign a Wishlist to the active Saved Build. You'll also need an Orb and a spare Echo that can be replaced."},
 about={'Your installed Nexus version and build:','The Log viewer shows what Nexus recorded. Opening it changes nothing.'},
}
-- Each topic's keys, in the order its short article shows them.
local function Keys(id)
 if id=='orbs' then return {'help.body.topic_orbs_stop','help.body.topic_orbs_2'} end
 if id~='faq' then return {'help.body.topic_'..id..'_1','help.body.topic_'..id..'_2'} end
 local out={}
 for _,q in ipairs({'next','assign','auto_off','sends','orb_start'}) do
  out[#out+1]='help.label.short_faq_'..q..'_question';out[#out+1]='help.body.short_faq_'..q..'_answer'
 end
 return out
end
-- The notes that must stay in the short articles: key, and the English words
-- that carry the note.
local CRITICAL={
 {'help.body.topic_rolling_2','overwrite your active Saved Build',"can't be undone"},
 {'help.body.topic_sharing_1','Automatic can send requests, replies, and eligible DPS records with their Echoes'},
 {'help.body.topic_sharing_2',"can't be undone on another player's copy"},
 {'help.body.topic_orbs_stop','Press Stop to end a run',"Closing the window doesn't stop it"},
 {'help.body.topic_orbs_2','Start spends Orbs until','Redraws can cost extra Orbs'},
}
local OTHER={'help.tab.sharing','help.tab.troubleshooting','help.heading.topic_wishlists','help.heading.topic_about',
 'help.label.reference_group','help.label.in_game','help.button.details_show','help.button.details_hide'}
local RETIRED={'help.label.reference_note','help.body.topic_faq_1','help.body.topic_faq_2'}

local function Length(text) return #(V.Plain(text):gsub('[\128-\191]','')) end
local function Words(text) local _,n=V.Plain(text):gsub('%S+','');return n end
local function Effects(H) return #H.actions..'/'..#H.sent..'/'..F.Serialize(NexusDB) end
local function Session(language,model)
 _G.NexusHelpWindow=nil;_G.NexusHelpScroll=nil;_G.NexusGuidedSetup=nil;_G.NexusQuickStart=nil
 local H=F.Boot(F.Database({mutate=function(db) db.settings=db.settings or {};db.settings.uiLanguage=language end}))
 for _=1,200 do H.Advance(.05,.05) end
 G.UseFont(model)
 return H
end
-- Every shown part of the pool, joined: all the text the scrolling area holds.
local function AllShown(w)
 local out={}
 for _,fs in ipairs(V.HelpParts(w)) do out[#out+1]=fs:GetText() or '' end
 return V.Plain(table.concat(out,'\n'))
end
-- The short article a topic must open with, from the language's own texts.
local function Expected(L,id)
 local lines={}
 for i,key in ipairs(Keys(id)) do lines[i]=L.Text(key) end
 if id=='faq' then
  local groups={}
  for i=1,#lines,2 do groups[#groups+1]=lines[i]..'\n'..lines[i+1] end
  return table.concat(groups,'\n\n\n')
 end
 if id=='about' then lines[1]=lines[1]..'\n'..Nexus.Updates.Status().installedLine end
 return table.concat(lines,'\n\n')
end

local function Check(language,model)
 local tag=language..' '..model.name
 local H=Session(language,model)
 local L,Help=Nexus.Localization,Nexus.Help
 if not C.setup(L.ActiveLanguage()==language,tag..': fixture: the session language is the saved one',L.ActiveLanguage()) then return end
 local before=Effects(H)
 SlashCmdList.NEXUS('reference')
 local w=_G.NexusHelpWindow
 if not C.setup(w and w:IsShown() and type(w.tabs)=='table' and w.details~=nil,
  tag..': fixture: /nexus reference opens the window with its details control') then return end
 local root=G.Rect(w,w)

 -- One list in the approved order.
 local order={}
 for i,p in ipairs(Help.Pages) do order[i]=p.id end
 C.expect(table.concat(order,' ')==table.concat(ORDER,' '),tag..': the topics stand in the approved order',table.concat(order,' '))
 local fits=true
 for i,id in ipairs(ORDER) do
  local entry=w.tabs[i]
  local name=L.Text('help.tab.'..id)
  C.expect(entry and entry:GetText()==name and (language~='enUS' or name==LABELS[id]),
   tag..': the list entry of '..id..' is its label',entry and entry:GetText())
  fits=fits and entry~=nil and Length(entry:GetText())*model.char<=entry:GetWidth() and G.Inside(G.Rect(entry,w),root)
 end
 local group=w.group
 C.expect(group~=nil and group:IsShown() and group:GetText()==(L.Text('help.label.reference_group'))
  and G.Rect(group,w)[2]>=G.Rect(w.guide,w)[4] and G.Rect(group,w)[4]<=G.Rect(w.tabs[1],w)[2],
  tag..': the list is labelled Reference, between the guide entry and the topics',group and group:GetText())
 C.guard(fits and w:GetWidth()<=1024,tag..': every list label fits its entry in a window that fits the screen',w:GetWidth())
 local gone=0
 for _,key in ipairs(RETIRED) do if L.Has(key) then gone=gone+1 end end
 C.expect(gone==0 and w.reference==nil and w.topicText==nil and not w.page:IsShown(),
  tag..': the scroll hint and the Questions summary are retired, and no page counter is shown',gone)

 for _,id in ipairs(ORDER) do
  Help.Show(id)
  local heading=L.Text('help.heading.topic_'..id)
  C.expect(w.topicTitle:GetText()==heading and (language~='enUS' or heading==HEADINGS[id]),
   tag..': '..id..' is headed by its own heading',w.topicTitle:GetText())

  -- It opens as the short article only.
  local expected=Expected(L,id)
  local page,title
  for _,p in ipairs(Help.Pages) do if p.id==id then page,title=Help.PageText(p),L.Text(p.titleKey) end end
  local short=V.Plain(V.HelpShort(w))
  C.expect(not w.detailsOpen and short==expected and AllShown(w)==expected,
   tag..': '..id..' opens as its short article and nothing else',short:sub(1,80))
  C.expect(Words(short)<=(id=='faq' and 190 or 75) and #page>300 and not AllShown(w):find(V.Plain(page):sub(1,60),1,true),
   tag..': the short article of '..id..' is a few sentences and its manual page is not under it',Words(short))
  if language=='enUS' then
   local english=true
   for _,line in ipairs(ENGLISH[id]) do english=english and short:find(line,1,true)~=nil end
   C.expect(english,tag..': '..id..' shows the approved English')
  end

  -- Show details: in the text, under the short article.
  local toggle=w.details
  local last=V.HelpParts(w)[w.document.shortCount]
  local t,under=G.Rect(toggle,w.content),G.Rect(last,w.content)
  C.expect(toggle:IsShown() and toggle:GetParent()==w.content and toggle:GetText()==(L.Text('help.button.details_show'))
   and t[2]>=under[4] and t[1]>=0 and t[3]<=w.content:GetWidth() and Length(toggle:GetText())*model.char<=toggle:GetWidth(),
   tag..': Show details stands whole under the short article of '..id..', inside the scrolling text',toggle:GetText())
  C.guard(w.content:GetHeight()>=under[4]+toggle:GetHeight(),tag..': the scrolling text of '..id..' reaches below Show details')

  -- The click shows the complete page under it, in place.
  local at=w.scroll:GetVerticalScroll()
  toggle:Click()
  local parts=V.HelpParts(w)
  local details=V.HelpDocument(V.HelpExpand(w))
  local whole
  if id=='faq' then whole=details==Help.FormatQuestions(page)
  else
   local manual=V.HelpReferenceExpected(title,page)
   whole=details==manual or (id=='rolling' and details:sub(1,#manual+2)==manual..'\n\n')
  end
  local first=parts[w.document.shortCount+1]
  C.expect(w.detailsOpen and whole and V.Plain(V.HelpShort(w))==expected and toggle:GetText()==(L.Text('help.button.details_hide')),
   tag..': Show details adds the complete page of '..id..' under the unchanged short article',toggle:GetText())
  C.expect(first~=nil and G.Rect(first,w.content)[2]>=G.Rect(toggle,w.content)[4]
   and G.Rect(toggle,w.content)[2]==t[2] and w.scroll:GetVerticalScroll()==at,
   tag..': the details of '..id..' start under the control, which stays where it was, and the view does not move')
  toggle:Click()
  C.expect(not w.detailsOpen and AllShown(w)==expected and toggle:GetText()==(L.Text('help.button.details_show')),
   tag..': Hide details leaves the short article of '..id..' alone again')

  -- Its one action, on the row under the heading.
  local route,open,label=ROUTES[id],w.topicOpen,w.inGame
  if route then
   local r,l,h,s=G.Rect(open,w),G.Rect(label,w),G.Rect(w.topicTitle,w),G.Rect(w.scroll,w)
   C.guard(open:IsShown() and label:IsShown() and label:GetText()==(L.Text('help.label.in_game'))
    and open:GetText()==(L.Text(Help.Topics[id].openKey)) and Length(open:GetText())*model.char<=open:GetWidth()
    and Length(label:GetText())*model.char<=label:GetWidth()
    and G.Inside(r,root) and l[1]>=w.readLeft and r[1]>=l[3] and r[2]>=h[4] and s[2]>=r[4],
    tag..': '..id..' has In the game and its one Open action whole on the row between the heading and the text',open:GetText())
   local real,calls,argument=Help[route[1]],0,nil
   Help[route[1]]=function(a) calls=calls+1;argument=a;return true end
   open:Click()
   Help[route[1]]=real
   C.guard(calls==1 and argument==route[2],tag..': the Open action of '..id..' calls '..route[1]..' once',calls)
  else
   C.guard(not open:IsShown() and not label:IsShown() and G.Rect(w.scroll,w)[2]>=G.Rect(w.topicTitle,w)[4],
    tag..': '..id..' has no action row, and its text starts under the heading')
  end
  C.guard(G.Inside(G.Rect(w.scroll,w),root) and G.Rect(w.scroll,w)[1]==w.readLeft,tag..': the text of '..id..' is whole in the reading column')
 end

 -- Details belong to the open topic: another topic opens short, the same one keeps them.
 Help.Show('orbs');w.details:Click()
 Help.Show('orbs')
 local kept=w.detailsOpen
 w.tabs[3]:Click()
 C.expect(kept and not w.detailsOpen and AllShown(w)==Expected(L,'rolling'),
  tag..': the open topic keeps its details and the next topic opens short')

 -- Questions: five, each a gold line of its own.
 Help.Show('faq')
 local gold=0
 for _ in V.HelpShort(w):gmatch('|cffffd100[^\n]-|r\n') do gold=gold+1 end
 C.expect(gold==5,tag..': Questions opens as five questions in the heading gold',gold)

 -- About: the installed build as /nexus update words it, not a placeholder.
 Help.Show('about')
 local installed=Nexus.Updates.Status().installedLine
 C.expect(type(installed)=='string' and installed:find(Nexus.Updates.Status().installed,1,true)~=nil
  and AllShown(w):find(installed,1,true)~=nil and Nexus.Updates.Status().detail:sub(1,#installed)==installed
  and not AllShown(w):lower():find('preview',1,true),
  tag..': About shows the installed build line of /nexus update',installed)

 -- The notes that must stay in view.
 for _,note in ipairs(CRITICAL) do
  local id=note[1]:match('topic_(%a+)_')
  Help.Show(id)
  local text,source=L.Text(note[1])
  local said=AllShown(w):find(text,1,true)~=nil
  if language=='enUS' then for i=2,#note do said=said and text:find(note[i],1,true)~=nil end end
  C.expect(said and not w.detailsOpen,tag..': '..note[1]..' is in the short article of '..id..' without Show details',source)
 end

 -- Every new or reworded text is the language's own.
 if language~='enUS' then
  local keys={}
  for _,id in ipairs(ORDER) do for _,key in ipairs(Keys(id)) do keys[#keys+1]=key end end
  for _,key in ipairs(OTHER) do keys[#keys+1]=key end
  local missing={}
  for _,key in ipairs(keys) do
   local text,source=L.Text(key)
   if source~='candidate' or text==Nexus.LocalizationEnglish[key] then missing[#missing+1]=key end
  end
  C.expect(#missing==0 and #keys==32,tag..': each of the 32 new or reworded texts has its own entry in the pack',table.concat(missing,' '))
 end
 C.guard(Effects(H)==before,tag..': reading, showing and hiding details wrote, acted on and sent nothing')
end

for _,language in ipairs(LANGUAGES) do
 for _,model in ipairs(MODELS) do
  C.scenario(language..' '..model.name..': a topic opens short and keeps its manual under Show details',function()
   Check(language,model)
  end)
 end
end
G.UseFont(G.MODELS.default)
C.finish('Reference short topics in seven languages at two font models; synthetic fonts, native fit and wrapping NOT RUN; draft translations')
