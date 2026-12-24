-- The Discord copy, the private report and the folder path of /nexus report,
-- driven through the real command, page, builder, runtime and adapter with
-- synthetic data only. An offline focus/highlight check is NOT proof that a
-- 3.3.5a client keeps the selection or of what its clipboard receives.
local R=dofile('tests/prototype/select_recovery_support.lua')
local scenario,finish=R.Checks()
local function has(text,part) return text:find(part,1,true)~=nil end
local function button(H,label,parent)
 for _,b in ipairs(H.frames)do
  if b.kind=='Button' and b:GetText()==label and b:GetParent()==parent then return b end
 end
 error('button not found: '..label)
end
local function Lines(text) local out={};for line in (text..'\n'):gmatch('(.-)\n') do out[#out+1]=line end;return out end
local function Waiting(H)
 R.AutoSubmit(H);H.Advance(20)
 return assert(Nexus.GameAdapter.SelectRecoveryFacts().unresolved,'fixture: the own Select is unresolved')
end
-- Counts every client service, adapter gate and Perks read made by fn.
local function Passive(H,A,fn)
 local calls,service,adapter=0,{},{}
 for name,f in pairs(H.service) do
  if type(f)=='function' then service[name]=f;H.service[name]=function(...)calls=calls+1;return f(...)end end
 end
 for _,k in ipairs({'InFlight','PendingActions','UnconfirmedLatch','GrantedCount','Owned','RequestGranted','RecheckSelect',
  'Take','Ready','RivalDetected','AutoAcceptOn','OrdinaryBoardAllowed','Board','Poll','Level','Horizon'}) do
  local f=A[k];if type(f)=='function' then adapter[k]=f;A[k]=function(...)calls=calls+1;return f(...)end end
 end
 local perks=ProjectEbonhold.Perks
 ProjectEbonhold.Perks=setmetatable({},{__index=function(_,k)calls=calls+1;return perks[k] end})
 local ok,a,b=pcall(fn)
 ProjectEbonhold.Perks=perks
 for k,f in pairs(adapter) do A[k]=f end
 for k,f in pairs(service) do H.service[k]=f end
 assert(ok,a)
 return a,b,calls
end
-- Every kept line is whole: it is a line the unbounded sources produced.
local function Bounded(check,body,meta,label)
 check(#body<=1800 and meta.bytes==#body and Nexus.SupportReport.DISCORD_MAX_BYTES==1800,label..': within 1800 bytes: '..#body)
 check(Nexus.Identity.ValidUtf8(body)==true,label..': valid UTF-8')
 check(body:sub(1,21)=='Nexus support summary',label..': starts with the documented words')
 local last=Lines(body);last=last[#last]
 local count=last:match('^%[(%d+) line%(s%) left out or shortened; Prepare private report file keeps the full record%]$')
 check(tonumber(count)==meta.omitted,label..': the last line counts what is missing: '..last)
end

scenario('an ordinary Auto wait fits one short message',function(check)
 local H,A=R.Boot();local own=Waiting(H)
 local M=Nexus.SupportReport
 local saved,requests,attempts=Nexus.Codec.JSONEncode(NexusDB),H.grantedRequests,H.selectAttempts
 local body,meta,calls=Passive(H,A,function() return M.DiscordSummary() end)
 check(calls==0,'no client service, gate, getter or Perks read: '..calls)
 check(H.grantedRequests==requests and H.selectAttempts==attempts and saved==Nexus.Codec.JSONEncode(NexusDB) and NexusSupportStorage==nil,
  'nothing is requested, sent, saved or loaded')
 Bounded(check,body,meta,'wait')
 check(#body>=500 and #body<=1000,'an ordinary wait stays in the 500 to 1000 target: '..#body)
 check(has(body,'\nBuild: '..Nexus.Release.buildLabel..'; character alias: session-'),'the exact build and the session alias')
 check(has(table.concat(M.Prepare({}).chunks),'characterAlias='..body:match('alias: (session%-%d+)')),'the same alias ties it to the private report')
 check(has(body,'\nAuto: selected=yes effective=rechecking ') and has(body,'\nAuto reason: waiting for the result'),'the Auto state and reason')
 check(has(body,'\nSelect unresolved: local #1 spell='..R.X) and has(body,'pre-send count=0 last count=0') and has(body,' age at last poll='),
  'the outstanding Select with its counts and age')
 check(has(body,'\nSession pause: paused=no') and has(body,'\nNo incident was retained') and has(body,'\nOrb action: ') and has(body,'\nRecorded Lua errors: none'),
  'the pause, the absent incident, the Orb state and the error state: '..body)
 check(not has(body,'PrototypeTester'),'no character name')
 R.Grant(H,R.X);H.perks.pendingSelectSpellId=nil;H.Advance(1)
 body,meta=M.DiscordSummary();Bounded(check,body,meta,'resolved')
 check(has(body,'\nSelect unresolved: none') and has(body,'\nSelect resolved: local #1 ') and has(body,'outcome=proven'),'the newest resolved Select is a recent event: '..body)
end)

scenario('unread is not unknown, and an owner that cannot answer is neither',function(check)
 local _,A=R.Boot();local M,facts,effective=Nexus.SupportReport,A.SelectRecoveryFacts,Nexus.AutomationEffectiveState
 local row={ordinal=7,spellId=R.X,quality=2,baseline=0,phase='grant',wait='unread',postsend='unread',competing=0,entries=0,rechecks=0,sentAt=10,sampledAt=55}
 A.SelectRecoveryFacts=function() return {submitted=7,unresolved=row,outcomes={}} end
 local body=M.DiscordSummary()
 check(has(body,'Select unresolved: local #7 ') and has(body,' pre-send count=0 last count=unknown ') and has(body,' wait=unread '),
  'the unread wait is named and the count it could not read is unknown, never 0: '..body)
 A.SelectRecoveryFacts=function() error('PRIVATEFAILURE') end;Nexus.AutomationEffectiveState=nil
 local ok,broken=pcall(M.DiscordSummary)
 A.SelectRecoveryFacts,Nexus.AutomationEffectiveState=facts,effective
 check(ok and has(broken,'Select: unavailable') and has(broken,'Auto: effective state unavailable') and not has(broken,'PRIVATEFAILURE'),
  'failing owners read as unavailable: '..tostring(broken))
end)

scenario('a failed start-up leads the message',function(check)
 R.Boot();local M,snapshot=Nexus.SupportReport,Nexus.SupportReport.StartupSnapshot
 M.StartupSnapshot=function() return {state='failed',coreReady=false,reason='SOURCE_KEY_WIDTH_EXCEEDED',
  failure={stage='migration',detail=string.rep('d',64),keyWidth={path='communityBuilds',depth=2,keyType='string',keyBytes=300,limit=128,exception='none'}}} end
 local body,meta=M.DiscordSummary();M.StartupSnapshot=snapshot
 Bounded(check,body,meta,'failed start-up')
 local list=Lines(body)
 check(list[3]:find('^STARTUP FAILED: state failed') and list[4]=='  reason: SOURCE_KEY_WIDTH_EXCEEDED','right after the build: '..list[3]..' / '..tostring(list[4]))
 check(has(body,'stage=migration') and has(body,'refused key: communityBuilds'),'with the retained failure facts: '..body)
end)

scenario('the selected incident, not the newest one, and an Orb action',function(check)
 R.Boot();local M,support=Nexus.SupportReport,Nexus.SupportIncidents
 for i=1,3 do support.Record('catalog-refusal',{reason='REASON'..i,producer='p'..i,counts={ordinary=79+i,locked=i,total=79+2*i},committed=false}) end
 local runtime=Nexus.OrbRuntime;local view,runner=runtime.RecoveryView,runtime.RunnerView
 runtime.RunnerView=function() return {initialized=true} end
 runtime.RecoveryView=function() return {pending=true,restored=false,state='WAITING',recovery='none',gate='choice'} end
 local body,meta=M.DiscordSummary(support.History()[2])
 runtime.RecoveryView,runtime.RunnerView=view,runner
 Bounded(check,body,meta,'incident')
 check(meta.incidentId==support.History()[2].id and has(body,'\nIncident: catalog-refusal / REASON2\n') and not has(body,'REASON3'),'the selected incident: '..body)
 check(has(body,'\nCounted at refusal: 81 ordinary, 2 locked, 83 total') and has(body,'\nResult: this write did not commit.'),'its counts and result')
 check(has(body,'\nOrb action: unresolved in this session; state=WAITING; recovery=none; waiting for=choice'),'and the Orb state')
end)

scenario('an unresolved Orb action keeps its evidence beside an unresolved Select, an incident and the newest error',function(check)
 local H=R.Boot();Waiting(H)
 local M,runtime=Nexus.SupportReport,Nexus.OrbRuntime;local view,runner=runtime.RecoveryView,runtime.RunnerView
 runtime.RunnerView=function() return {initialized=true} end
 runtime.RecoveryView=function() return {pending=true,restored=true,state='WAITING',recovery='RECHECKING',gate='choice',spendObserved=true,
  choiceSent=true,choiceObserved=true,selectedKey=R.X..':2',removed=R.W..':1',pickInFlight=false,loadoutChanged=false,autoRefresh=true} end
 local orb=M.OrbLines()
 local body,meta=M.DiscordSummary();Bounded(check,body,meta,'Orb and Select')
 check(has(body,'\nSelect unresolved: local #1 ') and has(body,'\n'..orb[1]..'\n'..orb[2]..'\n') and has(orb[2],'spend=yes; choice=sent,observed; selected='..R.X..':2; source='..R.W..':1'),
  'the spend, the choice, the selected Echo and the source: '..body)
 Nexus.SupportIncidents.Record('catalog-refusal',{reason=string.rep('R',150),producer='p',counts={ordinary=80,locked=6,total=86},committed=false})
 Nexus.Errors.Record('synthetic','NEWEST'..string.rep('e',400))
 body,meta=M.DiscordSummary()
 runtime.RecoveryView,runtime.RunnerView=view,runner
 Bounded(check,body,meta,'with an incident and an error')
 check(has(body,'\nSelect unresolved: local #1 ') and has(body,orb[2]) and has(body,'\nIncident: ') and has(body,'NEWESTeee'),'an incident and the newest error take nothing from it: '..body)
end)

scenario('a failed start-up keeps the newest error before the general explanations',function(check)
 R.Boot();local M,snapshot=Nexus.SupportReport,Nexus.SupportReport.StartupSnapshot
 for i=1,3 do Nexus.SupportIncidents.Record('catalog-refusal',{reason=string.rep('R',150),producer=string.rep('p',60),detail=string.rep('d',400),counts={ordinary=80,locked=6,total=86},committed=false}) end
 Nexus.Errors.Record('synthetic','NEWEST'..string.rep('e',400))
 M.StartupSnapshot=function() return {state='failed',coreReady=false,reason='SOURCE_KEY_WIDTH_EXCEEDED',failure={stage='migration',detail=string.rep('d',64),
  keyWidth={path='communityBuilds',depth=2,keyType='string',keyBytes=300,limit=128,exception='none'}}} end
 local body,meta=M.DiscordSummary();M.StartupSnapshot=snapshot
 Bounded(check,body,meta,'failed start-up under pressure')
 check(has(body,'STARTUP FAILED') and has(body,'refused key: ') and has(body,'NEWESTeee'),'the failure facts and the newest error stay: '..body)
 check(not has(body,'is a business rule') and not has(body,'(the key, the character'),'and the explanations give way: '..body)
end)

scenario('Cyrillic, emoji and broken bytes stay valid under pressure; the cap holds',function(check)
 local H=R.Boot();Waiting(H)
 local M,support,errors=Nexus.SupportReport,Nexus.SupportIncidents,Nexus.Errors
 local cyrillic,emoji='\208\159\209\128\208\190\208\178\208\181\209\128\208\186\208\176','\240\159\152\128'
 for shift=0,7 do
  support.Clear()
  local pad=string.rep('x',shift)
  for i=1,6 do support.Record('catalog-refusal',{reason=pad..string.rep(cyrillic..emoji,20),producer=string.rep(emoji,60),
   detail=string.rep('d',400),counts={ordinary=80,locked=6,total=86},limits={ordinary=79,locked=6,total=85},committed=false}) end
  errors.Record('synthetic',pad..string.rep(emoji..cyrillic,40))
  local effective=Nexus.AutomationEffectiveState
  Nexus.AutomationEffectiveState=function() local e=effective();e.reason=pad..string.rep(cyrillic,80);return e end
  local body,meta=M.DiscordSummary();Nexus.AutomationEffectiveState=effective
  Bounded(check,body,meta,'pressure '..shift)
  check(has(body,cyrillic) and has(body,emoji),'pressure '..shift..': whole characters are kept')
  check(meta.omitted>0 and has(body,'\nSelect unresolved: local #1 ') and has(body,'\nOrb action: ') and has(body,'\nAuto: selected=yes')
   and has(body,'\nRecorded Lua errors: '),'pressure '..shift..': every priority line outlives the detail: '..body)
 end
 support.Clear();support.Record('catalog-refusal',{reason='bad\255\208 tail\128 ok|pipe\1x',producer='p',counts={ordinary=1,locked=0,total=1},committed=false})
 local body,meta=M.DiscordSummary();Bounded(check,body,meta,'broken bytes')
 check(has(body,'/ bad?? tail? ok|pipe'),'a broken byte is one "?", a pipe stays one pipe: '..body)
end)

scenario('a line that was shortened and then left out is counted once',function(check)
 local H=R.Boot();Waiting(H);local M,orb=Nexus.SupportReport,Nexus.SupportReport.OrbLines
 local _,before=M.DiscordSummary()
 M.OrbLines=function() return {'Orb action: none unresolved','  evidence',string.rep('w',5000)} end
 local body,after=M.DiscordSummary();M.OrbLines=orb
 check(not has(body,'www'),'fixture: the long line is over the target and left out')
 check(after.omitted==before.omitted+1,'one line, one count: '..before.omitted..' to '..after.omitted)
end)

scenario('the page: one stable selected text, released on Escape and Close, and the folder path',function(check)
 local H,A=R.Boot();Waiting(H)
 local M=Nexus.SupportReport
 SlashCmdList.NEXUS('report')
 local page=assert(NexusSupportReport,'/nexus report opens the page');local box=page.copyBox;local highlights=0
 rawset(box,'HighlightText',function(self,from,to) if from==nil and to==nil and self:HasFocus() then highlights=highlights+1 end end)
 local _,_,calls=Passive(H,A,function() button(H,'Copy Discord summary',page):Click() end)
 local body=box:GetText()
 check(calls==0 and body==M.DiscordSummary() and box:HasFocus() and highlights==1,'the click selects the whole Discord summary and reads no game state')
 check(has(page.copyNote:GetText(),'press Ctrl+C') and has(page.copyNote:GetText(),'Ctrl+A') and has(page.copyNote:GetText(),#body..' of 1800 bytes'),
  'the note names both keys and the size: '..page.copyNote:GetText())
 box:Insert('typed over')
 check(box:GetText()==body and highlights==2,'a typed key does not change the text, and it is selected again')
 H.Advance(5);Nexus.SupportIncidents.Record('catalog-refusal',{reason='LATER',producer='p',counts={ordinary=1,locked=0,total=1},committed=false})
 button(H,'Next',page):Click();Nexus.SupportReportUI.Show()
 check(box:GetText()==body,'later events and a repaint leave the shown copy as it was')
 box:GetScript('OnEscapePressed')(box)
 check(not box:HasFocus() and page:IsShown(),'Escape releases the keyboard first')
 button(H,'Copy folder path',page):Click()
 check(box:GetText()=='%LOCALAPPDATA%\\ebonhold\\WTF\\Account' and box:HasFocus() and highlights==3,'the folder path is selected alone: '..box:GetText())
 local note=page.copyNote:GetText()
 check(has(note,'Ctrl+C') and has(note,'Ctrl+A') and has(note,'Win+R') and has(note,'NexusSupport.lua') and has(note,'WTF\\Account'),'with the Windows steps and the manual-install folder: '..note)
 button(H,'Close',page):Click()
 check(not page:IsShown() and not box:HasFocus(),'Close releases the keyboard')
end)

scenario('the private report: one file, the previous one kept, a private copy when there is none',function(check)
 local H=R.Boot();Waiting(H)
 local M,UI=Nexus.SupportReport,Nexus.SupportReportUI
 local reloads=0;ReloadUI=function() reloads=reloads+1 end
 SlashCmdList.NEXUS('report');local page=NexusSupportReport;local box=page.copyBox
 LoadAddOn=function() return false end
 button(H,'Prepare private report file',page):Click()
 check(has(page.prepared:GetText(),'Not prepared: ') and box:GetText()==M.Summary() and box:HasFocus(),'no component: the long copy is selected instead')
 check(has(page.copyNote:GetText(),'send it privately') and #box:GetText()<=M.SUMMARY_MAX_BYTES,'and is labelled private: '..page.copyNote:GetText())
 LoadAddOn=function(name)
  if name~='NexusSupport' then return false end
  dofile('companion/NexusSupport/Storage.lua');H.Fire('ADDON_LOADED','NexusSupport');return true
 end
 button(H,'Copy Discord summary',page):Click();local discord=box:GetText()
 button(H,'Prepare private report file',page):Click()
 local stored=assert(NexusSupportDB and NexusSupportDB.report,'the report is stored')
 check(box:GetText()==discord and has(page.prepared:GetText(),'not yet verified on disk'),'a prepared file leaves the copy field alone and claims no file on disk')
 local text=table.concat(stored.chunks)
 for _,line in ipairs(Lines(discord)) do
  if line:find('^Auto') or line:find('^Select') or line:find('^Session') or line:find('^Orb action') then check(has(text,line:gsub(' %.%.%.$','')),'the file has the full line: '..line:sub(1,40)) end
 end
 local id=stored.meta.id
 local prepare=M.Prepare;M.Prepare=function() error('synthetic builder failure') end
 check(UI.PrepareFile(false)==nil and NexusSupportDB.report.meta.id==id and box:GetText()==M.Summary(),'a failed build keeps the previous report and shows the private copy')
 M.Prepare=prepare
 page:Hide();NexusSupportStorage=nil;LoadAddOn=function() return false end
 check(UI.PrepareFile(false)==nil and not box:HasFocus(),'a hidden page takes no keyboard focus')
 check(reloads==0,'and nothing reloads the client')
end)

scenario('Inspect prepared report after a reload loads the component for that click and reads the kept report',function(check)
 NexusSupportDB,NexusSupportStorage=nil,nil
 local H,page,loads
 local function Lazy(name)
  loads=loads+1
  if name~='NexusSupport' then return false end
  dofile('companion/NexusSupport/Storage.lua');H.Fire('ADDON_LOADED','NexusSupport');return true
 end
 -- A new session: only the saved table is left; the component is not loaded.
 local function Session(load)
  NexusSupportStorage=nil;H=R.Boot();loads=0;LoadAddOn=load or Lazy
  SlashCmdList.NEXUS('report');page=NexusSupportReport
 end
 local function Saved() return Nexus.Codec.JSONEncode(NexusSupportDB or {}) end
 local function Inspect() button(H,'Inspect prepared report',page):Click();return page.prepared:GetText() end
 local ABSENT='No prepared report is stored for this account.'
 Session()
 local text=Inspect()
 check(text==ABSENT and loads==1 and NexusSupportDB.report==nil,'nothing stored: says so after looking: '..text)
 local meta=assert(Nexus.SupportReportUI.PrepareFile(false),'fixture: a report is stored')
 local kept=Saved()
 Session()
 check(loads==0 and NexusSupportStorage==nil and has(page.storage:GetText(),'not loaded'),'opening the page after the reload loads nothing')
 text=Inspect()
 check(loads==1 and has(text,'Stored report '..meta.id..': ') and has(text,'checksum '..meta.checksum) and has(text,'matches its own checksum'),
  'the click reads the kept report: '..text)
 check(has(page.storage:GetText(),'report '..meta.id),'and the storage line agrees: '..page.storage:GetText())
 check(Inspect()==text and loads==1 and Saved()==kept,'a second click loads nothing more; the saved report is unchanged')
 Session(function() loads=loads+1;return nil,'DISABLED' end)
 text=Inspect()
 check(text=='Support storage: left untouched (the NexusSupport component is not installed or is disabled).' and Saved()==kept,'a disabled component is not an absent report: '..text)
 Session();LoadAddOn=nil;text=Inspect()
 check(has(text,'this client cannot load the support component on demand') and not has(text,ABSENT),'nor is a client that cannot load it: '..text)
 Session(function() return true end);text=Inspect()
 check(has(text,'did not register its storage') and not has(text,ABSENT),'nor a component without its storage: '..text)
 Session();NexusSupportDB.format=2;kept=Saved();text=Inspect()
 check(has(text,'left untouched (the saved data was written by a newer version (2))') and Saved()==kept,'data of a newer version is named and kept: '..text)
 Session(function() NexusSupportStorage={Status=function() error('x') end};return true end);text=Inspect()
 check(has(text,'the support component did not answer') and not has(text,ABSENT),'a component that does not answer is named: '..text)
 NexusSupportDB,NexusSupportStorage=nil,nil
end)
-- Which package produced a report. The identity table is the one
-- tools/build_package.py writes (docs/UPDATE_NOTICES.md): a stable package keeps
-- buildLabel "source", so its label alone would read like a checkout.
scenario('every report output names the package that made it',function(check)
 local H=R.Boot();local own=Waiting(H);check(own~=nil,'fixture: a waiting Auto')
 local M,release=Nexus.SupportReport,Nexus.Release
 local version,label,channel=release.version,release.buildLabel,release.channel
 local function Outputs(why,v,l,c,want,failure)
  release.version,release.buildLabel,release.channel=v,l,c
  local incident={kind='share',reason='FIXTURE',build=l}
  local body,meta=M.DiscordSummary();Bounded(check,body,meta,why)
  check(has(body,'\nBuild: '..want..'; character alias: session-'),why..': Discord summary: '..body:match('Build: [^\n]*'))
  local summary=M.Summary()
  check(has(summary,'\nBuild: '..want..'; character alias: session-') and #summary<=M.SUMMARY_MAX_BYTES,why..': long summary')
  local report=M.Prepare({});local text=table.concat(report.chunks)
  check(has(text,'\nbuild='..want..'\n') and report.meta.build==want,why..': private report text and stored header: '..tostring(report.meta.build))
  check(report.meta.bytes==#text and #text<=M.TOTAL_BYTES,why..': the declared size is the real one')
  for _,chunk in ipairs(report.chunks)do check(#chunk<=M.CHUNK_BYTES,why..': chunk bound') end
  check(has(table.concat(M.IncidentLines(incident),'\n'),'\nBuild at failure: '..failure),why..': incident build')
 end
 Outputs('stable','1.20.1','source','stable','1.20.1 stable','1.20.1 stable')
 Outputs('source checkout','1.20.1','source','development','source','source')
 Outputs('internal','1.20.1','test.99102-01aa8a9f','internal','test.99102-01aa8a9f','test.99102-01aa8a9f')
 Outputs('public test','1.20.0-beta.1','test.99094-7ed5cba0','public-test','test.99094-7ed5cba0','test.99094-7ed5cba0')
 Outputs('a prerelease marked stable','1.20.0-beta.1','source','stable','source','source')
 -- An incident that kept no build says so; it does not borrow the package's.
 release.version,release.buildLabel,release.channel='1.20.1','source','stable'
 check(has(table.concat(M.IncidentLines({kind='share'}),'\n'),'\nBuild at failure: not retained'),'no build retained stays that')
 -- A long or hostile version cannot widen a report or take it away.
 release.version=string.rep('9',5000)
 local body,meta=M.DiscordSummary();Bounded(check,body,meta,'long version')
 check(#M.Prepare({}).meta.build<=64,'a long stable version is bounded in the stored header')
 release.version='1.20.1'
 local identity=Nexus.ReleaseIdentity
 Nexus.ReleaseIdentity=function() error('hostile') end
 check(has(M.DiscordSummary(),'\nBuild: source;'),'an identity that raises falls back to the label')
 Nexus.ReleaseIdentity=identity
 release.version,release.buildLabel,release.channel=version,label,channel
end)

finish()
