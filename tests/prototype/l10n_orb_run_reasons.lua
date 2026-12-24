-- The sentences of the Start/Stop Orb automation on the visible Orb UI in a
-- pseudo session: the Orb window's status box, the main panel's Orb strip, the
-- mini panel's reason, the "Start:" line and the notice.
-- tests/prototype/orb_reason_languages.lua drives the same real triggers in
-- English and the six shipped languages and compares pack entries; this file
-- drives them once in the pseudo session, where each seam answer is marked, so
-- that a sentence that reached a visible surface without passing the seam is
-- seen as such (and tools/l10n_consumer_witness.py can observe the rendering).
-- Each sentence is reached by its real trigger on the fake game services of
-- tests/prototype/orbs_support.lua; nothing replaces Nexus code.
--
-- EXPECT: for each case the engine's own reason stays the English sentence, and
--   every surface named for the case, visible, shows the pack's entry for the
--   key (the Start line after the pack's "Start:" label).
-- GUARD: with the key's entry missing from the pack the same trigger shows the
--   exact English on those surfaces, which the pseudo scan reports.
-- Not covered here: the six orb.runtime.auto_* fallbacks without a route and
-- the four adapter fallbacks reached only under a host fault
-- (tests/prototype/l10n_orb_fallback_reach.lua).
-- Synthetic offline evidence only: no fit, wrapping, glyph or native claim.
local P=dofile('tests/prototype/l10n_orb_pseudo_support.lua')
local S=P.S
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end
local HIT,MISS=P.HIT,P.MISS
local function Offer(H,cards) H.O.offer=true;H.Board(cards) end
local function Pass(H,seconds) H.Advance(seconds or .5) end
local function Start(ui) ui.f.start:Click() end
-- The click handler itself (the button may be disabled by the last refresh).
local function Press(ui) local click=ui.f.start:GetScript('OnClick');click(ui.f.start) end
-- An assigned Saved Build whose Wishlist holds only an Echo the catalog does
-- not list: no resolved Wishlist, and no note from the adapter.
local function Unresolved(H)
 local A=H.A
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=499999,quality=2,stacks=1}}}}
 H.perks.serverActiveSlot=1;H.Notify();A.Poll()
 assert(A.SetLoadoutWishlistIdentity(1,'First',{{spellId=499999,quality=2,stacks=1}}))
end

-- key, the English the engine or adapter writes (restated), the surfaces that
-- show it, and the real trigger.
local CASES={}
local function case(key,english,on,fn,opts) CASES[#CASES+1]={key=key,english=english,on=on,fn=fn,opts=opts} end
local ALL={'status box','strip','mini reason'}
local BOX={'status box'}
local BOX_STRIP={'status box','strip'}
case('orb.runtime.auto_orb_spent','One Orb spent; waiting for its offer.',BOX_STRIP,function(H,ui) Start(ui) end)
case('orb.runtime.auto_offer_redrawn','Orb offer redrawn; waiting for the new offer.',BOX_STRIP,function(H,ui) Offer(H,MISS);Start(ui) end)
case('orb.runtime.auto_echo_chosen','Needed Echo chosen; waiting for the result.',BOX_STRIP,function(H,ui) Offer(H,HIT);Start(ui) end)
case('orb.runtime.auto_wait_offer','Waiting for the Orb offer.',ALL,function(H,ui) Start(ui);Pass(H,3) end)
case('orb.runtime.auto_wait_redrawn_offer','Waiting for the redrawn Orb offer.',ALL,function(H,ui) Offer(H,MISS);Start(ui);Pass(H,3) end)
case('orb.runtime.auto_wait_chosen_echo','Waiting for the chosen Echo.',ALL,function(H,ui) Offer(H,HIT);Start(ui);Pass(H,3) end)
case('orb.runtime.auto_no_answer','Nexus did not see an answer to the earlier Orb request. Nothing is repeated; Stop ends automation.',ALL,
 function(H,ui) Start(ui);Pass(H,25) end)
case('orb.runtime.auto_stopped','Stopped. No further Orb action will be sent.',BOX,function(H,ui) Start(ui);Pass(H);ui.f.stop:Click();Pass(H) end)
case('orb.runtime.auto_free_pick_not_listed','The game accepted an Echo picked from a free draw, but its list does not show that copy. The run ended without spending more Orbs on it; Start can search for it again.',BOX,function(H,ui)
 H.Board(HIT);Start(ui);Pass(H)
 H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;ProjectEbonhold.EchoJournal.NotifyNewEcho()
 H.granted=H.Clone(H.granted);H.Notify();H.A.Poll();Pass(H,13) end)
case('orb.runtime.auto_paused_resume_first','Nexus is paused for this session. Resume Nexus first.',{'Start line'},
 function(H,ui) Nexus.SessionPause.Pause();Pass(H) end)
case('orb.runtime.auto_paused_resume_first','Nexus is paused for this session. Resume Nexus first.',{'notice'},
 function(H,ui) Nexus.SessionPause.Pause();Press(ui) end)
case('orb.runtime.auto_paused_no_action','Nexus is paused for this session. No Orb action is sent.',ALL,
 function(H,ui) Start(ui);Pass(H);Nexus.SessionPause.Pause();Pass(H,1) end)
case('orb.runtime.auto_wait_after_loading','Waiting after loading.',ALL,
 function(H,ui) Start(ui);Pass(H);H.Fire('PLAYER_LEAVING_WORLD');H.Fire('PLAYER_ENTERING_WORLD');Pass(H,.5) end)
case('orb.runtime.auto_choice_left_to_you','An Echo choice is open. Nexus leaves it to you and spends no Orb while it is open.',ALL,
 function(H,ui) Start(ui);Pass(H);H.Board(MISS);H.A.Poll();Pass(H,1) end)
case('orb.runtime.auto_wait_pending_action',"Waiting for the game's pending action.",ALL,
 function(H,ui) Start(ui);Pass(H);H.Board(MISS);H.A.Poll();Pass(H,1);H.perks.pendingSelectSpellId=410005;H.Notify();H.A.Poll();Pass(H,1) end)
case('orb.runtime.auto_loadout_changed','The active loadout changed. Orb automation ended.',BOX,function(H,ui)
 local A=H.A
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=410001,quality=1,stacks=1}}},
  [2]={name='Two',verified=true,echoes={{spellId=410003,quality=0,stacks=1}}}}
 H.perks.serverActiveSlot=1;H.Notify();A.Poll()
 assert(A.SetLoadoutWishlistIdentity(1,'First',{{spellId=410002,quality=2,stacks=1}}))
 assert(A.SetLoadoutWishlistIdentity(2,'Second',{{spellId=410002,quality=2,stacks=1}}))
 Offer(H,MISS);Start(ui);Pass(H)
 H.perks.serverActiveSlot=2;Offer(H,HIT);Pass(H) end)
case('orb.runtime.auto_pick_refused_offer','The game did not take the chosen Echo. The offer is left to you.',BOX,
 function(H,ui) Offer(H,HIT);Start(ui);Pass(H);H.perks.pendingSelectSpellId=nil;Pass(H,1) end)
case('orb.runtime.auto_pick_refused_choice','The game did not take the chosen Echo. The Echo choice is left to you.',BOX,
 function(H,ui) H.Board(HIT);H.A.Poll();Pass(H);P.Redraw(ui);Start(ui);Pass(H,1);H.perks.pendingSelectSpellId=nil;Pass(H,1) end)
case('orb.runtime.auto_no_orbs_to_redraw','No Orbs left to redraw. The Orb offer is left to you.',BOX,
 function(H,ui) Offer(H,MISS);H.O.charges=0;Start(ui);Pass(H) end)
case('orb.runtime.auto_no_redraw_on_client','This game client offers no Orb redraw. The Orb offer is left to you.',BOX,
 function(H,ui) ProjectEbonhold.OrbService.RerollOffer=nil;Offer(H,MISS);Start(ui);Pass(H) end)
case('orb.runtime.auto_redraw_not_allowed','The game does not allow an Orb redraw now. The Orb offer is left to you.',BOX,
 function(H,ui) H.O.canRedraw=false;Offer(H,MISS);Start(ui);Pass(H) end)
case('orb.adapter.choice_memory_card','The Orb offer shows a memory card. Nexus leaves that choice to you; no choice was sent.',ALL,
 function(H,ui) local memory=H.Clone(HIT);memory[1].isGuaranteed=true;Offer(H,memory);Start(ui);Pass(H) end,{updated=true})
case('orb.adapter.client_spec_draw',"The game's Echo choice data reports a specialization draw, which is not an Orb choice. No Orb or choice was sent. Use the game's own Orb and choice windows.",ALL,
 function(H,ui) H.perks.currentSpecDraw={};Offer(H,HIT);Start(ui);Pass(H) end,{updated=true})
case('orb.adapter.redraw_call_failed','The redraw call failed; its outcome is unknown. No repeat will be sent.',BOX_STRIP,
 function(H,ui) H.O.redrawThrows=true;Offer(H,MISS);Start(ui) end)
case('orb.runtime.auto_assign_wishlist_first','Assign a resolved Wishlist to the active loadout first.',{'Start line'},
 function(H,ui) Unresolved(H);Pass(H) end)
case('orb.runtime.auto_assign_wishlist_first','Assign a resolved Wishlist to the active loadout first.',{'notice'},
 function(H,ui) Unresolved(H);Pass(H);Press(ui) end)

local OPEN,CLOSE=S.OPEN,S.CLOSE
local START_KEY,START_ENGLISH='orb.label.start_reason','Start:'
-- The engine's own reason for the case: the run's, or Start's refusal.
local function Reason(c)
 if c.on[1]=='Start line' then return (select(2,Nexus.OrbAuto.CanStart())) end
 if c.on[1]=='notice' then return nil end
 return Nexus.OrbAuto.Status().reason
end
local function Run(c,entries)
 local H,ui=P.World(entries,c.opts)
 c.fn(H,ui)
 P.Redraw(ui)
 if c.on[1]=='notice' then Press(ui);P.Redraw(ui) end
 return ui
end

local keys={}
for index,c in ipairs(CASES) do
 keys[c.key]=true
 local tag=c.key..' #'..index..': '
 -- EXPECT: the pack's entry, visible, on every surface of the case.
 local ok,err=pcall(function()
  local ui=Run(c,nil)
  local reason=Reason(c)
  if c.on[1]~='notice' then check(reason==c.english,tag..'the engine keeps its English sentence',reason) end
  local shown=P.Surfaces(ui)
  for _,name in ipairs(c.on) do
   local want=OPEN..c.english..CLOSE
   if name=='Start line' then want=OPEN..START_ENGLISH..CLOSE..' '..want end
   check(shown[name]==want,tag..'the pack entry is visible on the '..name,shown[name])
   check(shown[name]~=nil and S.LooksUntranslated(shown[name])==nil,tag..'every word on the '..name..' passed the seam',shown[name])
  end
 end)
 check(ok,tag..'the scenario runs',err)
 -- GUARD: without the pack entry the same trigger shows the English, unmarked.
 ok,err=pcall(function()
  local entries=S.PseudoEntries();entries[c.key]=nil
  local ui=Run(c,entries)
  local shown=P.Surfaces(ui)
  for _,name in ipairs(c.on) do
   local want=c.english
   if name=='Start line' then want=OPEN..START_ENGLISH..CLOSE..' '..want end
   check(shown[name]==want and S.LooksUntranslated(shown[name])~=nil,
    tag..'a missing entry shows the unmarked English on the '..name,shown[name])
  end
 end)
 check(ok,tag..'the missing-entry scenario runs',err)
end
local count=0
for _ in pairs(keys) do count=count+1 end

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_orb_run_reasons: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print(('PASS l10n_orb_run_reasons keys=%d cases=%d checks=%d (synthetic offline; native NOT_RUN)'):format(count,#CASES,checks))
