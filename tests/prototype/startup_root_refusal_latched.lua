-- A shared-catalog root refusal that is not a capacity refusal is a final
-- verdict on the saved data: start-up reports it once and stops, instead of
-- binding the Store again on every frame for the rest of the session.
-- Controls: a capacity refusal still starts the local tools, and an ordinary
-- profile still becomes ready. Real TOC boot; synthetic records; reads only.
local F=dofile('tests/prototype/format5_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local function Record(id)
 return {id=id,title='Synthetic '..id,author='Other-Realm',class='MAGE',postedAt=1,lastModified=1,
  ordinaryComplete=true,loadoutAvailable=true,lockedEchoes={},lockedComplete=true,
  echoes={{spellId=200001,quality=1,stacks=1}}}
end
local function Counted(H,frames)
 local storeInit,rootState=0,0
 local realInit,realRoot=Nexus.Store.Init,Nexus.BuildCatalog.RootState
 Nexus.Store.Init=function(...)storeInit=storeInit+1;return realInit(...)end
 Nexus.BuildCatalog.RootState=function(...)rootState=rootState+1;return realRoot(...)end
 for _=1,frames do H.Advance(.05,.05) end
 Nexus.Store.Init,Nexus.BuildCatalog.RootState=realInit,realRoot
 return storeInit,rootState
end
local refused={
 {'unknown catalog metadata field',{settingsVersion=2,settings={autoPick=false},chars={},
   communityBuilds={ok=Record('ok')},
   buildCatalog={schemaVersion=1,catalogVersion='x',sourceVersion='x',unexpected='field'}}},
 {'a malformed saved map',{settingsVersion=2,settings={autoPick=false},chars={},
   communityBuilds={ok=Record('ok')},syncTombstones='not a map'}},
}
for _,case in ipairs(refused)do
 local label,bad=case[1],case[2]
 local H=F.Boot(bad)
 local s=Nexus.StartupStatus()
 check(s.state=='failed' and not s.coreReady,label..': the refusal is reported and local start-up is withheld')
 local reason,lastError=s.reason,tostring(Nexus.lastError)
 local before=F.Serialize(NexusDB)
 local storeInit,rootState=Counted(H,200)
 check(storeInit==0,label..': the Store is not bound again after the refusal: '..storeInit..' calls in 200 frames')
 check(rootState==0,label..': the refused root is not asked again: '..rootState..' calls in 200 frames')
 local after=Nexus.StartupStatus()
 check(after.state=='failed' and not after.coreReady and after.reason==reason,
  label..': the reported state and reason are unchanged: '..tostring(after.reason))
 check(tostring(Nexus.lastError)==lastError,label..': the recorded error is unchanged')
 check(F.Serialize(NexusDB)==before,label..': the saved data is unchanged')
 -- A later world entry in the same session asks once more at most, and the
 -- verdict stays the same.
 H.Fire('PLAYER_ENTERING_WORLD')
 local again=Counted(H,200)
 check(again<=1,label..': a later world entry does not restart the per-frame retry: '..again)
 check(Nexus.StartupStatus().reason==reason and not Nexus.StartupStatus().coreReady,
  label..': the verdict is the same after a later world entry')
end

-- Control: a capacity refusal still starts the local tools.
local overlay={};for i=1,2049 do overlay['syn-'..i]=Record('syn-'..i) end
local H=F.Boot({settingsVersion=2,settings={autoPick=false},chars={},communityBuilds=overlay})
local c=Nexus.StartupStatus()
check(c.state=='failed' and c.reason=='ROOT_SLOT_LIMIT' and c.coreReady==true,
 'a capacity refusal still starts the local tools: '..tostring(c.reason)..' '..tostring(c.coreReady))

-- Control: an ordinary profile still becomes ready.
F.Boot({settingsVersion=2,settings={autoPick=false},chars={},communityBuilds={ok=Record('ok')}})
local r=Nexus.StartupStatus()
check(r.coreReady==true and r.state~='failed','an ordinary profile still starts: '..tostring(r.state))
print('PASS startup_root_refusal_latched: '..checks..' checks')
