-- Nexus: tests/prototype/reference_topic_list.lua
-- Private preview, menu design A ("Topic list") for the Reference window.
-- Before: eight page tabs across the top, a row of buttons that open another
-- window (Setup / Welcome, Assign Wishlist..., Wishlist Editor, Setup
-- checklist), then Previous / Next / Page n / N / Start page / Close under a
-- reading area that the topic card left at most 271 px tall.
--
-- EXPECT (fails at 9e042547): in every shipped language the window has one
-- way to change page, a topic list at the left under the one guide entry
-- (Setup / Welcome): no pager, tab strip line or window-button row, and the
-- page's position is a readout under the list, not a control; every list label is the language's own and fits its entry at the
-- default face and at a 16 px face (the longest are Cyrillic and Spanish);
-- the reading column is whole inside the window and at least 100 px taller
-- than the former layout's tallest (271 px; the topic card it stood under is
-- gone: a topic opens as its short article, reference_short_topics); a topic
-- with a screen has exactly one Open action to it and Questions has none.
-- GUARD: each deep link (Help.Show(id)) opens its page with the title
-- template's page name, its short article first and, under Show details,
-- the complete localized page text; each Open
-- action and the guide entry call the same route once; Escape stays
-- registered once and Close hides the window with the page at its top; the
-- reworded Help texts name no tab or control above them in any language;
-- nothing is written, acted on or sent.
-- Real TOC boots (format5_support), real slash command, window and routes;
-- synthetic font models. No game client: glyphs, pixel fit, focus and the
-- client's own Escape handling are native evidence this does not give.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('reference_topic_list')

local LANGUAGES={'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}
local MODELS={G.MODELS.default,G.MODELS.px16}
-- The labels of the controls the design removed: retired from the catalog,
-- so no language keeps a text for a control that no longer exists.
local RETIRED_KEYS={'help.button.previous','help.button.next','help.button.start_page',
 'help.button.assign_wishlist','help.button.wishlist_editor','help.button.setup_checklist',
 'help.button.topic_faq','help.heading.open_window'}
-- Each topic's Open action and the route it calls.
local ROUTES={start={'OpenGuide'},wishlists={'OpenEditor'},rolling={'OpenSettings','automation'},
 sharing={'OpenSettings','sync'},orbs={'OpenOrbs'},troubleshooting={'OpenSupport'},about={'OpenSupport'}}
-- The former layout: the reading area was 295 px less the topic card's
-- lines, at most 271 px.
local FORMER_READING=271
-- The Help texts reworded for this layout, and each language's words for a
-- tab and for "above" that they no longer use.
local REWORDED={'faq_auto_answer','faq_auto_off_sync_answer','faq_next_answer','faq_which_wishlist_answer',
 'start_first_task','start_reference_later','faq_echo_not_counted_answer','faq_orb_blocked_answer',
 'faq_library_empty_answer','faq_before_reload_answer'}
local POSITIONED={faq_next_answer=true,faq_which_wishlist_answer=true,start_first_task=true,start_reference_later=true}
local TAB_WORDS={enUS={'%f[%a]tabs?%f[%A]'},frFR={'onglet'},deDE={'Reiter'},esES={'pesta\195\177a'},
 plPL={'zak\197\130adk','kart\196\153'},ptBR={'%f[%a]abas?%f[%A]'},ruRU={'\208\178\208\186\208\187\208\176\208\180\208\186'}}
local ABOVE_WORDS={enUS='above',frFR='ci%-dessus',deDE='%f[%a]oben%f[%A]',esES='arriba',plPL='powy\197\188ej',
 ptBR='acima',ruRU='\208\178\209\139\209\136\208\181'}

local function Length(text) return #(V.Plain(text):gsub('[\128-\191]','')) end
local function Buttons(H,w)
 local out={}
 for _,x in ipairs(H.frames) do if x.kind=='Button' and x:GetParent()==w then out[#out+1]=x end end
 return out
end
local function Effects(H) return #H.actions..'/'..#H.sent..'/'..F.Serialize(NexusDB) end

local function Session(language,model)
 _G.NexusHelpWindow=nil;_G.NexusHelpScroll=nil;_G.NexusGuidedSetup=nil;_G.NexusQuickStart=nil
 local H=F.Boot(F.Database({mutate=function(db) db.settings=db.settings or {};db.settings.uiLanguage=language end}))
 for _=1,200 do H.Advance(.05,.05) end
 G.UseFont(model)
 return H
end

local function Check(language,model)
 local tag=language..' '..model.name
 local H=Session(language,model)
 local L,Help=Nexus.Localization,Nexus.Help
 if not C.setup(L.ActiveLanguage()==language,tag..': fixture: the session language is the saved one',L.ActiveLanguage()) then return end
 local before=Effects(H)
 SlashCmdList.NEXUS('reference')
 local w=_G.NexusHelpWindow
 if not C.setup(w and w:IsShown() and type(w.tabs)=='table',tag..': fixture: /nexus reference opens the window') then return end
 local root=G.Rect(w,w)

 -- One navigation: the list. Nothing else changes page or opens a window.
 local left=0
 for _,key in ipairs(RETIRED_KEYS) do if L.Has(key) then left=left+1 end end
 C.expect(left==0 and w.tabRule==nil and w.windowsLabel==nil and w.checklist==nil,
  tag..': no tab strip or window-button row is left, and their labels are retired',left)
 C.expect(#w.tabs==#Help.Pages and #Buttons(H,w)==#Help.Pages+3,
  tag..': the window\'s buttons are the guide entry, one entry a page, the Open action and Close',#Buttons(H,w))

 -- The list: the language's own labels, each inside its entry, one column.
 local guide=w.guide
 if not C.expect(guide~=nil and w.readLeft~=nil,tag..': the window has its guide entry and reading column') then return end
 C.expect(guide:GetText()==(L.Text('help.button.setup_welcome')) and guide:IsShown() and guide:IsEnabled(),
  tag..': the guide entry is the language\'s Setup / Welcome',guide:GetText())
 local last,column,fits=G.Rect(guide,w),true,Length(guide:GetText())*model.char<=guide:GetWidth()
 for i,p in ipairs(Help.Pages) do
  local entry=w.tabs[i]
  local own=L.Text('help.tab.'..p.id)
  C.expect(entry:GetText()==own,tag..': the list entry of '..p.id..' is the language\'s own label',entry:GetText())
  fits=fits and Length(entry:GetText())*model.char<=entry:GetWidth()
  local r=G.Rect(entry,w)
  column=column and entry:IsShown() and G.Inside(r,root) and r[1]==last[1] and r[3]==last[3] and r[2]>=last[4]
  last=r
 end
 C.expect(fits,tag..': every list label fits inside its entry',guide:GetWidth())
 -- No pager, so no page counter: the list marks the open topic. The
 -- readout's text is still kept in step for the code that reads it.
 C.expect(w.page~=nil and not w.page:IsShown(),tag..': no "Page n / m" counter is shown under the list',w.page and w.page:GetText())
 local marked=0
 for _,entry in ipairs(w.tabs) do if not entry:IsEnabled() then marked=marked+1 end end
 C.expect(marked==1,tag..': exactly one list entry is marked as the open topic',marked)
 C.guard(w.page:GetText()==(L.Format('help.label.page_position',{page=L.Count(1),total=L.Count(#Help.Pages)})),
  tag..': the hidden readout holds the open page in the language\'s own words',w.page:GetText())
 C.expect(column and last[3]<=w.readLeft and w.readLeft+640==w:GetWidth() and w:GetWidth()<=1024,
  tag..': the list is one whole column at the left of the reading column, in a window that fits the screen',w:GetWidth())

 -- Every page through its deep link: title, text, reading room, one action.
 for i,p in ipairs(Help.Pages) do
  Help.Show(p.id)
  local title=L.Text(p.titleKey)
  C.guard(V.HelpOpenPage(w)==p.id and w.title:GetText()==(L.Format('help.title.window',{page=title})),
   tag..': the deep link of '..p.id..' opens it, named by the title template',w.title:GetText())
  -- The deep link opens the topic as its short article; the complete text
  -- is what Show details gives in place (V.HelpExpand clicks it).
  C.guard(not w.detailsOpen and w.details:IsShown() and w.details:GetText()==(L.Text('help.button.details_show'))
   and #assert(V.HelpParts(w))==w.document.shortCount,
   tag..': '..p.id..' opens as its short article with Show details under it',w.details:GetText())
  local shown,text=V.HelpDocument(V.HelpExpand(w)),Help.PageText(p)
  local whole
  if p.id=='faq' then whole=shown==Help.FormatQuestions(text)
  else
   local expected=V.HelpReferenceExpected(title,text)
   whole=shown==expected or (p.id=='rolling' and shown:sub(1,#expected+2)==expected..'\n\n')
  end
  C.guard(whole and #text>300 and w.detailsOpen and w.details:GetText()==(L.Text('help.button.details_hide')),
   tag..': '..p.id..' shows its complete localized text under Show details')
  local reading,heading=G.Rect(w.scroll,w),G.Rect(w.topicTitle,w)
  local above=ROUTES[p.id] and math.max(heading[4],G.Rect(w.topicOpen,w)[4]) or heading[4]
  C.expect(G.Inside(reading,root) and reading[1]==w.readLeft and reading[2]>=above
   and reading[4]-reading[2]>=FORMER_READING+100,
   tag..': the reading area of '..p.id..' is whole and at least 100 px taller than before',G.Text(reading))
  local route=ROUTES[p.id]
  local open=w.topicOpen
  if route then
   local r,t=G.Rect(open,w),G.Rect(w.topicTitle,w)
   C.expect(w.inGame:IsShown() and w.inGame:GetText()==(L.Text('help.label.in_game')) and G.Apart(G.Rect(w.inGame,w),r),
    tag..': the action of '..p.id..' stands beside its label',w.inGame:GetText())
   C.expect(open:IsShown() and open:IsEnabled() and open:GetText()==(L.Text(Help.Topics[p.id].openKey))
    and Length(open:GetText())*model.char<=open:GetWidth() and G.Inside(r,root) and r[1]>=w.readLeft and G.Apart(r,t),
    tag..': '..p.id..' has one Open action, labelled in the language, whole beside its title',open:GetText())
   local real,calls,argument=Help[route[1]],0,nil
   Help[route[1]]=function(a) calls=calls+1;argument=a;return true end
   open:Click()
   Help[route[1]]=real
   C.guard(calls==1 and argument==route[2],tag..': the Open action of '..p.id..' calls '..route[1]..' once',calls)
  else
   C.expect(not open:IsShown() and not w.inGame:IsShown() and Help.Topics[p.id].route==nil,tag..': '..p.id..' has no screen and shows no Open action')
   local opened=Help.OpenTopic(p.id)
   C.guard(opened==false and w:IsShown(),tag..': asking for the screen of '..p.id..' opens nothing and keeps the window')
  end
  C.guard(#w.tabs==#Help.Pages and w.tabs[i]:IsShown(),tag..': the list stays while '..p.id..' is read')
 end

 -- The guide entry, Close and Escape.
 local real,calls=Help.OpenGuide,0
 Help.OpenGuide=function() calls=calls+1;return true end
 guide:Click()
 Help.OpenGuide=real
 C.guard(calls==1,tag..': the guide entry calls the guided setup route once',calls)
 local escape=0
 for _,name in ipairs(UISpecialFrames or {}) do if name=='NexusHelpWindow' then escape=escape+1 end end
 C.guard(escape==1,tag..': the window is registered once for Escape',escape)
 Help.Show('rolling');w.scroll:SetVerticalScroll(60)
 local close
 for _,b in ipairs(Buttons(H,w)) do if b:GetText()==(L.Text('help.button.close')) then close=b end end
 if C.guard(close~=nil and Length(close:GetText())*model.char<=close:GetWidth() and G.Inside(G.Rect(close,w),root)
  and G.Apart(G.Rect(close,w),G.Rect(w.title,w)),tag..': Close stands whole in the title row, apart from the title') then
  close:Click()
  C.guard(not w:IsShown() and w.scroll:GetVerticalScroll()==0,tag..': Close hides the window and leaves the page at its top')
 end

 -- The reworded texts point at nothing that is gone.
 for _,name in ipairs(REWORDED) do
  local text=L.Text('help.body.'..name)
  local stale
  for _,word in ipairs(TAB_WORDS[language]) do stale=stale or text:find(word) end
  if POSITIONED[name] then stale=stale or text:find(ABOVE_WORDS[language]) end
  C.guard(not stale,tag..': '..name..' names no tab and no control above it',stale)
 end
 C.guard((L.Text('help.body.faq_which_wishlist_answer')):find(L.Text('panel.button.plan'),1,true)~=nil,
  tag..': the assignment answer names the panel\'s own Plan button')
 C.guard(Effects(H)==before,tag..': reading, moving and closing wrote, acted on and sent nothing')
end

for _,language in ipairs(LANGUAGES) do
 for _,model in ipairs(MODELS) do
  C.scenario(language..' '..model.name..': the Reference is a topic list beside a larger reading column',function()
   Check(language,model)
  end)
 end
end
G.UseFont(G.MODELS.default)
C.finish('Reference topic list in seven languages at two font models; synthetic fonts, native fit, focus and Escape NOT RUN')
