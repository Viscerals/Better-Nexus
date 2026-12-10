-- A requested build reaches a peer whose sender name is short (audits of
-- test.9906). After the addon handshake the transport chose a route per
-- packet by size: the full chunks of a build took the channel and its short
-- final chunk fitted the addon limit and went by whisper. The receiver saw
-- one transfer under two sender authorities and dropped it; the responder
-- sent it again on each pass and nothing was stored. Only DPS responses were
-- pinned to one route. A build response to a short requester now keeps the
-- channel for every chunk, bound as narrowly as the DPS pin.
-- Two production runtimes joined by the pair bridge in its short-sender mode
-- (sync_pair_support opts.bareSenders); synthetic services, not native.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local P=dofile('tests/prototype/sync_pair_support.lua')

-- One shared build of `count` Echoes, requested by B from A. Returns what B
-- stored and how A's build chunks travelled.
local function Transfer(label,opts)
 local echoes={}
 for i=1,opts.count do echoes[i]={spellId=200000+i,quality=i%4,stacks=1} end
 local A,B=P.Boot({'RouteAlpha','RouteBeta'},5,nil,{bareSenders=opts.bare,slots={
  {[102]={name='NEXUS-TEST-RouteAlpha',verified=false,echoes=echoes}},
  {[102]={name='NEXUS-TEST-RouteBeta',verified=false,echoes={{spellId=200001,quality=1,stacks=3}}}},
 }})
 if not opts.addonApi then A.e.SendAddonMessage=nil;B.e.SendAddonMessage=nil end
 local S=B.e.Nexus.Sync
 local seen={channel=0,addon=0,chunks=0}
 local malformed=(S.Stats().malformedRejected or 0)
 local buildRejects=0
 local last
 local function Settle()
  if not last then return end
  buildRejects=buildRejects+((S.Stats().malformedRejected or 0)-last);last=nil
 end
 P.before=function(p,q,code)
  Settle()
  if p~=A or q~=B or code~='WLRB' then return end
  local packet=p.H.sent[p.cursor]
  seen[packet.route=='addon' and 'addon' or 'channel']=seen[packet.route=='addon' and 'addon' or 'channel']+1
  local _,total=packet.text:gsub('||','|'):match('|(%d+)/(%d+)|')
  seen.chunks=math.max(seen.chunks,tonumber(total) or 0)
  last=S.Stats().malformedRejected or 0
 end
 local id=P.Post(A,'NEXUS-ROUTE-'..label)
 P.Advance(60)
 B.T.Until(B.H,function()return P.Ready(B)end)
 B.e.SlashCmdList.NEXUS('sync')
 P.Advance(150)
 Settle();P.before=nil
 local row=B.e.Nexus.BuildCatalog.Get(id)
 return {row=row,full=P.Full(B,id),seen=seen,buildRejects=buildRejects}
end

-- 1. Short sender names, addon handshake completed, a build of several
-- chunks: stored whole and owner-verified, every chunk on the channel.
do
 local r=Transfer('bare-handshake',{bare=true,addonApi=true,count=60})
 check(r.seen.chunks>=2,'1: SETUP: the build needs several chunks: '..r.seen.chunks)
 check(r.full~=nil and r.row and r.row.ownerVerified==true,
  '1: the requested build is stored whole and owner-verified: row='..tostring(r.row~=nil)..' full='..tostring(r.full~=nil))
 check(r.seen.addon==0 and r.seen.channel>=r.seen.chunks,'1: every build chunk took the channel: channel='..r.seen.channel..' addon='..r.seen.addon)
 check(r.buildRejects==0,'1: the receiver refused no build chunk: '..r.buildRejects)
end

-- 2. The same with the largest ordinary build (79 Echoes).
do
 local r=Transfer('bare-handshake-large',{bare=true,addonApi=true,count=79})
 check(r.full~=nil and r.row and r.row.ownerVerified==true,'2: the larger build is stored whole and owner-verified')
 check(r.seen.addon==0 and r.buildRejects==0,'2: no chunk left the channel and none was refused: addon='..r.seen.addon..' refused='..r.buildRejects)
end

-- 3. Control: short names without the addon API (no handshake) stored the
-- build before and still do.
do
 local r=Transfer('bare-no-addon',{bare=true,addonApi=false,count=60})
 check(r.full~=nil and r.row and r.row.ownerVerified==true and r.seen.addon==0,'3: without the addon API the build is stored from the channel')
end

-- 4. Control: realm-qualified names with the handshake stored the build
-- before and still do; their negotiated route is not changed here.
do
 local r=Transfer('qualified-handshake',{bare=false,addonApi=true,count=60})
 check(r.full~=nil and r.row and r.row.ownerVerified==true,'4: with qualified names the build is stored')
 check(r.buildRejects==0,'4: and no chunk is refused')
end

-- 5. Route-only controls on the real wire owner after a real HELLO and a
-- bounded ACK: the pin is for a build response to a short requester whose
-- packet names the transfer its metadata describes, and nothing else.
do
 local O=dofile('tests/prototype/offline_peer_dps_support.lua').Boot(false)
 local W=O.W
 O.Negotiate('Recipient');O.Negotiate('Recipient-OtherRealm')
 local chunk='WLRB|Origin|build-1|1700000000|2/2|YQ=='
 local function metadata(changes)
  local m={requester='Recipient',requestId='c1-route',transferId='build-1',buildId='build-1',queueClass='bulk'}
  for k,v in pairs(changes or {}) do m[k]=v end;return m
 end
 local function route(text,m,wanted,why)
  O.Refill();local before=#O.H.sent
  local ok,selected=W.SendPacket(text,m,1)
  check(ok and selected==wanted and #O.H.sent==before+1,'5: '..why..': '..tostring(selected))
  local sent=O.H.sent[#O.H.sent]
  check(sent.text:gsub('||','|'):gsub('^P7:','')==text,'5: the route changes no payload bytes ('..why..')')
 end
 route(chunk,metadata(),'legacy','a short final build chunk to a short requester keeps the channel')
 route(chunk:gsub('2/2','1/1'),metadata(),'legacy','a one-chunk build to a short requester keeps the channel')
 route(chunk,metadata({requester='Recipient-OtherRealm'}),'addon','a qualified requester keeps its negotiated addon route')
 route(chunk,metadata({transferId='other'}),'addon','a packet that does not name the described transfer is not pinned')
 route(chunk,metadata({buildId='other'}),'addon','metadata that describes another build is not pinned')
 route(chunk,metadata({transferId=''}),'addon','metadata without a transfer is not pinned')
 route('WLBI|Origin|build-1|1700000000|YQ==',metadata(),'addon','a summary is not a build chunk and is not pinned')
 route('WLRC|Origin|Recipient|c1-route|0|0',metadata({transferId='response-claim:Recipient:c1-route',buildId=nil,queueClass='claim'}),
  'addon','a claim is not pinned by this rule')
end
print('PASS sync build bare requester route: '..checks..' checks')
