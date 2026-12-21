-- Automatic Share of a record page needs both recorded DPS (Te, 2026-12-15):
-- this client offers its own automatic Record Loadout page unasked only when
-- its Training Dummy and its Lich King character best are both recorded on
-- that exact page: the same verified owner, page, ordinary Echoes and locked
-- Echoes. With no record or one record the page is saved and stays on this
-- client (autoShareHeld) through capture, a relog, the catalog's Sync delta,
-- a request by ID, a peer's state request and a Sync Now, until the pair
-- exists or the player shares that exact loadout. The record waits with its
-- page: a DPS record (WLD2) carries its whole Echo list, and a receiver
-- builds the same page from it (shown here with a second client that is fed
-- this client's packets). A held record is not in the DPS digest. The
-- capture, the local record, the local page, an explicit Share Build with no
-- record, a row saved before this rule, Off and Community Builds on request
-- keep their behaviour.
-- Real boot, real combat events with a fake Details! combat, the real Sync
-- transport into the harness wire log, the real inbound path for the peer's
-- request and for the receiver. Synthetic data; host only.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) if not v then error(m,2) end;checks=checks+1 end
-- Each loadout holds 31 ordinary copies: the least a build is shared with
-- (community_share_minimum).
local function Ids(first) local ids={};for i=0,30 do ids[#ids+1]=first+i end;return ids end
local SETS={X=Ids(300001),Y=Ids(300101),Z=Ids(300201)}
local LOCKED={L1={310001},L2={310002}}
local H,A,D,S,P,CB,BC
local combat={total=0}
function combat:GetActor() return {total=self.total,Tempo=function() return 40 end} end
function combat:GetCombatTime() return 40 end
local target='Training Dummy'

local function Use(set,locked)
 local granted,echoes,permanent={},{},{}
 for _,id in ipairs(SETS[set]) do
  granted[H.names[id]]={{spellId=id,quality=2}}
  echoes[#echoes+1]={spellId=id,quality=2,stacks=1,locked=false}
 end
 for _,id in ipairs(locked and LOCKED[locked] or {}) do
  permanent[#permanent+1]={spellId=id,stacks=1}
  echoes[#echoes+1]={spellId=id,quality=3,stacks=1,locked=true}
 end
 H.granted,H.locked=granted,permanent
 H.perks.serverBuildSlots={[1]={name='Synthetic slot',verified=true,echoes=echoes}}
 H.perks.serverActiveSlot=1
 H.Notify();A.Poll();H.Advance(2)
end
local function Login(saved,want,name)
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 NexusCommunityBuildsFrame,NexusHelpWindow,NexusSyncModeDialog=nil,nil,nil
 H=dofile('tests/prototype/harness.lua')
 -- A short name: the page's summary must fit one Sync line to be offered.
 UnitName=function() return name or 'Pairtest','Ebonhold' end
 H.playerLevel=80
 for _,ids in pairs(SETS) do for _,id in ipairs(ids) do H.AddEcho(id,'Echo '..id,2,4,id) end end
 for _,ids in pairs(LOCKED) do for _,id in ipairs(ids) do H.AddEcho(id,'Locked '..id,3,1,id) end end
 NexusDB=saved and H.Clone(saved) or T.Profile(0,0)
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state==(want or 'ready')
 end)
 A,D,S,P,CB,BC=Nexus.GameAdapter,Nexus.DpsCapture,Nexus.Sync,Nexus.SyncModePolicy,Nexus.CommunityBuilds,Nexus.BuildCatalog
 local realUnitName=UnitName
 UnitName=function(unit) if unit=='target' then return target end;return realUnitName(unit) end
 UnitExists=function(unit) return unit=='target' end
 Details={GetCurrentCombat=function() return combat end};DETAILS_ATTRIBUTE_DAMAGE=1
end
local function Logout() H.Fire('PLAYER_LOGOUT');return H.Clone(NexusDB) end
local function Fight(category,total)
 target=category=='lk' and 'The Lich King' or 'Training Dummy'
 combat.total=total
 H.Fire('PLAYER_REGEN_DISABLED');H.Advance(45,.05);H.Fire('PLAYER_REGEN_ENABLED');H.Advance(5,.05)
 local note=tostring(Nexus.lastDpsNote)
 check(note:find('^'..category..':')~=nil,'fixture: the '..category..' fight is recorded: '..note)
 -- The record's page is a catalog commit of its own.
 T.Until(H,function() local row=D.GetCharacterBest(category);return row and row.buildId and Nexus.BuildCatalog.Get(row.buildId)~=nil end,4000)
end
local function Best(category) return D.GetCharacterBest(category) end
local function Page(category)
 local row=Best(category)
 return row and row.buildId and BC.Get(row.buildId) or nil,row
end
-- Every packet that names the page, apart from the DPS record transfer
-- (WLD2), which is counted on its own.
local function Plain(text) return (tostring(text or ''):gsub('||','|'):gsub('^P%d+:','')) end
local function Wire(since,id)
 local page,record,codec=0,{},Nexus.Codec
 for i=since+1,#H.sent do
  local text=Plain(H.sent[i].text)
  local code=text:match('^(%u%u%u%w)|')
  -- WLD2|sender|player:ts:dps|i/total|chunk: one transfer per record.
  if code=='WLD2' then record[tonumber(text:match('^WLD2|[^|]*|[^|:]*:%d+:(%d+)|')) or 0]=true
  elseif text:find(id,1,true) then page=page+1
  elseif code=='WLBI' then
   local data=text:match('^WLBI|[^|]*|([^|]*)')
   local ok,payload=pcall(function() return codec.JSONDecode(codec.Base64Decode(data)) end)
   if ok and type(payload)=='table' and payload.id==id then page=page+1 end
  end
 end
 return page,record
end
local function Records(since) local n=0;for _ in pairs(select(2,Wire(since,'-'))) do n=n+1 end;return n end
local function Settle(seconds) H.Advance(seconds or 60,.05) end
local function Sent(since) local list={};for i=since+1,#H.sent do list[#list+1]=Plain(H.sent[i].text) end;return list end
-- A peer whose library and DPS digest are empty asks for this client's state
-- (WLRQ|sender|build hashes|DPS digest|request ID|version, as this client
-- writes its own).
local asks=0
local function PeerAsks()
 local own
 for i=1,#H.sent do local text=Plain(H.sent[i].text);if text:find('^WLRQ|') then own=text end end
 check(own~=nil,'fixture: this client has written a state request')
 local f={};for field in (own..'|'):gmatch('([^|]*)|') do f[#f+1]=field end
 asks=asks+1
 f[2],f[3],f[4],f[5]='Peer',f[3]:gsub('^[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*','0,0,0,0,0,0,0,0'),'0,0,0,0,0,0,0,0','peer-ask-'..asks
 S.HandleIncoming(table.concat(f,'|'),'Peer')
end
-- A second client that is sent every packet this client wrote.
local function Receiver(packets,id)
 Login(nil,nil,'Receiver')
 for _,text in ipairs(packets) do S.HandleIncoming(text,'Pairtest') end
 Settle(120)
 local seen={dummy=D.GetCharacterBest('dummy','Pairtest'),lk=D.GetCharacterBest('lk','Pairtest'),page=BC.Get(id)}
 H.Fire('PLAYER_LOGOUT')
 return seen
end
local function Held(id)
 local page=BC.Get(id)
 return page~=nil and page.autoShareHeld==true and BC.SyncState(id).delta==nil
end
local function StaysLocal(tag,id,since)
 local page=BC.Get(id)
 check(page~=nil and page.autoDps==true and page.isMine==true,tag..': the record page is saved as the player\'s own build')
 check(page.autoShareHeld==true,tag..': the page is held for its automatic Share: '..tostring(page.autoShareHeld))
 check(BC.SyncState(id).delta==nil,tag..': the page is not in the catalog\'s Sync delta')
 check(BC.SyncState(id).visible~=nil,tag..': the page is still served locally')
 local sentPage=Wire(since,id)
 check(sentPage==0,tag..': no packet names the page: '..sentPage)
 local ok,why=S.BroadcastBuild(page)
 check(ok==false,tag..': the full page is refused to a relay: '..tostring(why))
 ok,why=S.BroadcastBuildSummary(page)
 check(ok==false,tag..': an unasked summary is refused: '..tostring(why))
 S.HandleIncoming('WLLQ|Peer|'..id,'Peer')
 PeerAsks()
 S.RequestSync()
 Settle(120)
 sentPage=Wire(since,id)
 check(sentPage==0,tag..': a request by ID, a peer\'s state request and a Sync Now send nothing of the page: '..sentPage)
 check(Records(since)==0,tag..': and no DPS record, which would carry the Echo list: '..Records(since))
end
local function Shared(tag,id,since)
 local page=BC.Get(id)
 check(page~=nil and page.autoShareHeld~=true,tag..': the page is no longer held')
 check(BC.SyncState(id).delta~=nil,tag..': the page is in the catalog\'s Sync delta')
 if since then
  T.Until(H,function() return Wire(since,id)>0 end,4000)
  check(Wire(since,id)>0,tag..': the page is offered without a click')
 end
end

-- 1. No record: nothing is created, and an explicit Share Build is sent.
Login()
check(P.Mode()=='automatic','fixture: Sync is Automatic: '..tostring(P.Mode()))
Use('X','L1')
check(Best('dummy')==nil and Best('lk')==nil,'fixture: no record yet')
local emptyDigest=D.GetSyncHashUncached()
local sent0=#H.sent
local wishlist={name='Chosen',echoes={}}
for _,id in ipairs(SETS.Z) do wishlist.echoes[#wishlist.echoes+1]={spellId=id,quality=2,stacks=1} end
local ok,why,outcome=CB.PostCurrentWishlist('Chosen build','Synthetic',wishlist,'MAGE')
check(ok==true and type(outcome)=='table' and outcome.id~=nil,'an explicit Share Build with no record is accepted: '..tostring(why))
local chosenId=outcome.id
T.Until(H,function() return Wire(sent0,chosenId)>0 end,4000)
check(Wire(sent0,chosenId)>0,'and it is sent')
check(BC.Get(chosenId).autoShareHeld==nil and BC.SyncState(chosenId).delta~=nil,'a build the player shared is never held')

-- 2. One record: the page is created and saved, and stays on this client.
sent0=#H.sent
Fight('dummy',400000)
local page,row=Page('dummy')
check(page~=nil,'the single record has its own page')
local pageId=page.id
check(row.dps>0 and D.GetCurrentPersonalBest('dummy').dps==row.dps,'the record is saved as the personal and the character best')
check(row.autoShareHeld==true,'the record is held with its page')
check(D.GetSyncHashUncached()==emptyDigest and D.HashCacheStats().heldRows==1,
 'a held record is not in the DPS digest, so no peer is told of a difference: '..tostring(D.HashCacheStats().heldRows))
StaysLocal('one record',pageId,sent0)
local onePackets=Sent(0)
local oneRecord=Logout()

-- 3. A relog with one record: still held, nothing is sent on login.
Login(oneRecord)
Use('X','L1')
check(Best('dummy') and Best('dummy').buildId==pageId,'the record and its page survive the relog')
Settle(120)
StaysLocal('one record after a relog',pageId,0)

-- 4. The second record arrives after the relog: same owner, page, ordinary
-- and locked Echoes. The page is released and offered; a relog keeps that.
sent0=#H.sent
Fight('lk',500000)
local lkPage=Page('lk')
check(lkPage and lkPage.id==pageId,'both character bests are recorded on the same page')
Shared('matched pair',pageId,sent0)
local dummyDps,lkDps=Best('dummy').dps,Best('lk').dps
T.Until(H,function() local _,r=Wire(sent0,pageId);return r[dummyDps] and r[lkDps] end,4000)
check(Best('dummy').autoShareHeld==nil and Best('lk').autoShareHeld==nil,'neither record is held')
check(D.GetSyncHashUncached()~=emptyDigest and D.HashCacheStats().heldRows==0,'both records are in the DPS digest')
Settle(60)
local pairPackets=Sent(0)
local paired=Logout()
Login(paired)
Use('X','L1')
Settle(30)
Shared('matched pair after a relog',pageId)
-- The control for the held cases: the same request by ID is now answered.
sent0=#H.sent
S.HandleIncoming('WLLQ|Peer|'..pageId,'Peer')
Settle(90)
check(Wire(sent0,pageId)>0,'a request by ID for the released page is answered: '..Wire(sent0,pageId))
sent0=#H.sent
PeerAsks()
T.Until(H,function() local _,r=Wire(sent0,pageId);return r[dummyDps] and r[lkDps] end,4000)
check(Records(sent0)==2,'a peer\'s state request is answered with both records: '..Records(sent0))
Logout()

-- 5. A different ordinary loadout for the second record: two pages, each
-- with one record, both held.
Login(oneRecord)
Use('Y','L1')
sent0=#H.sent
Fight('lk',500000)
local otherPage=Page('lk')
check(otherPage and otherPage.id~=pageId,'fixture: the Lich King record is on another loadout\'s page')
Settle(90)
check(Held(pageId) and Held(otherPage.id),'different loadouts are not a pair: both pages stay held')
check(Wire(sent0,pageId)==0 and Wire(sent0,otherPage.id)==0,'and neither page is sent')
check(Records(sent0)==0 and Best('lk').autoShareHeld==true,'nor either record')
Logout()

-- 6. The same ordinary Echoes with different locked Echoes: not a pair.
Login(oneRecord)
Use('X','L2')
sent0=#H.sent
Fight('lk',500000)
lkPage=Page('lk')
check(lkPage and lkPage.id==pageId,'fixture: the same ordinary Echoes resolve to the same page')
Settle(90)
check(Held(pageId),'records with different locked Echoes are not a pair: the page stays held')
check(Wire(sent0,pageId)==0 and Records(sent0)==0,'and neither it nor a record is sent')
Logout()

-- 7. Another character's record on the same page is not this player's
-- second record.
local function DpsStore(db)
 local bundle=rawget(db,'authorityBundle')
 local payload=type(bundle)=='table' and rawget(bundle,'dpsCapture')
 return type(payload)=='table' and payload or db
end
local stitched=H.Clone(oneRecord)
local mine
for _,candidate in pairs(DpsStore(stitched).characterBest.dummy) do if candidate.buildId==pageId then mine=candidate end end
check(mine~=nil,'fixture: the saved character best names the page')
local foreign=H.Clone(mine)
foreign.player,foreign.ownerKey,foreign.dps,foreign.duration='Otherplayer','otherplayer@ebonhold',900000,40
DpsStore(stitched).characterBest.lk=DpsStore(stitched).characterBest.lk or {}
DpsStore(stitched).characterBest.lk['otherplayer@ebonhold']=foreign
Login(stitched)
Use('X','L1')
sent0=#H.sent
Fight('dummy',450000)
check(Best('dummy').buildId==pageId,'fixture: the better record is on the same page')
Settle(90)
check(Held(pageId),'another character\'s record does not complete the pair')
check(Wire(sent0,pageId)==0 and Records(sent0)==0,'and neither the page nor the record is sent')
Logout()

-- 8. A page saved before this rule carries no marker and is not held or
-- changed; a new record on it is announced as before.
local prior=H.Clone(oneRecord)
local function Builds(db)
 local bundle=rawget(db,'authorityBundle')
 return type(bundle)=='table' and rawget(bundle,'communityBuilds') or db.communityBuilds
end
check(type(Builds(prior)[pageId])=='table' and Builds(prior)[pageId].autoShareHeld==true,'fixture: the saved page carries the marker')
Builds(prior)[pageId].autoShareHeld=nil
Login(prior)
Use('X','L1')
Settle(30)
check(BC.Get(pageId)~=nil and BC.Get(pageId).autoShareHeld==nil,'a page saved before the rule has no marker')
check(BC.SyncState(pageId).delta~=nil,'and stays in the Sync delta with its one record')
check(S.BroadcastBuild(BC.Get(pageId))==true,'and a relay of it is admitted')
Fight('dummy',450000)
Settle(30)
check(BC.Get(pageId).autoShareHeld==nil and BC.SyncState(pageId).delta~=nil,'a new record does not hold it')
Logout()

-- 9. Sync Off: the pair releases the page locally and nothing is sent.
local off=H.Clone(oneRecord)
Login(off)
check(P.ApplyChoice('off')==true and P.Mode()=='off','fixture: Sync is Off')
Use('X','L1')
sent0=#H.sent
Fight('lk',500000)
Settle(90)
check(BC.Get(pageId).autoShareHeld==nil,'Off: the matched pair still releases the page locally')
check(Best('dummy').autoShareHeld==nil and Best('lk').autoShareHeld==nil,'Off: and both records')
check(#H.sent==sent0,'Off: nothing is sent: '..(#H.sent-sent0))
Logout()

-- 10. Community Builds on request: capture and the pair work while not
-- loaded, nothing is sent, and the transport is not started.
local onRequest=H.Clone(oneRecord)
onRequest.settings.communityOnDemand=true
Login(onRequest,'deferred')
local inits,init=0,Nexus.Sync.Init
Nexus.Sync.Init=function(...) inits=inits+1;return init(...) end
Use('X','L1')
check(BC.Get(pageId)~=nil and BC.Get(pageId).autoShareHeld==true,'on request: the held page is served to its owner')
Fight('lk',500000)
Settle(90)
check(Nexus.StartupStatus().state=='deferred','on request: Community Builds stay not loaded')
check(Best('lk') and Best('lk').buildId==pageId,'on request: the second record is saved on the page')
check(BC.Get(pageId).autoShareHeld==nil,'on request: the matched pair releases the page locally')
check(#H.sent==0 and inits==0,'on request: nothing is sent and the transport is not started: '..#H.sent..'/'..inits)
Logout()

-- 11. The player shares the exact loadout of a held page (the same ordinary
-- and locked Echoes): the page and its record are released with that Share.
local function Rows(ids,quality) local rows={};for _,id in ipairs(ids) do rows[#rows+1]={spellId=id,quality=quality,stacks=1} end;return rows end
Login(oneRecord)
Use('X','L1')
sent0=#H.sent
ok,why,outcome=CB.PostCurrentWishlist('Chosen X','Synthetic',{name='Chosen X',echoes=Rows(SETS.X,2),lockedEchoes=Rows(LOCKED.L1,3)},'MAGE')
check(ok==true and type(outcome)=='table' and outcome.id~=nil and outcome.id~=pageId,'the player shares the loadout of the held page: '..tostring(why))
T.Until(H,function() local _,r=Wire(sent0,pageId);return Wire(sent0,outcome.id)>0 and r[Best('dummy').dps] end,4000)
Shared('shared by the player',pageId,sent0)
check(Best('dummy').autoShareHeld==nil,'and its one record is released with it')
Logout()
-- A Share with other locked Echoes is sent itself and releases nothing.
Login(oneRecord)
Use('X','L1')
sent0=#H.sent
ok,why,outcome=CB.PostCurrentWishlist('Chosen X2','Synthetic',{name='Chosen X2',echoes=Rows(SETS.X,2),lockedEchoes=Rows(LOCKED.L2,3)},'MAGE')
check(ok==true and type(outcome)=='table' and outcome.id~=nil,'a Share with other locked Echoes is accepted: '..tostring(why))
T.Until(H,function() return Wire(sent0,outcome.id)>0 end,4000)
Settle(90)
check(Held(pageId) and Best('dummy').autoShareHeld==true,'it does not release the page or its record')
check(Wire(sent0,pageId)==0 and Records(sent0)==0,'and neither is sent')
Logout()

-- 12. What a receiver makes of this client's packets. With one record it
-- learns nothing of the loadout; with the pair it has both records and
-- builds the page.
local seen=Receiver(onePackets,pageId)
check(seen.dummy==nil and seen.lk==nil and seen.page==nil,'one record: a receiver of every packet has no record and no page of this player')
seen=Receiver(pairPackets,pageId)
check(seen.dummy~=nil and seen.lk~=nil,'the pair: the receiver has both records')
check(seen.page~=nil and seen.dummy.buildId==pageId and seen.lk.buildId==pageId,'the pair: and the page they are recorded on')
print('PASS community_auto_share_dual_dps checks='..checks)
