-- A run boundary (back to level 1) seen while the session is paused sends no
-- read request, as before. After Resume the adapter asks for the new run's
-- owned Echoes itself, instead of leaving ownership unsynced until the next
-- world entry or reload. Control: the same boundary without a pause.
-- Harness client state only; no Echo or Orb action is sent.
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local function Run(paused)
 local H=dofile('tests/prototype/harness.lua')
 local requests=0
 H.playerLevel=80
 H.granted={Old={{spellId=200001},{spellId=200002}}}
 H.Boot()
 local svc=ProjectEbonhold.PerkService
 local realRequest=svc.RequestGrantedPerks
 svc.RequestGrantedPerks=function(...)requests=requests+1;return realRequest(...)end
 local A=Nexus.GameAdapter
 H.Advance(10,.2)
 check(A.Owned().synced==true,(paused and 'paused' or 'control')..': ownership is synced before the boundary')
 if paused then assert(Nexus.SessionPause.Pause()~=false) end
 local atBoundary=requests
 H.playerLevel=1
 H.Fire('PLAYER_LEVEL_UP',1)
 H.Advance(10,.2)
 local duringPause=requests-atBoundary
 if paused then
  check(duringPause==0,'paused: no owned-Echo request is sent while the session is paused: '..duringPause)
  check(A.Owned().synced~=true,'paused: ownership is not called synced while paused')
  Nexus.SessionPause.Resume()
 else
  check(duringPause>=1,'control: the boundary asks for the new run right away')
 end
 local afterBoundary=requests
 H.playerLevel=2;H.Fire('PLAYER_LEVEL_UP',2)
 H.granted={New={{spellId=200003}}}
 H.Notify()
 H.Advance(120,.2)
 local o,v=A.Owned(),A.OwnershipTrustView()
 return o,v,requests-afterBoundary
end
local c=Run(false)
check(c.synced==true and c.distinct==1,'control: the new run is synced with its one Echo')
local o,v,sent=Run(true)
check(v.ownedArmed==true,'paused: after Resume a request is armed for the new run')
check(sent>=1 and sent<=5,'paused: after Resume the request is sent, within the existing retry bound: '..sent)
check(o.synced==true,'paused: after Resume the new run is synced')
check(o.distinct==1,'paused: after Resume the new run shows its one Echo: '..tostring(o.distinct))
print('PASS owned_request_after_paused_boundary: '..checks..' checks')
