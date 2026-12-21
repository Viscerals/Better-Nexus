-- Evidence cleanup and the raw legacy DPS location (successor to
-- retention_evidence_gc).
--
-- 86586cde stopped counting the preserved top-level legacy tables as evidence
-- references once the authority bundle exists, on the premise that they are
-- never read again. One reader remains: the served DPS recovery
-- (LegacyDataMigration, F-S1-1) copies rows of the raw NexusDB.dpsCapture
-- into the served payload at every start-up while the served payload still
-- holds rows of the older leaderboard map.
--
-- Regression-first (fails at 86586cde, holds at its base 17125d0a): a raw row
-- that carries only an evidence key, whose served copy was removed by a
-- committed removal, must keep its evidence entry through the cleanup, so the
-- row the next start-up recovers still resolves its Echoes.
-- Guard: once the served payload holds no older map, the raw location is not
-- a reference source (retention_evidence_gc part 2 covers that).
--
-- The affected profile of legacy_dps_conversion_support with one raw row made
-- key-only and its personal best withheld, so its older row stays in the
-- served map. The committed removal is a catalog maintenance commit of the
-- DPS payload without that row, the same transaction retention makes. Real
-- TOC boot, Store, catalog, migration, compaction and DPS reads; synthetic
-- data.
local S=dofile('tests/prototype/legacy_dps_conversion_support.lua')
local F=S.F
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end

local K='v1|200001:0:2:0|200002:0:3:0|200003:0:1:0'
local WHO='prototypetester@ebonhold'
local function Entries() return ((S.Bundle() or {}).loadoutEvidence or {}).entries or {} end
local function ServedRow() return (((S.BundleDps() or {}).characterBest or {}).dummy or {})[WHO] end

local text=S.AffectedProfile(S.Fixture())
local input=S.Load(text)
input.authorityBundle.loadoutEvidence.entries[K]={
 {spellId=200001,quality=0,stacks=2},{spellId=200002,quality=0,stacks=3},{spellId=200003,quality=0,stacks=1}}
local raw=input.dpsCapture.characterBest.dummy[WHO]
check(type(raw)=='table' and type(raw.echoes)=='table','fixture: the raw location holds the converted row')
raw.echoes,raw.evidenceKey=nil,K
check(type(input.dpsCapture.personalBest)=='table' and input.dpsCapture.personalBest[raw.fingerprint]~=nil,
 'fixture: the raw location holds the row\'s personal best')
input.dpsCapture.personalBest[raw.fingerprint]=nil

local H=F.Boot(input)
check(Nexus.StartupStatus().state=='ready','fixture: start-up reaches ready')
S.Advance(H,120)
check(ServedRow()~=nil and ServedRow().evidenceKey==K,'first session: the recovery served the key-only row')
check(type(S.BundleDps().leaderboard)=='table' and next(S.BundleDps().leaderboard)~=nil,
 'first session: an older row stays in the served map, so the recovery reads the raw location again')

-- A committed removal of the served row.
local live=S.BundleDps()
local trimmed={} for key,value in pairs(live)do trimmed[key]=value end
trimmed.characterBest={} for key,value in pairs(live.characterBest)do trimmed.characterBest[key]=value end
trimmed.characterBest.dummy={}
for key,value in pairs(live.characterBest.dummy)do if key~=WHO then trimmed.characterBest.dummy[key]=value end end
local handle=Nexus.BuildCatalog.BeginCatalogMaintenance({database=NexusDB,operation='retention'})
check(handle~=nil,'fixture: the removal transaction opened')
local committed,why=Nexus.BuildCatalog.CommitMaintenance(handle,{dpsCapture=trimmed})
check(committed==true or why=='ROOT_MUTATION_PENDING','fixture: the removal was submitted: '..tostring(why))
S.Advance(H,120)
check(ServedRow()==nil,'first session: the served row was removed')
check(Entries()[K]~=nil,'first session: its evidence entry is still stored')

local result
for _=1,400 do
 result=Nexus.DataCompaction.CollectGarbage()
 if not (type(result)=='table' and result.pending==true) then break end
 H.Advance(S.STEP,S.STEP)
end
check(type(result)=='table' and result.blocked~=true and result.pending~=true,'first session: the cleanup completed')
S.Advance(H,60)
check(Entries()[K]~=nil,'first session: the cleanup keeps the entry a raw row the recovery reads still names')

H.Fire('PLAYER_LOGOUT')
H=F.Reload()
check(Nexus.StartupStatus().state=='ready','second session: start-up reaches ready')
S.Advance(H,120)
local row=ServedRow()
check(row~=nil and row.evidenceKey==K,'second session: the recovery served the key-only row again')
check(Entries()[K]~=nil,'second session: its evidence entry exists')
local best=Nexus.DpsCapture.GetCharacterBest('dummy','PrototypeTester',WHO)
check(best and best.dps==34567 and #(best.echoes or {})==3,
 'second session: the recovered row resolves its 3 Echoes: '..tostring(best and best.echoes and #best.echoes))
H.Fire('PLAYER_LOGOUT')

print('PASS retention_evidence_gc_legacy_dps: a key-only raw DPS row the served recovery still reads keeps its evidence through the cleanup checks='..checks)
