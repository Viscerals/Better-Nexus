-- A full role-choice history does not strand a designed save half-way
-- (audits of test.9906). The history of remembered role choices holds 128
-- records and removes none. With it full, a Save & assign of a new designed
-- plan uploaded the Wishlist, stored its locked-target design, and then
-- stopped before the assignment: the plan existed on the server, was not
-- assigned, and a second press said it was already created.
-- The plan's own design is stored before and apart from that history (and on
-- its assignment), so the save now goes on, says the history is full, and
-- removes no record. Every other refusal of the history still stops the save.
-- Synthetic game services only.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local LIMIT='Saved role-choice limit reached; no existing choices were removed'
local H,A
local said={}
local function Boot()
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil;EchoJournalMicroButton=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorSwitchButton=nil
 NexusActiveWishlistSelector=nil;NexusWishlistOnlyPicker=nil;NexusWishlistAssignNowButton=nil
 NexusWishlistEditorLoadoutMenu=nil;NexusWishlistSaveOnlyButton=nil;NexusLoadoutAssociationPanel=nil
 H=dofile('tests/prototype/harness.lua')
 H.playerLevel=80
 wipe(H.db)
 H.AddEcho(201172,'Echo One',0,5);H.AddEcho(201173,'Echo Six',0,5);H.AddEcho(201175,'Echo Fire',0,5)
 H.service.GetServerMaxSlots=function() return 6 end
 H.perks.serverBuildSlots={[2]={name='Fire PvE',verified=true,echoes={{spellId=201175,quality=0,stacks=1}}}}
 H.perks.serverActiveSlot=2
 H.Boot();A=Nexus.GameAdapter
 H.Notify();A.Poll();H.Advance(1)
 said={}
 local realPrint=print
 print=function(...) local t={} for i=1,select('#',...) do t[#t+1]=tostring((select(i,...))) end said[#said+1]=table.concat(t,' ') end
 return function() print=realPrint end
end
local function Ctrl()
 local show=Nexus.WishlistEditor.Show
 for i=1,255 do
  local n,v=debug.getupvalue(show,i);if not n then break end
  if n=='wishlistController' then return v end
 end
 error('SETUP: the editor controller was not found')
end
local function Said(text) for _,l in ipairs(said) do if l:find(text,1,true) then return true end end return false end
local function Uploads() local n=0;for _,a in ipairs(H.actions) do if a[1]=='upload' then n=n+1 end end;return n end
local function Roles() local s=Nexus.Store.State();return type(s.wishlistRoleChoices)=='table' and #s.wishlistRoleChoices or 0 end
local function Link() local s=Nexus.Store.State();return s.loadoutWishlists and s.loadoutWishlists[2] or nil end
local function Fill()
 for i=1,128 do
  assert(A.RememberWishlistRoles({{spellId=900000+i,quality=0,stacks=1,locked=false},{spellId=201173,quality=0,stacks=1,locked=true}}))
 end
 assert(Roles()==128,'SETUP: the history is full')
end
-- One ordinary Echo and one locked target, saved and assigned to Saved Build 2.
local function SaveDesigned(name)
 local ctrl=Ctrl()
 ctrl.BeginNewWishlist()
 local rows=ctrl.CatalogProjection().rows
 assert(ctrl.AddPending(rows[201172])=='added')
 assert(ctrl.AssignLockSlot({spellId=201173,name='Echo Six'})=='queued')
 local data,mode=ctrl.PrepareApply(name,ctrl.INTENT.SAVE_AND_ASSIGN)
 assert(data and mode=='create','SETUP: the save is offered: '..tostring(mode))
 local before=Uploads()
 local ok,why=ctrl.AcceptApply(data)
 return ok,why,Uploads()-before,ctrl.SaveResult(name) or {}
end

-- 1. Control: an empty history. The save assigns and remembers the choice.
do
 local restore=Boot()
 local ok,why,uploads,result=SaveDesigned('Plan A')
 restore()
 check(ok==true and uploads==1 and result.kind=='assigned','1: the designed save uploads once and assigns: '..tostring(why))
 check(type(Link())=='table' and Link().name=='Plan A','1: Saved Build 2 holds Plan A')
 check(Roles()==1,'1: the role choice is remembered')
 check(not Said(LIMIT),'1: nothing is said about a limit')
end

-- 2. A full history: the save still assigns, with its locked target; no
-- record is removed and the limit is said once.
do
 local restore=Boot()
 Fill()
 local ok,why,uploads,result=SaveDesigned('Plan B')
 restore()
 check(ok==true and uploads==1,'2: the designed save completes: '..tostring(why))
 check(result.kind=='assigned','2: the result is assigned, not partial: '..tostring(result.kind)..'/'..tostring(result.reason))
 check(type(Link())=='table' and Link().name=='Plan B','2: Saved Build 2 holds Plan B')
 local assigned=A.AssignedWishlist()
 check(assigned.state=='ready' and assigned.name=='Plan B','2: the assignment is usable: '..tostring(assigned.state)..' '..tostring(assigned.note))
 local design=assigned.wishlist and assigned.wishlist.designTargets
 check(type(design)=='table' and design[201173]~=nil,'2: the assignment carries the locked target of this plan')
 check(Roles()==128,'2: no remembered choice was removed or added: '..Roles())
 check(Said(LIMIT),'2: the full history is said')
end

-- 3. Any other refusal of the history still stops the save before the
-- assignment, as before.
do
 local restore=Boot()
 local real=A.RememberWishlistRoles
 A.RememberWishlistRoles=function() return false,'Saved role choices are malformed; no data was replaced' end
 local ok,why,uploads,result=SaveDesigned('Plan C')
 A.RememberWishlistRoles=real
 restore()
 check(ok==false and why=='Saved role choices are malformed; no data was replaced','3: a malformed history still stops the save: '..tostring(why))
 check(result.kind=='partial' and Link()==nil,'3: the result is partial and nothing is assigned: '..tostring(result.kind))
end
print('PASS wishlist role history full save: '..checks..' checks')
