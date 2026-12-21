-- Nexus: tests/prototype/quickstart_primary_setup.lua
-- The A + B prototype, design A: the setup popup (ui/QuickStart.lua, the
-- frame NexusQuickStart) offers one action, Set up Nexus (primary, the guided
-- setup on its setup route), and Close. It lists no other window: no direct
-- route, no menu and no Reference, as a button or as a row. Every window it
-- used to list stays reachable from the Nexus panel's menus.
--
-- Which screen this is. With untouched preferences the first launch shows the
-- Auto warning (NexusOverwriteWarning) alone. Its No, Close (X) or Escape
-- opens this popup titled "Nexus setup". Its Yes opens
-- the guided setup coach (NexusGuidedSetup) and not this popup; this popup
-- titled "Welcome to Nexus" is first use only where the coach cannot be
-- (C below). The ... menu's Setup information (read only) opens the
-- information-only presentation again.
--
-- SETUP: a real TOC boot over the synthetic harness; A to C keep the
-- first-launch warning, D boots one session per language and text model
-- (layout_geometry_support).
-- EXPECT (fails at 82ed3258, where the popup had two direct routes and a
-- More help and windows menu, and fixed text boxes): the two visible buttons,
-- the one primary, no menu and none of the former entries; Set up Nexus opens
-- the coach's Welcome with the setup route chosen; in each of the six shipped
-- languages, at the default and the 16 px text model, every text of the
-- popup holds all of its lines, and Set up Nexus, the Sync line and the
-- window follow.
-- GUARD: opening and closing the popup act, send, save and enable nothing;
-- every former destination is reached from the panel's menus by the same
-- route; Set up Nexus saves only the place the guide keeps, marks nothing
-- complete and leaves Auto OFF; a refused coach leaves the popup; an English
-- session keeps the 420 x 368 design at every text model; a translated popup
-- never outgrows the smallest UI.
-- Native look, glyph widths, the client's wrap points, Escape order and ElvUI
-- are NOT RUN.
local G=dofile('tests/prototype/layout_geometry_support.lua')
local H
-- A new harness: `saved` is the saved data of the launch (nil: an untouched
-- profile at its first launch), `model` its text model.
local function Launch(saved,model,keepWarning)
 NexusDB,WishlistRealizerDB=saved,nil
 -- The windows and the font object of an earlier launch are not this launch's.
 NexusOverwriteWarning,NexusQuickStart,NexusGuidedSetup,NexusFontNormal=nil,nil,nil,nil
 H=dofile('tests/prototype/harness.lua')
 H.keepOverwriteWarningPrompts=keepWarning
 if model then G.UseFont(model) end
 H.Boot()
end
local function FirstLaunch() Launch(nil,nil,true) end
FirstLaunch()
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local checks=0
local function check(ok,message) assert(ok,message);checks=checks+1 end
local Plain=V.Plain
local function Quiet()
 return 'actions='..#H.actions..' sent='..#H.sent..' auto='..tostring(Nexus.RecomputeStats().autoEnabled==true)
end
local function Saved() return F.Serialize(NexusDB) end
-- Saved data apart from this character's own row (where the guide keeps its place).
local function SavedApart()
 local chars,key=NexusDB.chars,Nexus.Store.CurrentOwnerKey()
 local row=type(chars)=='table' and chars[key] or nil
 if row~=nil then chars[key]=nil end
 local text=F.Serialize(NexusDB)
 if row~=nil then chars[key]=row end
 return text
end
local function Popup() return _G.NexusQuickStart end
local function PopupShown() local w=Popup();return w~=nil and w:IsShown() end
local function CoachShown() return _G.NexusGuidedSetup~=nil and NexusGuidedSetup:IsShown() end
-- The popup's visible labelled buttons (its Escape child is a plain frame).
local function Labelled()
 local out={}
 for _,c in ipairs(Popup().children) do
  if c.kind=='Button' and c:IsShown() then out[#out+1]=c end
 end
 return out
end
local function Button(label)
 for _,c in ipairs(Labelled()) do if Plain(c:GetText())==label then return c end end
end
local function Buttons()
 local out={}
 for _,c in ipairs(Labelled()) do out[#out+1]=Plain(c:GetText()) end
 table.sort(out)
 return table.concat(out,' | ')
end
local VISIBLE='Close | Set up Nexus'
-- What the popup listed before design A: seven entries, then two direct
-- routes and a menu of four.
local FORMER={'Set up current build','Import / Create Wishlist','Browse Community builds','Open Leaderboard',
 'Orbs / Lost Memories','Help: Guided setup','More help and windows','Reference'}
-- The whole surface, as each presentation must show it.
local function Surface(tag)
 local w=Popup()
 check(Buttons()==VISIBLE,tag..': the visible buttons are '..VISIBLE..'; got '..Buttons())
 local primaries=0
 for _,c in ipairs(Labelled()) do if c._nexusPrimary then primaries=primaries+1 end end
 local setup,close=Button('Set up Nexus'),Button('Close')
 check(primaries==1 and setup._nexusPrimary==true and setup:IsEnabled(),tag..': Set up Nexus is the one primary action: '..primaries)
 for _,label in ipairs(FORMER) do check(Button(label)==nil,tag..': no '..label..' on the popup') end
 check(Nexus.QuickStart.MoreItems==nil and Nexus.QuickStart.ToggleMore==nil and _G.NexusQuickStartMoreButton==nil,
  tag..': the popup has no menu of other windows')
 local lines=V.TooltipLines(setup:GetScript('OnEnter'),setup)
 check(lines[1]=='Set up Nexus' and tostring(lines[2]):find('Link a Wishlist to a Saved Build',1,true)~=nil,
  tag..': Set up Nexus says what it does on its hover: '..table.concat(lines,' / '))
 -- The read-only facts: what Auto ON may do and how to keep it OFF, and
 -- the Sync mode.
 local body,sync=Plain(w.body:GetText()),Plain(w.sync:GetText())
 check(body:find('With Auto ON, Nexus may replace the active Saved Build',1,true)~=nil
  and body:find('Keep Auto OFF to leave that slot unchanged.',1,true)~=nil and sync:find('Sync is Automatic',1,true)==1,
  tag..': the body states the Auto consequence and the Sync line the Sync mode: '..sync)
 -- Top to bottom: the texts, Set up Nexus across the row, the Sync line,
 -- then the hint beside Close; each inside the window and clear of the rest.
 local border={11,12,w:GetWidth()-12,w:GetHeight()-11}
 local s,x=G.Rect(setup,w),G.Rect(close,w)
 local b,y,h=G.Rect(w.body,w),G.Rect(w.sync,w),G.Rect(w.hint,w)
 check(b[4]<=s[2] and s[4]<=y[2] and y[4]<=h[2] and y[4]<=x[2] and h[3]<=x[1],
  tag..': the body, then Set up Nexus, then the Sync line, then the hint beside Close')
 check(s[3]-s[1]==372 and s[1]==b[1],tag..': Set up Nexus is the full row, as wide as the body')
 for label,r in pairs({['Set up Nexus']=s,Close=x,body=b,['Sync line']=y,hint=h}) do
  check(G.Inside(r,border),tag..': '..label..' lies inside the window border '..G.Text(r))
 end
end

------------------------------------------------------------------------
-- A. Untouched preferences: the warning, then its No.
------------------------------------------------------------------------
local warning=NexusOverwriteWarning
check(warning and warning:IsShown() and not PopupShown() and not CoachShown(),
 'A: untouched preferences: the first-launch warning is shown first, alone')
local quiet=Quiet()
H.Advance(5.01);warning.no:Click()
check(PopupShown() and not CoachShown() and not warning:IsShown()
 and Plain(Popup().title:GetText())=='Nexus setup',
 'A: the warning\'s No opens this popup as information only, and not the guided setup')
local saved,apart=Saved(),SavedApart()
Surface('A')
check(Popup():GetHeight()==368 and Popup():GetWidth()==420,'A: one button row fits a 420 x 368 popup')
check(Plain(Popup().hint:GetText())=='Information only: this guide saves nothing and never turns Auto ON.',
 'A: its hint says it is information only and never turns Auto ON')
Button('Close'):Click()
check(not PopupShown() and not CoachShown() and Quiet()==quiet and Saved()==saved and rawget(NexusDB,'hasSeenQuickStart')==nil
 and Nexus.GuidedSetup.State().path==nil,
 'A: opening the popup and closing it act, send, save and enable nothing, and choose no route')
check(Nexus.QuickStart.ShowSetup()==true and PopupShown(),'A: Setup information shows it again')
-- Escape, as the client gives it: it hides the popup's listed child.
NexusQuickStartEscape:Hide()
check(not PopupShown() and Saved()==saved,'A: Escape closes it as Close does, and saves nothing')

------------------------------------------------------------------------
-- B. Set up Nexus, and the panel's routes to every window the popup listed.
------------------------------------------------------------------------
local function Counted(owner,key,body)
 local real,n,args=owner[key],0,nil
 owner[key]=function(...) n=n+1;args={...};return true end
 local ok,err=pcall(body)
 owner[key]=real
 assert(ok,err)
 return n,args
end
local function Open() Nexus.QuickStart.ShowSetup();assert(PopupShown(),'fixture: the popup is shown') end
for _=1,40 do H.Advance(.05,.05) end
check(Nexus.StartupStatus().coreReady==true,'B fixture: local start-up finished')
local function PanelRow(list,text)
 for _,row in ipairs(list) do if Plain(row.text or '')==text then return row end end
end
-- Each former entry of the popup, where the panel offers it: the menu, the
-- row, and the call the popup's own button made.
local panel=Nexus.Panel
for _,route in ipairs({
 {'Set up current build','Plan',function() return panel.HubMenuItems('plan') end,'Assign Wishlist...',Nexus.JournalTab,'OpenBuilds'},
 {'Import / Create Wishlist','Plan',function() return panel.HubMenuItems('plan') end,'Wishlist Editor',Nexus.WishlistEditor,'Show'},
 {'Browse Community builds','Explore',function() return panel.HubMenuItems('explore') end,'Build Library',Nexus.CommunityBuilds,'Show'},
 {'Open Leaderboard','Explore',function() return panel.HubMenuItems('explore') end,'Leaderboard',Nexus.Leaderboard,'Show'},
 {'Orbs / Lost Memories','Options > More help and windows',panel.MoreWindowsItems,'Orbs / Lost Memories',Nexus.OrbPanel,'Show'},
 {'Help: Guided setup','Options',function() return panel.MoreMenuItems() end,'Setup / Welcome',Nexus.GuidedSetupUI,'Show'},
 {'Reference','Options > More help and windows',panel.MoreWindowsItems,'Reference (full manual)',Nexus.Help,'Show'},
}) do
 Open()
 local row=PanelRow(route[3](),route[4])
 check(row~=nil and not row.disabled and type(row.func)=='function',
  'B: '..route[1]..' stays on the panel: '..route[2]..' > '..route[4])
 local n=Counted(route[5],route[6],function() row.func() end)
 check(n==1,'B: '..route[2]..' > '..route[4]..' opens its window, once, with the popup open: '..n)
 Popup():Hide()
end
check(Quiet()==quiet and Saved()==saved and rawget(NexusDB,'hasSeenQuickStart')==nil,
 'B: none of those routes acts, sends, saves or records the popup as seen')
-- Set up Nexus: the coach on its setup route, through GuidedSetupUI.ShowSetup.
Open()
local plain
local route=Counted(Nexus.GuidedSetupUI,'ShowSetup',function()
 plain=Counted(Nexus.GuidedSetupUI,'Show',function() Button('Set up Nexus'):Click() end)
end)
check(route==1 and plain==0 and not PopupShown(),'B: Set up Nexus asks the guide for its setup route (ShowSetup), once')
-- A refused coach: it says why, and the popup stays for the retry.
Open()
local realShowSetup=Nexus.GuidedSetupUI.ShowSetup
Nexus.GuidedSetupUI.ShowSetup=function() return false,'warning-open' end
local said={}
local realPrint=print
print=function(...) said[#said+1]=Plain((...)) end
local okClick,errClick=pcall(function() Button('Set up Nexus'):Click() end)
print=realPrint
Nexus.GuidedSetupUI.ShowSetup=realShowSetup
assert(okClick,errClick)
check(PopupShown() and not CoachShown() and #said==1
 and said[1]=='Nexus: Guided setup did not open. Answer the open warning, then open Guided setup again.',
 'B: a refused coach says why and leaves the popup: '..table.concat(said,' / '))
check(Quiet()==quiet and Saved()==saved and Nexus.GuidedSetup.State().path==nil,'B: the refusal chose no route and saved nothing')
-- The real coach.
Button('Set up Nexus'):Click()
local guide=Nexus.GuidedSetup
check(CoachShown() and not PopupShown() and guide.StepId()=='welcome' and guide.State().path=='new',
 'B: Set up Nexus opens the guide\'s Welcome with the setup route chosen: '..tostring(guide.StepId())..' / '..tostring(guide.State().path))
local summary=guide.Summary()
check(Quiet()==quiet and not summary.complete and next(guide.State().skipped or {})==nil
 and rawget(NexusDB,'hasSeenQuickStart')==nil and NexusDB.overwriteWarnings==nil,
 'B: it acts, sends and enables nothing, marks no step and nothing complete, and records neither acknowledgement')
-- What it saved: the place the guide keeps, in this character's row only.
local place=(NexusDB.chars[Nexus.Store.CurrentOwnerKey()] or {}).guidedSetupPlaceV1
check(type(place)=='table' and place.path=='new' and place.step=='welcome' and SavedApart()==apart,
 'B: the one saved change is the place the guide keeps (the setup route, at Welcome), in the row of this character')
Nexus.GuidedSetupUI.Hide()

------------------------------------------------------------------------
-- C. The warning's Yes: the coach is first use; this popup only where the
-- coach cannot be, and then with the same surface.
------------------------------------------------------------------------
FirstLaunch()
warning=NexusOverwriteWarning
check(warning:IsShown() and not PopupShown(),'C: a new untouched profile: the warning again')
H.Advance(5.01);warning.yes:Click()
check(CoachShown() and not PopupShown() and Nexus.GuidedSetup.StepId()=='welcome' and Nexus.GuidedSetup.State().path==nil,
 'C: the warning\'s Yes opens the guided setup coach at Welcome, no route chosen, and not this popup')
check(not Nexus.RecomputeStats().autoEnabled,'C: Auto stays OFF')
FirstLaunch()
warning=NexusOverwriteWarning
-- No coach for first use: the fallback the source keeps.
local firstUse=Nexus.GuidedSetupUI.ShowFirstUse
Nexus.GuidedSetupUI.ShowFirstUse=nil
H.Advance(5.01);warning.yes:Click()
Nexus.GuidedSetupUI.ShowFirstUse=firstUse
check(PopupShown() and not CoachShown() and Plain(Popup().title:GetText())=='Welcome to Nexus',
 'C: without the first-use coach this popup is the first-use window, titled Welcome to Nexus')
Surface('C')
check(Popup():GetHeight()==368 and Popup():GetWidth()==420,'C: the same 420 x 368 popup')
Button('Set up Nexus'):Click()
check(CoachShown() and not PopupShown() and Nexus.GuidedSetup.State().path=='new' and Nexus.GuidedSetup.StepId()=='welcome'
 and not Nexus.RecomputeStats().autoEnabled and not Nexus.GuidedSetup.Summary().complete,
 'C: its Set up Nexus opens the same Welcome with the setup route chosen; Auto OFF, nothing complete')
check(rawget(NexusDB,'hasSeenQuickStart')==true,
 'C: as each of its entry buttons always did, it is the first-time dismissal (the popup is recorded as seen)')
-- Close on the first-use window is the same dismissal.
FirstLaunch()
warning=NexusOverwriteWarning
Nexus.GuidedSetupUI.ShowFirstUse=nil
H.Advance(5.01);warning.yes:Click()
Nexus.GuidedSetupUI.ShowFirstUse=firstUse
Button('Close'):Click()
check(not PopupShown() and not CoachShown() and rawget(NexusDB,'hasSeenQuickStart')==true
 and not Nexus.RecomputeStats().autoEnabled and Nexus.GuidedSetup.State().path==nil,
 'C: Close dismisses the first-use window: recorded as seen, Auto OFF, no route chosen, nothing else opened')

------------------------------------------------------------------------
-- D. The six shipped languages, at the default and the 16 px text model.
-- Every label is the session language's own catalog text, and every text
-- holds all of its lines.
------------------------------------------------------------------------
local ENGLISH={setup='Set up Nexus',close='Close'}
local function Rows(text,width,char)
 local rows=0
 for line in (Plain(text)..'\n'):gmatch('(.-)\n') do rows=rows+G.Rows(line,width,char) end
 return rows
end
local function Language(language,m)
 Launch(language~='enUS' and {settings={uiLanguage=language}} or nil,m)
 local L=Nexus.Localization
 check(L.ActiveLanguage()==language,language..': fixture: the session language')
 for _,presentation in ipairs({
  {name='information only',title='setup.title.information_only',hint='setup.note.information_only',
   open=function() return Nexus.QuickStart.ShowSetup()==true end},
  {name='first use',title='setup.title.welcome',hint='setup.note.reopen_help',
   open=function() Popup():Hide();Nexus.QuickStart.Show();return true end},
 }) do
  local tag=language..' '..m.name..' '..presentation.name
  check(presentation.open() and PopupShown(),tag..': fixture: the popup is shown')
  local w=Popup()
  local buttons=Labelled()
  local setup,close=w.setup,w.close
  check(#buttons==2 and setup:IsShown() and close:IsShown(),tag..': two buttons, Set up Nexus and Close: '..Buttons())
  -- The catalog's own texts, read for this session.
  check(setup:GetText()==L.Text('guide.title.welcome_paths_new_title') and close:GetText()==L.Text('setup.button.close')
   and Plain(w.title:GetText())==Plain(L.Text(presentation.title)) and Plain(w.hint:GetText())==Plain(L.Text(presentation.hint))
   and w.subtitle:GetText()==L.Text('setup.label.welcome_subtitle'),
   tag..': the buttons, the title, the subtitle and the hint are the catalog texts of '..language)
  local body=Plain(w.body:GetText())
  for _,key in ipairs({'setup.body.welcome_existing_build','setup.body.welcome_auto_replace','setup.body.welcome_starting_fresh'}) do
   check(body:find(Plain(L.Text(key)),1,true)~=nil,tag..': the body holds '..key)
  end
  if language=='enUS' then
   check(setup:GetText()==ENGLISH.setup and close:GetText()==ENGLISH.close,tag..': English labels')
   check(w:GetWidth()==420 and w:GetHeight()==368,tag..': English keeps the 420 x 368 design: '..w:GetWidth()..' x '..w:GetHeight())
  else
   check(setup:GetText()~=ENGLISH.setup and close:GetText()~=ENGLISH.close,
    tag..': translated labels: '..setup:GetText()..' | '..close:GetText())
  end
  if language=='ruRU' then
   check(setup:GetText():find('[\208\209]')~=nil and close:GetText():find('[\208\209]')~=nil and body:find('[\208\209]')~=nil,
    tag..': Cyrillic labels and body')
  end
  -- Fit: each button its label, each text every line it wraps to.
  for _,b in ipairs(buttons) do
   check(G.Length(Plain(b:GetText()))*m.char+24<=b:GetWidth(),
    tag..': '..b:GetText()..' fits its button: '..G.Length(Plain(b:GetText()))*m.char+24 ..' > '..b:GetWidth())
  end
  local W,Ht=w:GetWidth(),w:GetHeight()
  check(G.Length(Plain(w.title:GetText()))*m.char<=W-48,tag..': the title fits the window on one line')
  -- English keeps its design, with the subtitle an unsized centred line;
  -- a translated session sizes the subtitle too.
  local english=language=='enUS'
  if english then
   check(G.Length(Plain(w.subtitle:GetText()))*m.char<=W-24,tag..': the subtitle fits the window on one line')
  end
  for name,width in pairs({subtitle=not english and 372 or nil,body=372,sync=372,hint=290}) do
   local text=w[name]
   local need=Rows(text:GetText() or '',width,m.char)*m.line
   check(text:GetWidth()==width and need<=text:GetHeight(),
    tag..': the '..name..' holds every line of its text: '..need..' > '..text:GetHeight()..' at '..text:GetWidth())
  end
  -- Order, and room: nothing overlaps and the window fits the smallest UI.
  local border={11,12,W-12,Ht-11}
  local t,u,b,s,y,h,x=G.Rect(w.title,w),G.Rect(w.subtitle,w),G.Rect(w.body,w),G.Rect(setup,w),G.Rect(w.sync,w),
   G.Rect(w.hint,w),G.Rect(close,w)
  if english then u={u[1],37,u[3],37+m.line} end
  check(u[4]<=b[2] and b[4]<=s[2] and s[4]<=y[2] and y[4]<=h[2] and y[4]<=x[2] and h[3]<=x[1],
   tag..': the subtitle, the body, Set up Nexus, the Sync line, then the hint beside Close, none over another: '
   ..G.Text(u)..' '..G.Text(b)..' '..G.Text(s)..' '..G.Text(y)..' '..G.Text(h)..' '..G.Text(x))
  check(t[2]+m.line<=u[2] or t[4]<=u[2],tag..': the title line ends above the subtitle')
  for label,r in pairs({subtitle=not english and u or nil,body=b,['Set up Nexus']=s,['Sync line']=y,hint=h,Close=x}) do
   check(G.Inside(r,border),tag..': '..label..' lies inside the window border '..G.Text(r)..' in '..W..' x '..Ht)
  end
  check(W<=1024 and Ht/2+55<=384,tag..': the window fits the smallest UI at its offset: '..W..' x '..Ht)
  print('OBSERVED',tag,W..' x '..Ht,'subtitle='..w.subtitle:GetHeight(),'body='..w.body:GetHeight(),
   'sync='..w.sync:GetHeight(),'hint='..w.hint:GetHeight())
 end
end
for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 for _,m in ipairs({G.MODELS.default,G.MODELS.px16}) do Language(language,m) end
end
-- The largest supported font scale: English keeps its 368 px design
-- (quickstart_layout_fit pins it there); a translated popup grows no taller
-- than the smallest UI shows at its offset, and its controls keep their order.
for _,language in ipairs({'enUS','ruRU'}) do
 Launch(language~='enUS' and {settings={uiLanguage=language}} or nil,G.MODELS.double)
 Nexus.QuickStart.ShowSetup()
 local w=Popup()
 local s,y,h,x=G.Rect(w.setup,w),G.Rect(w.sync,w),G.Rect(w.hint,w),G.Rect(w.close,w)
 if language=='enUS' then
  check(w:GetHeight()==368,'enUS 2.0 scale: the English popup keeps its 368 px height: '..w:GetHeight())
 else
  check(w:GetHeight()==658 and w:GetHeight()/2+55<=384,language..' 2.0 scale: the popup stops at the smallest UI: '..w:GetHeight())
 end
 check(G.Rect(w.body,w)[4]<=s[2] and s[4]<=y[2] and y[4]<=h[2] and y[4]<=x[2],
  language..' 2.0 scale: the body, Set up Nexus, the Sync line and the bottom row keep their order')
end
print('PASS quickstart_primary_setup (design A: Set up Nexus and Close, no menu, no Reference; six languages fit; native look NOT RUN) checks='..checks)
