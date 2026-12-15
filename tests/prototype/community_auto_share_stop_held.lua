-- Stop Sharing of a held record page (review ordinal 19 on e9d28e3e).
--  1. A held page was never offered: Stop Sharing removes it on this client
--     only. The removal is one retained catalog mutation, so the answer is
--     accepted and pending, then removed, never a refusal that removes it
--     afterwards. No withdrawal, no removal marker, no packet.
--  2. The record of the stopped page stays held. The second encounter on
--     the same exact loadout creates the page again on a retained save; the
--     pair is offered when that save has committed, once.
-- One record, a mismatched loadout, an unrelated removal marker and the
-- older public best are unchanged. A released test.9049 receiver sees
-- nothing of the stopped page and then the pair.
-- Real boot, controller, catalog, DPS capture and Sync; synthetic data.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) if not v then error(m,2) end;checks=checks+1 end
local H,A,D,S,CB,BC
local combat={total=0}
function combat:GetActor() return {total=self.total,Tempo=function() return 40 end} end
function combat:GetCombatTime() return 40 end
local target='Training Dummy'
-- `names` Echo IDs from `first`, each with `stacks` copies, plus `extra`
-- further IDs with one copy.
local function Rows(first,names,stacks,extra)
 local rows={}
 for i=0,names-1 do rows[#rows+1]={spellId=first+i,quality=2,stacks=stacks or 1} end
 for i=0,(extra or 0)-1 do rows[#rows+1]={spellId=first+names+i,quality=2,stacks=1} end
 return rows
end
local function Copies(rows) local n=0;for _,r in ipairs(rows) do n=n+r.stacks end;return n end
local function Login(saved)
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 NexusCommunityBuildsFrame,NexusHelpWindow,NexusSyncModeDialog=nil,nil,nil
 H=dofile('tests/prototype/harness.lua')
 UnitName=function() return 'Stoptest','Ebonhold' end
 H.playerLevel=80
 for id=300001,300400 do H.AddEcho(id,'Echo '..id,2,4,id) end
 for id=310001,310006 do H.AddEcho(id,'Locked '..id,3,1,id) end
 NexusDB=saved and H.Clone(saved) or T.Profile(0,0)
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='ready'
 end)
 A,D,S,CB,BC=Nexus.GameAdapter,Nexus.DpsCapture,Nexus.Sync,Nexus.CommunityBuilds,Nexus.BuildCatalog
 T.Until(H,function() return BC.ManualPreparationStatus().ready end)
 local realUnitName=UnitName
 UnitName=function(unit) if unit=='target' then return target end;return realUnitName(unit) end
 UnitExists=function(unit) return unit=='target' end
 Details={GetCurrentCombat=function() return combat end};DETAILS_ATTRIBUTE_DAMAGE=1
end
local function Logout() H.Fire('PLAYER_LOGOUT');return H.Clone(NexusDB) end
-- The character owns and has active exactly `rows` (and `locked` copies).
local function Use(rows,locked)
 local granted,echoes,permanent={},{},{}
 for _,r in ipairs(rows) do
  granted[H.names[r.spellId]]={}
  for _=1,r.stacks do table.insert(granted[H.names[r.spellId]],{spellId=r.spellId,quality=2}) end
  echoes[#echoes+1]={spellId=r.spellId,quality=2,stacks=r.stacks,locked=false}
 end
 for i=1,locked or 0 do
  permanent[#permanent+1]={spellId=310000+i,stacks=1}
  echoes[#echoes+1]={spellId=310000+i,quality=3,stacks=1,locked=true}
 end
 H.granted,H.locked=granted,permanent
 H.perks.serverBuildSlots={[1]={name='Synthetic slot',verified=true,echoes=echoes}}
 H.perks.serverActiveSlot=1
 H.Notify();A.Poll();H.Advance(2)
end
local function Fight(category,total)
 target=category=='lk' and 'The Lich King' or 'Training Dummy'
 combat.total=total
 H.Fire('PLAYER_REGEN_DISABLED');H.Advance(45,.05);H.Fire('PLAYER_REGEN_ENABLED');H.Advance(5,.05)
 local note=tostring(Nexus.lastDpsNote)
 check(note:find('^'..category..':')~=nil,'fixture: the '..category..' fight is recorded: '..note)
 H.Advance(20,.05)
end
local function Plain(text) return (tostring(text or ''):gsub('||','|'):gsub('^P%d+:','')) end
-- Packets that carry or name a build or a DPS record.
local function Shares(since)
 local n=0
 for i=since+1,#H.sent do
  local code=Plain(H.sent[i].text):match('^(%u%u%u%w)|')
  if code=='WLBI' or code=='WLRB' or code=='WLD2' then n=n+1 end
 end
 return n
end
local function Count() return BC.Status().availableCount end
local function Codes(since,code)
 local n=0
 for i=since+1,#H.sent do if Plain(H.sent[i].text):find('^'..code..'|') then n=n+1 end end
 return n
end
-- Every saved removal marker, wherever the catalog keeps them.
local function Markers(node,seen,out)
 out,seen=out or {},seen or {}
 if type(node)~='table' or seen[node] then return out end
 seen[node]=true
 for key,value in pairs(node) do
  if key=='syncTombstones' and type(value)=='table' then for id in pairs(value) do out[tostring(id)]=true end
  else Markers(value,seen,out) end
 end
 return out
end
local function MarkerCount() local n=0;for _ in pairs(Markers(NexusDB)) do n=n+1 end;return n end
-- Stop Sharing as the Library calls it: the direct answer and the completion.
local function Stop(id)
 local calls={}
 local ok,outcome=CB.DeleteBuild(id,function(removed) calls[#calls+1]=removed end)
 return ok,outcome,calls
end
local X,Y,Z=Rows(300001,31),Rows(300101,31),Rows(300201,31)

-- A released test.9049 receiver: nothing of the stopped page, then the pair.
-- First, while this process has no runtime of its own for the peers to copy.
local Pair=dofile('tests/prototype/sync_pair_support.lua')
do
 local P,Q=Pair.Boot({'Stoptest','Peerb'},0,nil,{released={nil,true}})
 for _,p in ipairs({P,Q}) do
  p.H.playerLevel=80
  for id=300001,300031 do p.H.AddEcho(id,'Echo '..id,2,4,id) end
 end
 local e,real=P.e,P.e.UnitName
 local unit='Training Dummy'
 e.UnitName=function(u) if u=='target' then return unit end;return real(u) end
 e.UnitExists=function(u) return u=='target' end
 e.Details={GetCurrentCombat=function() return combat end};e.DETAILS_ATTRIBUTE_DAMAGE=1
 local granted,echoes={},{}
 for id=300001,300031 do
  granted[P.H.names[id]]={{spellId=id,quality=2}}
  echoes[#echoes+1]={spellId=id,quality=2,stacks=1,locked=false}
 end
 P.H.granted,P.H.locked=granted,{}
 P.H.perks.serverBuildSlots={[1]={name='Synthetic slot',verified=true,echoes=echoes}}
 P.H.perks.serverActiveSlot=1
 P.H.Notify();P.e.Nexus.GameAdapter.Poll();Pair.Advance(60)
 local function PairFight(category,total)
  unit=category=='lk' and 'The Lich King' or 'Training Dummy';combat.total=total
  P.H.Fire('PLAYER_REGEN_DISABLED');Pair.Advance(45);P.H.Fire('PLAYER_REGEN_ENABLED');Pair.Advance(10)
  local note=tostring(P.e.Nexus.lastDpsNote)
  assert(note:find('^'..category..':'),'released receiver: fixture: the fight was recorded: '..note)
  Pair.Advance(200)
 end
 local PD,QD=P.e.Nexus.DpsCapture,Q.e.Nexus.DpsCapture
 PairFight('lk',400000)
 local page=PD.GetCharacterBest('lk').buildId
 local mark=#P.H.sent
 local okStop=P.e.Nexus.CommunityBuilds.DeleteBuild(page)
 Pair.Advance(300)
 check(okStop==true and P.e.Nexus.BuildCatalog.Get(page)==nil,'released receiver: the held page is stopped')
 check(#P.H.sent==mark,'released receiver: the stop sends nothing: '..#P.H.sent-mark)
 check(QD.GetCharacterBest('lk','Stoptest')==nil and Q.e.Nexus.BuildCatalog.Get(page)==nil,'released receiver: it holds no record and no page')
 PairFight('dummy',400000);Pair.Advance(300)
 local got=QD.GetCharacterBest('lk','Stoptest')
 check(got and got.dps==10000 and QD.GetCharacterBest('dummy','Stoptest') and QD.GetCharacterBest('dummy','Stoptest').dps==10000,'released receiver: the pair gives it both records')
 check(Q.e.Nexus.BuildCatalog.Get(PD.GetCharacterBest('lk').buildId)~=nil,'released receiver: and their page')
end

Login()
-- An unrelated own listing, shared and stopped: its removal marker stays.
local okShare,_,shared=CB.PostCurrentWishlist('Unrelated','Synthetic',{name='Unrelated',echoes=Rows(300301,31)},'MAGE')
assert(okShare and shared.id)
T.Until(H,function() return BC.Get(shared.id)~=nil and Shares(0)>0 end,4000)
H.Advance(60,.05)
assert(CB.DeleteBuild(shared.id));H.Advance(120,.05)
check(BC.Get(shared.id)==nil and Markers(NexusDB)[shared.id]==true,'fixture: an unrelated stopped listing left its removal marker')
-- The public pair on X, then a better Lich King best on Y, held.
Use(X);Fight('dummy',400000);Fight('lk',400000);H.Advance(120,.05)
local pageX=D.GetCharacterBest('lk').buildId
check(D.GetCharacterBest('lk').autoShareHeld==nil and BC.Get(pageX).autoShareHeld==nil,'fixture: the pair on X is public')
Use(Y);Fight('lk',600000);H.Advance(120,.05)
local held=D.GetCharacterBest('lk')
local pageY=held.buildId
check(held.autoShareHeld==true and BC.Get(pageY).autoShareHeld==true and held.publicBest.buildId==pageX,'fixture: the best on Y is held beside the public best')

-- 1. Stop Sharing the held page.
local markers,sent0=MarkerCount(),#H.sent
local ok,outcome,calls=Stop(pageY)
check(ok==true and type(outcome)=='table','Stop Sharing of a held page is accepted, not refused: '..tostring(type(outcome)=='table' and outcome.storageReason or outcome))
check(outcome.localRemoved==true or outcome.localPending==true,'its answer is removed or pending')
check(outcome.localRemoved==(BC.Get(pageY)==nil),'and says removed exactly when the page is gone')
T.Until(H,function() return BC.Get(pageY)==nil end,4000)
H.Advance(120,.05)
check(outcome.localRemoved==true and outcome.localPending==false,'the settled answer says removed')
check(#calls<=1 and (calls[1]==nil or calls[1]==true),'the completion runs at most once, with removed')
check(#H.sent==sent0,'no packet is sent: '..#H.sent-sent0)
check(MarkerCount()==markers and Markers(NexusDB)[pageY]==nil,'no removal marker is saved for it, the unrelated one stays')
held=D.GetCharacterBest('lk')
check(held.dps==15000 and held.autoShareHeld==true,'the record stays saved, ranked and held')
check(held.publicBest.buildId==pageX and BC.Get(pageX)~=nil and BC.SyncState(pageX).delta~=nil,'the older public best and its page are unchanged')

-- One record again on the stopped loadout: the page comes back held.
Fight('lk',640000);H.Advance(120,.05)
held=D.GetCharacterBest('lk')
check(held.dps==16000 and held.autoShareHeld==true and BC.Get(held.buildId).autoShareHeld==true,'one record: the page is created again, held')
check(#H.sent==sent0,'one record: nothing is sent')
ok,outcome=Stop(held.buildId)
T.Until(H,function() return BC.Get(held.buildId)==nil end,4000);H.Advance(60,.05)
check(ok==true and outcome.localRemoved==true and #H.sent==sent0,'it is stopped again, without a packet')
-- The other encounter on a different loadout is not a pair.
Use(Z);Fight('dummy',480000);H.Advance(120,.05)
check(D.GetCharacterBest('dummy').autoShareHeld==true and Codes(sent0,'WLD2')==0 and Codes(sent0,'WLBI')==0,'a different loadout: still held, nothing offered')

-- 2. The second encounter on the exact stopped loadout: the page is saved
-- again and the pair is offered once that save has committed.
Use(Y)
sent0=#H.sent
Fight('dummy',520000)
T.Until(H,function() return D.GetCharacterBest('dummy').autoShareHeld==nil and D.GetCharacterBest('lk').autoShareHeld==nil end,6000)
H.Advance(180,.05)
local lk,dummy=D.GetCharacterBest('lk'),D.GetCharacterBest('dummy')
check(lk.buildId==dummy.buildId and BC.Get(lk.buildId)~=nil and BC.Get(lk.buildId).autoShareHeld==nil,'the recreated page of both records is released')
check(BC.SyncState(lk.buildId).delta~=nil and lk.publicBest==nil and dummy.publicBest==nil,'it is in the Sync delta and the kept public copies are gone')
check(Codes(sent0,'WLBI')==1,'its summary is sent once, not twice: '..Codes(sent0,'WLBI'))
local transfers={}
for i=sent0+1,#H.sent do
 local key=Plain(H.sent[i].text):match('^WLD2|[^|]*|([^|]*)|1/')
 if key then transfers[#transfers+1]=key end
end
check(#transfers==2 and transfers[1]~=transfers[2],'each of the two records is sent once: '..#transfers)
Logout()

print('PASS community_auto_share_stop_held checks='..checks)
