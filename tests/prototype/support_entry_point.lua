-- /nexus report is the one advertised support entry: Options, Settings, the
-- bare command list and Help name it, and its own page opens the existing log
-- viewer. Every older command still opens what it did. Real modules, synthetic
-- data; how the two windows look in a 3.3.5a client is not proven here.
local R=dofile('tests/prototype/select_recovery_support.lua')
local scenario,finish=R.Checks()
local function has(text,part) return text:find(part,1,true)~=nil end
local function button(H,label,parent)
 for _,b in ipairs(H.frames)do
  if b.kind=='Button' and b:GetText()==label and b:GetParent()==parent then return b end
 end
 error('button not found: '..label)
end
local function Heard(H,fn)
 local real,mark,out=print,#H.chat,{}
 print=function(...) out[#out+1]=tostring((...)) end
 local ok,err=pcall(fn);print=real;assert(ok,err)
 for i=mark+1,#H.chat do out[#out+1]=tostring(H.chat[i]) end
 return table.concat(out,'\n')
end

scenario('Options, Settings, the bare command and Help start at the Support report',function(check)
 local H=R.Boot();local P=Nexus.Panel
 P.Show()
 local reports,viewers=0,0
 local function Walk(items)
  for _,item in ipairs(items or {}) do
   local text=tostring(item.text)
   if text=='Support report...' then reports=reports+1 elseif text:find('[Ll]og viewer') then viewers=viewers+1 end
   if type(item.menuList)=='table' then Walk(item.menuList) end
  end
 end
 Walk(P.MoreMenuItems(NexusPanel._menuBtn))
 check(reports==1 and viewers==0,'Options lists the Support report once and no log viewer: '..reports..'/'..viewers)
 local rows={};for _,row in ipairs(Nexus.SettingsWindow.Rows('support')) do rows[#rows+1]=row.text end
 local settings=table.concat(rows,'|')
 check(has(settings,'|Support report') and not has(settings,'Log viewer'),'Settings lists the Support report alone: '..settings)
 for _,typed in ipairs({'','nosuchcommand'}) do
  local said=Heard(H,function() SlashCmdList.NEXUS(typed) end)
  check(has(said,'| report') and not has(said,'| log'),'"/nexus '..typed..'" names report, not log: '..said)
 end
 local topics=Nexus.Help.Topics
 for _,id in ipairs({'troubleshooting','about'}) do
  NexusLogViewer=nil;Nexus.SupportReportUI.Hide()
  Nexus.Help.Show(id);NexusHelpWindow.topicOpen:Click()
  check(topics[id].open=='Open Support report' and NexusSupportReport:IsShown() and NexusLogViewer==nil,'Help > '..id..' opens the Support report')
 end
 local reference
 for _,page in ipairs(Nexus.Help.Pages) do if page.id=='troubleshooting' then reference=page.text end end
 check(has(reference,'/nexus report - start here for support') and has(reference,'View diagnostic logs') and has(reference,'Send logs privately, never in public'),
  'the Reference starts at /nexus report and keeps logs private')
end)

scenario('View diagnostic logs opens the existing viewer and keeps the report',function(check)
 local H=R.Boot();R.AutoSubmit(H);H.Advance(20)
 SlashCmdList.NEXUS('report');local page=NexusSupportReport
 button(H,'Copy Discord summary',page):Click();local shown=page.copyBox:GetText()
 local saved,actions,attempts,requests=Nexus.Codec.JSONEncode(NexusDB),#H.actions,H.selectAttempts,H.grantedRequests
 button(H,'View diagnostic logs',page):Click()
 check(NexusLogViewer and NexusLogViewer:IsShown() and not page:IsShown() and not page.copyBox:HasFocus(),'the viewer opens in the page\'s place')
 local tabs=0
 for _,b in ipairs(H.frames) do if b.tabKey and b:GetParent()==NexusLogViewer then tabs=tabs+1 end end
 check(tabs==12 and button(H,'Prepare paged log export',NexusLogViewer)~=nil,'with its 12 tabs and its paged export: '..tabs)
 check(Nexus.Codec.JSONEncode(NexusDB)==saved and #H.actions==actions and H.selectAttempts==attempts and H.grantedRequests==requests and NexusSupportStorage==nil,
  'nothing is saved, sent, requested, spent or loaded')
 NexusLogViewer:Hide();SlashCmdList.NEXUS('report')
 check(page:IsShown() and page.copyBox:GetText()==shown,'the next /nexus report still holds the copy')
end)

scenario('a stopped start-up has no viewer: the report stays, whole',function(check)
 local H=R.Boot()
 local real,show=Nexus.StartupStatus,Nexus.LogViewer.Show
 Nexus.StartupStatus=function() return {state='failed',coreReady=false,reason='STORE_INVALID',failure={stage='STORE_AUTHORITY_PENDING',owner='LoadoutEvidence.Init'}} end
 LoadAddOn=function(name)
  if name~='NexusSupport' then return false end
  dofile('companion/NexusSupport/Storage.lua');H.Fire('ADDON_LOADED','NexusSupport');return true
 end
 local opened=0;Nexus.LogViewer.Show=function() opened=opened+1 end
 SlashCmdList.NEXUS('report');local page=NexusSupportReport
 button(H,'Prepare private report file',page):Click()
 button(H,'Copy Discord summary',page):Click()
 local prepared,copy,id=page.prepared:GetText(),page.copyBox:GetText(),NexusSupportDB.report.meta.id
 check(has(copy,'STARTUP FAILED') and has(prepared,'not yet verified on disk'),'fixture: a failed start-up with a prepared file')
 Heard(H,function() button(H,'View diagnostic logs',page):Click() end)
 local text=page.prepared:GetText()
 check(opened==0 and page:IsShown(),'no viewer is opened and the page stays')
 check(has(text,'opens after start-up finishes') and has(text,prepared),'the page says why and keeps the prepared file\'s instructions: '..text)
 check(page.copyBox:GetText()==copy and NexusSupportDB.report.meta.id==id,'the copy and the prepared report are unchanged')
 Nexus.StartupStatus,Nexus.LogViewer.Show=real,show
end)

scenario('before local start-up /nexus report answers and the button refuses',function(check)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusLogViewer=nil;NexusSupportStorage=nil
 local H=dofile('tests/prototype/harness.lua')
 for line in io.lines('Nexus.toc') do
  line=line:gsub('\r','')
  if line~='' and not line:match('^#') then assert(loadfile((line:gsub('\\','/'))))('Nexus',{}) end
 end
 check(Nexus.StartupStatus==nil,'fixture: no event has started Nexus')
 SlashCmdList.NEXUS('report');local page=NexusSupportReport
 Heard(H,function() button(H,'View diagnostic logs',page):Click() end)
 check(page:IsShown() and NexusLogViewer==nil and has(page.prepared:GetText(),'opens after start-up finishes'),'the page stays and says why')
end)

scenario('every older command still opens what it did',function(check)
 for _,typed in ipairs({'log','logs','errors','err','log errors','perf','performance','trace'}) do
  local H=R.Boot();NexusLogViewer=nil
  Heard(H,function() SlashCmdList.NEXUS(typed) end)
  check(NexusLogViewer~=nil and NexusLogViewer:IsShown(),'/nexus '..typed..' opens the viewer')
 end
 for _,typed in ipairs({'report','support'}) do
  local H=R.Boot();if NexusSupportReport then NexusSupportReport:Hide() end
  SlashCmdList.NEXUS(typed)
  check(NexusSupportReport:IsShown(),'/nexus '..typed..' opens the Support report')
 end
end)
finish()
