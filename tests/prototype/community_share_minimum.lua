-- A build is shared only with more than 30 Echoes (Te, 2026-12-15): at
-- least 31 ordinary Echo copies, counted in stack copies from the roles a
-- Share really carries (LoadoutEvidence.MeetsShareMinimum over ShareRoles),
-- never unique names, locked copies or a summary's count. Below that:
--  * Share Build, the Saved Build Share and Update from Wishlist are refused
--    with one localized explanation, before anything is saved or sent; a
--    listing shared before stays exactly as it is;
--  * an automatic record page and its DPS record stay on this client even
--    with both DPS records on the page;
--  * a new DPS record on a small build shared before is not sent, since the
--    record carries that build's whole Echo list.
-- A small build that is already saved, shared or received is not removed,
-- withdrawn or refused: it stays in the Sync delta and is still relayed.
-- Capture, local records and ranking are unchanged.
-- Real boot, real Share entry points, real combat events with a fake
-- Details! combat, the real Sync transport into the harness wire log.
-- Synthetic data; host only.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0
local function check(v,m) if not v then error(m,2) end;checks=checks+1 end
local REFUSAL='a build needs at least 31 Echoes to be shared'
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
 UnitName=function() return 'Mintest','Ebonhold' end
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
local function Share(title,rows,locked)
 return CB.PostCurrentWishlist(title,'Synthetic',{name=title,echoes=rows,lockedEchoes=locked},'MAGE')
end
-- A refused Share: the one reason, nothing saved, nothing sent.
local function Refused(tag,rows,locked)
 local saved,sent=Count(),#H.sent
 local ok,why,outcome=Share(tag,rows,locked)
 check(ok==false and why==REFUSAL,tag..': the Share is refused with the one reason: '..tostring(why))
 check(outcome==nil and CB.ShareStatus()==nil,tag..': no Share was started')
 H.Advance(60,.05)
 check(Count()==saved,tag..': nothing was saved: '..Count()-saved)
 check(Shares(sent)==0,tag..': nothing was sent: '..Shares(sent))
end
local function Accepted(tag,rows,locked)
 local sent=#H.sent
 local ok,why,outcome=Share(tag,rows,locked)
 check(ok==true and type(outcome)=='table' and outcome.id~=nil,tag..': the Share is accepted: '..tostring(why))
 T.Until(H,function() return BC.Get(outcome.id)~=nil and Shares(sent)>0 end,4000)
 check(BC.SyncState(outcome.id).delta~=nil,tag..': the listing is saved and in the Sync delta')
 return outcome.id
end

-- 1. The count itself: stack copies of rows that are not locked.
Login()
local E=Nexus.LoadoutEvidence
check(E.ShareMinimum()==31,'the minimum is 31 ordinary copies')
check(E.MeetsShareMinimum(Rows(300001,30))==false and E.MeetsShareMinimum(Rows(300001,31))==true,'30 copies are refused and 31 allowed')
check(E.MeetsShareMinimum(Rows(300001,15,2))==false,'15 names of 2 copies are 30 copies')
check(E.MeetsShareMinimum(Rows(300001,10,3,1))==true,'10 names of 3 copies and 1 more are 31 copies')
check(E.MeetsShareMinimum(nil)==false and E.MeetsShareMinimum({})==false,'a missing or empty list is refused')
local unreadable=Rows(300001,31);unreadable[32]='x'
check(E.MeetsShareMinimum(unreadable)==false and E.MeetsShareMinimum({{spellId=300001,stacks=-31}})==false,'a list with a row that cannot be read is refused')
local mixed=Rows(300001,30)
for i=1,6 do mixed[#mixed+1]={spellId=310000+i,quality=3,stacks=1,locked=true} end
check(E.MeetsShareMinimum(mixed)==false,'locked copies do not count: 30 ordinary and 6 locked are refused')
-- The one explanation, in every shipped language.
local L=Nexus.Localization
check(Nexus.CommunityInternals.ShownReason(REFUSAL)==L.Text('library.error.share_min_echoes'),'the refusal is shown through its localized text')
check(L.Text('library.error.share_min_echoes')==REFUSAL,'the English text is the reason itself')

-- 2. Share Build: exactly 30 refused, exactly 31 accepted; in stack copies.
Refused('thirty copies',Rows(300001,30))
Refused('fifteen names of two',Rows(300001,15,2))
check(Copies(Rows(300001,15,2))==30 and Copies(Rows(300041,10,3,1))==31,'fixture: the stacked lists hold 30 and 31 copies')
Refused('thirty and six locked',Rows(300001,30),{{spellId=310001,quality=3,stacks=1},{spellId=310002,quality=3,stacks=1},
 {spellId=310003,quality=3,stacks=1},{spellId=310004,quality=3,stacks=1},{spellId=310005,quality=3,stacks=1},{spellId=310006,quality=3,stacks=1}})
local saved0,sent0=Count(),#H.sent
local okMissing=Share('no payload',{})
H.Advance(60,.05)
check(okMissing==false and Count()==saved0 and Shares(sent0)==0,'a Share with no Echo list is refused, saved nowhere and not sent')
local listed=Accepted('thirty-one copies',Rows(300101,31))
Accepted('eleven names',Rows(300041,10,3,1))

-- An edit of a listing at the minimum is sent as before.
sent0=#H.sent
local okEdit31,whyEdit31=CB.EditBuild(listed,'Thirty-one copies renamed','Synthetic')
check(okEdit31==true,'an edit of a 31-copy listing is accepted: '..tostring(whyEdit31))
T.Until(H,function() return Shares(sent0)>0 end,4000)
check(BC.Get(listed).title=='Thirty-one copies renamed' and Shares(sent0)>0,'and its new revision is sent')
H.Advance(60,.05)

-- 3. Update from Wishlist: an update that would publish 30 copies is
-- refused and the shared listing stays as it is.
local before=H.Clone((BC.Get(listed)))
assert(A.SetFirstLoadoutWishlistIdentity('Smaller',Rows(300101,30),{}))
H.Advance(4,.1)
sent0=#H.sent
local okUpdate,whyUpdate=CB.UpdateFromWishlist(listed)
H.Advance(60,.05)
check(okUpdate==false and whyUpdate==REFUSAL,'an update to 30 copies is refused with the one reason: '..tostring(whyUpdate))
check(T.Equal((BC.Get(listed)),before),'the shared listing is unchanged')
check(BC.SyncState(listed).delta~=nil and Shares(sent0)==0,'it stays shared, and nothing new is sent')
Logout()

-- 4. Automatic: both DPS records on a 30-copy loadout share nothing.
Login()
Use(Rows(300201,30),1)
sent0=#H.sent
Fight('dummy',400000);Fight('lk',500000)
H.Advance(120,.05)
local dummy,lk=D.GetCharacterBest('dummy'),D.GetCharacterBest('lk')
check(dummy and lk and dummy.dps>0 and lk.dps>0,'30 copies: both records are saved and ranked locally')
check(dummy.buildId~=nil and dummy.buildId==lk.buildId,'30 copies: both are recorded on one page')
local small=BC.Get(dummy.buildId)
check(small~=nil and small.autoShareHeld==true and BC.SyncState(small.id).delta==nil,'30 copies: the page stays held with both records')
check(dummy.autoShareHeld==true and lk.autoShareHeld==true,'30 copies: and so do both records')
check(Shares(sent0)==0,'30 copies: nothing is sent: '..Shares(sent0))
-- 31 copies with both records: shared.
Use(Rows(300241,31),1)
sent0=#H.sent
Fight('dummy',600000);Fight('lk',700000)
T.Until(H,function() return Shares(sent0)>0 end,4000)
dummy,lk=D.GetCharacterBest('dummy'),D.GetCharacterBest('lk')
check(dummy.buildId==lk.buildId and BC.Get(dummy.buildId).autoShareHeld==nil,'31 copies: the page of both records is released')
check(dummy.autoShareHeld==nil and lk.autoShareHeld==nil and Shares(sent0)>0,'31 copies: the records are released and sent')
Logout()

-- 5. A small build shared before the rule: it is kept, stays in the Sync
-- delta and is relayed; a new record on it is saved but not sent.
Login()
local priorRows=Rows(300301,30)
local echoes={}
for _,r in ipairs(priorRows) do echoes[#echoes+1]={spellId=r.spellId,quality=2,stacks=1} end
local owner='mintest@ebonhold'
local put=BC.Put({id='prior-small',title='Prior small build',description='Synthetic',author='Mintest',ownerKey=owner,
 ownerVerified=true,isMine=true,realm='ebonhold',class='MAGE',postedAt=100,lastModified=100,echoes=echoes,
 loadoutAvailable=true,needsFullBuild=false})
T.Until(H,function() return BC.Get('prior-small')~=nil end,4000)
check(put~=false and BC.SyncState('prior-small').delta~=nil,'a small build shared before is kept in the Sync delta')
check(S.BroadcastBuild(BC.Get('prior-small'))==true,'and a relay of it is still admitted')
local priorBefore=H.Clone((BC.Get('prior-small')))
Use(priorRows)
H.Advance(30,.05)
sent0=#H.sent
Fight('dummy',400000)
H.Advance(120,.05)
local row=D.GetCharacterBest('dummy')
check(row and row.dps>0 and row.buildId=='prior-small','the new record is saved on that build: '..tostring(row and row.buildId))
check(row.autoShareHeld==true,'the record of a 30-copy loadout is held')
local records=0
for i=sent0+1,#H.sent do if Plain(H.sent[i].text):find('^WLD2|') then records=records+1 end end
check(records==0,'and is not sent with the build\'s Echo list: '..records)
check(T.Equal((BC.Get('prior-small')),priorBefore) and BC.SyncState('prior-small').delta~=nil,'the build itself is unchanged and still shared')
-- An edit or a retry would send that small listing again: both are refused
-- with the one reason, and the listing stays exactly as it is.
sent0=#H.sent
local okEdit,whyEdit=CB.EditBuild('prior-small','Prior small build renamed','Synthetic')
H.Advance(60,.05)
check(okEdit==false and whyEdit==REFUSAL,'an edit of a 30-copy listing is refused with the one reason: '..tostring(whyEdit))
-- INJECTED: Sync's record of an expired Share of this listing, the state in
-- which Retry Share is offered.
local realStatus=S.GetShareStatus
S.GetShareStatus=function(id)
 if id=='prior-small' then return {kind='share',id=id,terminal=true,outcome='expired',version='100'} end
 return realStatus(id)
end
check(CB.CanRetryShare('prior-small')==true,'fixture: the expired Share of the small listing is otherwise retryable')
local okRetry,whyRetry=CB.RetryShare('prior-small')
S.GetShareStatus=realStatus
H.Advance(60,.05)
check(okRetry==false and whyRetry==REFUSAL,'a retry of a 30-copy listing is refused with the one reason: '..tostring(whyRetry))
check(T.Equal((BC.Get('prior-small')),priorBefore) and BC.SyncState('prior-small').delta~=nil,'after both the listing is unchanged and still shared')
check(Shares(sent0)==0,'and neither sent anything: '..Shares(sent0))
Logout()

-- 6. The Saved Build Share: a 30-copy Saved Build is refused, saves no
-- listing and sends nothing; the same route accepts 31 copies.
local function SavedMirror()
 -- The Build Library imports the character's Saved Builds when it opens.
 CB.Show()
 local id
 T.Until(H,function()
  for candidate,summary in pairs(BC.Summaries() or {}) do
   if summary.importedSavedBuild==true and summary.isMine==true then id=candidate end
  end
  return id~=nil
 end,4000)
 H.Advance(10,.05)
 return id
end
Login()
Use(Rows(300001,30))
local mirror=SavedMirror()
check(BC.Get(mirror)~=nil and #BC.Get(mirror).echoes==30,'fixture: a 30-copy Saved Build mirror is saved locally')
saved0,sent0=Count(),#H.sent
local okSaved,whySaved=CB.PublishImportedBuild(mirror)
H.Advance(60,.05)
check(okSaved==false and whySaved==REFUSAL,'a 30-copy Saved Build Share is refused with the one reason: '..tostring(whySaved))
check(Count()==saved0 and Shares(sent0)==0 and BC.Get(mirror)~=nil,'no listing is saved, nothing is sent, and the Saved Build stays')
Logout()
Login()
Use(Rows(300001,31))
mirror=SavedMirror()
sent0=#H.sent
okSaved,whySaved=CB.PublishImportedBuild(mirror)
check(okSaved~=false and whySaved~=REFUSAL,'a 31-copy Saved Build Share is not refused: '..tostring(whySaved))
T.Until(H,function() return Shares(sent0)>0 end,4000)
check(Shares(sent0)>0,'and it is sent')
Logout()

-- 7. Update from Wishlist to the exact loadout of a held record page is the
-- player sharing that loadout: the page and its record are released, as
-- with Share Build.
Login()
local updated=Accepted('to be updated',Rows(300141,31))
local heldRows=Rows(300181,31)
Use(heldRows)
H.Advance(30,.05)
Fight('lk',500000)
H.Advance(120,.05)
local heldRecord=D.GetCharacterBest('lk')
local heldPage=heldRecord.buildId
check(heldRecord.autoShareHeld==true and BC.Get(heldPage).autoShareHeld==true,'fixture: one record on a 31-copy loadout is held with its page')
assert(A.SetFirstLoadoutWishlistIdentity('Held loadout',heldRows,{}))
H.Advance(4,.1)
sent0=#H.sent
local okHeld,whyHeld=CB.UpdateFromWishlist(updated)
check(okHeld==true,'the update to the held loadout is accepted: '..tostring(whyHeld))
T.Until(H,function() return D.GetCharacterBest('lk').autoShareHeld==nil end,4000)
H.Advance(120,.05)
check(BC.Get(heldPage).autoShareHeld==nil and BC.SyncState(heldPage).delta~=nil,'the held page is released')
records=0
for i=sent0+1,#H.sent do if Plain(H.sent[i].text):find('^WLD2|') then records=records+1 end end
check(records>0,'and its record is sent: '..records)
Logout()
print('PASS community_share_minimum checks='..checks)
