-- The client's own answer to a Select, and a new run below level 80, through
-- the real adapter and runtime with the synthetic service (no game or private
-- data). Result() repeats the order of the client's selection-result handler
-- (perks_service.lua, source sha256 301446e2...): it clears the pending flag;
-- "1" clears the choice and calls EchoJournal.NotifyNewEcho; "0" keeps the
-- same choice table and calls PerkUI.ResetSelection; any other body does
-- neither. The client republishes a choice only after an accepted pick, at a
-- level-up or at a world entry, and every granted answer is a new list table.
-- Offline characterization, not native evidence.
local R=dofile('tests/prototype/select_recovery_support.lua')
local scenario,finish=R.Checks()
local third={{spellId=R.Z,quality=0},{spellId=R.W,quality=1},{spellId=200014,quality=2}}
local function Result(H,body)
 local pe=ProjectEbonhold
 H.perks.pendingSelectSpellId=nil
 if body>='1' then H.perks.currentChoice=nil;pe.EchoJournal.NotifyNewEcho();H.service.RequestGrantedPerks()
 elseif body=='0' then pe.PerkUI.ResetSelection() end
end
local function Row(A,ordinal)
 local f=A.SelectRecoveryFacts()
 if f.unresolved and f.unresolved.ordinal==ordinal then return f.unresolved end
 for _,row in ipairs(f.outcomes) do if row.ordinal==ordinal then return row end end
 return {}
end

scenario('a refused Select ends its wait; the same choice is not answered again',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'0');H.Advance(1)
 check(A.SelectOutcome(1)=='refused' and not A.InFlight(),'the client answered refused: '..tostring(A.SelectOutcome(1)))
 check((A.Owned().bySpell[R.X] or 0)==0,'nothing is owned')
 local e=Nexus.AutomationEffectiveState()
 check(e.state=='waiting' and tostring(e.reason):find('the game refused',1,true)~=nil,'the wait names the refusal: '..tostring(e.reason))
 H.Advance(120)
 check(H.selectAttempts==1 and #H.actions==1,'nothing is sent again on the refused choice: '..#H.actions)
 H.Offer(R.next);H.Advance(8)
 check(H.Auto() and H.Count(R.Y)==1 and H.Count(R.X)==1,'a new choice gets one fresh decision: Y='..H.Count(R.Y))
end)
scenario('a later offer of a refused Echo is a new Select with its own result',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'0');H.Advance(1)
 H.Offer(third);H.Advance(.5);H.perks.pendingBanishIndex=nil;H.Offer(R.initial);H.Advance(12)
 check(H.Count(R.X)==2 and A.SelectUnresolved()==2,'taken once more as local #2: '..H.Count(R.X))
 Result(H,'1');R.Grant(H,R.X);H.Advance(.5)
 check(A.SelectOutcome(2)=='proven' and A.SelectOutcome(1)=='refused','the grant proves #2 only')
end)
scenario('a manual pick on the refused choice, then a new offer: Auto continues',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'0');H.Advance(12)
 assert(H.service.SelectPerk(R.Z),'setup: manual pick accepted by the client');H.Advance(.2)
 Result(H,'1');R.Grant(H,R.Z);H.Offer(R.next);H.Advance(12)
 check(H.Count(R.Y)==1 and H.Count(R.X)==1,'one fresh decision after the player\'s pick: Y='..H.Count(R.Y))
end)
scenario('a refusal that arrives after a loading screen ends the held wait',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);R.Travel(H);Result(H,'0');H.Advance(5)
 check(A.SelectOutcome(1)=='refused' and H.selectAttempts==1,'settled; nothing sent on the same choice')
 H.Offer(R.next);H.Advance(8)
 check(H.Auto() and H.Count(R.Y)==1 and H.Count(R.X)==1,'the world hold ends with it: Y='..H.Count(R.Y))
end)
scenario('control: accepted without a newer granted list stays held',function(check)
 local H,A=R.Boot();H.holdGrantedResponse=true;R.AutoSubmit(H);H.Advance(.2);Result(H,'1');H.Offer(R.next);H.Advance(60)
 check(A.SelectUnresolved()==1 and H.selectAttempts==1,'acceptance alone is no ownership and releases nothing')
 check(Row(A,1).receipt=='accepted','the receipt is kept as a fact: '..tostring(Row(A,1).receipt))
 local text=table.concat((Nexus.SupportReport.SelectRecoveryLines()),'\n')
 check(text:find('client result=accepted',1,true)~=nil,'the support report states it')
 R.Grant(H,R.X);H.Advance(8)
 check(A.SelectOutcome(1)=='proven' and H.Count(R.Y)==1 and H.Count(R.X)==1,'its exact grant still settles it')
end)
scenario('control: a cleared flag without a readable result stays held',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'');H.Offer(R.next);H.Advance(60)
 check(A.SelectUnresolved()==1 and Row(A,1).receipt==nil and H.selectAttempts==1,'an unknown body is not a refusal')
end)
scenario('control: ResetSelection for a Banish is not a refusal; a Freeze never calls it',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);ProjectEbonhold.PerkUI.ResetSelection();H.Advance(1)
 check(A.SelectUnresolved()==1,'the Select flag is still set')
 H.service.BanishPerk(1);Result(H,'');H.perks.pendingBanishIndex=nil;ProjectEbonhold.PerkUI.ResetSelection();H.Advance(30)
 check(A.SelectUnresolved()==1,'a player Banish answered after an unreadable result is not this Select\'s refusal')
 H,A=R.Boot();R.AutoSubmit(H);H.Advance(.1);H.service.FreezePerk(1);Result(H,'0');H.Advance(1)
 check(A.SelectOutcome(1)=='refused','a Freeze that still waits does not hide the refusal')
end)
scenario('control: another Select\'s refusal is not attributed to the own one',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2)
 Result(H,'');assert(H.service.SelectPerk(R.Z));Result(H,'0');H.Advance(30)
 check(A.SelectUnresolved()==1 and H.selectAttempts==2,'the own result stays unknown')
end)
scenario('a refusal after the choice was republished, or after a second click on its card',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);H.Board(R.next);Result(H,'0');H.Advance(8)
 check(A.SelectOutcome(1)=='refused' and H.Count(R.X)==1 and H.Count(R.Y)==1,'the first result after the send is its own; the new choice is decided once')
 H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);H.service.SelectPerk(R.X);Result(H,'0');H.Advance(30)
 check(A.SelectOutcome(1)=='refused' and #H.actions==1,'the client sends nothing for a click while its own pick is pending: '..tostring(A.SelectOutcome(1)))
end)

-- The same cards again. A choice is blocked as long as the game publishes
-- that very table; the game's answer plus another table is a new offer.
local function List(H,n)
 local g={['Echo 80']={{spellId=200080,quality=0}}}
 if n>0 then g['Echo 10']={};for i=1,n do g['Echo 10'][i]={spellId=R.X,quality=2} end end
 H.granted=g;H.Notify()
end
local function Souvenir(left) return {{spellId=R.X,quality=2,isGuaranteed=true,memoryRemaining=left}} end
local function Plan(want,cards)
 local H,A=R.Boot();H.holdGrantedResponse=true;H.service.GetServerActiveDesign=function() return 0 end
 local target={{spellId=R.X,quality=2,stacks=want},{spellId=R.Y,quality=1,stacks=1}}
 H.perks.serverBuildSlots[1].echoes=H.Clone(target)
 assert(A.SetLoadoutWishlistIdentity(1,'Synthetic recovery plan',target),'fixture assignment')
 H.Offer(cards or Souvenir(want));SlashCmdList.NEXUS('auto')
 for _=1,200 do H.Advance(.05);if H.Count()>0 then break end end
 assert(H.Count(R.X)==1,'fixture: one pick');H.Advance(.1)
 return H,A
end
scenario('refused, death below 80: the new run is offered the same cards',function(check)
 for _,cards in ipairs({R.initial,Souvenir(1)}) do
  local H=Plan(1,cards);Result(H,'0');H.Advance(5)
  H.Fire('PLAYER_LEAVING_WORLD');H.granted={};H.perks.currentChoice=nil;H.playerLevel=1;H.Advance(3)
  H.Fire('PLAYER_ENTERING_WORLD');H.Advance(10);H.playerLevel=2;H.Fire('PLAYER_LEVEL_UP',2)
  List(H,0);H.Board(cards);H.Advance(30)
  check(H.Count(R.X)==2 and H.selectAttempts==2,'one fresh pick in the new run: '..H.Count(R.X)-1)
 end
end)
scenario('refused, taken by the player: the same Souvenir comes again at once',function(check)
 for _,gap in ipairs({0,.05,.1,.5}) do
  local H=Plan(3);Result(H,'0');H.Advance(5);assert(H.service.SelectPerk(R.X));H.Advance(.1);Result(H,'1')
  if gap>0 then H.Advance(gap,.01) end
  H.Board(Souvenir(2));H.Advance(.05,.01);List(H,1);H.Advance(20)
  check(H.Count(R.X)==3,'gap '..gap..': Auto takes the next one: '..(H.Count(R.X)-2))
 end
end)
scenario('three owed stacks of one Souvenir, offered at any gap, then Y',function(check)
 for _,gap in ipairs({0,.05,.15,.3}) do
  local H,A=Plan(3)
  for n=1,3 do
   for _=1,200 do if H.Count(R.X)>=n then break end;H.Advance(.05) end
   if H.Count(R.X)<n then break end
   H.Advance(.1);Result(H,'1');if gap>0 then H.Advance(gap,.01) end
   H.Board(n<3 and Souvenir(3-n) or R.next);H.Advance(.05,.01);List(H,n)
  end
  H.Advance(20)
  check(H.Count(R.X)==3 and H.Count(R.Y)==1 and (A.Owned().bySpell[R.X] or 0)==3,'gap '..gap..': X='..H.Count(R.X)..' Y='..H.Count(R.Y))
 end
end)
scenario('a pick already owned is not taken twice while its granted list is late',function(check)
 for _,late in ipairs({.3,1,3,4,6,9}) do
  local H=Plan(1);Result(H,'0');H.Advance(5);assert(H.service.SelectPerk(R.X));H.Advance(.1);Result(H,'1');H.Advance(.05,.01)
  H.Board(Souvenir(2));H.Advance(late,.05);List(H,1);H.Advance(20)
  check(H.Count(R.X)==2,'player\'s pick, list '..late..' s late: extra='..(H.Count(R.X)-2))
  H=Plan(1);Result(H,'1');H.Advance(.05,.01);H.Board(Souvenir(2));H.Advance(late,.05);List(H,1);H.Advance(20)
  check(H.Count(R.X)==1,'own pick, list '..late..' s late: extra='..(H.Count(R.X)-1))
 end
end)
scenario('a player\'s pick whose granted list never comes does not stop Auto',function(check)
 local H,A=Plan(1,R.initial);Result(H,'0');H.Advance(5);assert(H.service.SelectPerk(R.Z));H.Advance(.1);Result(H,'1')
 H.Board(R.next);H.Advance(4);check(A.InFlight(),'the list is awaited first')
 H.Advance(10);check(H.Count(R.Y)==1,'then Auto continues without it: Y='..H.Count(R.Y))
end)
scenario('accepted, but the newer granted lists never show it: Auto continues',function(check)
 for _,board in ipairs({'before','after'}) do
  local H,A=Plan(1,R.initial);Result(H,'1');H.Board(R.next);if board=='before' then List(H,0) end;H.Advance(5)
  check(A.SelectUnresolved()==1 and H.selectAttempts==1,'held while a late grant is still ordinary')
  if board=='after' then List(H,0) end
  H.Advance(15)
  check(A.SelectOutcome(1)=='accepted' and (A.Owned().bySpell[R.X] or 0)==0,'ended as accepted, never owned: '..tostring(A.SelectOutcome(1)))
  check(H.Count(R.Y)==1 and H.Count(R.X)==1,'the next choice is decided once: Y='..H.Count(R.Y))
 end
end)
scenario('accepted before a loading screen, never listed: the world hold ends',function(check)
 local H,A=Plan(1,R.initial);H.Fire('PLAYER_LEAVING_WORLD');Result(H,'1');H.Advance(3);H.Fire('PLAYER_ENTERING_WORLD')
 H.Board(R.next);List(H,0);H.Advance(20)
 check(A.SelectOutcome(1)=='accepted' and H.Count(R.Y)==1 and H.Count(R.X)==1,'Y='..H.Count(R.Y)..' '..tostring(Nexus.AutomationEffectiveState().reason))
end)
scenario('an answer in the same moment as a loading screen leaves no world hold',function(check)
 local H=Plan(1,R.initial);Result(H,'0');Nexus.GameAdapter.Poll();H.Fire('PLAYER_LEAVING_WORLD');H.Advance(3)
 H.Fire('PLAYER_ENTERING_WORLD');H.Board(R.next);H.Advance(20)
 check(H.Count(R.Y)==1 and H.Count(R.X)==1,'Y='..H.Count(R.Y)..' '..tostring(Nexus.AutomationEffectiveState().reason))
end)
scenario('a Banish click the client did not send does not hide the refusal',function(check)
 local H,A=Plan(1,Souvenir(1));H.service.BanishPerk(0);Result(H,'0');H.Advance(1)
 check(A.SelectOutcome(1)=='refused','refused: '..tostring(A.SelectOutcome(1)))
end)
-- The choice a level-up asks for comes later than the level-up itself, so its
-- own notification has to wake the decision.
scenario('refused: a level-up offers the same cards a moment later, one send each',function(check)
 for _,delay in ipairs({.05,.2,.5,1.5}) do
  local H=Plan(1,R.initial);Result(H,'0');H.Advance(60)
  for n=1,2 do
   H.playerLevel=66+n;H.Fire('PLAYER_LEVEL_UP',66+n);H.Advance(delay,.05);H.Board(R.initial);H.Advance(3)
   check(H.selectAttempts==1+n,'reply '..delay..' s, level-up '..n..': '..H.selectAttempts-1)
   if H.perks.pendingSelectSpellId then Result(H,'0') end;H.Advance(60)
   check(H.selectAttempts==1+n,'reply '..delay..' s, level-up '..n..', no second send: '..H.selectAttempts-1)
  end
 end
end)
scenario('control: an unanswered pick is not sent again after a level-up or a loading screen',function(check)
 for _,delay in ipairs({.05,.5,1.5}) do
  local H,A=Plan(1,R.initial);H.playerLevel=67;H.Fire('PLAYER_LEVEL_UP',67);H.Advance(delay,.05);H.Board(R.initial);H.Advance(30)
  H.Fire('PLAYER_LEAVING_WORLD');H.Advance(3);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(delay,.05);H.Board(R.initial);H.Advance(30)
  check(H.selectAttempts==1 and A.SelectUnresolved()==1,'reply '..delay..' s: held, one send: '..H.selectAttempts)
 end
end)
scenario('the player clicks the same card before the answer: Auto continues',function(check)
 for _,late in ipairs({.1,3}) do
  local H,A=Plan(1,R.initial);assert(H.service.SelectPerk(R.X)==false,'the client refuses the second click');H.Advance(.1)
  Result(H,'1');H.Board(R.next);H.Advance(late,.05);List(H,1);H.Advance(15)
  check(H.Count(R.Y)==1 and H.Count(R.X)==1,'accepted, list '..late..' s later: Y='..H.Count(R.Y))
  check(A.SelectOutcome(1)=='accepted' and A.Owned().bySpell[R.X]==1,'the list alone shows the copy, its rise is not credited: '..tostring(A.SelectOutcome(1)))
 end
 local H,A=Plan(1,R.initial);H.service.SelectPerk(R.X);H.Advance(60)
 check(#H.actions==1 and A.SelectUnresolved()==1,'control: before any answer it sends and ends nothing')
end)
scenario('that click, and the list after the accepted pick is lost: one paced request ends it',function(check)
 local function Lost(click,answered)
  local H,A=Plan(1,R.initial);if click then H.service.SelectPerk(R.X) end;H.Advance(.1)
  Result(H,'1');H.Board(R.next);local ask,asked=H.service.RequestGrantedPerks,0
  H.service.RequestGrantedPerks=function() asked=asked+1;ask();if answered then List(H,1) end end
  return H,A,function() return asked end
 end
 local H,A,Asked=Lost(true,true);H.Advance(9);check(Asked()==0,'nothing extra is asked at first: '..Asked())
 H.Advance(8)
 check(Asked()==1 and H.Count(R.Y)==1 and H.Count(R.X)==1,'one request, the next choice is taken once: '..Asked()..' Y='..H.Count(R.Y))
 check(A.SelectOutcome(1)=='accepted' and A.Owned().bySpell[R.X]==1,'the copy comes from the list, not from the pick: '..tostring(A.SelectOutcome(1)))
 Result(H,'1');H.granted=H.Clone(H.granted);H.granted['Echo 9']={{spellId=R.Y,quality=1}};H.Notify();H.Advance(5)
 local asked,steps=Asked(),Nexus.RecomputeStats().fullSteps;H.Advance(120)
 check(Asked()==asked and #H.actions==2,'then nothing is asked or sent for 120 s: '..Asked()-asked)
 check(Nexus.RecomputeStats().fullSteps-steps<=130,'no repeated work: '..Nexus.RecomputeStats().fullSteps-steps)
 H,A,Asked=Lost(false,false);H.Advance(120);local plain=Asked()
 H,A,Asked=Lost(true,false);H.Advance(120)
 check(Asked()==plain and #H.actions==1 and A.SelectUnresolved()==1,'control: no list ever, held, asked as often as without the click: '..Asked()..' '..plain)
end)
scenario('a refused choice is tried once more per republished offer, never on its own',function(check)
 local H=Plan(1,R.initial);Result(H,'0');H.Advance(120)
 check(H.selectAttempts==1,'no send while the same choice stands')
 for n=1,3 do
  H.playerLevel=66+n;H.Fire('PLAYER_LEVEL_UP',66+n);H.Board(R.initial);H.Advance(3);Result(H,'0');H.Advance(60)
  check(H.selectAttempts==1+n and #H.actions==1+n,'level-up '..n..': one send: '..H.selectAttempts)
 end
end)
scenario('control: the same cards republished before any answer are not a new offer',function(check)
 local H,A=Plan(1,R.initial);H.Board(R.initial);H.Advance(60)
 check(H.selectAttempts==1 and A.SelectUnresolved()==1,'unanswered: held, never resent')
 Result(H,'');H.Board(R.initial);H.Advance(60)
 check(H.selectAttempts==1 and A.SelectUnresolved()==1,'an unreadable answer: held, never resent')
end)

scenario('a new run below level 80 voids the old run\'s Select and Auto continues',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'1');H.Advance(5)
 assert(A.SelectUnresolved()==1 and A.LevelBurstStats().runBoundaryArmed==false,'setup: held, level 80 never seen')
 -- Death accepted: the client resets the character to level 1 and reloads.
 H.Fire('PLAYER_LEAVING_WORLD');H.playerLevel=1;H.granted={};H.perks.currentChoice=nil;H.Advance(3)
 H.Fire('PLAYER_ENTERING_WORLD');H.Advance(8)
 check(A.SelectOutcome(1)=='voided' and not A.InFlight(),'voided, never proven: '..tostring(A.SelectOutcome(1)))
 check(A.LevelBurstStats().runBoundaryGeneration==1,'one run boundary')
 H.playerLevel=2;H.Fire('PLAYER_LEVEL_UP',2);H.granted={['Echo 80']={{spellId=200080,quality=0}}};H.Offer(R.next);H.Advance(12)
 check(H.Auto() and H.Count(R.Y)==1 and H.Count(R.X)==1,'Auto decides again in the new run: Y='..H.Count(R.Y)..' '..tostring(Nexus.AutomationEffectiveState().reason))
end)
scenario('one level drop is one run boundary while Auto is OFF',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);SlashCmdList.NEXUS('auto');H.playerLevel=1
 for _=1,5 do A.Poll() end
 H.Advance(5)
 check(A.LevelBurstStats().runBoundaryGeneration==1 and A.SelectOutcome(1)=='voided','counted once: '..A.LevelBurstStats().runBoundaryGeneration)
end)
scenario('control: a new run with the old flag still set sends nothing',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(12);H.playerLevel=1;H.granted={};H.Advance(5)
 check(A.SelectOutcome(1)=='voided' and A.InFlight(),'voided, and the pending flag holds every Echo action')
 H.playerLevel=2;H.Offer(R.next);H.Advance(20)
 check(H.selectAttempts==1 and #H.actions==1,'nothing is sent while the client shows a selection pending')
end)
scenario('control: death, loading, a level-up or an unreadable level end nothing',function(check)
 local H,A=R.Boot();R.AutoSubmit(H);H.Advance(.2);Result(H,'');H.Fire('PLAYER_DEAD');R.Travel(H)
 H.playerLevel=0;H.Advance(1);H.playerLevel=67;H.Fire('PLAYER_LEVEL_UP',67);H.Offer(R.next);H.Advance(60)
 check(A.SelectUnresolved()==1 and H.selectAttempts==1,'still held')
 check(A.LevelBurstStats().runBoundaryGeneration==0,'no run boundary')
end)
scenario('control: without an unresolved Select a level drop below 80 is as before',function(check)
 local H,A=R.Boot();H.playerLevel=40;H.Advance(2);H.playerLevel=1;H.Advance(2)
 check(A.LevelBurstStats().runBoundaryGeneration==0,'no new boundary rule for a run with nothing pending')
end)
finish()
