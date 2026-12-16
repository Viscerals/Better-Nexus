-- Actual incoming protocol, Share popup, lifecycle, and library filter controls.
local S=dofile('tests/prototype/share_test_support.lua');local T=S.T
local H,C=S.Boot()
local data={id='incoming-wire-share-test',t='Synthetic incoming summary',
 a='Other-Ebonhold',o=Nexus.Identity.OwnerKey('Other','Ebonhold'),
 c='MAGE',m=time(),h='a1',n=3}
local wire='WLBI|Other-Ebonhold|'..Nexus.Codec.Base64Encode(Nexus.Codec.JSONEncode(data))
Nexus.Sync.HandleIncoming(wire,'Other-Ebonhold')
local busy=C.ManualPreparationStatus()
assert(busy.relevant and not busy.ready,'actual incoming protocol retains catalog work')
local first=S.Post('NEXUS-TEST-THREE-COPIES');local id=first.id
assert(first.localPending and not first.localSaved and not first.queueAdmitted,'Share waits behind actual incoming work')
T.Until(H,function()return Nexus.CommunityBuilds.ShareStatus(id).localSaved end)
local incoming=assert(C.Get(data.id))
assert(incoming.title==data.t and incoming.ownerKey==data.o,'original incoming summary commits normally')
local record=assert(C.Get(id))
assert(record.echoes[1].stacks==31 and record.ordinaryComplete==true,'the 31 supplied copies are complete ordinary evidence')
assert(H.putCalls[id]==1 and #H.shareCalls==1 and H.shareCalls[1].id==id,'one local commit queues the same approved ID once')
assert(Nexus.CommunityBuilds.ShareStatus(id).queueAdmitted,'normal Sync transport accepts the saved partial-size build')

Nexus.CommunityBuilds.Show()
local frame=assert(NexusCommunityBuildsFrame)
local function Click(button)
 assert(button:IsVisible() and button:IsEnabled(),'normal visible enabled library control')
 button:Click()
end
local LF=dofile('tests/prototype/library_filter_support.lua')
LF.Set(frame,'qualified',true)
LF.Set(frame,'mine',true)
assert(LF.InForce(frame,'mine') and not LF.Row(frame,'mine'):IsShown(),'the Mine chip marks the selected scope; the "+" menu no longer offers it')
-- Mine lists the player's own builds whatever "Require both DPS records" says
-- (it left Mine empty until both records existed), and shows no box for it:
-- the saved requirement stays ticked here and the listing below still appears.
assert(Nexus.CommunityBuilds.DiagnosticSnapshot().filterQualifiedOnly==true and not LF.InForce(frame,'qualified')
 and not LF.Row(frame,'qualified'):IsShown(),'the DPS-records requirement keeps its saved choice and has neither chip nor menu row under Mine')
frame._searchBox:SetText('NEXUS-TEST-THREE-COPIES')
frame._searchBox:GetScript('OnTextChanged')(frame._searchBox,true)
local function Published(count)
 T.Until(H,function()
  local view=Nexus.CommunityBuilds.DiagnosticSnapshot()
  return view.projectionCurrent and view.resultCount==count and view.displayedCount==count
 end)
end
Published(1)
local rows=assert(Nexus.ViewProjections.Builds({scope='mine',currentClassOnly=true,
 qualifiedOnly=true,search='NEXUS-TEST-THREE-COPIES',sortMode='dps'}))
assert(#rows==1 and rows[1].id==id,'actual My Builds projection contains the approved exact ID')
assert(not rows[1]._nexusQualified,'no synthetic DPS records were invented')
-- All Shared applies the requirement: the box is shown there, and with it
-- ticked this build (no DPS record) is not listed until it is unticked.
Click(LF.Chip(frame,'mine'))
assert(table.concat(LF.Labels(frame),'|'):find('Require both DPS records',1,true),'the DPS-records chip is shown under All Shared')
Published(0)
Click(LF.Chip(frame,'qualified'));assert(not LF.InForce(frame,'qualified'));Published(1)
assert(not LF.InForce(frame,'mine') and LF.Row(frame,'mine'):IsShown(),'no Mine chip now marks All Shared; the "+" menu offers Mine again')
assert(H.putCalls[id]==1 and #H.shareCalls==1,'listing/filter reads do not resubmit or broadcast')
assert(#H.actions==0,'Share and listing do not mutate game resources or server Wishlists')
print('PASS actual incoming Sync contention, one 31-copy Share, My Builds/All Shared listing, truthful DPS qualification')
