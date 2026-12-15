-- Nexus: tests/prototype/library_listening_expiry.lua
-- The Build Library's Sync Now button kept saying "Listening..." after a
-- receive window that got no answer had ended (scratch LuaJIT repro on 9127:
-- catalog warmed 30 simulated seconds, then receiving=false,
-- projectionDirty=false, dataBinds unchanged at 2, label still Listening).
--
-- TRACE at 867cdeb (ui/CommunityRenderer.lua, the Library frame's OnUpdate):
-- the 0.25 s status tick renders the status line and the button only while
-- Sync.IsReceiving(). When the window ends, only a dirty view is refreshed
-- (receiveEnded and refreshDirty -> GuardedRefresh -> RenderRefresh, which
-- renders the status too). A window that stored nothing leaves the view
-- clean, so nothing states that it ended.
--
-- SETUP: real TOC boot (format5_support), Manual Sync mode (no automatic
-- request opens a window of its own), the Library opened through its
-- workspace and warmed 30 simulated seconds, then the real Sync Now button;
-- no peer answers. (One Sync Now runs a few windows back to back, Sync's own
-- rounds; the checks are made once the last has ended.)
-- EXPECT (fails at 867cdeb): once the windows have ended with no answer, the
-- button shows "Sync Now" and the status line no longer says it is listening,
-- with the view's binds, deferred refreshes and dirty state as they were (no
-- rebind).
-- GUARD: while the window is open the button says "Listening..." and the
-- line says it is listening; the ended window is stated once, and an idle
-- Library then sets no status text again (no recurring render); a window
-- whose data changed (a revision marked dirty while receiving) still
-- publishes once when it ends and shows "Sync Now".
-- Synthetic; no game client and no peer.
local F=dofile('tests/prototype/format5_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local H,frame
local function Step(seconds) for _=1,math.floor(seconds/.05+.5) do H.Advance(.05,.05) end end
local function Boot()
 local db=F.Database({version=2})
 db.settingsVersion=5;db.settings.syncMode='manual'
 H=F.Boot(db)
 Nexus.FullUIWorkspaces.Show('explore')
 frame=NexusCommunityBuildsFrame
 assert(frame and frame:IsShown(),'SETUP: the Build Library is shown')
 -- The Sync strip states its counters once Details is opened.
 frame._detailsBtn:Click()
 Step(30)
end
local function State()
 local CB=Nexus.CommunityBuilds
 local d,v=CB.DiagnosticSnapshot(),CB.VirtualStats()
 return {receiving=Nexus.Sync.IsReceiving(),dirty=d.projectionDirty,binds=v.dataBinds,
  deferred=v.deferredRefreshes,button=frame._syncBtn:GetText(),status=frame._syncStatusText and frame._syncStatusText:GetText()}
end
-- Sync Now, then on to the open window (its request leaves through the paced
-- transport first).
local function OpenWindow(tag)
 local before=State()
 check(before.receiving==false and before.button==Nexus.Localization.Text('library.button.sync_now'),
  tag..': SETUP: idle before Sync Now',before.button)
 frame._syncBtn:Click()
 for _=1,600 do Step(.1);if Nexus.Sync.IsReceiving() then break end end
 Step(.3)
 local open=State()
 check(open.receiving==true,tag..': SETUP: Sync Now opens a receive window')
 check(open.button==Nexus.Localization.Text('library.button.sync_listening'),tag..': the button says Listening while the window is open',open.button)
 local status=frame._syncStatusText
 check(status and (status:GetText() or ''):find('Listening for answers',1,true),
  tag..': the status line says it is listening for answers',open.status)
 return open,status
end
-- One Sync Now runs a few receive windows back to back (Sync's own rounds);
-- on to the end of the last: no window for 3 simulated seconds.
local function ToEnd()
 local quiet=0
 for _=1,12000 do
  Step(.1)
  quiet=Nexus.Sync.IsReceiving() and 0 or quiet+.1
  if quiet>=3 then break end
 end
 check(quiet>=3,'SETUP: the receive windows end')
end

local SYNC_NOW
-- 1. A window with no answer: the view stays clean.
Boot()
SYNC_NOW=Nexus.Localization.Text('library.button.sync_now')
do
 local open,status=OpenWindow('clean')
 check(open.dirty==false,'clean: SETUP: no answer leaves the view clean')
 local sets=0
 if status then
  local set=status.SetText
  status.SetText=function(self,...) sets=sets+1;return set(self,...) end
 end
 local during=sets
 ToEnd()
 local ended=State()
 check(ended.receiving==false,'clean: the window has ended')
 check(sets>during,'clean: the ended window is stated',sets-during)
 check(ended.button==SYNC_NOW,'clean: the button says Sync Now once the window ends',ended.button)
 local text=status and status:GetText() or ''
 check(not text:find('Listening for answers',1,true),'clean: the status line no longer says it is listening',text)
 check(ended.dirty==false and ended.binds==open.binds and ended.deferred==open.deferred,
  'clean: no rebind and no deferred refresh for a window that stored nothing',
  'dirty '..tostring(ended.dirty)..' binds '..open.binds..'->'..ended.binds..' deferred '..open.deferred..'->'..ended.deferred)
 -- Stated once: an idle Library sets no status text again.
 local stated=sets
 Step(5)
 check(sets==stated,'clean: an idle Library renders no status again',sets-stated)
 check(State().binds==open.binds,'clean: an idle Library binds nothing',State().binds)
end

-- 2. A window during which the data changed: one publication when it ends.
Boot()
do
 local open=OpenWindow('dirty')
 Nexus.CommunityBuilds.MarkDataDirty()
 Step(1)
 local held=State()
 check(held.receiving==true and held.dirty==true and held.binds==open.binds,
  'dirty: SETUP: the revision is held while receiving',tostring(held.dirty)..' '..held.binds)
 ToEnd()
 local ended=State()
 check(ended.deferred==open.deferred+1,'dirty: the held revision is published once when the window ends',ended.deferred-open.deferred)
 check(ended.binds>open.binds,'dirty: the view is bound again',open.binds..'->'..ended.binds)
 check(ended.dirty==false,'dirty: the view is clean after that publication')
 check(ended.button==SYNC_NOW,'dirty: the button says Sync Now once the window ends',ended.button)
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('library_listening_expiry: '..#failures..' failure(s)')
end
print('library_listening_expiry: ok')
