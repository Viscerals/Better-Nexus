-- A click in the Build Library is answered while Sync is listening. The
-- Library holds its republish through a receive window so that builds
-- arriving by themselves do not redraw it again and again; the same hold also
-- swallowed the player's own filter, scope, class and search changes, which
-- showed "Updating results..." until the window ended (about 55 seconds after
-- a Sync Now with nobody answering).
-- EXPECT (fails on the parent): each such change, made a few seconds into a
-- listening window, publishes its result within a second, while Sync is
-- still receiving.
-- GUARD: with Sync idle the same changes publish as before; the changes send
-- nothing.
-- Real TOC boot, Sync, catalog, projection and Library window by its own
-- controls; nobody answers the Sync. Synthetic harness.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
local H=dofile('tests/prototype/harness.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local LF=dofile('tests/prototype/library_filter_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('library_click_during_listening')
local function rows(first,n) local t={};for i=0,n-1 do t[#t+1]={spellId=first+i,quality=(first+i-200000)%4,stacks=1} end;return t end
H.perks.serverBuildSlots={[1]={name='My Frost Build',verified=true,echoes=rows(200001,10)}}
H.perks.serverActiveSlot=1
H.Boot()
local fx=L.New({players={
 {name='Alba',class='MAGE',dps={lk=52000,dummy=41000}},
 {name='Brann',class='MAGE',dps={lk=48000}},
 {name='Cyra',class='MAGE',dps={dummy=39000}},
}})
fx:Inbound(H)
SlashCmdList.NEXUS('builds');H.Advance(5,.05)
local frame=NexusCommunityBuildsFrame
local S=Nexus.Sync
-- The renderer's click mark, as the Library's diagnostic snapshot reports it.
function H.LibraryMark()
 local d=Nexus.CommunityBuilds.DiagnosticSnapshot()
 if d.interactivePending==true then return true end
 if d.interactivePending==false then return nil end
 return 'not reported'
end
local function Result() return V.Plain(tostring(frame._resultText:GetText() or '')) end
local function Idle()
 for _=1,4000 do
  if not S.IsReceiving() and S.GetLeaderboardSyncStatus()=='idle' then return true end
  H.Advance(1,.05)
 end
 return false
end
-- Seconds until the result line is published again after `act`, or nil.
local function Published(act,limit)
 act()
 local start=H.now
 H.Advance(.05,.05)
 while H.now-start<limit do
  if Result()~='Updating results...' then return H.now-start end
  H.Advance(.05,.05)
 end
 return nil
end
local function Button(label)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and V.Plain(tostring(f:GetText() or ''))==label then return f end
 end
end
-- Five seconds into a listening window opened by a Sync Now click.
local function Listening()
 if not Idle() then return false end
 frame._syncBtn:Click()
 for _=1,400 do if S.IsReceiving() then break end;H.Advance(.05,.05) end
 if not S.IsReceiving() then return false end
 H.Advance(5,.05)
 return S.IsReceiving() and S.ReceiveTimeLeft()>20
end
local ACTIONS={
 {'the DPS-records chip',function() LF.Toggle(frame,'qualified') end},
 {'Mine',function() LF.Set(frame,'mine',true) end},
 {'All Shared',function() LF.Set(frame,'mine',false) end},
 {'the DPS-records filter again',function() LF.Toggle(frame,'qualified') end},
}
C.setup(Idle() and frame:IsShown(),'fixture: the Library is open and Sync is idle')
C.setup(LF.Row(frame,'mine')~=nil and LF.Chip(frame,'mine')~=nil and not LF.InForce(frame,'qualified') and LF.Row(frame,'qualified')~=nil,'fixture: the Mine filter and the DPS-records filter (off until chosen) are found')

C.scenario('I1 with Sync idle each change publishes at once (unchanged)',function()
 for _,a in ipairs(ACTIONS) do
  local took=Published(a[2],30)
  C.guard(took~=nil and took<=2,'I1: '..a[1]..' publishes within two seconds while idle',took)
 end
end)

C.scenario('L1 while Sync is listening each change is answered',function()
 for _,a in ipairs(ACTIONS) do
  if C.setup(Listening(),'L1: fixture: five seconds into a listening window ('..a[1]..')') then
   local sent=#H.sent
   local left=S.ReceiveTimeLeft()
   local took=Published(a[2],90)
   print('OBSERVED','L1 '..a[1]..': '..tostring(took)..' s; receiving then='..tostring(S.IsReceiving())..'; window had '..string.format('%.0f',left)..' s left')
   C.expect(took~=nil and took<=1.5,'L1: '..a[1]..' publishes within a second and a half',took)
   C.expect(S.IsReceiving(),'L1: and Sync is still listening then ('..a[1]..')')
   C.guard(#H.sent==sent,'L1: the change sends nothing ('..a[1]..')')
   -- The mark is spent at publication, so the hold for data that arrives by
   -- itself applies again for the rest of this window.
   C.expect(H.LibraryMark()==nil,'L1: the click mark is cleared once its result is published ('..a[1]..')')
  end
 end
end)

C.scenario('L2 a click not published before the window hides is not carried over',function()
 if C.setup(Listening(),'L2: fixture: five seconds into a listening window') then
  LF.Toggle(frame,'qualified')
  local marked=H.LibraryMark()
  frame:Hide()
  C.guard(marked==true,'L2: fixture: the click set its mark',tostring(marked))
  C.expect(H.LibraryMark()==nil,'L2: hiding the window clears the mark',tostring(H.LibraryMark()))
  SlashCmdList.NEXUS('builds');H.Advance(1,.05)
 end
end)

C.finish('(Library clicks answered during a listening window; synthetic harness, native NOT RUN)')
