-- Locked-slot assign mode belongs to the draft it was started in (audits of
-- test.9906). "Assign to this locked slot" and "plan a replacement" arm the
-- next catalogue click. The mode outlived its draft: after New Wishlist or
-- opening another Wishlist, the first catalogue click queued a locked target
-- (with the old draft's replacement) instead of adding an ordinary Echo.
-- A refused open keeps the current draft, and its mode, as before.
-- Synthetic game services only; the catalogue click is the renderer's own
-- two-branch handler (ui/WishlistRenderer.lua), called on the controller.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local H,A
local function Boot()
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil;EchoJournalMicroButton=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorSwitchButton=nil
 NexusActiveWishlistSelector=nil;NexusWishlistOnlyPicker=nil;NexusWishlistAssignNowButton=nil
 NexusWishlistEditorLoadoutMenu=nil;NexusWishlistSaveOnlyButton=nil;NexusLoadoutAssociationPanel=nil
 H=dofile('tests/prototype/harness.lua')
 H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Six',0,5)
 H.AddEcho(201175,'Echo Fire',0,5);H.AddEcho(201176,'Echo Ice',0,5)
 H.service.GetServerMaxSlots=function() return 6 end
 H.perks.serverBuildSlots={[2]={name='Fire PvE',verified=true,echoes={{spellId=201175,quality=0,stacks=1}}}}
 H.perks.serverActiveSlot=2
 H.Boot();A=Nexus.GameAdapter
 H.Notify();A.Poll();H.Advance(1)
 local show=Nexus.WishlistEditor.Show
 for i=1,255 do
  local n,v=debug.getupvalue(show,i);if not n then break end
  if n=='wishlistController' then return v end
 end
 error('SETUP: the editor controller was not found')
end
local function Count(t) local n=0;for _ in pairs(t or {}) do n=n+1 end;return n end
-- The catalogue row click, as the renderer handles it.
local function Click(ctrl,row)
 if ctrl.IsAssigningLockSlot() then
  local outcome=ctrl.AssignLockSlot(row);ctrl.EndAssignment();return 'locked',outcome
 end
 return 'ordinary',ctrl.AddPending(row)
end
local function Mode(ctrl) return 'assigning='..tostring(ctrl.IsAssigningLockSlot())..' replacing='..tostring(ctrl.ReplacingSpellId()) end

-- 1. Control: inside one draft the mode does what it says, once.
do
 local ctrl=Boot()
 ctrl.BeginNewWishlist()
 check(ctrl.ToggleEmptyAssignment()==true and ctrl.IsAssigningLockSlot()==true,'1: setup: assign mode is ON')
 local rows=ctrl.CatalogProjection().rows
 local path,outcome=Click(ctrl,rows[201172])
 check(path=='locked' and outcome=='queued' and Count(ctrl.PendingLockRows())==1,'1: the armed click queues a locked target: '..tostring(outcome))
 check(ctrl.IsAssigningLockSlot()==false,'1: the mode ends with that click')
 path,outcome=Click(ctrl,rows[201173])
 check(path=='ordinary' and Count(ctrl.PendingLockRows())==1,'1: the next click adds an ordinary Echo')
end

-- 2. Empty-slot assign mode, then New Wishlist: the new draft starts with
-- the mode OFF and its first click adds an ordinary Echo.
do
 local ctrl=Boot()
 ctrl.BeginNewWishlist()
 check(ctrl.ToggleEmptyAssignment()==true,'2: setup: assign mode is ON')
 Nexus.WishlistEditor.NewWishlist()
 check(ctrl.IsAssigningLockSlot()==false and ctrl.ReplacingSpellId()==nil,'2: New Wishlist ends the mode: '..Mode(ctrl))
 local rows=ctrl.CatalogProjection().rows
 local path=Click(ctrl,rows[201172])
 check(path=='ordinary' and Count(ctrl.PendingLockRows())==0,'2: the first click of the new draft queues no locked target: '..path)
end

-- 3. Replacement mode, then a new draft: the old draft's replacement is not
-- carried into it.
do
 local ctrl=Boot()
 ctrl.BeginNewWishlist()
 check(ctrl.ToggleReplacementAssignment(201173)==true and ctrl.ReplacingSpellId()==201173,'3: setup: replacement mode for 201173')
 ctrl.BeginNewWishlist()
 check(ctrl.IsAssigningLockSlot()==false and ctrl.ReplacingSpellId()==nil,'3: the new draft has no replacement armed: '..Mode(ctrl))
 local rows=ctrl.CatalogProjection().rows
 local path=Click(ctrl,rows[201176])
 local carried=false
 for _,r in pairs(ctrl.PendingLockRows() or {}) do if r.replaces~=nil then carried=true end end
 check(path=='ordinary' and not carried,'3: the first click plans no replacement of the old draft\'s Echo')
end

-- 4. Assign mode, then another Wishlist is opened: the mode ends.
do
 local ctrl=Boot()
 ctrl.BeginNewWishlist()
 check(ctrl.ToggleReplacementAssignment(201173)==true,'4: setup: replacement mode is ON')
 local opened=ctrl.BeginWishlist({name='Opened',echoes={{spellId=201175,quality=0,stacks=1}}},nil)
 check(opened==true,'4: setup: the other Wishlist opens')
 check(ctrl.IsAssigningLockSlot()==false and ctrl.ReplacingSpellId()==nil,'4: opening another Wishlist ends the mode: '..Mode(ctrl))
end

-- 5. A refused open keeps the current draft, and the mode it is in.
do
 local ctrl=Boot()
 ctrl.BeginNewWishlist()
 check(ctrl.ToggleEmptyAssignment()==true,'5: setup: assign mode is ON')
 local opened=ctrl.BeginWishlist(nil,nil)
 check(opened==false,'5: setup: the open is refused')
 check(ctrl.IsAssigningLockSlot()==true,'5: the refused open leaves the draft and its mode as they were')
end
print('PASS wishlist assign mode reset: '..checks..' checks')
