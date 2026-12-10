-- The Orb window has two run controls, Start and Stop. Three texts still told
-- the player to use Continue, which that window hides, and the Run history
-- page said "No run has been started in this session." after a Start/Stop
-- run that spent an Orb and chose an Echo.
--
-- EXPECT: for a restored record whose spend was observed and that has no
--   recorded choice and no open offer, the window's "What you can do" line
--   and the refusal of a loadout or lock change name Start, the control that
--   is shown, and not Continue; a Start does what they say (the record is
--   kept as history and holds no change after the run); the empty Run history
--   page says that runs started with Start are not listed there. In each of
--   the six languages those texts name that language's own Start label and
--   not its Continue label.
-- GUARD: the wording releases nothing: the record holds the change until the
--   Start, a record still waiting for its result holds and is not told to
--   Start, no control is added, and nothing is spent or sent by reading.
-- Synthetic services only; no game client. Wording quality, fit and glyphs in
-- the 3.3.5a client are native and human evidence this does not give.
local S=dofile('tests/prototype/orb_loadout_hold_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end
local function Lines(text) local out={};for l in (tostring(text)..'\n'):gmatch('(.-)\n') do out[#out+1]=l end;return out end
local function StatusLines(f) return Lines(f.status._nexusFullText or f.status:GetText()) end
local function Restored(R)local v=R.ReasonView();return type(v)=='table' and v.pending and v.restored end

local ACTION='What you can do: start a new run with Start when it is available. The new run keeps this record as history.'
local EMPTY_HISTORY='No run is listed here for this session. A run started with Start is not recorded on this page.'
local HOLD='Saved Build, lock and Wishlist upload changes can wait until it settles'
local HEADLINE='Previous result is unresolved: '..HOLD..'.'
local HEADLINE_START='Previous result is unresolved: '..HOLD..' or a new run started with Start keeps it as history.'

-- A restored record: its spend observed with its offer, no recorded choice,
-- and no Orb offer open after the reload.
local function Setup()
 local H,R,A,O=S.Fresh();H.OrbPlan()
 assert(R.Start(3));assert(R.Stop());H.Offer()
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 assert(Restored(R),'setup: restored record')
 return H,R,A,O
end

-- 1. The window and the refusal name the control that is shown.
do
 local H,R,A,O=Setup()
 local M=Nexus.OrbAuto
 local spends,requests=H.Count('orb-spend'),O.requests
 check(R.ContinueView().eligible==true,'setup: the record is in the class the instruction is for')
 check(R.BlocksOrdinary()==true,'guard: the record holds loadout, lock and upload changes')
 for name,call in pairs({lock=function()return A.LockPerk(410002)end,activate=function()return A.Activate(1)end}) do
  local ok,why=call()
  check(ok==false and type(why)=='string' and why:find('This change is blocked',1,true)==1,name..': refused by the record: '..tostring(why))
  check(why:find('Continue',1,true)==nil,name..': the refusal does not name Continue: '..why)
  check(why:find('with Start in /nexus orbs',1,true)~=nil and why:find('keeps the record as history',1,true)~=nil,
   name..': the refusal names Start and what it does: '..why)
  check(why:find('if this record retains an observation of this spend and has no usable recorded choice, and no offer is open',1,true)~=nil
   or why:find('If this record retains an observation of this spend and has no usable recorded choice, and no offer is open',1,true)~=nil,
   name..': the refusal keeps its condition: '..why)
 end
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 local f=NexusOrbPanel
 check(f.cont:IsShown()==false and f.start:IsShown() and f.start:IsEnabled()==true and f.stop:IsShown(),
  'guard: the window shows Start and Stop, and no Continue')
 local lines=StatusLines(f)
 check(lines[2]==ACTION,'the action line names Start: '..tostring(lines[2]))
 check(tostring(lines[2]):find('Continue',1,true)==nil,'the action line does not name Continue: '..tostring(lines[2]))
 check(H.Count('orb-spend')==spends and O.requests==requests and R.BlocksOrdinary()==true,
  'guard: reading the refusal and the window spends, sends and releases nothing')
 -- The instruction is true: a Start keeps the record, and after the run it holds no change.
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 ProjectEbonhold.OrbService.RerollOffer=function() return true end
 check(M.Start()==true,'Start begins a new run with the record in place')
 H.Advance(.5);M.Stop()
 O.offer=false;H.perks.currentChoice=nil;H.Notify();A.Poll();H.Advance(.5)
 check(S.Receipt()~=nil,'the record is kept')
 check(R.BlocksOrdinary()==false,'after the run the record holds no change')
end

-- 2. No Orbs: Start is not available, and the line does not claim it is.
do
 local H,R,A,O=Setup()
 O.charges=0;S.Pass(H,R,A)
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 local f=NexusOrbPanel
 check(f.start:IsEnabled()==false and f.cont:IsShown()==false,'no Orbs: Start is disabled and Continue is not shown')
 local line=StatusLines(f)[2]
 check(line==ACTION and line:find('when it is available',1,true)~=nil,'no Orbs: the action line is conditional on Start: '..tostring(line))
end

-- 3. A record whose choice was sent and whose result is outstanding is not
-- told to Start, and holds as before.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));H.Offer();H.Advance(.5)
 assert(S.Receipt().choiceMayHaveBeenSent==true,'setup: the choice was sent')
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A)
 assert(Restored(R),'setup: restored record')
 check(R.ContinueView().eligible~=true and R.BlocksOrdinaryChange()==true,'owed result: the record holds and is outside the class')
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 local line=StatusLines(NexusOrbPanel)[2]
 check(tostring(line):find('What you can do:',1,true)==1 and tostring(line):find('Start',1,true)==nil,
  'owed result: the action line does not send the player to Start: '..tostring(line))
 check(R.BlocksOrdinary()==true and S.Receipt()~=nil,'owed result: opening the window releases nothing')
 -- The refusal is one sentence for every restored record: it names Start only
 -- under the condition this record does not meet.
 local ok,why=A.LockPerk(410003)
 check(ok==false and type(why)=='string'
  and why:find('or, if this record retains an observation of this spend and has no usable recorded choice, and no offer is open, when you start a new run with Start',1,true)~=nil,
  'owed result: the refusal names Start only under its condition: '..tostring(why))
end

-- 3b. A run started with Start is ON with none of its requests in flight: the
-- change waits on the run, and the refusal does not say to start a run.
do
 local H,R,A,O=Setup()
 local M=Nexus.OrbAuto
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 assert(M.Start());H.Advance(.3)
 H.perks.currentChoice={};H.perks.pendingBanishIndex=1
 H.Advance(.5)
 check(M.Status().on==true and M.Status().inflight==nil,'run ON: setup: the run is ON with nothing of its own in flight')
 H.Advance(4)
 local ok,why=A.LockPerk(410002)
 check(ok==false and why=='This change is paused: Orb refinement owns the current action.',
  'run ON: the refusal is the sentence of the run: '..tostring(why))
 check(tostring(why):find('start a new run',1,true)==nil,'run ON: the refusal does not say to start a run')
 M.Stop()
end

-- 4. Run history after a Start/Stop run that spent an Orb and chose an Echo.
do
 local HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 local H=dofile('tests/prototype/orbs_support.lua')
 local O,A=H.O,H.A
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 local M=Nexus.OrbAuto
 assert(M.Start());H.Advance(.5)
 O.offer=true;H.Board(HIT);H.Advance(.5)
 check(H.Count('orb-spend')==1 and H.Count('take')==1,'setup: the run spent one Orb and chose one Echo')
 local header=Nexus.OrbHistory.Header(Nexus.OrbRuntime.RunLog('current',1,8))
 check(header.empty==true,'setup: the history page has no run to list')
 check(header.status==EMPTY_HISTORY,'the empty history states what the page does not list: '..tostring(header.status))
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 NexusOrbPanel.historyTab:Click();H.Advance(.6)
 local shown
 for name,frame in pairs(_G) do
  if type(name)=='string' and name:find('^NexusOrb') and type(frame)=='table' and type(frame.header)=='table' and frame.header.GetText then
   shown=frame.header._nexusFullText or frame.header:GetText()
  end
 end
 check(shown==EMPTY_HISTORY,'the history page shows that sentence: '..tostring(shown))
 check(tostring(shown):find('No run has been started',1,true)==nil,'and no longer says no run was started')
end

-- 5. Each language: its own Start label, not its Continue label, and not the English.
local ENGLISH,ENGLISH_QUIET={},{}
for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 dofile('tests/prototype/orbs_support.lua')
 local L=Nexus.Localization
 local start,continue=L.Text('orb.button.start'),L.Text('orb.button.continue_confirm')
 local texts={
  action=L.Text('orb.status.action_continue'),
  observes=L.Format('orb.runtime.blocked_observes_after_reload',{subject='X'}),
  cannot=L.Format('orb.runtime.blocked_cannot_confirm',{subject='X'}),
  history=L.Text('orb.status.history_none_started'),
  headline=L.Text('orb.status.headline_recovery_continue'),
  paused=L.Text('orb.status.headline_paused_continue'),
  exit=L.Text('orb.runtime.no_exit'),
  exits=L.Text('orb.recovery.offer_open_proposed_exits'),
  attribution=L.Text('orb.recovery.attribution'),
  unattributed=L.Format('orb.runtime.blocked_unattributable_next',{subject='X',next_step='Y'}),
  unobserved=L.Text('orb.runtime.unobserved'),
 }
 -- The two texts for a gain that cannot be attributed end with the sentence
 -- that closes the no-exit text, in every language.
 local label=language or 'English'
 local own=texts.exit:match('%. ([^.]+%.)$')
 check(own~=nil,label..': setup: the no-exit text ends with its closing sentence')
 for _,name in ipairs({'attribution','unattributed'}) do
  check(texts[name]:sub(-#own)==own,label..' '..name..': ends "'..own..'": '..texts[name])
 end
 -- The unobserved sentence names Start twice: the new run, and the list of
 -- what cannot reconstruct the missing history.
 local _,starts=texts.unobserved:gsub(start:gsub('%p','%%%0'),'')
 check(starts==2,label..' unobserved: names Start for the new run and in the list: '..texts.unobserved)
 -- Its sentence about the new run closes as the no-exit text does before
 -- its own closing sentence ("... record as history and ends this block."),
 -- in the words of the same language. Without the clause the two share
 -- only the full stop.
 local body,shared=texts.exit:sub(1,-#own-2),0
 for sentence in texts.unobserved:gmatch('[^.]+%.') do
  local n=0
  while n<#sentence and n<#body and sentence:byte(-n-1)==body:byte(-n-1) do n=n+1 end
  if n>shared then shared=n end
 end
 check(shared>=20,label..' unobserved: the new run ends the block in the words of the no-exit text ('..shared..' closing bytes shared): '..texts.unobserved)
 -- Texts that name no control: the record is not told to Start by them.
 local quiet={
  headline=L.Text('orb.status.headline_recovery'),
  paused=L.Text('orb.status.headline_paused'),
  unobservable=L.Text('orb.recovery.unobservable'),
  route=L.Text('orb.recovery.offer_open_proposed_route'),
 }
 if not language then
  ENGLISH=texts;ENGLISH_QUIET=quiet
  check(texts.action==ACTION and texts.history==EMPTY_HISTORY,'English: the catalog holds the sentences the window shows')
  check(texts.headline==HEADLINE_START and quiet.headline==HEADLINE,'English: the catalog holds the first lines the window shows')
  for _,name in ipairs({'attribution','unattributed','unobserved'}) do
   check(texts[name]:find('new run started with Start',1,true)~=nil and texts[name]:find('Continue',1,true)==nil,
    'English '..name..': names Start, the control the window shows, and no Continue: '..texts[name])
  end
  check(own=='Nexus starts no run by itself.','English: the closing sentence: '..tostring(own))
  check(texts.attribution:find(' After a reload, a new run started with Start keeps this record as history. '..own,1,true)~=nil,
   'English attribution: the closing sentences: '..texts.attribution)
  check(texts.unobserved:find('A new run started with Start keeps this record as history and ends this block.',1,true)~=nil,
   'English unobserved: the new run ends the block: '..texts.unobserved)
  for name,text in pairs(quiet) do
   check(text:find('Continue',1,true)==nil and text:find('Start',1,true)==nil,'English '..name..': names no control: '..text)
  end
 else
  for name,text in pairs(quiet) do
   check(type(text)=='string' and text~='' and text~=ENGLISH_QUIET[name],language..' '..name..': the pack has its own text')
   check(text:find(continue,1,true)==nil and text:find(start,1,true)==nil,language..' '..name..': names no control: '..text)
  end
  check(L.ActiveLanguage()==language,language..': the session language is active')
  for name,text in pairs(texts) do
   check(type(text)=='string' and text~='' and text~=ENGLISH[name],language..' '..name..': the pack has its own text')
   check(text:find(start,1,true)~=nil,language..' '..name..': names this language\'s Start ('..start..'): '..text)
   check(text:find(continue,1,true)==nil,language..' '..name..': does not name this language\'s Continue ('..continue..'): '..text)
  end
 end
end

-- 6. A restored record whose observed gain cannot be attributed, with a run
-- started with Start ON and nothing of its own in flight: the change waits on
-- the run, and the refusal does not send the player to the hidden Continue.
do
 local RS=dofile('tests/prototype/orb_recovery_support.lua');local W=RS.S
 local key='500001:1'
 local H,R,A=W.World(W.Shape(),{slot=101,known=true,latch=false,charges=49,open=false,gain=key,choice=key})
 R=RS.Reload(H,function(row,state)
  for _,r in ipairs({row,state}) do r.attributionAmbiguous=true;r.selectionStamp=0;r.beforeStamp=0 end
 end)
 W.Pass(H,R,A,1);H.granted=H.Clone(H.granted);H.Notify();A.Poll();H.Advance(.5)
 local idle=tostring(R.BlockReason('This change'))
 check(R.ReasonView().restored and idle:find('cannot be attributed to this action',1,true)~=nil,
  'unattributed gain: setup: with no run the refusal is the record sentence: '..idle)
 A.SetFirstLoadoutWishlistIdentity('Wording',{{spellId=500009,quality=3,stacks=1}});W.Pass(H,R,A,1)
 local M=Nexus.OrbAuto
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 assert(M.Start());H.Advance(.3)
 H.perks.currentChoice={};H.perks.pendingBanishIndex=1
 H.Advance(.5)
 check(M.Status().on==true and M.Status().inflight==nil,'unattributed gain: setup: the run is ON with nothing of its own in flight')
 H.playerLevel=80;H.Advance(4)
 local locks=H.Count('lock')
 local ok,why=A.LockPerk(500002)
 check(ok==false and H.Count('lock')==locks and why=='This change is paused: Orb refinement owns the current action.',
  'unattributed gain: with the run ON the refusal is the sentence of the run: '..tostring(why))
 check(tostring(why):find('Continue',1,true)==nil,'unattributed gain: the refusal does not name Continue')
 M.Stop()
end

-- 7. The first line says what the record can hold and nothing else: with the
-- record in place a Start can start, so the line does not say a new Orb run
-- or ordinary rolling waits; and no line names a control the window hides.
local function Window(H)
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 local f=NexusOrbPanel;local lines=StatusLines(f);f:Hide()
 return lines,table.concat(lines,' ')
end
do
 local H,R,A,O=Setup()
 local spends,requests=H.Count('orb-spend'),O.requests
 local lines,all=Window(H)
 check(lines[1]==HEADLINE_START,'class record: the first line: '..tostring(lines[1]))
 check(Nexus.OrbAuto.CanStart()==true and R.BlocksOrdinary()==true,
  'class record: what the first line says is so: a Start can start and a change waits')
 check(all:find('no new Orb run',1,true)==nil and all:find('ordinary roll',1,true)==nil,
  'class record: no line says a new Orb run or ordinary rolling waits: '..all)
 check(all:find('Continue',1,true)==nil,'class record: no line names Continue: '..all)
 -- No Orbs: nothing links the record to a result.
 O.charges=0;S.Pass(H,R,A)
 lines,all=Window(H)
 check(R.RecoveryView().recovery=='UNOBSERVABLE','no result: setup: the record cannot be linked to a result')
 check(all:find('The record and its spending exposure are kept. Nothing is retried, refunded or deleted.',1,true)~=nil
  and all:find('block on new Orb runs',1,true)==nil,'no result: the details claim no block on new Orb runs: '..all)
 check(all:find('a new run started with Start in /nexus orbs keeps the record as history and ends this block. Nexus starts no run by itself.',1,true)~=nil,
  'no result: the details name the Start exit under its condition: '..all)
 -- This record holds no change: the gate itself keeps it as history at the
 -- next one. The details must not say that Nexus does not clear it.
 check(R.BlocksOrdinaryChange()==false and all:find('does not clear it',1,true)==nil,
  'no result: a record the gate itself keeps as history is not said to be cleared by nobody: '..all)
 check(all:find('Continue',1,true)==nil,'no result: no line names Continue: '..all)
 check(H.Count('orb-spend')==spends and O.requests==requests and R.BlocksOrdinary()==true,
  'guard: reading the window spends, sends and releases nothing')
end
-- A record whose choice was sent and whose result is owed.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));H.Offer();H.Advance(.5)
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A)
 assert(Restored(R) and R.RecoveryView().recovery=='WAIT_RESULT','setup: restored record waiting for its result')
 local lines,all=Window(H)
 check(lines[1]==HEADLINE,'owed result: the first line: '..tostring(lines[1]))
 check(lines[2]=='What you can do: follow the details below.','owed result: the action line names no hidden control: '..tostring(lines[2]))
 check(all:find('Why blocked',1,true)==nil and all:find('Continue',1,true)==nil and all:find('Start',1,true)==nil,
  'owed result: no line names a hidden control, and the record is not told to Start: '..all)
 check(R.BlocksOrdinaryChange()==true,'owed result: guard: the record still holds a change')
end

-- 8. The two records whose texts named the hidden Continue. A Start can
-- start with either in place, so the details and the refusal name Start, and
-- a Start does what they say: the record is history, its saved copy is
-- unchanged, and the change goes through.
local function Flat(v)
 if type(v)~='table' then return tostring(v) end
 local keys={};for k in pairs(v) do keys[#keys+1]=tostring(k) end;table.sort(keys)
 local out={};for _,k in ipairs(keys) do local raw=v[k];if raw==nil then raw=v[tonumber(k)] end;out[#out+1]=k..'='..Flat(raw) end
 return '{'..table.concat(out,',')..'}'
end
local function StartIsTheExit(label,RS,H,R,A,details,refusal)
 local W=RS.S
 local lines,all=Window(H)
 check(all:find('Continue',1,true)==nil,label..': no line of the window names Continue: '..all)
 check(all:find(details,1,true)~=nil,label..': the details name Start: '..all)
 local locks=H.Count('lock')
 local ok,why=A.LockPerk(500002)
 check(ok==false and H.Count('lock')==locks,label..': setup: the record holds a lock')
 check(tostring(why):find('Continue',1,true)==nil and tostring(why):find(refusal,1,true)~=nil,
  label..': the refusal names Start and no Continue: '..tostring(why))
 A.SetFirstLoadoutWishlistIdentity('Wording',{{spellId=500009,quality=3,stacks=1}});W.Pass(H,R,A,1)
 check(Nexus.OrbAuto.CanStart()==true,label..': a Start can start')
 local saved=Flat(RS.Saved())
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 assert(Nexus.OrbAuto.Start());H.Advance(.3);Nexus.OrbAuto.Stop();H.Advance(.5)
 check(R.BlocksOrdinary()==false and Flat(RS.Saved())==saved,
  label..': after that Start the record is history and its saved copy is unchanged')
 H.playerLevel=80;H.Advance(4)
 check(A.LockPerk(500002)==true and H.Count('lock')==locks+1,label..': and the lock is sent')
end
do
 local RS=dofile('tests/prototype/orb_recovery_support.lua');local W=RS.S
 local key='500001:1'
 local H,R,A=W.World(W.Shape(),{slot=101,known=true,latch=false,charges=49,open=false,gain=key,choice=key})
 R=RS.Reload(H,function(row,state)
  for _,r in ipairs({row,state}) do r.attributionAmbiguous=true;r.selectionStamp=0;r.beforeStamp=0 end
 end)
 W.Pass(H,R,A,1);H.granted=H.Clone(H.granted);H.Notify();A.Poll();H.Advance(.5)
 StartIsTheExit('unattributed gain',RS,H,R,A,
  'After a reload, a new run started with Start keeps this record as history. Nexus starts no run by itself.',
  'Open /nexus orbs: after a reload, a new run started with Start keeps the record as history and ends this block.')
end
do
 local RS=dofile('tests/prototype/orb_recovery_support.lua');local W=RS.S
 local H,R,A=RS.Class({latch=false,edit=function(row,state)row.spendConfirmed=false;state.spendConfirmed=false end})
 W.Pass(H,R,A,1)
 H.granted[H.names[500001]]={{spellId=500001,quality=1}};H.Notify();A.Poll();R.Pump()
 check(R.RecoveryView().recovery=='UNOBSERVABLE' and RS.Saved().spendConfirmed~=true,'unobserved spend: setup: no link to a result and no observed spend')
 StartIsTheExit('unobserved spend',RS,H,R,A,
  'A new run started with Start keeps this record as history and ends this block. Start, Resume and reload cannot reconstruct the missing history',
  'a new run started with Start in /nexus orbs keeps the record as history and ends this block')
end

print('PASS orb_start_surface_wording: '..checks..' checks')
