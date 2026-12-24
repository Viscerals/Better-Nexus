-- A free pick of an Orb Start/Stop run that the game accepted, but whose Echo
-- its newer list never shows (Select outcome "accepted", after the adapter's
-- existing 10 s wait). That one copy counts as had for what THIS run pays for;
-- it stays missing for free picks, for ordinary Auto and for a new Start.
-- Synthetic game services only (orbs_support.lua); no native evidence.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}
local HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
local SECOND={{spellId=410007,quality=2},{spellId=410006,quality=3},{spellId=410005,quality=0}}
local ENDED='The game accepted an Echo picked from a free draw, but its list does not show that copy. The run ended without spending more Orbs on it; Start can search for it again.'
local COMPLETE='All selected targets are complete.'
local ONE={{spellId=410002,quality=2,stacks=1}}
local TWO_GOALS={{spellId=410002,quality=2,stacks=1},{spellId=410007,quality=2,stacks=1}}
local TWO_COPIES={{spellId=410002,quality=2,stacks=2}}
local function World(plan,charges)
 for _,n in ipairs({'NexusOrbRuntime','NexusOrbAuto'}) do
  local f=_G[n];if f then f:SetScript('OnUpdate',nil);f:SetScript('OnEvent',nil);f:Hide() end
 end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil
 local H=dofile('tests/prototype/orbs_support.lua')
 local O,orb=H.O,ProjectEbonhold.OrbService
 O.charges=charges or 40;O.redraws=0
 orb.CanRerollOffer=function() return O.charges>0 end
 orb.RerollOffer=function() O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'};return true end
 -- One surplus copy per possible spend, so only the rule can end a search.
 local spare={};for i=1,60 do spare[i]={spellId=410001,quality=1} end
 H.granted={['Disposable A']=spare,['Disposable B']={{spellId=410003,quality=0}}}
 H.OrbPlan(plan or ONE)
 H.Notify();H.A.Poll()
 return H,Nexus.OrbAuto,H.A,O
end
local function Pass(H,s) H.Advance(s or .5) end
local function Orbs(H,O) return H.Count('orb-spend')+O.redraws end
local function Add(H,id,q)
 local out=H.Clone(H.granted);out[H.names[id]]=out[H.names[id]] or {}
 table.insert(out[H.names[id]],{spellId=id,quality=q});H.granted=out
end
-- The client's accepted result: flag and choice cleared, then its new list.
local function Accept(H,id,q)
 H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil
 ProjectEbonhold.EchoJournal.NotifyNewEcho()
 if id then Add(H,id,q) else H.granted=H.Clone(H.granted) end
 H.Notify();H.A.Poll()
end
-- The run's free pick on a free draw; id nil: accepted and never listed.
local function FreePick(H,M,A,id,q)
 local n=H.Count('take');H.Board(HIT);Pass(H)
 check(H.Count('take')==n+1 and M.Status().inflight=='take','setup: the run takes the needed Echo from the free draw')
 Accept(H,id,q);Pass(H,2)
end
-- The game answers each Orb: a paid offer without a needed Echo, except that
-- offer number `at` shows `cards`. Returns when the run ends or after `limit`.
local function Search(H,M,O,limit,at,cards,id,q)
 local answered,picks=0,H.Count('take')
 for _=1,limit*4 do
  if not M.Active() or Orbs(H,O)>=limit then return end
  if Orbs(H,O)>answered then
   answered=answered+1;O.charges=O.charges-1;O.offer=true
   H.Board(answered==at and cards or MISS)
  end
  Pass(H,.4)
  if H.Count('take')>picks then
   picks=H.Count('take');O.offer=false;Accept(H,id,q);Pass(H,.4)
  end
 end
end

-- 1. The reviewer's case: one missing Echo, accepted free pick never listed.
-- Without the rule all 40 Orbs go to the copy the game already accepted.
do
 local H,M,A,O=World()
 check(M.Start(),'1: Start '..tostring(M.Status().reason));check(Orbs(H,O)==1,'1: setup: a clear table opens a draw with one Orb')
 M.Stop()
 H,M,A,O=World();H.Board(HIT);check(M.Start(),'1: Start on a free draw')
 Accept(H);Pass(H,5)
 check(M.Active() and M.Status().reason=='Waiting for the chosen Echo.' and Orbs(H,O)==0,'1: the existing wait is unchanged')
 Pass(H,8);Search(H,M,O,40)
 check(Orbs(H,O)==0 and O.charges==40,'1: no Orb is spent on the accepted copy: '..Orbs(H,O))
 check(not M.Active() and M.Status().state=='DONE' and M.Status().reason==ENDED,'1: the run says why it ended: '..tostring(M.Status().reason))
 check(M.SurfaceView().state=='STOPPED','1: it is not shown as a complete Wishlist')
 check(A.SelectOutcome(1)=='accepted' and (A.Owned().bySpell[410002] or 0)==0,'1: the evidence stays accepted, not owned')
 -- A new Start decides anew, and searches.
 check(M.CanStart()==true and M.Start(),'1: a new Start is available');Pass(H)
 check(Orbs(H,O)==1,'1: the new run may pay for that Echo again')
 Search(H,M,O,3);check(Orbs(H,O)==3,'1: and goes on searching: '..Orbs(H,O));M.Stop()
end

-- 2. A list that shows the copy (at once, or late within the wait) ends the run
-- as a complete Wishlist, as before; so does a list that comes after the credit.
for _,late in ipairs({0,6}) do
 local H,M,A,O=World();H.Board(HIT);check(M.Start(),'2: Start')
 if late==0 then Accept(H,410002,2) else Accept(H);Pass(H,late);Add(H,410002,2);H.Notify();A.Poll() end
 Pass(H,14)
 check(M.Status().reason==COMPLETE and M.SurfaceView().state=='COMPLETE' and Orbs(H,O)==0,'2: list after '..late..' s: '..tostring(M.Status().reason))
end

-- 3. Two missing Echoes: only the other one is searched, and it is obtained.
do
 local H,M,A,O=World(TWO_GOALS);check(M.Start(),'3: Start');M.Stop()
 H,M,A,O=World(TWO_GOALS);H.Board(HIT);check(M.Start(),'3: Start')
 Accept(H);Pass(H,13)
 check(M.Active() and Orbs(H,O)==1,'3: the run goes on for the other Echo')
 Search(H,M,O,40,5,SECOND,410007,2)
 check(Orbs(H,O)==5 and not M.Active() and M.Status().reason==ENDED,'3: it ends once that Echo is there: '..Orbs(H,O)..' '..tostring(M.Status().reason))
 check(A.Owned().bySpell[410007]==1,'3: the other Echo was obtained')
end

-- 4. The credit is one copy: with two copies of the same Echo wanted, one is
-- still searched. The one that the Orb brings is not taken for the credited one.
for _,late in ipairs({false,true}) do
 local H,M,A,O=World(TWO_COPIES);H.Board(HIT);check(M.Start(),'4: Start')
 Accept(H);Pass(H,13);check(M.Active() and Orbs(H,O)==1,'4: one copy is still searched')
 if late then Add(H,410002,2);H.Notify();A.Poll();Pass(H) end
 Search(H,M,O,40,3,HIT,410002,2)
 check(Orbs(H,O)==3 and not M.Active(),'4: exactly one more copy is paid for: '..Orbs(H,O))
 check(M.Status().reason==(late and COMPLETE or ENDED),'4: '..tostring(M.Status().reason))
end

-- 5. The credited Echo stays missing for a free draw: it is taken again there.
-- A second free copy that is listed does not pass for the first one.
do
 local H,M,A,O=World(TWO_GOALS);H.Board(HIT);check(M.Start(),'5: Start')
 Accept(H);H.Board(HIT);Pass(H,13)
 check(H.Count('take')==2 and Orbs(H,O)==0,'5: the free draw is taken again, without an Orb')
 Accept(H,410002,2);Pass(H,2);check(M.Active() and A.Owned().bySpell[410002]==1,'5: and listed; the other Echo is searched')
 M.Stop()
 H,M,A,O=World(TWO_COPIES);H.Board(HIT);check(M.Start(),'5: Start')
 Accept(H);H.Board(HIT);Pass(H,13);Accept(H,410002,2);Pass(H,2)
 check(not M.Active() and M.Status().reason==ENDED and Orbs(H,O)==0,'5: two accepted copies: no Orb for either: '..Orbs(H,O))
end

-- 6. A paid offer does not spend its choice on the credited Echo, also while a
-- redraw is unanswered and at its one timed retry.
do
 local H,M,A,O=World(TWO_GOALS);H.Board(HIT);check(M.Start(),'6: Start')
 Accept(H);Pass(H,13);O.charges=O.charges-1;O.offer=true;H.Board(HIT);Pass(H)
 check(H.Count('take')==1 and O.redraws==1,'6: the paid offer is redrawn for the other Echo')
 Pass(H,3);check(H.Count('take')==1 and O.redraws==1,'6: nothing is picked while the redraw is unanswered')
 local ok=A.SetFirstLoadoutWishlistIdentity('Orb test 2',ONE);check(ok,'6: setup: only the credited Echo is wanted now')
 Pass(H,25)
 check(O.redraws==1 and not M.Active() and M.Status().reason==ENDED,'6: no paid retry for it: '..O.redraws..' '..tostring(M.Status().reason))
end

-- 7. Picks from a paid offer give no credit: such a copy that is never listed is
-- searched again, as before.
do
 local H,M,A,O=World();check(M.Start(),'7: Start');Pass(H)
 O.charges=O.charges-1;O.offer=true;H.Board(HIT);Pass(H);check(H.Count('take')==1,'7: setup: paid pick')
 O.offer=false;Accept(H);Pass(H,14)
 check(M.Active() and Orbs(H,O)==2,'7: the paid search goes on: '..Orbs(H,O))
end

-- 8. A refused free pick gives no credit either.
do
 local H,M,A,O=World();H.Board(HIT);check(M.Start(),'8: Start')
 H.perks.pendingSelectSpellId=nil;ProjectEbonhold.PerkUI.ResetSelection();H.Notify();Pass(H,2)
 check(not M.Active() and M.Status().reason:find('did not take the chosen Echo',1,true) and Orbs(H,O)==0,'8: the run ends as before')
 H.perks.currentChoice=nil;H.Notify();Pass(H,2)
 check(M.Start(),'8: a new Start');Pass(H);check(Orbs(H,O)==1,'8: and it is searched')
end

-- 9. A character that starts over at a lower level lost its Echoes: no credit.
for _,drop in ipairs({false,true}) do
 local H,M,A,O=World(TWO_GOALS);H.Board(HIT);check(M.Start(),'9: Start')
 Accept(H);Pass(H,13);check(M.Active() and Orbs(H,O)==1,'9: setup: the other Echo is searched')
 if drop then H.playerLevel=(H.playerLevel or 80)-1;Pass(H,3) end
 check(A.SetFirstLoadoutWishlistIdentity('Orb test 2',ONE),'9: setup: only the credited Echo is wanted now')
 O.charges=O.charges-1;O.offer=true;H.Board(MISS);Pass(H,4)
 check((O.redraws>0)==drop and (M.Status().reason==ENDED)==(not drop),'9: level drop='..tostring(drop)..': '..O.redraws..' '..tostring(M.Status().reason))
end
print('orb_free_pick_credit: '..checks..' checks passed')
