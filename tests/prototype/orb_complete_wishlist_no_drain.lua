-- A complete Wishlist never pays for an Orb redraw (audit of test.9906).
-- With every rolled target owned, Start with an Orb offer open used to begin
-- a run that redrew the offer until the Orbs were gone: no card could be a
-- needed Echo, and only an empty balance ended it. The same held for a run
-- whose Wishlist became complete while an Orb offer was open, and for the one
-- retry of an overdue redraw.
-- Synthetic game services only. The wallet here is a fake: its redraw takes
-- one Orb per call, as the game's redraw does, so a drain shows as a balance.
-- With `dropped`, the redraw is the one the server drops: the call is made and
-- the count stays as it was (the only case in which the approved retry is
-- sent, orb_auto_start_stop case 32).
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local OFFER_HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
local OFFER_MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}
local OFFER_MISS2={{spellId=410006,quality=3},{spellId=410004,quality=3},{spellId=410005,quality=0}}
local COMPLETE_START='All rolled targets are already complete. No Orbs are needed.'
local COMPLETE_RUN='All selected targets are complete.'
local function World(dropped)
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil
 local H=dofile('tests/prototype/orbs_support.lua')
 local O=H.O
 local orb=ProjectEbonhold.OrbService
 O.redraws=0
 orb.CanRerollOffer=function() return O.charges>0 end
 orb.RerollOffer=function()
  O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'}
  if not dropped then O.charges=O.charges-1 end
  return true
 end
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 return H,Nexus.OrbAuto,H.A,O
end
local function Offer(H,O,cards) O.offer=true;H.Board(cards) end
local function Pass(H,seconds) H.Advance(seconds or .5) end
-- The one rolled target becomes owned (the Wishlist is complete).
local function Own(H)
 local out=H.Clone(H.granted);out['Desired A']=out['Desired A'] or {};table.insert(out['Desired A'],{spellId=410002,quality=2})
 H.granted=out;H.Notify();H.A.Poll()
end
-- The game takes the chosen Echo: the offer ends and ownership shows it.
local function Taken(H,O)
 H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;O.offer=false
 Own(H)
end
-- The game answers each redraw with a new offer, again without a needed Echo.
local function RunOut(H,M,O)
 local flip=false
 for _=1,60 do
  Pass(H)
  if not M.Active() then break end
  if M.Status().inflight=='redraw' then flip=not flip;Offer(H,O,flip and OFFER_MISS2 or OFFER_MISS);Pass(H) end
 end
end

-- 1. Start with an Orb offer open and a complete Wishlist: refused with the
-- existing sentence, before and at the click; no Orb leaves the wallet.
do
 local H,M,A,O=World()
 Own(H)
 local wallet=O.charges
 Offer(H,O,OFFER_MISS)
 local can,why=M.CanStart()
 check(can==false and why==COMPLETE_START,'1: the Start button is refused with the complete-Wishlist sentence: '..tostring(why))
 local started,said=M.Start()
 check(not started and said==COMPLETE_START,'1: Start is refused with the same sentence: '..tostring(said))
 RunOut(H,M,O)
 check(not M.Active(),'1: no run is active')
 check(O.redraws==0 and O.charges==wallet,'1: no redraw is sent and the wallet is unchanged: redraws='..O.redraws..' Orbs '..wallet..' -> '..O.charges)
 check(H.Count('orb-spend')==0 and H.Count('take')==0,'1: no Orb is spent and no Echo is chosen')
 check(O.offer==true and H.perks.currentChoice~=nil,'1: the Orb offer is left open for the player')
end

-- 2. Control, an intentional Start: a rolled target is still needed and an
-- Orb offer without it is open. Start runs, pays one redraw for each offer
-- without the target, and chooses the target when it is offered.
do
 local H,M,A,O=World()
 local wallet=O.charges
 Offer(H,O,OFFER_MISS)
 local can,why=M.CanStart()
 check(can==true,'2: with a target still needed, Start is offered: '..tostring(why))
 check(M.Start(),'2: Start');Pass(H)
 check(O.redraws==1 and O.charges==wallet-1 and M.Status().inflight=='redraw','2: the offer without the target is redrawn once, for one Orb')
 Offer(H,O,OFFER_MISS2);Pass(H)
 check(O.redraws==2 and O.charges==wallet-2,'2: the next offer without the target is redrawn as before')
 Offer(H,O,OFFER_HIT);Pass(H)
 check(H.Count('take')==1 and H.actions[#H.actions][2]==410002 and O.redraws==2,'2: the offered target is chosen; no further redraw')
 Taken(H,O);Pass(H)
 check(M.Status().state=='DONE' and M.Status().reason==COMPLETE_RUN and not M.Active(),'2: the run ends normally when the Wishlist is complete: '..tostring(M.Status().reason))
 check(O.redraws==2 and O.charges==wallet-2 and H.Count('orb-spend')==0,'2: exactly the two redraws were paid')
end

-- 3. Control: an Orb offer that holds a needed Echo is still work without
-- any Orbs (the offer rule of Start is kept for an incomplete Wishlist).
do
 local H,M,A,O=World()
 O.charges=0
 Offer(H,O,OFFER_HIT)
 check(M.Start(),'3: Start with no Orbs and a needed Echo on the open Orb offer');Pass(H)
 check(H.Count('take')==1 and O.redraws==0 and H.Count('orb-spend')==0,'3: the needed Echo is chosen and nothing is paid')
end

-- 4. The Wishlist becomes complete while the run's Orb offer is open (the
-- target arrived another way). The run ends normally and pays no redraw for
-- the open offer, which is left to the player.
do
 local H,M,A,O=World()
 local wallet=O.charges
 Offer(H,O,OFFER_MISS)
 check(M.Start(),'4: Start');Pass(H)
 check(O.redraws==1 and M.Status().inflight=='redraw','4: setup: one redraw awaits its new offer')
 Own(H)
 Offer(H,O,OFFER_MISS2)
 RunOut(H,M,O)
 check(not M.Active() and M.Status().state=='DONE' and M.Status().reason==COMPLETE_RUN,'4: the run ends as complete: '..tostring(M.Status().state)..' '..tostring(M.Status().reason))
 check(O.redraws==1 and O.charges==wallet-1,'4: only the redraw sent while a target was needed was paid: redraws='..O.redraws..' Orbs '..wallet..' -> '..O.charges)
 check(O.offer==true and H.perks.currentChoice~=nil and H.Count('take')==0,'4: the open Orb offer is left to the player')
end

-- 5. An overdue redraw is not sent again once the Wishlist is complete. The
-- redraw the run already sent stays the pending request (a later Start
-- rejoins it); the run ends normally.
do
 local H,M,A,O=World(true)
 Offer(H,O,OFFER_MISS)
 check(M.Start(),'5: Start');Pass(H)
 check(O.redraws==1 and M.Status().inflight=='redraw','5: setup: one redraw sent, no new offer yet')
 Own(H)
 Pass(H,25)
 check(O.redraws==1,'5: the overdue redraw is not sent again for a complete Wishlist: redraws='..O.redraws)
 check(not M.Active() and M.Status().state=='DONE' and M.Status().reason==COMPLETE_RUN,'5: the run ends as complete: '..tostring(M.Status().state)..' '..tostring(M.Status().reason))
 Pass(H,30)
 check(O.redraws==1 and H.Count('orb-spend')==0 and H.Count('take')==0,'5: nothing is sent after the run ended')
end

-- 6. Control: with the target still needed, the overdue redraw keeps its one
-- approved retry.
do
 local H,M,A,O=World(true)
 Offer(H,O,OFFER_MISS)
 check(M.Start(),'6: Start');Pass(H)
 check(O.redraws==1,'6: setup: one redraw sent')
 Pass(H,25)
 check(O.redraws==2 and M.Active(),'6: the overdue redraw is sent once more while a target is needed')
 Pass(H,30)
 check(O.redraws==2,'6: and only once')
end

-- 7. An overdue redraw is not sent again when the Wishlist can no longer be
-- read: the run ends with the reason, as it does on its ordinary pass.
do
 local H,M,A,O=World(true)
 Offer(H,O,OFFER_MISS)
 check(M.Start(),'7: Start');Pass(H)
 check(O.redraws==1 and M.Status().inflight=='redraw','7: setup: one redraw sent, no new offer yet')
 A.AssignedWishlist=function() return {state='missing',note='Synthetic: the Wishlist is not assigned.'} end
 Pass(H,25)
 check(O.redraws==1,'7: no redraw is paid without a readable Wishlist: redraws='..O.redraws)
 check(not M.Active() and M.Status().state=='STOPPED' and M.Status().reason=='Synthetic: the Wishlist is not assigned.',
  '7: the run ends with the Wishlist reason: '..tostring(M.Status().state)..' '..tostring(M.Status().reason))
end
print('PASS orb complete wishlist no drain: '..checks..' checks')
