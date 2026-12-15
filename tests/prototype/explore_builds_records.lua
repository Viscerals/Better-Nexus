-- Explore is one workspace with two views, Builds (the Build Library window)
-- and Records (the Leaderboard window), under the one Explore tab.
-- E1 the old routes still arrive: /nexus builds, /nexus leaderboard, the
--    workspace routes and the panel's Explore hub open the view they opened
--    before, with that view selected in the switch; nothing is requested.
-- E2 the switch changes the view only: the three record categories belong to
--    Records, each view keeps its own filters, and no request is made.
-- E3 Builds: each filter in force is a removable chip, the "+" menu holds the
--    rest, and taking a chip off (search included) restores the results.
-- E4 Builds list states: populated, updating, no match (naming the filters in
--    force) and the empty library with its one Sync Now.
-- E5 the Sync strip: counters behind Details, Sync mode and Share in the
--    menu, and one request for one Sync Now click.
-- E6 Records: class and search chips, the empty list naming its filter.
-- E7 Russian: the chips, the switch and the strip hold their Cyrillic labels
--    apart and inside the window, also at the largest font scale in 800x600.
-- Real TOC boot, catalog, projections, controllers and both windows; real
-- clicks. Synthetic players (leaderboard_fixture_support.lua). Text fit is
-- measured with layout_geometry_support's font models: native pixels, the
-- native client and real Sync delivery are NOT TESTED here.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local LF=dofile('tests/prototype/library_filter_support.lua')
local C=V.Checker('explore_builds_records')
local printable=V.printable

local H,fx,requests
local function Players()
 return {
  {name='PrototypeTester',class='MAGE',isLocal=true,variant=30,ordinary=60},
  {name='Magepair',class='MAGE',variant=1,dps={dummy=43000,lk=44000}},
  {name='Magedummy',class='MAGE',variant=2,dps={dummy=41000}},
  {name='Priestpair',class='PRIEST',variant=3,dps={dummy=40000,lk=39000}},
 }
end
-- Every Sync request the session makes is counted at the owner's entry.
local function Boot(players,language)
 -- The accepted format-5 profile: Sync is Manual, so nothing is requested or
 -- sent unless a check clicks for it.
 local db=F.Database()
 if language then db.settings.uiLanguage=language end
 if players then fx=L.New({players=players});db=fx:Install(db) else fx=nil end
 H=F.Boot(db,function(h) h.playerLevel=60 end)
 for _=1,400 do H.Advance(.05,.05) end
 requests=0
 local request=Nexus.Sync.RequestSync
 Nexus.Sync.RequestSync=function(...) requests=requests+1;return request(...) end
end
local function Library() return NexusCommunityBuildsFrame end
local function Records() return NexusLeaderboardFrame end
local function Settle()
 for _=1,4000 do
  local d=Nexus.CommunityBuilds.DiagnosticSnapshot()
  if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then return true end
  H.Advance(.05,.05)
 end
 return false
end
-- The players whose build cards the Build Library binds, by name.
local function Listed()
 local ids={}
 for step=0,20 do
  Nexus.CommunityBuilds.ScrollTo(step*92)
  for _=1,3 do H.Advance(.05,.05) end
  for _,f in ipairs(H.frames) do if f.buildId and f:IsVisible() then ids[f.buildId]=true end end
 end
 Nexus.CommunityBuilds.ScrollTo(0);H.Advance(.05,.05)
 local names={}
 for _,p in ipairs(fx.players) do if ids[p.buildId] then names[#names+1]=p.name end end
 table.sort(names)
 return table.concat(names,',')
end
local function Ranked()
 local names={}
 for i,r in ipairs((L.RenderedRows(H))) do names[i]=V.Plain(r.player) end
 table.sort(names)
 return table.concat(names,',')
end
local function Quiet() return requests..'/'..#H.sent..'/'..#H.actions end
-- Selected: the gold, disabled choice. Offered: the plain, enabled one.
local function Selected(button,label) return button:GetText()=='|cffffd200'..label..'|r' and not button:IsEnabled() and button:IsShown() end
local function Offered(button,label) return button:GetText()==label and button:IsEnabled() and button:IsShown() end
local function ViewState(frame,view)
 local T=Nexus.Localization.Text
 local tabs,views=frame._workspaceTabs,frame._workspaceViews
 if not (tabs and views) then return false,'no tabs or view switch' end
 local builds,records=T('leaderboard.button.nav_builds'),T('workspace.tab.records')
 local ok=Selected(tabs.builds,T('workspace.tab.explore')) and Offered(tabs.plan,T('workspace.tab.plan'))
  and not (tabs.records and tabs.records:IsShown())
  and (view=='builds' and Selected(views.builds,builds) and Offered(views.records,records)
   or view=='records' and Selected(views.records,records) and Offered(views.builds,builds))
 return ok,printable(tabs.builds:GetText())..' | '..printable(views.builds:GetText())..' | '..printable(views.records:GetText())
end
local function Only(view)
 local library,records=Library(),Records()
 local shownLibrary=library~=nil and library:IsShown()
 local shownRecords=records~=nil and records:IsShown()
 if view=='builds' then return shownLibrary and not shownRecords end
 if view=='records' then return shownRecords and not shownLibrary end
 return not shownLibrary and not shownRecords
end

Boot(Players())
C.setup(Nexus.StartupStatus().coreReady==true,'fixture: start-up reached core-ready')

C.scenario('E1 the old routes open their view of Explore',function()
 local q=Quiet()
 SlashCmdList.NEXUS('builds')
 C.expect(Only('builds'),'E1: /nexus builds opens the Builds view')
 C.expect(ViewState(Library(),'builds'),'E1: there Explore is the open tab and Builds the selected view',select(2,ViewState(Library(),'builds')))
 SlashCmdList.NEXUS('builds')
 C.guard(Only(nil),'E1: /nexus builds again closes it (the toggle it was)')
 SlashCmdList.NEXUS('leaderboard')
 for _=1,40 do H.Advance(.05,.05) end
 C.expect(Only('records'),'E1: /nexus leaderboard opens the Records view, not the Builds view')
 C.expect(ViewState(Records(),'records'),'E1: there Explore is the open tab and Records the selected view',select(2,ViewState(Records(),'records')))
 SlashCmdList.NEXUS('leaderboard')
 C.guard(Only(nil),'E1: /nexus leaderboard again closes it')
 local W=Nexus.FullUIWorkspaces
 C.expect(W.Show('records')==true and Only('records'),'E1: the workspace route "records" opens the Records view')
 C.expect(W.Show('builds')==true and Only('builds'),'E1: the workspace route "builds" replaces it with the Builds view')
 C.expect(W.ShowExplore('records')==true and Only('records'),'E1: ShowExplore("records") opens Records')
 C.expect(W.ShowExplore()==true and Only('builds'),'E1: ShowExplore() opens Builds')
 Nexus.CommunityBuilds.Hide()
 C.expect(Nexus.Panel.ShowHub('explore')==true and Only('builds'),'E1: the panel\'s Explore hub opens the Builds view')
 -- The panel's own rows to the Leaderboard: Records under Options > More
 -- help and windows, and Leaderboard in the Explore hub's menu.
 local T=Nexus.Localization.Text
 local routes={
  {'the Records row of the Options menu',Nexus.Panel.MoreWindowsItems(),T('workspace.tab.records')},
  {'the Leaderboard row of the Explore hub menu',Nexus.Panel.HubMenuItems('explore'),T('panel.menu.leaderboard')},
 }
 for _,route in ipairs(routes) do
  local row
  for _,item in ipairs(route[2] or {}) do if item.text==route[3] then row=item end end
  if C.setup(row~=nil and type(row.func)=='function','E1: fixture: '..route[1]..' exists') then
   row.func()
   for _=1,40 do H.Advance(.05,.05) end
   C.expect(Only('records') and ViewState(Records(),'records'),'E1: '..route[1]..' opens the Records view')
   Nexus.Leaderboard.Hide()
  end
 end
 Nexus.Leaderboard.Hide()
 C.guard(Quiet()==q,'E1: opening and closing by every route requested, sent and did nothing',q..' -> '..Quiet())
end)

C.scenario('E2 the switch changes the view only',function()
 Nexus.CommunityBuilds.Show()
 if not C.setup(Settle() and Only('builds'),'E2: fixture: the Builds view is open and published') then return end
 local library=Library()
 local q=Quiet()
 local filters=F.Serialize(NexusDB.buildFilters or {})
 local chips=table.concat(LF.Labels(library),' | ')
 library._workspaceViews.records:Click()
 L.Open(H,'dummy')
 local records=Records()
 C.expect(Only('records') and ViewState(records,'records'),'E2: Records in the switch opens the Records view in the Build Library\'s place')
 -- The record categories are the Records view's own tabs.
 local T=Nexus.Localization.Text
 local function Category(root,key)
  return V.Frame(H,function(f) return f.kind=='Button' and f:GetParent()==root and type(f.text)=='table' and f.text:GetText()==T(key) end)
 end
 local keys={dummy='leaderboard.tab.training_dummy',lk='leaderboard.tab.lich_king',combined='leaderboard.tab.both_records'}
 local missing,stray={},{}
 for category,key in pairs(keys) do
  if not Category(records,key) then missing[#missing+1]=category end
  if Category(library,key) or Category(library._content,key) then stray[#stray+1]=category end
 end
 C.expect(#missing==0 and #stray==0,'E2: the three record categories are tabs of the Records view only',
  'missing '..table.concat(missing,',')..' / in Builds '..table.concat(stray,','))
 Nexus.Leaderboard.SetClassFilter('PRIEST')
 for _=1,40 do H.Advance(.05,.05) end
 for _,category in ipairs({'lk','combined','dummy'}) do
  local tab=Category(records,keys[category])
  if tab then tab:Click() end
  L.Open(H,category)
  C.expect(Nexus.Leaderboard.VirtualStats().category==category and Only('records') and ViewState(records,'records'),
   'E2: the '..category..' tab changes the category inside Records; the view stays selected')
  C.expect(records._chipClass:IsShown() and Ranked()=='Priestpair','E2: the Records class filter holds across the '..category..' category',Ranked())
 end
 Nexus.Leaderboard.SetClassFilter('ALL')
 for _=1,40 do H.Advance(.05,.05) end
 records._workspaceViews.builds:Click()
 C.expect(Only('builds') and ViewState(library,'builds'),'E2: Builds in the switch returns to the Builds view')
 Settle()
 C.expect(F.Serialize(NexusDB.buildFilters or {})==filters and table.concat(LF.Labels(library),' | ')==chips,
  'E2: the Builds filters are as they were: each view keeps its own',table.concat(LF.Labels(library),' | '))
 C.guard(Quiet()==q,'E2: switching views and categories requested, sent and did nothing',q..' -> '..Quiet())
end)

C.scenario('E3 Builds: removable chips and the "+" menu; removing a chip restores the results',function()
 Nexus.CommunityBuilds.Show()
 if not C.setup(Settle() and Only('builds'),'E3: fixture: the Builds view is open and published') then return end
 local f=Library()
 local T=Nexus.Localization.Text
 local q=Quiet()
 -- Main's default: the class filter is in force, the DPS-records
 -- requirement is not until it is chosen from the "+" menu.
 C.expect(table.concat(LF.Labels(f),' | ')==T('library.button.class_current'),
  'E3: the default filter stands as one chip, the class',table.concat(LF.Labels(f),' | '))
 C.expect(Listed()=='Magedummy,Magepair,PrototypeTester','E3: by default the Mage builds are listed with or without both records',Listed())
 LF.Set(f,'qualified',true);Settle()
 C.expect(table.concat(LF.Labels(f),' | ')==T('library.button.class_current')..' | '..T('library.label.require_both_records'),
  'E3: chosen, the DPS-records filter stands as the second chip',table.concat(LF.Labels(f),' | '))
 C.expect(not LF.InForce(f,'mine') and not LF.InForce(f,'search') and f._addFilterBtn:IsEnabled(),
  'E3: a filter not in force has no chip; the "+" menu is offered')
 local hover=table.concat(V.TooltipLines(f._addFilterBtn:GetScript('OnEnter'),f._addFilterBtn),' | ')
 C.expect(hover==T('library.heading.browse_builds')..' | '..T('library.button.scope_mine')..' | '..T('library.button.class_all'),
  'E3: the hover of "+" names what its menu holds now',hover)
 local both=Listed()
 C.setup(both=='Magepair','E3: fixture: the two filters list the Mage with both records',both)
 -- DPS-record requirement off and on again.
 LF.Set(f,'qualified',false);Settle()
 C.expect(not LF.InForce(f,'qualified') and Listed()=='Magedummy,Magepair,PrototypeTester','E3: taking the DPS-records chip off lists the Mage builds without both records too',Listed())
 f._addFilterBtn:Click()
 C.expect(NexusClassDropPanel:IsShown() and f._addFilterRows.qualified:IsVisible() and f._addFilterRows.mine:IsVisible()
  and not f._addFilterRows.class:IsVisible(),'E3: the "+" menu lists the filters that are off, not the one in force')
 f._addFilterBtn:Click()
 C.guard(not NexusClassDropPanel:IsShown(),'E3: a second click on "+" closes its menu')
 LF.Set(f,'qualified',true);Settle()
 C.expect(LF.InForce(f,'qualified') and Listed()==both,'E3: putting it back from the "+" menu restores the first results',Listed())
 -- Class off and on again.
 LF.Set(f,'class',false);Settle()
 C.expect(Listed()=='Magepair,Priestpair','E3: taking the class chip off lists every class',Listed())
 LF.Set(f,'class',true);Settle()
 C.expect(Listed()==both,'E3: the class filter put back restores the first results',Listed())
 -- The class filter's other choice by name: the menu's All Classes row.
 f._addFilterBtn:Click()
 C.expect(f._addFilterRows.allClasses:IsVisible() and f._addFilterRows.allClasses._label:GetText()==T('library.button.class_all'),
  'E3: with the class filter in force the "+" menu offers All Classes',f._addFilterRows.allClasses._label:GetText())
 f._addFilterRows.allClasses:Click();Settle()
 C.expect(not LF.InForce(f,'class') and not NexusClassDropPanel:IsShown() and Listed()=='Magepair,Priestpair',
  'E3: All Classes takes the class filter off, as its chip does',Listed())
 f._addFilterBtn:Click()
 C.expect(not f._addFilterRows.allClasses:IsVisible() and f._addFilterRows.class:IsVisible(),'E3: then the menu offers the class filter, not All Classes')
 f._addFilterBtn:Click()
 LF.Set(f,'class',true);Settle()
 -- Search: typing puts the chip on, the chip takes the search off.
 LF.Set(f,'qualified',false);Settle()
 local before=Listed()
 local search=f._searchBox
 local word=fx.players[3].name
 search:SetText(word);Settle()
 C.expect(LF.InForce(f,'search') and LF.Labels(f)[#LF.Labels(f)]=='"'..word..'"','E3: a search stands as a chip with the typed words',table.concat(LF.Labels(f),' | '))
 C.expect(Listed()=='Magedummy','E3: the search narrows the list',Listed())
 LF.Set(f,'search',false);Settle()
 C.expect(not LF.InForce(f,'search') and (search:GetText() or '')=='' and Listed()==before,
  'E3: taking the search chip off empties the search box and restores the results',Listed())
 LF.Set(f,'qualified',true);Settle()
 -- Mine: the DPS-records requirement does not apply there.
 LF.Set(f,'mine',true);Settle()
 C.expect(LF.InForce(f,'mine') and not LF.InForce(f,'qualified'),'E3: Mine stands as a chip, and the DPS-records filter has none there')
 f._addFilterBtn:Click()
 C.expect(not f._addFilterRows.qualified:IsVisible(),'E3: nor a row in the "+" menu there')
 C.expect(f._addFilterRows.all:IsVisible() and f._addFilterRows.all._label:GetText()==T('library.button.scope_all'),
  'E3: in Mine the "+" menu offers All Shared by name',f._addFilterRows.all._label:GetText())
 f._addFilterRows.all:Click();Settle()
 C.expect(not LF.InForce(f,'mine') and not NexusClassDropPanel:IsShown() and Listed()==both,
  'E3: All Shared leaves Mine: the first results again and the menu closed',Listed())
 f._addFilterBtn:Click()
 C.expect(not f._addFilterRows.all:IsVisible() and f._addFilterRows.mine:IsVisible(),'E3: outside Mine the menu offers Mine, not All Shared')
 f._addFilterBtn:Click()
 LF.Set(f,'mine',true);Settle()
 LF.Set(f,'mine',false);Settle()
 C.expect(table.concat(LF.Labels(f),' | ')==T('library.button.class_current')..' | '..T('library.label.require_both_records')
  and Listed()==both,'E3: Mine off: the two chips and the first results again',Listed())
 C.guard(Quiet()==q,'E3: every filter change requested, sent and did nothing',q..' -> '..Quiet())
end)

C.scenario('E4 Builds list states',function()
 Nexus.CommunityBuilds.Show()
 if not C.setup(Settle() and Only('builds'),'E4: fixture: the Builds view is open and published') then return end
 local f=Library()
 local T=Nexus.Localization.Text
 local q=Quiet()
 C.expect(Listed()~='' and not f._emptyState:IsShown() and not f._emptyAction:IsShown(),'E4 populated: rows, and no empty message or action')
 LF.Set(f,'qualified',false)
 local pending=f._resultText:GetText()
 C.expect(tostring(pending):find(T('library.status.updating_results'),1,true)~=nil and not f._emptyState:IsShown(),
  'E4 updating: the result line says the results are updating, and no empty message is shown meanwhile',pending)
 Settle()
 C.expect(not tostring(f._resultText:GetText()):find(T('library.status.updating_results'),1,true),'E4 updating: the published results replace that line',f._resultText:GetText())
 f._searchBox:SetText('zzz-no-such-build');Settle()
 local text=f._emptyState:GetText() or ''
 C.expect(f._emptyState:IsShown() and text:find(T('library.status.list_no_match'),1,true)==1,'E4 no match: the list says nothing matches',text)
 local named=true
 for _,label in ipairs(LF.Labels(f)) do if not text:find(label,1,true) then named=false end end
 C.expect(named and #LF.Labels(f)==2,'E4 no match: it names the filters in force, as their chips do',text)
 C.expect(not f._emptyAction:IsShown(),'E4 no match: Sync Now is not offered as the way out of a filter')
 LF.Set(f,'search',false);Settle()
 C.expect(not f._emptyState:IsShown() and Listed()~='','E4 no match: the search chip off brings the rows back')
 LF.Set(f,'qualified',true);Settle()
 C.guard(Quiet()==q,'E4: reading the list states requested, sent and did nothing',q..' -> '..Quiet())
end)

C.scenario('E5 the Sync strip',function()
 Nexus.CommunityBuilds.Show()
 if not C.setup(Settle() and Only('builds'),'E5: fixture: the Builds view is open and published') then return end
 local f=Library()
 local T=Nexus.Localization.Text
 local q=Quiet()
 local status=f._syncStatusText
 local closed=V.Plain(status:GetText() or '')
 C.expect(f._detailsBtn:GetText()==T('panel.button.details_show') and not closed:find(' bundled + ',1,true) and closed:find('Sync is ',1,true)==1,
  'E5: closed, the strip states the Sync mode and offers Show details',closed)
 f._detailsBtn:Click()
 local opened=V.Plain(status:GetText() or '')
 C.expect(f._detailsBtn:GetText()==T('panel.button.details_hide') and opened:find(' bundled + ',1,true)~=nil and opened:find(closed,1,true)~=nil,
  'E5: opened, it adds the counters above the same mode line and offers Hide details',opened)
 C.expect(V.Plain(status._nexusFullText or ''):find(opened,1,true)==1,'E5: the hover holds the whole status either way')
 f._detailsBtn:Click()
 C.expect(V.Plain(status:GetText() or '')==closed and V.Plain(status._nexusFullText or ''):find(opened,1,true)==1,
  'E5: closed again, the line is as before and the hover still whole')
 -- Sync mode and Share are rows of the one menu.
 f._optionsBtn:Click()
 local panel=f._optionsPanel
 C.expect(panel:IsShown() and f._modeBtn:IsVisible() and f._postBtn:IsVisible()
  and f._modeBtn._label:GetText()==T('library.button.sync_mode') and f._postBtn._label:GetText()==T('library.button.share_build'),
  'E5: the strip\'s menu holds Sync mode... and Share Build')
 f._optionsBtn:Click()
 C.expect(not panel:IsShown(),'E5: a second click closes the menu')
 f._optionsBtn:Click();f._modeBtn:Click()
 C.expect(not panel:IsShown() and NexusSyncModeDialog~=nil and NexusSyncModeDialog:IsShown(),'E5: its Sync mode... row opens the existing choice and closes the menu')
 NexusSyncModeDialog:Hide()
 C.guard(Quiet()==q,'E5: Details and the menu requested, sent and did nothing',q..' -> '..Quiet())
 -- One click, one request.
 C.setup(f._syncBtn:GetText()==T('library.button.sync_now') and f._syncBtn:IsEnabled(),'E5: fixture: Sync Now is offered',f._syncBtn:GetText())
 f._syncBtn:Click()
 C.expect(requests==1,'E5: one Sync Now click makes one request',requests)
 f._detailsBtn:Click();f._detailsBtn:Click()
 f._workspaceViews.records:Click()
 for _=1,40 do H.Advance(.05,.05) end
 Records()._workspaceViews.builds:Click()
 Settle()
 C.expect(requests==1,'E5: Details and a round trip through Records make no further request',requests)
end)

C.scenario('E6 Records: chips and the empty list',function()
 L.Open(H,'dummy')
 local f=Records()
 if not C.setup(Only('records'),'E6: fixture: the Records view is open') then return end
 local before=requests
 local all=Ranked()
 C.setup(all=='Magedummy,Magepair,Priestpair' and not f._chipClass:IsShown() and not f._chipSearch:IsShown(),
  'E6: fixture: three Training Dummy records and no chip',all)
 C.expect(not f._listState:IsShown() and not f._listAction:IsShown(),'E6 populated: no empty message or action')
 Nexus.Leaderboard.SetClassFilter('PRIEST');L.Open(H,'dummy')
 C.expect(f._chipClass:IsShown() and V.Plain(f._chipClass:GetText()):find('Priest',1,true)==1 and Ranked()=='Priestpair',
  'E6: a class filter stands as a chip and narrows the ranking',printable(f._chipClass:GetText())..' / '..Ranked())
 f._chipClass:Click();L.Open(H,'dummy')
 C.expect(not f._chipClass:IsShown() and Ranked()==all,'E6: the class chip off restores the ranking',Ranked())
 NexusLeaderboardSearch:SetText('Magepair');L.Open(H,'dummy')
 C.expect(f._chipSearch:IsShown() and V.Plain(f._chipSearch:GetText()):find('"Magepair"',1,true)==1 and Ranked()=='Magepair',
  'E6: a search stands as a chip with the typed words',printable(f._chipSearch:GetText())..' / '..Ranked())
 f._chipSearch:Click();L.Open(H,'dummy')
 C.expect(not f._chipSearch:IsShown() and (NexusLeaderboardSearch:GetText() or '')=='' and Ranked()==all,
  'E6: the search chip off empties the search box and restores the ranking',Ranked())
 Nexus.Leaderboard.SetClassFilter('WARRIOR');L.Open(H,'dummy')
 local text=f._listState:GetText() or ''
 C.expect(f._listState:IsShown() and text:find(Nexus.Localization.Text('leaderboard.body.no_dummy_records'),1,true)==1
  and text:find('Warrior',1,true)~=nil and not f._listAction:IsShown(),
  'E6 no match: the empty list says so, names the class filter and does not offer Sync Now',text)
 Nexus.Leaderboard.SetClassFilter('ALL');L.Open(H,'dummy')
 C.expect(not f._listState:IsShown() and Ranked()==all,'E6: all classes again: the ranking is back')
 C.guard(requests==before,'E6: the Records filters made no request',requests-before)
 Nexus.Leaderboard.Hide()
end)

-- A library and a ranking with nothing in them: the one way out is Sync Now.
C.scenario('E4/E6 empty: the empty library and ranking offer one Sync Now',function()
 Boot(nil)
 Nexus.CommunityBuilds.Show()
 if not C.setup(Settle() and Only('builds'),'empty: fixture: the Builds view of an empty library') then return end
 local f=Library()
 local T=Nexus.Localization.Text
 C.expect(f._emptyState:IsShown() and f._emptyState:GetText()==T('library.heading.list_empty')..'\n\n'..T('library.body.list_empty') and f._emptyAction:IsShown()
  and f._emptyAction:GetText()==T('library.button.sync_now'),'empty Builds: the list says there are no builds yet and offers Sync Now',f._emptyState:GetText())
 local tip=V.TooltipLines(f._emptyAction:GetScript('OnEnter'),f._emptyAction)
 local stripTip=V.TooltipLines(f._syncBtn:GetScript('OnEnter'),f._syncBtn)
 C.expect(#tip>0 and table.concat(tip,'\n')==table.concat(stripTip,'\n'),'empty Builds: that button says what the strip\'s Sync Now says',table.concat(tip,' | '))
 C.guard(requests==0,'empty Builds: showing the empty library requested nothing',requests)
 f._emptyAction:Click()
 C.expect(requests==1,'empty Builds: its click makes one request, the strip\'s own',requests)
 for _=1,600 do H.Advance(.1,.1);if Nexus.Sync.IsReceiving() then break end end
 Nexus.CommunityBuilds.Refresh();Settle()
 if C.setup(Nexus.Sync.IsReceiving()==true,'empty Builds: fixture: the request opened a receive window') then
  C.expect(not f._emptyAction:IsShown() and f._emptyState:IsShown(),'empty Builds: while answers are awaited the list does not offer Sync Now again')
 end
 C.expect(requests==1,'empty Builds: still one request',requests)
 Nexus.CommunityBuilds.Hide()
 Boot(nil)
 Nexus.Leaderboard.Show('dummy')
 for _=1,200 do H.Advance(.05,.05) end
 local r=Records()
 if not C.setup(Only('records'),'empty: fixture: the Records view with no records') then return end
 C.expect(r._listState:IsShown() and r._listState:GetText()==T('leaderboard.body.no_dummy_records') and r._listAction:IsShown(),
  'empty Records: the list says there are no records and offers Sync Now',r._listState:GetText())
 C.guard(requests==0,'empty Records: showing it requested nothing',requests)
 r._listAction:Click()
 C.expect(requests==1,'empty Records: its click makes one request',requests)
 Nexus.Leaderboard.Hide()
end)

-- Russian: the reused labels in Cyrillic. A box holds its label when the
-- label's visible characters at the model's width, with the control's own
-- padding, are no wider than the box.
local function Holds(region,root,model,padding)
 local r=G.Rect(region,root)
 local need=G.Length(G.Visible(region:GetText() or ''))*model.char+padding
 return need<=r[3]-r[1]+0.5,string.format('%s needs %.0f of %.0f',printable(G.Visible(region:GetText() or '')),need,r[3]-r[1])
end
local function Cyrillic(text) return tostring(text):find('[\208\209][\128-\191]')~=nil end
local function RussianLayout(tag,model,width,height)
 G.UseFont(model);UIParent:SetSize(width,height)
 Nexus.CommunityBuilds.Show()
 local f=Library()
 if not C.setup(Settle() and f:IsShown(),tag..': fixture: the Builds view is open') then return end
 LF.Set(f,'mine',false);Settle()
 LF.Set(f,'qualified',true);Settle()
 LF.Set(f,'mine',true);Settle()
 LF.Set(f,'mine',false);Settle()
 f._searchBox:SetText('Проверка длинного поискового запроса');Settle()
 Nexus.CommunityBuilds.Refresh();for _=1,6 do H.Advance(.05,.05) end
 local surface=f._content or f
 local window={0,0,surface:GetWidth(),surface:GetHeight()}
 local placed={}
 for _,name in ipairs({'class','qualified','search'}) do
  local chip=LF.Chip(f,name)
  if C.expect(LF.InForce(f,name),tag..': the '..name..' chip is shown') then
   C.expect(Cyrillic(chip:GetText()),tag..': the '..name..' chip is in Russian',chip:GetText())
   local ok,why=Holds(chip,surface,model,20)
   C.expect(ok,tag..': the '..name..' chip holds its whole label and remove mark',why)
   placed[#placed+1]={name..' chip',G.Rect(chip,surface)}
  end
 end
 placed[#placed+1]={'"+"',G.Rect(f._addFilterBtn,surface)}
 for _,name in ipairs({'_searchBox','_sortToggle','_detailsBtn','_syncBtn','_optionsBtn','_syncStatusText','_resultText','_listClip'}) do
  placed[#placed+1]={name,G.Rect(f[name],surface)}
 end
 for _,key in ipairs({'builds','records'}) do placed[#placed+1]={'view '..key,G.Rect(f._workspaceViews[key],surface)} end
 local bad={}
 for i,a in ipairs(placed) do
  if not G.Inside(a[2],window) then bad[#bad+1]=a[1]..' outside '..G.Text(a[2]) end
  for j=i+1,#placed do
   if not G.Apart(a[2],placed[j][2]) then bad[#bad+1]=a[1]..' over '..placed[j][1] end
  end
 end
 C.expect(#bad==0,tag..': the switch, search, sort, chips, "+", result line, list and Sync strip stand apart inside the layout',table.concat(bad,'; '))
 for _,name in ipairs({'_detailsBtn','_syncBtn','_optionsBtn'}) do
  local ok,why=Holds(f[name],surface,model,name=='_optionsBtn' and 31 or 12)
  C.expect(Cyrillic(f[name]:GetText()) and ok,tag..': the strip\'s '..name..' holds its Russian label',why)
 end
 for _,key in ipairs({'builds','records'}) do
  C.expect(Cyrillic(f._workspaceViews[key]:GetText()),tag..': the '..key..' view is named in Russian',f._workspaceViews[key]:GetText())
 end
 -- The empty list names the same filters, in Russian.
 local text=f._emptyState:GetText() or ''
 C.expect(f._emptyState:IsShown() and Cyrillic(text) and text:find(LF.Labels(f)[1],1,true)~=nil,tag..': the empty list names the filters in Russian',text)
 -- The strip's menu rows.
 f._optionsBtn:Click()
 for _,row in ipairs({f._modeBtn,f._postBtn}) do
  local ok,why=Holds(row._label,f._optionsPanel,model,0)
  C.expect(Cyrillic(row._label:GetText()) and ok,tag..': a row of the strip\'s menu holds its Russian label',why)
 end
 f._optionsBtn:Click()
 f._addFilterBtn:Click()
 if C.setup(NexusClassDropPanel:IsShown() and f._addFilterRows.mine:IsVisible(),tag..': fixture: the "+" menu is open with its Mine row') then
  local ok,why=Holds(f._addFilterRows.mine._label,NexusClassDropPanel,model,0)
  C.expect(Cyrillic(f._addFilterRows.mine._label:GetText()) and ok,tag..': the "+" menu row holds its Russian label',why)
  f._addFilterBtn:Click()
 end
 LF.Set(f,'search',false);Settle()
 Nexus.CommunityBuilds.Hide()
end
C.scenario('E7 Russian labels fit',function()
 Boot(Players(),'ruRU')
 if not C.setup(Nexus.Localization.ActiveLanguage()=='ruRU','E7: fixture: a Russian session',Nexus.Localization.ActiveLanguage()) then return end
 RussianLayout('E7 default 1366x768',G.MODELS.default,1366,768)
 RussianLayout('E7 2.0 scale 800x600',G.MODELS.double,800,600)
 G.UseFont(G.MODELS.default);UIParent:SetSize(1366,768)
 -- Records in Russian: its chips beside the "+".
 L.Open(H,'dummy')
 local r=Records()
 Nexus.Leaderboard.SetClassFilter('PRIEST');L.Open(H,'dummy')
 NexusLeaderboardSearch:SetText('Жрец');for _=1,40 do H.Advance(.05,.05) end
 local class,search,add=G.Rect(r._chipClass,r),G.Rect(r._chipSearch,r),G.Rect(r._addFilterBtn,r)
 C.expect(r._chipClass:IsShown() and Cyrillic(r._chipClass:GetText()) and r._chipSearch:IsShown()
  and G.Apart(class,search) and G.Apart(search,add) and G.Apart(class,add) and G.Inside(add,{0,0,r:GetWidth(),r:GetHeight()}),
  'E7 Records: the Russian class chip, the search chip and "+" stand apart inside the window',G.Text(class)..' '..G.Text(search)..' '..G.Text(add))
 for _,chip in ipairs({r._chipClass,r._chipSearch}) do
  local ok,why=Holds(chip,r,G.MODELS.default,20)
  C.expect(ok,'E7 Records: a chip holds its whole label and remove mark',why)
 end
 Nexus.Leaderboard.Hide()
end)

C.finish()
