-- Community Builds on request: the saved choice in the Build Library itself.
-- The loaded Library has it as a check box row of the Actions menu beside
-- the Sync status; the not-loaded window has it as a check box under the
-- unchanged Load action, with its note shown whole. Both are the Options
-- row's own saved setting; it applies from the next login or reload.
-- Real TOC boot and windows, synthetic saved rows and client; the Russian
-- fit uses the stated font models of layout_geometry_support. Host evidence
-- only: native pixels NOT RUN.
local T=dofile('tests/prototype/startup_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local FOREIGN=40
local LABEL,NOTE,LOAD='settings.label.community_on_request','settings.note.community_on_request','library.button.startup_load_community'

local function Boot(db,model,early)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 NexusCommunityBuildsFrame,NexusLeaderboardFrame,NexusSharedStartupFrame,NexusPostPopup=nil,nil,nil,nil
 NexusSharedLoadCommunity,NexusSharedShareBuild,NexusSharedOnRequestChoice,NexusPanel=nil,nil,nil,nil
 NexusBuildOptionsPanel,NexusSettingsWindow,NexusSettingsScroll=nil,nil,nil
 local H=dofile('tests/prototype/harness.lua')
 NexusDB=db
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 H.say=print
 if early then return H end
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason))
  return s.state=='ready' or s.state=='deferred'
 end)
 H.Advance(20,.05);H.AcknowledgeOverwriteWarnings()
 if model then G.UseFont(model) end
 H.inits,H.lines=0,{}
 local init=Nexus.Sync.Init
 Nexus.Sync.Init=function(...) H.inits=H.inits+1;return init(...) end
 print=function(...) local t={} for i=1,select('#',...) do t[#t+1]=tostring(select(i,...)) end H.lines[#H.lines+1]=table.concat(t,' ') end
 return H
end
local function Relog(H)
 print=H.say
 H.Fire('PLAYER_LOGOUT')
 return H.Clone(NexusDB)
end
local function State() return Nexus.StartupStatus().state end
local function SettingsRow()
 for _,row in ipairs(Nexus.SettingsWindow.Rows('sync')) do if row.id=='community_on_request' then return row end end
end
-- Every saved setting but the choice itself, as one comparable text.
local function OtherSettings()
 local keys={}
 for key,value in pairs(NexusDB.settings) do
  if key~='communityOnDemand' then keys[#keys+1]=tostring(key)..'='..tostring(value) end
 end
 table.sort(keys);return table.concat(keys,';')
end
local function Said(H,text)
 for _,line in ipairs(H.lines) do if line:find(text,1,true) then return true end end
 return false
end
local function Library()
 Nexus.CommunityBuilds.Show()
 for _=1,40 do T.H.Advance(.05,.05) end
 return assert(NexusCommunityBuildsFrame,'the Build Library opens')
end

-- 1. The loaded Library: the check box row, the same setting as Options.
local saved
do
 local H=Boot(T.Profile(FOREIGN,0));T.H=H
 local L=Nexus.Localization
 check(State()=='ready' and NexusDB.settings.communityOnDemand==nil,'default: the choice is unset and Community Builds load')
 local f=Library()
 check(f:IsShown() and f._optionsBtn:IsVisible() and f._syncBtn:IsVisible(),'the loaded Library shows its Sync strip')
 f._optionsBtn:Click()
 local row=assert(f._onRequestBtn,'the Actions menu has the saved choice')
 check(f._optionsPanel:IsShown() and row:IsVisible() and f._modeBtn:IsVisible() and f._postBtn:IsVisible(),'the Actions menu holds Sync mode, Share Build and the saved choice')
 check(row._label:GetText()==L.Text(LABEL) and row._box:IsShown() and not row._check:IsShown() and row:IsEnabled(),'the row is an empty check box with the Options label: '..tostring(row._label:GetText()))
 local other,sent,actions=OtherSettings(),#H.sent,#H.actions
 row:Click()
 check(NexusDB.settings.communityOnDemand==true and OtherSettings()==other,'a click saves exactly the one choice')
 check(not f._optionsPanel:IsShown(),'choosing the row closes the menu')
 check(Said(H,L.Text(NOTE)) and L.Text(NOTE):find('/reload',1,true),'turning it on says in chat what it does and that it applies from the next login or /reload')
 check(State()=='ready' and Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil,'this session stays loaded')
 check(#H.sent==sent and #H.actions==actions,'the click sends nothing and performs no gameplay action')
 f._optionsBtn:Click()
 check(row._check:IsShown(),'the reopened menu shows the box ticked')
 check(SettingsRow().checked==true,'the Options row reads the same saved choice')
 -- Options is the other route to the same setting.
 SettingsRow().action()
 check(NexusDB.settings.communityOnDemand==nil,'the Options row clears the same saved choice')
 f._optionsBtn:Click();f._optionsBtn:Click()
 check(f._optionsPanel:IsShown() and not row._check:IsShown(),'the Library row follows the Options row')
 local lines=#H.lines
 row:Click()
 f._optionsBtn:Click();row:Click()
 check(NexusDB.settings.communityOnDemand==nil and #H.lines==lines+1,'on then off again: the choice is cleared, and only turning it on is announced')
 f._optionsBtn:Click();row:Click()
 check(NexusDB.settings.communityOnDemand==true,'the choice is on for the next login')
 saved=Relog(H)
 print('PASS loaded Library: the Actions menu row is the Options row\'s saved choice')
end

-- 2. The next login: not loaded; the window has the same choice, ticked,
-- under the unchanged Load action. Turning it off applies at the login after.
do
 local H=Boot(saved);T.H=H
 local L=Nexus.Localization
 local requested,_,held=Nexus.BuildCatalog.AdmissionScopeV1()
 check(State()=='deferred' and requested=='own' and held==FOREIGN,'the next login does not load Community Builds')
 Nexus.CommunityBuilds.Show();H.Advance(.3)
 local w=assert(NexusSharedStartupFrame,'the not-loaded window opens')
 local box=assert(NexusSharedOnRequestChoice,'the window has the saved choice')
 check(w:IsVisible() and box:IsVisible() and box:GetChecked() and box:IsEnabled(),'the choice is shown, ticked and usable')
 check(box._label:GetText()==L.Text(LABEL) and box._note:IsVisible() and box._note:GetText()==L.Text(NOTE),'with the Options label and its whole note')
 local load=NexusSharedLoadCommunity
 local frame,rect=G.Rect(w,w),G.Rect(load,w)
 check(load:IsVisible() and load:GetText()==L.Text(LOAD) and rect[1]==24 and rect[2]==140 and rect[3]-rect[1]==462 and rect[4]-rect[2]==26,
  'the Load action is unchanged: '..G.Text(rect))
 check(NexusSharedShareBuild:IsVisible() and NexusSharedLoadingWishlists:IsVisible(),'Share Build and Local Wishlists stay')
 check(SettingsRow().checked==true,'the Options row reads the same saved choice')
 local other,sent=OtherSettings(),#H.sent
 box:Click()
 check(NexusDB.settings.communityOnDemand==nil and OtherSettings()==other and not box:GetChecked(),'a click clears exactly the one choice')
 check(SettingsRow().checked==false,'the Options row follows')
 H.Advance(5)
 requested,_,held=Nexus.BuildCatalog.AdmissionScopeV1()
 check(State()=='deferred' and requested=='own' and held==FOREIGN and Nexus.BuildCatalog.Get('synthetic-startup-1')==nil,'this session stays not loaded: the choice applies from the next login')
 check(H.inits==0 and #H.sent==sent,'the click starts no transport and sends nothing')
 check(load:IsVisible() and box:IsVisible() and not box:GetChecked(),'the Load action and the unticked choice stay shown')
 box:Click()
 check(NexusDB.settings.communityOnDemand==true and box:GetChecked(),'ticking it again saves exactly true')
 box:Click()
 saved=Relog(H)
 -- The login after: the ordinary complete start-up.
 H=Boot(saved);T.H=H
 check(State()=='ready' and NexusDB.settings.communityOnDemand==nil and Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil,'the login after turning it off loads Community Builds')
 Nexus.CommunityBuilds.Show();H.Advance(1)
 check(not (NexusSharedOnRequestChoice and NexusSharedOnRequestChoice:IsVisible()),'no not-loaded window stands over the loaded Library')
 Relog(H)
 print('PASS not-loaded window: the choice under the unchanged Load action; off applies from the login after')
end

-- 3. The window first opened while start-up is still running, before the
-- saved language is active (Fable High probe9 "early"): once not loaded, the
-- choice, its note and the Load action are in the session's language.
for _,language in ipairs({'enUS','ruRU'}) do
 local db=T.Profile(FOREIGN,0)
 db.settings.communityOnDemand=true
 if language~='enUS' then db.settings.uiLanguage=language end
 local H=Boot(db,nil,true);T.H=H
 local L=Nexus.Localization
 check(Nexus.StartupStatus().state~='deferred' and Nexus.StartupStatus().state~='ready','early '..language..': fixture: start-up is still running at the first open')
 local early=L.Text(LABEL)
 Nexus.CommunityBuilds.Show()
 check(NexusSharedStartupFrame:IsShown() and not NexusSharedOnRequestChoice:IsVisible(),'early '..language..': the loading window shows no choice yet')
 T.Until(H,function() return Nexus.StartupStatus().state=='deferred' end,120000)
 H.Advance(1,.05)
 local box=NexusSharedOnRequestChoice
 check(language=='enUS' or (L.ActiveLanguage()==language and L.Text(LABEL)~=early),'early '..language..': fixture: the language became active after the first open')
 check(box:IsVisible() and box._label:GetText()==L.Text(LABEL) and box._note:GetText()==L.Text(NOTE),'early '..language..': the choice and its note are in the session language: '..tostring(box._label:GetText()))
 check(NexusSharedLoadCommunity:GetText()==L.Text(LOAD),'early '..language..': the Load action is in the session language: '..tostring(NexusSharedLoadCommunity:GetText()))
 Relog(H)
end
print('PASS early open: the choice, its note and Load follow the session language')

-- 4. Fit, English and Russian, at the four font models (0.75 scale, default,
-- 16 px face, 2.0 scale): the window holds every line of the label and of the
-- note, clear of the actions; the menu stays inside the Library and its row
-- holds every line of its label (Fable High probe9 "fit": Russian at 2.0
-- cut the window's label and put the menu 22 px past the Library's edge).
for _,language in ipairs({'enUS','ruRU'}) do
 for _,name in ipairs({'small','default','px16','double'}) do
  local model=G.MODELS[name]
  local tag=language..' '..model.name
  local db=T.Profile(FOREIGN,0)
  db.settings.communityOnDemand=true
  if language~='enUS' then db.settings.uiLanguage=language end
  local H=Boot(db,model);T.H=H
  local L=Nexus.Localization
  check(language=='enUS' or L.ActiveLanguage()==language,tag..': fixture: the session language: '..tostring(L.ActiveLanguage()))
  check(language=='enUS' or L.Text(NOTE):find('[\208\209][\128-\191]'),tag..': fixture: the note is in Russian')
  Nexus.CommunityBuilds.Show();H.Advance(.3)
  local w,box=NexusSharedStartupFrame,NexusSharedOnRequestChoice
  local frame=G.Rect(w,w)
  local label,note=G.Rect(box._label,w),G.Rect(box._note,w)
  local need=G.Rows(box._label:GetText(),label[3]-label[1],model.char)*model.line
  check(need<=label[4]-label[2]+.5,string.format('%s: the label keeps every line (%.0f of %.0f)',tag,need,label[4]-label[2]))
  check(note[2]>=label[4],tag..': the note starts under the label')
  local rows=G.Rows(box._note:GetText(),note[3]-note[1],model.char)
  check(rows*model.line<=note[4]-note[2]+.5,string.format('%s: the note keeps its %d lines (%.0f of %.0f)',tag,rows,rows*model.line,note[4]-note[2]))
  check(G.Inside(label,frame,0) and G.Inside(note,frame,0),tag..': the label and the note are inside the window: '..G.Text(note)..' in '..G.Text(frame))
  local load,share,localWishlists=G.Rect(NexusSharedLoadCommunity,w),G.Rect(NexusSharedShareBuild,w),G.Rect(NexusSharedLoadingWishlists,w)
  check(G.Rect(box,w)[2]>=load[4] and note[2]>=G.Rect(box,w)[4]-2,tag..': the choice stands under the Load action and the note under the choice')
  check(load[1]==24 and load[2]==140 and load[3]-load[1]==462 and load[4]-load[2]==26,tag..': the Load action keeps its place: '..G.Text(load))
  check(note[4]<=share[2] and note[4]<=localWishlists[2] and G.Inside(share,frame,0),tag..': the note ends above Share Build and Local Wishlists: '..G.Text(note)..' / '..G.Text(share))
  local measure=string.format('window %.0fx%.0f, label %.0f of %.0f high, note %d lines in %.0fx%.0f',frame[3]-frame[1],frame[4]-frame[2],need,label[4]-label[2],rows,note[3]-note[1],note[4]-note[2])
  Relog(H)
  -- The loaded Library's menu row.
  db=T.Profile(FOREIGN,0)
  if language~='enUS' then db.settings.uiLanguage=language end
  H=Boot(db,model);T.H=H
  local f=Library()
  f._optionsBtn:Click()
  local row=f._onRequestBtn
  local panel,text,line=G.Rect(f._optionsPanel,f._optionsPanel),G.Rect(row._label,f._optionsPanel),G.Rect(row,f._optionsPanel)
  need=G.Rows(row._label:GetText(),text[3]-text[1],model.char)*model.line
  check(row:IsVisible() and need<=line[4]-line[2]+.5 and G.Inside(line,panel,0) and text[3]<=panel[3],string.format('%s: the menu row holds every line of its label (%.0f of %.0f)',tag,need,line[4]-line[2]))
  local inLibrary=G.Rect(f._optionsPanel,f)
  check(inLibrary[1]>=-.5 and inLibrary[3]<=G.Rect(f,f)[3]+.5,tag..': the menu stays inside the Library: '..G.Text(inLibrary))
  check(G.Rect(f._modeBtn,f._optionsPanel)[4]<=line[2]+.5 and G.Rect(f._postBtn,f._optionsPanel)[4]<=line[2]+.5,tag..': the row stands under Sync mode and Share Build')
  H.say(string.format('MEASURE %s: %s; menu %s, row %.0f high for %.0f',tag,measure,G.Text(inLibrary),line[4]-line[2],need))
  check(G.Rect(row._box,f._optionsPanel)[3]<=text[1],tag..': the box stands left of the label')
  for _,other in ipairs({f._modeBtn,f._postBtn}) do
   local r=G.Rect(other._label,f._optionsPanel)
   check(G.Length(G.Visible(other._label:GetText()))*model.char<=r[3]-r[1]+.5,tag..': the other menu rows still hold their labels')
  end
  Relog(H)
 end
end
print('PASS Community Builds on request: the saved choice in the Build Library checks='..checks)
