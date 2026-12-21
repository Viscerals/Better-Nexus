-- #21, Leaderboard: binding a published row does not establish its owner again.
--
-- TRACE. The list marks the selected record by a record key (ui/Leaderboard.lua
-- RecordKey: the row's established owner, Identity.VerifiedOwnerKey, and its
-- fingerprint). At 62899e1f BindRows asked for that key twice for every row
-- of the visible window on every bind (the highlight, then selectedVisible),
-- applySelection asked twice more for every bound row, and each answer
-- established the owner anew: the name, realm and owner key validated code
-- point by code point. Every unclamped wheel notch binds a new window (the
-- 4-row step is not changed here), so one notch did that for about fifteen
-- rows, twice each, also with nothing selected. Offline counts at 62899e1f for
-- one notch of a 100-row board: 6,315 addon Lua calls and 88.7 KB allocated,
-- 6,032 of the calls in core/Identity.lua.
-- A published row is a table of its publication and is not changed in place;
-- the projection indexes the same rows by the same key once (rowByKey). The
-- key of a row is therefore kept with the row table.
--
-- SETUP: real TOC boot, DPS owner, projection, ViewRefresh and Leaderboard
-- window; the window's own wheel and size scripts, real row clicks and the
-- real receive path. Forty synthetic players (leaderboard_fixture_support),
-- the list at the window's own height (440: eleven rows and the overscan).
-- The count is of calls to Identity.VerifiedOwnerKey, by record table.
--
-- EXPECT (fails at 62899e1f):
--  * binding a window whose rows were bound before establishes no owner: a
--    resize, wheel notches back over the list, with and without a selected
--    record, and again after a new publication's first bind;
--  * on the way down the list only the rows bound for the first time have
--    their owner established, once each;
--  * selecting another bound record establishes no owner of the other rows.
-- GUARD (holds before and after):
--  * exactly the selected record is highlighted whenever it is in the window,
--    and selectedVisible says so; another click moves the highlight;
--  * a received record publishes new row tables: the selected record is still
--    the highlighted one at its new rank, and each new row's owner is
--    established for it (a key is never taken from an earlier publication's
--    row or from a rank);
--  * another record with the selected record's own score stays unmarked;
--  * a class filter that drops the selected record clears the selection;
--  * after every notch the bound rows are the window's records, in order;
--  * scrolling and selecting save, send and do nothing in the game.
-- Synthetic; no game client. Counts of calls only: what the 3.3.5a client
-- spends on a wheel notch, and any frame time, is native evidence this does
-- not give.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('leaderboard_bind_record_keys')

local COUNT=40
local function Name(i)
 local s,n='',i
 for _=1,3 do s=string.char(97+n%26)..s;n=math.floor(n/26) end
 return 'N'..s
end
local players={}
for i=1,COUNT do
 players[i]={name=Name(i),class=(i%2==0) and 'PRIEST' or 'MAGE',dps={dummy=90000-i*100},locked=0}
end
local fx=L.New({players=players})
local H=F.Boot(fx:Install(F.Database()))
for _=1,200 do H.Advance(.05,.05) end
C.setup(Nexus.StartupStatus().coreReady==true,'fixture: start-up reached core-ready')

-- Every establishment of a record's owner from here on, by record table.
local Identity=Nexus.Identity
local realVerified=Identity.VerifiedOwnerKey
local established,total=setmetatable({},{__mode='k'}),0
Identity.VerifiedOwnerKey=function(record,...)
 total=total+1
 if type(record)=='table' then established[record]=(established[record] or 0)+1 end
 return realVerified(record,...)
end

local LB=Nexus.Leaderboard
L.Open(H,'dummy')
local frame=assert(NexusLeaderboardFrame,'Leaderboard window')
local scroll=assert(frame._virtualListScrollFrame,'Leaderboard list')
local child=assert(scroll.scrollChild,'Leaderboard list child')
local function Stats() return LB.VirtualStats() end
local function Refreshes() return tonumber(Stats().dataRefreshes) or 0 end
local function Settle(since) return V.LeaderboardSettled(H,since,2000,20) end
local function Wheel(delta) scroll:GetScript('OnMouseWheel')(scroll,delta) end
local function Resize() scroll:GetScript('OnSizeChanged')(scroll) end
C.setup(Stats().publishedRows==COUNT,'fixture: every fixture record is listed',Stats().publishedRows)

-- The rows the window has checked out, in display order.
local function Bound()
 local out={}
 for _,b in ipairs(child.children) do
  if b:IsShown() and b.data~=nil and b.rank and b.sel then
   out[#out+1]={frame=b,data=b.data,rank=tonumber(V.Plain(b.rank:GetText())),
    player=V.Plain(b.player:GetText()),selected=b.sel:IsShown()}
  end
 end
 table.sort(out,function(a,b) return (a.rank or 0)<(b.rank or 0) end)
 return out
end
local function Exact(list)
 local v=Stats()
 if #list==0 or #list~=v.last-v.first+1 then return false end
 for i,r in ipairs(list) do if r.rank~=v.first+i-1 then return false end end
 return true
end
local function Highlighted()
 local out={}
 for _,r in ipairs(Bound()) do if r.selected then out[#out+1]=r.player end end
 return table.concat(out,',')
end
local function Most(list)
 local most=0
 for _,r in ipairs(list) do most=math.max(most,established[r.data] or 0) end
 return most
end
-- Side effects of scrolling and selecting.
local calls={}
local function Count(owner,names)
 for _,n in ipairs(names) do
  local real=owner and owner[n]
  if type(real)=='function' then owner[n]=function(...) calls[#calls+1]=n;return real(...) end end
 end
end
Count(Nexus.Sync,{'RequestSync','RequestLoadout','BroadcastBuild','BroadcastMine','BroadcastDpsRecord','BroadcastDps','BroadcastDelete'})
Count(Nexus.BuildCatalog,{'Put','Delete','Remove'})
Count(Nexus.GameAdapter,{'SetLoadoutWishlist','SetLoadoutWishlistIdentity','SetFirstLoadoutWishlistIdentity','Take','Banish','Reroll','Freeze','Activate','Save','LockPerk','UnlockPerk'})
local saved,sent,actions=F.Serialize(NexusDB),#H.sent,#H.actions

-- Wheel to one end, notch by notch. Returns the notches, the owners
-- established on the way, the rows first bound on the way and whether the
-- bound rows were the window's records after every notch.
local everBound=setmetatable({},{__mode='k'})
local function Note(list)
 local fresh=0
 for _,r in ipairs(list) do
  if not everBound[r.data] then everBound[r.data]=true;fresh=fresh+1 end
 end
 return fresh
end
local function Travel(delta)
 local notches,before,fresh,exact=0,total,0,true
 for _=1,200 do
  local at=scroll:GetVerticalScroll()
  Wheel(delta)
  if scroll:GetVerticalScroll()==at then break end
  notches=notches+1
  local list=Bound()
  fresh=fresh+Note(list)
  if not Exact(list) then exact=false end
 end
 return notches,total-before,fresh,exact
end

C.scenario('S1 the first window, bound again by two resizes',function()
 LB.ScrollTo(0)
 -- The window's own height: 640 high, the list from 158 below the top to 42
 -- above the bottom. The size script binds the window.
 scroll:SetHeight(440)
 Resize()
 local list=Bound()
 Note(list)
 C.setup(#list>=11 and Exact(list) and Stats().maxOffset>0,'S1: fixture: the first window is bound and the list is longer',#list)
 local before,binds=total,Stats().resizeBinds
 Resize();Resize()
 local again=Bound()
 print('OBSERVED','S1','rows='..#list,'owners established by two more binds='..(total-before))
 C.setup(Stats().resizeBinds==binds+2 and #again==#list and again[1].data==list[1].data,
  'S1: fixture: the same rows were bound twice more',Stats().resizeBinds-binds)
 C.expect(total==before,'S1: binding the same window again establishes no owner',total-before)
 C.guard(Most(again)>=1,'S1: each bound row has had its owner established',Most(again))
 C.guard(Highlighted()=='' and Stats().selectedVisible==false,'S1: nothing is highlighted without a selection',Highlighted())
end)

C.scenario('S2 wheel to the bottom and back with nothing selected',function()
 LB.ScrollTo(0)
 local down,downOwners,fresh,exactDown=Travel(-1)
 C.setup(down>=4 and fresh>0,'S2: fixture: several notches reach the bottom and bind new rows',down..' notches, '..fresh..' new rows')
 local up,upOwners,freshUp,exactUp=Travel(1)
 print('OBSERVED','S2','down notches='..down,'owners established='..downOwners,'rows first bound='..fresh,
  'up notches='..up,'owners established='..upOwners)
 C.expect(downOwners<=fresh,'S2: on the way down only the rows bound for the first time have their owner established',
  downOwners..' for '..fresh..' new rows')
 C.expect(upOwners==0 and freshUp==0,'S2: on the way back, over rows bound before, no owner is established',upOwners)
 C.guard(up==down and scroll:GetVerticalScroll()==0,'S2: the same number of notches returns to the top',up..' / '..down)
 C.guard(exactDown and exactUp,'S2: after every notch the bound rows are the window\'s records, in order')
 C.guard(Highlighted()=='','S2: still nothing highlighted',Highlighted())
end)

C.scenario('S3 a selected record, wheeled away from and back to',function()
 local d=L.Select(H,3)
 C.setup(d and d.row~=nil and Stats().selectedKey~=nil,'S3: fixture: a real row click selects the third record')
 local name=d.row and V.Plain(d.row.player)
 LB.ScrollTo(0)
 C.guard(Highlighted()==name and Stats().selectedVisible==true,'S3: the selected record is the highlighted one',Highlighted())
 local before=total
 local down,_,_,exactDown=Travel(-1)
 local away=Highlighted()
 local visibleAway=Stats().selectedVisible
 local up,_,_,exactUp=Travel(1)
 print('OBSERVED','S3','notches='..(down+up),'owners established='..(total-before))
 C.expect(total==before,'S3: wheel notches with a selection establish no owner of rows bound before',total-before)
 C.guard(away=='' and visibleAway==false,'S3: at the bottom the selected record is outside the window and not highlighted',away)
 C.guard(Highlighted()==name and Stats().selectedVisible==true,'S3: and highlighted again at the top',Highlighted())
 C.guard(exactDown and exactUp,'S3: the bound rows stay the window\'s records, in order')
end)

C.scenario('S4 another bound record is selected',function()
 LB.ScrollTo(0)
 local list=Bound()
 C.setup(#list>=6 and list[5].rank==5,'S4: fixture: the fifth record is bound',#list)
 local counts={}
 for i,r in ipairs(list) do counts[i]=established[r.data] or 0 end
 list[5].frame:Click()
 H.Advance(.05,.05)
 local after=Bound()
 local grew=0
 for i,r in ipairs(after) do
  if i~=5 and (established[r.data] or 0)>(counts[i] or 0) then grew=grew+1 end
 end
 print('OBSERVED','S4','other bound rows whose owner was established again='..grew)
 C.setup(#after==#list and after[5].data==list[5].data,'S4: fixture: the same rows stay bound across the click')
 C.expect(grew==0,'S4: the selection establishes no owner of the other bound rows',grew)
 C.guard(Highlighted()==list[5].player and Stats().selectedVisible==true,'S4: the highlight moved to the clicked record',Highlighted())
end)

C.guard(F.Serialize(NexusDB)==saved and #H.sent==sent and #H.actions==actions and #calls==0,
 'S1-S4: scrolling and selecting save, send, request and act nothing',table.concat(calls,','))

C.scenario('G1 a received record publishes new rows and the selection follows its record',function()
 LB.ScrollTo(0)
 local list=Bound()
 local selected=Highlighted()
 C.setup(selected==list[5].player,'G1: fixture: the fifth record is selected',selected)
 local oldRows={}
 for _,r in ipairs(list) do oldRows[r.data]=true end
 -- The tenth player's better record moves it to rank 1: every earlier rank
 -- holds another record afterwards, and the selected one stands at rank 6.
 local since=Refreshes()
 local ok,why=fx:Receive(Name(10),'dummy',{dps=95000})
 C.setup(ok==true,'G1: fixture: a better record is received through the real receive path',why)
 C.setup(Settle(since)~=nil,'G1: fixture: the window publishes it')
 LB.ScrollTo(0)
 local after=Bound()
 local reused,unestablished=0,0
 for _,r in ipairs(after) do
  if oldRows[r.data] then reused=reused+1 end
  if (established[r.data] or 0)<1 then unestablished=unestablished+1 end
 end
 C.setup(reused==0,'G1: fixture: the publication bound new row tables',reused)
 C.guard(after[1].player==Name(10) and after[6].player==selected,'G1: the received record leads and the selected one stands sixth',
  tostring(after[1].player)..' / '..tostring(after[6].player))
 C.guard(Highlighted()==selected and after[6].selected==true and Stats().selectedVisible==true,
  'G1: the selected record is still the only highlighted one, at its new rank',Highlighted())
 C.guard(unestablished==0,'G1: each newly published bound row has its own owner established',unestablished)
 local before=total
 Resize()
 C.expect(total==before,'G1: binding the new publication\'s window again establishes no owner',total-before)
 C.guard(Highlighted()==selected and Exact(Bound()),'G1: the bound rows are the window\'s records, in order, the selection kept',Highlighted())
end)

C.scenario('G3 another record with the selected record\'s own score stays unmarked',function()
 local selected=Highlighted()
 local score
 for _,p in ipairs(players) do if p.name==selected then score=p.dps.dummy end end
 C.setup(selected~='' and score~=nil,'G3: fixture: a record is selected',selected)
 local since=Refreshes()
 local ok,why=fx:Receive(Name(20),'dummy',{dps=score})
 C.setup(ok==true,'G3: fixture: the twentieth player\'s record with that same score is received',why)
 C.setup(Settle(since)~=nil,'G3: fixture: the window publishes it')
 LB.ScrollTo(0)
 local both=0
 for _,r in ipairs(Bound()) do if r.player==selected or r.player==Name(20) then both=both+1 end end
 C.setup(both==2,'G3: fixture: both records are in the window',both)
 C.guard(Highlighted()==selected and Stats().selectedVisible==true,'G3: only the selected record is highlighted',Highlighted())
end)

C.scenario('G2 a class filter that drops the selected record clears the selection',function()
 local selected=Highlighted()
 C.setup(selected~='','G2: fixture: a record is selected',selected)
 local since=Refreshes()
 -- The selected record is a Mage (an odd player); the Priest board lacks it.
 LB.SetClassFilter('PRIEST')
 C.setup(Settle(since)~=nil,'G2: fixture: the Priest board is published')
 C.guard(Highlighted()=='' and Stats().selectedKey==nil and Stats().selectedVisible==false,
  'G2: no record is highlighted or selected on a board without it',Highlighted())
 since=Refreshes()
 LB.SetClassFilter('ALL')
 C.setup(Settle(since)~=nil,'G2: fixture: every class is published again')
 C.guard(Highlighted()=='' and #Bound()>0,'G2: and none after the filter is cleared',Highlighted())
end)

C.guard(#calls==0 and #H.actions==actions,
 'scrolling, selecting, receiving and filtering request nothing, change no catalog and act nothing in the game',table.concat(calls,','))
C.finish('(a bound row\'s owner is established once; highlight, publication and filter behaviour kept; synthetic counts, native NOT_RUN)')
