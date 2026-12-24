-- One copy for an ordinary Auto wait. A player whose Auto is waiting on a
-- selection has no incident and no Lua error to send: the Copy summary itself
-- has to carry the Auto state and reason and the own Select with its counts.
-- Driven through the real command, page, builder, runtime and adapter with the
-- synthetic Select reproduction. No game, no private data, and an offline
-- focus/highlight check is NOT proof that a 3.3.5a client keeps the selection
-- or of what its clipboard receives.
local R=dofile('tests/prototype/select_recovery_support.lua')
local scenario,finish=R.Checks()
local function has(text,part) return text:find(part,1,true)~=nil end
local function button(H,label,parent)
 for _,b in ipairs(H.frames)do
  if b.kind=='Button' and b:GetText()==label and b:GetParent()==parent then return b end
 end
 error('button not found: '..label)
end
-- Every client service, adapter gate and getter is counted, and so is every
-- Perks field read (the same sweep as select_recovery_controls).
local function Passive(H,A,fn)
 local calls,reads,service,adapter=0,0,{},{}
 for name,f in pairs(H.service) do
  if type(f)=='function' then service[name]=f;H.service[name]=function(...)calls=calls+1;return f(...)end end
 end
 for _,k in ipairs({'InFlight','PendingActions','UnconfirmedLatch','GrantedCount','Owned','RequestGranted','RecheckSelect',
  'Take','Ready','RivalDetected','AutoAcceptOn','OrdinaryBoardAllowed','Board','Poll','Level','Horizon'}) do
  local f=A[k];if type(f)=='function' then adapter[k]=f;A[k]=function(...)calls=calls+1;return f(...)end end
 end
 local perks=ProjectEbonhold.Perks
 ProjectEbonhold.Perks=setmetatable({},{__index=function(_,k)reads=reads+1;return perks[k] end})
 local ok,a,b=pcall(fn)
 ProjectEbonhold.Perks=perks
 for k,f in pairs(adapter) do A[k]=f end
 for k,f in pairs(service) do H.service[k]=f end
 assert(ok,a)
 return a,b,calls,reads
end
local function Waiting(H)
 R.AutoSubmit(H);H.Advance(20)
 local own=Nexus.GameAdapter.SelectRecoveryFacts().unresolved
 assert(own and own.rechecks>=1,'fixture: the own Select is unresolved and was rechecked')
 return own
end

scenario('zero incidents: the summary alone carries the Auto wait',function(check)
 local H,A=R.Boot();local own=Waiting(H)
 local M=Nexus.SupportReport
 check(Nexus.SupportIncidents.Count()==0 and #Nexus.Errors.History()==0,'fixture: no incident and no Lua error')
 local saved=Nexus.Codec.JSONEncode(NexusDB);local requests,attempts=H.grantedRequests,H.selectAttempts
 local body,meta,calls,reads=Passive(H,A,function() return M.Summary() end)
 check(calls==0 and reads==0,'the summary calls no client service, gate or getter and reads no Perks field: calls='..calls..' reads='..reads)
 check(H.grantedRequests==requests and H.selectAttempts==attempts and saved==Nexus.Codec.JSONEncode(NexusDB),
  'it requests nothing, sends nothing and changes no saved data')
 check(NexusSupportStorage==nil and NexusSupportDB==nil,'and loads no storage component')
 check(#body<=M.SUMMARY_MAX_BYTES and meta.bytes==#body,'within the '..M.SUMMARY_MAX_BYTES..' byte bound: '..#body)
 check(has(body,'No incident was retained in this session.'),'it still says that no incident was retained')
 check(has(body,'Auto: selected=yes effective=rechecking rechecks requested this session (all own Selects)='..own.rechecks),
  'the Auto selection, effective state and bounded recheck count: '..body)
 check(has(body,'Auto reason: waiting for the result of the Echo selection already sent'),'the reason of the wait')
 check(has(body,'Select unresolved: local #1 spell='..R.X..' quality=2 pre-send count=0 last count=0 phase=')
  and has(body,' rechecks requested for it='..own.rechecks..' age at last poll='),
  'the outstanding Select with its counts before and as last observed')
 check(has(body,'not a server token') and has(body,'not a server answer'),'labelled as local provenance, never as a server answer')
 check(has(body,'Session pause: paused=no transitions=0'),'and that Nexus is not paused for this session')
 check(not has(body,'PrototypeTester'),'and no character name')
 local auto,incident=body:find('Auto: selected=',1,true),body:find('No incident was retained',1,true)
 local errors=body:find('Recorded Lua errors',1,true)
 check(auto and incident and errors and auto<incident and incident<errors,'the wait evidence precedes the incident and all optional context')
 check(select(2,body:gsub('Select resolved: ',''))==0,'nothing resolved is invented')

 -- The proof arrives: the last action is the resolved Select, before/after.
 R.Grant(H,R.X);H.perks.pendingSelectSpellId=nil;H.Advance(1)
 local after=M.Summary()
 check(has(after,'Select unresolved: none'),'after the grant nothing is outstanding')
 check(has(after,'Select resolved: local #1 spell='..R.X..' quality=2 pre-send count=0 last count=1 ') and has(after,'outcome=proven'),
  'and the last Select states its counts before and after and its outcome: '..after)
end)

-- The effective Auto state does not look at the whole-addon session pause, so
-- a paused session would otherwise read as an Auto that is simply ready.
scenario('a session pause is stated beside the Auto state',function(check)
 local H=R.Boot();H.Offer();SlashCmdList.NEXUS('auto');H.Advance(1)
 local M,pause=Nexus.SupportReport,Nexus.SessionPause
 pause.Pause();H.Advance(1)
 local body=M.Summary();local text=table.concat(M.Prepare({}).chunks)
 check(pause.Status().paused==true and pause.Status().epoch==1,'reading the report leaves the pause as it was')
 check(has(body,'Auto: selected=yes ') and has(body,'Session pause: paused=yes transitions=1'),'the summary states the pause: '..body)
 check(has(text,'Session pause: paused=yes transitions=1'),'and so does the prepared file')
 pause.Resume()
 check(has(M.Summary(),'Session pause: paused=no transitions=2'),'a Resume is a second transition, not a pause')
 local status=pause.Status;pause.Status=function() error('PRIVATEFAILURE') end
 local ok,broken=pcall(M.Summary);pause.Status=status
 check(ok and has(broken,'Session pause: unknown (the owner did not answer)') and not has(broken,'PRIVATEFAILURE'),
  'an owner that cannot answer is unknown, never "not paused"')
end)

-- The adapter's own run-boundary counters, as it holds them for the whole
-- session. They are not tied to a Select and say nothing the game said: an
-- observed count of 0 does not show that no new run began.
local SESSION="Session run boundaries (Nexus's own count, not tied to a Select): "
scenario('the session run-boundary counters are stated, with or without a Select',function(check)
 local H,A=R.Boot()
 local M=Nexus.SupportReport
 local body,_,calls,reads=Passive(H,A,function() return M.Summary() end)
 check(calls==0 and reads==0,'the summary reads no level and calls no client service: calls='..calls..' reads='..reads)
 local counters=body:find('\n'..SESSION..'observed=0 level 80 seen since=no level-up events=0 last level-up level=none\n',1,true)
 local unresolved,incident=body:find('\nSelect unresolved: none\n',1,true),body:find('\nNo incident was retained',1,true)
 check(counters and unresolved and incident and counters<unresolved and unresolved<incident,
  'before any Select: the counters, no level where no level-up was consumed, above the Select line and the incident: '..body)
 check(not has(body,'new run') and not has(body,'New-run') and not has(body,'armed'),'the line states counters, not a rule or a conclusion')
 H.playerLevel=67;H.Fire('PLAYER_LEVEL_UP',67);H.Advance(1)
 check(has(M.Summary(),'\n'..SESSION..'observed=0 level 80 seen since=no level-up events=1 last level-up level=67\n'),
  'a consumed level-up is counted with its level: '..M.Summary())
 H.playerLevel=66

 -- The probe: a Select sent at 66 is of the previous run once the level is 45.
 Waiting(H);H.playerLevel=45;H.Offer(R.next);H.Advance(5)
 check(A.SelectRecoveryFacts().unresolved==nil and A.SelectOutcome(1)=='voided','fixture: with no level 80 observed, a level below the one it was sent at voids the Select')
 body=M.Summary()
 counters,unresolved=body:find('\n'..SESSION..'observed=1 level 80 seen since=no ',1,true),body:find('\nSelect unresolved: none\n',1,true)
 check(counters and unresolved and counters<unresolved,'the counted boundary stands above the Select line: '..body)
 check(has(table.concat(M.Prepare({}).chunks),SESSION..'observed=1 level 80 seen since=no '),'the prepared file states them too')

 H,A=R.Boot();M=Nexus.SupportReport
 H.playerLevel=80;H.Advance(1)
 check(has(M.Summary(),SESSION..'observed=0 level 80 seen since=yes '),'level 80 seen is stated as seen')
 H.playerLevel=66;H.Advance(1)
 check(has(M.Summary(),SESSION..'observed=1 level 80 seen since=no '),'and a lower level after it is one observed boundary')
 local stats=A.LevelBurstStats;A.LevelBurstStats=function() error('PRIVATEFAILURE') end
 local ok,broken=pcall(M.Summary);A.LevelBurstStats=stats
 check(ok and has(broken,'\nSession run boundaries: unknown (the adapter did not answer)\n') and not has(broken,'PRIVATEFAILURE'),
  'an adapter that cannot answer is unknown, never a count')
end)

scenario('the wait evidence survives a near-budget summary',function(check)
 local H=R.Boot();Waiting(H)
 local M,support=Nexus.SupportReport,Nexus.SupportIncidents
 local wide,many={},{}
 for i=1,400 do wide['key'..i]=string.rep('v',200) end
 for i=1,200 do many[#many+1]={spellId=2000000+i,quality=3,stacks=9} end
 for i=1,20 do
  support.Record('catalog-refusal',{reason='WIDE'..i,producer=string.rep('p',400),
   operation=string.rep('o',400),detail=string.rep('d',400),scope=string.rep('s',400),
   counts={ordinary=79+i,locked=6,total=85+i},limits={ordinary=79,locked=6,total=85},
   readiness=wide,affected=many,committed=false})
 end
 for i=1,30 do Nexus.Errors.Record('synthetic '..i,string.rep('e',300)) end
 local body,meta=M.Summary()
 check(#body<=M.SUMMARY_MAX_BYTES and meta.bytes==#body,'the bound holds under pressure: '..#body)
 check(#body>M.SUMMARY_MAX_BYTES-1500,'fixture: the summary really is near its budget: '..#body)
 check(has(body,'Auto: selected=yes effective=') and has(body,'Auto reason: waiting for the result of the Echo selection already sent')
  and has(body,'Select unresolved: local #1 spell='..R.X),'the Auto state, its reason and the outstanding Select are all kept')
 check(has(body,'Incident: catalog-refusal / WIDE20'),'together with the selected incident')
 check(has(body,'Recorded Lua errors retained: ') and has(body,'Newest recorded Lua error: ') and has(body,'context line(s) omitted'),
  'and the error lines: the rows of the other incidents give way first')
 for line in (body..'\n'):gmatch('(.-)\n') do
  if line:find('^Select unresolved: ') then check(has(line,' age at last poll='),'the Select row is whole, never cut mid-line') end
 end
end)

scenario('an owner that cannot answer is unknown, never a guess',function(check)
 local H,A=R.Boot();Waiting(H)
 local M=Nexus.SupportReport
 local effective,facts=Nexus.AutomationEffectiveState,A.SelectRecoveryFacts
 Nexus.AutomationEffectiveState=function() error('PRIVATEFAILURE') end
 A.SelectRecoveryFacts=function() error('PRIVATEFAILURE') end
 local ok,body=pcall(M.Summary)
 Nexus.AutomationEffectiveState=nil
 local absent=M.Summary()
 Nexus.AutomationEffectiveState,A.SelectRecoveryFacts=effective,facts
 check(ok and has(body,'Auto: effective state unavailable (the runtime did not answer)')
  and has(body,'Select: unavailable (the adapter did not answer)'),'failing owners read as unavailable: '..tostring(body))
 check(ok and not has(body,'PRIVATEFAILURE') and not has(body,'selected=') and not has(body,'Select unresolved'),
  'with no exception text and no invented state')
 check(has(absent,'Auto: effective state unavailable (the runtime did not answer)'),'and so does a runtime that was never published')
end)

scenario('the file route and the page keep working; the copy field is focused and highlighted',function(check)
 local H=R.Boot();Waiting(H)
 local M=Nexus.SupportReport
 local report=M.Prepare({});local text=table.concat(report.chunks)
 local summary=M.Summary()
 check(has(text,'-- ordinary Select recovery (memory only; facts as observed, not refreshed) --'),'the prepared file keeps its own section')
 for line in (summary..'\n'):gmatch('(.-)\n') do
  if line:find('^Auto') or line:find('^Select') then check(has(text,line),'the file carries the same line as the summary: '..line:sub(1,48)) end
 end
 SlashCmdList.NEXUS('report')
 local page=assert(NexusSupportReport,'/nexus report opens the page')
 local box=page.copyBox;local highlights={}
 rawset(box,'HighlightText',function(self,from,to) highlights[#highlights+1]={from,to,self:HasFocus()} end)
 check(not box:HasFocus(),'opening the page takes no keyboard focus')
 local attempts=H.selectAttempts
 button(H,'Copy Discord summary',page):Click()
 check(box:GetText()==M.DiscordSummary() and has(box:GetText(),'Select unresolved: local #1'),'Copy Discord summary fills the one copy field with the summary')
 check(box:HasFocus(),'the copy field has keyboard focus')
 check(#highlights==1 and highlights[1][1]==nil and highlights[1][2]==nil and highlights[1][3]==true,
  'and a highlight of its whole text is requested once, after the focus (the native result is not checked here)')
 check(H.selectAttempts==attempts,'the click sends no game action')
 button(H,'Clear focus',page):Click()
 check(not box:HasFocus(),'Clear focus gives the keyboard back')
 button(H,'Copy Discord summary',page):Click();button(H,'Close',page):Click()
 check(not page:IsShown() and not box:HasFocus(),'closing the page does not leave the keyboard in a hidden field')
 SlashCmdList.NEXUS('report')
 -- The private file fallback is still the explicit second button.
 LoadAddOn=function(name)
  if name~='NexusSupport' then return false end
  dofile('companion/NexusSupport/Storage.lua');H.Fire('ADDON_LOADED','NexusSupport');return true
 end
 local prepared=assert(Nexus.SupportReportUI.PrepareFile(false),'Prepare private report file still prepares the file')
 check(type(NexusSupportDB)=='table' and has(table.concat(NexusSupportDB.report.chunks),'Select unresolved: local #1'),
  'and the stored report carries the Select evidence')
 check(prepared.checksum==M.Checksum(NexusSupportDB.report.chunks) and has(page.prepared:GetText(),'not yet verified on disk'),
  'with its checksum, and still without claiming a file on disk')
 NexusSupportDB=nil;NexusSupportStorage=nil;LoadAddOn=function() return false end
 check(Nexus.SupportReportUI.PrepareFile(false)==nil and has(page.prepared:GetText(),'Nothing was changed.')
  and box:GetText()==M.Summary() and has(page.copyNote:GetText(),'is private'),
  'a missing component selects the private copy and says so')
end)

-- Synthetic incidents: `rows` of them, the last one (the selected one) with
-- `sources` 240-byte capture-time values.
local function Incidents(rows,sources)
 local support=Nexus.SupportIncidents;support.Clear()
 local small={};for i=1,12 do small['source'..i]=string.rep('d',47) end
 local large={};for i=1,sources or 0 do large['source'..i]=string.rep('D',240) end
 local many={};for i=1,24 do many[i]={spellId=2000000+i,quality=3,stacks=9} end
 for i=1,rows do
  support.Record('catalog-refusal',{reason=string.rep('r',96)..i,producer=string.rep('p',96),
   operation='budget fixture',counts={ordinary=80,locked=0,total=80},
   detail=(sources and i==rows) and string.rep('t',240) or nil,scope=(sources and i==rows) and string.rep('s',240) or nil,
   affected=(sources and i==rows) and many or nil,
   readiness=(sources and i==rows) and large or small,committed=false})
 end
end
local function Lines(text) local out={};for line in (text..'\n'):gmatch('(.-)\n') do out[#out+1]=line end;return out end
local function Row(body,id) return has(body,'\n  '..id..'. catalog-refusal/') end

scenario('moderate pressure: the Orb run and error evidence outrank the other rows, newest rows first',function(check)
 local H=R.Boot();Waiting(H)
 local M=Nexus.SupportReport
 Nexus.Errors.Record('synthetic','moderate pressure')
 Incidents(20)
 local body,meta=M.Summary()
 check(#body<=M.SUMMARY_MAX_BYTES and meta.bytes==#body and meta.cut==nil,'within the bound, and nothing was cut from the end: '..#body)
 for _,prefix in ipairs({'Auto: selected=yes','Session pause: paused=no','Select unresolved: local #1','Auto reason: waiting for',
  'Incident: catalog-refusal','Capture-time sources: ','Newest recorded Lua error: ','Orb action: ','Orb boundary diagnostics:',
  'Orb comparisons:','Orb runner:','Orb Start/Stop request:','Orb redraw timing:'}) do
  check(has(body,'\n'..prefix),'kept under moderate pressure: '..prefix)
 end
 local shown,first,last=0
 for _,line in ipairs(Lines(body)) do
  local id=tonumber(line:match('^  (%d+)%. catalog%-refusal/'))
  if id then shown=shown+1;check(last==nil or id==last+1,'the rows are consecutive, newest last: '..id);first=first or id;last=id end
 end
 check(shown>0 and shown<19 and last==19 and first==20-shown,'the newest other rows are the ones kept: '..tostring(first)..'..'..tostring(last))
 check(not Row(body,1),'and the oldest row is the one that gives way')
 local total,rows=body:match('%[(%d+) context line%(s%) omitted to keep this summary under 8000 bytes; (%d+) of them the oldest other incidents;')
 check(tonumber(rows)==19-shown and tonumber(total)>=tonumber(rows),'the note counts the omitted lines and names the oldest rows among them: '..tostring(total)..'/'..tostring(rows))
end)

scenario('extreme pressure: the selected incident and the core wait are whole; detail gives way in whole lines',function(check)
 local H,A=R.Boot();Waiting(H)
 local M=Nexus.SupportReport
 for i=1,30 do Nexus.Errors.Record('synthetic '..i,string.rep('e',300)) end
 Incidents(20,12)
 local reason=string.rep('long reason ',90)
 local effective=Nexus.AutomationEffectiveState
 Nexus.AutomationEffectiveState=function() local e=effective();e.reason=reason;return e end
 local body,meta=M.Summary()
 Nexus.AutomationEffectiveState=effective
 local incident=M.IncidentLines(Nexus.SupportIncidents.Latest())
 local size=0;for _,line in ipairs(incident) do size=size+#line+1 end
 check(size>3500,'fixture: the selected incident is large: '..size)
 check(#body<=M.SUMMARY_MAX_BYTES and meta.bytes==#body and meta.cut==nil and not has(body,'summary shortened'),
  'the bound holds without the end-of-text backstop: '..#body)
 local present={};for _,line in ipairs(Lines(body)) do present[line]=true end
 for _,line in ipairs(incident) do check(present[line],'the selected incident is whole: '..line:sub(1,40)) end
 local _,core=M.SelectRecoveryLines(1)
 check(#core==4,'the core wait is four lines: '..#core)
 for _,line in ipairs(core) do check(present[line],'the core wait is whole: '..line:sub(1,40)) end
 for _,line in ipairs(Lines(body)) do
  if line:find('^Auto reason: ') then check(#line==#'Auto reason: '+1024 and line:sub(-4)==' ...','a reason is at its own bound and marked, never cut by the budget') end
  if line:find('^Select ') then check(line:find('^Select: own submissions') or line:find(' age at last poll=') or line:find(' outcome='),'a Select line is whole: '..line:sub(1,40)) end
 end
 check(has(body,'context line(s) omitted'),'and what was left out is counted')
 -- The chosen priority: a later turn is fitted only while every line of the
 -- earlier ones was kept, so no other-incident row outlives an Orb run line.
 check(not has(body,'\nOrb redraw timing:'),'fixture: an Orb run line did not fit')
 check(not has(body,'. catalog-refusal/') and not has(body,'\nEcho choice:') and not has(body,'\nOrb service:'),
  'so no other-incident row and no passive read is kept in its place')
 local total,rows=body:match('%[(%d+) context line%(s%) omitted to keep this summary under 8000 bytes; (%d+) of them the oldest other incidents;')
 check(tonumber(rows)==19 and tonumber(total)>19,'and the note counts all nineteen rows among the omitted lines: '..tostring(total)..'/'..tostring(rows))
 local auto,incidentAt=body:find('\nAuto: selected=',1,true),body:find('\nIncident: ',1,true)
 check(auto and incidentAt and auto<incidentAt,'the core wait precedes the incident')
end)

scenario('Auto OFF with a session pause; the unread wait; the file keeps four resolved rows',function(check)
 local H,A=R.Boot()
 local M,pause=Nexus.SupportReport,Nexus.SessionPause
 pause.Pause()
 local body=M.Summary()
 local auto,paused,incident=body:find('\nAuto: selected=no effective=off ',1,true),body:find('\nSession pause: paused=yes transitions=1',1,true),body:find('\nNo incident was retained',1,true)
 check(auto and paused and incident and auto<paused and paused<incident,'Auto OFF and the pause are both stated, above the incident: '..body)
 check(has(body,'\nAuto reason: Auto is OFF: no rechecks and no automatic actions'),'with the reason Auto gives')
 pause.Resume()
 local facts=A.SelectRecoveryFacts
 local function row(ordinal,extra)
  local out={ordinal=ordinal,spellId=R.X,quality=2,baseline=0,count=0,phase='grant',wait='grant',competing=0,entries=0,rechecks=0,sentAt=10,sampledAt=12}
  for k,v in pairs(extra or {}) do out[k]=v end
  return out
 end
 A.SelectRecoveryFacts=function()
  local outcomes={}
  for i=1,6 do outcomes[i]=row(i,{count=1,resolvedAt=11,outcome='proven'}) end
  return {submitted=7,unresolved=row(7,{wait='unread',postsend='unread'}),outcomes=outcomes}
 end
 local summary=M.Summary();local text=table.concat(M.Prepare({}).chunks)
 A.SelectRecoveryFacts=facts
 check(has(summary,'Select unresolved: local #7 ') and has(summary,' wait=unread '),'the unread wait is named, not "unknown": '..summary)
 check(select(2,summary:gsub('\nSelect resolved: ',''))==1 and has(summary,'Select resolved: local #6 '),'the summary lists the newest resolved Select only')
 check(select(2,text:gsub('\nSelect resolved: ',''))==4 and has(text,'Select resolved: local #6 ') and has(text,'Select resolved: local #3 ')
  and not has(text,'Select resolved: local #2 '),'the prepared file keeps its four newest resolved rows')
 check(has(text,' wait=unread '),'and names the unread wait as well')
end)
finish()
