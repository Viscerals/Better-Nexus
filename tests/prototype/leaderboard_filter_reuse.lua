-- The Leaderboard's class filter and search reuse the ranked board while the
-- window stays open. Before, every class pick and every typed character
-- restarted the whole first-open job from acquisition (it read the DPS board
-- cursor again and prepared every row again).
-- EXPECT (fails on the parent): a class pick, a search and the way back to All
-- Classes begin no new DPS board read while nothing changed.
-- GUARD: the rows shown after each of those are exactly the rows a fresh read
-- shows for the same filter (the projection reset first); a DPS record that
-- arrives while the window is open is read and shown; after the window hides
-- nothing is kept (the next filter change reads the board again), so nothing
-- outlives the open window.
-- Real TOC boot, DPS owner, projection and Leaderboard window; saved data from
-- leaderboard_fixture_support.lua. Offline call counts, no timing claim.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('leaderboard_filter_reuse')
local CLASSES={'MAGE','PRIEST','WARRIOR','ROGUE'}
local players={}
for i=1,24 do players[i]={name=string.format('Player%02d',i),class=CLASSES[(i-1)%4+1],dps={dummy=50000-i*700},locked=0} end
local fx=L.New({players=players})
local H=F.Boot(fx:Install(F.Database()))
for _=1,200 do H.Advance(.05,.05) end
C.setup(Nexus.StartupStatus().coreReady==true,'fixture: start-up reached core-ready')
local LB,P,D=Nexus.Leaderboard,Nexus.ViewProjections,Nexus.DpsCapture
local reads=0
local begin=D.BeginDpsBoardCursor
D.BeginDpsBoardCursor=function(...) reads=reads+1;return begin(...) end
local function Settle() for _=1,80 do H.Advance(.05,.05) end end
local function Rows()
 local out={}
 for i,r in ipairs((L.RenderedRows(H))) do out[i]=V.Plain(r.player)..'='..V.Plain(tostring(r.dps or r.value or '')) end
 return table.concat(out,',')
end
L.Open(H,'dummy');Settle()
local frame=NexusLeaderboardFrame
local all=Rows()
C.setup(frame:IsShown() and select(2,all:gsub(',',''))+1>=20,'fixture: the board shows its rows',all:sub(1,80))
local function Filter(class,search)
 local before=reads
 LB.SetClassFilter(class)
 -- The window's own search box, as typing fills it.
 if search~=nil and NexusLeaderboardSearch:GetText()~=search then NexusLeaderboardSearch:SetText(search) end
 Settle()
 return Rows(),reads-before
end
C.setup(type(LB.SetClassFilter)=='function' and NexusLeaderboardSearch~=nil,'fixture: the class filter and the search box exist')
-- A fresh read of the same filter, for comparison: the projection is reset.
local function Fresh(class,search)
 P.Reset();if P.ReleaseLeaderboardSource then P.ReleaseLeaderboardSource() end
 local rows=Filter(class,search)
 return rows
end

C.scenario('R1 a class pick, a search and back to all read the board once',function()
 local mage,readsMage=Filter('MAGE','')
 local found,readsSearch=Filter('MAGE','Player0')
 local back,readsBack=Filter(nil,'')
 print('OBSERVED','R1 reads class='..readsMage..' search='..readsSearch..' back='..readsBack..' mage=['..mage:sub(1,60)..']')
 C.setup(mage~=all and mage~='' and found~='' ,'R1: fixture: the class filter and the search change the rows',mage:sub(1,60))
 C.expect(readsMage==0,'R1: a class pick begins no new board read',readsMage)
 C.expect(readsSearch==0,'R1: a search begins no new board read',readsSearch)
 C.expect(readsBack==0,'R1: back to All Classes begins no new board read',readsBack)
 C.guard(back==all,'R1: back to All Classes shows the first rows again',back:sub(1,80))
 C.guard(Fresh('MAGE','')==mage,'R1: the class rows equal a fresh read of that filter')
 C.guard(Fresh('MAGE','Player0')==found,'R1: the search rows equal a fresh read of that filter')
 C.guard(Fresh(nil,'')==all,'R1: and so do the unfiltered rows')
end)

C.scenario('R4 every field the filter reads: class, player, build title and author',function()
 -- The reuse keeps, for rows not on screen, only the values the class filter
 -- and the search read. A search by each of them, after other filters have
 -- run, must give exactly the rows of a fresh read.
 local first=(L.RenderedRows(H))[1] or {}
 local detail=first
 local queries={'Player1','Player2','player07','zzz-no-such'}
 local title=first.title or first.build or first.buildTitle
 if type(title)=='string' and #V.Plain(title)>=4 then queries[#queries+1]=V.Plain(title):sub(1,6) end
 for _,class in ipairs({false,'MAGE','ROGUE'}) do
  for _,q in ipairs(queries) do
   Filter(class or nil,'');Filter('PRIEST','Player')
   local reused,readsNow=Filter(class or nil,q)
   local fresh=Fresh(class or nil,q)
   C.guard(reused==fresh,'R4: class '..tostring(class)..' search "'..q..'": the reused rows equal a fresh read',reused:sub(1,60)..' | '..fresh:sub(1,60))
  end
 end
 Filter(nil,'')
end)

C.scenario('R2 a record that arrives while open is read and shown',function()
 Filter(nil,'');local before=reads
 -- The last player takes first place through the real inbound function.
 local ok,why=fx:Receive('Player24','dummy',{dps=99000})
 C.setup(ok,'R2: fixture: the record is accepted',why)
 Settle()
 local rows=Rows()
 print('OBSERVED','R2 reads='..(reads-before)..' first=['..rows:sub(1,40)..']')
 C.guard(reads-before>=1,'R2: the new record makes the board be read again',reads-before)
 C.guard(rows:find('^Player24=')~=nil,'R2: and the new first place is shown',rows:sub(1,80))
 local rogue,readsRogue=Filter('ROGUE','')
 -- (A received record can move a revision again a little later, through the
 -- retention run it requests, so this pick may read the board once more.)
 C.guard(rogue:find('^Player24=')~=nil,'R2: the class pick after it shows the new first place',rogue:sub(1,60))
 C.guard(Fresh('ROGUE','')==rogue,'R2: and equals a fresh read')
end)

C.scenario('R3 nothing is kept after the window hides',function()
 Filter(nil,'')
 frame:Hide();Settle()
 L.Open(H,'dummy');Settle()
 local _,readsAfter=Filter('PRIEST','')
 print('OBSERVED','R3 reads on the first class pick after hide and reopen='..readsAfter)
 C.guard(readsAfter>=1,'R3: the first class pick after reopening reads the board again',readsAfter)
 local _,again=Filter('WARRIOR','')
 C.expect(again==0,'R3: and the next one reuses it',again)
end)

C.scenario('R5 a window hidden while its job is still reading leaves no job behind',function()
 -- A tab change starts a new job from acquisition; hide two frames into it.
 Filter(nil,'')
 LB.SetCategory('lk');H.Advance(.05,.05);H.Advance(.05,.05)
 local before=P.WorkStats().cancellations or 0
 frame:Hide()
 local cancelled=(P.WorkStats().cancellations or 0)-before
 for _=1,40 do H.Advance(.05,.05) end
 print('OBSERVED','R5 jobs cancelled by the hide='..cancelled)
 C.expect(cancelled==1,'R5: hiding cancels the job that was still reading',cancelled)
 -- Reopening publishes the same rows as a fresh read.
 L.Open(H,'dummy');Settle()
 local reopened=Rows()
 C.guard(reopened~='' and Fresh(nil,'')==reopened,'R5: reopening shows the rows of a fresh read',reopened:sub(1,60))
 -- A hide with nothing pending cancels nothing.
 before=P.WorkStats().cancellations or 0
 frame:Hide()
 C.guard((P.WorkStats().cancellations or 0)==before,'R5: a hide of a settled window cancels nothing')
 L.Open(H,'dummy');Settle()
end)

D.BeginDpsBoardCursor=begin
C.finish('(Leaderboard filter reuse while open; offline call counts, native NOT RUN)')
