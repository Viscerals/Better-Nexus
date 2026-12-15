-- Ordinary Auto across a loading screen inside one UI session. The selection
-- stays ON; actions are held from PLAYER_LEAVING_WORLD until the entry that
-- closes it has settled with the adapter ready. An entry with no observed leave
-- (login, /reload, or anything this session cannot classify) and a logout turn
-- Auto OFF. An action sent before the leave and unresolved at it stays
-- unresolved and holds automation until player input (scenarios 10-12).
-- Real runtime, adapter, policy and panel; synthetic game surface.
-- Two copies of the x2 target: both the released and the adaptive policy Freeze one.
local WANT={{spellId=200001,quality=1},{spellId=200001,quality=1},{spellId=200020,quality=0}}
local function Boot(before)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua');H.pendingRolls=2
 H.perks.serverActiveSlot=1
 H.perks.serverBuildSlots={[1]={name='Active saved build',verified=true,
  echoes={{spellId=200001,quality=1,stacks=2}}}}
 -- Every board-action attempt, accepted or refused, so a resend cannot hide
 -- behind the fake service refusing a second call while one is pending.
 H.attempts=0
 for _,name in ipairs({'SelectPerk','BanishPerk','FreezePerk','RequestReroll'})do
  local call=H.service[name];H.service[name]=function(...)H.attempts=H.attempts+1;return call(...)end
 end
 if before then before(H) end
 -- H.Boot's own sequence, with the real runtime instance captured as Main
 -- creates it (no product seam is added for the test).
 for line in io.lines('Nexus.toc') do
  line=line:gsub('\r','')
  if line~='' and not line:match('^#') then
   local chunk,err=loadfile((line:gsub('\\','/')));assert(chunk,err);chunk('Nexus',{})
  end
 end
 local factory=Nexus.MainInternals.AutomationRuntime;local new=factory.New
 factory.New=function(...)H.runtime=new(...);return H.runtime end
 H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD');H.Advance(20,.05)
 H.AcknowledgeOverwriteWarnings()
 assert(H.runtime,'runtime instance captured')
 assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,'Assigned plan',{{spellId=200001,quality=1,stacks=2}}),'assign the plan')
 -- Board actions the service accepted (the policy picks which one).
 local BOARD={take=true,freeze=true,banish=true,reroll=true}
 function H.Takes()local n=0;for _,a in ipairs(H.actions)do if BOARD[a[1]] then n=n+1 end end;return n end
 function H.Auto()return Nexus.RecomputeStats().autoEnabled end
 function H.Allowed()return H.runtime.AutoAllowed()end
 function H.Offer(cards)H.Board(cards or WANT);H.Notify()end
 return H
end
-- The header's state words and the control beside them, which names the click.
local function Label()
 local text=(NexusPanel._contextAutoState:GetText() or '')..' / '..(NexusPanel._autoBtn:GetText() or '')
 return (text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''))
end

-- 1. Control: this rig does act on the board when Auto is ON and nothing
-- holds it, so every "no action" below is a real hold, not a dead rig.
do
 local H=Boot();H.Offer();H.Advance(.5)
 assert(H.Takes()==0 and not H.Auto(),'starts OFF: no action')
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.Auto() and H.Takes()==1,'control: Auto ON acts on the board, actions='..H.Takes())
end

-- 2. A loading screen keeps the selection and holds actions until the entry
-- has settled; the first action comes only after the settle, exactly once.
do
 local H=Boot();SlashCmdList.NEXUS('auto');H.Advance(1)
 assert(H.Auto() and H.Takes()==0,'Auto ON with no board: nothing to act on')
 H.Fire('PLAYER_LEAVING_WORLD')
 local ok,why=H.Allowed()
 assert(H.Auto(),'leaving world keeps the Auto selection')
 assert(not ok and tostring(why):find('loading screen',1,true),'leaving world holds actions: '..tostring(why))
 H.Offer();H.Advance(5)
 assert(H.Takes()==0,'no action while the loading screen is open, however long')
 H.Fire('PLAYER_ENTERING_WORLD')
 ok,why=H.Allowed()
 assert(H.Auto() and not ok and tostring(why):find('settling',1,true),'the closing entry settles first: '..tostring(why))
 H.Advance(2.5)
 assert(H.Takes()==0,'no action inside the settle window')
 -- The settle end schedules its own step: the action follows within one
 -- intent beat (0.4 s) and poll, not at a later fallback recompute.
 H.Advance(1.2)
 assert(H.Auto() and H.Allowed(),'after the settle the selection acts again')
 assert(H.Takes()==1,'one action after the settle, actions='..H.Takes())
 H.Advance(3);assert(H.Takes()==1 and H.attempts==1,'and only once')
end

-- 3. A prepared (unsubmitted) action is dropped at the leave, recorded as such,
-- and not sent during the loading screen or the settle.
do
 local H=Boot();H.Offer();H.Advance(.5);SlashCmdList.NEXUS('auto');H.Advance(.25)
 local life=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.Takes()==0 and life.state=='prepared','an action is prepared, not yet sent: '..tostring(life.state))
 H.Fire('PLAYER_LEAVING_WORLD')
 life=Nexus.RecomputeStats().lastActionLifecycle
 assert(life.state=='superseded' and life.reason=='world_transition','prepared action dropped at the leave: '..tostring(life.state)..'/'..tostring(life.reason))
 H.Advance(3);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(2.5)
 assert(H.Takes()==0 and H.attempts==0,'the dropped action is not sent before the settle ends')
end

-- 4. A submitted action whose result has not arrived is not resent after the
-- transition: it stays unresolved and holds the board (scenario 10).
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.Takes()==1 and H.attempts==1,'one board action submitted')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD')
 -- Well past the settle, the confirmation timeout and several fallback
 -- recomputes: the unanswered action keeps holding the same board.
 for _=1,6 do
  H.Advance(5)
  assert(H.Auto() and H.attempts==1,'no resend or new action on the unresolved board, attempts='..H.attempts..' at '..H.now)
 end
end

-- 5. An entry with no observed leave cannot be classified and turns Auto OFF;
-- so does a logout. Neither is later restored.
do
 local H=Boot();Nexus.Panel.Show();SlashCmdList.NEXUS('auto');H.Advance(.5)
 assert(Label()=='Auto ON / Stop','button shows ON: '..Label())
 H.Fire('PLAYER_ENTERING_WORLD')
 assert(not H.Auto(),'entry without an observed leave revokes Auto')
 assert(Label()=='Auto OFF / Start','button shows OFF after the revoke: '..Label())
 H.Offer();H.Advance(5);assert(H.Takes()==0,'revoked: no action')
 SlashCmdList.NEXUS('auto');H.Advance(.2);H.Fire('PLAYER_LEAVING_WORLD');H.Fire('PLAYER_ENTERING_WORLD')
 H.Fire('PLAYER_ENTERING_WORLD')
 assert(not H.Auto(),'a second entry after the closing one is unclassified and revokes')
 SlashCmdList.NEXUS('auto');H.Fire('PLAYER_LOGOUT')
 assert(not H.Auto(),'logout revokes Auto')
end

-- 6. The settle also waits for the adapter's readiness evidence (a real player
-- name after entry); unknown readiness stays held however long it lasts.
do
 local H=Boot();SlashCmdList.NEXUS('auto');H.Advance(.5)
 H.Fire('PLAYER_LEAVING_WORLD');H.Offer()
 local name=UnitName;UnitName=function()return 'Unknown' end
 H.Fire('PLAYER_ENTERING_WORLD');H.Advance(10)
 local ok,why=H.Allowed()
 assert(H.Auto() and not ok and tostring(why):find('settling',1,true),'unknown player identity keeps the hold: '..tostring(why))
 assert(H.Takes()==0,'no action while readiness is unknown')
 UnitName=name;H.Advance(6)
 assert(H.Takes()==1,'readiness restored: acts, actions='..H.Takes())
end

-- 7. Turning Auto ON during a loading screen still waits for the closing entry
-- and its settle; turning it OFF there is honoured on entry.
do
 local H=Boot();H.Fire('PLAYER_LEAVING_WORLD');SlashCmdList.NEXUS('auto');H.Offer();H.Advance(3)
 assert(H.Auto() and H.Takes()==0,'ON during the loading screen: held')
 H.Fire('PLAYER_ENTERING_WORLD');H.Advance(2);assert(H.Takes()==0,'held inside the settle')
 H.Advance(2);assert(H.Takes()==1,'acts after the settle')
 local J=Boot();SlashCmdList.NEXUS('auto');J.Fire('PLAYER_LEAVING_WORLD');SlashCmdList.NEXUS('auto')
 J.Fire('PLAYER_ENTERING_WORLD');J.Offer();J.Advance(5)
 assert(not J.Auto() and J.Takes()==0,'OFF chosen during the loading screen stays OFF')
end

-- 8. While actions are held with no board, the button shows the selection
-- (ON), and the hold reason is in the status line; one click turns it OFF.
do
 local H=Boot();Nexus.Panel.Show();SlashCmdList.NEXUS('auto');H.Advance(.5)
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(1)
 assert(H.Auto() and Label()=='Auto ON / Stop','held during the loading screen, button ON: '..Label())
 H.Fire('PLAYER_ENTERING_WORLD');H.Advance(1)
 assert(not H.Allowed() and Label()=='Auto ON / Stop','settling, button still ON: '..Label())
 NexusPanel._autoBtn:Click();H.Advance(.5)
 assert(not H.Auto() and Label()=='Auto OFF / Start','one click during a hold turns the selection OFF: '..Label())
end

-- 9. Labels for the header button: Auto --, Auto ON, Auto OFF.
-- Consent is unchanged. The OFF colour is now a neutral light grey (stale
-- presentation pin updated, finish pass item E: the design's Auto OFF is the
-- ordinary state, not red); the words still carry the state. The fit is
-- scenario 22.
-- v12 (Root's focused run stopped here: "header button size: 60x15"). The
-- check asked for 84 x 22, the former fixed slot. In the approved compact
-- header the control is as wide as the widest of its three labels with the
-- room kept clear at its two ends (the draft's 16 pixels, never under the
-- two 6-unit insets of the label fit), held to three tenths of the panel,
-- and the draft's 22 pixels high; one design pixel is 284 / 420 unit. So
-- every label is whole on one line in it, and it does not change size with
-- the label it shows. Stated here from the draft and from the labels
-- themselves (this harness measures a text at 6 units a byte), not read
-- back from the slot table alone: 8 bytes x 6 + 12 = 60 wide, 15 high, in
-- the 284-unit panel. The former 84 x 22 slot stays asked where it still
-- applies, without the compact metrics (scenario 22).
do
 local H=Boot();Nexus.Panel.Show();H.Advance(.5)
 assert(Label()=='Auto OFF / Start','OFF label: '..Label())
 local btn=NexusPanel._autoBtn
 local slots=Nexus.Panel.HeaderSlots()
 local widest=0
 -- The A + B prototype: the control names its click (Stop, Start, or Auto --
 -- while unknown: 7 bytes x 6 = 42) and stands in the Auto row, in the row
 -- buttons' column where that is wider than its own labels need.
 for _,key in ipairs({'orb.button.stop','orb.button.start','panel.button.auto_unknown'}) do
  widest=math.max(widest,6*#(Nexus.Localization.Text(key)))
 end
 local function Design(px) return math.max(1,math.floor(px*284/420+0.5)) end
 local column=NexusPanel._switchBtn:GetWidth()
 assert(type(slots)=='table' and slots.compact~=nil and widest==42 and slots.autoWidth==widest+math.max(Design(16),12)
  and btn:GetWidth()==math.max(slots.autoWidth,column) and btn:GetWidth()<=math.floor(NexusPanel:GetWidth()*0.4) and btn:GetHeight()==Design(22)
  and btn:GetHeight()==slots.height and rawget(btn,'_nexusWrapped')==nil,
  'header button size: '..tostring(btn:GetWidth())..'x'..tostring(btn:GetHeight())..' for a widest label of '..widest
   ..' in a panel of '..tostring(NexusPanel:GetWidth()))
 local state=NexusPanel._contextAutoState
 assert((state:GetText() or ''):find('|cffd9d9d9',1,true) and not (state:GetText() or ''):find('|cffe63c3c',1,true),
  'OFF is neutral light grey, not red')
 NexusPanel._autoBtn:Click();H.Advance(.5)
 assert(H.Auto() and Label()=='Auto ON / Stop','button click turns Auto ON: '..Label())
 assert((state:GetText() or ''):find('|cff2ee62e',1,true),'ON colour unchanged')
 NexusPanel._autoBtn:Click();H.Advance(.5)
 assert(not H.Auto() and Label()=='Auto OFF / Start','button click turns Auto OFF: '..Label())
 local src=io.open('ui/Panel.lua'):read('*a')
 assert(src:find('unknown = "Auto --"',1,true),'unknown-state label is Auto --')
 assert(not src:find('Automation: ',1,true) and not src:find('Auto: ',1,true),'the older labels are gone')
end

-- 10. Whatever still waited for the server at the leave stays unresolved
-- after the loading screen. A missing, returning or different board, the
-- confirmation timeout and the adapter's dead-latch watchdog are not its
-- result, so nothing dependent is sent. Every variant runs past the watchdog
-- with a board present and the adapter no longer in flight: only this hold is
-- left to stop a dependent action. Auto stays ON and the reason is shown.
-- On the pilot head 443453b every variant but "no update frame" sent a
-- dependent action; that one was already held by the same-board rule and
-- checks only the hold and its reason here. The last two variants have no
-- runtime intent at the leave: one poll before it, the older rule took the
-- board read as the Freeze's result, and only the adapter's latch is live.
local OTHER={{spellId=200001,quality=1},{spellId=200030,quality=0},{spellId=200031,quality=1}}
local function Leave(H)H.Fire('PLAYER_LEAVING_WORLD');H.Board({});H.Notify()end
local VARIANTS={
 {'board cleared in the loading screen',function(H)Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end},
 {'no update frame between leave and entry',function(H)Leave(H);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end},
 {'board cleared after the settle',function(H)H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD')
   H.Advance(5);H.Board({});H.Notify();H.Advance(3);H.Offer()end},
 {'board returns late',function(H)Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(20);H.Offer()end},
 {'loading longer than the watchdog',function(H)Leave(H);H.Advance(15);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end},
 {'a different board after entry',function(H)Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER)end},
 {'already expired at the leave',function(H)H.Advance(12)
   assert(Nexus.RecomputeStats().lastActionLifecycle.state=='expired','precondition: expired, still holding the same board')
   Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end},
 {'latch cleared on the same board before the leave',function(H)H.perks.pendingFreezeIndex=nil;H.Advance(1)
   assert(Nexus.RecomputeStats().lastActionLifecycle.state=='uncertain','precondition: uncertain on the same board')
   Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end},
 {'board cleared one poll before the leave',function(H)H.Board({});H.Notify();H.Advance(.5)
   assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1 and H.perks.pendingFreezeIndex~=nil,'precondition: the clear was taken as the result; the latch is live')
   H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer()end,true},
 {'a different board one poll before the leave',function(H)H.Offer(OTHER);H.Advance(.5)
   assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1 and H.perks.pendingFreezeIndex~=nil,'precondition: the new board was taken as the result; the latch is live')
   H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER)end,true},
}
for _,v in ipairs(VARIANTS) do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.attempts==1 and l.actionType=='freeze' and l.state=='submitted',v[1]..': one Freeze sent, no reply: '..tostring(l.actionType)..'/'..tostring(l.state))
 local sentAt=H.now
 v[2](H)
 local stop=math.max(H.now+10,sentAt+14)
 while H.now<stop do
  H.Advance(2)
  assert(H.attempts==1,v[1]..': nothing dependent is sent, attempts='..H.attempts..' at +'..(H.now-sentAt))
 end
 local ok,why=H.Allowed()
 l=Nexus.RecomputeStats().lastActionLifecycle
 assert(Nexus.GameAdapter.Board() and not Nexus.GameAdapter.InFlight(),v[1]..': reached: a board is present and the adapter holds nothing')
 assert(H.Auto() and not ok and tostring(why):find('no confirmed result for freeze sent before the loading screen',1,true),v[1]..': held, reason shown: '..tostring(why))
 if not v[3] then
  assert(l.state=='uncertain' and l.reason=='world_transition',v[1]..': still unresolved: '..tostring(l.state)..'/'..tostring(l.reason))
  assert(Nexus.RecomputeStats().actionLifecycle.confirmed==0,v[1]..': no confirmation recorded')
 end
end

-- 11. Only new player input ends that hold: Auto off and on again. The earlier
-- action is recorded as uncertain (player_resumed), never as confirmed, and
-- automation continues within one beat and poll.
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 assert(H.attempts==1 and not H.Allowed() and not Nexus.GameAdapter.InFlight(),'held after the watchdog, before the player acts')
 SlashCmdList.NEXUS('auto');SlashCmdList.NEXUS('auto')
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.Auto() and l.state=='uncertain' and l.reason=='player_resumed','the player ends the hold; the result stays unknown: '..tostring(l.state)..'/'..tostring(l.reason))
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==0,'nothing was confirmed')
 H.Advance(1.2)
 assert(H.attempts==2,'automation continues after the player input, attempts='..H.attempts)
end

-- 12. Control: an action whose result arrived before the leave holds nothing.
-- After the settle the next action follows without a click.
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1,'one Freeze sent')
 local frozen=H.Clone(WANT);frozen[1].isFrozen=true
 H.perks.pendingFreezeIndex=nil;H.Offer(frozen);H.Advance(.3)
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1,'the answered Freeze is confirmed by its board change')
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(frozen)
 H.Advance(2.5);assert(H.attempts==1,'held inside the settle')
 -- Bounded: the settle ends at +3 s; the next action is prepared there and
 -- sent after its 0.4 s beat and a poll (measured +3.8 s).
 H.Advance(1.5);assert(H.attempts==2 and H.Allowed(),'resumes without a click within 1 s of the settle end, attempts='..H.attempts)
end
-- 13. A latch the player started (no runtime action) that still waits at the
-- leave holds automation the same way after the loading screen.
do
 local H=Boot();H.Offer();H.Advance(.5)
 H.perks.pendingFreezeIndex=1 -- the player's own Freeze, not answered
 SlashCmdList.NEXUS('auto');H.Advance(1)
 assert(H.attempts==0 and Nexus.GameAdapter.InFlight(),'precondition: the player latch holds the board; automation sent nothing')
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 local ok,why=H.Allowed()
 assert(Nexus.GameAdapter.Board() and not Nexus.GameAdapter.InFlight(),'reached: the watchdog released the player latch')
 assert(H.attempts==0 and not ok and tostring(why):find('freeze sent before the loading screen',1,true),'held, reason shown: '..tostring(why)..', attempts='..H.attempts)
end

-- 13b. Only a Take's own grant ends its hold. An automatic Freeze that was
-- expired at the leave stays unresolved when a Select the player sent at the
-- same time is granted.
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(12)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.state=='expired' and not Nexus.GameAdapter.InFlight(),
  'precondition: the Freeze is expired and its latch is dead')
 H.perks.pendingSelectSpellId=200020 -- the player's own Select, still waiting
 Leave(H)
 H.perks.pendingSelectSpellId=nil;H.granted={['Echo 20']={{spellId=200020}}};H.Notify()
 H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for freeze and take',1,true),'the Freeze still holds: '..tostring(why)..', attempts='..H.attempts)
end

-- 13c. Every item still pending at the leave is recorded. The automatic
-- Take waits for its grant while the player's own Freeze latch is live: the
-- Take's grant alone does not end the hold, and the watchdog release of the
-- player's latch is not a result either.
do
 local H=Boot();H.run={remainingBanishes=0,totalRerolls=0,usedRerolls=0,totalFreezes=0,usedFreezes=0}
 H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','one Take sent')
 H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(.3) -- answered; the grant lags
 H.perks.pendingFreezeIndex=1 -- the player's own Freeze on the new board, never answered
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER)
 local g=H.Clone(H.granted) or {};g['Echo 1']=g['Echo 1'] or {};table.insert(g['Echo 1'],{spellId=200001});H.granted=g;H.Notify()
 H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for freeze and take',1,true),'held for the player latch: '..tostring(why)..', attempts='..H.attempts)
 assert(not Nexus.GameAdapter.InFlight(),'reached: the Take is granted and the player latch is dead')
end

-- 13d. A grant of another spell does not confirm a crossed Take. The
-- automatic Take failed on the same board; the player's own Select of another
-- spell is granted in the loading screen. The Take stays unresolved.
do
 local H=Boot();H.run={remainingBanishes=0,totalRerolls=0,usedRerolls=0,totalFreezes=0,usedFreezes=0}
 H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','one Take sent')
 H.perks.pendingSelectSpellId=nil;H.Advance(1) -- refused: the latch clears on the same board
 assert(Nexus.RecomputeStats().lastActionLifecycle.state=='uncertain','precondition: the Take is uncertain on the same board')
 H.perks.pendingSelectSpellId=200020 -- the player's own Select of another spell
 Leave(H);H.perks.pendingSelectSpellId=nil;H.granted={['Echo 20']={{spellId=200020}}};H.Notify()
 H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for 2 take requests',1,true),'the Take still holds: '..tostring(why))
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==0,'the other grant confirms nothing')
end

-- 14. A Take that crosses the loading screen is resolved by its grant, the
-- one supported result (the adapter's ConfirmAwaitingGrant rule). Before the
-- grant it holds; after it, automation continues without a click.
local NOCHARGES={remainingBanishes=0,totalRerolls=0,usedRerolls=0,totalFreezes=0,usedFreezes=0}
do
 local H=Boot();H.run=NOCHARGES;H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.attempts==1 and l.actionType=='take' and l.state=='submitted','one Take sent: '..tostring(l.actionType)..'/'..tostring(l.state))
 H.Fire('PLAYER_LEAVING_WORLD')
 H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(1) -- answered in the loading screen; the board moved on
 H.Advance(1);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('take sent before the loading screen',1,true),'no grant yet: held: '..tostring(why))
 local g=H.Clone(H.granted) or {};g['Echo 1']=g['Echo 1'] or {};table.insert(g['Echo 1'],{spellId=200001});H.granted=g;H.Notify()
 H.Advance(1.5)
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1,'the grant confirms the Take')
 assert(H.attempts==2 and H.Allowed(),'continues without a click within 1.5 s of the grant, attempts='..H.attempts)
end

-- 14b. Bounded: when the grant arrives in the loading screen, the Take is
-- resolved by then and the next action follows the settle like scenario 12.
do
 local H=Boot();H.run=NOCHARGES;H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','one Take sent')
 H.Fire('PLAYER_LEAVING_WORLD')
 H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(1)
 local g=H.Clone(H.granted) or {};g['Echo 1']=g['Echo 1'] or {};table.insert(g['Echo 1'],{spellId=200001});H.granted=g;H.Notify()
 H.Advance(1);H.Fire('PLAYER_ENTERING_WORLD')
 H.Advance(2.5);assert(H.attempts==1,'held inside the settle')
 H.Advance(1.5);assert(H.attempts==2,'continues within 1 s of the settle end, attempts='..H.attempts)
end

-- 15. The level-80 save gate is held too, and the status line says why; after
-- player input it runs. A final Take whose grant arrives in the loading
-- screen lets the save gate run after the settle without a click.
local function Granted(n,withTarget)
 local g,c={},0
 for i=2,90 do if c>=n then break end;g['Echo '..i]={{spellId=200000+i}};c=c+1 end
 if withTarget then g['Echo 1']={{spellId=200001}} end
 return g
end
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(14)
 assert(not Nexus.GameAdapter.Board() and H.runtime.StatusLine():find('auto paused: no confirmed result for freeze sent before the loading screen',1,true),
  'no board: the hold says why: '..H.runtime.StatusLine())
 H.playerLevel=80;H.granted=Granted(79,false);Nexus.GameAdapter.RequestGranted();H.Notify();H.Advance(6)
 local o=Nexus.GameAdapter.Owned()
 assert(o.synced and o.total==79,'reached: level 80, run complete, no board: '..tostring(o.total))
 local status=H.runtime.StatusLine()
 assert(status:find('auto paused: no confirmed result for freeze sent before the loading screen',1,true),'the save gate is held and says why: '..status)
 SlashCmdList.NEXUS('auto');SlashCmdList.NEXUS('auto');H.Advance(.5)
 status=H.runtime.StatusLine()
 assert(status:find('run complete',1,true),'after player input the save gate runs: '..status)
end
do
 local H=Boot();H.run=NOCHARGES
 H.playerLevel=80;H.granted=Granted(78,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer({{spellId=200001,quality=1},{spellId=200089,quality=0},{spellId=200090,quality=1}})
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','the final Take is sent')
 H.Fire('PLAYER_LEAVING_WORLD')
 H.perks.pendingSelectSpellId=nil;H.Board({});H.Notify();H.granted=Granted(78,true);H.Notify()
 H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4.5)
 local status=H.runtime.StatusLine()
 assert(H.Allowed() and status:find('run complete',1,true),'the granted final Take lets the save gate run without a click: '..status)
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1,'the Take is confirmed by its grant on the save path too')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4.5)
 assert(H.Allowed() and H.runtime.StatusLine():find('run complete',1,true),'a second zone holds nothing: '..H.runtime.StatusLine())
end
do
 local H=Boot();H.playerLevel=80;H.granted=Granted(78,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.attempts==1 and l.state=='submitted' and l.actionType~='take','one non-Take action sent at level 80: '..tostring(l.actionType))
 Leave(H);H.granted=Granted(79,false);H.Notify() -- the run completes by another grant
 H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(14)
 local o=Nexus.GameAdapter.Owned()
 local status=H.runtime.StatusLine()
 assert(o.synced and o.total==79,'reached: the save path at level 80: '..tostring(o.total))
 assert(status:find('auto paused: no confirmed result for '..l.actionType..' sent before the loading screen',1,true),'the save path says why: '..status)
end
-- 16. At level 80 a proven final Take with no choice (full 79 copies)
-- is confirmed and released before the idle/save render. A later zone
-- holds nothing and must not record its confirmation again.
do
 local H=Boot();H.run=NOCHARGES
 H.playerLevel=80;H.granted=Granted(78,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer({{spellId=200001,quality=1},{spellId=200089,quality=0},{spellId=200090,quality=1}})
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','the final Take is sent')
 H.perks.pendingSelectSpellId=nil;H.Board({});H.Notify();H.granted=Granted(78,true);H.Notify();H.Advance(34)
 local proven=Nexus.RecomputeStats()
 assert(proven.lastActionLifecycle.state=='confirmed' and proven.lastActionLifecycle.reason=='grant_observed' and Nexus.PendingIntentState()==nil,'the proven final Take is confirmed and released before the zone')
 assert(proven.actionLifecycle.confirmed==1,'the final Take is confirmed exactly once before the zone')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4.5)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(l.state=='confirmed' and l.reason=='grant_observed','the observed grant remains its result after the zone: '..tostring(l.state)..'/'..tostring(l.reason))
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1 and H.attempts==1,'the zone neither duplicates confirmation nor resends the final Take')
 assert(H.Allowed() and H.runtime.StatusLine():find('run complete',1,true),'the zone holds nothing: '..H.runtime.StatusLine())
end

-- 16a. The exact grant can be proven by an adapter poll immediately before
-- leaving the world, before the next runtime step consumes it. Keep the
-- positive world-leave branch covered as well as the earlier idle release.
do
 local H=Boot();H.run=NOCHARGES
 H.playerLevel=80;H.granted=Granted(78,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer({{spellId=200001,quality=1},{spellId=200089,quality=0},{spellId=200090,quality=1}})
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.PendingIntentState()=='submitted','one final Take is submitted before the direct poll')
 H.perks.pendingSelectSpellId=nil;H.Board({});H.granted=Granted(78,true)
 Nexus.GameAdapter.RequestGranted();Nexus.GameAdapter.Poll()
 local owned=Nexus.GameAdapter.Owned()
 assert(owned.synced and owned.total==79 and not Nexus.GameAdapter.SelectUnresolved(),'the adapter proved the exact final grant before the next runtime step')
 assert(Nexus.PendingIntentState()=='submitted' and (Nexus.RecomputeStats().actionLifecycle.confirmed or 0)==0,'the runtime has not consumed that proof before the leave')
 H.Fire('PLAYER_LEAVING_WORLD')
 local life=Nexus.RecomputeStats().lastActionLifecycle
 assert(life.state=='confirmed' and life.reason=='grant_observed' and Nexus.PendingIntentState()==nil,'the leave itself confirms and releases the already-proven Take')
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1 and H.attempts==1,'the leave records one confirmation without a resend')
 H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4.5)
 assert(H.Allowed() and H.runtime.StatusLine():find('run complete',1,true),'after settling, no unresolved world hold remains')
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==1 and H.attempts==1,'later steps neither duplicate confirmation nor resend')
end

-- 17. A later leave adds its pending items to an open hold. At the first
-- leave only the automatic Take waited (its grant could end the hold). The
-- player's own Freeze, sent during that hold, is pending at the second
-- leave, so the Take's grant no longer ends the hold.
do
 local H=Boot();H.run=NOCHARGES;H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','one Take sent')
 H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(.3) -- answered; the grant lags
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER);H.Advance(5)
 assert(not H.Allowed(),'held after the first zone')
 H.perks.pendingFreezeIndex=1 -- the player's own Freeze during the hold, never answered
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER)
 local g=H.Clone(H.granted) or {};g['Echo 1']=g['Echo 1'] or {};table.insert(g['Echo 1'],{spellId=200001});H.granted=g;H.Notify()
 H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for freeze and take',1,true),'held for the player latch: '..tostring(why)..', attempts='..H.attempts)
 assert(not Nexus.GameAdapter.InFlight(),'reached: the Take is granted and the player latch is dead')
end
-- 18. Two Select requests pending at the leave are two requests, also for
-- the same spell: the automatic Take waits for its grant and the player
-- clicks another copy of that spell (a live latch). One grant does not end
-- the hold, the watchdog release of the player's latch does not erase it,
-- and a second zone keeps it. Player input ends that hold without recording
-- a confirmation, but not the adapter's own Select, which waits for its exact
-- settlement: for a different spell once the player's Select flag has
-- cleared; for the same spell never (the player's Select of that spell makes
-- any grant ambiguous for good -- no supported receipt says which request it
-- answered -- so automation stays held). Control: the automatic Take alone is
-- one request (its local tracking and its latch are not counted twice) and
-- its grant resumes.
local function Grant(H,id)
 local g=H.Clone(H.granted) or {};local k='Echo '..(id-200000);g[k]=g[k] or {}
 table.insert(g[k],{spellId=id});H.granted=g;H.Notify()
end
for _,v in ipairs({{'same spell',200001},{'different spell',200030},{'single automatic Take',nil}}) do
 local H=Boot();H.run=NOCHARGES;H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take',v[1]..': one automatic Take')
 H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(.3) -- answered; its grant lags
 if v[2] then
  local attempts=H.attempts -- the player's click goes through the same client service
  assert(H.service.SelectPerk(v[2]),v[1]..': the player Select is accepted');H.attempts=attempts
 end
 local pending=Nexus.GameAdapter.PendingActions()
 assert(#pending==(v[2] and 2 or 1),v[1]..': requests pending at the leave: '..#pending)
 if v[2]==200001 then
  assert(pending[1].spellId==200001 and pending[2].spellId==200001 and pending[1].source~=pending[2].source,
   'same spell: two requests are listed, not one')
 end
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer(OTHER);H.Advance(4)
 Grant(H,200001);H.Advance(1.5)
 if not v[2] then
  assert(H.attempts==2 and H.Allowed(),'single: its grant resumes without a click, attempts='..H.attempts)
 else
  H.Advance(12)
  local ok,why=H.Allowed()
  assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for 2 take requests',1,true),
   v[1]..': one grant does not end the hold: '..tostring(why)..', attempts='..H.attempts)
  -- The player's Select flag stays set (past its watchdog), so the adapter's
  -- own Select is not settled by the visible grant either.
  assert(Nexus.GameAdapter.InFlight() and H.perks.pendingSelectSpellId==v[2],
   v[1]..': reached: granted once; the player flag is still set and the own Select stays held')
  H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(5)
  ok,why=H.Allowed()
  assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for 2 take requests',1,true),
   v[1]..': a second zone keeps it: '..tostring(why))
  local confirmed=Nexus.RecomputeStats().actionLifecycle.confirmed
  SlashCmdList.NEXUS('auto');SlashCmdList.NEXUS('auto')
  local l=Nexus.RecomputeStats().lastActionLifecycle
  -- Here the hold came from the adapter's two requests alone (the older
  -- board-change rule had already dropped the automatic intent before the
  -- leave), so no intent is resolved; nothing may be recorded as confirmed.
  assert(l.state~='confirmed' and Nexus.RecomputeStats().actionLifecycle.confirmed==confirmed,
   v[1]..': the acknowledgement records no confirmation: '..tostring(l.state)..'/'..tostring(l.reason))
  H.Advance(1.5)
  assert(H.attempts==1 and Nexus.GameAdapter.InFlight(),
   v[1]..': the acknowledgement does not retire the own Select while a Select flag is set, attempts='..H.attempts)
  H.perks.pendingSelectSpellId=nil;H.Notify();H.Advance(1.5) -- the player's Select flag clears
  if v[2]==200001 then
   assert(H.attempts==1 and Nexus.GameAdapter.InFlight(),
    v[1]..': the same-spell overlap stays ambiguous; nothing is sent, attempts='..H.attempts)
  else
   assert(H.attempts==2,v[1]..': its exact grant with the flag clear lets automation continue, attempts='..H.attempts)
  end
 end
end

-- 18b. A grant cannot be matched when another request for the same spell is
-- pending. (i) The automatic Take was refused on the same board, then the
-- player selects that spell: the player's grant does not end the hold and
-- confirms nothing. (ii) Level 80, where no StepRun resolves the Take: its
-- grant is visible at the leave while the player's own Select of the same
-- spell is live; the Take is not recorded as confirmed.
do
 local H=Boot();H.run=NOCHARGES;H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 H.perks.pendingSelectSpellId=nil;H.Advance(1) -- refused: the latch clears on the same board
 assert(Nexus.RecomputeStats().lastActionLifecycle.state=='uncertain','(i) precondition: the Take is uncertain on the same board')
 local attempts=H.attempts;assert(H.service.SelectPerk(200001),'(i) the player Select is accepted');H.attempts=attempts
 Leave(H);H.perks.pendingSelectSpellId=nil;Grant(H,200001);H.Advance(2)
 H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 local ok,why=H.Allowed()
 assert(H.attempts==1 and not ok and tostring(why):find('no confirmed result for 2 take requests',1,true),'(i) held: '..tostring(why))
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==0,'(i) the player grant confirms nothing')
end
do
 local H=Boot();H.run=NOCHARGES
 H.playerLevel=80;H.granted=Granted(77,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer({{spellId=200001,quality=1},{spellId=200089,quality=0},{spellId=200090,quality=1}})
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 assert(H.attempts==1 and Nexus.RecomputeStats().lastActionLifecycle.actionType=='take','(ii) one automatic Take')
 H.perks.pendingSelectSpellId=nil;H.Board({});H.Notify();H.Advance(1) -- answered; no board, no StepRun
 Grant(H,200001)
 H.Offer({{spellId=200001,quality=1},{spellId=200085,quality=0},{spellId=200086,quality=1}})
 local attempts=H.attempts;assert(H.service.SelectPerk(200001),'(ii) the player Select is accepted');H.attempts=attempts
 assert(Nexus.RecomputeStats().lastActionLifecycle.state=='submitted' and Nexus.GameAdapter.GrantedCount(200001)==1,
  '(ii) precondition: the grant is visible and the Take is still submitted')
 H.Fire('PLAYER_LEAVING_WORLD')
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(l.state=='uncertain' and l.reason=='world_transition' and Nexus.RecomputeStats().actionLifecycle.confirmed==0,
  '(ii) not matched to the grant: '..tostring(l.state)..'/'..tostring(l.reason))
end

-- 19. A hold that cannot end by a grant keeps its earlier items at a later
-- leave. First leave: only the player's Freeze latch is pending (no grant
-- path). Second leave: only a player Select is pending. Its grant does not
-- end the hold.
do
 local H=Boot();H.run=NOCHARGES;H.Offer();H.Advance(.5)
 H.perks.pendingFreezeIndex=1 -- the player's own Freeze, never answered
 SlashCmdList.NEXUS('auto');H.Advance(1)
 assert(H.attempts==0,'precondition: nothing automatic is sent while the player latch is live')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(12)
 assert(not Nexus.GameAdapter.InFlight(),'reached: the player Freeze latch is dead')
 assert(H.service.SelectPerk(200020),'the player Select is accepted');H.attempts=0
 H.Fire('PLAYER_LEAVING_WORLD');H.perks.pendingSelectSpellId=nil;H.Offer(OTHER);H.Advance(2)
 H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4)
 Grant(H,200020);H.Advance(3)
 local ok,why=H.Allowed()
 assert(H.attempts==0 and not ok and tostring(why):find('no confirmed result for freeze and take',1,true),
  'the earlier Freeze still holds after the Select grant: '..tostring(why)..', attempts='..H.attempts)
end

-- 20. A run boundary ends the hold: the dead run's action is superseded
-- (run_boundary), not confirmed, and the hold reason is gone.
do
 local H=Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1.2)
 Leave(H);H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Offer();H.Advance(14)
 assert(not H.Allowed(),'precondition: held after the zone')
 H.playerLevel=80;H.Advance(1);H.playerLevel=1;H.Advance(2)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 local _,why=H.Allowed()
 assert(l.state=='superseded' and l.reason=='run_boundary','the run boundary supersedes it: '..tostring(l.state)..'/'..tostring(l.reason))
 assert(not tostring(why):find('no confirmed result',1,true),'the hold is gone: '..tostring(why))
 assert(Nexus.RecomputeStats().actionLifecycle.confirmed==0,'nothing is recorded as confirmed')
end
-- 21. A refused Take is never recorded as confirmed by a grant from the
-- player's own Select of the same spell (level 80). The player's Select flag
-- is still set past its watchdog, so the adapter refuses the automatic Take
-- before calling the client (a set Select flag is never Select admission).
do
 local H=Boot();H.run=NOCHARGES
 H.playerLevel=80;H.granted=Granted(77,false);Nexus.GameAdapter.RequestGranted();H.Advance(1)
 H.Offer({{spellId=200001,quality=1},{spellId=200089,quality=0},{spellId=200090,quality=1}});H.Advance(.5)
 assert(H.service.SelectPerk(200001),'the player Select is accepted');H.attempts=0
 SlashCmdList.NEXUS('auto');H.Advance(12)
 local l=Nexus.RecomputeStats().lastActionLifecycle
 assert(H.attempts==0 and l.actionType=='take' and l.state=='rejected','precondition: the automatic Take was refused before any client call: '..tostring(l.state)..', attempts='..H.attempts)
 H.perks.pendingSelectSpellId=nil;H.Board({});H.Notify();Grant(H,200001);H.Advance(3)
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(4.5)
 l=Nexus.RecomputeStats().lastActionLifecycle
 assert(l.state=='rejected' and Nexus.RecomputeStats().actionLifecycle.confirmed==0,'the refused Take stays refused: '..tostring(l.state)..'/'..tostring(l.reason))
end
-- 22. The Auto labels fit the button's text budget: the widest label is
-- measured with the button's own font object against the button's width
-- minus a 6 px inset per side, across the LayoutMetrics font-scale range
-- 0.75-2. When the owned control-label size does not fit, only the button's
-- own font object is made smaller (never below 9); the shared owned fonts and
-- the header slot stay unchanged, and all three button states use the fitted
-- font. The slot is the approved original-design header's (#163/#165: title,
-- Auto, Options and Close on header line 1, Panel.HeaderSlots), which
-- replaced the former fixed 84x22 TOPRIGHT -47/-7 place; the budget must be
-- the width of that slot, never a constant of the old one.
-- The measurement here is SIMULATED: the harness has no font renderer, so the
-- doubles below model 0.55 em per visible character. Native pixel fit is not
-- tested. (Last scenario: its CreateFont double is removed at the end.)
-- v12 (the scenario stood behind scenario 9's stop in Root's focused run and
-- has not executed since the compact header). Two policies are asked now,
-- each where it applies.
-- v17 (typography correction: the words on the panel's controls are one
-- role, the owned 11-unit secondary font, a step under the 12-unit names
-- and values). The Auto control's own font object is a copy of that role,
-- and its labels are measured and fitted in it. So this scenario asks the
-- fit, the width probe, the own font's parent and every base and fitted size
-- of the secondary font. The owned normal font is still set at each text
-- scale: it is what the panel's text scale and geometry follow
-- (LayoutMetrics' runtime font scale, the draft's design pixels below). The
-- secondary font is set beside it at 11 x the same scale, as the owned fonts
-- are sized together (11 and 12 x one reference). Neither font stands in for
-- the other. Both shared objects are asked to stay as set.
-- COMPACT (the approved header, what a boot gives): the control is sized
-- from its labels (the widest label on one line in the owned secondary font,
-- with the draft's 16 pixels of room and never under the fit's two 6-unit
-- insets), held to three tenths of the panel, so the widest label fits its
-- budget at every text scale and NO font is made smaller: the button's own
-- font object keeps the owned secondary size. The control's width is
-- measured on another hidden text of the button (Panel.PrimaryWidth, made in
-- the secondary font), so the same simulated renderer answers for that text
-- too, at the owned secondary font's size; the harness's own 6-units-a-byte
-- answer would not follow the text scale and the two measurements would
-- disagree. EXPECT: at a scale where the label did not fit the fixed slot
-- the check asked for a smaller own font ("only the button font is made
-- smaller"); the compact header never shrinks a label.
-- LEGACY (no compact metrics: LayoutMetrics.Compact withheld for the fit,
-- as when the layout engine cannot give them): the former fixed 84 x 22
-- slot and the former fit, asked exactly as this scenario asked them: the
-- budget is that slot less 12, the widest label fits it, and where the
-- owned secondary size does not fit only the button's own font object is
-- made smaller, never under 9, the shared owned fonts unchanged. The fit is run
-- through the panel's own one-shot font pass (Panel.ApplyOwnedFonts, with
-- its done-flag cleared as ui_review_navigation V3a does); the legacy
-- placement of the slot is LayoutFooter's and is not exercised here.
do
 local H=Boot(function()
  CreateFont=function(name)
   local f={name=name,path='Fonts\\FRIZQT__.TTF',size=12,flags=''}
   function f:SetFont(p,sz,fl) self.path,self.size,self.flags=p,sz,fl;return true end
   function f:GetFont() return self.path,self.size,self.flags end
   function f:SetFontObject(o) self.parent=o end
   _G[name]=f;return f
  end
 end)
 Nexus.Panel.Show();H.Advance(.5)
 local btn=NexusPanel._autoBtn
 local probe=btn._nexusFitProbe
 -- base: the owned normal font, the text-scale driver. sec: the owned
 -- secondary font, the controls' role, which the Auto font copies (v17).
 local base,sec,own=_G.NexusFontNormal,_G.NexusFontSecondary,_G.NexusAutoButtonFont
 assert(probe and base and sec and own and own~=base and own~=sec and sec~=base,
  'the button is measured with its own font object, apart from the owned normal and secondary fonts')
 assert(own.parent==sec,'the own font inherits colour and shadow from the owned secondary font, the controls\' role, not the normal one')
 local function Visible(t) return ((t or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
 probe.SetFontObject=function(self,o) self.fontObject=o end
 probe.GetStringWidth=function(self) local f=self.fontObject;return #Visible(self.text)*(f and f.size or 12)*0.55 end
 -- (v12) The hidden text the compact control's width is measured on: the
 -- same simulated renderer, at the size of the font it is made in, the
 -- owned secondary font (v17; it was the normal font's).
 local wide=btn._nexusWidthProbe and btn._nexusWidthProbe.text
 assert(wide,'the compact control measures its labels on a hidden text of its own')
 wide.GetFont=function() return sec.path,sec.size,sec.flags end
 wide.GetStringWidth=function(self) return #Visible(self.text)*sec.size*0.55 end
 btn.SetNormalFontObject=function(self,o) self.normalFont=o end
 btn.SetHighlightFontObject=function(self,o) self.highlightFont=o end
 btn.SetDisabledFontObject=function(self,o) self.disabledFont=o end
 -- The compact control's labels (the A + B prototype): what a click does.
 local LABELS={}
 for _,key in ipairs({'orb.button.stop','orb.button.start','panel.button.auto_unknown'}) do
  LABELS[#LABELS+1]=(Nexus.Localization.Text(key))
 end
 -- COMPACT.
 for i,scale in ipairs({0.75,1,1.25,1.5,2}) do
  -- The text scale (normal 12 x scale) and, beside it, the controls' role
  -- at the same scale (secondary 11 x scale).
  base:SetFont(base.path,12*scale,'')
  sec:SetFont(sec.path,11*scale,'')
  local renders=Nexus.Panel.RenderStats().calls
  H.Offer(i%2==1 and OTHER or WANT);H.Advance(1) -- a new board: a render runs the footer layout
  assert(Nexus.Panel.RenderStats().calls>renders,'scale '..scale..': reached: the panel rendered again')
  local fit=btn._nexusFit
  local slots=Nexus.Panel.HeaderSlots()
  assert(type(slots)=='table' and tonumber(slots.autoWidth) and tonumber(slots.height),'scale '..scale..': the header names the Auto slot')
  -- The slot itself, stated from the draft and the labels in this model:
  -- the widest label's width in whole units and its room, within three
  -- tenths of the panel; the draft's 22 pixels high; nothing wraps. The
  -- labels are measured in the font they are drawn in, the secondary font;
  -- the design pixels follow the text scale (the normal font).
  local function Design(px) return math.max(1,math.floor(px*284/420*scale+0.5)) end
  local widest=0
  for _,label in ipairs(LABELS) do widest=math.max(widest,#label*sec.size*0.55) end
  local want=math.ceil(widest)+math.max(Design(16),12)
  assert(slots.compact~=nil and want<=math.floor(NexusPanel:GetWidth()*0.3) and slots.autoWidth==want and slots.height==Design(22)
   and not slots.autoWraps and rawget(btn,'_nexusWrapped')==nil,
   'scale '..scale..': the compact Auto control is its widest label and its room, the draft\'s height, whole on one line: '
   ..tostring(slots.autoWidth)..'x'..tostring(slots.height)..', want '..want..'x'..Design(22)..' in a panel of '..tostring(NexusPanel:GetWidth()))
  local budget=math.max(slots.autoWidth,NexusPanel._switchBtn:GetWidth())-12
  assert(fit and fit.budget==budget and fit.baseSize==11*scale,
   'scale '..scale..': measured against the current owned secondary size, budget = the width of the control (its own labels, '..tostring(slots.autoWidth)..', or the row buttons column) - 2x6, got '
   ..tostring(fit and fit.budget)..' at a base size of '..tostring(fit and fit.baseSize))
  assert(fit.fits and fit.width<=fit.budget,'scale '..scale..': the widest label fits: '..fit.width..' of '..fit.budget)
  assert(fit.size==11*scale,'scale '..scale..': the compact header never makes the label smaller: '..tostring(fit.size))
  assert(own.size==fit.size and base.size==12*scale and sec.size==11*scale,'scale '..scale..': the shared normal and secondary fonts are unchanged')
  assert(btn.normalFont==own and btn.highlightFont==own and btn.disabledFont==own,'scale '..scale..': all three states use the fitted font')
  -- The A + B prototype: its place is the header's Auto row, at the panel's
  -- right inset, in the row buttons' column where that is the wider.
  local point,rel,relPoint,x,y=btn:GetPoint(1)
  assert(btn:GetWidth()==math.max(slots.autoWidth,NexusPanel._switchBtn:GetWidth()) and btn:GetHeight()==slots.height and point=='TOPRIGHT'
   and rel==NexusPanel and relPoint=='TOPRIGHT' and x==-slots.compact.inset and y==-NexusPanel._responsiveLayout.headerAutoY,
   'scale '..scale..': Auto keeps its place in the Auto row: '..tostring(btn:GetWidth())..'x'..tostring(btn:GetHeight())
   ..' '..tostring(point)..' '..tostring(x)..'/'..tostring(y))
 end
 -- LEGACY: the former fixed slot and fit, with the compact metrics withheld.
 local metrics=Nexus.LayoutMetrics
 local compact=metrics.Compact
 metrics.Compact=nil
 local okLegacy,whyLegacy=pcall(function()
  local slots=Nexus.Panel.HeaderSlots()
  assert(type(slots)=='table' and slots.compact==nil and slots.autoWidth==84 and slots.height==22,
   'without the compact metrics the header names the former fixed Auto slot, 84 x 22: '
   ..tostring(type(slots)=='table' and slots.autoWidth)..'x'..tostring(type(slots)=='table' and slots.height))
  local budget=slots.autoWidth-12
  local reduced=0
  for _,scale in ipairs({0.75,1,1.25,1.5,2}) do
   base:SetFont(base.path,12*scale,'')
   sec:SetFont(sec.path,11*scale,'')
   btn:SetSize(slots.autoWidth,slots.height)
   NexusPanel._nexusOwnedFonts=false
   Nexus.Panel.ApplyOwnedFonts()
   local fit=btn._nexusFit
   assert(fit and fit.budget==budget and fit.baseSize==11*scale,
    'legacy, scale '..scale..': measured against the current owned secondary size, budget = Auto slot width '..tostring(slots.autoWidth)..' - 2x6, got '
    ..tostring(fit and fit.budget)..' at a base size of '..tostring(fit and fit.baseSize))
   assert(fit.fits and fit.width<=fit.budget,'legacy, scale '..scale..': the widest label fits: '..fit.width..' of '..fit.budget)
   -- The widest label ("Auto OFF", 8 characters) at the owned secondary size
   -- in this model: 48.4 x scale against the budget of 72, so the scales
   -- 1.5 (72.6) and 2 (96.8) are the two that need the smaller own font.
   if 8*11*scale*0.55<=budget then
    assert(fit.size==11*scale,'legacy, scale '..scale..': no reduction when the owned size fits: '..tostring(fit.size))
   else
    reduced=reduced+1
    assert(fit.size<11*scale and fit.size>=9,'legacy, scale '..scale..': only the button font is made smaller: '..tostring(fit.size))
   end
   assert(own.size==fit.size and base.size==12*scale and sec.size==11*scale,'legacy, scale '..scale..': the shared normal and secondary fonts are unchanged')
   assert(btn.normalFont==own and btn.highlightFont==own and btn.disabledFont==own,'legacy, scale '..scale..': all three states use the fitted font')
  end
  assert(reduced==2,'legacy: the two largest text scales are the ones that need the smaller own font: '..reduced)
 end)
 metrics.Compact=compact
 assert(okLegacy,whyLegacy)
 -- Back in the compact header: the next render sizes the control from its
 -- labels again and the own font is the owned secondary size again.
 base:SetFont(base.path,12,'')
 sec:SetFont(sec.path,11,'')
 local renders=Nexus.Panel.RenderStats().calls
 H.Offer(WANT);H.Advance(1)
 local slots=Nexus.Panel.HeaderSlots()
 assert(Nexus.Panel.RenderStats().calls>renders and slots.compact~=nil and btn:GetWidth()==math.max(slots.autoWidth,NexusPanel._switchBtn:GetWidth()) and btn:GetHeight()==slots.height
  and btn._nexusFit and btn._nexusFit.size==11 and own.size==11 and base.size==12 and sec.size==11,
  'after the legacy fit the compact control and the owned size are back: '..tostring(btn:GetWidth())..'x'..tostring(btn:GetHeight())
  ..' own '..tostring(own.size))
 CreateFont=nil
end
print('PASS Auto selection kept across a same-session loading screen with actions held until settled; whatever still waited at the leave (runtime action or adapter latch) holds automation until player input, a run boundary or a Take grant, with the reason shown; unclassified entry and logout revoke; compact Auto labels')
