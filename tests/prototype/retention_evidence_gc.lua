-- Automatic post-retention loadoutEvidence garbage collection.
--
-- Cause: when opt-in ranked retention (settings.communityRetentionEnabled)
-- evicts remote community builds or trims DPS rows, their interned entries in
-- authorityBundle.loadoutEvidence remained stranded until a manual
-- DataCompaction.CollectGarbage() call. On long-lived profiles with active
-- Sync traffic, loadoutEvidence grew without bound even with ranked retention
-- enabled.
--
-- Fix: after a committed retention transaction removes builds or DPS rows,
-- DataRetention schedules a bounded, coalesced DataCompaction.CollectGarbage()
-- chain on Nexus.Scheduler ("data-retention.evidence-gc"). It first checks a
-- read-only dry run so no catalog transaction is opened when zero entries are
-- orphaned, yields between slices, retries with bounded exponential backoff on
-- busy/drift responses, and stays owed while SessionPause is active (see
-- retention_evidence_gc_pause for pause, exhaustion and reported outcome).
--
-- Real TOC boot, compaction, catalog, scheduler, retention and evidence pool;
-- single-slice pacing; synthetic data only.
local T=dofile('tests/prototype/startup_support.lua')
T.SingleSlicePacing()
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end

local function Count(t) local n=0;for _ in pairs(t or {})do n=n+1 end;return n end
local function Bundle() return rawget(NexusDB,'authorityBundle') or {} end
local function EvidenceEntries() return (Bundle().loadoutEvidence or {}).entries or {} end
local function Builds() return Bundle().communityBuilds or {} end

local function UniqueBuild(id,author,stamp,spellBase,isMine)
 local echoes={}
 for i=1,4 do
  echoes[#echoes+1]={spellId=spellBase+i,quality=(i%3),stacks=1}
 end
 return {
  id=id,title='Synthetic '..id,author=author,class='MAGE',
  postedAt=stamp,lastModified=stamp,isMine=isMine==true or nil,
  ordinaryComplete=true,loadoutAvailable=true,lockedEchoes={},lockedComplete=true,
  echoes=echoes,
 }
end

local function EchoSig(rows)
 local out={}
 for _,r in ipairs(rows or {})do
  out[#out+1]=tostring(r.spellId)..':'..tostring(r.quality or 0)..':'..tostring(r.stacks or r.count or 1)
 end
 return table.concat(out,',')
end

local function WaitCompaction(H)
 for i=1,20000 do
  local m=Bundle().dataCompaction or {}
  if i>10 and m.version and not m.inProgress and not Nexus.Scheduler.Pending('data-compaction') then
   check(Nexus.DataCompaction.Enabled(NexusDB),'fixture: initial compaction finished')
   return
  end
  H.Advance(.05,.05)
 end
 error('fixture: initial compaction did not complete')
end

local function DriveRetentionAndGc(H,reason)
 -- The first ranked request after boot can end as a marker pass when the
 -- start-up scan cursor was invalidated; request again until a complete ranked
 -- run runs, then let both retention and scheduled evidence GC settle.
 local attempts=0
 repeat
  attempts=attempts+1
  check(Nexus.DataRetention.Request(reason or 'test: ranked run')==true,'fixture: retention requested')
  local quiet=0
  for _=1,20000 do
   local busy=Nexus.Scheduler.Pending('data-retention.enforce')
    or Nexus.Scheduler.Pending('data-retention.evidence-gc')
    or Nexus.BuildCatalog.RootState().candidate~=nil
   if busy then quiet=0 else quiet=quiet+1 end
   if quiet>40 then break end
   H.Advance(.05,.05)
  end
  local st=Nexus.DataRetention.Stats(NexusDB) or {}
 until (st.overlayScanIncomplete==nil and ((st.overlayRemoved or 0)>0 or (st.characterBestRemoved or 0)>0)) or attempts>=3
 check(attempts<=2,'fixture: complete ranked removal ran by attempt '..attempts)
end

------------------------------------------------------------------------
-- 1. Evicted remote builds automatically reclaim their orphaned evidence
--    entries; retained local and remote builds keep exact Echoes across reload.
------------------------------------------------------------------------
do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=2,
   communityRetentionMaxPerAuthor=2,
  },
 }
 db.communityBuilds['mine-1']=UniqueBuild('mine-1','Me-Realm',1700000010,300000,true)
 for i=1,6 do
  db.communityBuilds['rem-'..i]=UniqueBuild('rem-'..i,'Peer'..i..'-Realm',1700000100+i*10,310000+i*100,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 local entriesBefore=Count(EvidenceEntries())
 check(entriesBefore==7,'1: all 7 unique builds compacted into loadoutEvidence: '..entriesBefore)

 NexusDB.settings.communityRetentionEnabled=true
 DriveRetentionAndGc(H,'test: evict remote builds')

 local buildsAfter=Count(Builds())
 local entriesAfter=Count(EvidenceEntries())
 check(buildsAfter==3,'1: 1 local + 2 newest remote builds kept: '..buildsAfter)
 check(Builds()['mine-1']~=nil and Builds()['rem-5']~=nil and Builds()['rem-6']~=nil,
  '1: expected local and newest remote builds remained')
 check(entriesAfter==3,'1: 4 orphaned loadoutEvidence entries were reclaimed automatically: '..entriesAfter)

 local expectedSigs={
  ['mine-1']=EchoSig(UniqueBuild('mine-1','Me-Realm',1,300000,true).echoes),
  ['rem-5']=EchoSig(UniqueBuild('rem-5','Peer5-Realm',1,310500,false).echoes),
  ['rem-6']=EchoSig(UniqueBuild('rem-6','Peer6-Realm',1,310600,false).echoes),
 }
 for id,sig in pairs(expectedSigs)do
  local got=Nexus.BuildCatalog.Get(id)
  check(got and EchoSig(got.echoes)==sig,'1: kept build '..id..' resolves exact Echoes after GC')
 end
 H=F.Reload()
 check(Count(EvidenceEntries())==3,'1: reclaimed evidence count persists after reload: '..Count(EvidenceEntries()))
 for id,sig in pairs(expectedSigs)do
  local got=Nexus.BuildCatalog.Get(id)
  check(got and EchoSig(got.echoes)==sig,'1: kept build '..id..' resolves exact Echoes after reload')
 end
end

------------------------------------------------------------------------
-- 2. Trimmed DPS rows automatically reclaim orphaned DPS evidence while kept
--    rows and shared filler evidence stay intact across reload.
------------------------------------------------------------------------
do
 local players={
  {name='Alpha',class='MAGE',dps={lk=52000,dummy=48000},locked=6},
  {name='Lowell',class='MAGE',dps={lk=30001},locked=3,build='missing'},
  {name='Lowry',class='MAGE',dps={lk=30002},build='missing'},
  {name='Pat',class='PRIEST',dps={lk=10000}},
 }
 for i=1,26 do
  players[#players+1]={name='Filler'..string.char(64+i),class='MAGE',dps={lk=40000+i},build='missing',variant=100,locked=0}
 end
 local fx=L.New({players=players})
 local db=fx:Install(F.Database())
 db.settings.communityRetentionEnabled=false
 db.settings.communityRetentionTopPerCategory=25
 db.settings.communityRetentionMinPerClassPerCategory=1
 local H=F.Boot(db)
 WaitCompaction(H)
 local lkBefore=(((Bundle().dpsCapture or {}).characterBest or {}).lk) or {}
 local lowellKey=lkBefore['lowell@ebonhold'] and lkBefore['lowell@ebonhold'].evidenceKey
 local lowryKey=lkBefore['lowry@ebonhold'] and lkBefore['lowry@ebonhold'].evidenceKey
 local fillerKey=lkBefore['fillera@ebonhold'] and lkBefore['fillera@ebonhold'].evidenceKey
 check(type(lowellKey)=='string' and type(lowryKey)=='string' and type(fillerKey)=='string',
  '2: fixture compacted DPS rows into loadoutEvidence')
 local entriesBefore=Count(EvidenceEntries())

 NexusDB.settings.communityRetentionEnabled=true
 DriveRetentionAndGc(H,'test: trim dps rows')

 local entriesAfter=Count(EvidenceEntries())
 check(entriesAfter<entriesBefore,'2: orphaned DPS evidence entries reclaimed: '..entriesBefore..' -> '..entriesAfter)
 check(EvidenceEntries()[lowellKey]==nil and EvidenceEntries()[lowryKey]==nil,
  '2: removed unique Lowell/Lowry evidence keys were reclaimed')
 check((((rawget(NexusDB,'dpsCapture') or {}).characterBest or {}).lk or {})['lowell@ebonhold']
  and rawget(NexusDB,'dpsCapture').characterBest.lk['lowell@ebonhold'].evidenceKey==lowellKey,
  '2: preserved legacy dpsCapture input stayed untouched while bundle evidence was reclaimed')
 check(EvidenceEntries()[fillerKey]~=nil,'2: shared Filler evidence key kept for retained fillers')
 local alpha=Nexus.DpsCapture.GetCharacterBest('lk','Alpha','alpha@ebonhold')
 local pat=Nexus.DpsCapture.GetCharacterBest('lk','Pat','pat@ebonhold')
 check(alpha and alpha.dps==52000 and #(alpha.echoes or {})>0,'2: Alpha resolves after GC')
 check(pat and pat.dps==10000 and #(pat.echoes or {})>0,'2: Pat resolves after GC')
 H=F.Reload()
 check(EvidenceEntries()[lowellKey]==nil and EvidenceEntries()[lowryKey]==nil,
  '2: reclaimed DPS evidence persists after reload')
end

------------------------------------------------------------------------
-- 3. Shared-evidence no-op guard: evicting remote builds whose evidenceKey is
--    still referenced by a kept build opens ZERO evidence-gc transactions.
------------------------------------------------------------------------
do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=1,
   communityRetentionMaxPerAuthor=1,
  },
 }
 -- All builds share the exact same loadout (spellBase = 320000).
 db.communityBuilds['mine-shared']=UniqueBuild('mine-shared','Me-Realm',1700000010,320000,true)
 for i=1,4 do
  db.communityBuilds['rem-shared-'..i]=UniqueBuild('rem-shared-'..i,'Peer'..i..'-Realm',1700000100+i*10,320000,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(EvidenceEntries())==1,'3: shared loadout interns to 1 evidence entry')

 local gcTxOpened=0
 local begin=Nexus.BuildCatalog.BeginCatalogMaintenance
 Nexus.BuildCatalog.BeginCatalogMaintenance=function(req,...)
  if type(req)=='table' and req.operation=='evidence-gc' then gcTxOpened=gcTxOpened+1 end
  return begin(req,...)
 end

 NexusDB.settings.communityRetentionEnabled=true
 DriveRetentionAndGc(H,'test: shared evidence no-op')

 check(Count(Builds())==2,'3: 3 excess remote builds evicted (1 local + 1 remote kept)')
 check(Count(EvidenceEntries())==1,'3: shared evidence entry kept')
 check(gcTxOpened==0,'3: zero evidence-gc transactions opened when dry-run finds 0 orphans: '..gcTxOpened)
end

------------------------------------------------------------------------
-- 4. Busy catalog retry recovery (ROOT_MUTATION_PENDING) and SessionPause guard.
------------------------------------------------------------------------
do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=1,
   communityRetentionMaxPerAuthor=1,
  },
 }
 db.communityBuilds['mine-busy']=UniqueBuild('mine-busy','Me-Realm',1700000010,330000,true)
 for i=1,4 do
  db.communityBuilds['rem-busy-'..i]=UniqueBuild('rem-busy-'..i,'Peer'..i..'-Realm',1700000100+i*10,331000+i*100,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(EvidenceEntries())==5,'4a: 5 evidence entries before eviction')

 local busyBlocked=0
 local begin=Nexus.BuildCatalog.BeginCatalogMaintenance
 Nexus.BuildCatalog.BeginCatalogMaintenance=function(req,...)
  if type(req)=='table' and req.operation=='evidence-gc' and busyBlocked<2 then
   busyBlocked=busyBlocked+1
   return nil,'ROOT_MUTATION_PENDING'
  end
  return begin(req,...)
 end

 NexusDB.settings.communityRetentionEnabled=true
 DriveRetentionAndGc(H,'test: busy retry gc')

 check(busyBlocked==2,'4a: evidence GC hit ROOT_MUTATION_PENDING twice and retried: '..busyBlocked)
 check(Count(EvidenceEntries())==2,'4a: evidence GC recovered after busy retries and reclaimed 3 orphans: '..Count(EvidenceEntries()))
end

do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=1,
   communityRetentionMaxPerAuthor=1,
  },
 }
 db.communityBuilds['mine-pause']=UniqueBuild('mine-pause','Me-Realm',1700000010,340000,true)
 for i=1,4 do
  db.communityBuilds['rem-pause-'..i]=UniqueBuild('rem-pause-'..i,'Peer'..i..'-Realm',1700000100+i*10,341000+i*100,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(EvidenceEntries())==5,'4b: 5 evidence entries before eviction')

 local gcTxWhilePaused=0
 local begin=Nexus.BuildCatalog.BeginCatalogMaintenance
 Nexus.BuildCatalog.BeginCatalogMaintenance=function(req,...)
  if type(req)=='table' and req.operation=='evidence-gc' then gcTxWhilePaused=gcTxWhilePaused+1 end
  return begin(req,...)
 end

 NexusDB.settings.communityRetentionEnabled=true
 -- Request retention and pause as soon as evidence-gc is scheduled.
 local attempts=0
 local paused=false
 repeat
  attempts=attempts+1
  Nexus.DataRetention.Request('test: pause guard')
  for _=1,20000 do
   if not paused and Nexus.Scheduler.Pending('data-retention.evidence-gc') then
    Nexus.SessionPause.Pause('test')
    paused=true
   end
   H.Advance(.05,.05)
   if paused and not Nexus.Scheduler.Pending('data-retention.evidence-gc') then break end
  end
 until paused or attempts>=3
 check(paused,'4b: session paused while evidence-gc was scheduled')
 check(gcTxWhilePaused==0,'4b: no evidence-gc transaction opened while SessionPause is active: '..gcTxWhilePaused)
 check(Count(EvidenceEntries())==5,'4b: evidence entries untouched while paused: '..Count(EvidenceEntries()))
 Nexus.SessionPause.Resume()
end

------------------------------------------------------------------------
-- 5. Zero-removal retention run schedules no evidence-gc task at all.
------------------------------------------------------------------------
do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=2,
   communityRetentionMaxPerAuthor=2,
  },
 }
 db.communityBuilds['mine-noop']=UniqueBuild('mine-noop','Me-Realm',1700000010,350000,true)
 db.communityBuilds['rem-noop-1']=UniqueBuild('rem-noop-1','Peer1-Realm',1700000110,351000,false)
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(EvidenceEntries())==2,'5: 2 evidence entries compacted')

 NexusDB.settings.communityRetentionEnabled=true
 local gcScheduled=false
 check(Nexus.DataRetention.Request('test: zero removal')==true,'5: retention requested')
 local quiet=0
 for _=1,20000 do
  if Nexus.Scheduler.Pending('data-retention.evidence-gc') then gcScheduled=true end
  local busy=Nexus.Scheduler.Pending('data-retention.enforce')
   or Nexus.BuildCatalog.RootState().candidate~=nil
  if busy then quiet=0 else quiet=quiet+1 end
  if quiet>40 then break end
  H.Advance(.05,.05)
 end
 check(not gcScheduled,'5: zero-removal retention scheduled no evidence-gc task')
 check(Count(EvidenceEntries())==2,'5: both evidence entries kept')
end

------------------------------------------------------------------------
-- 6. Runtime reference provider pin protects an evicted build's evidence from
--    automatic post-retention GC.
------------------------------------------------------------------------
do
 local db={
  settingsVersion=5,accountCharacters={},chars={},communityBuilds={},
  settings={
   communityRetentionEnabled=false,
   communityRetentionOtherRemoteBuilds=1,
   communityRetentionMaxPerAuthor=1,
  },
 }
 db.communityBuilds['mine-pin']=UniqueBuild('mine-pin','Me-Realm',1700000010,360000,true)
 for i=1,3 do
  db.communityBuilds['rem-pin-'..i]=UniqueBuild('rem-pin-'..i,'Peer'..i..'-Realm',1700000100+i*10,361000+i*100,false)
 end
 local H=F.Boot(db)
 WaitCompaction(H)
 check(Count(EvidenceEntries())==4,'6: 4 evidence entries compacted')
 local pinnedKey=Builds()['rem-pin-1'] and Builds()['rem-pin-1'].evidenceKey
 check(type(pinnedKey)=='string','6: rem-pin-1 evidenceKey present')
 check(Nexus.LoadoutEvidence.RegisterReferenceProvider('test.pin',function() return {pinnedKey} end)==true,
  '6: runtime reference provider registered')
 Nexus.BuildCatalog.RequestAuthorityRebindV1('PROVIDER_CHANGE')
 for _=1,2000 do
  if Nexus.BuildCatalog.RootState().state=='ROOT_ADMITTED' then break end
  H.Advance(.05,.05)
 end
 check(Nexus.BuildCatalog.RootState().state=='ROOT_ADMITTED','6: catalog re-admitted after provider registration')

 NexusDB.settings.communityRetentionEnabled=true
 DriveRetentionAndGc(H,'test: provider pin')

 check(Count(Builds())==2,'6: rem-pin-1 and rem-pin-2 evicted')
 check(EvidenceEntries()[pinnedKey]~=nil,'6: provider-pinned evidenceKey was protected from GC')
 check(Count(EvidenceEntries())==3,'6: unpinned orphan reclaimed while pinned key stayed: '..Count(EvidenceEntries()))
 Nexus.LoadoutEvidence.RegisterReferenceProvider('test.pin',nil)
end

print('PASS retention_evidence_gc: remote-build eviction GC, DPS-trim GC (legacy non-pinning), zero-orphan no-op guard, busy retry recovery, SessionPause guard, zero-removal no-schedule, provider pin protection checks='..checks)
