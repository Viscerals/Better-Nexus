-- A held best beside a public one. While this client's new character best
-- is held (community_auto_share_dual_dps), the public best it replaced stays
-- what other players are given: in the DPS digest, in the answer to a state
-- request and in a broadcast. Review ordinal 17 measured, without that, 36
-- WLD2 packets on every state request between two peers, never settling.
-- Two real runtimes over the captured wire (sync_pair_support): the 3.3.5a
-- short sender form, the qualified form, and a released test.9049 receiver
-- in both forms.
-- Synthetic data only; not native evidence.
local Pair=dofile('tests/prototype/sync_pair_support.lua')
local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local function Ids(first,n) local ids={};for i=0,(n or 31)-1 do ids[#ids+1]=first+i end;return ids end
-- X, Y and Z may be shared (31 copies); W is one copy short.
local SETS={X=Ids(300001),Y=Ids(300101),Z=Ids(300201),W=Ids(300301,30)}
local function Plain(text) return (tostring(text or ''):gsub('||','|'):gsub('^P%d+:','')) end

local function Scenario(label,opts,holdOnly)
 local A,B=Pair.Boot({'Pairtest','Peerb'},0,nil,opts)
 local legacy=opts~=nil and opts.released~=nil
 local combat={total=0}
 function combat:GetActor() return {total=self.total,Tempo=function() return 40 end} end
 function combat:GetCombatTime() return 40 end
 local target='Training Dummy'
 -- The synthetic Echoes and the fight source of peer 1, also after a reload.
 local function Equip(p,fights)
  p.H.playerLevel=80
  for _,ids in pairs(SETS) do for _,id in ipairs(ids) do p.H.AddEcho(id,'Echo '..id,2,4,id) end end
  if not fights then return end
  local e,real=p.e,p.e.UnitName
  e.UnitName=function(unit) if unit=='target' then return target end;return real(unit) end
  e.UnitExists=function(unit) return unit=='target' end
  e.Details={GetCurrentCombat=function() return combat end};e.DETAILS_ATTRIBUTE_DAMAGE=1
 end
 Equip(A,true);Equip(B)
 local function Rejoin(i,fresh)
  local old=i==1 and Pair.A or Pair.B
  -- A fresh profile: this character's saved data is gone.
  if fresh then old.e.NexusDB=old.T.Profile(0,0) end
  -- The wall clock does not restart with the runtime: a record saved
  -- before the reload is not from the future after it.
  local wall=old.e.time()
  local p=Pair.Rejoin(i);Equip(p,i==1)
  local clock,start=p.e.time,p.e.time()
  p.e.time=function() return clock()+math.max(0,wall-start) end
  A,B=Pair.A,Pair.B
 end
 local function Use(set)
  local granted,echoes={},{}
  for _,id in ipairs(SETS[set]) do
   granted[A.H.names[id]]={{spellId=id,quality=2}}
   echoes[#echoes+1]={spellId=id,quality=2,stacks=1,locked=false}
  end
  A.H.granted,A.H.locked=granted,{}
  A.H.perks.serverBuildSlots={[1]={name='Synthetic slot',verified=true,echoes=echoes}}
  A.H.perks.serverActiveSlot=1
  A.H.Notify();A.e.Nexus.GameAdapter.Poll();Pair.Advance(2)
 end
 local function Fight(category,total)
  target=category=='lk' and 'The Lich King' or 'Training Dummy'
  combat.total=total
  A.H.Fire('PLAYER_REGEN_DISABLED');Pair.Advance(45);A.H.Fire('PLAYER_REGEN_ENABLED');Pair.Advance(10)
  local note=tostring(A.e.Nexus.lastDpsNote)
  assert(note:find('^'..category..':'),label..': fixture: the fight was recorded: '..note)
  Pair.Advance(200)
 end
 -- Packets both peers hand to their transport during one exchange. The
 -- addon-route handshake (HELLO1/ACK1) is timed, not caused by state, and
 -- is left out.
 local function Round(act)
  local a0,b0=#A.H.sent,#B.H.sent
  act()
  if #A.H.sent<a0 then a0=0 end;if #B.H.sent<b0 then b0=0 end
  Pair.Advance(300)
  local total,records=0,0
  for _,from in ipairs({{A,a0},{B,b0}}) do
   for i=from[2]+1,#from[1].H.sent do
    local text=Plain(from[1].H.sent[i].text)
    if text~='HELLO1' and text~='ACK1' then total=total+1 end
    if text:find('^WLD2|') then records=records+1 end
   end
  end
  return total,records
 end
 local function SyncNow(i) return Round(function() assert((i==1 and A or B).e.Nexus.Sync.RequestSync()) end) end
 local function Mine(category) return A.e.Nexus.DpsCapture.GetCharacterBest(category) end
 local function Theirs(category)
  -- By name: the released receiver does not verify a short sender's owner.
  return B.e.Nexus.DpsCapture.GetCharacterBest(category,'Pairtest')
 end
 local function Equal() return A.e.Nexus.DpsCapture.GetSyncHashUncached()==B.e.Nexus.DpsCapture.GetSyncHashUncached() end
 local function Page(p,id) return id and p.e.Nexus.BuildCatalog.Get(id) or nil end
 -- A state request by either peer moves no record and both digests agree.
 -- The released receiver asks without a digest and is answered with every
 -- public record, before a hold as well: against it the measure is that a
 -- hold changes no record traffic (`want`, the cost while the pair was
 -- public). Its control packets vary by one or two between equal rounds, so
 -- the packet total is compared between current peers only.
 local function Quiet(tag,want)
  local a,ra=SyncNow(1);local b,rb=SyncNow(2)
  if not legacy then
   check(ra==0 and rb==0,label..': '..tag..': no DPS record is sent on a state request by either peer ('..ra..'/'..rb..')')
   check(Equal(),label..': '..tag..': both peers state the same DPS digest')
  end
  if want then
   check((legacy or a==want[1] and b==want[2]) and ra==want[3] and rb==want[4],label..': '..tag..': each request costs what it cost before the hold ('
    ..table.concat({a,b,ra,rb},'/')..' against '..table.concat(want,'/')..')')
  end
  return {a,b,ra,rb}
 end
 Pair.Advance(60)

 -- 1. First hold: nothing was public, nothing is offered and nothing repeats.
 Use('X');Fight('lk',400000)
 check(Mine('lk').autoShareHeld==true and Mine('lk').publicBest==nil,label..': first hold: the record is held with no public best beside it')
 check(Theirs('lk')==nil,label..': first hold: the peer has no record')
 local _,sentA=SyncNow(1);local _,sentB=SyncNow(2)
 check(sentA==0 and sentB==0,label..': first hold: no DPS record is sent on a state request by either peer ('..sentA..'/'..sentB..')')
 check(legacy or Equal(),label..': first hold: both peers state the same DPS digest')

 -- 2. The pair on X is public.
 Fight('dummy',400000)
 local pageX=Mine('lk').buildId
 check(Mine('lk').autoShareHeld==nil and Mine('dummy').buildId==pageX,label..': pair: both records are released on one page')
 check(Theirs('lk') and Theirs('lk').dps==10000 and Theirs('dummy') and Theirs('dummy').dps==10000,label..': pair: the peer holds both records')
 local before=Quiet('public pair')

 -- 3. A better Lich King best on Y is held; the X record stays the public one.
 Use('Y');Fight('lk',600000)
 local held=Mine('lk')
 local pageY=held.buildId
 check(held.dps==15000 and held.autoShareHeld==true and pageY~=pageX,label..': held best: this client shows its new best, held')
 check(type(held.publicBest)=='table' and held.publicBest.dps==10000 and held.publicBest.buildId==pageX
  and held.publicBest.publicBest==nil and held.publicBest.autoShareHeld==nil,label..': held best: the replaced public record is kept beside it, once')
 check(Page(A,pageX)~=nil and Page(A,pageX).autoShareHeld==nil,label..': held best: the public page stays')
 Quiet('held best',before)
 check(Theirs('lk').dps==10000 and Page(B,pageY)==nil,label..': held best: the peer keeps the public record and never gets the held page')
 -- Both logins, each with its own automatic request.
 local _,records=0,0
 if not legacy then
  _,records=Round(function() Rejoin(2) end)
  check(records==0,label..': held best: the peer login moves no record ('..records..')')
 end
 _,records=Round(function() Rejoin(1) end)
 check(legacy or records==0,label..': held best: the holder login moves no record ('..records..')')
 held=Mine('lk')
 check(held.dps==15000 and held.autoShareHeld==true and held.publicBest and held.publicBest.dps==10000,label..': relog: the held best and its public best are saved')
 check(Theirs('lk').dps==10000 and Page(B,pageY)==nil,label..': relog: the peer still has only the public record')
 Quiet('after both logins',before)

 -- 4. A second held best: one public best is carried over, nothing piles up.
 Use('Z');Fight('lk',700000)
 held=Mine('lk')
 local pageZ=held.buildId
 check(held.dps==17500 and held.autoShareHeld==true and held.publicBest.dps==10000
  and held.publicBest.buildId==pageX and held.publicBest.publicBest==nil,label..': second hold: the same public best is carried over, not nested')
 check(Page(A,pageY)==nil and Page(A,pageX)~=nil,label..': second hold: the superseded held page is removed, the public page stays')
 Quiet('second hold',before)
 check(Theirs('lk').dps==10000 and Page(B,pageZ)==nil,label..': second hold: the peer still has only the public record')

 if holdOnly then return end

 -- 5. Release: the pair on Z replaces the public records.
 Fight('dummy',500000)
 check(Mine('lk').autoShareHeld==nil and Mine('lk').publicBest==nil and Mine('dummy').buildId==pageZ,label..': release: both records are public on the new page, the kept copy is gone')
 check(Page(A,pageX)==nil,label..': release: the replaced page no record names is removed locally')
 check(Theirs('lk').dps==17500 and Theirs('dummy').dps==12500,label..': release: the peer has the new records ('..tostring(Theirs('lk').dps)..'/'..tostring(Theirs('dummy').dps)..')')
 check(Page(B,pageZ)~=nil,label..': release: the peer has their page')
 Quiet('after release')

 -- 6. A best on a loadout below the Share minimum is held without end.
 Use('W');Fight('lk',900000)
 held=Mine('lk')
 check(held.dps==22500 and held.autoShareHeld==true and held.publicBest.dps==17500,label..': below minimum: held beside the public record')
 Quiet('below minimum')
 check(Theirs('lk').dps==17500 and Page(B,held.buildId)==nil,label..': below minimum: the peer keeps the public record')

 -- 7. Restore by peer: the saved data is gone; the peer returns what was
 -- public, unheld, and the held best is not recovered from anywhere.
 Round(function() Rejoin(1,true) end)
 SyncNow(1)
 local restored=Mine('lk')
 check(restored and restored.dps==17500 and restored.autoShareHeld==nil and restored.publicBest==nil,label..': restore: the public record comes back unheld')
 check(Mine('dummy') and Mine('dummy').dps==12500 and Mine('dummy').autoShareHeld==nil,label..': restore: so does the other encounter')
 check(Page(A,restored.buildId)~=nil and Page(A,restored.buildId).autoShareHeld==nil,label..': restore: with its page, not held')
 Quiet('after restore')
end

Scenario('short sender names',{bareSenders=true})
Scenario('qualified sender names',nil)
Scenario('released test.9049 receiver',{released={nil,true}})
-- The released receiver refuses a replacement record from a short sender
-- name (owner_sender), from the base build as well: with that form only the
-- hold is measured, not the release.
Scenario('released test.9049 receiver, short sender names',{bareSenders=true,released={nil,true}},true)
print('PASS community_auto_share_public_best checks='..checks)
