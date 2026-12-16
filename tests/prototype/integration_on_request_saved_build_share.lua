-- Private integration 2026-12-15: Community Builds on request together with
-- the Saved Build Share (one source-bound listing). A sender that has not
-- loaded Community Builds shares a Saved Build through the Share form and its
-- confirmation. Two real runtimes for the listing, one for the DPS seam.
-- Captured packets only, no loss or latency model; not native evidence.
local Pair=dofile('tests/prototype/sync_pair_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local DIALOG='NEXUS_SHARE_SAVED_BUILD'
local ROWS=20
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local function E(id,stacks) return {spellId=id,quality=(id-200000)%4,stacks=stacks} end
local function Slots()
 return {[1]={name='First',verified=true,echoes={E(200001,30),E(200002,1)}},
  [102]={name='Plan',verified=false,echoes={E(200003,31)}}}
end
-- The stock harness lists the Sync channel as joined from the start. Here it
-- is listed only after a real join call, so a join is counted.
local function Count(A)
 A.joins,A.inits=0,0
 local joined
 A.e.GetChannelList=function() if joined then return 1,joined end end
 local join=function(name) A.joins=A.joins+1;joined=name end
 A.e.JoinTemporaryChannel,A.e.JoinChannelByName=join,join
 local init=A.e.Nexus.Sync.Init
 A.e.Nexus.Sync.Init=function(...) A.inits=A.inits+1;return init(...) end
end
local function Boot(mode,bare)
 local A,B=Pair.Boot({'SharePeer','OtherPeer'},{ROWS,5},function(i,db)
  if i==1 then
   db.settings.communityOnDemand=true
   if mode then db.settings.nexusSyncModeChoice=mode end
  end
 end,{slots={[1]=Slots()},bareSenders=bare})
 Count(A)
 return A,B
end
local function From(p,code)
 local n=0
 for _,packet in ipairs(Pair.trace) do if packet.from==p.name and packet.code==code then n=n+1 end end
 return n
end
local function Sequence(p)
 local codes={}
 for _,packet in ipairs(Pair.trace) do if packet.from==p.name then codes[#codes+1]=packet.code end end
 return table.concat(codes,' ')
end
local function Quiet(A,what)
 check(A.inits==0 and A.joins==0 and #A.H.sent==0,what..': no transport start, channel join or send (starts '..A.inits..', joins '..A.joins..', sent '..#A.H.sent..')')
end
local function NotLoaded(A,what)
 local requested,_,held=A.e.Nexus.BuildCatalog.AdmissionScopeV1()
 check(A.e.Nexus.StartupStatus().state=='deferred' and requested=='own' and held==ROWS,what..': the sender has not loaded Community Builds')
 check(A.e.Nexus.BuildCatalog.Get('synthetic-startup-1')==nil,what..': no other player\'s build is served by the sender')
end
-- Every listing chunk the sender sent names the shared record and no other;
-- nothing of DPS, reconciliation or a request left the sender.
local function OnlyShared(A,id,what)
 for _,packet in ipairs(Pair.trace) do
  if packet.from==A.name then
   local code=packet.code
   check(code=='WLCP' or code=='WLBI' or code=='WLLC' or code=='WLRB',what..': the sender sent only the notice, the summary, the claim and the listing chunks: '..code)
   if code=='WLRB' then
    local named=packet.text:gsub('||','|'):match('WLRB|[^|]+|([^|]+)|')
    check(named==id,what..': a listing chunk names '..tostring(named))
   end
  end
 end
end
local function Pick(P,button,label)
 button:Click()
 for _,f in ipairs(P.H.frames) do
  if f.kind=='Button' and f:IsVisible() then
   for _,region in ipairs({f:GetRegions()}) do
    if region.GetText and V.Plain(region:GetText() or ''):find(label,1,true) then f:Click();return true end
   end
  end
 end
 error('missing menu choice '..label)
end
local function Form(A)
 A.e.Nexus.CommunityBuilds.ShowPostBuild()
 return assert(A.e.NexusPostPopup,'the Share form opens')
end
local function Click(A,f)
 A.H.popup=nil
 f._postGoBtn:Click()
 local p=A.H.popup
 return p and p.which==DIALOG and p or nil
end
local function Cancel(A,p)
 local d=A.e.StaticPopupDialogs[DIALOG]
 if d.OnCancel then d.OnCancel(p.frame,p.data) end
 if d.OnHide then d.OnHide(p.frame) end
 A.H.popup=nil
end
local function Mirror(A,slot)
 local bundle=A.e.NexusDB.authorityBundle and A.e.NexusDB.authorityBundle.communityBuilds or A.e.NexusDB.communityBuilds or {}
 for id,row in pairs(bundle) do
  if type(row)=='table' and row.importedSavedBuild and row.serverSlot==slot then return A.e.Nexus.BuildCatalog.Get(id) end
 end
end
local function Key(rows)
 local t={}
 for _,r in ipairs(rows or {}) do t[#t+1]=string.format('%d:%d',r.spellId or r.id,r.stacks or r.count or 1) end
 table.sort(t);return table.concat(t,',')
end
local function Change(A,echoes)
 A.H.perks.serverBuildSlots[1].echoes=echoes
 A.H.Notify();A.e.Nexus.GameAdapter.Poll()
end
local function PeerRows(B,author)
 local n=0
 for _,row in pairs(B.e.Nexus.CommunityBuilds.Builds()) do if row.author==author then n=n+1 end end
 return n
end

-- 1. Nothing before consent; one listing; the same ID and public words
-- through an Echo change and through a reload.
do
 local A,B=Boot()
 NotLoaded(A,'boot');Quiet(A,'boot')
 local f=Form(A)
 Quiet(A,'opening the Share form')
 Pair.Advance(20);Quiet(A,'the open form, 20 seconds later')
 Pick(A,f._postWishlistBtn,'[Saved Build] First')
 f._postTitleBox:_NexusSetRawText('Public title');f._postDescBox:_NexusSetRawText('Public description')
 local p=assert(Click(A,f),'the Saved Build confirmation is shown')
 Quiet(A,'the confirmation shown')
 Cancel(A,p);Pair.Advance(30)
 check(Mirror(A,1)==nil,'a cancelled confirmation saves nothing')
 Quiet(A,'a cancelled confirmation')
 -- A confirmation accepted after its source changed is refused.
 p=assert(Click(A,f))
 Change(A,{E(200001,30),E(200002,1),E(200006,1)})
 A.H.AcceptPopup();Pair.Advance(30)
 check(Mirror(A,1)==nil and f:IsShown() and V.Plain(f._shareStatus:GetText() or ''):find('share source changed',1,true),'a stale confirmation is refused: '..tostring(f._shareStatus:GetText()))
 Quiet(A,'a refused stale confirmation')
 check(PeerRows(B,'SharePeer')==0,'the peer holds nothing before consent')
 -- Consent.
 Pick(A,f._postWishlistBtn,'[Saved Build] First')
 f._postTitleBox:_NexusSetRawText('Public title');f._postDescBox:_NexusSetRawText('Public description')
 p=assert(Click(A,f),'a confirmation for the current source: '..tostring(f._shareStatus:GetText()))
 A.H.AcceptPopup()
 Pair.Until(function() local m=Mirror(A,1);return m and m.publishedBuildId end,20000)
 local id=Mirror(A,1).publishedBuildId
 Pair.Until(function() return Pair.Full(B,id) end,20000)
 Pair.Advance(30)
 check(A.inits==1 and A.joins==1,'the accepted Share starts the transport and joins once ('..A.inits..', '..A.joins..')')
 local got=B.e.Nexus.BuildCatalog.Get(id)
 check(got.title=='Public title' and got.description=='Public description' and Key(got.echoes)=='200001:30,200002:1,200006:1','the peer holds the listing with its public words and Echoes: '..Key(got.echoes))
 check(PeerRows(B,'SharePeer')==1 and From(A,'WLBI')==1,'one listing, one summary')
 NotLoaded(A,'after the Share');OnlyShared(A,id,'after the Share')
 -- An Echo change in the same session: the same listing, the same words.
 Change(A,{E(200001,30),E(200007,1)});Pair.Advance(5)
 f=Form(A);Pick(A,f._postWishlistBtn,'[Saved Build] First')
 check(f._postTitleBox:GetText()=='Public title' and f._postDescBox:GetText()=='Public description','the form shows the listing\'s public words again')
 p=assert(Click(A,f),'the update confirmation: '..tostring(f._shareStatus:GetText()))
 local old=A.e.Nexus.BuildCatalog.Get(id).lastModified
 A.H.AcceptPopup()
 Pair.Until(function() return A.e.Nexus.BuildCatalog.Get(id).lastModified>old end,20000)
 Pair.Until(function() local r=Pair.Full(B,id);return r and Key(r.echoes)=='200001:30,200007:1' end,20000)
 Pair.Advance(30)
 got=B.e.Nexus.BuildCatalog.Get(id)
 check(Mirror(A,1).publishedBuildId==id and PeerRows(B,'SharePeer')==1,'the Echo change updates the same listing')
 check(got.title=='Public title' and got.description=='Public description','the public words are unchanged at the peer')
 check(A.inits==1 and A.joins==1,'no second transport start or join')
 NotLoaded(A,'after the Echo change');OnlyShared(A,id,'after the Echo change')
 -- A reload: still not loaded, nothing started, and the same listing again.
 A=Pair.Rejoin(1);Count(A)
 NotLoaded(A,'after a reload')
 check(A.inits==0 and A.joins==0 and #A.H.sent==0,'a reload starts no transport and sends nothing')
 check(Mirror(A,1).publishedBuildId==id,'the Saved Build keeps its listing over the reload')
 Change(A,{E(200001,30),E(200008,1)});Pair.Advance(5)
 check(A.inits==0 and #A.H.sent==0,'an Echo change alone starts nothing')
 f=Form(A);Pick(A,f._postWishlistBtn,'[Saved Build] First')
 p=assert(Click(A,f),'the update confirmation after a reload: '..tostring(f._shareStatus:GetText()))
 old=A.e.Nexus.BuildCatalog.Get(id).lastModified
 A.H.AcceptPopup()
 Pair.Until(function() return A.e.Nexus.BuildCatalog.Get(id).lastModified>old end,20000)
 Pair.Until(function() local r=Pair.Full(B,id);return r and Key(r.echoes)=='200001:30,200008:1' end,20000)
 Pair.Advance(60)
 got=B.e.Nexus.BuildCatalog.Get(id)
 check(Mirror(A,1).publishedBuildId==id and PeerRows(B,'SharePeer')==1 and got.title=='Public title' and got.description=='Public description','after the reload the same listing is updated with its public words')
 check(A.inits==1 and A.joins==1,'the Share after the reload starts the transport once')
 NotLoaded(A,'after the reload update');OnlyShared(A,id,'after the reload update')
 check(From(A,'WLDS')==0 and From(A,'WLD2')==0 and From(A,'WLRQ')==0,'no DPS and no request left the sender')
 print('PASS not-loaded Saved Build Share: nothing before consent, one listing kept through an Echo change and a reload')
end

-- 2. Sync Off: saved locally, nothing started, nothing sent.
do
 local A,B=Boot('off')
 local f=Form(A)
 Pick(A,f._postWishlistBtn,'[Saved Build] First')
 f._postTitleBox:_NexusSetRawText('Off title');f._postDescBox:_NexusSetRawText('Off description')
 local p=assert(Click(A,f),'Off: the confirmation is shown')
 A.H.AcceptPopup()
 Pair.Until(function() local m=Mirror(A,1);return m and m.publishedBuildId end,20000)
 Pair.Advance(120)
 local id=Mirror(A,1).publishedBuildId
 check(A.e.Nexus.BuildCatalog.Get(id).title=='Off title','Off: the listing is saved locally')
 Quiet(A,'Off, after an accepted Share')
 check(PeerRows(B,'SharePeer')==0,'Off: the peer holds nothing')
 local status=A.e.Nexus.Sync.GetShareStatus(id)
 check(status and status.outcome=='rejected' and tostring(status.reason):find('Sync is Off',1,true),'Off: the Share is refused for the saved mode: '..tostring(status and status.reason))
 NotLoaded(A,'Off')
 print('PASS Sync Off Saved Build Share stays local')
end

-- 3. Locked Echoes reach a peer that was online before the Share, with the
-- short name form after 30 seconds and the qualified form after 300.
for _,case in ipairs({{bare=true,idle=30},{bare=false,idle=300}}) do
 local tag=(case.bare and 'short' or 'qualified')..' sender name, peer online '..case.idle..' s before the Share'
 local A,B=Boot(nil,case.bare)
 local rows,ordinary,locked={}, {}, {}
 for i=1,85 do
  local id=210000+i
  A.H.AddEcho(id,'Echo '..i,2,5);B.H.AddEcho(id,'Echo '..i,2,5)
  rows[i]={spellId=id,stacks=1,quality=2,locked=false}
  if i>79 then A.H.locked[#A.H.locked+1]={spellId=id,stacks=1};locked[#locked+1]={spellId=id,stacks=1}
  else ordinary[#ordinary+1]={spellId=id,stacks=1} end
 end
 A.H.perks.serverBuildSlots[1].echoes=rows
 A.H.perks.serverActiveSlot=1
 A.H.Notify();A.e.Nexus.GameAdapter.Poll();Pair.Advance(case.idle)
 check(From(B,'WLCP')==1,tag..': fixture: the peer stated its capability before the Share, once')
 Quiet(A,tag..': before the Share')
 local f=Form(A)
 Pick(A,f._postWishlistBtn,'[Saved Build] First')
 f._postTitleBox:_NexusSetRawText('Locked title')
 local p=assert(Click(A,f),tag..': the confirmation is shown: '..tostring(f._shareStatus:GetText()))
 A.H.AcceptPopup()
 Pair.Until(function() local m=Mirror(A,1);return m and m.publishedBuildId end,20000)
 local id=Mirror(A,1).publishedBuildId
 Pair.Until(function() return Pair.Full(B,id) end,40000)
 pcall(Pair.Until,function() local r=B.e.Nexus.BuildCatalog.Get(id);return r and #(r.lockedEchoes or {})==6 end,2400)
 local got=B.e.Nexus.BuildCatalog.Get(id)
 check(Key(got.echoes)==Key(ordinary),tag..': the 79 ordinary Echoes arrive')
 check(Key(got.lockedEchoes)==Key(locked) and got.lockedAuthorityProven==true,tag..': the 6 locked Echoes arrive as known: '..Key(got.lockedEchoes)..' | sender sent '..Sequence(A):sub(1,80)..' | peer sent '..Sequence(B))
 Pair.Advance(150)
 check(From(A,'WLCP')==1 and From(A,'WLBI')==1 and Sequence(A):match('^WLCP WLBI'),tag..': one notice, then one summary')
 NotLoaded(A,tag);OnlyShared(A,id,tag)
 print('PASS locked Saved Build Share, '..tag)
end

-- 4. The DPS seam, one runtime: an own record, a Saved Build Share, a
-- stronger record linked to the listing, an update, then the explicit Load.
-- No DPS record is handed to Sync before or after the Load.
do
 local T=dofile('tests/prototype/startup_support.lua')
 local ordinary,permanent={},{}
 for i=1,79 do ordinary[#ordinary+1]={spellId=300000+i,quality=2,stacks=1} end
 for i=1,6 do permanent[#permanent+1]={spellId=310000+i,quality=3,stacks=1} end
 local db=T.Profile(30,0)
 db.settings.communityOnDemand=true
 db.personalBest,db.buildBest={},{}
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua')
 for _,e in ipairs(ordinary) do H.AddEcho(e.spellId,'Echo '..e.spellId,e.quality,4,e.spellId) end
 for _,e in ipairs(permanent) do H.AddEcho(e.spellId,'Locked '..e.spellId,e.quality,1,e.spellId) end
 NexusDB=H.Clone(db)
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function() local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='deferred' end)
 local D=Nexus.DpsCapture
 local realUnitName=UnitName
 UnitName=function(unit) if unit=='target' then return 'Training Dummy' end;return realUnitName(unit) end
 UnitExists=function(unit) return unit=='target' end
 local combat={total=100000}
 function combat:GetActor() return {total=self.total,Tempo=function() return 10 end} end
 function combat:GetCombatTime() return 10 end
 Details={GetCurrentCombat=function() return combat end}
 DETAILS_ATTRIBUTE_DAMAGE=1
 local granted,locked,echoes={},{},{}
 for _,e in ipairs(ordinary) do granted[H.names[e.spellId]]={{spellId=e.spellId,quality=e.quality}} end
 H.granted=granted
 for _,e in ipairs(permanent) do locked[#locked+1]={spellId=e.spellId,stacks=1} end
 H.locked=locked
 for _,e in ipairs(ordinary) do echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=1,locked=false} end
 for _,e in ipairs(permanent) do echoes[#echoes+1]={spellId=e.spellId,quality=e.quality,stacks=1,locked=true} end
 H.perks.serverBuildSlots={[1]={name='Saved',verified=true,echoes=echoes}}
 H.perks.serverActiveSlot=1
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(2)
 local dpsCalls,bestCalls=0,0
 local record=Nexus.Sync.BroadcastDpsRecord
 Nexus.Sync.BroadcastDpsRecord=function(...) dpsCalls=dpsCalls+1;return record(...) end
 local best=D.BroadcastBestForBuild
 D.BroadcastBestForBuild=function(...) bestCalls=bestCalls+1;return best(...) end
 local function Dps()
  local n=0
  for i=1,#H.sent do
   local code=tostring(H.sent[i].text):gsub('||','|'):match('^([^|]+)'):gsub('^P%d+:','')
   if code=='WLDS' or code=='WLD2' then n=n+1 end
  end
  return n
 end
 local function NoDps(what)
  check(dpsCalls==0 and bestCalls==0 and Dps()==0,what..': no DPS record is handed to Sync or sent (records '..dpsCalls..', linked hand-offs '..bestCalls..', packets '..Dps()..')')
 end
 local function Fight(total)
  combat.total=total
  H.Fire('PLAYER_REGEN_DISABLED');H.Advance(35,.05);H.Fire('PLAYER_REGEN_ENABLED');H.Advance(5,.05)
 end
 local function Share(title)
  Nexus.CommunityBuilds.ShowPostBuild()
  local f=assert(NexusPostPopup)
  local P={H=H}
  Pick(P,f._postWishlistBtn,'[Saved Build] Saved')
  if title then f._postTitleBox:_NexusSetRawText(title) end
  H.popup=nil
  f._postGoBtn:Click()
  assert(H.popup and H.popup.which==DIALOG,'the Saved Build confirmation is shown: '..tostring(f._shareStatus:GetText()))
  H.AcceptPopup();H.Advance(40,.05)
 end
 Fight(100000)
 check(D.GetCurrentPersonalBest('dummy').dps==10000,'fixture: an own record before the Share')
 NoDps('after an own record')
 Share('DPS seam')
 local sent=#H.sent
 check(sent>0,'the Share was sent')
 NoDps('after the Saved Build Share')
 Fight(200000)
 check(D.GetCurrentPersonalBest('dummy').dps==20000,'a stronger own record is kept locally')
 NoDps('after a stronger record linked to the listing')
 Share(nil)
 H.Advance(120)
 NoDps('after the listing update')
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==true,'the explicit Load is accepted')
 T.Until(H,function() local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='ready' and s.syncReady end,60000)
 H.Advance(120)
 check(dpsCalls==0 and Dps()==0,'after the explicit Load: no DPS record queued earlier is sent (records '..dpsCalls..', packets '..Dps()..')')
 H.Fire('PLAYER_LOGOUT')
 local saved=NexusDB.authorityBundle and NexusDB.authorityBundle.dpsCapture or NexusDB
 local key=D.GetCurrentEchoKey()
 check(type(saved.personalBest[key])=='table' and saved.personalBest[key].dummy and saved.personalBest[key].dummy.dps==20000,'the own record is saved')
 print('PASS no DPS hand-off from a not-loaded Saved Build Share, before or after Load')
end
print('PASS integration: Community Builds on request with the Saved Build Share checks='..checks)
