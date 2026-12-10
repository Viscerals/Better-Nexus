-- The Start/Stop run's own exit and its pending request (audits of test.9906).
-- A. The Orb window's Stop belongs to the Start/Stop run. A failed read of
--    the earlier runtime's status (the window's history words) disabled every
--    control, Stop included, while the run stayed ON: the exit was gone from
--    the window whose run it ends. Stop stays offered while the run is ON; a
--    failed read with no run ON still offers nothing.
-- B. A stopped run still knows the request it sent. During a loading screen
--    the published choice is cleared for a moment; the stopped run read that
--    as the request's answer and forgot it, so a later Start no longer
--    rejoined it. The stopped observation now waits for the same loading
--    window the running pass already waits for.
-- Synthetic game services only; no native loading screen was observed.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local OFFER_MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}
local function World()
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 if NexusOrbPanel then NexusOrbPanel:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil
 local H=dofile('tests/prototype/orbs_support.lua')
 local O=H.O
 local orb=ProjectEbonhold.OrbService
 O.redraws=0
 orb.CanRerollOffer=function() return O.charges>0 end
 orb.RerollOffer=function() O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'};return true end
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 return H,Nexus.OrbAuto,H.A,O
end
local function Offer(H,O,cards) O.offer=true;H.Board(cards) end
local function Pass(H,seconds) H.Advance(seconds or .5) end
local function Event(name) NexusOrbAuto:GetScript('OnEvent')(NexusOrbAuto,name) end
local function on(c) return c~=nil and c:IsShown() and c:IsEnabled() end

-- A1. The run is ON and the earlier runtime's status read fails: Stop stays
-- offered in the Orb window and ends the run; Start stays unavailable.
do
 local H,M,A,O=World()
 Offer(H,O,OFFER_MISS)
 local f=Nexus.OrbPanel.Show();H.Advance(.3)
 check(M.Start(),'A1: Start');Pass(H)
 Nexus.OrbPanel.Refresh()
 check(M.Active() and on(f.stop) and not on(f.start),'A1: setup: the run is ON, Stop is offered and Start is not')
 local real=Nexus.OrbRuntime.Status
 Nexus.OrbRuntime.Status=function() error('SYNTHETIC_LEGACY_STATUS_FAILURE',0) end
 local okFirst=pcall(Nexus.OrbPanel.Refresh)
 check(not okFirst,'A1: setup: the first failed read is reported once')
 check(M.Active(),'A1: setup: the run is still ON')
 check(on(f.stop),'A1: Stop is still offered while the run is ON')
 check(not on(f.start),'A1: Start is not offered on a failed read')
 local okSecond=pcall(Nexus.OrbPanel.Refresh)
 check(okSecond and on(f.stop),'A1: a repeated failed read keeps Stop offered and reports nothing more')
 local redraws=O.redraws
 f.stop:GetScript('OnClick')(f.stop)
 check(not M.Active() and M.Status().state=='STOPPED','A1: the click ends the run: '..tostring(M.Status().state))
 pcall(Nexus.OrbPanel.Refresh)
 check(not on(f.stop) and not on(f.start),'A1: after the run ended a failed read offers no control')
 Pass(H,3)
 check(O.redraws==redraws and H.Count('orb-spend')==0 and H.Count('take')==0,'A1: nothing is sent after Stop')
 Nexus.OrbRuntime.Status=real
 Nexus.OrbPanel.Refresh()
 check(not on(f.stop),'A1: with the read back, Stop is not offered for a stopped run')
end

-- A2. Control: no run is ON and the read fails. No control is offered (the
-- fail-closed rule of a failed read is unchanged).
do
 local H,M,A,O=World()
 local f=Nexus.OrbPanel.Show();H.Advance(.3)
 Nexus.OrbPanel.Refresh()
 check(not M.Active() and on(f.start) and not on(f.stop),'A2: setup: Start is offered, Stop is not')
 local real=Nexus.OrbRuntime.Status
 Nexus.OrbRuntime.Status=function() error('SYNTHETIC_LEGACY_STATUS_FAILURE',0) end
 pcall(Nexus.OrbPanel.Refresh)
 check(not on(f.start) and not on(f.stop),'A2: a failed read with no run ON offers neither Start nor Stop')
 Nexus.OrbRuntime.Status=real
 Nexus.OrbPanel.Refresh()
 check(on(f.start) and not on(f.stop),'A2: with the read back, Start is offered again')
end

-- The stopped run with one redraw sent and no new offer seen.
local function StoppedRedraw()
 local H,M,A,O=World()
 Offer(H,O,OFFER_MISS)
 check(M.Start(),'B: Start');Pass(H)
 check(O.redraws==1 and M.RequestView().kind=='redraw','B: setup: one redraw sent')
 check(M.Stop(),'B: Stop');Pass(H,.6)
 check(not M.Active() and M.RequestView().kind=='redraw','B: setup: the stopped run still knows its redraw')
 return H,M,A,O
end

-- B1. A loading screen clears the published choice for a moment and shows it
-- again. The stopped run keeps its request, and a new Start rejoins it: no
-- second redraw is paid.
do
 local H,M,A,O=StoppedRedraw()
 local shown=H.perks.currentChoice
 Event('PLAYER_LEAVING_WORLD')
 H.perks.currentChoice=nil
 Pass(H,.6)
 check(M.RequestView().kind=='redraw','B1: the request is kept while the game is loading: '..tostring(M.RequestView().kind))
 H.perks.currentChoice=shown
 Event('PLAYER_ENTERING_WORLD')
 Pass(H,.6)
 check(M.RequestView().kind=='redraw','B1: the request is kept in the settling time after loading')
 Pass(H,4)
 check(M.RequestView().kind=='redraw' and M.RedrawTimingView().cleared==0,'B1: with the same choice shown again it is still the pending request')
 check(M.Start(),'B1: a new Start');Pass(H)
 check(M.Status().inflight=='redraw' and M.RequestView().rejoined==true and O.redraws==1,
  'B1: Start rejoins the redraw it already sent; no second redraw: redraws='..O.redraws)
 M.Stop()
end

-- B2. Start pressed during the loading gap does not forget the request
-- either: it is rejoined, and nothing is sent while loading.
do
 local H,M,A,O=StoppedRedraw()
 local shown=H.perks.currentChoice
 Event('PLAYER_LEAVING_WORLD')
 H.perks.currentChoice=nil
 local started=M.Start()
 Pass(H,.6)
 check(O.redraws==1 and H.Count('orb-spend')==0,'B2: nothing is sent while the game is loading')
 H.perks.currentChoice=shown
 Event('PLAYER_ENTERING_WORLD')
 Pass(H,5)
 if started then
  check(M.Status().inflight=='redraw' and O.redraws==1 and H.Count('orb-spend')==0,
   'B2: the run started during loading still waits on the redraw it sent: inflight='..tostring(M.Status().inflight)..' redraws='..O.redraws)
 else
  check(M.RequestView().kind=='redraw' and O.redraws==1 and H.Count('orb-spend')==0,'B2: a refused Start keeps the request')
 end
 M.Stop()
end

-- B3. Control, no loading screen: a choice the game cleared is the answer of
-- the stopped run's request, as before.
do
 local H,M,A,O=StoppedRedraw()
 H.perks.currentChoice=nil;O.offer=false
 Pass(H,.6)
 check(M.RequestView().kind=='none' and M.RedrawTimingView().cleared==1,'B3: without a loading screen the cleared choice answers the request')
end

-- B4. Control: a choice still cleared after loading and its settling time is
-- the answer too (the hold is the loading window only, not a new wait).
do
 local H,M,A,O=StoppedRedraw()
 Event('PLAYER_LEAVING_WORLD')
 H.perks.currentChoice=nil;O.offer=false
 Pass(H,.6)
 check(M.RequestView().kind=='redraw','B4: setup: kept while loading')
 Event('PLAYER_ENTERING_WORLD')
 Pass(H,4)
 check(M.RequestView().kind=='none' and M.RedrawTimingView().cleared==1,'B4: after loading the cleared choice answers the request')
end
print('PASS orb stop exit and loading: '..checks..' checks')
