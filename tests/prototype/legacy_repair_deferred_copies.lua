-- Legacy qualification repair: the resolved copies of a pair's two DPS rows
-- are made only for a pair that reaches the Echo evidence checks, and those
-- checks and the recovery that follows read the copies, not the stored rows.
-- A pair that is exact-current, or rejected by its stored fields, is decided
-- without a copy.
-- Real TOC boot, real owners (DpsCapture, BuildCatalog, LoadoutEvidence,
-- Revisions, Scheduler, ViewRefresh, LegacyQualificationRepair); synthetic
-- data only. Every profile runs the three real triggers in order: login
-- (start-up request), reload (logout, saved-table round trip, next start-up)
-- and one inbound DPS record (DpsCapture.ReceiveRecord, DPS revision,
-- follow-up pass).
--
-- Sections: 1 an exact-current profile (no copy is made for any pair; results
-- pinned), 2 genuine legacy rows (recovered builds, catalog writes, saved
-- record, publication and counters pinned; only those pairs are copied),
-- 3 one or more rows for every outcome the classifier can reach from saved
-- rows, including a row whose resolution fails, 4 Repair.Classify called
-- directly, with and without the copy callback.
--
-- What tells a copy from its stored row: the "LockedInline" character of
-- sections 2 to 4. Its stored rows carry, inline beside the ordinary Echoes,
-- one Echo flagged locked and no evidence key. Read as stored, such a row is
-- not complete ordinary evidence; its resolved copy holds the ordinary Echoes
-- only and is. So its verdict (recoverable history) and its recovered build
-- (the ordinary Echoes, without the locked one) are reached only when both
-- the evidence checks and recovery read the copies. Both are pinned.
-- At every stage of every section each copy made is checked to be a new
-- table with its own Echo list, every recovered build is checked to carry
-- the Echoes of the two copies of its own pair, and the copies of the pairs
-- that reach the evidence checks are pinned by content.
--
-- Observation only: DpsCapture.MaterializeRecord, BuildCatalog.PutDeferred
-- and Repair.Classify are wrapped after their files load; each wrapper calls
-- the real function with the same arguments and returns its results. One
-- modeled input, stated where used: LoadoutEvidence.ResolveDpsRow raises for
-- one named character (section 3), so the plain-copy fallback is taken.
-- debugprofilestop reads the synthetic frame clock for the repair's own slice
-- allowance. The frame a pass starts on and its number of pumps are not
-- asserted. Assertions count operations and compare content; there is no
-- wall-clock threshold.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local FPS=60
local FOLLOWUP='legacy-qualification-repair.follow-up'
local checks=0
local function check(v,m) if not v then error(m,2) end;checks=checks+1 end
local function eq(got,want,m)
 if got~=want then error(m..': got '..tostring(got)..', expected '..tostring(want),2) end
 checks=checks+1
end

local function Hash(text)
 local hash=5381
 for i=1,#text do hash=(hash*33+text:byte(i))%2147483648 end
 return string.format('%08x',hash)
end
local function HashText(value,seed)
 local hash=seed
 for i=1,#value do hash=(hash*33+value:byte(i))%2147483648 end
 return string.format('%x',hash)
end
local function HistoricalId(fingerprint)
 return 'legacy-dps-'..HashText(fingerprint,5381)..'-'..HashText(fingerprint,216613626)
end
-- An Echo list as sorted "<spell>x<stacks>" terms; a locked entry ends in L.
local function EchoText(list)
 local counts,keys={},{}
 for _,echo in ipairs(type(list)=='table' and list or {})do
  local key=string.format('%09d',tonumber(echo.spellId or echo.id) or 0)..(echo.locked and 'L' or '')
  if not counts[key] then counts[key]=0;keys[#keys+1]=key end
  counts[key]=counts[key]+(tonumber(echo.stacks or echo.count) or 1)
 end
 table.sort(keys)
 local parts={}
 for i,key in ipairs(keys)do parts[i]=tostring(tonumber(key:sub(1,9)))..'x'..counts[key]..key:sub(10) end
 return table.concat(parts,',')
end

local H,fx,R,byName
-- Per session: what the repair asked of its collaborators while pumping.
local seen
local function NewSeen() return {inPump=0,copies=0,copied={},made={},puts={},written={},reasons={}} end
local HOOKS={
 [ [[core\LoadoutEvidence.lua]] ]=function()
  local E=Nexus.LoadoutEvidence
  local resolve=E.ResolveDpsRow
  E.ResolveDpsRow=function(row,...)
   if type(row)=='table' and row.player=='ResolveFails' then error('resolution refused (test)') end
   return resolve(row,...)
  end
 end,
 [ [[core\DpsCapture.lua]] ]=function()
  local D=Nexus.DpsCapture
  local materialize=D.MaterializeRecord
  D.MaterializeRecord=function(row,...)
   local out=materialize(row,...)
   if seen.inPump>0 then
    seen.copies=seen.copies+1
    seen.copied[#seen.copied+1]=tostring(type(row)=='table' and row.player)..' '..tostring(type(row)=='table' and row.dps)
     ..' '..Hash(type(out)=='table' and F.Serialize(out) or tostring(out))
    seen.made[#seen.made+1]={row=row,out=out,player=type(row)=='table' and row.player,
     stored=EchoText(type(row)=='table' and row.echoes),storedKey=type(row)=='table' and row.evidenceKey,
     copy=EchoText(type(out)=='table' and out.echoes),copyRows=type(out)=='table' and type(out.echoes)=='table' and #out.echoes or 0}
   end
   return out
  end
 end,
 [ [[core\BuildCatalog.lua]] ]=function()
  local C=Nexus.BuildCatalog
  local put=C.PutDeferred
  C.PutDeferred=function(record,...)
   if seen.inPump>0 then
    seen.puts[#seen.puts+1]=F.Serialize(record)
    seen.written[#seen.written+1]={author=record.author,echoes=EchoText(record.echoes)}
   end
   return put(record,...)
  end
 end,
 [ [[core\LegacyQualificationRepair.lua]] ]=function()
  local repair=Nexus.LegacyQualificationRepair
  local pump,classify=repair.Pump,repair.Classify
  repair.Pump=function(...)
   seen.inPump=seen.inPump+1
   local a,b=pump(...)
   seen.inPump=seen.inPump-1
   return a,b
  end
  repair.Classify=function(input,...)
   local result=classify(input,...)
   if seen.inPump>0 then
    seen.reasons[#seen.reasons+1]=tostring(input.dummy.player)..'/'..tostring(input.lk.player)..'='..tostring(result.reason)
   end
   return result
  end
 end,
}
local function Before(h)
 h.playerLevel=60
 debugprofilestop=function() return h.now*1000 end
end
local function Settle(tag)
 for _=1,600*FPS do
  H.Advance(1/FPS,1/FPS)
  local st=R.Stats()
  if not st.pending and not st.followUpPending then return end
 end
 error(tag..': the repair did not settle')
end
local function Sorted(list)
 local out={};for i,v in ipairs(list)do out[i]=v end
 table.sort(out);return out
end
local function Stage(tag)
 local C=Nexus.BuildCatalog
 local st=R.Stats()
 local meta=L.Copy(NexusDB.legacyQualificationRepair or {})
 local who={}
 for _,p in ipairs(fx.players)do
  local id=C.FindExactFingerprintId(p.fingerprint)
  local build=id and C.Get(id) or nil
  who[#who+1]=p.name..'='..tostring(id)..(build and build.legacyRecovered
   and ('['..tostring(build.legacyOwnership)..','..tostring(build.legacySource)..','..tostring(build.author)..','
    ..tostring(build.class)..','..tostring(build.echoCount)..']') or '')
 end
 local out={tag=tag,stats=st,meta=meta,last=meta.lastResult or {},copies=seen.copies,
  puts=Sorted(seen.puts),reasons=Sorted(seen.reasons),who=table.concat(who,' '),
  followUpScheduled=Nexus.Scheduler.Pending(FOLLOWUP)~=nil,catalogCount=C.Count(),
  dpsRevision=Nexus.Revisions.Get(Nexus.Revisions.DPS_CHANGED)}
 out.putsHash=Hash(table.concat(out.puts,'\n'))
 -- Every copy made is a new table with its own Echo list.
 for _,made in ipairs(seen.made)do
  local name=tostring(made.player)
  check(type(made.row)=='table' and type(made.out)=='table' and made.out~=made.row,tag..': a copy is a new table, not its stored row ('..name..')')
  check(made.out.echoes==nil or made.out.echoes~=made.row.echoes,tag..': a copy has its own Echo list ('..name..')')
  eq(made.out.fingerprint,made.row.fingerprint,tag..': a copy keeps its row fingerprint ('..name..')')
 end
 -- Every build written carries the Echoes of the two copies of its own pair.
 for _,written in ipairs(seen.written)do
  local name=tostring(written.author)
  local count=0
  for _,made in ipairs(seen.made)do
   if made.player==written.author then
    count=count+1
    eq(written.echoes,made.copy,tag..': the recovered build carries the Echoes of the copy of its pair ('..name..')')
   end
  end
  eq(count,2,tag..': the recovered build has the two copies of its own pair ('..name..')')
  check(written.echoes~='',tag..': the recovered build has Echoes ('..name..')')
 end
 out.made,out.copied,out.rawPuts=seen.made,Sorted(seen.copied),seen.puts
 return out
end
-- login -> reload -> one inbound DPS record; returns the three stages.
local function Run(tag,players,shape,record)
 fx=L.New({players=players})
 byName={}
 for _,p in ipairs(fx.players)do byName[p.name]=p end
 local db
 if shape then db=shape(function() return fx:Install(F.Database({version=2})) end)
 else db=fx:Install(F.Database({version=2})) end
 F.fileHooks=HOOKS
 seen=NewSeen()
 H=F.Boot(db,Before)
 R=Nexus.LegacyQualificationRepair
 Settle(tag..' login')
 local login=Stage(tag..' login')
 H.Fire('PLAYER_LOGOUT')
 seen=NewSeen()
 H=L.Reload(F,Before)
 R=Nexus.LegacyQualificationRepair
 Settle(tag..' reload')
 local reload=Stage(tag..' reload')
 seen.copies,seen.copied,seen.made,seen.puts,seen.written,seen.reasons=0,{},{},{},{},{}
 local p=byName[record]
 assert(fx:Receive(record,'dummy',{dps=p.dps.dummy+1000,ts=time()-1}),'fixture: the inbound record is accepted')
 H.Advance(10,1/FPS)
 Settle(tag..' record')
 local after=Stage(tag..' record')
 F.fileHooks=nil
 return login,reload,after
end
local function Rows(name)
 local p=byName[name]
 return fx.rows.dummy[p.owner],fx.rows.lk[p.owner]
end
local function Each(name,fn) local d,l=Rows(name);if d then fn(d) end;if l then fn(l) end end
local function Count(list,pattern) local n=0;for _,v in ipairs(list)do if v:find(pattern) then n=n+1 end end;return n end
-- The copies a stage made of the named characters' rows: sorted
-- "<character> <dps> <hash of the copy>" lines.
local function CopiedOf(stage,names)
 local want,out={},{}
 for _,name in ipairs(names)do want[name]=true end
 for _,line in ipairs(stage.copied)do if want[line:match('^(%S+)')] then out[#out+1]=line end end
 return out
end
-- The catalog writes of a stage other than the named author's, hashed.
local function WritesHashWithout(stage,author)
 local out={}
 for _,text in ipairs(Sorted(stage.rawPuts))do if not text:find(author,1,true) then out[#out+1]=text end end
 return Hash(table.concat(out,'\n')),#out
end
-- The stored-row shape whose resolved copy differs in what the evidence
-- checks and recovery read: one inline Echo flagged locked beside the
-- ordinary ones, and no evidence key.
local LOCKED_SPELL=999001
local function LockInline(row)
 row.echoes[#row.echoes+1]={spellId=LOCKED_SPELL,count=1,locked=true}
 row.evidenceKey=nil
end
-- LockedInline's two rows as stored and as copied, at the pass that copied them.
local function CheckLockedInline(tag,stage)
 local p=byName.LockedInline
 local ordinary=EchoText(p.dpsOrdinary)
 local count=0
 for _,made in ipairs(stage.made)do
  if made.player=='LockedInline' then
   count=count+1
   eq(made.stored,ordinary..','..LOCKED_SPELL..'x1L',tag..': LockedInline: the stored row holds the ordinary Echoes and the locked one')
   eq(made.storedKey,nil,tag..': LockedInline: the stored row has no evidence key')
   eq(made.copy,ordinary,tag..': LockedInline: the copy holds the ordinary Echoes only')
   eq(made.copyRows,#p.dpsOrdinary,tag..': LockedInline: the copy\'s Echo rows')
  end
 end
 eq(count,2,tag..': LockedInline: both rows are copied once')
 return ordinary
end

------------------------------------------------------------------------
-- 1. Exact-current profile: every pair's exact loadout is a complete
-- Community build. Each pass reuses every pair and copies no row.
do
 local N=30
 local players={{name='PrototypeTester',class='MAGE',dps={lk=39000,dummy=38000},isLocal=true,variant=30,ordinary=60}}
 for i=1,N do players[#players+1]={name='Exact'..i,class='PRIEST',variant=100+i,dps={lk=20000+i,dummy=19000+i}} end
 local login,reload,after=Run('1',players,nil,'Exact3')
 for _,s in ipairs({login,reload,after})do
  eq(s.copies,0,s.tag..': no row of an exact-current pair is copied')
  eq(#s.puts,0,s.tag..': nothing is written to the catalog')
  eq(Count(s.reasons,'=exact%-current$'),N+1,s.tag..': every pair is classified exact-current')
  eq(#s.reasons,N+1,s.tag..': one classification per pair')
  eq(s.last.reused,N+1,s.tag..': the pass reuses every pair')
  eq(s.last.rejected,0,s.tag..': the pass rejects nothing')
  eq(s.last.recovered,0,s.tag..': the pass recovers nothing')
  eq(s.last.recoverable,0,s.tag..': the pass finds nothing recoverable')
  eq(s.last.published,0,s.tag..': the pass publishes nothing')
  eq(s.last.reason,'complete',s.tag..': the pass completes')
  eq(s.meta.inProgress,nil,s.tag..': no pass is left in progress')
  eq(s.meta.completedDpsRevision,s.dpsRevision,s.tag..': the current revision is stamped')
  eq(s.stats.completedDpsRevision,s.dpsRevision,s.tag..': the session holds the same completed revision')
  eq(s.stats.affected,0,s.tag..': no build-ID collision is counted')
  eq(s.stats.failures,0,s.tag..': no failure')
  eq(s.stats.restarts,0,s.tag..': no restart')
  eq(s.stats.changedSkipped,0,s.tag..': no changed candidate is skipped')
  eq(s.followUpScheduled,false,s.tag..': no follow-up remains scheduled')
  eq(s.catalogCount,N+1,s.tag..': the catalog holds the profile\'s builds only')
 end
 eq(login.stats.jobs,1,'1 login: one pass')
 eq(login.stats.scanned,2*(N+1),'1 login: every stored row is scanned once')
 eq(login.stats.reused,N+1,'1 login: reuse tally')
 eq(login.stats.followUps,0,'1 login: no follow-up')
 eq(login.dpsRevision,0,'1 login: no DPS revision')
 eq(reload.stats.jobs,1,'1 reload: the next session runs its own pass')
 eq(reload.stats.scanned,2*(N+1),'1 reload: every stored row is scanned once')
 eq(reload.stats.reused,N+1,'1 reload: reuse tally')
 eq(reload.stats.passesCompleted,1,'1 reload: one completed pass')
 eq(after.dpsRevision,1,'1 record: the inbound record is one DPS revision')
 eq(after.stats.jobs,2,'1 record: the record is covered by one more pass')
 eq(after.stats.passesCompleted,2,'1 record: two completed passes in the session')
 eq(after.stats.followUps,1,'1 record: that pass is the one scheduled follow-up')
 eq(after.stats.deferredRequests,1,'1 record: the request inside the fairness gap is deferred once')
 eq(after.stats.scanned,4*(N+1),'1 record: the follow-up scans every stored row again')
 eq(after.stats.reused,2*(N+1),'1 record: reuse tally over both passes')
 eq(after.stats.rejected,0,'1 record: nothing rejected')
 eq(after.stats.published,0,'1 record: nothing published')
 check(after.stats.lastPassStartedAt>=reload.stats.lastPassFinishedAt+5,
  '1 record: the follow-up starts no sooner than the fairness gap after the previous pass')
end

------------------------------------------------------------------------
-- 2. Genuine legacy rows: six characters with protocol 2..6 rows, complete
-- evidence and no catalog build, and a seventh (LockedInline) whose stored
-- rows are complete evidence only as resolved copies. The login pass
-- recovers seven builds and copies only those pairs; after that the pairs
-- are exact-current and nothing is copied again.
do
 local N,K=12,6
 local T=K+1 -- the six and LockedInline
 local players={{name='PrototypeTester',class='MAGE',dps={lk=39000,dummy=38000},isLocal=true,variant=30,ordinary=60}}
 for i=1,N do players[#players+1]={name='Exact'..i,class='PRIEST',variant=100+i,dps={lk=20000+i,dummy=19000+i}} end
 for i=1,K do players[#players+1]={name='Legacy'..i,class='MAGE',build='missing',variant=400+i,ordinary=60,dps={lk=30000+i,dummy=29000+i}} end
 players[#players+1]={name='LockedInline',class='MAGE',build='missing',variant=450,ordinary=60,dps={lk=30100,dummy=29100}}
 local legacy={'Legacy1','Legacy2','Legacy3','Legacy4','Legacy5','Legacy6','LockedInline'}
 local login,reload,after=Run('2',players,function(install)
  for i,name in ipairs(legacy)do Each(name,function(row) row.protocolVersion=2+i%5 end) end
  Each('LockedInline',LockInline)
  return install()
 end,'Exact3')
 -- Login: seven loadouts recovered, each written once, one publication.
 eq(login.copies,2*T,'2 login: only the rows of the seven recovered pairs are copied')
 eq(#login.puts,T,'2 login: seven catalog writes')
 do
  local hash,count=WritesHashWithout(login,'LockedInline')
  eq(count,K,'2 login: six of the catalog writes are the ordinary legacy builds')
  eq(hash,'4dc27ec0','2 login: the recovered builds handed to the catalog')
 end
 eq(login.putsHash,'13d931a2','2 login: the recovered builds handed to the catalog, LockedInline\'s among them')
 eq(Count(login.reasons,'=recoverable%-history$'),T,'2 login: seven pairs are recoverable history')
 eq(Count(login.reasons,'^LockedInline/LockedInline=recoverable%-history$'),1,'2 login: LockedInline is recoverable history')
 eq(Count(login.reasons,'=exact%-current$'),N+1,'2 login: the other pairs are exact-current')
 eq(login.stats.recoverable,T,'2 login: recoverable tally')
 eq(login.stats.recovered,T,'2 login: recovered tally')
 eq(login.stats.reused,N+1,'2 login: reuse tally')
 eq(login.stats.rejected,0,'2 login: nothing rejected')
 eq(login.stats.published,1,'2 login: one publication')
 eq(login.stats.affected,0,'2 login: no build-ID collision')
 eq(login.stats.jobs,1,'2 login: one pass')
 eq(login.stats.failures,0,'2 login: no failure')
 eq(login.stats.scanned,2*(N+1+T),'2 login: every stored row is scanned once')
 eq(login.last.recovered,T,'2 login: saved result: recovered')
 eq(login.last.recoverable,T,'2 login: saved result: recoverable')
 eq(login.last.reused,N+1,'2 login: saved result: reused')
 eq(login.last.published,1,'2 login: saved result: one publication')
 eq(login.meta.pendingWrites,nil,'2 login: no staged write remains')
 eq(login.meta.inProgress,nil,'2 login: no pass is left in progress')
 eq(login.meta.completedDpsRevision,0,'2 login: the covered revision is stamped')
 eq(login.catalogCount,N+1+T,'2 login: the catalog gained seven builds')
 local C=Nexus.BuildCatalog
 for _,name in ipairs(legacy)do
  local p=byName[name]
  local id=C.FindExactFingerprintId(p.fingerprint)
  eq(id,HistoricalId(p.fingerprint),'2: '..name..' resolves to its historical build')
  local build=C.Get(id)
  check(build.legacyRecovered==true and build.autoDps==true and build.loadoutAvailable==true,'2: '..name..': recovered-build flags')
  eq(build.fingerprint,p.fingerprint,'2: '..name..': the recovered fingerprint is the row fingerprint')
  eq(build.echoCount,60,'2: '..name..': recovered Echo count')
  eq(#build.echoes,#p.dpsOrdinary,'2: '..name..': recovered Echo rows')
  eq(build.class,'MAGE','2: '..name..': recovered class')
  eq(build.title,'MAGE Historical Record Loadout','2: '..name..': recovered title')
  eq(build.legacyOwnership,'verified','2: '..name..': recorded ownership')
  eq(build.legacySource,'direct-or-unknown','2: '..name..': recorded source')
  eq(build.author,name,'2: '..name..': recovered author')
  check(build.ownerKey==nil and build.ownerVerified==nil,'2: '..name..': no owner is granted')
 end
 -- The copies the login pass made, by content; LockedInline's stored rows
 -- against their copies; and its build, which is the copies' Echoes.
 do
  local copied=CopiedOf(login,legacy)
  eq(#copied,2*T,'2 login: two copies for each of the seven pairs')
  eq(Hash(table.concat(copied,'\n')),'0044a85d','2 login: the copies of the seven pairs')
  eq(table.concat(CopiedOf(login,{'LockedInline'}),' | '),'LockedInline 29100 6ad4a2e8 | LockedInline 30100 2a3a217a','2 login: LockedInline\'s two copies')
  local ordinary=CheckLockedInline('2 login',login)
  local p=byName.LockedInline
  eq(Hash(ordinary),'33e1ea9a','2: LockedInline: its ordinary Echoes')
  eq(p.fingerprint,ordinary,'2: LockedInline: its row fingerprint is its ordinary Echoes')
  local id=C.FindExactFingerprintId(p.fingerprint)
  eq(id,'legacy-dps-33e1ea9a-7d958d4f','2: LockedInline: the ID of its recovered build')
  local build=C.Get(id)
  eq(EchoText(build.echoes),ordinary,'2: LockedInline: the recovered build holds the copies\' ordinary Echoes')
  eq(Hash(F.Serialize(build.echoes)),'5bf384f5','2: LockedInline: the recovered Echo list')
  eq(#build.echoes,55,'2: LockedInline: the recovered Echo rows')
  check(not EchoText(build.echoes):find(tostring(LOCKED_SPELL),1,true),'2: LockedInline: the locked inline Echo is not in the recovered build')
  for _,s in ipairs({login,reload,after})do
   check(s.who:find(' LockedInline=legacy-dps-33e1ea9a-7d958d4f[verified,direct-or-unknown,LockedInline,MAGE,60]',1,true),s.tag..': LockedInline resolves to its recovered build')
  end
  for _,s in ipairs({reload,after})do
   eq(Count(s.reasons,'^LockedInline/LockedInline=exact%-current$'),1,s.tag..': LockedInline is exact-current')
  end
 end
 -- Reload and the inbound record: the same pairs are exact-current now.
 for _,s in ipairs({reload,after})do
  eq(s.copies,0,s.tag..': nothing is copied once the builds exist')
  eq(#s.puts,0,s.tag..': nothing is written again')
  eq(Count(s.reasons,'=exact%-current$'),#s.reasons,s.tag..': every pair is exact-current')
  eq(s.last.reused,N+1+T,s.tag..': the pass reuses every pair')
  eq(s.last.recovered,0,s.tag..': nothing is recovered twice')
  eq(s.last.rejected,0,s.tag..': nothing is rejected')
  eq(s.last.published,0,s.tag..': nothing is published')
  eq(s.catalogCount,N+1+T,s.tag..': the catalog is unchanged')
  eq(s.who,login.who,s.tag..': every character resolves to the same build')
  eq(s.followUpScheduled,false,s.tag..': no follow-up remains scheduled')
 end
 eq(reload.stats.jobs,1,'2 reload: one pass')
 eq(reload.stats.published,0,'2 reload: no publication')
 eq(after.stats.jobs,2,'2 record: one more pass')
 eq(after.stats.followUps,1,'2 record: through the one follow-up')
 eq(after.dpsRevision,1,'2 record: one DPS revision')
 eq(after.meta.completedDpsRevision,1,'2 record: the new revision is stamped')
end

------------------------------------------------------------------------
-- 3. One or more rows for every outcome the classifier reaches from saved
-- rows. Outcomes decided before a copy is needed: one category only, a
-- removed referenced build, an ineligible duration, a non-positive DPS
-- value, exact-current (modern and legacy rows), not a legacy protocol,
-- split class and unauthorized owner (one character's two rows, and two
-- characters sharing a loadout). Outcomes decided on the copies: build-ID
-- collision, missing / half / contradicted evidence, a removed historical
-- ID, and recovery (verified, unverified, through the plain-copy fallback
-- when resolution fails, and LockedInline, whose stored rows are complete
-- evidence only as resolved copies). A pair's two rows always carry one
-- fingerprint (pairs are formed by fingerprint), so a fingerprint mismatch
-- is reachable only through Repair.Classify directly (section 4).
do
 local players={{name='PrototypeTester',class='MAGE',dps={lk=39000,dummy=38000},isLocal=true,variant=30,ordinary=60}}
 local function Add(p) players[#players+1]=p end
 for i=1,4 do Add({name='Exact'..i,class='PRIEST',variant=100+i,dps={lk=20000+i,dummy=19000+i}}) end
 Add({name='Legacy1',class='MAGE',build='missing',variant=401,ordinary=60,dps={lk=30001,dummy=29001}})
 Add({name='OneCat',class='MAGE',build='missing',variant=430,ordinary=60,dps={dummy=28000}})
 Add({name='ShortDur',class='MAGE',variant=432,ordinary=60,dps={lk=27000,dummy=26000},duration={lk=5,dummy=180}})
 Add({name='ShortLegacy',class='MAGE',build='missing',variant=433,ordinary=60,dps={lk=27001,dummy=26001},duration={lk=120,dummy=3}})
 Add({name='Tomb',class='MAGE',build='tombstone',variant=434,ordinary=60,dps={lk=27002,dummy=26002}})
 Add({name='TombHist',class='MAGE',build='missing',variant=435,ordinary=60,dps={lk=27003,dummy=26003}})
 Add({name='NoEvid',class='MAGE',build='missing',variant=436,ordinary=60,dps={lk=27004,dummy=26004}})
 Add({name='ModernMissing',class='MAGE',build='missing',variant=437,ordinary=60,dps={lk=27005,dummy=26005}})
 Add({name='Unauth',class='MAGE',build='missing',variant=438,ordinary=60,dps={lk=27006,dummy=26006}})
 Add({name='Collide',class='MAGE',build='missing',variant=439,ordinary=60,dps={lk=27007,dummy=26007}})
 Add({name='Unverified',class='MAGE',build='missing',variant=440,ordinary=60,dps={lk=27008,dummy=26008}})
 Add({name='BadClaim',class='MAGE',build='missing',variant=441,ordinary=60,dps={lk=27009,dummy=26009}})
 Add({name='ZeroDps',class='MAGE',variant=442,ordinary=60,dps={lk=27010,dummy=26010}})
 Add({name='LegacyExact',class='MAGE',variant=443,ordinary=60,dps={lk=27011,dummy=26011}})
 Add({name='ClassSplit',class='MAGE',build='missing',variant=444,ordinary=60,dps={lk=27012,dummy=26012}})
 Add({name='HalfEvid',class='MAGE',build='missing',variant=445,ordinary=60,dps={lk=27013,dummy=26013}})
 Add({name='RetentionGone',class='MAGE',build='retention',variant=446,ordinary=60,dps={lk=27014,dummy=26014}})
 Add({name='ResolveFails',class='MAGE',build='missing',variant=447,ordinary=60,dps={lk=27015,dummy=26015}})
 -- Two characters, one legacy loadout: each category's best row is paired.
 Add({name='TwinA',class='MAGE',build='missing',variant=420,ordinary=60,dps={lk=31000,dummy=30500}})
 Add({name='TwinB',class='MAGE',build='missing',variant=420,ordinary=60,dps={lk=31500,dummy=30000}})
 Add({name='LockedInline',class='MAGE',build='missing',variant=448,ordinary=60,dps={lk=27016,dummy=26016}})
 local legacy={'Legacy1','OneCat','ShortLegacy','Tomb','TombHist','NoEvid','Unauth','Collide','Unverified','BadClaim',
  'LegacyExact','ClassSplit','HalfEvid','RetentionGone','ResolveFails','TwinA','TwinB','LockedInline'}
 local login,reload,after=Run('3',players,function(install)
  for i,name in ipairs(legacy)do Each(name,function(row) row.protocolVersion=2+i%5 end) end
  Each('NoEvid',function(row) row.echoes,row.evidenceKey=nil,nil end)
  do local _,l=Rows('Unauth');l.ownerKey='someoneelse@ebonhold' end
  Each('Collide',function(row) row.echoes,row.evidenceKey=nil,nil;row.buildId=byName.Exact1.buildId end)
  Each('Unverified',function(row) row.ownerVerified=nil end)
  Each('BadClaim',function(row) row.echoes[1].count=(row.echoes[1].count or 1)+1;row.evidenceKey=nil end)
  do local d=Rows('ZeroDps');d.dps=0 end
  do local _,l=Rows('ClassSplit');l.class='PRIEST' end
  do local _,l=Rows('HalfEvid');l.echoes,l.evidenceKey=nil,nil end
  Each('LockedInline',LockInline)
  local db=install()
  db.syncTombstones=db.syncTombstones or {}
  db.syncTombstones[HistoricalId(byName.TombHist.fingerprint)]={stamp=L.STAMP-7200,author='TombHist'}
  return db
 end,'Exact3')
 local EXPECT_LOGIN='BadClaim/BadClaim=insufficient-evidence ClassSplit/ClassSplit=insufficient-evidence Collide/Collide=build-id-collision Exact1/Exact1=exact-current '
  ..'Exact2/Exact2=exact-current Exact3/Exact3=exact-current Exact4/Exact4=exact-current HalfEvid/HalfEvid=insufficient-evidence '
  ..'Legacy1/Legacy1=recoverable-history LegacyExact/LegacyExact=exact-current LockedInline/LockedInline=recoverable-history '
  ..'ModernMissing/ModernMissing=insufficient-evidence '
  ..'NoEvid/NoEvid=insufficient-evidence PrototypeTester/PrototypeTester=exact-current ResolveFails/ResolveFails=recoverable-history '
  ..'RetentionGone/RetentionGone=recoverable-history ShortDur/ShortDur=duration-or-category ShortLegacy/ShortLegacy=duration-or-category '
  ..'TombHist/TombHist=recoverable-history TwinA/TwinB=unauthorized-owner Unauth/Unauth=unauthorized-owner Unverified/Unverified=recoverable-history '
  ..'ZeroDps/ZeroDps=insufficient-evidence'
 local EXPECT_LATER='BadClaim/BadClaim=insufficient-evidence ClassSplit/ClassSplit=insufficient-evidence Collide/Collide=build-id-collision Exact1/Exact1=exact-current '
  ..'Exact2/Exact2=exact-current Exact3/Exact3=exact-current Exact4/Exact4=exact-current HalfEvid/HalfEvid=insufficient-evidence '
  ..'Legacy1/Legacy1=exact-current LegacyExact/LegacyExact=exact-current LockedInline/LockedInline=exact-current '
  ..'ModernMissing/ModernMissing=insufficient-evidence '
  ..'NoEvid/NoEvid=insufficient-evidence PrototypeTester/PrototypeTester=exact-current ResolveFails/ResolveFails=exact-current '
  ..'RetentionGone/RetentionGone=exact-current ShortDur/ShortDur=duration-or-category ShortLegacy/ShortLegacy=duration-or-category '
  ..'TombHist/TombHist=recoverable-history TwinA/TwinB=unauthorized-owner Unauth/Unauth=unauthorized-owner Unverified/Unverified=exact-current '
  ..'ZeroDps/ZeroDps=insufficient-evidence'
 eq(table.concat(login.reasons,' '),EXPECT_LOGIN,'3 login: the verdict of every classified pair')
 eq(table.concat(reload.reasons,' '),EXPECT_LATER,'3 reload: the verdict of every classified pair')
 eq(table.concat(after.reasons,' '),EXPECT_LATER,'3 record: the verdict of every classified pair')
 local function Tally(s,want,label)
  local got={}
  for _,field in ipairs({'recoverable','recovered','reused','rejected','published','deferredOneCategory','deferredDurationOrCategory',
   'deferredStaleOrSuperseded','deferredInsufficientEvidence','deferredUnauthorizedOwner','deferredBuildIdCollision',
   'deferredIdentityCollision','deferredCatalogWrite','deferredNoCatalog','deferredNoDps'})do
   got[#got+1]=field..'='..tostring(s.last[field])
  end
  eq(table.concat(got,' '),want,label)
 end
 Tally(login,'recoverable=6 recovered=5 reused=6 rejected=14 published=1 deferredOneCategory=1 deferredDurationOrCategory=2 deferredStaleOrSuperseded=2 '
  ..'deferredInsufficientEvidence=6 deferredUnauthorizedOwner=2 deferredBuildIdCollision=1 deferredIdentityCollision=0 deferredCatalogWrite=0 '
  ..'deferredNoCatalog=0 deferredNoDps=0','3 login: the saved result of the pass')
 Tally(reload,'recoverable=1 recovered=0 reused=11 rejected=14 published=0 deferredOneCategory=1 deferredDurationOrCategory=2 deferredStaleOrSuperseded=2 '
  ..'deferredInsufficientEvidence=6 deferredUnauthorizedOwner=2 deferredBuildIdCollision=1 deferredIdentityCollision=0 deferredCatalogWrite=0 '
  ..'deferredNoCatalog=0 deferredNoDps=0','3 reload: the saved result of the pass')
 Tally(after,'recoverable=1 recovered=0 reused=11 rejected=14 published=0 deferredOneCategory=1 deferredDurationOrCategory=2 deferredStaleOrSuperseded=2 '
  ..'deferredInsufficientEvidence=6 deferredUnauthorizedOwner=2 deferredBuildIdCollision=1 deferredIdentityCollision=0 deferredCatalogWrite=0 '
  ..'deferredNoCatalog=0 deferredNoDps=0','3 record: the saved result of the pass')
 eq(login.copies,20,'3 login: only the ten pairs that reach the evidence checks are copied')
 eq(reload.copies,10,'3 reload: only the five pairs that reach the evidence checks are copied')
 eq(after.copies,10,'3 record: only the five pairs that reach the evidence checks are copied')
 -- Those pairs' copies, by content, and LockedInline's stored rows against its copies.
 do
  local atLogin={'BadClaim','Collide','HalfEvid','Legacy1','LockedInline','NoEvid','ResolveFails','RetentionGone','TombHist','Unverified'}
  local later={'BadClaim','Collide','HalfEvid','NoEvid','TombHist'}
  local copied=CopiedOf(login,atLogin)
  eq(#copied,20,'3 login: two copies for each of the ten pairs')
  eq(Hash(table.concat(copied,'\n')),'65461b33','3 login: the copies of the ten pairs')
  eq(table.concat(CopiedOf(login,{'LockedInline'}),' | '),'LockedInline 26016 1f98cc7a | LockedInline 27016 31cd4315','3 login: LockedInline\'s two copies')
  for _,s in ipairs({reload,after})do
   copied=CopiedOf(s,later)
   eq(#copied,10,s.tag..': two copies for each of the five pairs')
   eq(Hash(table.concat(copied,'\n')),'0ef9de4a',s.tag..': the copies of the five pairs')
  end
  CheckLockedInline('3 login',login)
 end
 eq(#login.puts,5,'3 login: catalog writes')
 do
  local hash,count=WritesHashWithout(login,'LockedInline')
  eq(count,4,'3 login: four of the catalog writes are the other recovered builds')
  eq(hash,'0b8b7119','3 login: the recovered builds handed to the catalog')
 end
 eq(login.putsHash,'3d8f0a72','3 login: the recovered builds handed to the catalog, LockedInline\'s among them')
 eq(#reload.puts+#after.puts,0,'3 later passes: nothing is written again')
 eq(login.stats.affected,1,'3 login: build-ID collisions counted')
 eq(login.stats.published,1,'3 login: one publication')
 eq(login.who,'PrototypeTester=lbfx-b-1 Exact1=lbfx-b-2 Exact2=lbfx-b-3 Exact3=lbfx-b-4 Exact4=lbfx-b-5 '
  ..'Legacy1=legacy-dps-4bd9c3f9-3a3c424e[verified,direct-or-unknown,Legacy1,MAGE,60] OneCat=nil ShortDur=lbfx-b-8 ShortLegacy=nil Tomb=nil TombHist=nil '
  ..'NoEvid=nil ModernMissing=nil Unauth=nil Collide=nil Unverified=legacy-dps-6f8c374f-393fda04[unverified,direct-or-unknown,Unverified,MAGE,60] '
  ..'BadClaim=nil ZeroDps=lbfx-b-18 LegacyExact=lbfx-b-19 ClassSplit=nil HalfEvid=nil '
  ..'RetentionGone=legacy-dps-3b5cf2b9-510956e[verified,direct-or-unknown,RetentionGone,MAGE,60] '
  ..'ResolveFails=legacy-dps-5ae58e1a-249930cf[verified,direct-or-unknown,ResolveFails,MAGE,60] TwinA=nil TwinB=nil '
  ..'LockedInline=legacy-dps-715b6cbb-3b0f0f70[verified,direct-or-unknown,LockedInline,MAGE,60]','3 login: the exact build of every character')
 eq(reload.who,login.who,'3 reload: every character resolves to the same build')
 eq(after.who,login.who,'3 record: every character resolves to the same build')
 eq(login.stats.failures+reload.stats.failures+after.stats.failures,0,'3: no failure in any session')
 eq(after.stats.jobs,2,'3 record: one more pass')
 eq(after.meta.completedDpsRevision,1,'3 record: the new revision is stamped')
 do
  local p=byName.LockedInline
  local build=Nexus.BuildCatalog.Get(Nexus.BuildCatalog.FindExactFingerprintId(p.fingerprint))
  eq(EchoText(build.echoes),EchoText(p.dpsOrdinary),'3: LockedInline: the recovered build holds the copies\' ordinary Echoes')
  eq(Hash(F.Serialize(build.echoes)),'2a9d5fd6','3: LockedInline: the recovered Echo list')
  eq(build.echoCount,60,'3: LockedInline: recovered Echo count')
  eq(build.fingerprint,p.fingerprint,'3: LockedInline: the recovered fingerprint is the row fingerprint')
 end
end

------------------------------------------------------------------------
-- 4. Repair.Classify directly. Without a callback the given rows are used as
-- they are. With one, it is called once and only when the Echo evidence is
-- about to be read; every earlier verdict is reached without it. Given as
-- they are, LockedInline's stored rows are not evidence and its copies are.
do
 local D,E=Nexus.DpsCapture,Nexus.LoadoutEvidence
 local store=rawget(rawget(NexusDB,'authorityBundle') or NexusDB,'dpsCapture').characterBest
 local function Stored(name)
  local dummy,lk
  for _,row in pairs(store.dummy)do if row.player==name then dummy=row end end
  for _,row in pairs(store.lk)do if row.player==name then lk=row end end
  return assert(dummy,name..' dummy row'),assert(lk,name..' lk row')
 end
 local dummy,lk=Stored('Unverified')
 local build=Nexus.BuildCatalog.Get(Nexus.BuildCatalog.FindExactFingerprintId(dummy.fingerprint))
 local other=Nexus.BuildCatalog.Get(byName.Exact1.buildId)
 check(build and other and E.OrdinaryCompleteness(build).complete,'4: setup: a complete exact build and another build')
 local calls=0
 local function Copies() calls=calls+1;return D.MaterializeRecord(dummy),D.MaterializeRecord(lk) end
 local function Verdict(input,callback)
  calls=0
  local result=R.Classify(input,callback)
  return result.reason..'/'..tostring(result.qualified)..'/'..tostring(result.recoverable)..'/'..tostring(result.collision)
   ..'/'..tostring(result.ownership)..'/'..calls
 end
 local resolvedDummy,resolvedLk=D.MaterializeRecord(dummy),D.MaterializeRecord(lk)
 -- Without a callback: rows as given.
 eq(Verdict({build=build,dummy=resolvedDummy,lk=resolvedLk}),'exact-current/true/false/false/none/0','4: resolved rows, exact build')
 eq(Verdict({dummy=resolvedDummy,lk=resolvedLk}),'recoverable-history/false/true/false/unverified/0','4: resolved rows, no build')
 eq(Verdict({build=other,dummy=resolvedDummy,lk=resolvedLk}),'recoverable-history/false/true/true/unverified/0','4: resolved rows, another build under the ID')
 eq(Verdict({catalogAvailable=false,dummy=resolvedDummy,lk=resolvedLk}),'no-catalog/false/false/false/none/0','4: no catalog')
 eq(Verdict({}),'no-dps/false/false/false/none/0','4: no rows')
 eq(Verdict({dummy=resolvedDummy}),'one-category/false/false/false/none/0','4: one row')
 do
  local storedDummy,storedLk=Stored('LockedInline')
  local ordinary=EchoText(byName.LockedInline.dpsOrdinary)
  eq(EchoText(storedDummy.echoes),ordinary..','..LOCKED_SPELL..'x1L','4: setup: LockedInline\'s saved dummy row still holds the locked inline Echo')
  eq(EchoText(storedLk.echoes),ordinary..','..LOCKED_SPELL..'x1L','4: setup: LockedInline\'s saved lk row still holds the locked inline Echo')
  local copyDummy,copyLk=D.MaterializeRecord(storedDummy),D.MaterializeRecord(storedLk)
  check(copyDummy~=storedDummy and copyLk~=storedLk,'4: setup: LockedInline\'s copies are new tables')
  eq(EchoText(copyDummy.echoes),ordinary,'4: setup: LockedInline\'s dummy copy holds the ordinary Echoes only')
  eq(EchoText(copyLk.echoes),ordinary,'4: setup: LockedInline\'s lk copy holds the ordinary Echoes only')
  eq(Verdict({dummy=storedDummy,lk=storedLk}),'insufficient-evidence/false/false/false/none/0','4: LockedInline\'s stored rows as given, no build')
  eq(Verdict({dummy=copyDummy,lk=copyLk}),'recoverable-history/false/true/false/verified/0','4: LockedInline\'s copies as given, no build')
  eq(Verdict({dummy=copyDummy,lk=storedLk}),'insufficient-evidence/false/false/false/none/0','4: one copy and one stored row of LockedInline, no build')
 end
 -- With a callback: stored rows first, copies on demand.
 eq(Verdict({build=build,dummy=dummy,lk=lk},Copies),'exact-current/true/false/false/none/0','4: stored rows, exact build: no copy')
 eq(Verdict({dummy=dummy,lk=lk},Copies),'recoverable-history/false/true/false/unverified/1','4: stored rows, no build: one copy call')
 eq(Verdict({build=other,dummy=dummy,lk=lk},Copies),'recoverable-history/false/true/true/unverified/1','4: stored rows, another build: one copy call')
 eq(Verdict({dummy=dummy,lk=lk,superseded=true},Copies),'stale-or-superseded/false/false/false/none/0','4: superseded: no copy')
 eq(Verdict({catalogAvailable=false,dummy=dummy,lk=lk},Copies),'no-catalog/false/false/false/none/0','4: no catalog: no copy')
 eq(Verdict({dummy=dummy},Copies),'one-category/false/false/false/none/0','4: one row: no copy')
 local function With(row,field,value) local copy=L.Copy(row);copy[field]=value;return copy end
 eq(Verdict({dummy=With(dummy,'duration',3),lk=lk},Copies),'duration-or-category/false/false/false/none/0','4: ineligible duration: no copy')
 eq(Verdict({dummy=With(dummy,'category','lk'),lk=lk},Copies),'duration-or-category/false/false/false/none/0','4: wrong category: no copy')
 eq(Verdict({dummy=With(dummy,'fingerprint','200001x1'),lk=lk},Copies),'insufficient-evidence/false/false/false/none/0','4: fingerprint mismatch: no copy')
 eq(Verdict({dummy=With(dummy,'dps',0),lk=lk},Copies),'insufficient-evidence/false/false/false/none/0','4: non-positive DPS: no copy')
 eq(Verdict({dummy=With(dummy,'protocolVersion',7),lk=lk},Copies),'insufficient-evidence/false/false/false/none/0','4: not a legacy protocol: no copy')
 eq(Verdict({dummy=With(dummy,'class','PRIEST'),lk=lk},Copies),'insufficient-evidence/false/false/false/none/0','4: split class: no copy')
 eq(Verdict({dummy=With(dummy,'ownerVerified',true),lk=With(lk,'ownerKey','someoneelse@ebonhold')},Copies),
  'unauthorized-owner/false/false/false/unauthorized/0','4: unauthorized owner: no copy')
 eq(Verdict({dummy=dummy,lk=lk},function() calls=calls+1;return nil,nil end),'insufficient-evidence/false/false/false/none/1','4: a callback without copies is insufficient evidence')
 eq(Verdict({dummy=dummy,lk=lk},function() calls=calls+1;return D.MaterializeRecord(dummy),nil end),'insufficient-evidence/false/false/false/none/1','4: one missing copy is insufficient evidence')
end

print('PASS legacy_repair_deferred_copies: exact-current profile copies nothing, legacy rows recovered from copies of their own pairs only, a pair whose stored rows are evidence only as copies, every saved-row outcome, direct classification with and without the copy callback checks='..checks)
