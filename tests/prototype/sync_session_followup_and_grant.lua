-- Three edges of the Sync session (audits of test.9906). Real
-- core/SyncSession.lua with a synthetic clock, transport and catalog.
-- A. A follow-up loadout request carries the active request's id. The
--    session matched transport events by that id alone, so a DROPPED
--    follow-up ended the whole convergence and closed both receive windows,
--    and forgot a next-pass request already queued. Only the request's own
--    packet ends the convergence now. A sent follow-up still keeps the
--    receive window open, as before.
-- B. After a session Pause and Resume a manual convergence is receive-only:
--    "the old grant sends nothing more". It still handed out that grant, and
--    a follow-up was sent under it. It hands out none now.
-- C. An explicit Sync refused before it started anything (not connected)
--    cleared the login Sync's arming first, so no automatic Sync ran for the
--    rest of the session. The arming is kept when the explicit one is refused.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
Nexus=nil
dofile('core/SyncSession.lua')
local Factory=Nexus.SyncInternals.Session
local function Boot(mode)
 local S={clock=100,mode=mode or 'automatic',calls={},logs={},cancelled={},connected=true}
 local M=Factory.New({
  now=function() return S.clock end,
  myName=function() return 'Receiver-Realm' end,
  normalizePeerName=function(name) return tostring(name or ''):lower() end,
  receiveWindow=60,inflightGrace=30,maxReceiveAge=180,maxConvergenceAge=300,maxRecoveryQueue=512,maxKnownPeers=256,
  requestCooldown=6,autoSyncMinPass=60,autoSyncQuiet=15,maxPasses=3,autoSyncDelay=6,
  syncMode=function() return S.mode end,
  validIdentifier=function(id) return type(id)=='string' and id~='' end,
  catalogGet=function() return nil end,
  transportSnapshot=function() return {bulk=0} end,
  inboundHasPending=function() return false end,
  currentBuildHash=function() return 'abc' end,
  currentDpsHash=function() return 'def' end,
  isConnected=function() return S.connected end,
  ensureChannel=function() return S.connected end,
  loadoutRequestCode='WLLR',requestCode='WLRQ',chatLimit=255,
  requestVersion=function() return '1.0.0' end,
  cancelRequest=function(id) S.cancelled[#S.cancelled+1]=id;return true end,
  enqueueControl=function(wire,metadata) S.calls[#S.calls+1]={wire=wire,metadata=metadata};return true end,
  log=function(kind,fmt,...) S.logs[#S.logs+1]=kind..' '..string.format(fmt,...) end,
 })
 return M,S
end
local function Copy(t) local c={} for k,v in pairs(t) do c[k]=v end return c end
-- A sent request and one follow-up for a build it named.
local function WithFollowUp(mode)
 local M,S=Boot(mode)
 check(M.RequestSync()==true,'SETUP: the request is queued')
 local request=S.calls[1].metadata
 check(request.queueClass=='request' and request.transferId==request.requestId,'SETUP: the request packet names itself as its transfer')
 M.HandleTransportEvent('send_attempted',{},Copy(request))
 S.clock=110
 check(M.QueueLegacyRecovery('build-1',request.requestId)==true,'SETUP: a follow-up is queued')
 M.PumpRecovery(1.5)
 return M,S,request,S.calls[2] and S.calls[2].metadata
end

-- A1. A dropped follow-up leaves the convergence and its windows alone.
do
 local M,S,request,followUp=WithFollowUp('automatic')
 check(followUp~=nil and followUp.requestId==request.requestId and followUp.buildId=='build-1','A1: SETUP: the follow-up carries the active request id')
 S.clock=120
 local left=M.ReceiveTimeLeft()
 local handled=M.HandleTransportEvent('send_dropped',{outcome='dropped',reason='throttle exhausted'},Copy(followUp))
 local status=M.StatusSnapshot()
 check(status.converging==true and status.terminalReason~='send_dropped','A1: the convergence goes on: converging='..tostring(status.converging)..' terminal='..tostring(status.terminalReason))
 check(M.AcceptsResponse(request.requestId)==true and M.ReceiveTimeLeft()==left,'A1: the receive window is unchanged: '..tostring(M.ReceiveTimeLeft()))
 check(handled==false,'A1: the drop is not taken as the request\'s own')
end

-- A2. Control: the request's own packet dropped ends the convergence.
do
 local M,S=Boot('automatic')
 check(M.RequestSync()==true,'A2: SETUP: the request is queued')
 local request=S.calls[1].metadata
 local handled=M.HandleTransportEvent('send_dropped',{outcome='dropped',reason='throttle exhausted'},Copy(request))
 local status=M.StatusSnapshot()
 check(handled==true and status.converging==false and status.terminalReason=='send_dropped','A2: a dropped request ends the convergence: '..tostring(status.terminalReason))
end

-- A3. Control: a sent follow-up keeps the receive window open, as before.
do
 local M,S,request,followUp=WithFollowUp('automatic')
 S.clock=150
 local before=M.ReceiveTimeLeft()
 local handled=M.HandleTransportEvent('send_attempted',{},Copy(followUp))
 check(handled==true and M.ReceiveTimeLeft()>before,'A3: the window is extended for the follow-up\'s answer: '..tostring(before)..' -> '..tostring(M.ReceiveTimeLeft()))
end

-- A4. A first-pass follow-up dropped while the next pass's request is still
-- queued does not forget that request.
do
 local M,S,request,followUp=WithFollowUp('automatic')
 S.clock=180
 M.UpdateAutoConvergence()
 local pass2=S.calls[3] and S.calls[3].metadata
 check(pass2~=nil and pass2.requestId~=request.requestId,'A4: SETUP: the next pass queued a new request')
 S.clock=181
 M.HandleTransportEvent('send_dropped',{outcome='dropped',reason='throttle exhausted'},Copy(followUp))
 check(M.StatusSnapshot().converging==true,'A4: the convergence goes on')
 S.clock=182
 local handled=M.HandleTransportEvent('send_attempted',{},Copy(pass2))
 check(handled==true and M.AcceptsResponse(pass2.requestId)==true,'A4: the queued request is still this session\'s when it is sent')
end

-- B1. Manual mode, Pause and Resume after the request was sent: no grant is
-- handed out and no follow-up is sent under the old one.
do
 local epoch,paused=0,false
 Nexus.SessionPause={IsPaused=function() return paused end,Status=function() return {paused=paused,epoch=epoch} end}
 local M,S=Boot('manual')
 check(M.RequestSync()==true,'B1: SETUP: the manual request is queued')
 local request=S.calls[1].metadata
 local grant=request.manualGrant
 check(type(grant)=='string' and M.ManualGrant()==grant,'B1: SETUP: the manual Sync holds a grant')
 M.HandleTransportEvent('send_attempted',{},Copy(request))
 paused,epoch=true,epoch+1
 paused,epoch=false,epoch+1
 S.clock=105
 M.UpdatePendingRequestStatus()
 check(M.ManualGrant()==nil,'B1: after Pause and Resume no grant is handed out: '..tostring(M.ManualGrant()))
 check(M.AcceptsResponse(request.requestId)==true,'B1: the sent request can still be settled by its answers')
 S.clock=106
 M.QueueLegacyRecovery('build-2',request.requestId)
 local before=#S.calls
 M.PumpRecovery(1.5)
 check(#S.calls==before,'B1: no follow-up is sent under the old grant: '..(#S.calls-before))
 Nexus.SessionPause=nil
end

-- B2. Control: without a pause the manual follow-up goes out under its grant.
do
 local M,S,request,followUp=WithFollowUp('manual')
 check(followUp~=nil and followUp.manualGrant~=nil and followUp.manualGrant==request.manualGrant,'B2: the follow-up carries the grant of its manual Sync')
end

-- C1. Control: the login Sync starts by itself after its delay.
do
 local M,S=Boot('automatic')
 M.Reset()
 for _=1,8 do S.clock=S.clock+1;M.UpdateAutoSync(1) end
 check(#S.calls==1,'C1: the login Sync is requested once: '..#S.calls)
end

-- C2. An explicit Sync refused while not connected leaves the login Sync
-- armed: it runs once the channel is back.
do
 local M,S=Boot('automatic')
 M.Reset()
 S.connected=false
 S.clock=102
 local ok=M.RequestSync()
 check(ok==false and #S.calls==0,'C2: SETUP: the explicit Sync is refused and sends nothing')
 S.connected=true
 for _=1,120 do S.clock=S.clock+1;M.UpdateAutoSync(1);M.UpdateAutoConvergence() end
 check(#S.calls>=1,'C2: the login Sync still runs after the refusal: '..#S.calls)
end

-- C3. Control: an explicit Sync that starts replaces the login Sync (one
-- request, not two).
do
 local M,S=Boot('automatic')
 M.Reset()
 S.clock=102
 check(M.RequestSync()==true and #S.calls==1,'C3: SETUP: the explicit Sync is queued')
 for _=1,8 do S.clock=S.clock+1;M.UpdateAutoSync(1) end
 check(#S.calls==1,'C3: no second, automatic request follows it: '..#S.calls)
end
print('PASS sync session followup and grant: '..checks..' checks')
