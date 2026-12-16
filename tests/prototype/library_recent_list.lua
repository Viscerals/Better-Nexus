-- The Build Library's first list is the recent list (display only): the
-- player's own builds, the builds shared or updated in the last 30 days, and
-- for each class the ten best ranked older builds, each row once. The older
-- builds stay stored and reachable: one chip of the filter row shows them
-- (the list as it was), a search always reads them, and a build opened by its
-- ID is shown whether the list holds it or not.
-- R1 the projection: the union without duplicates, the count it leaves out,
--    the class and DPS-record filters, the sort modes, a search and Mine; a
--    reader that does not ask for the recent list keeps the whole list.
-- R2 cache and age: a repeated read projects nothing; the list is projected
--    again once when a row passes 30 days, when a future stamp comes within a
--    day, and when a build arrives; not otherwise.
-- R3 the window: nothing is projected before it opens; the chip offers the
--    older builds with their count, shows them and takes them off again; a
--    search states that it includes them; Mine has no such chip; the choice
--    is not saved; a build opened by ID is shown; nothing is requested or
--    removed.
-- R4 a recent list that holds nothing names the older builds, not the
--    DPS-record filter.
-- R5 Russian: the chip's three labels are in Russian and inside their chip at
--    the default and the largest font scale.
-- R6 the Advanced peer report explains its selected build against the list
--    the window shows (the recent list, the older builds, a search), reads
--    only, and projects nothing itself.
-- R7 every shipped language: the chip's three labels fit their chip at the
--    largest font scale.
-- EXPECT is the new behaviour: at the baseline (9adbdd48, where the Library
-- lists every build) R1 and R2 fail on it, and R3 to R7 stop at the missing
-- chip before most of their checks run. Real TOC boot, catalog, DPS owner,
-- projection, controller and window; real clicks; synthetic players
-- (leaderboard_fixture_support.lua). Text fit is measured with
-- layout_geometry_support's font models: native pixels and the native client
-- are NOT TESTED here.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local LF=dofile('tests/prototype/library_filter_support.lua')
local C=V.Checker('library_recent_list')
local printable=V.printable

local NOW,DAY=1700001000,86400
local H,fx,requests,clock,ids

-- 26 builds. A build is ranked as the Library's DPS order ranks it: by the
-- pair of a Training Dummy and a Lich King record this client has for it; one
-- record alone ranks nothing there. Shown by the recent list (17): the own
-- old build; the ten best of thirteen old ranked Mage builds; both old ranked
-- Priest builds; two recent unranked builds; one recent, weakly ranked Mage
-- build; one unranked build ten minutes inside the 30 days. Left out (9): the
-- three weakest old ranked Mage builds, an old Priest build with one record,
-- four old builds with none and one stamped ten days ahead of this client's
-- clock.
local function Letter(i) return string.char(96+i) end
local function Players()
 local p={{name='PrototypeTester',class='MAGE',isLocal=true,stamp=NOW-100*DAY}}
 for i=1,13 do
  p[#p+1]={name='Oldmage'..Letter(i),class='MAGE',stamp=NOW-(40+i)*DAY,
   dps={lk=20000+i*100,dummy=15000+i}}
 end
 for i=1,3 do p[#p+1]={name='Oldpriest'..Letter(i),class='PRIEST',stamp=NOW-60*DAY,dps={dummy=9000+i,lk=i<3 and 9500+i or nil}} end
 for i=1,4 do p[#p+1]={name='Oldplain'..Letter(i),class=i%2==0 and 'MAGE' or 'ROGUE',stamp=NOW-90*DAY} end
 for i=1,2 do p[#p+1]={name='Newplain'..Letter(i),class='ROGUE',stamp=NOW-5*DAY} end
 p[#p+1]={name='Newmage',class='MAGE',stamp=NOW-2*DAY,dps={lk=100,dummy=90}}
 p[#p+1]={name='Futureplain',class='ROGUE',stamp=NOW+10*DAY}
 p[#p+1]={name='Edgeplain',class='ROGUE',stamp=NOW-30*DAY+600}
 return p
end
local function Names(prefix,first,last)
 local out={}
 for i=first,last do out[#out+1]=prefix..Letter(i) end
 return out
end
local function Join(...)
 local out={}
 for _,list in ipairs({...}) do for _,name in ipairs(list) do out[#out+1]=name end end
 return out
end
local RECENT=Join({'PrototypeTester'},Names('Oldmage',4,13),Names('Oldpriest',1,2),Names('Newplain',1,2),{'Newmage','Edgeplain'})

-- The fixture's builds carry each player's own stamp, and this client's
-- clock is the one the test moves.
local function Boot(players,language)
 local db=F.Database()
 if language then db.settings.uiLanguage=language end
 fx=L.New({players=players})
 ids={}
 for i,p in ipairs(players) do
  local b=fx.builds[fx.players[i].buildId]
  b.postedAt,b.lastModified=p.stamp,p.stamp
  ids[p.name]=b.id
 end
 -- The font object G.UseFont supplies belongs to one boot's harness: a
 -- later boot gets its own, or the layout would not read the font scale.
 NexusFontNormal=nil
 H=F.Boot(fx:Install(db),function(h) h.playerLevel=60 end)
 for _=1,400 do H.Advance(.05,.05) end
 clock=NOW
 time=function() return clock end
 requests=0
 local request=Nexus.Sync.RequestSync
 Nexus.Sync.RequestSync=function(...) requests=requests+1;return request(...) end
end

-- Every page of the real projection for these filters: the listed IDs in
-- order, and the summary.
local function Project(filters)
 local P=Nexus.ViewProjections
 local out,page,summary={},1,nil
 repeat
  local f={}
  for k,v in pairs(filters) do f[k]=v end
  f.page=page
  local rows
  for _=1,4000 do
   rows,summary=P.RequestBuilds(f)
   if rows then break end
   P.PumpBuilds()
  end
  assert(rows,'the projection did not publish')
  for _,b in ipairs(rows) do out[#out+1]=b.id end
  page=page+1
 until page>(summary.pageCount or 1)
 return out,summary
end
-- Whether `listed` holds exactly the builds of `names`, each once.
local function Same(listed,names)
 local want,seen,bad={},{},{}
 for _,name in ipairs(names) do want[assert(ids[name],name)]=name end
 for _,id in ipairs(listed) do
  if seen[id] then bad[#bad+1]='twice '..printable(id) end
  seen[id]=true
  if not want[id] then bad[#bad+1]='extra '..printable(id) end
 end
 for id,name in pairs(want) do if not seen[id] then bad[#bad+1]='missing '..name end end
 return #bad==0,#listed..' listed; '..table.concat(bad,', ')
end
local function Has(listed,name)
 for _,id in ipairs(listed) do if id==ids[name] then return true end end
 return false
end
local function Settle()
 for _=1,4000 do
  local d=Nexus.CommunityBuilds.DiagnosticSnapshot()
  if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then return true end
  H.Advance(.05,.05)
 end
 return false
end
local function Results()
 Settle()
 return Nexus.CommunityBuilds.DiagnosticSnapshot().resultCount
end
local function ChipText(f)
 local chip=LF.Chip(f,'older')
 return LF.InForce(f,'older') and V.Plain(chip:GetText()) or nil
end

local ALL={currentClassOnly=false,qualifiedOnly=false}
local RECENT_ALL={currentClassOnly=false,qualifiedOnly=false,recentOnly=true}

C.scenario('R1 the recent list is the union, once each',function()
 Boot(Players())
 local every,all=Project(ALL)
 if not C.setup(#every==26 and time()==NOW,'R1: fixture: 26 builds are admitted and the clock is the test\'s',#every) then return end
 C.guard(all.olderHiddenCount==nil,'R1: a reader that does not ask keeps the whole list, with no older count')
 local listed,summary=Project(RECENT_ALL)
 local ok,why=Same(listed,RECENT)
 C.expect(ok,'R1: own, recent and the ten best ranked older builds of each class, each once',why)
 C.expect(summary.olderHiddenCount==9 and summary.filteredTotal==17,
  'R1: the summary counts the 9 older builds left out',printable(summary.olderHiddenCount)..' of '..printable(summary.filteredTotal))
 C.guard(summary.filterMatchedCount==26 and summary.total==26,'R1: the matched and total counts are those of the whole list',summary.filterMatchedCount)
 -- The order is the canonical one of the sort in force, on the same rows.
 C.guard(listed[1]==ids.Oldmagem and listed[10]==ids.Oldmaged,'R1: the DPS order leads with the best ranked older builds',printable(listed[1]))
 for _,mode in ipairs({'recent','title'}) do
  local sorted=Project({currentClassOnly=false,recentOnly=true,sortMode=mode})
  local same,detail=Same(sorted,RECENT)
  C.expect(same,'R1: sort "'..mode..'" lists the same builds',detail)
 end
 -- The ordinary filters still narrow first.
 local mage,mageSummary=Project({currentClassOnly=true,recentOnly=true})
 ok,why=Same(mage,Join({'PrototypeTester','Newmage'},Names('Oldmage',4,13)))
 C.expect(ok and mageSummary.olderHiddenCount==5,'R1: the class filter: the class\'s own recent and ten best older builds, 5 left out',
  why..'; '..printable(mageSummary.olderHiddenCount))
 local both,bothSummary=Project({currentClassOnly=false,qualifiedOnly=true,recentOnly=true})
 ok,why=Same(both,Join(Names('Oldmage',4,13),Names('Oldpriest',1,2),{'Newmage'}))
 C.expect(ok and bothSummary.olderHiddenCount==3,'R1: the DPS-record filter: the recent and ten best older builds with both records, 3 left out',
  why..'; '..printable(bothSummary.olderHiddenCount))
 -- A search and Mine read the whole list.
 local found,foundSummary=Project({currentClassOnly=false,recentOnly=true,search='oldplain'})
 ok,why=Same(found,Names('Oldplain',1,4))
 C.guard(ok and foundSummary.olderHiddenCount==nil,'R1: a search finds the older builds the recent list leaves out',why)
 local mine=Project({currentClassOnly=false,recentOnly=true,scope='mine'})
 C.guard(Has(mine,'PrototypeTester') and not Has(mine,'Newmage'),'R1: Mine lists the own builds as before',#mine)
 local shared=L.CommunityIds(H)
 C.guard(L.Count(shared)==26,'R1: the test support\'s own reader still lists every build',L.Count(shared))
 local explain=Nexus.ViewProjections.ExplainBuild
 Project(RECENT_ALL)
 C.expect(explain(ids.Oldplaina,RECENT_ALL)=='older build: not in the recent list','R1: the selected-build explanation names an older build',
  explain(ids.Oldplaina,RECENT_ALL))
 C.guard(explain(ids.Oldmagem,RECENT_ALL)=='included on current page','R1: and a listed one as before',explain(ids.Oldmagem,RECENT_ALL))
end)

C.scenario('R2 cache and age transitions',function()
 Boot(Players())
 local P=Nexus.ViewProjections
 local listed=Project(RECENT_ALL)
 if not C.setup(#listed>0 and P.BuildsCurrent(RECENT_ALL),'R2: fixture: the recent list is published and current') then return end
 local function Work() local s=P.WorkStats();return s.publications,s.sourceRows end
 local publications,sourceRows=Work()
 Project(RECENT_ALL)
 local p2,s2=Work()
 C.guard(p2==publications and s2==sourceRows and P.BuildsCurrent(RECENT_ALL),'R2: a repeated read projects nothing',p2-publications)
 clock=NOW+300
 C.guard(P.BuildsCurrent(RECENT_ALL),'R2: five minutes later, with no row changing age, the list is current')
 -- Edgeplain passes 30 days.
 clock=NOW+700
 C.expect(not P.BuildsCurrent(RECENT_ALL),'R2: once a row passes 30 days the published list is no longer current')
 local aged,agedSummary=Project(RECENT_ALL)
 local p3=Work()
 C.expect(not Has(aged,'Edgeplain') and #aged==16 and agedSummary.olderHiddenCount==10 and p3==publications+1,
  'R2: one new projection leaves that build out',#aged..' listed, '..(p3-publications)..' publication(s)')
 clock=NOW+4300
 Project(RECENT_ALL)
 local p4=Work()
 C.guard(P.BuildsCurrent(RECENT_ALL) and p4==p3,'R2: an hour later nothing is projected again',p4-p3)
 -- The build stamped ten days ahead comes within a day of the clock.
 clock=NOW+9*DAY+60
 C.expect(not P.BuildsCurrent(RECENT_ALL),'R2: a future stamp coming within a day is an age transition too')
 local later=Project(RECENT_ALL)
 C.guard(Has(later,'Futureplain') and Has(later,'Newmage'),'R2: that build is then listed as recent',#later)
 -- A changed input: a build arrives through the real inbound path.
 local before=Work()
 local late=L.New({idPrefix='late-',players={{name='Lateplain',class='ROGUE'}}})
 local lateBuild=late.builds[late.players[1].buildId]
 lateBuild.postedAt,lateBuild.lastModified=clock,clock
 local outcome=late:Inbound(H)
 if C.setup(outcome.builds[1] and outcome.builds[1].ok==true,'R2: fixture: the arriving build is admitted',
  outcome.builds[1] and printable(outcome.builds[1].why)) then
  C.guard(not P.BuildsCurrent(RECENT_ALL),'R2: an arriving build makes the published list not current')
  local arrived=Project(RECENT_ALL)
  local found=false
  for _,id in ipairs(arrived) do if id==lateBuild.id then found=true end end
  C.guard(found and #arrived==#later+1 and Work()==before+1,'R2: one projection lists the arrived recent build',#arrived)
 end
end)

C.scenario('R3 the window offers, shows and takes off the older builds',function()
 Boot(Players())
 local P=Nexus.ViewProjections
 local idle=P.WorkStats()
 C.guard(idle.publications==0 and idle.sourceRows==0,'R3: nothing is projected before the Library opens',idle.sourceRows)
 local available=Nexus.BuildCatalog.Status().availableCount
 Nexus.CommunityBuilds.Show()
 local f=NexusCommunityBuildsFrame
 if not C.setup(Settle() and f:IsShown(),'R3: fixture: the Build Library is open') then return end
 LF.Set(f,'class',false)
 C.expect(Results()==17 and ChipText(f)=='Show older builds: 9','R3: all classes: 17 builds and the offer of the 9 older ones',
  printable(Results())..' / '..printable(ChipText(f)))
 C.expect(LF.Chip(f,'older'):IsEnabled()==1 or LF.Chip(f,'older'):IsEnabled()==true,'R3: the offer is a button')
 LF.Set(f,'class',true)
 C.expect(Results()==12 and ChipText(f)=='Show older builds: 5','R3: the class filter: 12 builds and the offer of 5',
  printable(Results())..' / '..printable(ChipText(f)))
 LF.Set(f,'class',false);Settle()
 LF.Chip(f,'older'):Click()
 C.expect(Results()==26 and ChipText(f)=='Older builds shown  x','R3: a click lists every build and the chip says so',
  printable(Results())..' / '..printable(ChipText(f)))
 local saved=type(NexusDB.buildFilters)=='table' and NexusDB.buildFilters or {}
 C.guard(saved.recentOnly==nil and saved.showOlder==nil,'R3: the choice is not saved')
 -- With the older builds shown, a search keeps the chip that takes them off.
 f._searchBox:SetText('oldplain')
 C.expect(Results()==4 and ChipText(f)=='Older builds shown  x','R3: a search of the whole list keeps that chip',printable(ChipText(f)))
 LF.Set(f,'search',false);Settle()
 LF.Chip(f,'older'):Click()
 C.expect(Results()==17 and ChipText(f)=='Show older builds: 9','R3: the chip\'s click returns to the recent list',
  printable(Results())..' / '..printable(ChipText(f)))
 -- A search from the recent list reads the older builds and says so.
 f._searchBox:SetText('oldplain')
 local enabled=LF.Chip(f,'older'):IsEnabled()
 C.expect(Results()==4 and ChipText(f)=='Search includes older builds' and (enabled==0 or enabled==false or enabled==nil),
  'R3: a search finds the 4 older builds and states its scope, not as a button',printable(Results())..' / '..printable(ChipText(f)))
 LF.Set(f,'search',false)
 C.expect(Results()==17 and ChipText(f)=='Show older builds: 9','R3: without the search the recent list and its offer return',printable(ChipText(f)))
 -- Mine has every own build and no such chip.
 LF.Set(f,'mine',true);Settle()
 C.expect(ChipText(f)==nil,'R3: Mine has no older-builds chip',printable(ChipText(f)))
 LF.Set(f,'mine',false)
 C.expect(Results()==17 and ChipText(f)=='Show older builds: 9','R3: back from Mine the offer returns',printable(ChipText(f)))
 -- The hover says what the list holds.
 local lines={}
 local add,show=GameTooltip.AddLine,GameTooltip.Show
 GameTooltip.AddLine=function(self,text,...) lines[#lines+1]=tostring(text);return add(self,text,...) end
 LF.Chip(f,'older'):GetScript('OnEnter')(LF.Chip(f,'older'))
 GameTooltip.AddLine=add
 GameTooltip:Hide()
 C.expect(lines[1]=='Show older builds: 9' and tostring(lines[2]):find('last 30 days',1,true)~=nil,'R3: the chip\'s hover explains the list',table.concat(lines,' | '))
 -- A build the list leaves out still opens by its ID.
 Nexus.CommunityBuilds.ShowBuild(ids.Oldplaina)
 Settle();for _=1,10 do H.Advance(.05,.05) end
 local detail=f._detailPanel
 C.guard(detail:IsShown() and detail._nexusShownId==ids.Oldplaina,'R3: a build opened by ID is shown though the list leaves it out',
  printable(detail._nexusShownId))
 C.expect(Results()==17,'R3: and the list stays the recent list',Results())
 -- The open window follows an age transition by itself.
 clock=NOW+700
 for _=1,200 do H.Advance(.05,.05) end
 C.expect(Results()==16 and ChipText(f)=='Show older builds: 10','R3: the open window drops a build that passed 30 days and counts it',
  printable(Results())..' / '..printable(ChipText(f)))
 C.guard(Nexus.BuildCatalog.Status().availableCount==available and requests==0,'R3: no build was removed and nothing was requested',requests)
 Nexus.CommunityBuilds.Hide()
end)

C.scenario('R4 an empty recent list names the older builds',function()
 Boot({{name='Oldplaina',class='MAGE',stamp=NOW-90*DAY},{name='Oldplainb',class='MAGE',stamp=NOW-80*DAY}})
 Nexus.CommunityBuilds.Show()
 local f=NexusCommunityBuildsFrame
 if not C.setup(Settle() and f:IsShown(),'R4: fixture: the Build Library is open') then return end
 local text=V.Plain(f._emptyState:GetText() or '')
 C.expect(Results()==0 and f._emptyState:IsShown() and text:find('Show older builds: 2',1,true)~=nil,
  'R4: the empty list names the offer of the 2 older builds',text)
 C.guard(text:find(Nexus.Localization.Text('library.tooltip.require_both_records'),1,true)==nil,'R4: and not the DPS-record filter')
 -- A build opened by ID is shown beside the empty list.
 Nexus.CommunityBuilds.ShowBuild(ids.Oldplaina)
 Settle();for _=1,10 do H.Advance(.05,.05) end
 C.guard(f._detailPanel:IsShown() and f._detailPanel._nexusShownId==ids.Oldplaina and Results()==0,
  'R4: a build opened by ID is shown though the recent list is empty',printable(f._detailPanel._nexusShownId))
 LF.Chip(f,'older'):Click()
 C.guard(Results()==2 and not f._emptyState:IsShown(),'R4: the click lists both builds',Results())
 Nexus.CommunityBuilds.Hide()
end)

-- A chip holds its label when the label's visible characters at the model's
-- width, with the chip's padding, are no wider than the chip.
local function Holds(region,root,model,padding)
 local r=G.Rect(region,root)
 local need=G.Length(G.Visible(region:GetText() or ''))*model.char+padding
 return need<=r[3]-r[1]+0.5,string.format('%s needs %.0f of %.0f',printable(G.Visible(region:GetText() or '')),need,r[3]-r[1])
end
local function Cyrillic(text) return tostring(text):find('[\208\209][\128-\191]')~=nil end
local function RussianChip(tag,model,width,height)
 G.UseFont(model);UIParent:SetSize(width,height)
 Nexus.CommunityBuilds.Show()
 local f=NexusCommunityBuildsFrame
 if not C.setup(Settle() and f:IsShown(),tag..': fixture: the Build Library is open') then return end
 local surface=f._content or f
 local window={0,0,surface:GetWidth(),surface:GetHeight()}
 local chip=LF.Chip(f,'older')
 local function State(state)
  Settle();Nexus.CommunityBuilds.Refresh();for _=1,6 do H.Advance(.05,.05) end
  if not C.expect(LF.InForce(f,'older'),tag..': '..state..': the chip is shown') then return end
  local ok,why=Holds(chip,surface,model,20)
  C.expect(Cyrillic(chip:GetText()) and ok,tag..': '..state..': the chip holds its Russian label',why)
  local rect=G.Rect(chip,surface)
  local bad={}
  if not G.Inside(rect,window) then bad[#bad+1]='outside '..G.Text(rect) end
  for _,name in ipairs({'class','qualified','mine','search'}) do
   if LF.InForce(f,name) and not G.Apart(rect,G.Rect(LF.Chip(f,name),surface)) then bad[#bad+1]='over the '..name..' chip' end
  end
  for _,name in ipairs({'_addFilterBtn','_searchBox','_sortToggle','_resultText','_listClip'}) do
   if not G.Apart(rect,G.Rect(f[name],surface)) then bad[#bad+1]='over '..name end
  end
  C.expect(#bad==0,tag..': '..state..': the chip stands apart inside the window',table.concat(bad,'; '))
 end
 State('offer')
 f._searchBox:SetText('Проверка длинного поискового запроса')
 State('search')
 LF.Set(f,'search',false);Settle()
 chip:Click()
 State('shown')
 chip:Click();Settle()
 Nexus.CommunityBuilds.Hide()
end
C.scenario('R5 Russian labels fit',function()
 Boot(Players(),'ruRU')
 if not C.setup(Nexus.Localization.ActiveLanguage()=='ruRU','R5: fixture: a Russian session',Nexus.Localization.ActiveLanguage()) then return end
 RussianChip('R5 default 1366x768',G.MODELS.default,1366,768)
 RussianChip('R5 2.0 scale 800x600',G.MODELS.double,800,600)
 G.UseFont(G.MODELS.default);UIParent:SetSize(1366,768)
end)

-- The report's own line for the selected build.
local function ReportLine()
 return (tostring(Nexus.PeerDebug.Report()):match('selected_build=[^'..string.char(10)..']*') or '')
end
C.scenario('R6 the peer report explains against the shown list',function()
 Boot(Players())
 local P=Nexus.ViewProjections
 if not C.setup(Nexus.PeerDebug.Start('')~=false,'R6: fixture: a peer test session is started') then return end
 Nexus.PeerDebug.SelectBuild(ids.Oldmagem)
 local line=ReportLine()
 local idle=P.WorkStats()
 C.guard(line:find('community=projection pending',1,true)~=nil and idle.publications==0 and idle.sourceRows==0,
  'R6: before the Library opens the report says pending and projects nothing',line)
 Nexus.CommunityBuilds.Show()
 local f=NexusCommunityBuildsFrame
 if not C.setup(Settle() and f:IsShown(),'R6: fixture: the Build Library is open') then return end
 LF.Set(f,'class',false)
 if not C.setup(Results()==17,'R6: fixture: the recent list of all classes is shown',Results()) then return end
 local work=P.WorkStats()
 C.expect(ReportLine():find('community=included on current page',1,true)~=nil,'R6: a build the recent list shows is reported as included',ReportLine())
 Nexus.PeerDebug.SelectBuild(ids.Oldplaina)
 C.expect(ReportLine():find('community=older build: not in the recent list',1,true)~=nil,'R6: a build it leaves out is reported as an older build',ReportLine())
 LF.Chip(f,'older'):Click()
 if C.setup(Results()==26,'R6: fixture: the older builds are shown',Results()) then
  Nexus.PeerDebug.SelectBuild(ids.Oldmagem)
  C.expect(ReportLine():find('community=included on current page',1,true)~=nil,'R6: with the older builds shown a first-page build is included',ReportLine())
  Nexus.PeerDebug.SelectBuild(ids.Oldplaina)
  C.expect(ReportLine():find('community=outside current page',1,true)~=nil,'R6: and an unranked older build is on a later page',ReportLine())
  LF.Chip(f,'older'):Click();Settle()
 end
 f._searchBox:SetText('oldplaina')
 if C.setup(Results()==1,'R6: fixture: the search finds the one older build',Results()) then
  C.expect(ReportLine():find('community=included on current page',1,true)~=nil,'R6: a searched older build is reported as included',ReportLine())
  Nexus.PeerDebug.SelectBuild(ids.Oldmagem)
  C.expect(ReportLine():find('community=search filter',1,true)~=nil,'R6: and a build the search excludes by the search',ReportLine())
 end
 local after=P.WorkStats()
 C.guard(requests==0,'R6: the reports requested nothing',requests)
 LF.Set(f,'search',false);Settle()
 Nexus.CommunityBuilds.Hide()
 -- Reading the report itself never projects: the same counters before and
 -- after four reports with nothing else happening.
 local before=P.WorkStats()
 for _=1,4 do ReportLine() end
 local done=P.WorkStats()
 C.guard(done.publications==before.publications and done.sourceRows==before.sourceRows and done.acquisitions==before.acquisitions,
  'R6: reading the report projects and reads nothing',done.sourceRows-before.sourceRows)
 C.guard(after.publications>=work.publications,'R6: fixture: the window published its own lists')
end)

-- Every shipped language at the largest font scale: each state's label is
-- inside its chip (the chip is at most 460 px wide there).
local function LargestScaleChip(language)
 Boot(Players(),language~='enUS' and language or nil)
 if not C.setup(Nexus.Localization.ActiveLanguage()==language,'R7 '..language..': fixture: the session language',Nexus.Localization.ActiveLanguage()) then return end
 -- Laid out once at the default scale first, as R5 does: the window then
 -- re-lays for the larger font and the smaller screen.
 G.UseFont(G.MODELS.default);UIParent:SetSize(1366,768)
 Nexus.CommunityBuilds.Show();Settle();Nexus.CommunityBuilds.Hide()
 local model=G.MODELS.double
 G.UseFont(model);UIParent:SetSize(800,600)
 Nexus.CommunityBuilds.Show()
 local f=NexusCommunityBuildsFrame
 if not C.setup(Settle() and f:IsShown(),'R7 '..language..': fixture: the Build Library is open') then return end
 local surface=f._content or f
 local chip=LF.Chip(f,'older')
 local function State(state)
  Settle();Nexus.CommunityBuilds.Refresh();for _=1,6 do H.Advance(.05,.05) end
  if not C.expect(LF.InForce(f,'older'),'R7 '..language..': '..state..': the chip is shown') then return end
  local ok,why=Holds(chip,surface,model,20)
  C.expect(ok,'R7 '..language..': '..state..': the chip holds its whole label at the largest scale',why)
 end
 LF.Set(f,'class',false)
 State('offer')
 f._searchBox:SetText('zz')
 State('search')
 LF.Set(f,'search',false);Settle()
 chip:Click()
 State('shown')
 Nexus.CommunityBuilds.Hide()
 G.UseFont(G.MODELS.default);UIParent:SetSize(1366,768)
end
for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 C.scenario('R7 '..language..' labels fit at the largest scale',function() LargestScaleChip(language) end)
end

C.finish()
