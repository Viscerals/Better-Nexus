-- A level-80 automatic save the gate approves is refused by the adapter when
-- it lands inside the shared 3-second spacing of build actions: the Wishlist
-- Editor uploads and then assigns in one step. Nothing looked at the save
-- again until an unrelated game event, so a quiet game left the finished run
-- unsaved and the status kept describing the earlier Wishlist.
-- The runtime now looks again once the spacing has passed and records the
-- refusal once. Synthetic harness; native timing is not established here.
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local function clone(v)
 if type(v)~='table' then return v end
 local out={};for k,x in pairs(v) do out[k]=clone(x) end;return out
end
-- Saved Build 1 holds 200001..200079; the finished run holds 200002..200080.
local SAVED={};for i=1,79 do SAVED[#SAVED+1]={spellId=200000+i,quality=i%4,stacks=1} end
local GRANTED={};for i=2,80 do GRANTED['Echo '..i]={{spellId=200000+i,quality=i%4}} end

local function Runtime()
 local i=1
 while true do
  local name,value=debug.getupvalue(Nexus.RecomputeStats,i)
  if not name then return nil end
  if name=='Automation' then return value() end
  i=i+1
 end
end
local function Audit(kind)
 local n,results=0,{}
 for _,entry in ipairs(Nexus.DiagnosticLogs.Snapshot('runAudit')) do
  if entry.kind==kind then n=n+1;results[#results+1]=tostring(entry.reason or entry.result or '') end
 end
 return n,results
end

-- Level 80, Auto ON, a finished run, and Plan A assigned: the gate blocks the run.
local function Boot(provider)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua')
 ProjectEbonhold.OrbService={IsStateKnown=function()return true end,IsOfferPending=function()return false end}
 H.perks.serverBuildSlots[1]={name='Main',verified=true,echoes=clone(SAVED)}
 H.perks.serverActiveSlot=1
 local calls={n=0}
 H.service.SaveServerBuildSlot=function(id,name)
  calls.n=calls.n+1
  if provider=='refuse' then return false end
  H.actions[#H.actions+1]={'save',id,name};return true
 end
 H.Boot()
 local A=Nexus.GameAdapter
 assert(A.SetLoadoutWishlistIdentity(1,'Plan A',{{spellId=200001,quality=200001%4,stacks=1}}))
 H.Notify();H.Advance(1)
 H.Board({{spellId=200002,quality=2},{spellId=200020,quality=0},{spellId=200021,quality=1}});H.Notify();H.Advance(1)
 H.perks.currentChoice=nil
 H.granted=clone(GRANTED);H.playerLevel=80;H.Notify();H.Advance(1)
 SlashCmdList.NEXUS('auto');H.Advance(.2,.1)
 H.Notify();H.Advance(8,.1)
 assert(Nexus.RecomputeStats().autoEnabled==true,'setup: Auto ON')
 assert(calls.n==0,'setup: the run is worse for Plan A and is not saved')
 return H,A,calls
end
local function Saves(H)local n=0;for _,a in ipairs(H.actions) do if a[1]=='save' then n=n+1 end end;return n end
-- The editor's Save & assign: one Wishlist upload (a build action, which starts
-- the spacing), then at once the assignment the gate approves.
local function UploadThenAssign(A)
 assert(A.UploadWishlist(0,'Other plan',{{spellId=200050,quality=200050%4,stacks=1}}))
 assert(A.SetLoadoutWishlistIdentity(1,'Plan B',{{spellId=200080,quality=200080%4,stacks=1}}))
end

-- 1. The approved save is refused by the spacing, and no game event follows.
do
 local H,A,calls=Boot()
 UploadThenAssign(A)
 H.Advance(1,.1)
 check(calls.n==0,'inside the spacing the save is not sent')
 local refused,reasons=Audit('SAVE_REFUSED')
 check(refused==1 and reasons[1]=='spacing','the refusal is recorded once, with its reason')
 H.Advance(4,.1)
 check(calls.n==1 and Saves(H)==1,'after the spacing the save is sent with no game event ('..calls.n..')')
 local status=tostring(Runtime().StatusLine())
 check(not status:find('no improvement',1,true) and status:find('[Ss]ave')~=nil,'the status reports the save, not the earlier Wishlist: '..status)
 check((Audit('SAVE_SENT'))==1,'the send is recorded')
 check((Audit('SAVE_REFUSED'))==1,'the refusal is not recorded again')
 H.Advance(60,.1)
 for _=1,5 do H.Notify();H.Advance(4,.1) end
 check(calls.n==1,'no second save follows ('..calls.n..')')
end

-- 2. Control: outside the spacing the same change saves at once, and nothing is recorded as refused.
do
 local H,A,calls=Boot()
 assert(A.SetLoadoutWishlistIdentity(1,'Plan B',{{spellId=200080,quality=200080%4,stacks=1}}))
 H.Advance(1,.1)
 check(calls.n==1,'an assignment change outside the spacing saves at once')
 check((Audit('SAVE_REFUSED'))==0,'nothing is recorded as refused')
 H.Advance(60,.1)
 check(calls.n==1,'and it saves once')
end

-- 3. Control: a save the game refuses is not asked again without a game event.
do
 local H,A,calls=Boot('refuse')
 assert(A.SetLoadoutWishlistIdentity(1,'Plan B',{{spellId=200080,quality=200080%4,stacks=1}}))
 H.Advance(1,.1)
 local asked=calls.n
 check(asked>=1,'the save is tried')
 H.Advance(60,.1)
 check(calls.n==asked,'a refusal by the game arms no retry ('..calls.n..' after '..asked..')')
 local refused=Audit('SAVE_REFUSED')
 check(refused<=1,'a refusal by the game is recorded at most once while its reason stays the same ('..refused..')')
end

-- 4. Control: Auto OFF. The spacing refusal cannot occur and nothing is retried.
do
 local H,A,calls=Boot()
 SlashCmdList.NEXUS('auto');H.Advance(.2,.1)
 assert(Nexus.RecomputeStats().autoEnabled==false,'setup: Auto OFF')
 UploadThenAssign(A)
 H.Advance(10,.1)
 check(calls.n==0,'Auto OFF: no save is sent')
 check((Audit('SAVE_REFUSED'))==0,'Auto OFF: nothing is recorded as refused')
end

print('PASS autosave_spacing_retry: '..checks..' checks')
