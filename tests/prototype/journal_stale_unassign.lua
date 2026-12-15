-- The Journal chooser's "Unassign Wishlist" removes the assignment it showed
-- (audits of test.9906). The row removed whatever was assigned to its Saved
-- Build at the click. A chooser left open while another Wishlist was assigned
-- there (the editor's Save & assign, a restore) therefore removed that newer
-- assignment, which it had never shown. The row now acts only while no
-- assignment action was made on its destination since the chooser opened;
-- otherwise nothing is removed and the chooser closes on the current state.
-- No confirmation is added. Real selector and picker rows; synthetic services.
local originalDofile=dofile
local H
dofile=function(path)
 local result=originalDofile(path)
 if path=='tests/prototype/orbs_support.lua' then H=result end
 return result
end
dofile('tests/prototype/assignment_journal_picker.lua')
dofile=originalDofile
assert(H)
local A=Nexus.GameAdapter
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local function stored() local l=Nexus.Store.State().loadoutWishlists;return l and l[2] or nil end
local function assigned() local w=A.GetLoadoutWishlist(2);return w and w.name or nil end
local function open()
 ProjectEbonholdEchoJournal:Show();Nexus.JournalTab.RefreshAssociations()
 if NexusWishlistOnlyPicker:IsShown() then NexusActiveWishlistSelector:Click() end
 NexusActiveWishlistSelector:Click()
 check(NexusWishlistOnlyPicker:IsShown(),'SETUP: the selector opens its chooser')
 return NexusWishlistOnlyPicker
end
local function planA()
 for _,c in ipairs(A.GetWishlistCandidates()) do if c.name=='Plan A' then return c end end
 error('SETUP: Plan A is not a candidate')
end
check(H.perks.serverActiveSlot==2 and assigned()=='Plan B','SETUP: Plan B is assigned to Saved Build 2')

-- 1. The chooser shows Plan B. While it is open, Plan A is assigned to the
-- same Saved Build. Its Unassign row, still on screen, removes nothing.
do
 local p=open()
 check(p.clearRow and p.clearRow:IsVisible() and NexusActiveWishlistSelector.text:GetText():find('Plan B',1,true)~=nil,
  '1: SETUP: the chooser shows Plan B and offers Unassign')
 local a=planA()
 local ok,why=A.SetLoadoutWishlist(2,a.slot,a)
 check(ok and assigned()=='Plan A','1: SETUP: Plan A is assigned while the chooser is open: '..tostring(why))
 Nexus.JournalTab.RefreshAssociations()
 check(p:IsShown() and p.clearRow:IsVisible(),'1: SETUP: the chooser opened for Plan B is still on screen')
 local saves,actions=H.Count('save'),#H.actions
 p.clearRow:Click()
 check(assigned()=='Plan A' and stored()~=nil,'1: the newer assignment (Plan A) is kept: '..tostring(assigned()))
 check(not p:IsShown(),'1: the stale chooser closes')
 check(NexusActiveWishlistSelector.text:GetText():find('Plan A',1,true)~=nil,'1: the selector names what is assigned now: '..tostring(NexusActiveWishlistSelector.text:GetText()))
 check(H.Count('save')==saves and #H.actions==actions,'1: nothing is saved or sent')
end

-- 2. Control: a chooser opened on the current assignment unassigns it, as
-- before, with no question.
do
 local p=open()
 check(NexusActiveWishlistSelector.text:GetText():find('Plan A',1,true)~=nil and p.clearRow:IsVisible(),'2: SETUP: the chooser shows Plan A')
 p.clearRow:Click()
 check(assigned()==nil and stored()==nil,'2: Unassign removes the assignment the chooser showed')
 check(not p:IsShown(),'2: the chooser closes')
end

-- 3. Control: the same assignment made again while the chooser is open is a
-- newer action too (the token, not the name, decides), and is kept.
do
 local a=planA()
 check(A.SetLoadoutWishlist(2,a.slot,a) and assigned()=='Plan A','3: SETUP: Plan A assigned')
 local p=open()
 check(A.ClearLoadoutWishlist(2) and assigned()==nil,'3: SETUP: unassigned by another route while the chooser is open')
 check(A.SetLoadoutWishlist(2,a.slot,a) and assigned()=='Plan A','3: SETUP: and assigned again')
 p.clearRow:Click()
 check(assigned()=='Plan A','3: an assignment made after the chooser opened is kept, even of the same Wishlist')
end
print('PASS journal stale unassign: '..checks..' checks')
