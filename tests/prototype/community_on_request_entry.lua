-- Community Builds on request: the player's entry points in one session.
-- Real TOC boot, real windows, buttons, slash commands and events; synthetic
-- saved rows and a synthetic client. Host evidence only: nothing here measures
-- the live client.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local SYNC_KEY='nexusSyncModeChoice'
local FOREIGN=100

local function Profile()
 local db=T.Profile(FOREIGN,0)
 db.settings.autoPick=nil
 local echoes={}
 for j=1,40 do echoes[j]={spellId=200000+j,quality=j%4,stacks=1} end
 db.communityBuilds['own-1']={id='own-1',title='Own saved',author='PrototypeTester',
  ownerKey='prototypetester@ebonhold',ownerVerified=true,isMine=true,class='MAGE',postedAt=5,
  lastModified=5,ordinaryComplete=true,loadoutAvailable=true,echoes=echoes,lockedEchoes={},
  lockedComplete=true}
 return db
end
local function Boot(mutate)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 NexusCommunityBuildsFrame,NexusLeaderboardFrame,NexusSharedStartupFrame,NexusPostPopup=nil,nil,nil,nil
 NexusSharedLoadCommunity,NexusSharedShareBuild,NexusPanel=nil,nil,nil
 local H=dofile('tests/prototype/harness.lua');H.pendingRolls=2
 NexusDB=Profile()
 H.perks.serverBuildSlots={[102]={name='NEXUS-TEST-OWN-SHARE',verified=false,
  echoes={{spellId=200001,quality=1,stacks=31}}}}
 if mutate then mutate(NexusDB,H) end
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason))
  return s.state=='ready' or s.state=='deferred'
 end)
 H.Advance(20,.05);H.AcknowledgeOverwriteWarnings()
 H.syncInits,H.requests,H.loads=0,0,0
 local init=Nexus.Sync.Init
 Nexus.Sync.Init=function(...) H.syncInits=H.syncInits+1;return init(...) end
 -- The stock harness lists the Sync channel as joined from the start. Here
 -- it is listed only after a real join call, as on a client that has not
 -- joined, so a join is counted.
 H.joins=0
 if Nexus.StartupStatus().state=='deferred' then
  local joined
  GetChannelList=function() if joined then return 1,joined end end
  local join=function(name) H.joins=H.joins+1;joined=name end
  JoinTemporaryChannel,JoinChannelByName=join,join
 end
 for _,name in ipairs({'RequestSync','RequestFullLoadoutSync','RequestLoadout','RequestLockedRoles'}) do
  local f=Nexus.Sync[name]
  if type(f)=='function' then Nexus.Sync[name]=function(...) H.requests=H.requests+1;return f(...) end end
 end
 local load=Nexus.MainInternals.LoadCommunityBuildsV1
 Nexus.MainInternals.LoadCommunityBuildsV1=function(...)
  local ok=load(...);if ok then H.loads=H.loads+1 end;return ok
 end
 return H
end
local function State() return Nexus.StartupStatus().state end
local function Scope() local requested,served,held=Nexus.BuildCatalog.AdmissionScopeV1();return requested,served,held end
local function Deferred(H,what)
 local requested,served,held=Scope()
 check(State()=='deferred' and requested=='own' and served=='own' and held==FOREIGN and H.loads==0,
  what..': Community Builds stay not loaded ('..tostring(State())..'/'..tostring(requested)..'/'..tostring(held)..')')
 check(Nexus.BuildCatalog.Get('synthetic-startup-1')==nil,what..': no other player\'s build is served')
end
local function Row(id)
 for _,row in ipairs(Nexus.SettingsWindow.Rows('sync')) do if row.id==id then return row end end
end

-- 1. An existing player who never opted in: the ordinary complete start-up.
do
 local H=Boot()
 check(State()=='ready' and NexusDB.settings.communityOnDemand==nil,'default: a profile without the choice loads completely')
 local requested=Scope();check(requested=='full','default: the catalog admits every saved build')
 check(Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil and Nexus.BuildCatalog.Get('own-1')~=nil,'default: shared and own builds are served')
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==false,'default: the Load request does nothing in a loaded session')
 local row=Row('community_on_request')
 check(row and row.checked==false and not row.disabled and type(row.action)=='function','default: the Settings row is present, off and usable')
 row.action()
 check(NexusDB.settings.communityOnDemand==true,'the Settings row saves exactly true')
 check(Row('community_on_request').checked==true,'the row shows the saved choice')
 check(State()=='ready' and Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil,'turning it on changes nothing in the current session')
 Row('community_on_request').action()
 check(NexusDB.settings.communityOnDemand==nil and Row('community_on_request').checked==false,'turning it off removes the key: the default is absence')
 print('PASS default profile is unchanged and the Settings row writes only its own key')
end

-- 2. Opted in: nothing but the Load action loads Community Builds.
do
 local H=Boot(function(db) db.settings.communityOnDemand=true end)
 local status=Nexus.StartupStatus()
 check(status.state=='deferred' and status.coreReady and status.communityHeld==FOREIGN,'opt-in: local tools are ready and the saved builds are held')
 check(H.syncInits==0 and #H.sent==0,'opt-in: the transport is not started and nothing is sent')
 check(Nexus.BuildCatalog.Get('own-1')~=nil,'opt-in: the player\'s own saved build is served')
 Deferred(H,'after start-up')
 local slices,pumps=Nexus.startupTiming.slices,Nexus.BuildCatalog.PreparationPumpCount()
 -- Unrelated windows, commands and events.
 Nexus.WishlistEditor.Show();H.Advance(1)
 Nexus.SettingsWindow.Show('sync');H.Advance(1);Nexus.SettingsWindow.Hide()
 SlashCmdList.NEXUS('status');SlashCmdList.NEXUS('panel');SlashCmdList.NEXUS('panel')
 for _,event in ipairs({'PLAYER_REGEN_DISABLED','PLAYER_REGEN_ENABLED','ZONE_CHANGED_NEW_AREA',
  'PLAYER_ENTERING_WORLD','PLAYER_ALIVE','GROUP_ROSTER_UPDATE','PARTY_MEMBERS_CHANGED'}) do
  H.Fire(event);H.Advance(1)
 end
 H.Fire('CHAT_MSG_ADDON','Nexus','H1|synthetic','WHISPER','Other-Realm');H.Advance(1)
 H.Fire('CHAT_MSG_CHANNEL','NX1 synthetic','Other-Realm','','1. nexus','','',0,1,'nexus');H.Advance(1)
 H.Advance(30)
 Deferred(H,'after unrelated windows, commands, combat flags, zone change and inbound traffic')
 check(H.syncInits==0 and H.requests==0 and #H.sent==0,'no transport start, request or send from any of them')
 check(Nexus.startupTiming.slices==slices and Nexus.BuildCatalog.PreparationPumpCount()==pumps,'no start-up or catalog work while idle')
 local found
 for _,line in ipairs(H.chat) do if line:find('not loaded',1,true) then found=true end end
 check(found,'/nexus status names the not-loaded state')
 -- The shared views show the Load action instead of loading.
 Nexus.Leaderboard.Show();H.Advance(1)
 check(NexusSharedStartupFrame and NexusSharedStartupFrame:IsVisible() and NexusSharedLoadCommunity:IsVisible()
  and NexusSharedShareBuild:IsVisible(),'opening the Leaderboard shows Load Community Builds and Share Build')
 check(not (NexusLeaderboardFrame and NexusLeaderboardFrame:IsVisible()),'the Leaderboard itself is not built')
 Deferred(H,'after opening the Leaderboard');NexusSharedStartupFrame:Hide()
 -- Auto, with the real action lifecycle.
 local A=Nexus.GameAdapter
 check(A.SetFirstLoadoutWishlistIdentity('EchoWeaver planned',{{spellId=200001,quality=1,stacks=2}}),'Auto fixture: first-run plan')
 H.Board({{spellId=200001,quality=1},{spellId=200001,quality=1},{spellId=200021,quality=1}})
 H.Notify();H.Advance(.5)
 check(not Nexus.RecomputeStats().autoEnabled,'Auto fixture: Auto starts OFF')
 SlashCmdList.NEXUS('auto');H.Advance(1.2)
 check(Nexus.RecomputeStats().autoEnabled,'Auto turns ON by its own command')
 local freeze
 for _,a in ipairs(H.actions) do if a[1]=='freeze' then freeze=a end end
 check(freeze and freeze[2]==0,'Auto performs its real action in a not-loaded session')
 SlashCmdList.NEXUS('auto')
 -- Manual import of a build string.
 local rows={{spellId=200002,quality=2,stacks=1},{spellId=200003,quality=1,stacks=2}}
 Nexus.WishlistEditor.ImportEBH1String(Nexus.Codec.EncodeEBH1(rows,'MAGE','Synthetic import'),'Synthetic import')
 H.Advance(1)
 check(Nexus.WishlistEditor.DebugPendingCount()==2,'a build string imports into the editor as the own plan: '..tostring(Nexus.WishlistEditor.DebugPendingCount()))
 Deferred(H,'after Auto and a manual import')
 check(H.syncInits==0 and #H.sent==0,'Auto and import start no transport')
 -- The explicit Share of the player's own build.
 local actions=#H.actions
 Nexus.CommunityBuilds.Show();H.Advance(.3)
 check(NexusSharedStartupFrame:IsVisible() and not (NexusCommunityBuildsFrame and NexusCommunityBuildsFrame:IsVisible()),'the Build Library is not built before Load')
 NexusSharedShareBuild:Click()
 local p=assert(NexusPostPopup,'the existing Share form opens')
 check(p:IsVisible() and p._postGoBtn:IsVisible() and p._postGoBtn:IsEnabled() and not NexusSharedStartupFrame:IsVisible(),'Share Build opens the existing form directly')
 local function Quiet(what)
  check(H.syncInits==0 and H.joins==0 and #H.sent==0,what..': no transport start, channel join or send (starts '..H.syncInits..', joins '..H.joins..', sent '..#H.sent..')')
 end
 Quiet('opening the Share form')
 H.Advance(20);Quiet('the open form, 20 seconds later')
 -- A refused Share: the controller refuses a title that is too long.
 local count=Nexus.BuildCatalog.Count()
 do local wishlist,class={slot=102},'MAGE'
  local ok,why=Nexus.CommunityBuilds.PostCurrentWishlist(string.rep('x',81),'',wishlist,class)
  H.Advance(5)
  check(ok==false and why=='title is too long' and Nexus.BuildCatalog.Count()==count,'a Share with a title that is too long is refused: '..tostring(why)) end
 Quiet('a refused Share click')
 -- Closing the form and opening it again.
 p:Hide();H.Advance(5);Quiet('closing the form')
 Nexus.CommunityBuilds.ShowPostBuild();H.Advance(.3)
 check(p:IsVisible(),'the form opens again');Quiet('opening the form again')
 -- An Edit of an own saved build is not a Share.
 Nexus.CommunityBuilds.EditBuild('own-1','Edited own title','Edited own description');H.Advance(30)
 Quiet('an Edit of an own saved build')
 p._postTitleBox:_NexusSetRawText('NEXUS-TEST-OWN-SHARE')
 p._postDescBox:_NexusSetRawText('Own build shared without the library')
 p._postGoBtn:Click()
 local share=assert(Nexus.CommunityBuilds.ShareStatus());local id=share.id
 check(share.localSaved or H.syncInits==0,'the transport is not started before the local save commits')
 T.Until(H,function() return Nexus.CommunityBuilds.ShareStatus(id).localSaved end)
 check(H.syncInits==1,'the accepted Share starts the transport once, when its local save has committed')
 T.Until(H,function() return #H.sent>0 end,4000)
 local record=assert(Nexus.BuildCatalog.Get(id),'the shared build is saved as the player\'s own')
 check(record.title=='NEXUS-TEST-OWN-SHARE' and record.echoes[1].stacks==31,'the approved content is saved exactly')
 check(Nexus.CommunityBuilds.ShareStatus(id).queueAdmitted,'the Share is admitted to the transport')
 H.Advance(60)
 Deferred(H,'after an own Share')
 check(H.syncInits==1 and H.requests==0,'the Share starts no bulk request and no second transport start')
 check(H.joins==1,'the Share joins the Sync channel once ('..H.joins..')')
 check(#H.actions==actions,'sharing performs no gameplay action')
 local sentAfterShare=#H.sent
 H.Fire('CHAT_MSG_CHANNEL','NX1 synthetic','Other-Realm','','1. nexus','','',0,1,'nexus')
 H.Fire('CHAT_MSG_ADDON','Nexus','H1|synthetic','WHISPER','Other-Realm');H.Advance(5)
 local handled,why=Nexus.Sync.HandleIncoming('NX1 synthetic','Other-Realm')
 check(handled==false and why=='community builds not loaded','inbound traffic is refused while not loaded, transport started or not: '..tostring(why))
 check(#H.sent==sentAfterShare,'inbound traffic gets no reply')
 Deferred(H,'after inbound traffic with the transport started')
 -- The one Load action, and one Library.
 Nexus.CommunityBuilds.Show();H.Advance(.3)
 check(NexusSharedLoadCommunity:IsVisible(),'the Load action is offered again')
 NexusSharedLoadCommunity:Click()
 check(H.loads==1 and State()~='deferred' and State()~='ready','one click starts the load')
 check(not NexusSharedLoadCommunity:IsVisible() and NexusSharedStartupFrame:IsVisible(),'the window turns into the ordinary loading state')
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==false,'a second request while loading is refused')
 local shows=0
 local show=Nexus.CommunityBuilds.Show
 Nexus.CommunityBuilds.Show=function(...) shows=shows+1;return show(...) end
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason));return s.state=='ready' and s.syncReady
 end,60000)
 H.Advance(2)
 check(NexusCommunityBuildsFrame and NexusCommunityBuildsFrame:IsVisible() and not NexusSharedStartupFrame:IsVisible(),'the Build Library opens when the load completes')
 check(shows<=1 and H.loads==1,'the Library opens once ('..shows..')')
 local requested,served,held=Scope()
 check(requested=='full' and served=='full' and held==0,'the catalog now admits every saved build')
 check(Nexus.BuildCatalog.Get('synthetic-startup-1')~=nil and Nexus.BuildCatalog.Get('own-1')~=nil and Nexus.BuildCatalog.Get(id)~=nil,'shared, own and the just shared build are served')
 check(H.syncInits==1,'the load reuses the started transport')
 check(Nexus.MainInternals.LoadCommunityBuildsV1()==false and H.loads==1,'Load is refused once loaded')
 check(NexusDB.settings.communityOnDemand==true,'loading does not change the saved choice')
 print('PASS opt-in session: only Load loads; Auto, import and own Share work without the library')
end

-- 3. Sync Off never sends, with or without the library.
do
 local H=Boot(function(db) db.settings.communityOnDemand=true;db.settings[SYNC_KEY]='off' end)
 check(Nexus.SyncModePolicy.Mode()=='off','fixture: the saved Sync mode is Off')
 Deferred(H,'Sync Off')
 check(Nexus.MainInternals.PrepareOwnShareV1()==false and H.syncInits==0,'Off: an own Share cannot start the transport')
 Nexus.CommunityBuilds.ShowPostBuild();H.Advance(.3)
 local p=NexusPostPopup
 if p and p:IsVisible() and p._postGoBtn:IsVisible() and p._postGoBtn:IsEnabled() then
  p._postTitleBox:_NexusSetRawText('NEXUS-TEST-OWN-SHARE')
  p._postDescBox:_NexusSetRawText('Must not leave this client')
  p._postGoBtn:Click()
 end
 H.Advance(120)
 check(#H.sent==0 and H.syncInits==0 and H.requests==0,'Off: nothing is sent and the transport is never started')
 check(H.joins==0,'Off: the Sync channel is never joined')
 Deferred(H,'Sync Off after a Share attempt')
 print('PASS Sync Off sends nothing in a not-loaded session')
end
print('PASS Community Builds on request entry points checks='..checks)
