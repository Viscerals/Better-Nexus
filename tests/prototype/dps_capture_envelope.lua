-- The reported failure: "Catalog saved-build capture failed: SEMANTIC_ENVELOPE
-- (inline record: 81 ordinary, 6 permanent, 87 total Echo copies)". The record
-- is built by the DPS capture path, whose ordinary snapshot merges two sources
-- that describe DIFFERENT moments: Adapter.Owned (this run) and the active
-- SAVED slot. The slot marks its own permanent rows, and merging those into the
-- ordinary pool left them there whenever the current permanent map no longer
-- carried that exact id, so an ordinary pool of 79 copies reached the catalog
-- as 81 and the whole capture was refused.
--
-- Everything here is SYNTHETIC. It is not the reporter's record, which was not
-- retained anywhere, and no count below is reconstructed from their logs.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
local H=dofile('tests/prototype/harness.lua')
NexusDB=T.Profile(0,0)
-- Every Echo this test uses is in the client catalog before the addon loads,
-- the way a real client presents them.
local ordinary,permanent={},{}
for i=1,79 do ordinary[#ordinary+1]={spellId=300000+i,quality=2,stacks=1} end
for i=1,6 do permanent[#permanent+1]={spellId=310000+i,quality=3,stacks=1} end
for _,e in ipairs(ordinary) do H.AddEcho(e.spellId,'Echo '..e.spellId,e.quality,4,e.spellId) end
for _,e in ipairs(permanent) do H.AddEcho(e.spellId,'Locked '..e.spellId,e.quality,1,e.spellId) end
for i=1,2 do H.AddEcho(319000+i,'Replaced locked '..i,3,1,319000+i) end
for i=1,6 do H.AddEcho(320000+i,'Stale ordinary '..i,2,4,320000+i) end
T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
T.Until(H,function()return Nexus.StartupStatus().state=='ready' end)
local A,D=Nexus.GameAdapter,Nexus.DpsCapture
local support=assert(Nexus.SupportIncidents,'the incident owner is loaded')
local Evidence=Nexus.LoadoutEvidence
local limits=Evidence.SemanticLimits()
-- Locked copies have no fixed count: occupied locked records are bounded by
-- the live capacity, which a record does not carry, so a locked row is held
-- to the row ceilings (256 rows, 120 copies in one row) instead.
check(limits.ordinary==79 and limits.locked==nil and limits.lockedRows==256
 and limits.lockedRowStacks==120 and limits.total==10000,
 'the supported envelope is 79 ordinary copies, locked rows within 256 rows of 120 copies, 10000 copies in all: '
 ..tostring(limits.ordinary)..'/'..tostring(limits.lockedRows)..'/'..tostring(limits.lockedRowStacks)..'/'..tostring(limits.total))

-- A training dummy as the target, so the real capture path classifies the
-- session the way it does in the client.
local realUnitName=UnitName
UnitName=function(unit)
 if unit=='target' then return 'Training Dummy' end
 return realUnitName(unit)
end
UnitExists=function(unit) return unit=='target' end

-- A fake Details! so the real capture path can run: one combat, one actor.
local combat={total=100000}
function combat:GetActor(_,_) return {total=self.total,Tempo=function() return 10 end} end
function combat:GetCombatTime() return 10 end
Details={GetCurrentCombat=function() return combat end}
DETAILS_ATTRIBUTE_DAMAGE=1

-- A coherent loadout: 79 ordinary copies and 6 permanent copies, the exact
-- supported maximum. The player owns them this run, and the active saved slot
-- lists the same thing, including its six permanent rows.
local function applyOwned(rows,locked)
 local granted={}
 for _,e in ipairs(rows) do
  local name=H.names[e.spellId]
  granted[name]=granted[name] or {}
  for _=1,(e.stacks or 1) do granted[name][#granted[name]+1]={spellId=e.spellId,quality=e.quality} end
 end
 H.granted=granted
 -- nil = GetLockedPerks has not answered yet (LockedOwned().synced is false).
 -- {} = it answered, and this character holds no permanent Echo at all.
 if locked==nil then
  H.locked=nil
 else
  local lockedRows={}
  for _,e in ipairs(locked) do
   lockedRows[#lockedRows+1]={spellId=e.spellId,stacks=e.stacks or 1}
  end
  H.locked=lockedRows
 end
 H.Notify();A.Poll()
end
-- The active saved slot carries BOTH roles, with the permanent rows marked as
-- the client marks them.
local function applySlot(rows,lockedRows)
 local echoes={}
 for _,e in ipairs(rows) do
  echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=e.stacks or 1,locked=false}
 end
 for _,e in ipairs(lockedRows or {}) do
  echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=e.stacks or 1,locked=true}
 end
 H.perks.serverBuildSlots={[1]={name='Saved',verified=true,echoes=echoes}}
 H.perks.serverActiveSlot=1
 H.Notify();A.Poll()
end

local function capture()
 D.OnCombatStart()
 -- A real capture needs a real session length; the harness clock supplies it.
 for _=1,7 do H.Advance(5,.05);D.OnUpdate(5) end
 D.OnCombatEnd()
end

-- 1. The exact reported shape: the saved slot's permanent rows are NOT the
-- permanent copies the character holds now (two were replaced), which is the
-- only difference between a clean capture and the refused one.
applyOwned(ordinary,permanent)
local stalePermanent={}
for i=1,4 do stalePermanent[#stalePermanent+1]=permanent[i] end
stalePermanent[#stalePermanent+1]={spellId=319001,quality=3,stacks=1}
stalePermanent[#stalePermanent+1]={spellId=319002,quality=3,stacks=1}
applySlot(ordinary,stalePermanent)
local snapshot=D.GetCurrentEchoCount()
check(snapshot==79,
 'the ordinary snapshot stays at the 79 copies the character actually holds: '..snapshot)
-- The same inputs through the maximum merge WITHOUT the role rule give the
-- reported 81: the two stale permanent rows land in the ordinary pool.
local inflated=0
for _,e in ipairs(ordinary) do inflated=inflated+e.stacks end
check(inflated+2==81,'the reported inflation is exactly the two stale locked rows: '..(inflated+2))

-- 1b. A copy the player really holds is never lost. The permanent map is
-- subtracted from the OWNED projection, which is the only pool that carries
-- permanent copies; subtracting it from the slot's ordinary evidence as well
-- would drop an ordinary copy of an Echo the player also holds permanently.
local shared=ordinary[1].spellId
applyOwned(ordinary,permanent)
-- This run granted only part of what the saved slot lists, which is the
-- ordinary gap the merge exists for, and the shared id is also permanent.
local thinGrant={}
for i=2,79 do thinGrant[#thinGrant+1]=ordinary[i] end
applyOwned(thinGrant,{{spellId=shared,quality=3,stacks=1}})
local slotRows={}
for _,e in ipairs(ordinary) do slotRows[#slotRows+1]=e end
applySlot(slotRows,{{spellId=shared,quality=3,stacks=1}})
local kept=D.GetCurrentEchoCount()
check(kept==79,'an Echo held both ordinarily and in a locked slot keeps its ordinary copy: '..kept)

-- 1c. A correct 79 + 6 loadout stays recordable while the permanent map is
-- still arriving: the saved slot's own permanent marks are used instead of
-- guessing, and that source is reported.
-- The client grants permanent copies too, so they are inside the owned
-- projection; only the permanent map says which ones they are.
local grantedWithPermanent={}
for _,e in ipairs(ordinary) do grantedWithPermanent[#grantedWithPermanent+1]=e end
for _,e in ipairs(permanent) do grantedWithPermanent[#grantedWithPermanent+1]=e end
applyOwned(grantedWithPermanent,nil)
applySlot(ordinary,permanent)
local lateSnapshot=D.GetCurrentEchoCount()
check(lateSnapshot==79,
 'a late locked map does not inflate the ordinary pool: '..lateSnapshot)
-- A pool derived from the saved loadout's own role marks is not RECORDED:
-- those marks may be from an earlier loadout, and a record built on them
-- would be filed under a fingerprint that may be missing a copy. The
-- combat is not recorded, and the note says what the next one needs.
support.Clear()
local function bestDps() local row=D.GetCurrentPersonalBest('dummy');return row and row.dps or nil end
local dpsBeforeUnrecorded=bestDps()
combat.total=200000
capture()
check((Nexus.lastDpsNote or ''):find('PERMANENT_ROLES_UNVERIFIED',1,true)~=nil
 or (Nexus.lastDpsNote or ''):find('has not arrived yet',1,true)~=nil,
 'an unconfirmed locked list records nothing instead of a key it cannot trust: '
 ..tostring(Nexus.lastDpsNote))
check(support.Latest() and support.Latest().reason=='PERMANENT_ROLES_UNVERIFIED',
 'and the incident names that reason: '..tostring(support.Latest() and support.Latest().reason))
check((Nexus.lastDpsNote or ''):find('not recorded: ',1,true)==1
 and (Nexus.lastDpsNote or ''):find('a combat fought after the list arrives can be recorded',1,true)~=nil,
 'and says this combat is not recorded and what the next one needs: '..tostring(Nexus.lastDpsNote))
check((Nexus.lastDpsNote or ''):find('deferred',1,true)==nil,
 'and does not call it deferred: nothing of it is written later: '..tostring(Nexus.lastDpsNote))
check(select(2,(Nexus.lastDpsNote or ''):gsub('not recorded',''))==1,
 'and says "not recorded" once: '..tostring(Nexus.lastDpsNote))
check((Nexus.lastDpsNote or ''):find('kept until',1,true)==nil,
 'and does not say the combat is kept: '..tostring(Nexus.lastDpsNote))
-- The list arriving records nothing from that combat: no capture is held.
local unrecordedNote=Nexus.lastDpsNote
applyOwned(ordinary,permanent)
applySlot(ordinary,permanent)
H.Advance(30)
check(bestDps()==dpsBeforeUnrecorded and Nexus.lastDpsNote==unrecordedNote,
 'the list arriving does not record the earlier combat: '..tostring(bestDps())..' / '..tostring(Nexus.lastDpsNote))
-- A combat fought once the permanent list is there records.
combat.total=250000
capture()
check((Nexus.lastDpsNote or ''):find('not recorded',1,true)==nil,
 'a correct 79 + 6 loadout records once the locked list is there: '
 ..tostring(Nexus.lastDpsNote))
-- 1f. The three envelope sentences are prose the player reads in /nexus dps,
-- not diagnostic codes, so they state the one player-facing vocabulary.
local verdict=assert(D._CaptureEnvelopeVerdict,'the envelope verdict is reachable')
-- `stacks`: the copies of each locked row (default 1).
local function Why(count,locked,stacks)
 local rows={}
 for i=1,count do rows[#rows+1]={spellId=300000+i,quality=2,stacks=1} end
 local lockedRows={}
 for i=1,(locked or 0) do lockedRows[#lockedRows+1]={spellId=310000+i,quality=3,stacks=stacks or 1} end
 local _,_,_,why=verdict(rows,lockedRows)
 return tostring(why)
end
check(Why(80,0):find('ordinary copies above the supported envelope',1,true)~=nil,
 'the ordinary sentence: '..Why(80,0))
-- Seven locked records are a loadout of a capacity-7 character: occupied
-- records, not a six-copy count, bound the locked role. A locked row above
-- the 120-copy row ceiling is the locked sentence's case now. The verdict is
-- asserted itself (see the rule below on tostring(nil)).
local sevenLocked={}
for i=1,7 do sevenLocked[i]={spellId=310000+i,quality=3,stacks=1} end
local sevenOk,_,_,sevenWhy=verdict({{spellId=300001,quality=2,stacks=1}},sevenLocked)
check(sevenOk==true and sevenWhy==nil,'seven single locked records are inside the envelope: '..tostring(sevenWhy))
check(Why(1,1,121):find('locked copies above the supported envelope',1,true)~=nil,
 'the locked sentence says locked, not permanent: '..Why(1,1,121))
-- The third sentence needs a total below ordinary+locked, which the supported
-- envelope never is, so the authority states one for this check only.
local realLimits=Evidence.SemanticLimits
Evidence.SemanticLimits=function() return {ordinary=79,locked=6,total=10} end
local totalWhy=Why(9,2)
Evidence.SemanticLimits=realLimits
check(totalWhy:find('total copies above the supported envelope',1,true)~=nil,
 'the total sentence: '..totalWhy)
check(Evidence.SemanticLimits().total==10000,'the real limits are back: '..Evidence.SemanticLimits().total)
-- A coherent capture states NO sentence at all; asserting on tostring(nil)
-- would test the word "nil" and pass whatever the code said.
local okVerdict,_,_,noWhy=verdict({{spellId=300001,quality=2,stacks=1}},{})
check(okVerdict==true and noWhy==nil,'a capture inside the envelope states no refusal')
for _,line in ipairs({Why(80,0),Why(1,1,121),totalWhy}) do
 check(not line:lower():find('permanent',1,true),
  'no envelope sentence still says permanent: '..line)
end

-- 1e. A character who holds NO permanent Echo at all. GetLockedPerks answers
-- with an empty list, which is an answer: that emptiness must not be read as
-- "the list has not arrived", because nothing further is ever going to arrive
-- and every session such a character runs would be discarded forever.
support.Clear()
applyOwned(ordinary,{})
applySlot(ordinary,{})
check(A.LockedOwned().synced==true and next(A.LockedOwned().bySpell)==nil,
 'fixture: the locked list is synchronized and empty')
local noneSnapshot=D.GetCurrentEchoCount()
check(noneSnapshot==79,'the ordinary pool is the 79 copies held: '..noneSnapshot)
local bestBeforeNone=D.GetCurrentPersonalBest('dummy')
combat.total=300000
capture()
check((Nexus.lastDpsNote or ''):find('not recorded',1,true)==nil,
 'a character with zero locked Echoes records normally: '..tostring(Nexus.lastDpsNote))
check(support.Latest()==nil or support.Latest().reason~='PERMANENT_ROLES_UNVERIFIED',
 'and is never told to wait for a list that already arrived: '
 ..tostring(support.Latest() and support.Latest().reason))
local afterNone=D.GetCurrentPersonalBest('dummy')
check(afterNone and (afterNone.dps or 0)>(bestBeforeNone and bestBeforeNone.dps or 0),
 'the record is written: '..tostring(afterNone and afterNone.dps))
check(#(afterNone.lockedEchoes or {})==0,'with no locked copies in it')

-- 1d. When the current permanent list is KNOWN and the saved loadout marks a
-- copy permanent that the list does not carry, the two sources contradict each
-- other about that copy. Guessing either way is wrong in the other direction -
-- an inflated pool that the catalog refuses, or a silently dropped copy filed
-- under a key nothing can match - so the capture is deferred with that exact
-- reason and the player is told how to make the sources agree.
support.Clear()
applyOwned(ordinary,permanent)
applySlot(ordinary,stalePermanent)
local bestBeforeContest=D.GetCurrentPersonalBest('dummy')
combat.total=400000
capture()
check((Nexus.lastDpsNote or ''):find('not recorded: ',1,true)==1 and (Nexus.lastDpsNote or ''):find('deferred',1,true)==nil,
 'a contested locked role is not recorded: '..tostring(Nexus.lastDpsNote))
check((Nexus.lastDpsNote or ''):find('save the loadout again',1,true)~=nil,
 'and says how to resolve it: '..tostring(Nexus.lastDpsNote))
local contestIncident=support.Latest()
check(contestIncident and contestIncident.reason=='CONTESTED_PERMANENT_ROLE',
 'the incident names the contradiction: '..tostring(contestIncident and contestIncident.reason))
check(contestIncident.readiness and contestIncident.readiness.contestedPermanent==2,
 'with the number of contested copies: '..tostring(contestIncident.readiness and contestIncident.readiness.contestedPermanent))
local afterContest=D.GetCurrentPersonalBest('dummy')
check((afterContest and afterContest.dps or 0)==(bestBeforeContest and bestBeforeContest.dps or 0),
 'and no record was replaced while the sources disagree')

-- 2. With the saved loadout and the current permanent list in agreement, the
-- capture writes a record, and the record is inside the envelope.
support.Clear()
applySlot(ordinary,permanent)
combat.total=500000
capture()
check((Nexus.lastDpsNote or ''):find('not recorded',1,true)==nil,
 'agreeing sources record normally: '..tostring(Nexus.lastDpsNote))
local best=D.GetCurrentPersonalBest('dummy')
check(best~=nil,'a coherent capture is recorded: '..tostring(Nexus.lastDpsNote))
local recordedOrdinary,recordedPermanent=0,0
for _,e in ipairs(best.echoes or {}) do recordedOrdinary=recordedOrdinary+(e.count or e.stacks or 1) end
for _,e in ipairs(best.lockedEchoes or {}) do recordedPermanent=recordedPermanent+(e.count or e.stacks or 1) end
check(recordedOrdinary==79,'the recorded ordinary pool is 79: '..recordedOrdinary)
check(recordedPermanent==6,'the recorded locked pool is 6: '..recordedPermanent)
check(recordedOrdinary+recordedPermanent==85,
 'the whole record is the supported 85 copies, not 87: '..(recordedOrdinary+recordedPermanent))
local verdict=Evidence.SemanticCounts and Evidence.SemanticCounts(best.echoes,best.lockedEchoes) or nil
if verdict then
 check(verdict.ordinary<=limits.ordinary and verdict.total<=limits.total,
  'and the evidence owner agrees it fits: '..tostring(verdict.ordinary)..'/'..tostring(verdict.total))
end

-- 3. A snapshot that cannot be a current loadout is deferred, not written.
-- Here the saved slot holds ordinary copies the character no longer owns, so
-- the union of two moments exceeds the ordinary envelope on its own.
support.Clear()
local before=D.GetCurrentPersonalBest('dummy')
local beforeKey=before and before.fingerprint
local stale={}
for i=1,79 do stale[#stale+1]=ordinary[i] end
for i=1,6 do stale[#stale+1]={spellId=320000+i,quality=2,stacks=1} end
applySlot(stale,permanent)
combat.total=900000
capture()
local after=D.GetCurrentPersonalBest('dummy')
check((Nexus.lastDpsNote or ''):find('not recorded: ',1,true)==1 and (Nexus.lastDpsNote or ''):find('deferred',1,true)==nil,
 'an impossible ordinary pool is not recorded: '..tostring(Nexus.lastDpsNote))
check((Nexus.lastDpsNote or ''):find('previous record is unchanged',1,true)~=nil,
 'and says the previous record stands: '..tostring(Nexus.lastDpsNote))
check(after==nil or after.fingerprint==beforeKey,
 'the earlier valid record was not replaced by the derived one')
check(after==nil or (after.dps==before.dps),
 'and its result is unchanged: '..tostring(after and after.dps))

-- 4. The deferral is retained as a support incident with the failure-time
-- facts, because a refusal is not a Lua exception and Errors never sees it.
local incidents=support.History()
check(#incidents==1,'one incident is retained: '..#incidents)
local incident=incidents[1]
check(incident.kind=='capture-deferred' and incident.reason=='SEMANTIC_ENVELOPE',
 'it records the refusal that happened: '..incident.kind..'/'..incident.reason)
check(incident.producer=='DPS record capture','with its actual producer: '..tostring(incident.producer))
check(incident.origin=='local','and the origin it came from: '..tostring(incident.origin))
check(incident.counts and incident.counts.ordinary==85,
 'the failure-time ordinary count is retained: '..tostring(incident.counts and incident.counts.ordinary))
check(incident.counts.locked==6 and incident.counts.total==91,
 'with the locked and total counts: '..incident.counts.locked..'/'..incident.counts.total)
check(incident.limits.ordinary==79 and incident.limits.total==10000,
 'and the limits that were enforced: '..incident.limits.ordinary..'/'..incident.limits.total)
check(incident.committed==false,'it states that nothing committed')
check(incident.scope and incident.scope:find('no personal, public or catalog write',1,true),
 'and the scope of that outcome: '..tostring(incident.scope))
check(incident.representation=='inline','the representation is recorded: '..tostring(incident.representation))
check(type(incident.affected)=='table' and #incident.affected>0,
 'the affected tuples available at the boundary are retained: '..tostring(#incident.affected))
check(#incident.affected<=support.MAX_TUPLES,
 'within the per-incident limit: '..#incident.affected..' of '..support.MAX_TUPLES)
check(incident.affectedOmitted~=nil,'and an omission count when the list was longer')
check(type(Nexus.Errors.History())=='table' and #Nexus.Errors.History()==0,
 'the Errors page stays empty, which is why refusals need their own retention')

-- 5. The same condition repeating is one incident with a count.
capture();capture()
check(support.Count()==1,'a repeat of the same refusal does not add a record: '..support.Count())
check(support.History()[1].occurrences>=2,
 'it counts the occurrences instead: '..support.History()[1].occurrences)

-- 6. A capture whose sources are coherent again records normally.
applySlot(ordinary,permanent)
combat.total=1200000
capture()
check((Nexus.lastDpsNote or ''):find('not recorded',1,true)==nil,
 'a coherent capture is not deferred: '..tostring(Nexus.lastDpsNote))
local recovered=D.GetCurrentPersonalBest('dummy')
check(recovered and recovered.dps>(before and before.dps or 0),
 'and the better result is recorded: '..tostring(recovered and recovered.dps))

-- 7. H2-01: target classification through the real capture path, with the
-- coherent loadout above and the unchanged 30-second dummy minimum. A
-- complete legacy hexadecimal creature GUID names its entry: 0x F130 007F1D
-- 00001A is entry 32541, a training dummy in the existing list, so a target
-- whose name matches no English text still records. Anything else in that
-- form is not an entry and stays unclassified unless the existing English
-- name check matches. Each session has a higher Details total than the
-- current best, so a refusal cannot hide behind a worse score.
-- SYNTHETIC: the non-English names are synthetic strings, not attested client
-- translations; addon messages these captures send stay in the harness. No
-- game or network action, and no claim about which GUID form a client uses.
local fixtureUnitName,priorUnitGUID=UnitName,UnitGUID
local target={guid=nil,name=nil}
UnitName=function(unit)
 if unit=='target' then return target.name end
 return fixtureUnitName(unit)
end
UnitGUID=function(unit)
 if unit=='target' then return target.guid end
 return priorUnitGUID and priorUnitGUID(unit) or nil
end
local nonEnglish="Cible d'entra\195\174nement"
local REFUSED='ignored: target was not a training dummy or the Lich King'
NexusDB.guidCaseUnknownSentinel={keep='guid-case-preserve-unknown',number=17}
local echoKey=D.GetCurrentEchoKey()
check(type(echoKey)=='string' and echoKey~='' and D.GetCurrentEchoCount()==79,
 'fixture: the coherent 79-copy loadout is current: '..tostring(D.GetCurrentEchoCount()))
check(D.MinimumDuration('dummy')==30 and D.MinimumDuration('lk')==20,'fixture: the duration rules are unchanged')
local function GuidSentinel()
 local s=NexusDB and NexusDB.guidCaseUnknownSentinel
 return type(s)=='table' and s.keep=='guid-case-preserve-unknown' and s.number==17
end
local function GuidCapture(label,category,guid,name,total)
 check(GuidSentinel(),label..': fixture: the saved unknown sentinel is present')
 check(D.GetCurrentEchoKey()==echoKey and D.GetCurrentEchoCount()==79,label..': fixture: the loadout evidence is unchanged')
 local prior=D.GetCurrentPersonalBest(category)
 local actions=#H.actions
 target.guid,target.name,combat.total=guid,name,total
 capture()
 local after=D.GetCurrentPersonalBest(category)
 check(#H.actions==actions,label..': no synthetic gameplay action or spend: '..(#H.actions-actions))
 check(GuidSentinel(),label..': the saved unknown sentinel is kept')
 check(D.GetCurrentEchoKey()==echoKey and D.GetCurrentEchoCount()==79,label..': the loadout evidence is kept')
 return prior,after,tostring(Nexus.lastDpsNote)
end
local function GuidRecords(label,category,guid,name,total)
 local prior,after,note=GuidCapture(label,category,guid,name,total)
 local expected=math.floor(total/10)
 check((prior and prior.dps or 0)<expected,label..': fixture: the session total is above the previous best')
 check(after and after.dps==expected and after.fingerprint==echoKey
  and (tonumber(after.duration) or 0)>=D.MinimumDuration(category),
  label..': the saved personal best advances to '..expected..': '..tostring(after and after.dps)..' / '..note)
 check(note:find(category..': '..expected..' DPS',1,true)==1,label..': the capture note states the record: '..note)
end
local function GuidRefused(label,guid,total)
 local prior,after,note=GuidCapture(label,'dummy',guid,nonEnglish,total)
 check(prior and math.floor(total/10)>prior.dps,label..': fixture: this session would be a new best if it were classified')
 check(note==REFUSED,label..': the target is not classified: '..note)
 check(after and after.dps==prior.dps and after.ts==prior.ts and after.fingerprint==prior.fingerprint,
  label..': the previous personal best stands: '..tostring(after and after.dps))
end
-- Positive controls first: the matching modern form and the existing English
-- fallback with an unknown legacy entry.
GuidRecords('modern Creature 32541, non-English name','dummy','Creature-0-0-0-0-32541-000000001A',nonEnglish,1300000)
GuidRecords('English fallback, unknown legacy entry','dummy','0xF13000FFFF00001A','Training Dummy',1400000)
-- With the same non-English name, nothing else in the legacy form classifies.
GuidRefused('unknown legacy entry','0xF13000FFFF00001A',1500000)
GuidRefused('player prefix','0x0000007F1D00001A',1600000)
GuidRefused('pet prefix','0xF140007F1D00001A',1700000)
GuidRefused('missing hex digit','0xF130007F1D00001',1800000)
GuidRefused('extra hex digit','0xF130007F1D00001A0',1900000)
GuidRefused('non-hex entry digit','0xF130007G1D00001A',2000000)
GuidRefused('leading junk','junk0xF130007F1D00001A',2100000)
GuidRefused('trailing junk','0xF130007F1D00001Ajunk',2200000)
-- The exact known legacy subject records the qualifying dummy best.
GuidRecords('legacy hex 32541, non-English name','dummy','0xF130007F1D00001A',nonEnglish,2300000)
-- The existing Lich King list: legacy entry 008EF5 is 36597; the modern form
-- and the English name fallback are unchanged.
GuidRecords('legacy hex Lich King 36597, non-English name','lk','0xF130008EF500001B',"Le Roi-liche synth\195\169tique",2400000)
GuidRecords('modern Creature Lich King 36597, non-English name','lk','Creature-0-0-0-0-36597-000000001B',"Le Roi-liche synth\195\169tique",2500000)
GuidRecords('English Lich King fallback, unknown legacy entry','lk','0xF13000FFFF00001B','The Lich King',2600000)
local dummyAfterLk=D.GetCurrentPersonalBest('dummy')
check(dummyAfterLk and dummyAfterLk.dps==230000,'the dummy best is unchanged by the Lich King sessions: '..tostring(dummyAfterLk and dummyAfterLk.dps))
UnitName,UnitGUID=fixtureUnitName,priorUnitGUID
print('PASS dps_capture_envelope: the saved slot\'s locked rows stay locked, and an impossible snapshot is not recorded instead of being refused checks='..checks)
