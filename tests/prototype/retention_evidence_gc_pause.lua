-- Post-retention loadoutEvidence cleanup: session pause, contention, drift,
-- retry exhaustion and reported outcome (successor to retention_evidence_gc).
--
-- Regression-first. At 86586cde:
--   A. a pause that is active when the first cleanup callback runs drops the
--      cleanup for the session (the orphans stay after Resume);
--   B. a pause while the cleanup holds its uncommitted catalog transaction
--      keeps that transaction and the evidence candidate open and keeps
--      calling the collector every 0.05 s;
--   C. a pause after the commit was submitted keeps calling the collector
--      every 0.05 s;
--   D. a retry chain that stops at its limit leaves no record, and
--      DataRetention.Stats never shows what the cleanup did.
-- Healthy: a paused cleanup stays owed, calls nothing in the collector or the
-- catalog while paused, releases an uncommitted transaction, and runs after
-- Resume; a stopped chain records one bounded support incident; Stats shows
-- the cleanup's outcome for the session.
-- Guards (hold at 86586cde): deferral while retention or compaction is
-- pending or an evidence candidate is open, recovery from SOURCE_DRIFT, and
-- locked Echoes of kept DPS rows.
--
-- Real TOC boot, compaction, catalog, scheduler, retention and evidence pool;
-- single-slice pacing; synthetic data only.
local T=dofile('tests/prototype/startup_support.lua')
T.SingleSlicePacing()
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local KEY='data-retention.evidence-gc'

local function Count(t) local n=0;for _ in pairs(t or {})do n=n+1 end;return n end
local function Bundle() return rawget(NexusDB,'authorityBundle') or {} end
local function Entries() return (Bundle().loadoutEvidence or {}).entries or {} end
local function Stats() return Nexus.DataRetention.Stats(NexusDB) or {} end

local function UniqueBuild(id,author,stamp,spellBase,isMine)
 local echoes={}
 for i=1,4 do echoes[#echoes+1]={spellId=spellBase+i,quality=(i%3),stacks=1} end
 return {id=id,title='Synthetic '..id,author=author,class='MAGE',
  postedAt=stamp,lastModified=stamp,isMine=isMine==true or nil,
  ordinaryComplete=true,loadoutAvailable=true,lockedEchoes={},lockedComplete=true,
  echoes=echoes}
end

local function WaitCompaction(H)
 for i=1,40000 do
  local m=Bundle().dataCompaction or {}
  if i>10 and m.version and not m.inProgress and not Nexus.Scheduler.Pending('data-compaction') then return end
  H.Advance(.05,.05)
 end
 error('fixture: initial compaction did not complete')
end

-- One local build and `remotes` remote builds, each with its own loadout;
-- retention keeps `kept` remote builds.
local function Fixture(tag,base,remotes,kept)
 local db={settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=kept or 1,communityRetentionMaxPerAuthor=1}}
 db.communityBuilds['mine-'..tag]=UniqueBuild('mine-'..tag,'Me-Realm',1700000010,base,true)
 for i=1,remotes do
  db.communityBuilds['rem-'..tag..'-'..i]=UniqueBuild('rem-'..tag..'-'..i,'Peer'..i..'-Realm',
   1700000100+i*10,base+1000+i*100,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(Entries())==remotes+1,tag..': fixture compacted '..(remotes+1)..' evidence entries: '..Count(Entries()))
 NexusDB.settings.communityRetentionEnabled=true
 return H
end

-- Counts what the cleanup asks of the collector and the catalog.
local function Spy()
 local spy={dry=0,real=0,tx=0}
 local collect=Nexus.DataCompaction.CollectGarbage
 Nexus.DataCompaction.CollectGarbage=function(database,dry)
  if spy.inject and dry~=true then
   local injected=spy.inject()
   if injected then spy.real=spy.real+1;return injected end
  end
  local result=collect(database,dry)
  if dry==true then spy.dry=spy.dry+1 else spy.real=spy.real+1 end
  if spy.after and dry~=true then spy.after(result) end
  return result
 end
 local begin=Nexus.BuildCatalog.BeginCatalogMaintenance
 Nexus.BuildCatalog.BeginCatalogMaintenance=function(request,...)
  if type(request)=='table' and request.operation=='evidence-gc' then spy.tx=spy.tx+1 end
  return begin(request,...)
 end
 function spy.calls() return spy.dry+spy.real end
 return spy
end

-- Requests retention until a committed removal has scheduled the cleanup.
local function UntilGcScheduled(H,reason)
 for _=1,3 do
  Nexus.DataRetention.Request(reason)
  for _=1,20000 do
   if Nexus.Scheduler.Pending(KEY) then return end
   if not Nexus.Scheduler.Pending('data-retention.enforce')
    and Nexus.BuildCatalog.RootState().candidate~=true then break end
   H.Advance(.05,.05)
  end
  if Nexus.Scheduler.Pending(KEY) then return end
 end
 error('fixture: the cleanup was never scheduled')
end

local function Settle(H,seconds,step)
 step=step or .05
 local stop=H.now+seconds
 while H.now<stop do H.Advance(step,step) end
end

-- Settles and counts how often the cleanup's scheduled time changed.
local function SettleCountingTurns(H,seconds)
 local turns,last=0,nil
 local stop=H.now+seconds
 while H.now<stop do
  local pending=Nexus.Scheduler.Pending(KEY)
  if pending and pending.due~=last then last=pending.due;turns=turns+1 end
  H.Advance(.05,.05)
 end
 return turns
end

local function Deferred(operation)
 local out={}
 for _,incident in ipairs(Nexus.SupportIncidents.History())do
  if incident.kind=='retention-deferred' and incident.operation==operation then out[#out+1]=incident end
 end
 return out
end
local CHAIN='evidence cleanup retry chain'

------------------------------------------------------------------------
-- A. Pause before the first cleanup callback: the cleanup stays owed, does
--    nothing while paused, and runs after Resume.
------------------------------------------------------------------------
do
 local H=Fixture('pa',400000,4)
 local spy=Spy()
 UntilGcScheduled(H,'test: pause before first callback')
 Nexus.SessionPause.Pause()
 local turns=SettleCountingTurns(H,60)
 check(spy.calls()==0,'A: no collector call (dry or real) while paused: '..spy.calls())
 check(spy.tx==0,'A: no evidence-gc catalog transaction while paused: '..spy.tx)
 check(Count(Entries())==5,'A: evidence entries untouched while paused: '..Count(Entries()))
 check(Nexus.Scheduler.Pending(KEY)~=nil,'A: the cleanup is still owed while paused')
 check(turns<=14,'A: at most one pause check every 5 s, not a 20 Hz poll: '..turns)
 Nexus.SessionPause.Resume()
 Settle(H,30)
 check(Count(Entries())==2,'A: the 3 orphans are reclaimed after Resume: '..Count(Entries()))
 check(Nexus.Scheduler.Pending(KEY)==nil,'A: the cleanup chain ended')
 check(Stats().evidenceRemoved==3 and Stats().evidenceGcBlocked==false,
  'A: retention stats show the 3 reclaimed entries: '..tostring(Stats().evidenceRemoved))
 check(#Deferred(CHAIN)==0,'A: a paused and resumed cleanup records no incident')
end

------------------------------------------------------------------------
-- B. Pause while the cleanup holds its uncommitted transaction (the evidence
--    copy needs more than one slice): the transaction and the candidate are
--    released, nothing is called while paused, and the cleanup runs after
--    Resume.
------------------------------------------------------------------------
do
 local H=Fixture('pb',410000,70,66)
 local spy=Spy()
 local pausedAt
 spy.after=function(result)
  if not pausedAt and type(result)=='table' and result.pending==true and result.phase=='evidence-copy' then
   pausedAt=spy.real
   Nexus.SessionPause.Pause()
  end
 end
 UntilGcScheduled(H,'test: pause with the transaction open')
 for _=1,400 do if pausedAt then break end H.Advance(.05,.05) end
 check(pausedAt~=nil,'B: paused while the evidence copy was pending')
 check(Nexus.LoadoutEvidence.CandidateOpen()==true,'B: fixture: the candidate is open at the pause')
 Settle(H,1)
 local before=spy.calls()
 check(Nexus.LoadoutEvidence.CandidateOpen()==false,'B: the evidence candidate is released on the next turn')
 local held,why=Nexus.BuildCatalog.BeginCatalogMaintenance({database=NexusDB,operation='test-probe'})
 check(held~=nil,'B: no catalog maintenance transaction lingers while paused: '..tostring(why))
 Nexus.BuildCatalog.CancelMaintenance(held)
 check(Nexus.BuildCatalog.RootState().candidate==false,'B: no catalog commit was submitted')
 Settle(H,60)
 check(spy.calls()==before,'B: no further collector call while paused: '..(spy.calls()-before))
 check(Count(Entries())==71,'B: evidence entries untouched while paused: '..Count(Entries()))
 check(Nexus.Scheduler.Pending(KEY)~=nil,'B: the cleanup is still owed while paused')
 Nexus.SessionPause.Resume()
 Settle(H,30)
 check(Count(Entries())==67,'B: the 4 orphans are reclaimed after Resume: '..Count(Entries()))
 check(Stats().evidenceRemoved==4,'B: retention stats show the 4 reclaimed entries: '..tostring(Stats().evidenceRemoved))
end

------------------------------------------------------------------------
-- C. Pause after the commit was submitted: the collector is not polled while
--    paused, and the result is collected after Resume. (The submitted commit
--    itself belongs to the catalog, which admits nothing while paused.)
------------------------------------------------------------------------
do
 local H=Fixture('pc',420000,4)
 local spy=Spy()
 local pausedAt
 spy.after=function(result)
  if not pausedAt and type(result)=='table' and result.pending==true and result.phase=='commit-pending' then
   pausedAt=spy.real
   Nexus.SessionPause.Pause()
  end
 end
 UntilGcScheduled(H,'test: pause after the commit was submitted')
 for _=1,400 do if pausedAt then break end H.Advance(.05,.05) end
 check(pausedAt~=nil,'C: paused while the commit was pending')
 local before=spy.calls()
 local turns=SettleCountingTurns(H,60)
 check(spy.calls()==before,'C: no collector call while paused: '..(spy.calls()-before))
 check(turns<=14,'C: at most one pause check every 5 s: '..turns)
 print('OBSERVED','C: submitted commit still pending in the catalog during the pause',
  tostring(Nexus.BuildCatalog.RootState().candidate))
 Nexus.SessionPause.Resume()
 Settle(H,30)
 check(Count(Entries())==2,'C: the 3 orphans are reclaimed after Resume: '..Count(Entries()))
 check(Stats().evidenceRemoved==3,'C: retention stats show the 3 reclaimed entries: '..tostring(Stats().evidenceRemoved))
end

------------------------------------------------------------------------
-- D. A chain that stops at its retry limit records one bounded incident and
--    shows as blocked; compaction pending the whole time, nothing collected.
------------------------------------------------------------------------
do
 local H=Fixture('pd',430000,4)
 local spy=Spy()
 UntilGcScheduled(H,'test: exhaustion while compaction is pending')
 Nexus.Scheduler.After('data-compaction',1e7,function() end)
 Settle(H,1500,.5)
 check(spy.calls()==0 and spy.tx==0,'D: nothing collected while compaction stayed pending: '..spy.calls())
 check(Nexus.Scheduler.Pending(KEY)==nil,'D: the chain stopped at its limit')
 local deferred=Deferred(CHAIN)
 check(#deferred==1 and deferred[1].occurrences==1 and deferred[1].committed==false
  and deferred[1].reason=='COMPACTION_PENDING',
  'D: the stopped chain leaves one retention-deferred record (not committed, once): '..#deferred)
 check(Stats().evidenceGcBlocked==true and Stats().evidenceRemoved==0,'D: retention stats show the cleanup as blocked')
 check(Count(Entries())==5,'D: evidence entries unchanged: '..Count(Entries()))
 Nexus.Scheduler.Cancel('data-compaction')
end

------------------------------------------------------------------------
-- E. SOURCE_DRIFT twice, then a real pass: recovered, no incident. Drift on
--    every pass: the chain stops with one incident naming the reason.
------------------------------------------------------------------------
do
 local H=Fixture('pe',440000,4)
 local spy=Spy()
 local injected=0
 spy.inject=function()
  if injected<2 then injected=injected+1;return {blocked=true,reason='SOURCE_DRIFT',removed=0} end
 end
 UntilGcScheduled(H,'test: drift twice')
 Settle(H,60)
 check(injected==2,'E: two passes ended in SOURCE_DRIFT')
 check(Count(Entries())==2,'E: the cleanup recovered after the drift and reclaimed 3 orphans: '..Count(Entries()))
 check(Stats().evidenceRemoved==3 and Stats().evidenceGcBlocked==false,'E: retention stats show the recovered cleanup')
 check(#Deferred(CHAIN)==0,'E: a recovered chain records no incident')
end
do
 local H=Fixture('pf',450000,4)
 local spy=Spy()
 spy.inject=function() return {blocked=true,reason='SOURCE_DRIFT',removed=0} end
 UntilGcScheduled(H,'test: drift on every pass')
 Settle(H,1500,.5)
 check(spy.real==17,'E: one first pass and 16 retries, then the chain stops: '..spy.real)
 check(Nexus.Scheduler.Pending(KEY)==nil,'E: the chain stopped at its limit')
 local deferred=Deferred(CHAIN)
 check(#deferred==1 and deferred[1].reason=='SOURCE_DRIFT' and deferred[1].committed==false,
  'E: the stopped chain leaves one retention-deferred record naming SOURCE_DRIFT: '..#deferred)
 check(Stats().evidenceGcBlocked==true,'E: retention stats show the cleanup as blocked')
 check(Count(Entries())==5,'E: evidence entries unchanged: '..Count(Entries()))
end

------------------------------------------------------------------------
-- F. Contention guards: an open evidence candidate, then a pending retention
--    run, each defer the cleanup without any collector call; it runs once
--    both are gone.
------------------------------------------------------------------------
do
 local H=Fixture('pg',460000,4)
 local spy=Spy()
 UntilGcScheduled(H,'test: contention')
 local held=Nexus.BuildCatalog.BeginCatalogMaintenance({database=NexusDB,operation='test-hold'})
 check(held~=nil and Nexus.LoadoutEvidence.CandidateOpen()==true,'F: fixture: another owner holds an open candidate')
 Settle(H,20)
 check(spy.calls()==0 and spy.tx==0,'F: no collector call while another candidate is open: '..spy.calls())
 check(held.state=='open','F: the other owner\'s transaction was not displaced')
 Nexus.BuildCatalog.CancelMaintenance(held)
 Nexus.Scheduler.After('data-retention.enforce',1e7,function() end)
 Settle(H,20)
 check(spy.calls()==0 and spy.tx==0,'F: no collector call while retention is pending: '..spy.calls())
 check(Nexus.Scheduler.Pending(KEY)~=nil,'F: the cleanup is still owed')
 Nexus.Scheduler.Cancel('data-retention.enforce')
 Settle(H,90)
 check(Count(Entries())==2,'F: the cleanup ran once the contention ended: '..Count(Entries()))
 check(#Deferred(CHAIN)==0,'F: deferrals below the limit record no incident')
end

------------------------------------------------------------------------
-- G. Locked Echoes: a trimmed DPS row's locked evidence is reclaimed, a kept
--    row's locked evidence stays and resolves, also after a reload.
------------------------------------------------------------------------
do
 local players={
  {name='Alpha',class='MAGE',dps={lk=52000,dummy=48000},locked=6},
  {name='Lowell',class='MAGE',dps={lk=30001},locked=3,build='missing'},
  {name='Pat',class='PRIEST',dps={lk=10000}},
 }
 for i=1,26 do
  players[#players+1]={name='Filler'..string.char(64+i),class='MAGE',dps={lk=40000+i},build='missing',variant=100,locked=0}
 end
 local db=L.New({players=players}):Install(F.Database())
 db.settings.communityRetentionEnabled=false
 db.settings.communityRetentionTopPerCategory=25
 db.settings.communityRetentionMinPerClassPerCategory=1
 local H=F.Boot(db)
 WaitCompaction(H)
 local lk=((Bundle().dpsCapture or {}).characterBest or {}).lk or {}
 local alphaLocked=lk['alpha@ebonhold'] and lk['alpha@ebonhold'].lockedEvidenceKey
 local lowellLocked=lk['lowell@ebonhold'] and lk['lowell@ebonhold'].lockedEvidenceKey
 check(type(alphaLocked)=='string' and type(lowellLocked)=='string' and alphaLocked~=lowellLocked,
  'G: fixture: Alpha and Lowell hold different locked evidence keys')
 check(Entries()[alphaLocked]~=nil and Entries()[lowellLocked]~=nil,'G: fixture: both locked entries are interned')
 NexusDB.settings.communityRetentionEnabled=true
 UntilGcScheduled(H,'test: locked evidence')
 Settle(H,60)
 lk=((Bundle().dpsCapture or {}).characterBest or {}).lk or {}
 check(lk['lowell@ebonhold']==nil and lk['alpha@ebonhold']~=nil,'G: Lowell was trimmed, Alpha kept')
 check(Entries()[lowellLocked]==nil,'G: the trimmed row\'s locked evidence was reclaimed')
 check(Entries()[alphaLocked]~=nil,'G: the kept row\'s locked evidence stays')
 local alpha=Nexus.DpsCapture.GetCharacterBest('lk','Alpha','alpha@ebonhold')
 check(alpha and #(alpha.echoes or {})>0 and #(alpha.lockedEchoes or {})==6,
  'G: Alpha resolves its ordinary and 6 locked Echoes after the cleanup: '..tostring(alpha and #(alpha.lockedEchoes or {})))
 H=F.Reload()
 alpha=Nexus.DpsCapture.GetCharacterBest('lk','Alpha','alpha@ebonhold')
 check(Entries()[alphaLocked]~=nil and alpha and #(alpha.lockedEchoes or {})==6,
  'G: Alpha\'s locked Echoes resolve after reload')
end

print('PASS retention_evidence_gc_pause: pause before first callback stays owed, pause releases an uncommitted transaction, no collector polling while paused, exhaustion incident and blocked stats, drift recovery, contention deferral, locked evidence kept checks='..checks)
