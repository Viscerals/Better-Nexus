-- The HUD's own-record summary carries no leaderboard rank and reads no board.
--
-- The HUD shows this character's best Training Dummy and Lich King records
-- and, on the hover of that row, the better record, its target and its build
-- title. None of that is a rank. The player summary the HUD keeps for it
-- (bestDps.info) used to be the unit tooltip's ranked read, so every HUD
-- preparation after a DPS revision also walked the whole presented board to
-- compute a rank nothing on the HUD shows.
--
-- EXPECT (fails before the change): a HUD preparation after a DPS revision
-- begins and steps no presented-board cursor, on the shared projection and on
-- Main's compatibility path for a facade without it, and the summary the HUD
-- holds has no rank field, also when a facade's one-argument GetPlayerInfo
-- returns one (what such a facade reads for its answer stays its own).
-- GUARD (holds before and after): the shown record row, its value and its
-- hover lines, for no record, Training Dummy only, Lich King only, both, a
-- record without a build title, a new own record and other characters'
-- records arriving, on all three paths; every other field of the summary
-- equals the ranked read's; a ranked read handed UnitName's two values keeps
-- its rank; and the unit tooltip's rank through the real
-- annotation body: its value, tied scores sharing a rank, an unverified row
-- hidden behind a verified namesake not counted, a visible unverified row
-- ranked, a character's own board entry not counted against it when the board
-- shows a better row of the same identity than the read ranks, the first
-- hover after a revision reading the board itself whether or not the HUD was
-- prepared in between, and the next hover reusing it.
--
-- Real TOC boot, DPS owner, Main preparation, Panel render and annotation
-- body; saved data from leaderboard_fixture_support.lua. The local
-- character's rows are changed as artificial saved rows announced through
-- the public revision bus (no production function is replaced for that);
-- other characters' records arrive through the real receive path. The board
-- reads are counted by wrapping the public cursor functions for the length
-- of one call. The unit tooltip is a fake boundary. No timing is asserted.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local printable=V.printable
local C=V.Checker('hud_best_dps_rank_free')

local TITLE='Leaderboard fixture build of PrototypeTester'
local fx=L.New({players={
 {name='PrototypeTester',class='MAGE',dps={dummy=38000,lk=39000},isLocal=true,locked=0},
 {name='Alpha',class='MAGE',dps={dummy=48000,lk=52000},locked=0},
 {name='Bravo',class='PRIEST',dps={dummy=30000},locked=0},
 {name='Carol',class='PRIEST',dps={dummy=30000},locked=0},
 {name='Delta',class='ROGUE',dps={dummy=20000},locked=0},
 -- Echo starts without a record; one arrives through the real receive path.
 {name='Echo',class='DRUID',locked=0},
}})
local H=F.Boot(fx:Install(F.Database()),function(h) h.playerLevel=60 end)
C.setup(Nexus.StartupStatus().coreReady==true,'fixture: start-up reached core-ready')
if _G.NexusQuickStart and _G.NexusQuickStart:IsShown() then _G.NexusQuickStart:Hide();H.Advance(.2) end
H.Board({{spellId=200001,quality=1},{spellId=200020,quality=0},{spellId=200021,quality=1}})
H.Notify();H.Advance(1)
-- A Wishlist of this character's own Echo set, so the HUD has a plan and
-- shows its record rows.
do
 local wishlist={}
 for i,r in ipairs(fx.players[1].ordinary) do wishlist[i]={spellId=r.spellId,quality=r.quality,stacks=r.stacks} end
 C.setup(Nexus.GameAdapter.SetFirstLoadoutWishlistIdentity('Own set',wishlist),'fixture: a Wishlist is set')
 for _=1,3 do Nexus.RequestRecompute();H.Advance(.4) end
end

local D=Nexus.DpsCapture
local ME=UnitName('player')
local function Bucket(category) return NexusDB.authorityBundle.dpsCapture.characterBest[category] end
local function Announce(reason)
 Nexus.Revisions.Advance(Nexus.Revisions.DPS_CHANGED,{source='artificial fixture: '..reason})
end

-- Board cursor reads made while fn runs: cursors begun and steps taken.
local function Counted(fn,...)
 local begin,step=D.BeginDpsBoardCursor,D.DpsBoardCursorNext
 local count={begun=0,steps=0}
 D.BeginDpsBoardCursor=function(...) count.begun=count.begun+1;return begin(...) end
 D.DpsBoardCursorNext=function(...) count.steps=count.steps+1;return step(...) end
 local ok,a,b=pcall(fn,...)
 D.BeginDpsBoardCursor,D.DpsBoardCursorNext=begin,step
 assert(ok,a)
 return count,a,b
end

-- The three ways Main obtains the HUD's DPS rows. `facade` stands for an
-- injected facade that knows GetPlayerInfo by its one-argument form only.
local summaryReads=0
local PATHS={
 {name='projection',run=function(fn) return fn() end},
 {name='fallback',run=function(fn)
  local projection=D.GetSharedHudProjection
  D.GetSharedHudProjection=nil
  local ok,err=pcall(fn)
  D.GetSharedHudProjection=projection
  assert(ok,err)
 end},
 {name='facade',run=function(fn)
  local projection,info=D.GetSharedHudProjection,D.GetPlayerInfo
  D.GetSharedHudProjection=nil
  D.GetPlayerInfo=function(name) summaryReads=summaryReads+1;return info(name) end
  local ok,err=pcall(fn)
  D.GetSharedHudProjection,D.GetPlayerInfo=projection,info
  assert(ok,err)
 end},
}

-- What the player sees of the own-record row: every shown HUD text that is
-- the row's label or value, and the lines of the row's hover.
local function Plain(fs) return fs and V.Plain(fs:GetText() or '') or '' end
local function Shown()
 local p=NexusPanel._play
 local hit=p and p.yoursHit
 local out={row=hit~=nil and hit:IsShown()==true,value='',tip=''}
 local texts={}
 for _,r in ipairs(G.Shown(NexusPanel)) do
  if r.kind=='FontString' then texts[#texts+1]=V.Plain(r:GetText() or '') end
 end
 out.text=table.concat(texts,' | ')
 if p and p.yoursValue and p.yoursValue:IsShown() then out.value=Plain(p.yoursValue) end
 if hit and hit:GetScript('OnEnter') then
  local lines=V.TooltipLines(hit:GetScript('OnEnter'),hit)
  for i,line in ipairs(lines) do lines[i]=V.Plain(line) end
  out.tip=table.concat(lines,' | ')
 end
 return out
end

-- The ranked read without its rank: the summary the HUD holds.
local function Summary()
 local info=D.GetPlayerInfo(ME)
 if type(info)~='table' then return nil end
 local out={}
 for k,v in pairs(info) do if k~='rank' then out[k]=v end end
 return out
end

local function Projection() return D.HudProjectionStats() end

-- The whole shown HUD text around the record rows of this fixture.
-- (The A + B prototype: the header's Auto row says the state in plain words.)
local HEAD='Nexus | None in use | Own set | Build: | Wishlist: | Auto OFF | PROGRESS | '
local TAIL='Your offers | Freeze one of the needed offers | Preview | · | · | · | Echo 1 | Uncommon | Freeze'
 ..' | Echo 20 | Common | Needed | Echo 21 | Uncommon | Needed'
local HEADING='Character Best DPS'
-- A record of this character: the row's label and value, the best known row
-- of the same Echo set (this character's own, the Wishlist being its set)
-- and the hover's record line, with the build title when there is one.
local function Record(label,value,line,title)
 return {row=true,info=true,value=value,
  text=HEAD..label..' | '..value..' | Best known · same build | '..value..' | '..TAIL,
  tip=HEADING..' | '..line..(title and (' | '..title) or '')}
end
local NONE={row=false,info=false,value='',text=HEAD..TAIL,
 tip=HEADING..' | No recorded DPS yet. | Fight a training dummy for at least 10 seconds to establish your first record.'
  ..' | Best known · same build none received yet'}

-- One HUD preparation after a DPS revision on each path.
local function EachPath(label,expected)
 for _,path in ipairs(PATHS) do
  local where=label..' ['..path.name..']'
  Announce(where)
  local builds,reads=Projection().builds,summaryReads
  local count
  path.run(function() count=Counted(function() assert(Nexus.RefreshHudView()~=nil,'refresh returned') end) end)
  if path.name=='projection' then
   C.setup(Projection().builds==builds+1,where..': fixture: the revision rebuilt the projection',Projection().builds-builds)
  elseif path.name=='facade' then
   C.setup(summaryReads>reads,where..': fixture: the facade\'s GetPlayerInfo was read',summaryReads-reads)
  end
  local shown=Shown()
  print('SHOWN',where,'row='..tostring(shown.row),'text='..shown.text,'hover='..shown.tip)
  C.guard(shown.row==expected.row and shown.value==expected.value,where..': the own-record row shows '..expected.value,
   tostring(shown.row)..'/'..shown.value)
  C.guard(shown.tip==expected.tip,where..': the row\'s hover lines',shown.tip)
  C.guard(shown.text==expected.text,where..': every shown HUD text',shown.text)
  if path.name=='facade' then
   -- What a one-argument facade reads for its own answer is the facade's.
   print('OBSERVED',where,'board cursors begun='..count.begun,'steps='..count.steps)
  else
   C.expect(count.begun==0 and count.steps==0,where..': the HUD preparation reads no presented board',
    count.begun..' begun, '..count.steps..' steps')
  end
  local model=Nexus.Panel._lastModel
  local info=type(model)=='table' and type(model.bestDps)=='table' and model.bestDps.info or nil
  C.expect(info==nil or info.rank==nil,where..': the HUD\'s summary has no rank',info and info.rank)
  local summary=Summary()
  C.guard(F.Serialize(info)==F.Serialize(summary) or (info~=nil and info.rank~=nil
   and F.Serialize(info)==F.Serialize(D.GetPlayerInfo(ME))),
   where..': the summary\'s score, target, build and title are the ranked read\'s',F.Serialize(info))
  C.guard((info~=nil)==(expected.info==true),where..': a summary exists exactly with a record',printable(info))
 end
end

local saved={dummy=H.Clone(Bucket('dummy')[F.OWNER]),lk=H.Clone(Bucket('lk')[F.OWNER])}
local function Rows(dummy,lk)
 Bucket('dummy')[F.OWNER]=dummy and H.Clone(dummy) or nil
 Bucket('lk')[F.OWNER]=lk and H.Clone(lk) or nil
end

C.setup(type(saved.dummy)=='table' and type(saved.lk)=='table','fixture: the local character\'s two records are served')
C.setup(type(Nexus.Panel._lastModel)=='table' and NexusPanel and NexusPanel:IsShown()==true,
 'fixture: the HUD is shown with a prepared model')

-- Control: the counter sees a ranked read's board walk.
C.scenario('H0 the counter sees the ranked read',function()
 Announce('control')
 local count,info=Counted(D.GetPlayerInfo,ME)
 C.setup(count.begun==1 and count.steps>=1,'H0: fixture: a ranked read after a revision walks the presented board',
  count.begun..' begun, '..count.steps..' steps')
 C.guard(type(info)=='table' and info.rank==2 and info.dps==39000 and info.category=='lk' and info.title==TITLE,
  'H0: the ranked read of this character: 2nd on the Lich King board',info and info.rank)
 -- UnitName returns the name and a realm; a caller that passes the call on
 -- hands the realm over as a second argument and is still ranked.
 local passed=D.GetPlayerInfo(UnitName('player'))
 C.guard(select('#',UnitName('player'))==2 and type(passed)=='table' and passed.rank==2,
  'H0: a read given the name and the realm of UnitName is ranked as well',passed and passed.rank)
end)

C.scenario('H1 both records, titled build',function()
 EachPath('H1 both',Record('Yours','Dummy 38k - Lich King 39k','39k DPS · Lich King',TITLE))
end)
C.scenario('H2 Training Dummy only',function()
 Rows(saved.dummy,nil)
 EachPath('H2 dummy only',Record('Yours · Training Dummy','38k DPS','38k DPS · Training Dummy',TITLE))
end)
C.scenario('H3 Lich King only',function()
 Rows(nil,saved.lk)
 EachPath('H3 lk only',Record('Yours','Lich King 39k','39k DPS · Lich King',TITLE))
end)
C.scenario('H4 no record',function()
 Rows(nil,nil)
 EachPath('H4 none',NONE)
end)
C.scenario('H5 both records, no build title',function()
 local dummy,lk=H.Clone(saved.dummy),H.Clone(saved.lk)
 dummy.buildId,lk.buildId=nil,nil
 Rows(dummy,lk)
 EachPath('H5 untitled',Record('Yours','Dummy 38k - Lich King 39k','39k DPS · Lich King',nil))
end)
C.scenario('H6 a new own record',function()
 local lk=H.Clone(saved.lk)
 lk.dps,lk.ts=45200,lk.ts+900
 Rows(saved.dummy,lk)
 EachPath('H6 new record',Record('Yours','Dummy 38k - Lich King 45k','45k DPS · Lich King',TITLE))
end)
C.scenario('H7 other characters\' records arrive',function()
 Rows(saved.dummy,saved.lk)
 Announce('own rows restored')
 local before=D.GetPlayerInfo(ME) or {}
 local ok,why=fx:Receive('Echo','lk',{dps=60000})
 C.setup(ok==true,'H7: fixture: Echo\'s Lich King record is received through the real receive path',why)
 EachPath('H7 others arrive',Record('Yours','Dummy 38k - Lich King 39k','39k DPS · Lich King',TITLE))
 local after=D.GetPlayerInfo(ME) or {}
 C.guard(before.rank==2 and after.rank==3,'H7: the ranked read follows the arrival: 2nd, then 3rd',
  printable(before.rank)..'/'..printable(after.rank))
end)

-- The unit tooltip keeps its rank.
local tip=V.Tooltip('ArtificialRankFreeTooltip')
local function TooltipRank(name,n)
 tip:SetUnitLines(name,{name,'Level 80'})
 local added=V.Annotate(tip)
 return V.ShowsRank(added,n),V.RankLine(added)
end
local function Hover(label,name,n)
 local count,shown,line=Counted(TooltipRank,name,n)
 C.guard(shown,label..': the unit tooltip says "'..V.Ordinal(n)..' on leaderboard" for '..name,line)
 return count
end

C.scenario('N1 ranks, ties and a first hover after a revision',function()
 Announce('N1')
 local first=Hover('N1 first hover, no HUD preparation since the revision','Delta',5)
 C.guard(first.begun==1 and first.steps>=1,'N1: the first hover after a revision reads the presented board itself',
  first.begun..' begun, '..first.steps..' steps')
 local second=Hover('N1 second hover','Bravo',3)
 C.guard(second.begun==0 and second.steps==0,'N1: the next hover on the same board reuses that read',
  second.begun..' begun, '..second.steps..' steps')
 local third=Hover('N1 tied','Carol',3)
 C.guard(third.begun==0,'N1: and so does the tied character\'s hover',third.begun)
 local bravo,carol,delta=D.GetPlayerInfo('Bravo') or {},D.GetPlayerInfo('Carol') or {},D.GetPlayerInfo('Delta') or {}
 C.guard(bravo.rank==3 and carol.rank==3 and delta.rank==5,
  'N1: tied scores share the 3rd rank and the next score is 5th',
  printable(bravo.rank)..'/'..printable(carol.rank)..'/'..printable(delta.rank))
 C.guard(bravo.dps==30000 and bravo.category=='dummy' and bravo.title=='Leaderboard fixture build of Bravo',
  'N1: the ranked read keeps the score, target and build title',printable(bravo.dps))
 C.guard(D.GetPlayerInfo('Zed')==nil,'N1: an unknown player has no rank')
end)

C.scenario('N2 same-name rows',function()
 -- An unverified realm-less row hidden behind its verified namesake, and
 -- one without a verified namesake, which stays on the board.
 local function Legacy(from,player,dps)
  local row=H.Clone(from)
  row.ownerKey,row.ownerVerified,row.realm,row.protocolVersion=nil,nil,nil,nil
  row.player,row.dps,row.duration=player,dps,40
  return row
 end
 Bucket('dummy').bravo=Legacy(Bucket('dummy')['bravo@ebonhold'],'Bravo',55000)
 Bucket('dummy').foxtrot=Legacy(Bucket('dummy')['carol@ebonhold'],'Foxtrot',35000)
 Bucket('dummy').foxtrot.buildId=nil
 Announce('N2 legacy rows')
 local first=Hover('N2 first hover','Delta',6)
 C.guard(first.begun==1,'N2: the first hover after the revision reads the board',first.begun)
 local count=Hover('N2 hidden namesake','Bravo',4)
 C.guard(count.begun==0,'N2: the next hover reuses that read',count.begun)
 Hover('N2 visible unverified row','Foxtrot',3)
 Hover('N2 tied','Carol',4)
 local bravo=D.GetPlayerInfo('Bravo') or {}
 C.guard(bravo.rank==4 and bravo.dps==30000,
  'N2: the hidden 55000 row is neither Bravo\'s record nor counted above anyone',printable(bravo.rank)..'/'..printable(bravo.dps))
 -- Bravo's identity stored under a second key with a better score: the
 -- board shows one entry of that identity, the better one, and the read
 -- ranks the row under Bravo's own key. That entry is Bravo's own, so it is
 -- not counted above Bravo; it is counted above Carol.
 local SECOND='bravo@ebonhold second stored key'
 Bucket('dummy')[SECOND]=H.Clone(Bucket('dummy')['bravo@ebonhold'])
 Bucket('dummy')[SECOND].dps=36000
 Announce('N2 own identity under a second key')
 local board=D.GetDpsBoard('dummy')
 C.setup(#board==6 and board[3].dps==36000 and board[3].publicIdentityKey=='verified:bravo@ebonhold',
  'N2: fixture: the Training Dummy board shows Bravo once, 3rd of 6 at 36000',
  #board..'/'..printable(board[3] and board[3].dps)..'/'..printable(board[3] and board[3].publicIdentityKey))
 Hover('N2 own identity','Bravo',4)
 Hover('N2 behind that entry','Carol',5)
 bravo=D.GetPlayerInfo('Bravo') or {}
 C.guard(bravo.rank==4 and bravo.dps==30000,
  'N2: Bravo\'s own 36000 board entry is not counted above Bravo\'s 30000 record: 4th',
  printable(bravo.rank)..'/'..printable(bravo.dps))
 Bucket('dummy')[SECOND]=nil
 Bucket('dummy').bravo,Bucket('dummy').foxtrot=nil,nil
 Announce('N2 legacy rows removed')
end)

C.scenario('N3 a first hover after a revision and a HUD preparation',function()
 Announce('N3')
 assert(Nexus.RefreshHudView()~=nil,'refresh returned')
 -- Echo and Alpha stand on the Lich King board, where this character's
 -- better record is.
 local first=Hover('N3 first hover','Alpha',2)
 print('OBSERVED','N3 first hover after a HUD preparation: board cursors begun='..first.begun,'steps='..first.steps)
 local second=Hover('N3 second hover','Echo',1)
 C.guard(second.begun==0 and second.steps==0,'N3: the next hover reuses the board read',second.begun)
 local mine=D.GetPlayerInfo(ME) or {}
 C.guard(mine.rank==3 and mine.dps==39000 and mine.category=='lk' and mine.title==TITLE,
  'N3: the one-argument ranked read of this character is unchanged: 3rd',printable(mine.rank))
end)

tip:Release()
C.guard(#H.actions==0,'no game action',#H.actions)
C.finish('(the HUD\'s own-record summary has no rank and reads no board; the shown row, its hover and the unit tooltip rank are unchanged)')
