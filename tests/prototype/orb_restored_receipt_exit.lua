-- A receipt restored from an earlier build holds loadout, lock and upload
-- changes until its action settles or a Start keeps it as history. When its
-- spend was observed with its offer, no choice was sent or observed for it,
-- that offer is gone, and a Start has nothing it could do (no Orbs, a
-- complete Wishlist), neither exit existed, in that session or any later
-- one. Such a change is then not held, and the receipt is kept as history at
-- the moment the change is sent. A receipt whose offer was never seen, or
-- whose choice was sent, is still owed something and holds as before.
-- Synthetic services only; nothing here uses a real character or client.
local S=dofile('tests/prototype/orb_loadout_hold_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local function Flat(v,seen)
 if type(v)~='table' then return tostring(v) end
 seen=seen or {};assert(not seen[v],'cycle');seen[v]=true
 local keys={};for k in pairs(v) do keys[#keys+1]=tostring(k) end;table.sort(keys)
 local out={}
 for _,k in ipairs(keys) do local raw=v[k];if raw==nil then raw=v[tonumber(k)] end;out[#out+1]=k..'='..Flat(raw,seen) end
 seen[v]=nil
 return '{'..table.concat(out,',')..'}'
end
local function SavedRow()return NexusDB.chars[Nexus.Store.CurrentOwnerKey()].orbRefinement.pending end
local function Restored(R)local v=R.ReasonView();return type(v)=='table' and v.pending and v.restored end
local function Kind(R)return R.RecoveryView().recovery end
-- Refused at the Orb gate: the adapter's refusal is the Orb runtime's own block sentence.
local function OrbRefused(ok,why)return ok==false and type(why)=='string' and why:find('This change is blocked',1,true)==1 end

-- A restored receipt: its spend observed with its offer, no recorded choice,
-- and no Orb offer open after the reload.
local function Setup()
 local H,R,A,O=S.Fresh();H.OrbPlan()
 assert(R.Start(3));assert(R.Stop());H.Offer()
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 assert(Restored(R),'setup: restored receipt')
 return H,R,A,O
end
-- The same receipt with every Orb gone since: its balance no longer matches the record.
local function NoExit()
 local H,R,A,O=Setup()
 O.charges=0;S.Pass(H,R,A)
 assert(Kind(R)=='UNOBSERVABLE','setup: the receipt cannot be linked to a result')
 return H,R,A,O
end

-- 1. Control: a Start can start, so the documented block and its exit are unchanged.
do
 local H,R,A,O=Setup()
 check(Nexus.OrbAuto.CanStart()==true,'control: a Start can start')
 check(R.BlocksOrdinary()==true and R.BlocksOrdinaryChange()==true,'control: the receipt holds ordinary changes')
 check(OrbRefused(A.LockPerk(410002)),'control: lock is refused by the receipt')
 check(OrbRefused(A.UnlockPerk(410002)),'control: unlock is refused by the receipt')
 check(OrbRefused(A.Activate(1)),'control: loadout activation is refused by the receipt')
 check(OrbRefused(A.Save(1,'Held')),'control: loadout save is refused by the receipt')
 check(OrbRefused(A.UploadWishlist(0,'Held',{{spellId=410002,quality=2,stacks=1}})),'control: upload is refused by the receipt')
 check(R.BlocksOrdinary()==true,'control: a refused change leaves the receipt holding')
end

-- 2. No Orbs: a Start has nothing to do and nothing can settle the receipt.
-- The change is sent, the receipt is kept unchanged, and nothing is sent to
-- the Orb service.
do
 local H,R,A,O=NoExit()
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.','no Orbs: Start is refused for lack of Orbs')
 local before,row=Flat(S.Receipt()),Flat(SavedRow())
 local spends,requests,writes=H.Count('orb-spend'),O.requests,S.CountOrbWrites()
 -- Reading the gate and opening the Orb window acknowledge nothing.
 check(R.BlocksOrdinaryChange()==false and R.BlocksOrdinaryChange()==false,'no Orbs: the gate does not hold a change')
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 check(R.BlocksOrdinary()==true,'no Orbs: reading the gate and opening the Orb window change nothing')
 local locks=H.Count('lock')
 check(A.LockPerk(410002)==true and H.Count('lock')==locks+1,'no Orbs: lock is sent')
 check(R.BlocksOrdinary()==false,'no Orbs: the receipt is history after the change')
 H.Advance(4)
 check(A.UnlockPerk(410002)==true,'no Orbs: unlock is sent')
 check(Flat(S.Receipt())==before,'no Orbs: the stored receipt is unchanged')
 check(Flat(SavedRow())==row,'no Orbs: the saved receipt is unchanged')
 check(writes()==0,'no Orbs: no Orb data is written')
 check(H.Count('orb-spend')==spends,'no Orbs: no Orb spend is sent')
 check(O.requests==requests,'no Orbs: no Orb balance request is sent')
 check(R.Status().pending~=nil and R.Status().pending~=false,'no Orbs: the receipt is still shown as history')
 -- Orbs return: the receipt does not hold a new Start.
 O.charges=5;S.Pass(H,R,A)
 check(Nexus.OrbAuto.CanStart()==true,'no Orbs: a later Start is not held by the receipt')
 -- The next session: the receipt is still saved, and the same change is free again.
 O.charges=0
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 check(Restored(R),'reload: the receipt is restored again')
 check(Flat(SavedRow())==row,'reload: the saved receipt is the same record')
 check(R.BlocksOrdinary()==true,'reload: it reads as holding until a change')
 check(A.LockPerk(410002)==true,'reload: lock is sent')
 check(R.BlocksOrdinary()==false,'reload: the receipt is history after the change')
end

-- 3. Each change is sent from the held state, and keeps the receipt as history itself.
for _,c in ipairs({
 {'lock',function(A)return A.LockPerk(410002)end},
 {'unlock',function(A)return A.UnlockPerk(410002)end},
 {'activate',function(A)return A.Activate(1)end},
 {'save',function(A)return A.Save(1,'Free')end},
 {'upload',function(A)return A.UploadWishlist(0,'Free',{{spellId=410002,quality=2,stacks=1}})end},
}) do
 local H,R,A,O=NoExit()
 H.playerLevel=80;H.Advance(4)
 local sent,spends=H.Count(c[1]),H.Count('orb-spend')
 check(R.BlocksOrdinary()==true,c[1]..': the receipt reads as holding before the change')
 check(c[2](A)==true and H.Count(c[1])==sent+1,c[1]..': the change is sent once')
 check(R.BlocksOrdinary()==false,c[1]..': the receipt is history after the change')
 check(H.Count('orb-spend')==spends,c[1]..': no Orb spend is sent')
end

-- 4. A change refused for another reason sends nothing and leaves the receipt as it was.
do
 local H,R,A,O=NoExit()
 local ok,why=A.Activate(1)
 check(ok==false and why=='not level 1/80','other refusal: activation is refused for the level')
 ok,why=A.Save(1,'Level')
 check(ok==false and why=='not level 80','other refusal: save is refused for the level')
 ok,why=A.LockPerk('x')
 check(ok==false and why=='invalid spellId','other refusal: lock is refused for its Echo')
 ok,why=A.UploadWishlist(1,'Stale',{{spellId=410002,quality=2,stacks=1}})
 check(ok==false and why=='stale_slot','other refusal: upload is refused for its slot')
 A.DIAGNOSTIC_PASSIVE=true
 check(A.LockPerk(410002)==false,'other refusal: lock is refused in the passive diagnostic')
 A.DIAGNOSTIC_PASSIVE=nil
 check(R.BlocksOrdinary()==true,'other refusal: the receipt is not history')
 check(H.Count('lock')==0 and H.Count('activate')==0 and H.Count('save')==0 and H.Count('upload')==0,'other refusal: nothing is sent')
end

-- 5. No Orbs, and the game shows an Orb offer: something may be owed to the
-- receipt, so it holds as before and stays under passive observation.
do
 local H,R,A,O=Setup()
 O.charges=0;O.offer=true;S.Pass(H,R,A)
 check(OrbRefused(A.LockPerk(410002)),'open Orb offer: lock is refused by the receipt')
 check(OrbRefused(A.Activate(1)),'open Orb offer: loadout activation is refused by the receipt')
 O.offer=false;S.Pass(H,R,A)
 check(R.BlocksOrdinary()==true,'open Orb offer: the refused changes did not make it history')
end

-- 6. No Orbs known, because the Orb state is unknown: held as before.
do
 local H,R,A,O=Setup()
 O.charges=0;O.known=false;S.Pass(H,R,A)
 check(OrbRefused(A.LockPerk(410002)),'unknown Orb state: lock is refused by the receipt')
 O.known=true;S.Pass(H,R,A)
 O.charges=3;S.Pass(H,R,A)
 check(R.BlocksOrdinary()==true,'unknown Orb state: the refused change did not make it history')
end

-- 7. A complete Wishlist: Start is refused because no Orbs are needed.
do
 local H,R,A,O=Setup()
 H.granted['Desired A']={{spellId=410002,quality=2}};S.Pass(H,R,A)
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='All rolled targets are already complete. No Orbs are needed.','complete Wishlist: Start is refused as complete')
 check(Kind(R)=='UNOBSERVABLE','complete Wishlist: the receipt cannot be linked to a result')
 local before=Flat(S.Receipt())
 check(A.LockPerk(410002)==true,'complete Wishlist: lock is sent')
 check(Flat(S.Receipt())==before,'complete Wishlist: the stored receipt is unchanged')
 check(R.BlocksOrdinary()==false,'complete Wishlist: the receipt is history after the change')
end

-- 8. The receipt's own spend took the last Orb and its offer has not arrived:
-- the offer is still owed, so the receipt holds, and the late offer is recorded.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));assert(R.Stop())
 O.charges=0;O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 assert(Restored(R),'setup: restored receipt')
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.','owed offer: Start is refused for lack of Orbs')
 check(Kind(R)=='WAIT_OFFER','owed offer: the receipt waits for its offer')
 check(R.BlocksOrdinaryChange()==true and OrbRefused(A.LockPerk(410002)),'owed offer: lock is refused by the receipt')
 check(H.Count('lock')==0 and R.BlocksOrdinary()==true,'owed offer: nothing is sent and the receipt is not history')
 O.offer=true;H.Board({{spellId=410002,quality=2},{spellId=410003,quality=0},{spellId=410004,quality=3}})
 S.Pass(H,R,A);S.Pass(H,R,A)
 local p=S.Receipt()
 check(Kind(R)=='OFFER_OPEN' and p.spendConfirmed==true and p.offerKey~=nil,'owed offer: the late offer is recorded on the receipt')
 check(OrbRefused(A.LockPerk(410003)),'owed offer: lock is refused while the offer is open')
end

-- 9. The receipt's choice was sent and its result is outstanding with no Orbs
-- left: the receipt holds, and the result settles it.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));H.Offer();H.Advance(.5)
 assert(S.Receipt().choiceMayHaveBeenSent==true,'setup: the choice was sent')
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A)
 assert(Restored(R),'setup: restored receipt')
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.','owed result: Start is refused for lack of Orbs')
 check(Kind(R)=='WAIT_RESULT','owed result: the receipt waits for its result')
 check(R.BlocksOrdinaryChange()==true and OrbRefused(A.LockPerk(410003)),'owed result: lock is refused by the receipt')
 check(H.Count('lock')==0 and R.BlocksOrdinary()==true,'owed result: nothing is sent and the receipt is not history')
 -- The result arrives: the source copy is gone and the chosen Echo is owned.
 local out,removed=H.Clone(H.granted),false
 for _,entries in pairs(out) do for i=#entries,1,-1 do
  if not removed and entries[i].spellId==O.source then table.remove(entries,i);removed=true end
 end end
 out['Desired A']=out['Desired A'] or {};table.insert(out['Desired A'],{spellId=410002,quality=2})
 H.granted=out;S.Pass(H,R,A);S.Rechecks(H,R,3)
 check(S.Receipt()==nil and R.BlocksOrdinary()==false,'owed result: the result settles the receipt')
end

-- 10. An owed offer is owed whatever the last recovery kind says. The player
-- locks an Echo in the game's own window, so the locked Echoes differ from
-- the record; undoing that lock through Nexus must not end the hold, or the
-- late offer would go unrecorded.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));assert(R.Stop())
 O.charges=0;O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 H.locked={['Disposable B']={{spellId=410003,quality=0}}};S.Pass(H,R,A)
 check(Kind(R)=='PERMANENT_CHANGED','owed offer, lock changed: the locked Echoes differ from the record')
 H.Advance(4)
 check(OrbRefused(A.UnlockPerk(410003)) and H.Count('unlock')==0,'owed offer, lock changed: unlock is refused by the receipt')
 H.locked={};S.Pass(H,R,A)
 O.offer=true;H.Board({{spellId=410002,quality=2},{spellId=410003,quality=0},{spellId=410004,quality=3}})
 S.Pass(H,R,A);S.Pass(H,R,A)
 local p=S.Receipt()
 check(Kind(R)=='OFFER_OPEN' and p.spendConfirmed==true and p.offerKey~=nil,'owed offer, lock changed: the late offer is recorded on the receipt')
end

-- 11. The same owed offer after an unrelated Echo gain (its balance and
-- ownership no longer match the record): still held.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));assert(R.Stop())
 O.charges=0;O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 H.granted['Desired B']={{spellId=410004,quality=3}};S.Pass(H,R,A)
 check(Kind(R)=='UNOBSERVABLE' and S.Receipt().spendConfirmed~=true,'owed offer, Echo gained: no offer was ever recorded')
 check(R.BlocksOrdinaryChange()==true and OrbRefused(A.LockPerk(410002)),'owed offer, Echo gained: lock is refused by the receipt')
 check(H.Count('lock')==0 and R.BlocksOrdinary()==true,'owed offer, Echo gained: nothing is sent and the receipt is not history')
end

-- 12. The reported latched loadout hold (every cause): spend observed with
-- its offer, no choice, the hold latched in the saved receipt. With no Orbs
-- it had no exit either. Three causes leave the client without slot data:
-- there Start is refused while the assignment is restored, which is not its
-- normal end, so the receipt holds as before.
local WAITING={C2=true,C6=true,C8=true}
for _,cause in ipairs(S.CAUSES) do
 local H,R,A,O=S.Build(cause)
 O.offer=false;H.perks.currentChoice=nil;O.charges=0;S.Pass(H,R,A);S.Rechecks(H,R,2)
 H.Advance(4)
 local name=cause.name:sub(1,2)
 local before,spends=Flat(S.Receipt()),H.Count('orb-spend')
 check(S.Receipt().loadoutChanged==true and R.BlocksOrdinary()==true,name..': the latched receipt reads as holding')
 local can,why=Nexus.OrbAuto.CanStart()
 if WAITING[name] then
  check(can==false and why=='Restoring assigned Wishlist...',name..': Start waits for the assignment')
  check(OrbRefused(A.LockPerk(410002)) and H.Count('lock')==0,name..': lock is refused by the receipt')
  check(R.BlocksOrdinary()==true,name..': the receipt is not history')
 else
  check(can==false and why=='No confirmed Orbs are available.',name..': Start is refused for lack of Orbs')
  check(A.LockPerk(410002)==true and H.Count('lock')==1,name..': lock is sent')
  check(R.BlocksOrdinary()==false and Flat(S.Receipt())==before and H.Count('orb-spend')==spends,
   name..': the receipt is history, unchanged, and no Orb spend is sent')
 end
end

-- 13. The receipt's spend took the last Orb, its offer was seen and is gone,
-- and no choice was made: the class Continue was made for. Not held.
do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));assert(R.Stop());H.Offer()
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H);S.Pass(H,R,A);S.Rechecks(H,R,2)
 local p=S.Receipt()
 check(p.spendConfirmed==true and p.offerKey~=nil and p.selectedKey==nil,'last Orb, offer seen: spend observed with its offer, no choice')
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.','last Orb, offer seen: Start is refused for lack of Orbs')
 local before=Flat(p)
 check(A.LockPerk(410002)==true and H.Count('lock')==1,'last Orb, offer seen: lock is sent')
 check(R.BlocksOrdinary()==false and Flat(S.Receipt())==before,'last Orb, offer seen: the receipt is history and unchanged')
 -- The game shows an Orb offer after all: changes are held again while it is open.
 O.offer=true;S.Pass(H,R,A)
 H.Advance(4)
 check(OrbRefused(A.LockPerk(410003)),'last Orb, offer seen: a later Orb offer holds changes again')
end

-- 14. The gate is asked again at the send. If the state changed since entry
-- (here: a Start can start after all), the change is refused there, nothing
-- is sent and the receipt is not history.
do
 local H,R,A,O=NoExit()
 local real,calls=Nexus.OrbAuto.CanStart,0
 Nexus.OrbAuto.CanStart=function()
  calls=calls+1
  if calls==1 then return real() end
  return true
 end
 check(OrbRefused(A.LockPerk(410002)) and calls==2,'changed before the send: lock is refused by the receipt')
 check(H.Count('lock')==0,'changed before the send: nothing is sent')
 Nexus.OrbAuto.CanStart=real
 check(R.BlocksOrdinary()==true,'changed before the send: the receipt is not history')
 -- A failure while asking sends nothing either.
 Nexus.OrbAuto.CanStart=function() error('synthetic read failure') end
 local ok=pcall(A.LockPerk,410002)
 check(ok==false and H.Count('lock')==0,'failed admission: nothing is sent')
 Nexus.OrbAuto.CanStart=real
 check(R.BlocksOrdinary()==true,'failed admission: the receipt is not history')
end

-- 15. The game itself declines the request: the change was admitted, so the
-- receipt is history for this session (CONTRACTS, "Old receipts"); it is
-- still saved unchanged and restored again by the next reload.
do
 local H,R,A,O=NoExit()
 local row=Flat(SavedRow())
 H.service.LockPerk=function() return false end
 local ok,why=A.LockPerk(410002)
 check(ok==false and why=='refused','declined by the game: the lock reports refused')
 check(R.BlocksOrdinary()==false and Flat(SavedRow())==row,'declined by the game: history for this session, saved unchanged')
end

-- 16. A Start/Stop run that is ON owns the action: its own hold is unchanged.
do
 local H,R,A,O=Setup()
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 assert(Nexus.OrbAuto.Start());H.Advance(.3)
 check(Nexus.OrbAuto.Active()==true,'running: the run is ON')
 local ok,why=A.LockPerk(410002)
 check(ok==false,'running: lock is refused while the run is ON')
 check(why=='This change is paused: Orb refinement owns the current action.','running: the refusal is the sentence of the run itself: '..tostring(why))
 check(R.BlocksOrdinaryChange()==true and H.Count('lock')==0,'running: the gate holds and nothing is sent')
 Nexus.OrbAuto.Stop()
end

-- 17. A receipt this build cannot bind to this character, or cannot read (a
-- newer receipt format), is not judged by its fields: it holds as before,
-- with no Orbs too.
for label,edit in pairs({
 ['another character']=function(row,state) row.guid='0xOTHER';state.guid='0xOTHER' end,
 ['unread format']=function(row,state) row.attributionFormat=2;state.attributionFormat=2 end}) do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 assert(R.Start(3));assert(R.Stop());H.Offer()
 O.offer=false;H.perks.currentChoice=nil;O.charges=0
 R=S.Reload(H,edit);S.Pass(H,R,A);S.Rechecks(H,R,2);H.Advance(4)
 assert(Restored(R),'setup: restored receipt ('..label..')')
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.',label..': Start is refused for lack of Orbs')
 check(R.BlocksOrdinaryChange()==true,label..': the gate holds')
 check(OrbRefused(A.LockPerk(410002)) and H.Count('lock')==0,label..': lock is refused and nothing is sent')
 check(R.BlocksOrdinary()==true,label..': the receipt is not history')
end

-- 18. The read fails exactly at the send, after the entry ask passed: nothing
-- is sent and the receipt is not history.
do
 local H,R,A,O=NoExit();H.Advance(4)
 local real,calls=Nexus.OrbAuto.CanStart,0
 Nexus.OrbAuto.CanStart=function()
  calls=calls+1
  if calls==1 then return real() end
  error('synthetic failure at the send')
 end
 local ok=pcall(A.LockPerk,410002)
 Nexus.OrbAuto.CanStart=real
 check(ok==false and calls==2 and H.Count('lock')==0,'failure at the send: nothing is sent')
 check(R.BlocksOrdinary()==true,'failure at the send: the receipt is not history')
end

-- 19. The game has no such request to make: nothing can be sent, so the
-- receipt is not kept as history for it.
for name,case in pairs({
 lock={field='LockPerk',call=function(A)return A.LockPerk(410002)end},
 unlock={field='UnlockPerk',call=function(A)return A.UnlockPerk(410002)end},
 activate={field='ActivateServerBuildSlot',level=80,call=function(A)return A.Activate(1)end}}) do
 local H,R,A,O=NoExit();H.Advance(4)
 if case.level then H.playerLevel=case.level end
 H.service[case.field]=nil
 local ok,why=case.call(A)
 check(ok==false and why=='refused',name..' absent in the game: reported refused: '..tostring(why))
 check(R.BlocksOrdinary()==true,name..' absent in the game: the receipt is not history')
end

-- 20. Start refused for a reason that is not its normal end (the game's
-- automatic Echo acceptance is on): the receipt holds, with no Orbs too.
do
 local H,R,A,O=NoExit();H.Advance(4)
 local real=Nexus.OrbAuto.CanStart
 Nexus.OrbAuto.CanStart=function() return false,"Turn off the game's automatic Echo acceptance before starting Orb mode." end
 check(R.BlocksOrdinaryChange()==true and OrbRefused(A.LockPerk(410002)) and H.Count('lock')==0,
  'another Start refusal: the receipt holds and nothing is sent')
 -- An answer that is not a plain refusal does not release either.
 Nexus.OrbAuto.CanStart=function() return nil,'unexpected',true end
 check(R.BlocksOrdinaryChange()==true,'an answer that is not a refusal: the receipt holds')
 Nexus.OrbAuto.CanStart=real
 check(R.BlocksOrdinary()==true,'another Start refusal: the receipt is not history')
end

-- 21. The ask at the send reads the game. A session pause raised inside that
-- read still stops the send.
for _,c in ipairs({
 {'lock',function(A)return A.LockPerk(410002)end},
 {'unlock',function(A)return A.UnlockPerk(410002)end},
 {'activate',function(A)return A.Activate(1)end},
 {'save',function(A)return A.Save(1,'Free')end},
 {'upload',function(A)return A.UploadWishlist(0,'Free',{{spellId=410002,quality=2,stacks=1}})end},
}) do
 local H,R,A,O=NoExit();H.playerLevel=80;H.Advance(4)
 local real,asks,armed=Nexus.OrbAuto.CanStart,0,false
 Nexus.OrbAuto.CanStart=function(...) asks=asks+1;armed=asks==2;local a,b,d=real(...);armed=false;return a,b,d end
 local orb=ProjectEbonhold.OrbService;local get=orb.GetCharges
 orb.GetCharges=function(...) if armed then armed=false;Nexus.SessionPause.Pause() end;return get(...) end
 local before=H.Count(c[1])
 local ok,why=c[2](A)
 check(Nexus.SessionPause.IsPaused()==true and asks==2,c[1]..': setup: the pause was raised inside the ask at the send')
 check(ok==false and why=='Nexus paused for this session' and H.Count(c[1])==before,c[1]..': a pause during the ask stops the send: '..tostring(why))
 Nexus.SessionPause.Resume();Nexus.OrbAuto.CanStart=real;orb.GetCharges=get
end

-- 22. A pause seen before the ask at the send is the refusal, and the receipt
-- is left as it was: here the upload's own catalog read raises it after the
-- entry ask, and it counts when it is already over too.
for _,mode in ipairs({'pause','pause and resume'}) do
 local H,R,A,O=NoExit();H.Advance(4)
 local real,asks,inAsk=Nexus.OrbAuto.CanStart,0,false
 Nexus.OrbAuto.CanStart=function(...) inAsk=true;local a,b,d=real(...);inAsk=false;asks=asks+1;return a,b,d end
 local catalog,fired=A.Catalog,false
 A.Catalog=function(...)
  if not fired and not inAsk and asks>=1 then
   fired=true;Nexus.SessionPause.Pause()
   if mode~='pause' then Nexus.SessionPause.Resume() end
  end
  return catalog(...)
 end
 local before=H.Count('upload')
 local ok,why=A.UploadWishlist(0,'Free',{{spellId=410002,quality=2,stacks=1}})
 A.Catalog=catalog;Nexus.OrbAuto.CanStart=real;Nexus.SessionPause.Resume()
 check(fired and asks==1,mode..' before the ask: setup: raised after the entry ask; the ask at the send is not reached')
 check(ok==false and why=='Nexus paused for this session' and H.Count('upload')==before,
  mode..' before the ask: the upload is refused for the pause: '..tostring(why))
 check(R.BlocksOrdinary()==true,mode..' before the ask: the receipt is not history')
end

-- 23. The upload sees a pause raised inside the ask at the send when it is
-- already over, as it does for its other reads.
do
 local H,R,A,O=NoExit();H.Advance(4)
 local real,asks,armed=Nexus.OrbAuto.CanStart,0,false
 Nexus.OrbAuto.CanStart=function(...) asks=asks+1;armed=asks==2;local a,b,d=real(...);armed=false;return a,b,d end
 local orb=ProjectEbonhold.OrbService;local get=orb.GetCharges
 orb.GetCharges=function(...) if armed then armed=false;Nexus.SessionPause.Pause();Nexus.SessionPause.Resume() end;return get(...) end
 local before=H.Count('upload')
 local ok,why=A.UploadWishlist(0,'Free',{{spellId=410002,quality=2,stacks=1}})
 Nexus.OrbAuto.CanStart=real;orb.GetCharges=get
 check(asks==2 and Nexus.SessionPause.IsPaused()==false,'pause and resume inside the ask: setup: raised and over inside the ask at the send')
 check(ok==false and why=='Nexus paused for this session' and H.Count('upload')==before,
  'pause and resume inside the ask: the upload is not sent: '..tostring(why))
end

-- 24. A record that says its choice was sent holds even when the rest of
-- that record is incomplete: an incomplete record of a sent choice is not a
-- record of none.
for label,field in pairs({['offered keys missing']='offeredKeys',['selection flag missing']='selectionAttempted',
 ['selected key missing']='selectedKey'}) do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));H.Offer();H.Advance(.5)
 assert(S.Receipt().choiceMayHaveBeenSent==true,'setup: the choice was sent')
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H,function(row,state) row[field]=nil;state[field]=nil end);S.Pass(H,R,A);S.Rechecks(H,R,2);H.Advance(4)
 assert(Restored(R) and S.Receipt()[field]==nil,'setup: restored receipt ('..label..')')
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.',label..': Start is refused for lack of Orbs')
 check(R.BlocksOrdinaryChange()==true,label..': the gate holds')
 check(OrbRefused(A.LockPerk(410003)) and H.Count('lock')==0,label..': lock is refused and nothing is sent')
 check(R.BlocksOrdinary()==true,label..': the receipt is not history')
end
-- Each choice flag holds on its own.
for label,other in pairs({['only "the choice may have been sent"']='choiceObserved',
 ['only "the choice was observed"']='choiceMayHaveBeenSent'}) do
 local H,R,A,O=S.Fresh();H.OrbPlan()
 O.charges=1
 assert(R.Start(1));H.Offer();H.Advance(.5)
 assert(S.Receipt().choiceMayHaveBeenSent==true and S.Receipt().choiceObserved==true,'setup: both flags are recorded')
 O.offer=false;H.perks.currentChoice=nil
 R=S.Reload(H,function(row,state)
  row.selectedKey=nil;state.selectedKey=nil;row[other]=nil;state[other]=nil
 end);S.Pass(H,R,A);S.Rechecks(H,R,2);H.Advance(4)
 assert(Restored(R) and S.Receipt()[other]==nil and S.Receipt().selectedKey==nil,'setup: restored receipt ('..label..')')
 check(R.BlocksOrdinaryChange()==true,label..': the gate holds')
 check(OrbRefused(A.LockPerk(410003)) and H.Count('lock')==0,label..': lock is refused and nothing is sent')
 check(R.BlocksOrdinary()==true,label..': the receipt is not history')
end

print('PASS orb_restored_receipt_exit: '..checks..' checks')
