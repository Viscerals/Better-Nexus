-- A first-run Wishlist record of more than the ordinary copy count with no
-- locked-role evidence is withheld until the player confirms its locked
-- targets. That gate held for the first-run and the assigned record; the
-- hand-off of a first-run record to a newly populated Saved Build skipped it,
-- returned the record as the target and stored it from a read.
-- Control: an ordinary first-run record is still handed to the Saved Build.
-- Harness data only; nothing is sent.
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local H=dofile('tests/prototype/harness.lua')
H.playerLevel=80
H.perks.serverActiveSlot=0
H.perks.serverBuildSlots={[1]={name='SB1',verified=true,echoes={{spellId=200001,quality=1,stacks=1}}}}
H.Boot()
local A=Nexus.GameAdapter
local owner=Nexus.MainInternals.StoreAuthorityOwner
local legacy={}
for i=1,17 do legacy[i]={spellId=200000+i,quality=i%4,stacks=5} end  -- 85 copies, no lock roles
local ordinary={{spellId=200001,quality=1,stacks=2},{spellId=200002,quality=2,stacks=1}}
local function Seed(mode,echoes,name)
 assert(owner.UpdateStateV1(function(s)
  s.loadoutWishlists={}
  s.wishlistRoleChoices=nil
  if mode=='first' then s.firstRunWishlist={name=name,echoes=H.Clone(echoes)}
  else s.firstRunWishlist=nil;s.loadoutWishlists[1]={name=name,echoes=H.Clone(echoes),key=A.WishlistKey(echoes)} end
 end))
end
local NEEDS='Wishlist needs locked targets. Open the Wishlist Editor to choose and confirm them.'

-- The two sibling branches already withhold the record.
Seed('first',legacy,'Legacy85');H.perks.serverActiveSlot=0
check(A.Wishlist()==nil and A.WishlistNote()==NEEDS,'first-run record without lock roles is withheld: '..tostring(A.WishlistNote()))
Seed('linked',legacy,'Legacy85');H.perks.serverActiveSlot=1
check(A.Wishlist()==nil,'assigned record without lock roles is withheld')

-- The hand-off to a populated Saved Build applies the same gate and writes nothing.
Seed('first',legacy,'Legacy85');H.perks.serverActiveSlot=1
local target=A.Wishlist()
check(target==nil,'the hand-off does not return a record without lock roles as the target')
check(A.WishlistNote()==NEEDS,'the hand-off names the same next step: '..tostring(A.WishlistNote()))
local s=Nexus.Store.State()
check(type(s.firstRunWishlist)=='table' and s.firstRunWishlist.name=='Legacy85','the first-run record is kept as it was')
check(s.loadoutWishlists==nil or s.loadoutWishlists[1]==nil,'nothing is stored for the Saved Build from this read')
check(A.Wishlist()==nil and (Nexus.Store.State().loadoutWishlists or {})[1]==nil,'a second read changes nothing')

-- Control: an ordinary first-run record is still handed to the Saved Build.
Seed('first',ordinary,'Ordinary');H.perks.serverActiveSlot=1
local handed=A.Wishlist()
check(handed~=nil and handed.source=='loadout-association','an ordinary record is still handed over: '..tostring(handed and handed.source))
local copies=0;for _,e in ipairs(handed.entries)do copies=copies+e.stacks end
check(copies==3,'the handed-over target keeps its copies: '..copies)
s=Nexus.Store.State()
check(s.loadoutWishlists and s.loadoutWishlists[1] and s.loadoutWishlists[1].name=='Ordinary','the ordinary record is stored for the Saved Build')
check(s.firstRunWishlist==nil,'the ordinary first-run record is cleared by the hand-off')
print('PASS wishlist_promotion_lock_evidence: '..checks..' checks')
