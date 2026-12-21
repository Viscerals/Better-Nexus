-- The stable release identity, from the real data/Release.lua, and what the
-- step from a public test series to a stable release means for update notices
-- and Sync. The stable channel is the one substitution tools/build_package.py
-- --stable makes; it is set here on the loaded source. Test numbers belong to
-- test packages only.
--  1. Identity: the stable package states the plain version everywhere.
--  2. A public test client of the previous series (1.20.0-beta.1 test.99094)
--     receives the stable client's request: it is accepted and observed, and
--     produces no hint, no notice and no saved state. Such a client learns of
--     the stable release only from outside the game.
--  3. The stable client receives old and new peers: never pushed to a test.
--  4. A stable client and a released test.9049 peer exchange a build both
--     ways over the unchanged protocol.
-- All peers are synthetic. No network, no game client; not native evidence.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local H
local function Boot(identity)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 H=dofile('tests/prototype/harness.lua')
 NexusDB=T.Profile(3,0)
 T.Load()
 Nexus.Release.buildLabel=identity.label or 'source'
 Nexus.Release.channel=identity.channel
 if identity.version then Nexus.Release.version=identity.version;Nexus.VERSION=identity.version end
 H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
end
local function Ready()
 T.Until(H,function()return Nexus.StartupStatus().state=='ready' end)
 T.Until(H,function()return Nexus.StartupStatus().syncGate=='open' end,40000)
end
local function Chat(pattern)local n=0;for _,l in ipairs(H.chat)do if l:find(pattern,1,true)then n=n+1 end end;return n end
local function Field(text,index)local n=0;for part in (text..'|'):gmatch('([^|]*)|')do n=n+1;if n==index then return part end end end
local function Request()
 SlashCmdList.NEXUS('sync')
 local text
 T.Until(H,function()for _,p in ipairs(H.sent)do local s=p.text:gsub('||','|'):gsub('^P%d+:','');if s:find('^WLRQ|')then text=s end end;return text~=nil end,4000)
 return text
end
local serial=0
local function Deliver(text,peer,version)
 serial=serial+1
 text=text:gsub('^WLRQ|[^|]+|','WLRQ|'..peer..'|'):gsub('c1%-[%w%-]+','c1-'..(7000+serial)..'-1001')
 local head=text:match('^(.*)|[^|]*$');text=head..'|'..version
 local before=Nexus.Sync.Stats().malformedRejected or 0
 H.Fire('CHAT_MSG_CHANNEL',text,peer..'-Ebonhold',nil,'1. '..Nexus.Sync.ChannelName(),nil,nil,nil,nil,Nexus.Sync.ChannelName())
 return (Nexus.Sync.Stats().malformedRejected or 0)==before
end
local function Observed(peer)
 for _,row in ipairs(Nexus.Updates.PeerObservations())do if row.source:find(peer,1,true)then return row end end
end
-- Nothing a peer said became a notice, a hint, a candidate or saved state.
local function Silent(why)
 local s=Nexus.Updates.Status()
 check(s.state=='unknown' and s.candidate==nil and s.hint==nil,why..': status stays unknown: '..s.detail)
 check(Nexus.Updates.GetCandidate()==nil and Nexus.Updates.GetVisibleNotice()==nil and Nexus.Updates.PublicTestHint()==nil,why..': no candidate, notice or hint')
 check(Chat('available:')==0 and Chat('reports a newer')==0 and Chat('UNVERIFIED')==0,why..': no update chat line')
 check(NexusDB.updateNotice==nil and NexusDB.updateAdvisory==nil and NexusDB.updateDismissed==nil,why..': nothing is saved')
 check(s.url=='https://github.com/Viscerals/Better-Nexus/releases',why..': the configured Releases page only')
 return s
end

-- 1. Identity of the real source version in each channel.
Boot({channel='stable'})
local VERSION=Nexus.Release.version
check(VERSION:match('^%d+%.%d+%.%d+$') and Nexus.Version.IsPublishedCandidate(VERSION),'the source version is a plain stable version: '..VERSION)
check(Nexus.VERSION==VERSION,'the runtime version is the release version')
do local toc;for line in io.lines('Nexus.toc')do toc=toc or line:match('^## Version:%s*(.-)%s*$') end
 check(toc==VERSION,'Nexus.toc states the same plain version: '..tostring(toc)) end
local id=Nexus.ReleaseIdentity()
check(id.channel=='stable' and id.version==VERSION and id.announce==VERSION and id.display==VERSION and id.test==nil and id.label=='source',
 'a stable package states the plain version everywhere: '..id.announce..' / '..id.display..' / '..id.channel)
check(Nexus.Updates.Preference()=='stable','a stable installation defaults to stable-only notices')
Ready()
local stableRequest=Request()
check(Field(stableRequest,6)==VERSION and Field(stableRequest,7)==nil,'the stable client announces the plain version in the existing field: '..stableRequest)
local s=Nexus.Updates.Status()
check(s.installed==VERSION and s.channel=='stable' and s.channelLabel=='stable release','status names the stable release: '..s.detail)
check(s.detail:find('Installed: '..VERSION..' (stable release).',1,true),'installed line: '..s.detail)
-- A test label cannot give a stable package a test number.
Nexus.Release.buildLabel='test.5-abcdef0'
id=Nexus.ReleaseIdentity()
check(id.channel=='stable' and id.test==nil and id.announce==VERSION and id.display==VERSION,'a stable package never states a test number')
-- Test artifacts of this version keep their test identities.
Nexus.Release.channel='public-test';id=Nexus.ReleaseIdentity()
check(id.channel=='public-test' and id.test==5 and id.announce==VERSION..'+test.5' and id.display==VERSION..' test.5','public test identity is unchanged')
Nexus.Release.channel='internal';id=Nexus.ReleaseIdentity()
check(id.channel=='internal' and id.announce==VERSION..'+internal','internal identity is unchanged')
Nexus.Release.buildLabel,Nexus.Release.channel='source','development';id=Nexus.ReleaseIdentity()
check(id.channel=='development' and id.announce==VERSION..'+dev','development identity is unchanged')
-- A prerelease version is never run as stable, whatever the channel says.
Nexus.Release.version,Nexus.Release.channel='1.20.0-beta.1','stable';id=Nexus.ReleaseIdentity()
check(id.channel=='development' and id.announce=='1.20.0-beta.1+dev','a prerelease marked stable does not announce itself as a release')
print('PASS stable identity '..VERSION)

-- 2. The previous public test series receives the stable client's request.
Boot({version='1.20.0-beta.1',label='test.99094-abcdef0',channel='public-test'});Ready()
check(Nexus.ReleaseIdentity().display=='1.20.0-beta.1 test.99094','fixture: public test.99094')
check(Deliver(stableRequest,'StablePeer',VERSION),'the stable request is accepted by the test client')
local row=Observed('StablePeer')
check(row and row.version==VERSION and row.authority=='peer-observation' and row.reported=='stable',
 'the stable version is a diagnostic observation only: '..tostring(row and row.reported))
Silent('test.99094 hears stable '..VERSION)
for i=1,40 do check(Deliver(stableRequest,'Crowd'..i,VERSION),'repeated stable report '..i..' accepted') end
Silent('test.99094 hears '..VERSION..' from many peers')
-- A test build of the new series is not placed in the old series either.
check(Deliver(stableRequest,'NewTest',VERSION..'+test.7'),'a test build of the new series is accepted')
check(Observed('NewTest').reported==nil,'and is not one of the two release shapes')
Silent('test.99094 hears '..VERSION..'+test.7')
-- Control: the same-series hint this client does show is unchanged.
check(Deliver(stableRequest,'SameSeries','1.20.0-beta.1+test.99095'),'same-series public test accepted')
local hint=Nexus.Updates.PublicTestHint()
check(hint and hint.display=='1.20.0-beta.1 test.99095' and hint.verified==false and Nexus.Updates.GetCandidate()==nil,'control: the same-series hint still works and stays unverified')
print('PASS previous public test series observes the stable release and announces nothing')

-- 3. The stable client receives old and new peers.
Boot({channel='stable'});Ready()
for peer,version in pairs({OldTest='1.20.0-beta.1+test.99094',OldPlain='1.20.0-beta.1',OldStable='1.19.5',
  SameTest=VERSION..'+test.9',EqualPeer=VERSION,Forged='999.0.0',NextBeta='1.21.0-beta.1+test.3'})do
 check(Deliver(stableRequest,peer,version),'the stable client accepts a request stating '..version)
 check(Observed(peer).version==version,'observed as stated: '..version)
 Silent('stable client hears '..version)
end
check(Observed('OldTest').reported==nil and Observed('OldStable').reported==nil and Observed('EqualPeer').reported==nil,'older and equal versions are not reported as newer')
-- Actual limit, characterized and not changed here: a hint needs the public
-- test shape X.Y.Z-<alpha|beta|rc>.<n>+test.<N>. A test package of a stable
-- version states X.Y.Z+test.<N>, which is neither release shape, so test
-- packages of this series get no hint about each other.
Boot({label='test.5-abcdef0',channel='public-test'});Ready()
check(Nexus.ReleaseIdentity().announce==VERSION..'+test.5','fixture: a public test package of this version')
check(Deliver(stableRequest,'LaterTest',VERSION..'+test.7'),'a later test of the same stable version is accepted')
check(Observed('LaterTest').reported==nil,'limit: it is not a reportable shape')
Silent('limit: public test '..VERSION..' test.5 hears test.7')
print('PASS the stable client is never notified by a peer')

-- 4. Stable client and released test.9049 peer, real packets both ways.
-- Each peer copies the globals it starts from, so none of the runtime above may remain.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
local P=dofile('tests/prototype/sync_pair_support.lua')
local A,B=P.Boot({'StableAlpha','ReleasedBeta'},5,nil,{released={false,true}})
A.e.Nexus.Release.channel='stable'
check(A.e.Nexus.ReleaseIdentity().announce==VERSION and B.e.Nexus.Release.version=='1.20.0-beta.1','fixture: stable '..VERSION..' beside released 1.20.0-beta.1: '..tostring(A.e.Nexus.ReleaseIdentity().announce)..' / '..tostring(B.e.Nexus.Release.version))
local function Requests(p)
 local out={}
 for _,packet in ipairs(P.trace)do if packet.from==p.name and packet.code=='WLRQ' then out[#out+1]=packet.text:gsub('||','|'):gsub('^P%d+:','') end end
 return out
end
local function Malformed(p)return p.e.Nexus.Sync.Stats().malformedRejected or 0 end
local badA,badB=Malformed(A),Malformed(B)
P.Advance(60)
local fromA=P.Post(A,'STABLE-TO-RELEASED')
P.Until(function()return P.Full(B,fromA)end,20000)
local fromB=P.Post(B,'RELEASED-TO-STABLE')
P.Until(function()return P.Full(A,fromB)end,20000)
A.e.SlashCmdList.NEXUS('sync');B.e.SlashCmdList.NEXUS('sync')
P.Until(function()return #Requests(A)>0 and #Requests(B)>0 end,20000)
P.Advance(30)
for _,text in ipairs(Requests(A))do check(Field(text,6)==VERSION,'the stable peer requests with the plain version: '..text) end
for _,text in ipairs(Requests(B))do check(Field(text,6)=='1.20.0-beta.1+dev','fixture: the released peer states its own version: '..text) end
check(Malformed(A)==badA and Malformed(B)==badB,'neither peer rejected a packet of the other as malformed')
local function Saw(p,version)
 for _,row in ipairs(p.e.Nexus.Updates.PeerObservations())do if row.version==version then return true end end
end
check(Saw(B,VERSION),'the released peer accepted and observed the stable version')
check(Saw(A,'1.20.0-beta.1+dev'),'the stable peer accepted and observed the released version')
check(A.e.Nexus.Updates.Status().state=='unknown' and B.e.Nexus.Updates.Status().state=='unknown','no update notice on either side')
print('MEASURE stable<->released: A requests='..#Requests(A)..' B requests='..#Requests(B)..' packets='..#P.trace)
print('PASS stable release identity checks='..checks)
