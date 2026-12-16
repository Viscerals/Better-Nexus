-- QuickStart is a one-time window whose acknowledgement is saved data.
-- Deciding whether to show it, showing it and closing it never create,
-- replace or repair the saved table, and hasSeenQuickStart is written only
-- when the saved-data owner reports a durable write and local start-up
-- completed. A session that may not record it still closes the window for
-- that session. Real TOC boot, real window and real buttons; synthetic data.
local F=dofile('tests/prototype/format5_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local function Window() return NexusQuickStart end
local function Shown() local w=Window();return w~=nil and w:IsShown() end
-- First use in a healthy session (a durable owner after local start-up) is
-- the guided setup coach; the first-time Welcome stays the first-use window
-- otherwise, and its deliberate secondary presentation (QuickStart.Show).
local function Coach() local g=NexusGuidedSetup;return g~=nil and g:IsShown() end
-- The coach's close control follows the design: a visible "X" whose hover
-- names Close (UserText.Guide.buttons). It is found by that caption and that
-- hover together, so another "X" cannot stand in for it.
local function CoachClose()
 local g=NexusGuidedSetup
 for _,c in ipairs(g and g.children or {})do
  if c.kind=='Button' and c:IsShown() and c:GetText()=='X'
   and type(c.tip)=='string' and c.tip:find('^Close') then return c end
 end
end
-- The exact "Close" caption of the Welcome dismiss control is a collected
-- EXPECT. Only after an exact lookup for it misses may the real legacy
-- "Later" control stand in, so every original check still runs; the
-- collected misses fail this test after those checks (end of file).
local closeCaptionMisses={}
local function Find(w,text)
 for _,c in ipairs(w.children or {})do
  if c.kind=='Button' and c:GetText()==text then return c end
 end
end
local function Button(text)
 local w=Window();if not w then return nil end
 local found=Find(w,text)
 if found or text~='Close' then return found end
 closeCaptionMisses[#closeCaptionMisses+1]=checks
 print('FAIL EXPECT the Welcome dismiss control reads exactly "Close" (lookup after check '..checks..'; the legacy "Later" control carries the original checks)')
 return Find(w,'Later')
end
local function Flag()
 if type(NexusDB)~='table' then return nil end
 -- rawget, and no "or nil": a saved false must not read as an absent flag.
 return rawget(NexusDB,'hasSeenQuickStart')
end
local function Record(id)
 return {id=id,title='Synthetic '..id,author='Other-Realm',class='MAGE',postedAt=1,lastModified=1,
  ordinaryComplete=true,loadoutAvailable=true,lockedEchoes={},lockedComplete=true,
  echoes={{spellId=200001,quality=1,stacks=1}}}
end
local function Overlay(n)local m={};for i=1,n do m['syn-'..i]=Record('syn-'..i) end;return m end

-- 1. Absent saved table: the window still decides, shows and closes, and the
-- saved table is not created by any of those steps.
F.Boot(F.Database())
local keep=NexusDB
NexusDB=nil
Nexus.QuickStart.ShowIfFirstTime()
check(NexusDB==nil,'absent data: deciding whether to show creates no saved table')
check(Shown(),'absent data: the window is shown')
check(Nexus.QuickStart.CanRecordSeen()==false,'absent data: the acknowledgement is withheld')
Button('Close'):Click()
check(NexusDB==nil,'absent data: closing the window creates no saved table')
check(not Shown(),'absent data: the window closes')
Nexus.QuickStart.ShowIfFirstTime()
check(not Shown(),'absent data: it is not shown again in this session')
NexusDB=keep

-- 2. Invalid saved table: it is neither replaced nor repaired.
F.Boot(F.Database())
keep=NexusDB
NexusDB='not a saved table'
Nexus.QuickStart.ShowIfFirstTime()
check(NexusDB=='not a saved table','invalid data: the saved value is unchanged by the decision')
check(Shown(),'invalid data: the window is shown')
Button('Close'):Click()
check(NexusDB=='not a saved table','invalid data: closing writes nothing and repairs nothing')
NexusDB=keep

-- 3. Normal ready start-up: first use is the guided setup coach, with no
-- first-time Welcome beside it. Its deliberate Close saves the
-- acknowledgement, and nothing else in the saved data changes. It survives a
-- reload.
local H=F.Boot(F.Database())
local s=Nexus.StartupStatus()
check(s.coreReady and s.state~='failed','ready: local start-up completed: '..tostring(s.reason))
check(Nexus.Store.StateWriteStatus().mode=='durable','ready: the saved-data owner is writable')
check(Flag()==nil,'ready: the acknowledgement is not set before the user acts')
Nexus.QuickStart.ShowIfFirstTime()
check(Coach(),'ready: the first-use coach is shown once')
check(not Shown(),'ready: no first-time Welcome is shown beside it')
local before=F.Serialize(NexusDB)
local readyClose=CoachClose()
check(readyClose~=nil,'ready: the coach offers Close')
readyClose:Click()
check(Flag()==true,'ready: the coach Close records the acknowledgement')
NexusDB.hasSeenQuickStart=nil
check(F.Serialize(NexusDB)==before,'ready: the acknowledgement is the only change')
NexusDB.hasSeenQuickStart=true
check(not Coach(),'ready: the coach closes')
H=F.Reload();H.Advance(1,.05)
check(Flag()==true,'ready: the acknowledgement survives a reload')
Nexus.QuickStart.ShowIfFirstTime()
check(not Coach() and not Shown(),'ready: neither window is offered again')

-- 4. The entry button of the first-time Welcome (in a healthy session now
-- its deliberate secondary presentation, QuickStart.Show), Set up Nexus,
-- still opens its own view and is the first-time dismissal.
F.Boot(F.Database())
Nexus.QuickStart.Show()
Button('Set up Nexus'):Click()
check(Flag()==true,'ready: the entry button also records the acknowledgement')
check(Coach() and not Shown(),'ready: the guided setup opens in the Welcome\'s place')
Nexus.GuidedSetupUI.Hide()

-- 5. Failed start-up (a non-capacity catalog refusal): local tools wait, the
-- window is usable, and nothing is written.
local bad={settingsVersion=2,settings={autoPick=false},chars={},communityBuilds={ok=Record('ok')},
 buildCatalog={schemaVersion=1,catalogVersion='x',sourceVersion='x',unexpected='field'}}
F.Boot(bad)
local b=Nexus.StartupStatus()
check(b.state=='failed' and not b.coreReady,'failed: local start-up is withheld: '..tostring(b.reason))
local failedBefore=F.Serialize(NexusDB)
Nexus.QuickStart.ShowIfFirstTime()
check(Shown(),'failed: the window is still shown')
check(Nexus.QuickStart.CanRecordSeen()==false,'failed: the acknowledgement is withheld')
Button('Close'):Click()
check(not Shown(),'failed: the window closes')
check(Flag()==nil,'failed: no acknowledgement is written')
check(F.Serialize(NexusDB)==failedBefore,'failed: the saved data is unchanged')
Nexus.QuickStart.ShowIfFirstTime()
check(not Shown(),'failed: the session dismissal prevents a second prompt')
Nexus.QuickStart.Show()
check(Shown(),'failed: the user can still open it deliberately')

-- 6. Malformed saved format marker: the session is read-only.
local readOnly=F.Database({mutate=function(db)db.settingsVersion={version=5} end})
F.Boot(readOnly)
local w=Nexus.Store.StateWriteStatus()
check(w.mode=='unavailable' and w.format=='malformed','read-only: the owner refuses writes: '..tostring(w.mode))
local roBefore=F.Serialize(NexusDB)
Nexus.QuickStart.ShowIfFirstTime()
check(Shown(),'read-only: the window is still shown')
Button('Close'):Click()
check(Flag()==nil,'read-only: no acknowledgement is written')
check(F.Serialize(NexusDB)==roBefore,'read-only: the saved data and the marker are unchanged')

-- 7. Capacity-refused shared catalog: local tools run with a durable owner,
-- so the dismissal is recorded exactly as in a healthy session, the shared
-- data is untouched, and decision C's local Wishlist saves still work.
local refused={settingsVersion=2,settings={autoPick=false},chars={},communityBuilds=Overlay(2049)}
local H7=F.Boot(refused,function(H)
 H.perks.serverBuildSlots={[1]={name='Local plan',verified=true,echoes={{spellId=200001,quality=1,stacks=2}}}}
 H.perks.serverActiveSlot=1
end)
local c=Nexus.StartupStatus()
check(c.state=='failed' and c.reason=='ROOT_SLOT_LIMIT' and c.coreReady==true,
 'capacity: the shared catalog is refused and local tools start: '..tostring(c.reason))
check(Nexus.Store.StateWriteStatus().mode=='durable','capacity: the local saved-data owner is writable')
local communityBefore=F.Serialize({builds=NexusDB.communityBuilds,marker=NexusDB.settingsVersion})
Nexus.QuickStart.ShowIfFirstTime()
check(Coach() and not Shown(),'capacity: the first-use coach is shown, with no first-time Welcome')
local capacityBefore=F.Serialize(NexusDB)
local capacityClose=CoachClose()
check(capacityClose~=nil,'capacity: the coach offers Close')
capacityClose:Click()
check(Flag()==true,'capacity: the dismissal is recorded through the durable local owner')
NexusDB.hasSeenQuickStart=nil
check(F.Serialize(NexusDB)==capacityBefore,'capacity: the acknowledgement is the only change')
NexusDB.hasSeenQuickStart=true
check(F.Serialize({builds=NexusDB.communityBuilds,marker=NexusDB.settingsVersion})==communityBefore,
 'capacity: the refused Community data and the marker are unchanged')
Nexus.QuickStart.ShowIfFirstTime()
check(not Coach() and not Shown(),'capacity: neither window is offered again')
-- The release note is reached again now that the first-run window is settled.
check(Nexus.Changelog.CanRecordSeen()==false,'capacity: the release note still records nothing')
-- Decision C persistence is untouched: a local Wishlist assignment is saved.
local A=Nexus.GameAdapter
check(A.SetFirstLoadoutWishlistIdentity('Local plan',{{spellId=200001,quality=1,stacks=2}}),
 'capacity: a local Wishlist assignment is accepted')
H7.Notify();A.Poll();H7.Advance(1,.05)
check(A.AssignedWishlist().state=='ready','capacity: the local assignment resolves')
local savedRows=0
for _,row in pairs(NexusDB.chars or {})do
 if type(row)=='table' and type(row.loadoutWishlists)=='table' and next(row.loadoutWishlists)~=nil then
  savedRows=savedRows+1
 end
end
check(savedRows==1,'capacity: exactly one saved character row holds the local Wishlist: '..savedRows)
check(F.Serialize({builds=NexusDB.communityBuilds,marker=NexusDB.settingsVersion})==communityBefore,
 'capacity: the local save changed no shared Community data')

-- 8. Each button of the first-time Welcome (its deliberate presentation,
-- QuickStart.Show, in a healthy session where first use is the coach) acts
-- without creating a saved table: Close, and Set up Nexus (the coach on its
-- setup route). Design A: it has no other button and no menu.
local buttons={'Close','Set up Nexus'}
for _,label in ipairs(buttons)do
 F.Boot(F.Database())
 Nexus.QuickStart.Show()
 local kept=NexusDB
 NexusDB=nil
 local button=Button(label)
 check(button~=nil,label..': the button exists')
 pcall(function() button:Click() end)
 check(NexusDB==nil,label..': it creates no saved table when none is loaded')
 NexusDB=kept
end
F.Boot(F.Database())
Nexus.QuickStart.Show()
for _,label in ipairs({'Set up current build','Import / Create Wishlist','More help and windows','Help: Guided setup',
 'Browse Community builds','Open Leaderboard','Orbs / Lost Memories','Reference'})do
 check(Button(label)==nil,label..': the Welcome does not offer it')
end
check(Nexus.QuickStart.MoreItems==nil and _G.NexusQuickStartMoreButton==nil,'and it has no menu of other windows')

-- 8b. The first-use coach's Close and Escape create no saved table either,
-- and record nothing for a saved root other than the one it was shown for.
for _,how in ipairs({'Close','Escape'})do
 F.Boot(F.Database())
 Nexus.QuickStart.ShowIfFirstTime()
 check(Coach(),how..': the first-use coach is shown')
 local kept=NexusDB
 NexusDB=nil
 if how=='Close' then
  local close=CoachClose();check(close~=nil,how..': the coach offers Close');close:Click()
 else
  check(NexusGuidedSetupEscape~=nil,how..': the coach has its listed Escape child');NexusGuidedSetupEscape:Hide()
 end
 check(NexusDB==nil and not Coach(),how..': the coach closes and creates no saved table')
 NexusDB=kept
 check(Flag()==nil,how..': nothing is recorded for another saved root')
end

-- 9. A dismissal that could not be saved yet is retried, and the retries are
-- bounded. The window is dismissed before the saved-data owner is durable.
local early=F.Database()
local dismissed=false
F.Boot(early,nil,function()
 if Nexus.Store.StateWriteStatus().mode~='durable' then
  Nexus.QuickStart.ShowIfFirstTime()
  Button('Close'):Click()
  dismissed=true
 end
end)
if dismissed then
 check(Flag()==nil,'retry: the early dismissal saved nothing')
 check(Nexus.QuickStart.ShowIfFirstTime()==true,'retry: the later turn records it and settles')
 check(Flag()==true,'retry: the acknowledgement is recorded once the owner is durable')
else
 check(Flag()==nil or Flag()==true,'retry: the owner was already durable at boot; nothing to retry')
end
-- A session that can never save stops asking after its bounded attempts.
F.Boot(F.Database({mutate=function(db)db.settingsVersion={version=5} end}))
Nexus.QuickStart.ShowIfFirstTime()
Button('Close'):Click()
local settledAfter=nil
for attempt=1,20 do
 if Nexus.QuickStart.ShowIfFirstTime()==true then settledAfter=attempt;break end
end
check(settledAfter~=nil and settledAfter<=10,
 'retry: a read-only session stops retrying within its bound: '..tostring(settledAfter))
check(Flag()==nil,'retry: and it still writes nothing')
-- The collected exact-caption EXPECT fails only after every original check ran.
if #closeCaptionMisses>0 then
 error('quickstart_seen_guard: EXPECT the Welcome dismiss control reads exactly "Close": '..#closeCaptionMisses..' lookup(s) missed it (first after check '..closeCaptionMisses[1]..'); original checks='..checks,0)
end
print('PASS quickstart_seen_guard: no database is created or repaired by the window or its buttons; the acknowledgement is saved only through a durable owner; local saves are unaffected checks='..checks)
