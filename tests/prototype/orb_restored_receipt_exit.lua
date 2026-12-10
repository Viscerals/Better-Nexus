-- A receipt restored from an earlier build held loadout, lock and upload
-- changes until a Start. When a Start has nothing it could do (no Orbs, a
-- complete Wishlist) there was no exit, in that session or any later one.
-- Such a change now keeps the quiet receipt as history first, as that Start
-- would. Synthetic services only; nothing here uses a real character or client.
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

-- 1. Control: a Start can start, so the documented block and its exit are unchanged.
do
 local H,R,A,O=Setup()
 check(Nexus.OrbAuto.CanStart()==true,'control: a Start can start')
 check(R.BlocksOrdinary()==true,'control: the receipt holds ordinary changes')
 check(OrbRefused(A.LockPerk(410002)),'control: lock is refused by the receipt')
 check(OrbRefused(A.UnlockPerk(410002)),'control: unlock is refused by the receipt')
 check(OrbRefused(A.Activate(1)),'control: loadout activation is refused by the receipt')
 check(OrbRefused(A.Save(1,'Held')),'control: loadout save is refused by the receipt')
 check(R.BlocksOrdinary()==true,'control: a refused change leaves the receipt holding')
end

-- 2. No Orbs: a Start has nothing to do. The change is no longer held, the
-- receipt is kept unchanged, and nothing is sent to the Orb service.
do
 local H,R,A,O=Setup()
 O.charges=0;S.Pass(H,R,A)
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='No confirmed Orbs are available.','no Orbs: Start is refused for lack of Orbs')
 check(R.BlocksOrdinary()==true,'no Orbs: the receipt still reads as holding before a change')
 local before,row=Flat(S.Receipt()),Flat(SavedRow())
 local spends,requests,writes=H.Count('orb-spend'),O.requests,S.CountOrbWrites()
 -- Opening the Orb window acknowledges nothing.
 SlashCmdList.NEXUS('orbs');H.Advance(.3)
 check(R.BlocksOrdinary()==true,'no Orbs: opening the Orb window changes nothing')
 check(not OrbRefused(A.LockPerk(410002)),'no Orbs: lock is not held by the receipt')
 check(R.BlocksOrdinary()==false,'no Orbs: the receipt is history after the change')
 check(not OrbRefused(A.UnlockPerk(410002)),'no Orbs: unlock is not held by the receipt')
 check(not OrbRefused(A.Activate(1)),'no Orbs: loadout activation is not held by the receipt')
 check(not OrbRefused(A.Save(1,'Free')),'no Orbs: loadout save is not held by the receipt')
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
 check(not OrbRefused(A.LockPerk(410002)),'reload: lock is not held by the receipt')
 check(R.BlocksOrdinary()==false,'reload: the receipt is history after the change')
end

-- 3. No Orbs, and the game shows an Orb offer: something may be owed to the
-- receipt, so it holds as before and stays under passive observation.
do
 local H,R,A,O=Setup()
 O.charges=0;O.offer=true;S.Pass(H,R,A)
 check(OrbRefused(A.LockPerk(410002)),'open Orb offer: lock is refused by the receipt')
 check(OrbRefused(A.Activate(1)),'open Orb offer: loadout activation is refused by the receipt')
 O.offer=false;S.Pass(H,R,A)
 check(R.BlocksOrdinary()==true,'open Orb offer: the refused changes did not make it history')
end

-- 4. No Orbs known, because the Orb state is unknown: held as before.
do
 local H,R,A,O=Setup()
 O.charges=0;O.known=false;S.Pass(H,R,A)
 check(OrbRefused(A.LockPerk(410002)),'unknown Orb state: lock is refused by the receipt')
 O.known=true;S.Pass(H,R,A)
 O.charges=3;S.Pass(H,R,A)
 check(R.BlocksOrdinary()==true,'unknown Orb state: the refused change did not make it history')
end

-- 5. A complete Wishlist: Start is refused because no Orbs are needed.
do
 local H,R,A,O=Setup()
 H.granted['Desired A']={{spellId=410002,quality=2}};S.Pass(H,R,A)
 local can,why=Nexus.OrbAuto.CanStart()
 check(can==false and why=='All rolled targets are already complete. No Orbs are needed.','complete Wishlist: Start is refused as complete')
 local before=Flat(S.Receipt())
 check(not OrbRefused(A.LockPerk(410002)),'complete Wishlist: lock is not held by the receipt')
 check(Flat(S.Receipt())==before,'complete Wishlist: the stored receipt is unchanged')
 check(R.BlocksOrdinary()==false,'complete Wishlist: the receipt is history after the change')
end

-- 6. A Start/Stop run that is ON owns the action: its own hold is unchanged.
do
 local H,R,A,O=Setup()
 ProjectEbonhold.OrbService.CanRerollOffer=function() return false end
 assert(Nexus.OrbAuto.Start());H.Advance(.3)
 check(Nexus.OrbAuto.Active()==true,'running: the run is ON')
 local ok=A.LockPerk(410002)
 check(ok==false,'running: lock is refused while the run is ON')
 Nexus.OrbAuto.Stop()
end

print('PASS orb_restored_receipt_exit: '..checks..' checks')
