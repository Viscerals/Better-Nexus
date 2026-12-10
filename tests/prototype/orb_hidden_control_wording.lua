-- The Orb window shows two run controls, Start and Stop. Recheck is a button
-- of the Advanced section and Resume is a run control; the window hides both.
-- Eight texts it still shows named them: "Use Recheck once it is available.",
-- "Recheck requests one.", "Start, Resume and reload cannot reconstruct ...".
--
-- EXPECT: in each state where the window showed such a text, it names no
--   Recheck, and the sentence that stays is the one the catalog holds. In
--   English and in each of the six languages the eight texts do not name
--   that language's Recheck label, and the unobserved-spend text does not
--   name its Resume label. The balance text says only that the game has not
--   reported the balance: a running run shows it too, and spends again by
--   itself once the balance arrives.
-- GUARD: only words change. Each state keeps its recovery kind and gate, the
--   record still holds ordinary changes, opening the window spends, chooses
--   and requests nothing, and no control is added: Advanced, Recheck and
--   Resume stay hidden. No text promises that the result will arrive.
-- Synthetic services only; no game client. Wording quality, fit and glyphs in
-- the 3.3.5a client are native and human evidence this does not give.
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end
local function Quiet()
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil
 NexusPanel=nil;NexusOrbPanel=nil;NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
end
local function Fresh()
 Quiet()
 local H=dofile('tests/prototype/orbs_support.lua')
 return H,H.M,H.A,H.O
end
local function Reload(H)
 H.Fire('PLAYER_LOGOUT')
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 assert(loadfile('core/OrbAdapter.lua'))('Nexus',{})
 assert(loadfile('core/OrbRuntime.lua'))('Nexus',{})
 return Nexus.OrbRuntime
end
-- The source Echo leaves the owned set; the chosen Echo arrives unless the
-- case keeps ownership from showing it.
local function Owned(H,O,arrived)
 local source=O.source
 H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;O.offer=false
 local out=H.Clone(H.granted);local removed=false
 for _,es in pairs(out)do for i=#es,1,-1 do if not removed and es[i].spellId==source then table.remove(es,i);removed=true end end end
 assert(removed,'setup: the source Echo was owned')
 if arrived then out['Desired A']={{spellId=410002,quality=2}} end
 H.granted=out
end
-- Everything the open window says, and that it offers neither named control.
local function Window(label,H,O)
 local spends,takes,requests=H.Count('orb-spend'),H.Count('take'),O.requests
 Nexus.OrbPanel.Show();H.Advance(.3)
 local f=NexusOrbPanel
 local all=tostring(f.status._nexusFullText or f.status:GetText() or '')..'\n'
  ..tostring(f.startWhy and (f.startWhy._nexusFullText or f.startWhy:GetText()) or '')
 check(f.start:IsShown() and f.stop:IsShown(),label..': guard: the window shows Start and Stop')
 for _,name in ipairs({'advancedToggle','advanced','resume','pause','cont','review'}) do
  check(f[name]~=nil and not f[name]:IsShown(),label..': guard: '..name..' stays hidden')
 end
 check(H.Count('orb-spend')==spends and H.Count('take')==takes and O.requests==requests,
  label..': guard: opening the window spends, chooses and requests nothing')
 f:Hide()
 return all
end

-- 1. No record; the game has not reported the Orb balance yet.
local BALANCE="Waiting for the server's Orb balance. The game has not reported it yet."
do
 local H,M,A,O=Fresh()
 H.OrbPlan();O.known=false;H.Notify();A.Poll();H.Advance(.5)
 local can,why=Nexus.OrbAuto.CanStart()
 check(not can and why==BALANCE,'balance: Start is refused in the words that stay: '..tostring(why))
 local all=Window('balance',H,O)
 check(all:find('Start: '..BALANCE,1,true)~=nil,'balance: the Start reason says it: '..all)
 check(all:find('Recheck',1,true)==nil,'balance: no line names the hidden Recheck: '..all)
 check(H.Count('orb-spend')==0,'balance: guard: no Orb was spent')
end
-- A run that is ON shows the same sentence between two of its spends, and
-- spends again without any press once the balance is reported. The sentence
-- therefore says nothing about what will be spent.
do
 local H,M,A,O=Fresh()
 H.OrbPlan({{spellId=410002,quality=2,stacks=2}})
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 local Auto=Nexus.OrbAuto
 assert(Auto.Start());H.Advance(.5)
 O.charges=O.charges-1;O.offer=true
 H.Board({{spellId=410002,quality=2},{spellId=410003,quality=0},{spellId=410004,quality=3}});H.Advance(.5)
 O.known=false;H.Result(410002,2);H.Advance(1)
 local spends=H.Count('orb-spend')
 check(Auto.Status().on==true and Auto.Status().reason==BALANCE,
  'running run: it waits with the same sentence: '..tostring(Auto.Status().reason))
 local all=Window('running run',H,O)
 check(all:find(BALANCE,1,true)~=nil and all:find('Recheck',1,true)==nil,'running run: the window shows it: '..all)
 H.Advance(3)
 check(H.Count('orb-spend')==spends,'running run: guard: no Orb is spent while the balance is missing')
 O.known=true;H.Notify();A.Poll();H.Advance(1)
 check(Auto.Status().on==true and H.Count('orb-spend')==spends+1,
  'running run: guard: the run spends again by itself once the balance is reported')
 Auto.Stop()
end

-- 2. A choice is recorded; after the reload its result is not settled.
for _,case in ipairs({
 {name='fresh response owed',gate='fresh',hold=true,arrived=true,
  text='asked the game once for one. No Orb and no choice will be sent.'},
 {name='ownership does not show the Echo',gate='ownership',
  text='Nexus is waiting for an ownership response that shows it. Nothing will be sent.'},
 {name='an Echo choice is open',gate='board',arrived=true,board=true,
  text='Nexus checks the result only while no Echo choice is open. Taking an Echo from that choice changes your Echoes'},
 -- Paused for the session, recovery asks the game for nothing, so the
 -- status is the plain waiting text.
 {name='fresh response owed, session paused',gate='fresh',hold=true,arrived=true,paused=true,
  text='Nexus is waiting for a fresh ownership response that matches it exactly. Nothing will be sent.'},
}) do
 local H,M,A,O=Fresh()
 H.OrbPlan();H.Approve(2,false);H.Offer()
 assert(H.Count('orb-spend')==1 and H.Count('take')==1,'setup: one spend and one automatic choice')
 Owned(H,O,case.arrived)
 if case.hold then H.holdGrantedResponse=true end
 M=Reload(H)
 if case.paused then Nexus.SessionPause.Pause() end
 if case.board then H.Board({{spellId=410005,quality=0},{spellId=410006,quality=3},{spellId=410008,quality=1}}) end
 H.Notify();A.Poll();H.Advance(.5)
 local s=M.Status()
 check(s.pending and s.recovery.kind=='WAIT_RESULT' and s.recovery.gate and s.recovery.gate.gate==case.gate,
  case.name..': guard: the record waits at the same gate: '..tostring(s.recovery.gate and s.recovery.gate.gate))
 check(s.reason:find(case.text,1,true)~=nil,case.name..': the reason keeps its sentence: '..s.reason)
 check(s.reason:find('Recheck',1,true)==nil,case.name..': the reason does not name the hidden Recheck: '..s.reason)
 local all=Window(case.name,H,O)
 check(all:find(case.text,1,true)~=nil,case.name..': the window shows that sentence: '..all)
 check(all:find('Recheck',1,true)==nil,case.name..': no line names the hidden Recheck: '..all)
 check(M.BlocksOrdinary()==true and H.Count('orb-spend')==1 and H.Count('take')==1,
  case.name..': guard: the record still holds ordinary changes and nothing else was sent')
end

-- 3. The client still shows the Orb balance from before the spend.
do
 local H,M,A,O=Fresh()
 H.OrbPlan();H.Approve(2,false)
 O.offer=true;H.Board({{spellId=410002,quality=2},{spellId=410003,quality=0},{spellId=410004,quality=3}});M.Pump()
 assert(H.Count('take')==0 and H.service.SelectPerk(410002)==true,'setup: the player chooses');H.Advance(.5)
 Owned(H,O,true)
 M=Reload(H)
 H.Notify();A.Poll();H.Advance(.5)
 local s=M.Status()
 local text='(one Orb less than before the action). While the balance differs, Nexus cannot confirm the action. The record and its spending exposure are kept.'
 check(s.pending and s.recovery.kind=='WAIT_RESULT' and s.recovery.gate.gate=='charges','stale balance: guard: the record waits at the same gate')
 check(s.reason:find(text,1,true)~=nil and s.reason:find('Recheck',1,true)==nil,
  'stale balance: the reason names the balance and no hidden Recheck: '..s.reason)
 local all=Window('stale balance',H,O)
 check(all:find(text,1,true)~=nil and all:find('Recheck',1,true)==nil,'stale balance: the window shows it: '..all)
 check(M.BlocksOrdinary()==true and H.Count('orb-spend')==1,'stale balance: guard: the record still holds ordinary changes')
end

-- 4. An action that cannot be linked to a result and whose spend this client
-- did not observe: both of its sentences, through their producers.
do
 Quiet()
 local RS=dofile('tests/prototype/orb_recovery_support.lua')
 local H,R,A,O=RS.Class({latch=false,edit=function(row,state)row.spendConfirmed=false;state.spendConfirmed=false end})
 RS.S.Pass(H,R,A,1)
 H.granted[H.names[500001]]={{spellId=500001,quality=1}};H.Notify();A.Poll();R.Pump()
 check(R.RecoveryView().recovery=='UNOBSERVABLE' and RS.Saved().spendConfirmed~=true,
  'no link: guard: the record cannot be linked to a result and holds no observed spend')
 local reason=R.Status().reason
 for _,text in ipairs({
  'so Nexus cannot confirm it. The record and its spending exposure are kept.',
  'A new run started with Start keeps this record as history and ends this block. Start and reload cannot reconstruct the missing history. Preserve the record',
 }) do
  check(reason:find(text,1,true)~=nil,'no link: the reason keeps its sentence "'..text..'": '..reason)
 end
 check(reason:find('Recheck',1,true)==nil and reason:find('Resume',1,true)==nil,
  'no link: the reason names neither hidden control: '..reason)
 local all=Window('no link',H,O)
 check(all:find('Start and reload cannot reconstruct the missing history.',1,true)~=nil,'no link: the window shows it: '..all)
 check(all:find('Recheck',1,true)==nil and all:find('Resume',1,true)==nil,'no link: no line names a hidden control: '..all)
 check(R.BlocksOrdinary()==true,'no link: guard: the record still holds ordinary changes')
end

-- 5. Each language: the eight texts name neither hidden control.
local KEYS={'orb.error.balance_waiting_recheck','orb.recovery.unobservable','orb.recovery.wait_result','orb.runtime.unobserved',
 'orb.recovery.ownership','orb.recovery.charges','orb.recovery.board','orb.recovery.wait_fresh_asked'}
local ENGLISH={
 ['orb.error.balance_waiting_recheck']=BALANCE,
 ['orb.recovery.unobservable']='The earlier Orb action could not be linked to an observed result. The game gives no record of which choice belonged to it, so Nexus cannot confirm it. The record and its spending exposure are kept. Nothing is retried, refunded or deleted.',
 ['orb.recovery.wait_result']='A choice for the earlier Orb action is recorded. Nexus is waiting for a fresh ownership response that matches it exactly. Nothing will be sent.',
 ['orb.runtime.unobserved']=" This record contains no retained observation of one Orb fewer with this action's offer. That does not prove that the server spent nothing. A new run started with Start keeps this record as history and ends this block. Start and reload cannot reconstruct the missing history. Preserve the record; do not repeat the spend or clear its exposure.",
 ['orb.recovery.ownership']='A choice for the earlier Orb action is recorded. Echo ownership does not show the chosen Echo yet. Nexus is waiting for an ownership response that shows it. Nothing will be sent.',
 ['orb.recovery.charges']='A choice for the earlier Orb action is recorded, but the Orb balance shown is 3 and the record requires 2 (one Orb less than before the action). While the balance differs, Nexus cannot confirm the action. The record and its spending exposure are kept.',
 ['orb.recovery.board']='A choice for the earlier Orb action is recorded, but an Echo choice is open in the game. Nexus checks the result only while no Echo choice is open. Taking an Echo from that choice changes your Echoes, and Nexus then cannot confirm the earlier action.',
 ['orb.recovery.wait_fresh_asked']='A choice for the earlier Orb action is recorded, and Echo ownership already shows the chosen Echo. Nexus needs an ownership response newer than its first read after the reload, and asked the game once for one. No Orb and no choice will be sent.',
}
local function Sentences(text) local _,n=text:gsub('%.','');return n end
for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 Quiet()
 if language then NexusDB={settings={uiLanguage=language}} end
 dofile('tests/prototype/orbs_support.lua')
 local L=Nexus.Localization
 local label=language or 'English'
 local recheck,resume=L.Text('orb.button.recheck'),L.Text('orb.button.resume')
 if language then
  check(L.ActiveLanguage()==language,label..': the session language is active')
  check(recheck~='Recheck' and resume~='Resume',label..': setup: the pack has its own Recheck and Resume labels')
 end
 for _,key in ipairs(KEYS) do
  local text=key=='orb.recovery.charges' and L.Format(key,{observed='3',expected='2'}) or L.Text(key)
  if language then
   -- An English answer here would mean the pack's text is missing or over
   -- the catalog's size limit.
   check(type(text)=='string' and text~='' and text~=ENGLISH[key],label..' '..key..': the pack has its own text')
   check(Sentences(text)==Sentences(ENGLISH[key]),
    label..' '..key..': as many sentences as the English ('..Sentences(ENGLISH[key])..'): '..text)
  else
   check(text==ENGLISH[key],'English '..key..': the catalog holds the sentence the window shows: '..tostring(text))
  end
  check(text:find(recheck,1,true)==nil,label..' '..key..': does not name the hidden Recheck ('..recheck..'): '..text)
 end
 -- The balance text does not close as the refusal next to it does ("No Orb
 -- will be spent."): a running run spends again once the balance arrives.
 local balance=L.Text('orb.error.balance_waiting_recheck')
 local closing=L.Text('orb.error.orb_state_unreadable'):match('%. ([^.]+%.)$')
 check(closing~=nil and balance:sub(-#closing)~=closing,
  label..' orb.error.balance_waiting_recheck: does not say what will be spent ("'..tostring(closing)..'"): '..balance)
 local unobserved=L.Text('orb.runtime.unobserved')
 check(unobserved:find(resume,1,true)==nil,label..' orb.runtime.unobserved: does not name the hidden Resume ('..resume..'): '..unobserved)
end

print('PASS orb_hidden_control_wording: '..checks..' checks')
