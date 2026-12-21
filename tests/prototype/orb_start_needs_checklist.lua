-- Nexus: tests/prototype/orb_start_needs_checklist.lua
-- The Orb window's Run controls page lists what Start needs, and its empty
-- Run history page says what it lists (accepted menu design, Orbs option A,
-- 2026-12-14).
--
-- TRACE at 9e042547. With Start dimmed, the Run controls page gave one reason
-- on the "Start:" line; the other things Start needs were not listed. The
-- empty Run history page said that a run started with Start is not recorded
-- there, and not what the page does list or where that run's state is shown.
--
-- EXPECT (fails at 9e042547: the window has no checklist and no scope note):
--   * "Start needs" has three rows: a ready Wishlist assigned to the active
--     Saved Build, at least 1 confirmed Orb, at least 1 safe surplus copy.
--     Each row has a mark and its state in words: met, missing, or not
--     checked yet, as the window's own display read shows it.
--   * The empty Run history page says, in the place of its rows, what the
--     page lists and that the Run controls page and the Mini panel show the
--     state of a run started with Start. A page that lists a run does not.
--   * In each of the seven languages the rows and the note are that
--     language's catalog text, the note names that language's Start, Run
--     controls and Mini panel labels, and every row holds its whole text
--     between the balance line and the Start row (two font models).
-- GUARD:
--   * The checklist gates nothing: in every case Start is offered exactly
--     when OrbAuto.CanStart says so, including with a row missing (an open
--     Orb offer) and with a row not checked (excluded sources).
--   * Start and Stop act as before; My Builds, Help, Reference, Mini panel
--     and Close stay; opening and reading spend and send nothing.
--   * The history page adds no row for a Start/Stop run.
-- Synthetic services only; no game client. Offline: modelled text widths.
-- Native fit, the three mark textures in the 3.3.5a client and the wording
-- quality of the six draft translations are not checked here.
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local MARKS={met='Interface\\RaidFrame\\ReadyCheck-Ready',missing='Interface\\RaidFrame\\ReadyCheck-NotReady',
 unchecked='Interface\\RaidFrame\\ReadyCheck-Waiting'}
local WORDS={met='Met',missing='Missing',unchecked='Not checked yet',
 waits='Not checked yet: this is checked once a ready Wishlist is assigned.'}
local LABELS={'A ready Wishlist assigned to the active Saved Build','At least 1 confirmed Orb','At least 1 safe surplus copy'}
local SCOPE='This page lists recorded Orb operations of the current run and the one before it. '
 ..'For a run started with Start, the Run controls page and the Mini panel show its state and how it ended.'
local NEW_KEYS={'orb.heading.start_needs','orb.label.need_wishlist','orb.label.need_orb','orb.label.need_source',
 'orb.status.need_met','orb.status.need_missing','orb.status.need_source_waits','orb.body.history_scope'}

local function Fresh(language)
 for _,name in ipairs({'NexusOrbRuntime','NexusOrbAuto'}) do
  local f=_G[name]
  if f then f:SetScript('OnUpdate',nil);f:SetScript('OnEvent',nil);f:Hide() end
 end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 return dofile('tests/prototype/orbs_support.lua')
end
local function Open(H)
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 return NexusOrbPanel
end
local function Offered(button) local on=button:IsEnabled();return on==1 or on==true end
-- The three rows as shown: the state each mark stands for and each state's words.
local function Rows(f)
 local out={}
 for i,row in ipairs(f.needs.rows) do
  local state
  for name,texture in pairs(MARKS) do if row.mark:GetTexture()==texture then state=name end end
  out[i]={label=row.label:GetText(),said=row.state:GetText(),mark=state}
 end
 return out
end
-- One case: the checklist shown, and Start offered exactly as CanStart says.
local function Case(tag,H,expect)
 local f=Open(H)
 check(f.needs:IsShown() and f.needs.heading:GetText()=='Start needs',tag..': the checklist is shown under its heading',f.needs.heading:GetText())
 local rows=Rows(f)
 for i,want in ipairs(expect) do
  local mark=want=='waits' and 'unchecked' or want
  check(rows[i].label==LABELS[i],tag..': row '..i..' names its need',rows[i].label)
  check(rows[i].mark==mark,tag..': row '..i..' is marked '..mark,rows[i].mark)
  check(rows[i].said==WORDS[want],tag..': row '..i..' says its state in words',rows[i].said)
 end
 local can=Nexus.OrbAuto.CanStart()
 check(Offered(f.start)==(can==true),tag..': Start is offered exactly as CanStart says',tostring(can))
 for _,name in ipairs({'assigned','help','reference','miniPanel','closeButton','stop','runTab','historyTab'}) do
  check(f[name]:IsShown(),tag..': '..name..' stays on the page')
 end
 check(H.Count('orb-spend')==0 and H.O.requests==0,tag..': opening and reading spends and requests nothing')
 return f,can
end

-- 1. Cannot start yet: no Wishlist, no Orb.
do
 local H=Fresh();H.O.charges=0
 local f,can=Case('blocked',H,{'missing','missing','waits'})
 check(can~=true and not Offered(f.start),'blocked: Start is not offered')
 check(Offered(f.assigned),'blocked: My Builds is offered, as before')
end

-- 2. Ready to start, then Start and Stop as before.
do
 local H=Fresh();H.OrbPlan()
 local f,can=Case('ready',H,{'met','met','met'})
 check(can==true and Offered(f.start) and not Offered(f.stop),'ready: Start is offered and Stop is not')
 f.start:Click();H.Advance(.3)
 check(Nexus.OrbAuto.Active()==true and H.Count('orb-spend')==1,'ready: Start starts the run, which spends one Orb',H.Count('orb-spend'))
 check(not Offered(f.start) and Offered(f.stop),'running: Stop is offered and Start is not')
 check(f.needs:IsShown(),'running: the checklist stays')
 f.stop:Click();H.Advance(.3)
 check(Nexus.OrbAuto.Active()==false and H.Count('orb-spend')==1,'Stop ends the run and nothing more is spent',H.Count('orb-spend'))
end

-- 3. A balance the game has not reported is not checked, and is not "missing".
-- The Orb state is not readable then, so the surplus copies are not counted.
do
 local H=Fresh();H.OrbPlan();H.O.known=false
 Case('balance unknown',H,{'met','unchecked','unchecked'})
end

-- 4. A confirmed balance of 0, and no surplus copy.
do
 local H=Fresh();H.OrbPlan();H.O.charges=0
 Case('no Orb',H,{'met','missing','met'})
 H=Fresh();H.OrbPlan()
 H.granted={};H.Notify();H.A.Poll()
 local f,can=Case('no surplus copy',H,{'met','met','missing'})
 check(can~=true and not Offered(f.start),'no surplus copy: Start is not offered')
end

-- 5. Not a gate, one way: Start is offered with a row missing. An open Orb
-- offer is answered without another Orb.
do
 local H=Fresh();H.OrbPlan()
 H.O.charges=0;H.O.offer=true
 H.Board({{spellId=410002,quality=2},{spellId=410003,quality=0},{spellId=410004,quality=3}})
 local f,can=Case('open offer',H,{'met','missing','met'})
 check(can==true and Offered(f.start),'open offer: Start is offered although the Orb row is missing')
end

-- 6. Not a gate, the other way: sources excluded for the earlier runtime
-- leave the window's count at 0, which Start does not use. The row is not
-- checked, not "missing", and Start is offered.
do
 local H=Fresh();H.OrbPlan()
 assert(H.M.Exclude('410001:1',true));assert(H.M.Exclude('410003:0',true))
 check(H.M.Status(false).sourceCount==0,'excluded: setup: the window counts no source')
 local f,can=Case('excluded',H,{'met','met','unchecked'})
 check(can==true and Offered(f.start),'excluded: Start is offered')
end

-- 7. The words are said again on each refresh (a window left open while the
-- session's language is set shows it from its next refresh).
do
 local H=Fresh();H.OrbPlan()
 local f=Open(H)
 local L=Nexus.Localization
 local text=L.Text
 L.Text=function(key,...) if key=='orb.heading.start_needs' then return 'HEADING NOW','pack' end return text(key,...) end
 Nexus.OrbPanel.Refresh()
 check(f.needs.heading:GetText()=='HEADING NOW','the heading is resolved again on a refresh',f.needs.heading:GetText())
 L.Text=text
end

-- 8. Run history. Empty: the scope note in the rows' place, under the header
-- that was there. A Start/Stop run adds no row. A listed run: no note.
do
 local EMPTY='No run is listed here for this session. A run started with Start is not recorded on this page.'
 local H=Fresh();H.OrbPlan()
 local f=Open(H)
 check(f.needs:IsShown(),'history: setup: the checklist is on the run page')
 f.historyTab:Click();H.Advance(.6)
 local log=NexusOrbRunLog
 check(log:IsShown() and log.scope:GetText()==SCOPE,'empty history: the scope note is shown',log.scope:GetText())
 check((log.header._nexusFullText or log.header:GetText())==EMPTY,'empty history: the header sentence is kept')
 check(not f.needs:IsShown(),'history page: the checklist and its marks are hidden with the run page')
 for i,row in ipairs(log.rows) do check(not row:IsShown(),'empty history: row '..i..' is not shown') end
 f.runTab:Click();H.Advance(.3)
 check(f.needs:IsShown(),'back on Run controls: the checklist is shown again')
 f.start:Click();H.Advance(.5)
 H.O.offer=true;H.Board({{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}});H.Advance(.5)
 check(H.Count('orb-spend')==1 and H.Count('take')==1,'history: setup: a Start run spent one Orb and chose one Echo')
 Nexus.OrbAuto.Stop()
 f.historyTab:Click();H.Advance(.6)
 check(Nexus.OrbRuntime.RunLog('current',1,8).runId==nil,'history: a Start run is still not recorded: no row is made up')
 check(log.scope:GetText()==SCOPE,'history after a Start run: the scope note still says where its state is')
 for i,row in ipairs(log.rows) do check(not row:IsShown(),'history after a Start run: row '..i..' is not shown') end
 -- A run the earlier runtime recorded is listed, and the note leaves.
 H=Fresh();H.OrbPlan()
 assert(H.M.Start(3));assert(H.M.Stop())
 check(Nexus.OrbRuntime.RunLog('current',1,8).runId~=nil,'history: setup: a recorded run is listed')
 f=Open(H);f.historyTab:Click();H.Advance(.6)
 check(NexusOrbRunLog.scope:GetText()=='','listed run: no scope note over its rows',NexusOrbRunLog.scope:GetText())
end

-- 9. Each language, two font models: catalog text, the labels the note
-- names, and whole rows in order between the balance line and the Start row.
local english={}
for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 for _,model in ipairs({G.MODELS.default,G.MODELS.px16}) do
  local H=Fresh(language);G.UseFont(model);H.OrbPlan()
  local tag=(language or 'enUS')..' '..model.name
  local L=Nexus.Localization
  local said={}
  for _,key in ipairs(NEW_KEYS) do
   local text,source=L.Text(key)
   said[key]=text
   check(type(text)=='string' and text~='' and source~='unavailable',tag..': '..key..' is in the catalog',source)
   if not language then english[key]=text
   else check(text~=english[key],tag..': '..key..' is not the English',text) end
  end
  local f=Open(H)
  check(f.needs.heading:GetText()==said['orb.heading.start_needs'],tag..': the heading is the catalog text')
  local rows=Rows(f)
  for i,key in ipairs({'orb.label.need_wishlist','orb.label.need_orb','orb.label.need_source'}) do
   check(rows[i].label==said[key] and rows[i].said==said['orb.status.need_met'],tag..': row '..i..' is the catalog text',rows[i].label)
  end
  check(said['orb.status.need_source_waits']:find(L.Text('orb.status.continue_state_unchecked'),1,true)==1,
   tag..': the waiting line begins with the words the other rows show')
  for _,label in ipairs({'orb.button.start','orb.tab.run_controls','orb.button.mini_panel'}) do
   check(said['orb.body.history_scope']:find(L.Text(label),1,true)~=nil,tag..': the scope note names '..label,L.Text(label))
  end
  -- Geometry: the band sits under the balance and over the Start row, inside
  -- the window; each text is whole, and the texts follow each other.
  local window={0,0,f:GetWidth(),f:GetHeight()}
  local band=G.Rect(f.needs,f)
  check(G.Inside(band,window),tag..': the checklist is inside the window',G.Text(band))
  check(G.Rect(f.balance,f)[4]<=band[2],tag..': the checklist starts under the balance line')
  check(band[4]<=G.Rect(f.start,f)[2],tag..': the Start row is under the checklist')
  local texts={f.needs.heading}
  for _,row in ipairs(f.needs.rows) do
   texts[#texts+1]=row.label;texts[#texts+1]=row.state
   local mark,label=G.Rect(row.mark,f),G.Rect(row.label,f)
   check(mark[2]==label[2] and mark[3]<=label[1],tag..': a mark sits left of its row',G.Text(mark))
  end
  for i,fs in ipairs(texts) do
   local rect=G.Rect(fs,f)
   check(fs:GetHeight()>=fs:GetStringHeight(),tag..': text '..i..' is whole',fs:GetHeight()..' < '..fs:GetStringHeight())
   check(G.Inside(rect,band,.5),tag..': text '..i..' is inside the checklist',G.Text(rect))
   if texts[i+1] then check(rect[4]<=G.Rect(texts[i+1],f)[2],tag..': text '..i..' ends before the next') end
  end
  -- The waiting line, the longest state, is whole too (no Wishlist).
  H=Fresh(language);G.UseFont(model)
  f=Open(H)
  local waits=f.needs.rows[3].state
  check(waits:GetText()==said['orb.status.need_source_waits'],tag..': the waiting line is the catalog text',waits:GetText())
  check(waits:GetHeight()>=waits:GetStringHeight(),tag..': the waiting line is whole',waits:GetHeight()..' < '..waits:GetStringHeight())
  check(G.Rect(f.needs,f)[4]<=G.Rect(f.start,f)[2],tag..': the Start row is under the checklist with no Wishlist')
  -- The scope note is whole in the rows' place, above the details.
  f.historyTab:Click();H.Advance(.6)
  local scope=NexusOrbRunLog.scope
  check(scope:GetText()==said['orb.body.history_scope'],tag..': the scope note is the catalog text')
  check(scope:GetHeight()>=scope:GetStringHeight(),tag..': the scope note is whole',scope:GetHeight()..' < '..scope:GetStringHeight())
  check(G.Rect(scope,NexusOrbRunLog)[4]<=-Nexus.OrbPanel.LOG_BANDS.details.y,tag..': the scope note ends above the details')
 end
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('orb_start_needs_checklist: '..#failures..' failure(s) of '..checks..' checks')
end
print('orb_start_needs_checklist: ok ('..checks..' checks)')
