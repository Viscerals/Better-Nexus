-- The Locked Echoes log page estimates which Wishlist entries may not fit
-- the 79 rolled-copy cap. An entry asking for more copies than the room left
-- took what was left and was not listed, so 78 single-copy rows and one
-- two-copy row (80 rolled copies) read "No overflow -- everything on this
-- wishlist fits within the 79-slot cap."
-- The real module over stub owners; the page only reads. Synthetic entries.
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end
Nexus={}
dofile('core/MainDiagnostics.lua')

local NO_OVERFLOW='No overflow -- everything on this wishlist fits within the 79-slot cap.'
local function Page(entries,lockedBySpell)
 local adapter={Catalog=function()return {rows={[900]={name='Wide row'}}} end,LockedOwned=function()return {} end,
  Wishlist=function()return {name='Synthetic',entries=entries} end}
 local locked={bySpell=lockedBySpell or {},occupied=0,total=0}
 for _ in pairs(locked.bySpell) do locked.occupied=locked.occupied+1;locked.total=locked.total+1 end
 local m=Nexus.MainInternals.Diagnostics.New({nexus=Nexus,adapter=adapter,
  model={LockedProjection=function()return locked end},strategy={},store={},
  wishlistWithLockTargets=function()end,lockDesignTargetsFor=function()end,effectiveFlags=function()end})
 return m.GetPageText('locked')
end
local function Singles(count)
 local entries={}
 for i=1,count do entries[i]={spellId=i,stacks=1} end
 return entries
end
local function Overflow(text)
 local count=text:match('Legacy ID%-based capacity estimate: (%d+) entries may exceed the rolled cap')
 return tonumber(count)
end

-- 1. Exactly 79 rolled copies fit, in single rows or with a wide last row.
local text=Page(Singles(79))
check(text:find(NO_OVERFLOW,1,true)~=nil and Overflow(text)==nil,'79 single copies fit')
local entries=Singles(77);entries[78]={spellId=900,stacks=2}
text=Page(entries)
check(text:find(NO_OVERFLOW,1,true)~=nil and Overflow(text)==nil,'77 single copies and one two-copy row (79) fit')

-- 2. The reported shape: 78 single copies and one two-copy row are 80 copies.
entries=Singles(78);entries[79]={spellId=900,stacks=2}
text=Page(entries)
check(text:find('80 total Echo copies',1,true)~=nil,'setup: the page counts 80 copies')
check(Overflow(text)==1,'80 copies with a wide last row: one entry may exceed the cap')
check(text:find(NO_OVERFLOW,1,true)==nil,'and the page does not say everything fits')
check(text:find('\n  Wide row',1,true)~=nil,'and it names the row that does not fit whole')

-- 3. One row wider than the whole cap.
text=Page({{spellId=900,stacks=80}})
check(Overflow(text)==1 and text:find(NO_OVERFLOW,1,true)==nil,'one 80-copy row may exceed the cap')

-- 4. A row after the cap is full is listed, as before.
text=Page(Singles(80))
check(Overflow(text)==1 and text:find('\n  spell 80',1,true)~=nil,'the 80th single copy is listed')
entries=Singles(78);entries[79]={spellId=900,stacks=2};entries[80]={spellId=901,stacks=1}
text=Page(entries)
check(Overflow(text)==2,'the wide row and the row after it are both listed')

-- 5. An already locked Echo takes no rolled room, as before.
entries=Singles(79);entries[80]={spellId=900,stacks=1}
text=Page(entries,{[900]=1})
check(text:find(NO_OVERFLOW,1,true)~=nil and Overflow(text)==nil,'79 single copies and one locked Echo fit')

print('PASS diagnostics_locked_overflow: '..checks..' checks')
