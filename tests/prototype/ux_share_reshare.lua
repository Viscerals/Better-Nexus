-- The general Share form, the Saved Build action and a receiving addon.
-- Real controllers and Sync, synthetic slots, popup and packet delivery.
-- On 84de3a3f the form skips consent and creates a new mine-* ID per post.
local Pair=dofile('tests/prototype/sync_pair_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('ux_share_reshare')
local DIALOG='NEXUS_SHARE_SAVED_BUILD'
local function E(id,stacks) return {spellId=id,quality=(id-200000)%4,stacks=stacks} end

local function Ready(p)
 return Pair.Ready(p) and not p.e.Nexus.CommunityBuilds.VirtualStats().savedImport.pending
end
local function Mirror(p,slot)
 for _,b in pairs(p.e.Nexus.CommunityBuilds.Builds()) do
  if b.importedSavedBuild and b.serverSlot==slot then return b end
 end
end
local function ModeBytes(p)
 local db=p.e.NexusDB
 local key=p.e.Nexus.SyncModePolicy.Choice().key or 'nexusSyncModeChoice'
 return tostring(db.settings[key])..'|'..tostring(db.settings.syncMode)..'|'..tostring(db.settingsVersion)
end
local function Boot(identical,standalone)
 local slots={}
 for slot,name in pairs({[1]='First',[2]='Second',[102]='Plan'}) do
  slots[slot]={name=name,verified=slot<100,echoes={E(200001,30),E(200002,1)}}
 end
 if not identical then slots[2].echoes={E(200005,31)} end
 local p,peer=Pair.Boot({'SharePeer','OtherPeer'},{5,8},nil,{slots={[1]=slots}})
 local cb=p.e.Nexus.CommunityBuilds
 if standalone then return p,peer,cb end
 cb.Show()
 Pair.Until(function() return Ready(p) and Mirror(p,1) and Mirror(p,2) end)
 Pair.Advance(30)
 return p,peer,cb
end
local function Form(p)
 p.e.Nexus.CommunityBuilds.ShowPostBuild()
 return assert(p.e.NexusPostPopup)
end

local function Pick(P,button,label)
 button:Click()
 for _,f in ipairs(P.H.frames) do
  if f.kind=='Button' and f:IsVisible() then
   for _,region in ipairs({f:GetRegions()}) do
    if region.GetText and V.Plain(region:GetText() or ''):find(label,1,true) then
     f:Click();return
    end
   end
  end
 end
 error('missing menu choice '..label)
end

local function DetailShare(p,cb,id)
 cb.ShowBuild(id)
 local panel=p.e.NexusCommunityBuildsFrame._detailPanel
 Pair.Until(function()
  return Ready(p) and panel._nexusShownId==id and panel.shareBtn:IsVisible() and panel.shareBtn:IsEnabled()
 end)
 p.H.popup=nil
 panel.shareBtn:Click()
 assert(p.H.popup.which==DIALOG and p.H.popup.data.id==id)
 return p.H.popup
end

local function OfferForm(p,f)
 p.H.popup=nil
 f._postGoBtn:Click()
 return p.H.popup and p.H.popup.which==DIALOG and p.H.popup
end

local function Reshare(tag,direct)
 local P,peer,cb=Boot(false)
 local H,mode=P.H,ModeBytes(P)
 local id=Mirror(P,1).id
 local old
 local function Click(form,update)
  local button=form._postGoBtn
  local label=update and 'Update Shared Build...' or 'Share Build...'
  C.expect(button:IsEnabled() and button:GetText()==label,tag..': form offers '..label,button:GetText())
  H.popup=nil;button:Click()
  local popup=H.popup
  if not C.expect(popup and popup.which==DIALOG and popup.data.id==id,
   tag..': the form asks before publishing this mirror') then return end
  local title=form._postTitleBox:_NexusRawText()
  C.expect((popup.arg2:find('as an update',1,true)~=nil)==update
   and popup.arg1==(update and old.title or title) and (not update or popup.arg2:find('Build Title: '..title,1,true)),
   tag..': confirmation identifies the existing listing and the new title on update')
  return popup
 end
 local function Accept(form)
  H.AcceptPopup()
  Pair.Until(function() return not form:IsShown() and Ready(P) end)
  local listing=Pair.Full(P,Mirror(P,1).publishedBuildId)
  C.expect(not form:IsShown() and listing and listing.sourceSavedBuildId==id,tag..': accepted form binds this exact mirror')
  return listing
 end
 if direct then
  DetailShare(P,cb,id)
  H.AcceptPopup()
  Pair.Until(function() return Ready(P) and Mirror(P,1).publishedBuildId end)
  old=Pair.Full(P,Mirror(P,1).publishedBuildId)
 else
  local form=Form(P)
  Pick(P,form._postWishlistBtn,'[Saved Build] First')
  form._postTitleBox:_NexusSetRawText('Public')
  form._postDescBox:_NexusSetRawText('Original description')
  if not Click(form,false) then return end
  old=Accept(form)
  C.expect(old.title=='Public' and old.description=='Original description',tag..': first Share uses the form text')
 end
 Pair.Until(function() return Pair.Full(peer,old.id) end)
 local before=Pair.Full(peer,old.id).fingerprintHash
 H.perks.serverBuildSlots[1].echoes[2]=E(200003,1)
 H.Notify();P.e.Nexus.GameAdapter.Poll()
 cb.Hide();cb.Show()
 Pair.Until(function()
  local m=Mirror(P,1)
  return Ready(P) and m and m.fingerprintHash~=before
 end)
 C.guard(Mirror(P,1).id==id,tag..': changed Echo preserves mirror ID')
 local form=Form(P)
 Pick(P,form._postWishlistBtn,'[Saved Build] First')
 C.expect(form._postTitleBox:_NexusRawText()==old.title and form._postDescBox:_NexusRawText()==old.description,
  tag..': update starts with the public text')
 form._postTitleBox:_NexusSetRawText('Revised')
 form._postDescBox:_NexusSetRawText('Changed description')
 -- Model a long localized button caption measured by the client.
 form._postGoBtn.GetTextWidth=function() return 330 end
 Pick(P,form._postWishlistBtn,'[Saved Build] First')
 C.expect(form._postGoBtn:GetWidth()>=354,tag..': update caption has room for its measured text and end caps')
 local popup=Click(form,true)
 if not popup then return end
 P.e.StaticPopupDialogs[DIALOG].OnHide(popup.frame)
 H.AcceptPopup()
 C.guard(form:IsShown() and Pair.Full(P,old.id).lastModified==old.lastModified,
  tag..': cancel and late Accept leave the listing and form intact')
 if not Click(form,true) then return end
 local current=Accept(form)
 local received=Pair.Until(function()
  local row=Pair.Full(peer,old.id)
  return row and row.lastModified==current.lastModified and row.fingerprintHash==current.fingerprintHash
   and row.description=='Changed description' and row.title=='Revised'
 end,2000)
 local rows=0
 for _,row in pairs(peer.e.Nexus.CommunityBuilds.Builds()) do
  if row.author=='SharePeer' then rows=rows+1 end
 end
 print('OBSERVED',tag,old.id,current.id,old.lastModified,current.lastModified,before,current.fingerprintHash,rows)
 C.expect(current.id==old.id and current.postedAt==old.postedAt and current.lastModified>old.lastModified
  and current.fingerprintHash~=before and current.fingerprintHash==Mirror(P,1).fingerprintHash,
  tag..': same public ID and posting date, newer revision and new Echoes')
 C.expect(received and rows==1,tag..': peer stores one full revised row',rows)
 C.guard(ModeBytes(P)==mode and #H.actions==0,tag..': unchanged mode and no game action')
end

C.scenario('R1 detail Share then form update',function() Reshare('R1',true) end)
C.scenario('R2 first form Share then form update',function() Reshare('R2',false) end)

C.scenario('R3 authority, drafts and unrelated posts',function()
 local P,peer,cb=Boot(true)
 local H,e=P.H,P.e
 assert(e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local mode=ModeBytes(P)
 local sent=#H.sent
 local function Ordinary(form,class)
  H.popup=nil;form._postGoBtn:Click()
  local status=assert(cb.ShareStatus())
  Pair.Until(function() return Ready(P) and Pair.Full(P,status.id) end)
  local row=Pair.Full(P,status.id)
  C.guard(not form:IsShown() and not H.popup and row.id:match('^mine%-') and not row.sourceSavedBuildId
   and row.class==class and row.title=='Same','R3: independent post for '..class)
  return row
 end
 local f=Form(P)
 Pick(P,f._postWishlistBtn,'[Wishlist] Plan')
 f._postTitleBox:_NexusSetRawText('Same')
 local unbound=Ordinary(f,'MAGE')
 local function Offer(slot,update)
  H.popup=nil;f._postGoBtn:Click()
  local popup=H.popup
  return C.expect(popup and popup.which==DIALOG and popup.data.id==Mirror(P,slot).id
   and (popup.arg2:find('as an update',1,true)~=nil)==update
   and popup.arg2:find('Your saved Sync mode is Off',1,true),
   'R3: correct source, action and mode for slot '..slot)
 end
 f=Form(P)
 f._postTitleBox:_NexusSetRawText('Same')
 f._postDescBox:_NexusSetRawText('Before choosing')
 Pick(P,f._postWishlistBtn,'[Saved Build] Second')
 if not Offer(2,false) then return end
 H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local other=Pair.Full(P,Mirror(P,2).publishedBuildId)
 C.expect(other.title=='Same' and other.description=='Before choosing' and other.id~=unbound.id,
  'R3: keep typed fields and never adopt an unbound row with the same owner, class, title and Echoes')
 f=Form(P)
 if not Offer(1,false) then return end
 f._postDescBox:_NexusSetRawText('Unconfirmed')
 H.AcceptPopup();Pair.Advance(2)
 C.expect(f:IsShown() and not Mirror(P,1).publishedBuildId,'R3: stale description approval cannot save')
 if not Offer(1,false) then return end
 local unit=e.UnitName
 e.UnitName=function() return 'OtherPeer','Ebonhold' end
 H.AcceptPopup();e.UnitName=unit;Pair.Advance(2)
 C.expect(not Mirror(P,1).publishedBuildId,'R3: other player cannot accept')
 if not Offer(1,false) then return end
 assert(e.Nexus.SyncModePolicy.ApplyChoice('automatic'))
 H.AcceptPopup()
 assert(e.Nexus.SyncModePolicy.ApplyChoice('off'))
 Pair.Advance(2)
 C.expect(not Mirror(P,1).publishedBuildId,'R3: Off confirmation cannot authorize a subsequent Automatic share')
 if not Offer(1,false) then return end
 local first=H.perks.serverBuildSlots[1]
 first.echoes={E(200004,31)}
 H.AcceptPopup();Pair.Advance(2)
 C.expect(not Mirror(P,1).publishedBuildId,'R3: replaced live slot invalidates approval before mirror refresh')
 first.echoes=H.perks.serverBuildSlots[2].echoes
 f._postTitleBox:_NexusSetRawText('Same')
 if not Offer(1,false) then return end
 H.AcceptPopup()
 C.setup(not f._postGoBtn:IsEnabled(),'R3: publication is pending')
 -- Both edits return to the seeds from before the approved text.
 f._postTitleBox:_NexusSetRawText('First')
 f._postDescBox:_NexusSetRawText('')
 H.AcceptPopup()
 Pair.Until(function() return Ready(P) and Mirror(P,1).publishedBuildId end)
 local id=Mirror(P,1).publishedBuildId
 C.expect(id~=other.id and id~=unbound.id and Pair.Full(P,id).description=='Unconfirmed'
  and f:IsShown() and f._postTitleBox:_NexusRawText()=='First' and f._postDescBox:_NexusRawText()=='',
  'R3: only confirmed snapshot commits, later edits stay visible')
 local link='https://discord.com/channels/1/2/3'
 if not Offer(1,true) then return end
 assert(cb.EditBuild(id,'Edited','Newer public description',link))
 Pair.Until(function() return Ready(P) and Pair.Full(P,id).link==link end)
 H.AcceptPopup();Pair.Advance(2)
 C.expect(Pair.Full(P,id).title=='Edited' and f:IsShown(),'R3: newer listing invalidates stale approval')
 cb.ShowPostBuild()
 f=Form(P)
 -- The harness does not instantiate UIPanelButtonTemplate's font string.
 local label=f._postClassBtn:CreateFontString()
 f._postClassBtn.GetFontString=function() return label end
 Pick(P,f._postClassBtn,'Warrior')
 f._postTitleBox:_NexusSetRawText('Same')
 local unrelated=Ordinary(f,'WARRIOR')
 f=Form(P)
 f._postTitleBox:_NexusSetRawText('Updated')
 if not Offer(1,true) then return end
 H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local row=Pair.Full(P,id)
 C.expect(row.title=='Updated' and row.description=='Newer public description' and row.link==link
  and row.class=='MAGE' and row.ownerKey==other.ownerKey,'R3: keep link, untouched description, owner and class')
 for _,b in ipairs({unbound,other,unrelated}) do
  local after=Pair.Full(P,b.id)
  C.guard(after.lastModified==b.lastModified and after.sourceSavedBuildId==b.sourceSavedBuildId,
   'R3: unrelated listing unchanged',b.id)
 end
 -- Historical titles fit the catalog even when the field cannot show them.
 row.title=string.rep('T',81)
 row.description=string.rep('L',2001)
 row.lastModified=row.lastModified+1
 local ok,why=e.Nexus.BuildCatalog.Put(row)
 assert(ok or why=='ROOT_MUTATION_PENDING',tostring(why))
 Pair.Until(function() return Ready(P) and Pair.Full(P,id).title==row.title end)
 f=Form(P)
 H.popup=nil;f._postGoBtn:Click()
 C.expect(not H.popup and f:IsShown() and f._shareStatus:GetText():find('title is too long',1,true),
  'R3: an unshown stored title is never replaced with the slot name')
 f._postTitleBox:_NexusSetRawText('Short title')
 f._postGoBtn:Click()
 C.expect(not H.popup and f:IsShown() and f._shareStatus:GetText():find('description is too long',1,true)
  and Pair.Full(P,id).description==row.description,'R3: an unseen description is never cleared')
 -- After the oversized fields failed to seed, neither empty box is an edit.
 cb.ShowPostBuild()
 f=Form(P)
 Pick(P,f._postWishlistBtn,'[Saved Build] Second')
 C.expect(f._postTitleBox:_NexusRawText()=='Same' and f._postDescBox:_NexusRawText()=='Before choosing',
  'R3: switching from oversized fields loads the other listing without losing its text')
 cb.ShowPostBuild()
 H.perks.serverBuildSlots={}
 H.Notify();e.Nexus.GameAdapter.Poll()
 f=Form(P)
 C.expect(not f._postGoBtn:IsEnabled() and f._postGoBtn:GetText()=='Share Build',
  'R3: an empty source list cannot retain an update action')
 C.guard(ModeBytes(P)==mode and #H.sent==sent and not Pair.Full(peer,id),'R3: Off stays Off with no send')
end)

C.scenario('R4 plain update and explicit edits',function()
 local P,_,cb=Boot(false)
 local H=P.H
 assert(P.e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local f=Form(P)
 f._postTitleBox:_NexusSetRawText('My public title')
 f._postDescBox:_NexusSetRawText('My public notes')
 assert(OfferForm(P,f));H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local m=Mirror(P,1)
 local id=m.publishedBuildId
 local function Update(title,description,link,label)
  local before=Pair.Full(P,id)
  DetailShare(P,cb,m.id)
  H.AcceptPopup()
  Pair.Until(function() return Ready(P) and Pair.Full(P,id).lastModified>before.lastModified end)
  local row=Pair.Full(P,id)
  C.expect(row.title==title and row.description==description and row.link==link,
   'R4: '..label,row.title..' / '..row.description)
 end
 Update('My public title','My public notes',nil,'plain My Builds update keeps the form text')
 local link='https://discord.com/channels/1/2/3'
 assert(cb.EditBuild(id,'Published edit','Keep me',link))
 Pair.Until(function() return Ready(P) and Pair.Full(P,id).link==link end)
 Update('Published edit','Keep me',link,'plain update keeps edited public fields and link')
 assert(cb.EditBuild(m.id,'Mirror title',m.description))
 Pair.Until(function() return Ready(P) and Mirror(P,1).title=='Mirror title' end)
 H.perks.serverBuildSlots[1].echoes[2]=E(200006,1)
 H.Notify();P.e.Nexus.GameAdapter.Poll()
 cb.Hide();cb.Show()
 Pair.Until(function() return Ready(P) and Mirror(P,1).fingerprintHash~=m.fingerprintHash end)
 Update('Mirror title','Keep me',link,'explicit mirror title survives import without promoting default text')
 assert(cb.EditBuild(m.id,'Mirror title','Mirror notes'))
 Pair.Until(function() return Ready(P) and Mirror(P,1).description=='Mirror notes' end)
 Update('Mirror title','Mirror notes',link,'explicit mirror description takes effect')
 assert(cb.EditBuild(m.id,'Unpublished edit','Unpublished notes'))
 Pair.Until(function() return Ready(P) and Mirror(P,1).title=='Unpublished edit' end)
 f=Form(P)
 f._postTitleBox:_NexusSetRawText('Confirmed instead')
 f._postDescBox:_NexusSetRawText('')
 assert(OfferForm(P,f));H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 Update('Confirmed instead','',link,'confirmed form replaces pending mirror edits including a deliberate clear')
 DetailShare(P,cb,m.id)
 assert(cb.EditBuild(id,'More recent','Changed after approval',link))
 Pair.Until(function() return Ready(P) and Pair.Full(P,id).title=='More recent' end)
 H.AcceptPopup();Pair.Advance(2)
 C.expect(Pair.Full(P,id).title=='More recent','R4: a new public revision retires the detail confirmation')
end)

C.scenario('R5 form survives Library close',function()
 local P,_,cb=Boot(false)
 local f=Form(P)
 cb.Hide()
 if not C.expect(f:IsShown() and OfferForm(P,f),'R5: closed Library permits confirmation') then return end
 cb.Show();cb.Hide()
 P.H.AcceptPopup()
 Pair.Advance(3)
 C.expect(not f:IsShown() and Mirror(P,1).publishedBuildId and not P.e.NexusCommunityBuildsFrame:IsShown(),
  'R5: Library visibility does not retire the live form approval')
end)

C.scenario('R6 standalone form without a mirror',function()
 local P=Boot(false,true)
 local H,e=P.H,P.e
 local cb=e.Nexus.CommunityBuilds
 assert(e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local mode,sent=ModeBytes(P),#H.sent
 local walks=0
 for _,name in ipairs({'BeginRelatedCursor','BeginSavedMirrorCursor'}) do
  local open=assert(e.Nexus.BuildCatalog[name])
  e.Nexus.BuildCatalog[name]=function(...) walks=walks+1;return open(...) end
 end
 local f=Form(P)
 local popup=OfferForm(P,f)
 if not C.expect(popup,'R6: confirmation works before first Library open',f._shareStatus:GetText()) then return end
 e.StaticPopupDialogs[DIALOG].OnHide(popup.frame)
 H.AcceptPopup();Pair.Advance(1)
 C.guard(not Mirror(P,1) and f:IsShown(),'R6: no source materialized on cancel or late accept')
 assert(OfferForm(P,f))
 f:Hide()
 H.AcceptPopup()
 C.guard(not Mirror(P,1),'R6: closing the form retires its approval')
 f=Form(P)
 assert(OfferForm(P,f))
 local slot=H.perks.serverBuildSlots[1]
 local before=slot.echoes
 slot.echoes={E(200005,31)}
 H.AcceptPopup();Pair.Advance(1)
 C.guard(not Mirror(P,1),'R6: standalone approval checks the live slot')
 slot.echoes=before
 assert(OfferForm(P,f));H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local m=Mirror(P,1)
 local row=Pair.Full(P,m.publishedBuildId)
 C.expect(row.sourceSavedBuildId==m.id and row.fingerprintHash==m.fingerprintHash,
  'R6: confirmed standalone Share commits the exact source and publication together')
 slot.echoes[2]=E(200006,1)
 H.Notify();e.Nexus.GameAdapter.Poll()
 f=Form(P)
 assert(OfferForm(P,f));H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local after=Pair.Full(P,row.id)
 C.expect(after.lastModified>row.lastModified and after.fingerprintHash~=row.fingerprintHash
  and Mirror(P,1).publishedBuildId==row.id and Mirror(P,1).fingerprintHash==after.fingerprintHash,
  'R6: standalone re-share keeps the current Echoes on the same listing and mirror')
 C.guard(walks==0 and not e.NexusCommunityBuildsFrame and not Mirror(P,2) and cb.VirtualStats().savedImport.jobs==0,
  'R6: no Library, unrelated mirror or full import')
 C.guard(ModeBytes(P)==mode and #H.sent==sent,'R6: Off is unchanged and sends nothing')
end)

C.scenario('R7 another Share completes under the form',function()
 local P,_,cb=Boot(false)
 local m=Mirror(P,1)
 assert(cb.EditBuild(m.id,'From My Builds','Earlier public notes'))
 Pair.Until(function() return Ready(P) and Mirror(P,1).title=='From My Builds' end)
 DetailShare(P,cb,m.id)
 P.H.AcceptPopup()
 local f=Form(P)
 C.setup(f._postTitleBox:_NexusRawText()=='First','R7: still showing the original slot seed')
 Pair.Until(function() return Ready(P) and Mirror(P,1).publishedBuildId end)
 C.expect(f._postGoBtn:GetText()=='Update Shared Build...' and f._postTitleBox:_NexusRawText()=='From My Builds'
  and f._postDescBox:_NexusRawText()=='Earlier public notes','R7: refresh unchanged fields with the new target')
 assert(OfferForm(P,f));P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local row=Pair.Full(P,Mirror(P,1).publishedBuildId)
 C.expect(row.title=='From My Builds' and row.description=='Earlier public notes','R7: no silent overwrite on Accept')
 assert(cb.EditBuild(m.id,'New name','New notes'))
 Pair.Until(function() return Ready(P) and Mirror(P,1).title=='New name' end)
 DetailShare(P,cb,m.id);P.H.AcceptPopup()
 f=Form(P)
 f._postTitleBox:_NexusSetRawText('Still typing')
 Pair.Until(function() return Ready(P) and Pair.Full(P,row.id).lastModified>row.lastModified end)
 C.expect(f._postTitleBox:_NexusRawText()=='Still typing' and f._postDescBox:_NexusRawText()=='New notes',
  'R7: refresh the untouched field and keep the typed one')
end)

C.scenario('R8 recent slot still importing',function()
 local P,_,cb=Boot(false,true)
 cb.Show()
 local f=Form(P)
 C.setup(cb.VirtualStats().savedImport.pending and not Mirror(P,1),'R8: first slot is still importing')
 f._postDescBox:_NexusSetRawText('Keep this draft')
 C.expect(not OfferForm(P,f) and f._shareStatus:GetText():find('prepar',1,true),
  'R8: report preparation accurately',f._shareStatus:GetText())
 Pair.Until(function() return Ready(P) and Mirror(P,1) end)
 local popup=OfferForm(P,f)
 if not C.expect(popup and popup.data.id==Mirror(P,1).id,'R8: same selection proceeds after import',f._shareStatus:GetText()) then return end
 P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 C.guard(Pair.Full(P,Mirror(P,1).publishedBuildId).description=='Keep this draft','R8: draft intact')
end)

C.scenario('R9 repurposed slot after reload',function()
 local P,_,cb=Boot(false)
 assert(P.e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local f=Form(P)
 f._postTitleBox:_NexusSetRawText('Old public build')
 f._postDescBox:_NexusSetRawText('Public notes')
 assert(OfferForm(P,f));P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 local m=Mirror(P,1)
 local old=Pair.Full(P,m.publishedBuildId)
 assert(cb.EditBuild(m.id,'Incoming title',m.description))
 Pair.Until(function() return Ready(P) and Mirror(P,1).title=='Incoming title' end)
 P.H.perks.serverBuildSlots[1]={name='Other purpose',verified=true,echoes={E(200006,31)}}
 P=Pair.Rejoin(1)
 cb=P.e.Nexus.CommunityBuilds
 local popup=DetailShare(P,cb,m.id)
 C.expect(popup.arg1==old.title and popup.arg2:find('Build Title: Incoming title',1,true),
  'R9: identify both the old listing and explicit incoming title after reload')
 P.e.StaticPopupDialogs[DIALOG].OnHide(popup.frame)
 P.H.AcceptPopup()
 C.guard(Pair.Full(P,old.id).lastModified==old.lastModified,'R9: cancel retains the old listing')
 DetailShare(P,cb,m.id);P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and Pair.Full(P,old.id).lastModified>old.lastModified end)
 local updated=Pair.Full(P,old.id)
 C.expect(updated.title=='Incoming title' and updated.description=='Public notes'
  and updated.fingerprintHash~=old.fingerprintHash,'R9: only the edited mirror field accompanies the new Echoes')
 assert(cb.EditBuild(m.id,'Incoming title','Pending notes'))
 Pair.Until(function() return Ready(P) and Mirror(P,1).description=='Pending notes' end)
 assert(cb.EditBuild(old.id,'New public title','Newer notes'))
 Pair.Until(function() return Ready(P) and Pair.Full(P,old.id).title=='New public title' end)
 local newer=Pair.Full(P,old.id)
 DetailShare(P,cb,m.id);P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and Pair.Full(P,old.id).lastModified>newer.lastModified end)
 local final=Pair.Full(P,old.id)
 C.expect(final.title==newer.title and final.description==newer.description,
  'R9: a pending mirror edit cannot replace a newer public revision')
end)

C.scenario('R10 a long edit and a preexisting unknown field',function()
 local P,_,cb=Boot(false)
 local m=Mirror(P,1)
 DetailShare(P,cb,m.id);P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and Mirror(P,1).publishedBuildId end)
 local title,description=string.rep('T',80),string.rep('D',2000)
 assert(cb.EditBuild(m.id,title,description))
 Pair.Until(function() return Ready(P) and Mirror(P,1).description==description end)
 local raw=P.e.NexusDB.authorityBundle.communityBuilds[m.id]
 -- Older readers also retain userDescription and lastPublishedAt in
 -- their 4,096-byte unknown-data budget. Never duplicate the text.
 C.expect(type(raw.pendingShareEdit)=='string' and #raw.pendingShareEdit<=320,
  'R10: pending intent stays compact at the text limits',#(raw.pendingShareEdit or ''))
 raw.pendingShareEdit='T-:s:garbage'
 P=Pair.Rejoin(1)
 cb=P.e.Nexus.CommunityBuilds
 C.guard(not Mirror(P,1).pendingShareEdit,'R10: historical data cannot act as edit intent')
 DetailShare(P,cb,m.id);P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) end)
 C.expect(P.e.NexusDB.authorityBundle.communityBuilds[m.id].pendingShareEdit=='T-:s:garbage',
  'R10: keep a previously unknown value through reload and Share')
end)

C.scenario('R11 standalone Share with independently confirmed locked copies',function()
 local P=Boot(false,true)
 local H,e=P.H,P.e
 assert(e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local rows={}
 for i=1,85 do
  local id=210000+i
  H.AddEcho(id,'Echo '..i,2,5)
  rows[i]={spellId=id,stacks=1,quality=2,locked=false}
  if i>79 then H.locked[#H.locked+1]={spellId=id,stacks=1} end
 end
 H.perks.serverBuildSlots[1].echoes=rows
 H.perks.serverActiveSlot=1
 H.Notify();e.Nexus.GameAdapter.Poll()
 Pair.Advance(30)
 local f=Form(P)
 C.setup(OfferForm(P,f),'R11: the active slot resolves 79 ordinary plus 6 locked',f._shareStatus:GetText())
 H.perks.serverActiveSlot=0
 H.AcceptPopup();Pair.Advance(2)
 C.guard(not Mirror(P,1) and f:IsShown(),'R11: withdrawn active evidence invalidates consent')
 H.perks.serverActiveSlot=1
 assert(OfferForm(P,f))
 H.locked[1].spellId=210001
 H.Notify();e.Nexus.GameAdapter.Poll()
 H.AcceptPopup();Pair.Advance(2)
 C.guard(not Mirror(P,1) and f:IsShown(),'R11: a different set of six locked copies cannot use the old consent')
 assert(OfferForm(P,f))
 H.AcceptPopup();Pair.Advance(4)
 local m=Mirror(P,1)
 local row=m and Pair.Full(P,m.publishedBuildId)
 C.expect(row and not f:IsShown() and #row.echoes==79 and #row.lockedEchoes==6
  and #m.echoes==79 and #m.lockedEchoes==6 and m.fingerprintHash==row.fingerprintHash,
  'R11: standalone Share commits the proven split in both records')
end)

C.scenario('R12 a different catalog write starts after opening confirmation',function()
 local P,_,cb=Boot(false)
 assert(P.e.Nexus.SyncModePolicy.ApplyChoice('off'))
 local f=Form(P)
 f._postDescBox:_NexusSetRawText('Waiting for another save')
 assert(OfferForm(P,f))
 local other=Mirror(P,2)
 local ok,why=cb.EditBuild(other.id,'Another edit',other.description)
 C.setup(ok and why=='ROOT_MUTATION_PENDING','R12: separate write has a real catalog ticket',why)
 P.H.AcceptPopup()
 C.expect(f:IsShown() and f._postGoBtn:IsEnabled() and f._shareStatus:GetText():find('prepar',1,true),
  'R12: refused confirmation shows preparation on the form',f._shareStatus:GetText())
 Pair.Until(function() return Ready(P) and Mirror(P,2).title=='Another edit' end)
 C.guard(not Mirror(P,1).publishedBuildId,'R12: a refusal has no automatic retry')
 assert(OfferForm(P,f));P.H.AcceptPopup()
 Pair.Until(function() return Ready(P) and not f:IsShown() end)
 C.expect(Pair.Full(P,Mirror(P,1).publishedBuildId).description=='Waiting for another save',
  'R12: original draft can be confirmed once the other save finishes')
end)

C.finish('(one source-bound listing through the Saved Build action and Share form)')
