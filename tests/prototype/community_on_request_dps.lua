-- Community Builds on request: the player's own DPS record is still captured
-- and saved in a not-loaded session, through the real combat events and the
-- real capture path (fake Details!, a training dummy target). It survives a
-- relog and the explicit Load; other players' builds and records are not
-- read, changed or sent anything on its account. Synthetic data, host only.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local FOREIGN=100
local ordinary,permanent={},{}
for i=1,79 do ordinary[#ordinary+1]={spellId=300000+i,quality=2,stacks=1} end
for i=1,6 do permanent[#permanent+1]={spellId=310000+i,quality=3,stacks=1} end
local function ForeignRecord()
 return {dps=987654,level=80,ts=5,duration=60,player='Otherplayer',class='MAGE',
  ownerKey='otherplayer@ebonhold',realm='Ebonhold',ownerVerified=true,protocolVersion=1,
  buildId='synthetic-startup-1',fingerprint='synthetic-foreign-fingerprint',keepUnknown={a=1}}
end
local function Profile()
 local db=T.Profile(FOREIGN,0)
 db.settings.communityOnDemand=true
 db.personalBest,db.buildBest={},{}
 db.characterBest={dummy={['otherplayer@ebonhold']=ForeignRecord()},lk={}}
 return db
end
local H,A,D
local function Login(saved)
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 H=dofile('tests/prototype/harness.lua')
 for _,e in ipairs(ordinary) do H.AddEcho(e.spellId,'Echo '..e.spellId,e.quality,4,e.spellId) end
 for _,e in ipairs(permanent) do H.AddEcho(e.spellId,'Locked '..e.spellId,e.quality,1,e.spellId) end
 NexusDB=H.Clone(saved)
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='deferred'
 end)
 A,D=Nexus.GameAdapter,Nexus.DpsCapture
 local realUnitName=UnitName
 UnitName=function(unit) if unit=='target' then return 'Training Dummy' end;return realUnitName(unit) end
 UnitExists=function(unit) return unit=='target' end
 local combat={total=100000}
 function combat:GetActor() return {total=self.total,Tempo=function() return 10 end} end
 function combat:GetCombatTime() return 10 end
 Details={GetCurrentCombat=function() return combat end}
 DETAILS_ATTRIBUTE_DAMAGE=1
 local granted={}
 for _,e in ipairs(ordinary) do
  local name=H.names[e.spellId];granted[name]={{spellId=e.spellId,quality=e.quality}}
 end
 H.granted=granted
 local locked,echoes={},{}
 for _,e in ipairs(permanent) do locked[#locked+1]={spellId=e.spellId,stacks=1} end
 H.locked=locked
 for _,e in ipairs(ordinary) do echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=1,locked=false} end
 for _,e in ipairs(permanent) do echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=1,locked=true} end
 H.perks.serverBuildSlots={[1]={name='Saved',verified=true,echoes=echoes}}
 H.perks.serverActiveSlot=1
 H.Notify();A.Poll();H.Advance(2)
 H.syncInits=0
 local init=Nexus.Sync.Init
 Nexus.Sync.Init=function(...) H.syncInits=H.syncInits+1;return init(...) end
end
local function Held()
 local requested,served,held=Nexus.BuildCatalog.AdmissionScopeV1();return held,requested
end
local function NotLoaded(what)
 local held,requested=Held()
 check(Nexus.StartupStatus().state=='deferred' and requested=='own' and held==FOREIGN,what..': Community Builds stay not loaded')
 check(Nexus.BuildCatalog.Get('synthetic-startup-1')==nil,what..': no other player\'s build is served')
 check(#H.sent==0 and H.syncInits==0,what..': nothing is sent and the transport is not started ('..#H.sent..')')
end
local function OwnRow()
 local best=D.GetCurrentPersonalBest('dummy')
 return best
end
-- The DPS stores live in the saved authority bundle once one exists.
local function Dps(db)
 local bundle=rawget(db,'authorityBundle')
 local payload=type(bundle)=='table' and rawget(bundle,'dpsCapture')
 return type(payload)=='table' and payload or db
end
local function ForeignRow(db)
 local bucket=Dps(db).characterBest and Dps(db).characterBest.dummy or {}
 for key,row in pairs(bucket) do
  if type(row)=='table' and row.player=='Otherplayer' then return row,key end
 end
end

-- 1. A fight in a not-loaded session records the player's own best.
-- Fixture: a first not-loaded session writes the saved bundle; another
-- player's record is then placed in its DPS store, as a received record is.
-- (The same row at the legacy root location is left where it is by every
-- start-up of this shape, with or without the choice.)
Login(Profile())
H.Fire('PLAYER_LOGOUT')
local saved=H.Clone(NexusDB)
local legacyBefore=H.Clone(saved.characterBest)
Dps(saved).characterBest.dummy['otherplayer@ebonhold']=ForeignRecord()
Login(saved)
check(Nexus.StartupStatus().dpsReady==true,'DPS capture is started in a not-loaded session')
check(D.GetCurrentEchoCount()==79,'fixture: the ordinary snapshot is 79 copies: '..tostring(D.GetCurrentEchoCount()))
check(OwnRow()==nil,'fixture: no personal best yet')
local foreignBefore=H.Clone((ForeignRow(NexusDB)))
check(foreignBefore~=nil,'fixture: another player\'s saved record is present')
NotLoaded('before the fight')
H.Fire('PLAYER_REGEN_DISABLED')
H.Advance(35,.05)
H.Fire('PLAYER_REGEN_ENABLED')
H.Advance(5,.05)
local note=tostring(Nexus.lastDpsNote)
local best=OwnRow()
check(best and (best.dps or 0)>0,'the fight is recorded as the personal best: '..note)
check(note:find('not recorded',1,true)==nil and note:find('ignored',1,true)==nil and note:find('session only',1,true)==nil,'recorded durably, not for the session only: '..note)
local key=D.GetCurrentEchoKey()
local personal=Dps(NexusDB).personalBest
check(type(personal[key])=='table' and personal[key].dummy and personal[key].dummy.dps==best.dps,'the record is in the saved personal store')
local mine
for _,row in pairs(Dps(NexusDB).characterBest.dummy) do if row.player=='PrototypeTester' then mine=row end end
check(mine and mine.dps==best.dps and mine.ownerVerified==true,'and is this character\'s best for the encounter')
H.Advance(30)
NotLoaded('after the fight')
check(T.Equal(ForeignRow(NexusDB),foreignBefore),'the other player\'s record is unchanged')
local dps,pageId=best.dps,mine.buildId
if pageId then
 local page=Nexus.BuildCatalog.Get(pageId)
 check(page and page.isMine,'the record\'s own page is saved as the player\'s own build')
end
-- A weaker fight does not replace it.
Details.GetCurrentCombat().total=50000
H.Fire('PLAYER_REGEN_DISABLED');H.Advance(35,.05);H.Fire('PLAYER_REGEN_ENABLED');H.Advance(5,.05)
check(OwnRow().dps==dps,'a weaker fight keeps the best')
H.Fire('PLAYER_LOGOUT')
local afterFight=H.Clone(NexusDB)
check(T.Count(type(afterFight.authorityBundle)=='table' and afterFight.authorityBundle.communityBuilds or afterFight.communityBuilds)>=FOREIGN,'every saved build of other players is still saved')

-- 2. Relog, still not loaded: the record is there.
Login(afterFight)
NotLoaded('after a relog')
check(OwnRow() and OwnRow().dps==dps,'the personal best survives the relog')
check(T.Equal(ForeignRow(NexusDB),foreignBefore),'the other player\'s record is unchanged after the relog')

-- 3. The explicit Load keeps it, with the other players' data now served.
check(Nexus.MainInternals.LoadCommunityBuildsV1()==true,'Load is accepted')
T.Until(H,function()
 local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='ready' and s.syncReady
end,60000)
H.Advance(5)
check(Held()==0 and Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil,'the load serves the other players\' builds')
check(OwnRow() and OwnRow().dps==dps,'the personal best survives the Load')
check(T.Equal(ForeignRow(NexusDB),foreignBefore),'the other player\'s record is unchanged after the Load')
check(T.Equal(NexusDB.characterBest,legacyBefore),'the legacy-location record is untouched throughout')
if pageId then check(Nexus.BuildCatalog.Get(pageId)~=nil,'the record\'s own page is still served') end
H.Fire('PLAYER_LOGOUT')
print('PASS Community Builds on request keeps own DPS capture checks='..checks..' page='..tostring(pageId))
