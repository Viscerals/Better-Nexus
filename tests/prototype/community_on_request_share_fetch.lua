-- Community Builds on request, two real runtimes: a sender that has not
-- loaded Community Builds shares their own build; a normal peer receives the
-- same listing with its full Echo list. Only that explicitly shared listing
-- is answered, until the Share's own expiry; nothing else inbound is read
-- and no bulk work starts. Captured packets only, no loss or latency model;
-- not native evidence.
local P=dofile('tests/prototype/sync_pair_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local SYNC_KEY='nexusSyncModeChoice'
local ROWS=20
local function Boot(mode,bare,slots,released)
 local A,B=P.Boot({'PairAlpha','PairBeta'},{ROWS,5},function(i,db)
  if i==1 then
   db.settings.communityOnDemand=true
   if mode then db.settings[SYNC_KEY]=mode end
   local echoes={}
   for j=1,12 do echoes[j]={spellId=200000+j,quality=j%4,stacks=1} end
   db.communityBuilds['own-unshared']={id='own-unshared',title='Own unshared',author='PairAlpha',
    ownerKey='pairalpha@ebonhold',ownerVerified=true,isMine=true,class='MAGE',postedAt=5,lastModified=5,
    ordinaryComplete=true,loadoutAvailable=true,echoes=echoes,lockedEchoes={},lockedComplete=true}
  end
 end,{bareSenders=bare,slots=slots and {slots,nil} or nil,released=released and {false,true} or nil})
 A.puts={}
 local put=A.e.Nexus.BuildCatalog.Put
 A.e.Nexus.BuildCatalog.Put=function(record,...) A.puts[record.id]=(A.puts[record.id] or 0)+1;return put(record,...) end
 A.requests=0
 for _,name in ipairs({'RequestSync','RequestFullLoadoutSync'}) do
  local f=A.e.Nexus.Sync[name]
  A.e.Nexus.Sync[name]=function(...) A.requests=A.requests+1;return f(...) end
 end
 return A,B
end
local function From(p,code)
 local n=0
 for _,packet in ipairs(P.trace) do if packet.from==p.name and packet.code==code then n=n+1 end end
 return n
end
-- Every listing chunk the sender sent names the shared record and no other.
local function OnlyShared(A,id)
 for _,packet in ipairs(P.trace) do
  if packet.from==A.name and packet.code=='WLRB' then
   local named=packet.text:gsub('||','|'):match('WLRB|[^|]+|([^|]+)|')
   if named~=id then return false,named end
  end
 end
 return true
end
local function NotLoaded(A,what)
 local requested,served,held=A.e.Nexus.BuildCatalog.AdmissionScopeV1()
 check(A.e.Nexus.StartupStatus().state=='deferred' and requested=='own' and held==ROWS,what..': the sender has not loaded Community Builds')
 check(A.requests==0 and From(A,'WLRQ')==0 and From(A,'WLDS')==0 and From(A,'WLD2')==0,what..': the sender made no Sync request and sent no DPS')
 check(A.e.Nexus.BuildCatalog.Get('synthetic-startup-1')==nil,what..': no other player\'s build is served by the sender')
end
local function Ask(B,id)
 -- The receiver's own request for one listing, as its client sends it.
 P.Channel(P.A,'WLLQ|'..B.name..'|'..id,B.name)
end

-- 1. Explicit own Share from a not-loaded sender reaches the peer in full.
do
 local A,B=Boot()
 check(B.e.Nexus.StartupStatus().state=='ready','fixture: the peer is an ordinary loaded session')
 NotLoaded(A,'before the Share')
 local id=P.Post(A,'ON-REQUEST-OWN-SHARE')
 P.Until(function() return P.Full(B,id) end,20000)
 local got,sent=P.Full(B,id),A.e.Nexus.BuildCatalog.Get(id)
 check(got.id==id and sent and #got.echoes==#sent.echoes,'the peer holds the same listing id with its Echo list')
 check(got.echoes[1].spellId==200001 and got.echoes[1].stacks==31 and got.title=='ON-REQUEST-OWN-SHARE','with the exact shared Echoes and title')
 P.Advance(30)
 NotLoaded(A,'after the peer received the listing')
 check(A.puts[id]==1 and From(A,'WLBI')==1,'one local save and one summary')
 check(A.e.Nexus.BuildCatalog.Count()==2,'the sender admitted nothing from the peer')
 -- Unrelated requests and unsolicited traffic get nothing.
 local chunks=From(A,'WLRB')
 Ask(B,'own-unshared');Ask(B,'synthetic-startup-1')
 B.e.Nexus.Sync.RequestSync()
 P.Advance(60)
 check(OnlyShared(A,id) and From(A,'WLRC')==0 and From(A,'WLBC')==0,'an unshared own listing and a held listing are not answered; a Sync request gets no reconciliation, only the shared listing')
 NotLoaded(A,'after unrelated requests')
 check(B.e.Nexus.BuildCatalog.Get('own-unshared')==nil,'the peer did not obtain the unshared listing')
 -- Control for the cases around it: the same hand-made request for the
 -- shared listing is answered while the Share is live.
 chunks=From(A,'WLRB')
 Ask(B,id);P.Advance(60)
 check(From(A,'WLRB')>chunks,'control: a repeated request for the shared listing is answered while the Share is live')
 NotLoaded(A,'after a repeated request')
 local codes={}
 for _,packet in ipairs(P.trace) do if packet.from==A.name then codes[packet.code]=true end end
 for code in pairs(codes) do
  check(code=='WLBI' or code=='WLLC' or code=='WLRB','the sender sent only the summary, the claim and the listing chunks: '..code)
 end
 -- The Share's own expiry ends the answers.
 local status=A.e.Nexus.Sync.GetShareStatus(id)
 A.H.now=A.H.now+3600;B.H.now=B.H.now+3600
 P.Advance(5)
 chunks=From(A,'WLRB')
 Ask(B,id);P.Advance(60)
 check(From(A,'WLRB')==chunks,'after the Share expired the same request is not answered')
 -- Load still works.
 check(A.e.Nexus.MainInternals.LoadCommunityBuildsV1()==true,'Load is accepted afterwards')
 P.Until(function()
  local s=A.e.Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='ready' and s.syncReady
 end,60000)
 check(A.e.Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil and A.e.Nexus.BuildCatalog.Get(id)~=nil,'the ordinary Load completes with the shared listing kept')
 print('PASS not-loaded sender: explicit own Share is fetched in full, nothing else is answered')
end

-- 2. Manual: the same explicit-only answer.
do
 local A,B=Boot('manual')
 check(A.e.Nexus.SyncModePolicy.Mode()=='manual','fixture: the sender\'s saved Sync mode is Manual')
 local id=P.Post(A,'ON-REQUEST-MANUAL-SHARE')
 P.Until(function() return P.Full(B,id) end,20000)
 local chunks=From(A,'WLRB')
 Ask(B,'own-unshared');P.Advance(60)
 check(OnlyShared(A,id) and From(A,'WLRC')==0,'Manual: only the shared listing is answered')
 NotLoaded(A,'Manual')
 print('PASS Manual not-loaded sender answers the shared listing only')
end

-- 3. Off: nothing leaves the sender.
do
 local A,B=Boot('off')
 check(A.e.Nexus.SyncModePolicy.Mode()=='off','fixture: the sender\'s saved Sync mode is Off')
 local sent=#A.H.sent
 A.e.Nexus.CommunityBuilds.ShowPostBuild()
 local f=A.e.NexusPostPopup
 if f and f:IsVisible() and f._postGoBtn:IsEnabled() then
  f._postTitleBox:_NexusSetRawText('ON-REQUEST-OFF-SHARE')
  f._postDescBox:_NexusSetRawText('Must not leave this client')
  f._postGoBtn:Click()
 end
 P.Advance(60)
 Ask(B,'own-unshared');P.Advance(30)
 check(#A.H.sent==sent,'Off: the sender sends nothing')
 -- The same truthful outcome an ordinary Sync Off session reports: saved
 -- locally, not sent, for the saved mode's own reason. Never a fault.
 local OFF='Sync is Off: your saved Sync mode is Off, so Nexus sends nothing. Local records are kept.'
 local status=assert(A.e.Nexus.CommunityBuilds.ShareStatus(),'Off: the Share has a status')
 check(status.localSaved==true and status.queueAdmitted==false and A.e.Nexus.BuildCatalog.Get(status.id)~=nil,'Off: the build is saved locally and not admitted for sending')
 check(status.queueReason==OFF,'Off: the reason is the own sentence of the saved mode: '..tostring(status.queueReason))
 local _,text=A.e.Nexus.CommunityBuilds.ShareStatusText(status.id)
 text=tostring(text)
 check(text:find('locally',1,true) and text:find('not sent',1,true) and text:find(OFF,1,true),'Off: the player is told saved locally, not sent, Sync is Off: '..text)
 check(not text:find('.lua',1,true) and not text:find('nil value',1,true) and not text:find('not queued',1,true),'Off: no fault text reaches the player: '..text)
 check(A.e.Nexus.StartupStatus().syncReady~=true,'Off: the transport was not started for it')
 print('PASS Off not-loaded sender sends nothing')
end
-- 4. The short sender form the 3.3.5a client gives channel and addon events.
do
 local A,B=Boot(nil,true)
 local id=P.Post(A,'ON-REQUEST-BARE-SHARE')
 P.Until(function() return P.Full(B,id) end,20000)
 check(P.Full(B,id).echoes[1].stacks==31,'bare senders: the peer holds the full listing')
 local chunks=From(A,'WLRB')
 Ask(B,'own-unshared');P.Advance(60)
 check(OnlyShared(A,id) and From(A,'WLRC')==0 and From(A,'WLBC')==0,'bare senders: only the shared listing is answered, with no reconciliation')
 check(B.e.Nexus.BuildCatalog.Get('own-unshared')==nil,'bare senders: the peer did not obtain the unshared listing')
 print('MEASURE bare senders: listing chunks sent within the Share window='..From(A,'WLRB'))
 NotLoaded(A,'bare senders')
 print('PASS bare sender form')
end
-- 5. Locked targets: the ordinary locked-role wire. The peer advertises its
-- capability, and the not-loaded sender's answer carries the exact ordinary
-- and locked targets, with the qualified and with the short sender name.
local function Key(rows)
 local t={}
 for _,r in ipairs(rows or {}) do t[#t+1]=string.format('%d:%d:%d',r.spellId or r.id,r.quality or 0,r.stacks or r.count or 1) end
 table.sort(t);return table.concat(t,',')
end
local MIXED={[102]={name='NEXUS-TEST-PairAlpha',verified=false,echoes={
 {spellId=200001,quality=1,stacks=30},{spellId=200002,quality=2,stacks=1},
 {spellId=200085,quality=1,stacks=1,locked=true},{spellId=200086,quality=2,stacks=1,locked=true}}}}
local ORDINARY,LOCKED='200001:1:30,200002:2:1','200085:1:1,200086:2:1'
for _,bare in ipairs({false,true}) do
 local tag=bare and 'short sender name' or 'qualified sender name'
 local A,B=Boot(nil,bare,MIXED)
 local id=P.Post(A,'ON-REQUEST-LOCKED-SHARE')
 P.Until(function() return A.e.Nexus.BuildCatalog.Get(id)~=nil end)
 local mine=A.e.Nexus.BuildCatalog.Get(id)
 check(Key(mine.echoes)==ORDINARY and Key(mine.lockedEchoes)==LOCKED,tag..': fixture: the sender record keeps both roles: '..Key(mine.echoes)..' / '..Key(mine.lockedEchoes))
 P.Until(function() return P.Full(B,id) end,20000)
 local got=B.e.Nexus.BuildCatalog.Get(id)
 check(Key(got.echoes)==ORDINARY,tag..': the ordinary targets arrive: '..Key(got.echoes))
 check(Key(got.lockedEchoes)==LOCKED and got.lockedAuthorityProven==true,tag..': the locked targets arrive as known: '..Key(got.lockedEchoes))
 check(From(B,'WLCP')>=1,tag..': fixture: the peer advertised its capability')
 check(OnlyShared(A,id),tag..': only the shared listing was sent')
 NotLoaded(A,tag)
 print('PASS locked targets, '..tag)
end
-- 6. A peer that was online before the Share. It stated its capability when
-- the not-loaded sender had no transport, and it states it again only next
-- to a request and not sooner than its own spacing. The sender states the
-- existing capability notice once, ahead of the summary of a Share with
-- locked targets, so the peer's request for the listing restates its own.
-- 30 seconds of idle time with the short name form (the peer asks with its
-- whole-state request), 300 seconds with the qualified form (the peer asks
-- for the one listing).
local function Sequence(p)
 local codes={}
 for _,packet in ipairs(P.trace) do if packet.from==p.name then codes[#codes+1]=packet.code end end
 return table.concat(codes,' ')
end
for _,case in ipairs({{bare=true,idle=30},{bare=false,idle=300}}) do
 local tag=(case.bare and 'short' or 'qualified')..' sender name, peer online '..case.idle..' s before the Share'
 local A,B=Boot(nil,case.bare,MIXED)
 P.Advance(case.idle)
 check(From(B,'WLCP')==1,tag..': fixture: the peer stated its capability before the Share, once')
 check(#A.H.sent==0 and A.e.Nexus.StartupStatus().syncReady~=true,tag..': fixture: the sender had no transport then and sent nothing')
 local id=P.Post(A,'ON-REQUEST-LATE-CAPABILITY')
 P.Until(function() return P.Full(B,id) end,20000)
 -- Inside the Share's own 120 second window.
 pcall(P.Until,function() local r=B.e.Nexus.BuildCatalog.Get(id);return r and #(r.lockedEchoes or {})==2 end,2400)
 local got=B.e.Nexus.BuildCatalog.Get(id)
 check(Key(got.echoes)==ORDINARY,tag..': the ordinary targets arrive: '..Key(got.echoes))
 check(Key(got.lockedEchoes)==LOCKED and got.lockedAuthorityProven==true,tag..': the locked targets arrive as known: '..Key(got.lockedEchoes)..' | sender sent '..Sequence(A)..' | peer sent '..Sequence(B))
 P.Advance(150)
 check(From(A,'WLCP')==1 and From(A,'WLBI')==1,tag..': one capability notice and one summary: '..Sequence(A))
 check(Sequence(A):match('^WLCP WLBI'),tag..': the notice precedes the summary: '..Sequence(A))
 check(From(B,'WLCP')==2,tag..': the peer restated its capability once: '..Sequence(B))
 for code in Sequence(A):gmatch('%S+') do
  check(code=='WLCP' or code=='WLBI' or code=='WLLC' or code=='WLRB',tag..': the sender sent only the notice, the summary, the claim and the listing chunks: '..code)
 end
 check(OnlyShared(A,id),tag..': only the shared listing was sent')
 NotLoaded(A,tag)
 print('MEASURE '..tag..': sender sent '..Sequence(A)..' | peer sent '..Sequence(B))
 print('PASS delayed capability, '..tag)
end
-- 7. The notice is for locked targets only, follows the saved mode, and is
-- harmless to a released peer.
do
 -- Manual: stated with the explicit Share, like its summary.
 local A,B=Boot('manual',false,MIXED)
 P.Advance(300)
 local id=P.Post(A,'ON-REQUEST-MANUAL-LATE')
 P.Until(function() return P.Full(B,id) end,20000)
 pcall(P.Until,function() local r=B.e.Nexus.BuildCatalog.Get(id);return r and #(r.lockedEchoes or {})==2 end,2400)
 check(Key(B.e.Nexus.BuildCatalog.Get(id).lockedEchoes)==LOCKED,'Manual: the locked targets arrive: '..Sequence(A))
 check(From(A,'WLCP')==1 and OnlyShared(A,id),'Manual: one notice, only the shared listing')
 NotLoaded(A,'Manual, delayed capability')
 -- Off: no transport, no notice.
 A,B=Boot('off',false,MIXED)
 P.Advance(60)
 A.e.Nexus.CommunityBuilds.ShowPostBuild()
 local f=A.e.NexusPostPopup
 f._postTitleBox:_NexusSetRawText('ON-REQUEST-OFF-LOCKED');f._postGoBtn:Click()
 P.Advance(120)
 check(#A.H.sent==0 and A.e.Nexus.StartupStatus().syncReady~=true,'Off: a Share with locked targets starts no transport and sends nothing')
 -- A released (test.9049) peer drops the unknown code and stores the
 -- ordinary targets with unknown roles, exactly as before.
 A,B=Boot(nil,false,MIXED,true)
 P.Advance(60)
 check(From(B,'WLCP')==0,'released peer: fixture: it states no capability')
 id=P.Post(A,'ON-REQUEST-RELEASED-PEER')
 P.Until(function() return P.Full(B,id) end,20000)
 P.Advance(150)
 local got=B.e.Nexus.BuildCatalog.Get(id)
 check(Key(got.echoes)==ORDINARY and #(got.lockedEchoes or {})==0 and got.lockedAuthorityProven~=true,'released peer: ordinary targets, locked roles unknown: '..Key(got.echoes))
 check(From(A,'WLCP')==1 and From(A,'WLBI')==1 and From(B,'WLCP')==0,'released peer: one notice, one summary, no capability back: '..Sequence(A))
 check(OnlyShared(A,id),'released peer: only the shared listing was sent')
 NotLoaded(A,'released peer')
 print('MEASURE released peer: sender sent '..Sequence(A)..' | peer sent '..Sequence(B))
 print('PASS Manual, Off and a released peer with the capability notice')
end
print('PASS Community Builds on request Share fetch checks='..checks)
