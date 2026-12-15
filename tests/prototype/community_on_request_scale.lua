-- Community Builds on request at 0/100/700/1400 saved builds of other
-- players: what a not-loaded start-up skips, what it keeps, and that the Load
-- request reaches the same catalog as the ordinary start-up in bounded turns.
-- Synthetic rows and a synthetic clock on the host: operation counts and Lua
-- heap of this harness only. Nothing here is a live-client time or FPS.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local SLICE_CAP=32      -- MainLifecycle STARTUP_SLICES: the per-update ceiling
local Clone

local function Profile(n)
 local db=T.Profile(n,0)
 for i=1,2 do
  local id='own-'..i;local echoes={}
  for j=1,40 do echoes[j]={spellId=200000+j,quality=j%4,stacks=1} end
  db.communityBuilds[id]={id=id,title='Own '..i,author='PrototypeTester',
   ownerKey='prototypetester@ebonhold',ownerVerified=true,isMine=true,class='MAGE',postedAt=5,
   lastModified=5,ordinaryComplete=true,loadoutAvailable=true,echoes=echoes,lockedEchoes={},
   lockedComplete=true}
 end
 return db
end
local function Rows(db)
 local bundle=type(db.authorityBundle)=='table' and db.authorityBundle.communityBuilds
 return type(bundle)=='table' and bundle or db.communityBuilds
end
-- One login on a copy of `saved`. Returns the harness and the measures of the
-- start-up: updates to local tools and to the settled state, lifecycle
-- slices, catalog pumps, the largest per-update catalog work and the Lua heap
-- retained over the saved data itself.
local function Login(saved,optIn,noClock)
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua');Clone=H.Clone
 local restore
 if noClock then restore=T.SingleSlicePacing()
 else local at=0;debugprofilestop=function() at=at+0.046875;return at end end
 NexusDB=H.Clone(saved)
 if optIn~=nil then NexusDB.settings.communityOnDemand=optIn or nil end
 collectgarbage();collectgarbage();local heap=collectgarbage('count')
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 local m={maxPumps=0}
 for turn=1,120000 do
  local before=Nexus.BuildCatalog.PreparationPumpCount()
  H.Advance(.05,.05)
  m.maxPumps=math.max(m.maxPumps,Nexus.BuildCatalog.PreparationPumpCount()-before)
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason))
  if s.coreReady and not m.core then m.core=turn end
  if s.state=='deferred' or (s.state=='ready' and s.syncReady) then m.settled=turn;break end
 end
 assert(m.settled,'start-up did not settle')
 m.slices=Nexus.startupTiming.slices;m.pumps=Nexus.BuildCatalog.PreparationPumpCount()
 collectgarbage();collectgarbage();m.heap=collectgarbage('count')-heap
 H.restoreClock=restore
 return H,m
end
local function Logout(H)
 H.Fire('PLAYER_LOGOUT');if H.restoreClock then H.restoreClock() end
 return Clone(NexusDB)
end
local function Served(n)
 local records,summaries,C={},{},Nexus.BuildCatalog
 local function Take(id)
  local record,summary=C.Get(id),C.GetSummary(id)
  assert(record and summary,'not served: '..id)
  records[id],summaries[id]=Clone(record),Clone(summary)
 end
 Take('own-1');Take('own-2')
 for i=1,n do Take('synthetic-startup-'..i) end
 assert(C.Count()==n+2,'served count '..tostring(C.Count()))
 return records,summaries
end
local function Load(H)
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==true,'the Load request is accepted once')
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==false,'a second Load request is refused')
 local turns,maxPumps,first=0,0,Nexus.BuildCatalog.PreparationPumpCount()
 for turn=1,120000 do
  local before=Nexus.BuildCatalog.PreparationPumpCount()
  H.Advance(.05,.05);turns=turn
  maxPumps=math.max(maxPumps,Nexus.BuildCatalog.PreparationPumpCount()-before)
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason))
  if s.state=='ready' and s.syncReady then break end
 end
 check(Nexus.StartupStatus().state=='ready','the load reaches the ordinary ready state')
 return turns,maxPumps,Nexus.BuildCatalog.PreparationPumpCount()-first
end
local function Held()
 local requested,served,held=Nexus.BuildCatalog.AdmissionScopeV1()
 return held,requested,served
end

local report={}
for _,n in ipairs({0,100,700,1400}) do
 local legacy=Profile(n)
 local tag='n='..n..': '
 -- Control: the ordinary start-up of a profile that never opted in.
 local H,control=Login(legacy)
 check(Nexus.StartupStatus().state=='ready' and NexusDB.settings.communityOnDemand==nil,tag..'control loads completely with no saved choice')
 local wantRecords,wantSummaries=Served(n)
 check(T.Count(wantRecords)==n+2,tag..'control serves every saved build')
 local compacted=Logout(H)
 check(T.Count(Rows(compacted))==n+2,tag..'control saves every build')

 -- First not-loaded login, on the legacy shape.
 local opt;H,opt=Login(legacy,true)
 local status=Nexus.StartupStatus()
 check(status.state=='deferred' and status.coreReady and status.communityHeld==n and Held()==n,tag..'legacy rows: local tools ready, every other player\'s build held')
 check(opt.maxPumps<=SLICE_CAP,tag..'start-up catalog work per update stays under the slice ceiling: '..opt.maxPumps)
 check(Nexus.BuildCatalog.Get('own-1')~=nil and Nexus.BuildCatalog.Get('own-2')~=nil and Nexus.BuildCatalog.Count()==2,tag..'only the player\'s own builds are served')
 check(#H.sent==0,tag..'nothing is sent')
 local slices,pumps=Nexus.startupTiming.slices,Nexus.BuildCatalog.PreparationPumpCount()
 H.Advance(60)
 check(Nexus.StartupStatus().state=='deferred' and Nexus.startupTiming.slices==slices
  and Nexus.BuildCatalog.PreparationPumpCount()==pumps and #H.sent==0,tag..'an idle minute does no start-up, catalog or transport work')
 local optSaved=Logout(H)
 check(T.Count(Rows(optSaved))==n+2,tag..'every saved build is still saved after a not-loaded session')
 for _,id in ipairs({'synthetic-startup-1','synthetic-startup-'..n,'own-1'}) do
  if n>0 or id=='own-1' then
   check(T.Equal(Rows(optSaved)[id],Rows(compacted)[id]),tag..'saved row '..id..' is what the ordinary start-up saves')
  end
 end

 -- Relog: on the already compacted save of the ordinary start-up, and on
 -- the save a not-loaded session wrote. Deferred again both times.
 local relog;H,relog=Login(compacted,true)
 check(Nexus.StartupStatus().state=='deferred' and Held()==n,tag..'compacted save: deferred, all held')
 Logout(H)
 local again;H,again=Login(optSaved)
 check(Nexus.StartupStatus().state=='deferred' and Held()==n and NexusDB.settings.communityOnDemand==true,tag..'relog after a not-loaded session is not loaded again')

 -- The Load request, from that relog.
 local turns,maxPumps,loadPumps=Load(H)
 check(maxPumps<=SLICE_CAP,tag..'load work per update stays under the slice ceiling: '..maxPumps)
 local gotRecords,gotSummaries=Served(n)
 check(T.Count(gotRecords)==n+2 and Held()==0,tag..'the load serves every saved build')
 check(T.Equal(gotRecords,wantRecords),tag..'loaded records equal the ordinary start-up\'s')
 check(T.Equal(gotSummaries,wantSummaries),tag..'loaded summaries (the Library index) equal the ordinary start-up\'s')
 local loadedSaved=Logout(H)
 check(T.Equal(Rows(loadedSaved),Rows(compacted)),tag..'the saved builds after a load equal the ordinary start-up\'s')
 check(loadedSaved.settings.communityOnDemand==true,tag..'the choice stays saved after a load')
 -- Relog after a load: the choice is per login, not consumed.
 H=Login(loadedSaved)
 check(Nexus.StartupStatus().state=='deferred' and Held()==n,tag..'relog after a load is not loaded again')
 Logout(H)

 if n>=100 then
  check(opt.slices*10<control.slices and opt.pumps*10<control.pumps,tag..'a not-loaded start-up does under a tenth of the ordinary start-up work')
  check(relog.slices*10<control.slices and again.slices*10<control.slices,tag..'and so does each relog')
  check(opt.settled*10<control.settled,tag..'and settles in under a tenth of the updates')
 end
 report[#report+1]={n=n,control=control,opt=opt,relog=relog,again=again,turns=turns,maxPumps=maxPumps,loadPumps=loadPumps}
end
-- Growth with the number of held builds: updates stay flat, the retained Lua
-- heap of a not-loaded start-up grows by a fraction of the ordinary one.
local zero,big=report[1],report[#report]
check(big.opt.settled<=zero.opt.settled+8,'updates to a settled not-loaded start-up do not grow with the library: '..big.opt.settled)
local optGrowth,controlGrowth=big.opt.heap-zero.opt.heap,big.control.heap-zero.control.heap
check(controlGrowth>0 and optGrowth<controlGrowth/4,
 string.format('retained heap growth 0->1400 builds: not loaded %.0f KiB, ordinary %.0f KiB',optGrowth,controlGrowth))

-- Without a usable clock the documented fallback is one slice per update,
-- for the deferred start-up and for the load alike.
do
 local H,m=Login(Profile(100),true,true)
 check(Nexus.StartupStatus().state=='deferred' and m.maxPumps<=1,'no clock: deferred start-up runs at most one catalog slice per update: '..m.maxPumps)
 local turns,maxPumps=Load(H)
 check(maxPumps<=1,'no clock: the load runs at most one catalog slice per update: '..maxPumps)
 check(Nexus.BuildCatalog.Count()==102,'no clock: the load completes')
 Logout(H)
end
for _,r in ipairs(report) do
 print(string.format('MEASURE host n=%d ordinary: updates %d slices %d pumps %d heap %.0f KiB | not loaded: updates %d slices %d pumps %d heap %.0f KiB | relog slices %d/%d | load: updates %d pumps %d max/update %d',
  r.n,r.control.settled,r.control.slices,r.control.pumps,r.control.heap,r.opt.settled,r.opt.slices,r.opt.pumps,r.opt.heap,
  r.relog.slices,r.again.slices,r.turns,r.loadPumps,r.maxPumps))
end
print('PASS Community Builds on request at 0/100/700/1400 builds checks='..checks)
