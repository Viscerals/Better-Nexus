-- The Orb texts a player reads follow the Start/Stop runner that the Start
-- button drives (Nexus.OrbAuto), not the earlier runtime that no control can
-- start any more:
--  * the Orb window's status box, while no run was started this session, is
--    worded by the earlier runtime's start check wherever that check and the
--    Start button agree. Where they disagree it speaks for the button: beside
--    an enabled Start it says "Not started" and what Start does (never the
--    earlier check's loading wait, open-offer or client refusal), then the
--    one warning Start does not refuse on (a missing target this read cannot
--    offer); beside a Start refused by a session pause it gives that reason;
--  * a second Echo automation addon disables Start and says why before the
--    click (Start itself already refused it);
--  * the Orbs hub hover, the setup checklist and the mini panel describe a run
--    that is ON, and how it ended, in the state words they already hold in
--    every language; before any run they say "Not started";
--  * a holder of a record saved by the earlier runtime keeps its own words.
-- What the run sends and when is the oracle of the G scenarios (H.actions):
-- text is the only thing this change may alter.
-- EXPECT fails on the parent commit; GUARD holds on both; SETUP is the fixture.
-- Real TOC boot through tests/prototype/orbs_support.lua; entry points are
-- /nexus orbs, the window's own buttons, hovers and simulated game events.
-- Synthetic harness: how the box wraps or is cut in the client is not run.
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('orb_live_state_text')
local H,M,A,O

local function clean(s) s=tostring(s or ''):gsub('\n',' / ');return V.Plain(s) end
local function vis(r) local v=r.shown;local p=r.parent;while v and p do v=p.shown;p=p.parent end;return v end
local function texts(frame)
 local out,seen={},{}
 local function walk(f)
  if not f or seen[f] then return end;seen[f]=true
  for _,r in ipairs(f.regions or {}) do
   if r.kind=='FontString' and r.text and r.text~='' and vis(r) then out[#out+1]=clean(r.text) end
  end
  for _,c in ipairs(f.children or {}) do walk(c) end
 end
 walk(frame);return out
end
local function hover(region)
 local lines={}
 rawset(GameTooltip,'AddLine',function(_,t) lines[#lines+1]=clean(t) end)
 rawset(GameTooltip,'SetText',function(_,t) lines[#lines+1]=clean(t) end)
 rawset(GameTooltip,'AddDoubleLine',function(_,a,b) lines[#lines+1]=clean(a)..' :: '..clean(b) end)
 local fn=region and region.scripts and region.scripts.OnEnter
 if fn then pcall(fn,region) end
 local leave=region and region.scripts and region.scripts.OnLeave
 if leave then pcall(leave,region) end
 rawset(GameTooltip,'AddLine',nil);rawset(GameTooltip,'SetText',nil);rawset(GameTooltip,'AddDoubleLine',nil)
 return table.concat(lines,' || ')
end
local function on(b) local e=b:IsEnabled();return e==true or e==1 end

local function World(opts)
 opts=opts or {}
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil
 NexusPanel=nil;NexusOrbPanel=nil;NexusOrbMini=nil;NexusOrbRunLog=nil;NexusHelpWindow=nil;NexusSetupChecklist=nil
 _G.EchoOptimizer=nil
 if opts.lang then NexusDB={settings={uiLanguage=opts.lang}} end
 H=dofile('tests/prototype/orbs_support.lua')
 O=H.O;A=H.A;M=Nexus.OrbAuto
 local orb=ProjectEbonhold.OrbService
 O.redraws=0
 orb.CanRerollOffer=function() return O.charges>0 end
 orb.RerollOffer=function() O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'};return true end
 if not opts.noPlan then
  local ok,err=A.SetFirstLoadoutWishlistIdentity('Orb test',{{spellId=410002,quality=2,stacks=1}});assert(ok,err)
 end
end
local HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
local function Offer(cards) O.offer=true;H.Board(cards) end
local function Taken(id,q)
 local out=H.Clone(H.granted)
 if O.source then
  for _,es in pairs(out) do for i=#es,1,-1 do if es[i].spellId==O.source then table.remove(es,i);O.source=nil;break end end end
 end
 out[H.names[id]]=out[H.names[id]] or {};table.insert(out[H.names[id]],{spellId=id,quality=q})
 H.granted=out;H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;O.offer=false
 H.Notify();A.Poll()
end
local function Open() SlashCmdList.NEXUS('orbs');H.Advance(.3);Nexus.OrbPanel.Refresh();return NexusOrbPanel end
local function Box(f) return clean(f.status:GetText()),clean(f.startWhy:GetText()) end
local function Render() if Nexus.RequestRender then pcall(Nexus.RequestRender) end;H.Notify();A.Poll();H.Advance(1) end
local function Hub() return hover(NexusPanel._orbsHubBtn) end
local function Checklist()
 Nexus.QuickStart.ShowChecklist()
 local last=''
 for _,t in ipairs(texts(NexusSetupChecklist)) do if t:find('Orb',1,true) then last=t end end
 Nexus.QuickStart.HideChecklist()
 return last
end
local function Mini()
 Nexus.OrbPanel.ShowMini();H.Advance(.3)
 local out=table.concat(texts(NexusOrbMini),' || ')
 NexusOrbMini:Hide()
 return out
end
local function Actions()
 local out={}
 for _,a in ipairs(H.actions) do out[#out+1]=tostring(a[1])..(a[2] and (':'..tostring(a[2])) or '') end
 return table.concat(out,', ')
end
local function Count(kind) local n=0;for _,a in ipairs(H.actions) do if a[1]==kind then n=n+1 end end;return n end

local IDLE='Not started / Press Start to use safe surplus copies for the assigned Wishlist.'
C.scenario('W1 no run yet: the box says Not started and what Start does',function()
 World()
 local f=Open()
 local box,why=Box(f)
 print('OBSERVED','W1 box=['..box..'] start=['..why..'] Start='..tostring(on(f.start)))
 C.guard(box==IDLE,'W1: the status box reads Not started and what Start does',box)
 C.guard(why=='' and on(f.start) and not on(f.stop),'W1: Start is offered, Stop is not, and no Start reason shows',why)
 local all=table.concat(texts(f),' || ')
 C.guard(not all:find('maximum',1,true),'W1: no text of the window names a maximum',all)
end)

C.scenario('W2 /nexus pause: the box and the Start line give the same reason',function()
 World();SlashCmdList.NEXUS('pause')
 local f=Open()
 local box,why=Box(f)
 print('OBSERVED','W2 box=['..box..'] start=['..why..']')
 -- One reason, said once, beside Start; the box keeps "Not started" and does
 -- not say what Start would do.
 C.expect(box=='Not started',
  'W2: the box does not say what Start would do, nor repeat the Start line',box)
 C.guard(why=='Start: Nexus is paused for this session. Resume Nexus first.' and not on(f.start),'W2: Start is disabled with that reason',why)
 SlashCmdList.NEXUS('resume')
end)

C.scenario('W3 an open Orb offer with a needed Echo: Start works and the box does not deny it',function()
 World();Offer(HIT)
 local f=Open()
 local box=Box(f)
 local can=M.CanStart()
 f.start:Click();H.Advance(.5)
 print('OBSERVED','W3 box=['..box..'] canStart='..tostring(can)..' actions=['..Actions()..']')
 C.expect(box==IDLE,'W3: the box does not say Orb mode cannot start while Start is enabled',box)
 C.guard(can==true and Count('take')==1 and Count('orb-spend')==0,'W3: Start takes the needed Echo and spends nothing, as before',Actions())
end)

C.scenario('W4 updated-client marker: Start works and the box does not say Orb mode cannot act',function()
 World();ProjectEbonhold.PerkService.WantsMoreOfEcho=function() return false end
 local f=Open()
 local box=Box(f)
 local can=M.CanStart()
 f.start:Click();H.Advance(.5)
 print('OBSERVED','W4 box=['..box..'] canStart='..tostring(can)..' actions=['..Actions()..']')
 C.expect(box==IDLE,'W4: no client refusal beside an enabled Start',box)
 C.guard(can==true and Count('orb-spend')==1,'W4: Start spends one Orb, as before',Actions())
end)

C.scenario('W5 a second Echo automation addon: Start is disabled and says why before the click',function()
 World();_G.EchoOptimizer={}
 C.setup(A.RivalDetected()==true,'W5: fixture: the adapter sees the other addon')
 local f=Open()
 local box,why=Box(f)
 local n=#H.actions
 local started,refusal=M.Start()
 print('OBSERVED','W5 box=['..box..'] start=['..why..'] Start='..tostring(on(f.start))..' direct='..tostring(started)..'/'..tostring(refusal))
 C.expect(not on(f.start),'W5: Start is disabled')
 C.expect(why:find('Disable the other Echo automation addon',1,true)~=nil,'W5: the Start line names the other addon',why)
 C.guard(box:find('Disable the other Echo automation addon',1,true)~=nil,'W5: the box names the other addon',box)
 C.guard(not started and #H.actions==n and not M.Active(),'W5: a direct Start is refused and sends nothing, as before',tostring(refusal))
 _G.EchoOptimizer=nil
end)

C.scenario('W6 a missing target the read cannot offer: the warning stays and Start is unchanged',function()
 World();ProjectEbonhold.PerkDatabase[410002]=nil
 local f=Open()
 local box=Box(f)
 print('OBSERVED','W6 box=['..box..'] Start='..tostring(on(f.start)))
 C.guard(box:find('A missing target is currently unavailable',1,true)~=nil,'W6: the box still warns that a missing target is unavailable',box)
 C.guard(on(f.start),'W6: Start stays as the runner decides it (enabled), unchanged')
 -- The same warning also behind another refusal of the earlier check.
 World();ProjectEbonhold.PerkDatabase[410002]=nil
 ProjectEbonhold.PerkService.WantsMoreOfEcho=function() return false end
 f=Open();box=Box(f)
 print('OBSERVED','W6 updated client box=['..box..']')
 C.expect(box:find('A missing target is currently unavailable',1,true)~=nil,
  'W6: on the updated client the warning is no longer hidden behind the client sentence',box)
end)

C.scenario('W7 no Orbs, and no Wishlist: Not started with Start\'s refusal',function()
 World();O.charges=0
 local f=Open()
 local box,why=Box(f)
 C.guard(box=='Not started' and why=='Start: No confirmed Orbs are available.' and not on(f.start),
  'W7: zero Orbs is said once, on the Start line',box..' | '..why)
 World({noPlan=true});f=Open();box,why=Box(f)
 print('OBSERVED','W7 no plan box=['..box..'] start=['..why..']')
 C.guard(box=='Not started' and why:find('^Start: .')~=nil and not on(f.start),'W7: no Wishlist refuses Start with its reason beside it',box..' | '..why)
 C.expect((f.targets:GetText() or '')=='','W7: and the line under the Wishlist row does not repeat it',f.targets:GetText())
end)

C.scenario('W8 the world just loaded: the box does not announce a wait Start does not make',function()
 World()
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(.2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(.5)
 local f=Open()
 local box=Box(f)
 local n=#H.actions;f.start:Click();H.Advance(.2)
 print('OBSERVED','W8 box=['..box..'] new actions='..(#H.actions-n))
 C.expect(box==IDLE,'W8: no "world just loaded" sentence beside an enabled Start',box)
 C.guard(#H.actions-n==1 and Count('orb-spend')==1,'W8: the first Start of the session spends at once, as before',Actions())
end)

C.scenario('P1 before any run the passive surfaces say Not started',function()
 World();Nexus.Panel.Show();Render()
 SlashCmdList.NEXUS('orbs');H.Advance(.3);NexusOrbPanel:Hide();Render()
 local hub,mini=Hub(),Mini()
 print('OBSERVED','P1 hub=['..hub..'] mini=['..mini..'] line='..tostring((Nexus.OrbPanel.PanelRunLine())))
 C.expect(hub:find('Orb run: Not started',1,true)~=nil and not hub:find('none approved',1,true),'P1: the hub hover says Orb run: Not started',hub)
 C.expect(mini:find('Not started',1,true)~=nil and not mini:find('No approved Orb run',1,true),'P1: the mini panel says Not started',mini)
 C.guard((Nexus.OrbPanel.PanelRunLine())==nil,'P1: the panel has no run line before a run')
end)

C.scenario('P2 a run that is ON and then ended is described by every passive surface',function()
 World();Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5);f:Hide();Render()
 C.setup(M.Active() and M.Status().inflight=='spend','P2: fixture: the run is ON with a spend in flight',M.Status().state)
 local hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','P2 ON hub=['..hub..'] list=['..list..'] mini=['..mini..']')
 C.expect(hub:find('Orb run: Waiting for the Orb offer',1,true)~=nil,'P2: ON: the hub hover says the run waits for its Orb offer',hub)
 C.expect(not hub:find('none approved',1,true),'P2: ON: and not that no run is approved',hub)
 C.expect(list:find('run running',1,true)~=nil,'P2: ON: the checklist says the run is running',list)
 C.guard(mini:find('Waiting for the Orb offer',1,true)~=nil,'P2: ON: the mini panel names the wait, as before',mini)
 O.charges=O.charges-1;Offer(HIT);H.Advance(.5);Render()
 C.setup(M.Active() and M.Status().inflight~=nil,'P2: fixture: the choice is in flight',tostring(M.Status().inflight))
 local hubChoice=Hub()
 print('OBSERVED','P2 choice hub=['..hubChoice..']')
 C.expect(hubChoice:find('Waiting for result confirmation',1,true)~=nil,'P2: choice: the hub hover says the run waits for its result',hubChoice)
 Taken(410002,2);H.Advance(1);Render()
 C.setup(not M.Active() and M.Status().state=='DONE','P2: fixture: the run ended with its target met',M.Status().state..' '..tostring(M.Status().reason))
 hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','P2 ended hub=['..hub..'] list=['..list..'] mini=['..mini..'] line='..tostring((Nexus.OrbPanel.PanelRunLine())))
 C.expect(hub:find('Orb run: Targets complete',1,true)~=nil,'P2: ended: the hub hover says Targets complete',hub)
 C.expect(list:find('its selected targets were met',1,true)~=nil,'P2: ended: the checklist says the run ended with its targets met',list)
 C.expect(mini:find('Targets complete',1,true)~=nil and not mini:find('No approved Orb run',1,true),
  'P2: ended: the mini panel says Targets complete, not that no run exists',mini)
 C.expect(mini:find('All selected targets are complete',1,true)~=nil,'P2: ended: with the run\'s own last reason',mini)
 C.guard((Nexus.OrbPanel.PanelRunLine())==nil,'P2: ended: the panel run line is gone, as before')
 C.guard(Count('orb-spend')==1 and Count('take')==1 and #H.actions==2,'P2: the run sent one spend and one take',Actions())
end)

C.scenario('P3 Stop is said as Stopped',function()
 World();Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5);f.stop:Click();H.Advance(.3);f:Hide();Render()
 local hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','P3 hub=['..hub..'] list=['..list..'] mini=['..mini..']')
 C.expect(hub:find('Orb run: Stopped',1,true)~=nil,'P3: the hub hover says Stopped',hub)
 C.expect(list:find('run stopped',1,true)~=nil,'P3: the checklist says the run stopped',list)
 C.expect(mini:find('Stopped',1,true)~=nil,'P3: the mini panel says Stopped',mini)
end)

C.scenario('P4 a French session uses its own existing words',function()
 World({lang='frFR'});Nexus.Panel.Show();Render()
 local L=Nexus.Localization
 local f=Open()
 local idle=clean(f.status:GetText())
 f.start:Click();H.Advance(.5);f:Hide();Render()
 local hub=Hub()
 local want=clean(L.Format('panel.status.orb_run',{state=L.Text('orb.status.history_state_wait_offer')}))
 print('OBSERVED','P4 idle=['..idle..'] hub=['..hub..'] want=['..want..']')
 C.guard(idle==clean(L.Text('orb.status.phase_idle'))..' / '..clean(L.Text('orb.status.run_idle')) and not idle:find('Not started',1,true),
  'P4: the idle box is the French "Not started" and Start sentence',idle)
 C.expect(hub:find(want,1,true)~=nil and want~='Orb run: Waiting for the Orb offer','P4: the hub hover is the French state sentence',hub)
end)

C.scenario('R1 a record of the earlier runtime keeps its own words',function()
 local S=dofile('tests/prototype/orb_loadout_hold_support.lua')
 local Hh,Mo,Ah,Oh=S.Fresh()
 H,A,O=Hh,Ah,Oh
 local orb=ProjectEbonhold.OrbService
 O.redraws=0
 orb.CanRerollOffer=function() return O.charges>0 end
 orb.RerollOffer=function() O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'};return true end
 H.OrbPlan()
 assert(Mo.Start(3));assert(Mo.Stop());H.Offer()
 O.offer=false;H.perks.currentChoice=nil
 Mo=S.Reload(H);S.Pass(H,Mo,A)
 M=Nexus.OrbAuto
 Nexus.Panel.Show();Render()
 SlashCmdList.NEXUS('orbs');H.Advance(.6);Nexus.OrbPanel.Refresh()
 local box=clean(NexusOrbPanel.status:GetText())
 local hub=Hub()
 print('OBSERVED','R1 box=['..box:sub(1,200)..'] hub=['..hub..']')
 C.guard(M.Status().state=='OFF','R1: fixture: no Start/Stop run was started')
 C.guard(box:sub(1,11)~='Not started','R1: the window keeps the earlier record\'s status, not the idle text',box:sub(1,120))
 C.guard(not hub:find('Not started',1,true) and not hub:find('none approved',1,true),'R1: the hub hover keeps the earlier record\'s state',hub)
end)

-- Ended is not one state. A run that Stop ended while a request was in flight
-- still carries that request until its answer is seen: the surfaces say the
-- run stopped AND that a result is outstanding, never "running" and never
-- "Pending: none". Each normal end keeps its own words. Showing any of it
-- sends nothing and changes neither the carried request nor saved data.
local MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}
local function Dump(v,seen)
 if type(v)~='table' then return tostring(v) end
 seen=seen or {};if seen[v] then return '<cycle>' end;seen[v]=true
 local keys={};for k in pairs(v) do keys[#keys+1]=tostring(k) end;table.sort(keys)
 local out={}
 for _,k in ipairs(keys) do
  local val=v[k];if val==nil then val=v[tonumber(k)] end
  out[#out+1]=k..'='..Dump(val,seen)
 end
 seen[v]=nil
 return '{'..table.concat(out,',')..'}'
end
local function Request() local r=M.RequestView();return tostring(r.kind)..'/'..tostring(r.on)..'/'..tostring(r.rejoined)..'/'..tostring(r.state) end
local function MiniStopShown()
 Nexus.OrbPanel.ShowMini();H.Advance(.3)
 local shown=NexusOrbMini.stop:IsVisible() and true or false
 NexusOrbMini:Hide()
 return shown
end

C.scenario('E1 Stop with a request in flight: stopped and still unresolved, then settled',function()
 World();Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5)
 C.setup(M.Active() and M.Status().inflight=='spend','E1: fixture: a spend is in flight')
 f.stop:Click();H.Advance(.3);f:Hide();Render()
 C.setup(not M.Active() and M.RequestView().kind=='spend','E1: fixture: the run is stopped and still carries the spend',Request())
 local view=M.SurfaceView()
 C.expect(view.running==false and view.pending==true and view.state=='STOPPED','E1: the state view is stopped, not running, with a result pending',
  tostring(view.state)..'/'..tostring(view.running)..'/'..tostring(view.pending))
 local actions,request,saved=#H.actions,Request(),Dump(NexusDB)
 local hub,list,mini=Hub(),Checklist(),Mini()
 local stopShown=MiniStopShown()
 print('OBSERVED','E1 carried hub=['..hub..'] list=['..list..'] mini=['..mini..'] stop='..tostring(stopShown))
 C.expect(hub:find('Orb run: Stopped; an action may still settle',1,true)~=nil,'E1: the hub hover says stopped and that an action may still settle',hub)
 C.expect(list:find('run stopped; a result is pending',1,true)~=nil,'E1: the checklist says stopped with a result pending',list)
 C.expect(mini:find('Stopped',1,true)~=nil and mini:find('Last Orb result is not settled',1,true)~=nil and not mini:find('Pending: none',1,true),
  'E1: the mini panel says Stopped and that the last result is not settled',mini)
 C.expect(not mini:find('Running',1,true) and not hub:find('Waiting for the Orb offer',1,true),'E1: nothing calls the stopped run running',mini)
 C.expect(not stopShown,'E1: the mini panel offers no Stop for an ended run')
 C.guard(#H.actions==actions and Request()==request and Dump(NexusDB)==saved,
  'E1: showing the surfaces sent nothing and changed neither the carried request nor saved data',Request())
 -- The answer arrives; the run's own pass clears the carried request.
 O.charges=O.charges-1;Offer(MISS);H.Advance(.5);Render()
 C.setup(M.RequestView().kind=='none','E1: fixture: the carried request was answered',Request())
 hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','E1 settled hub=['..hub..'] mini=['..mini..']')
 C.expect(hub:find('Orb run: Stopped',1,true)~=nil and not hub:find('may still settle',1,true),'E1: once answered the hub hover says Stopped alone',hub)
 C.expect(mini:find('Pending: none',1,true)~=nil,'E1: and the mini panel says Pending: none',mini)
 C.guard(Count('orb-spend')==1 and Count('orb-redraw')==0 and Count('take')==0,'E1: the stopped run sent nothing after Stop',Actions())
end)

C.scenario('E4 the mini panel: a silent line takes no row, and the outcome of Stop stays',function()
 World();Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5);f:Hide()
 Nexus.OrbPanel.ShowMini();H.Advance(.3)
 local mini=NexusOrbMini
 C.setup(mini.stop:IsVisible() and on(mini.stop),'E4: fixture: the mini panel offers Stop while the run is ON')
 C.expect(not mini.missing:IsVisible() and not mini.missingHit:IsVisible(),'E4: the missing line, which says nothing for a Start/Stop run, is not drawn and has no hover')
 C.guard(mini.state:IsVisible() and mini.reason:IsVisible() and mini.pending:IsVisible(),'E4: the lines that say something are drawn')
 mini.stop:Click();H.Advance(.3)
 local notice=clean(mini.notice:GetText())
 C.setup(not M.Active() and M.RequestView().kind=='spend' and notice~='','E4: fixture: Stop from the mini panel left its outcome line and a carried request',notice)
 O.charges=O.charges-1;Offer(MISS);H.Advance(.6)
 C.setup(M.RequestView().kind=='none','E4: fixture: the carried request was answered')
 print('OBSERVED','E4 notice before=['..notice..'] after=['..clean(mini.notice:GetText())..']')
 C.guard(clean(mini.notice:GetText())==notice,'E4: the Stop outcome line stays when the carried request is answered',clean(mini.notice:GetText()))
 C.expect(not mini.stop:IsVisible(),'E4: and no Stop is offered for the ended run')
 mini:Hide()
end)

C.scenario('E2 a run that ends with no Orbs left says so',function()
 World();O.charges=1;Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5)
 O.charges=0;Offer(MISS);H.Advance(.5);f:Hide();Render()
 C.setup(not M.Active() and M.Status().state=='DONE','E2: fixture: the run ended',tostring(M.Status().reason))
 local hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','E2 hub=['..hub..'] list=['..list..'] mini=['..mini..']')
 C.expect(hub:find('Orb run: No Orbs remain',1,true)~=nil,'E2: the hub hover says No Orbs remain',hub)
 C.expect(list:find('no Orbs were left',1,true)~=nil,'E2: the checklist says no Orbs were left',list)
 C.expect(mini:find('No Orbs remain',1,true)~=nil and not mini:find('Targets complete',1,true),'E2: the mini panel says No Orbs remain',mini)
end)

C.scenario('E3 a run that ends with no safe surplus copy says so',function()
 World()
 local ok,err=A.SetFirstLoadoutWishlistIdentity('Orb test',{{spellId=410002,quality=2,stacks=3}});assert(ok,err)
 Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5)
 for _=1,4 do
  if not M.Active() then break end
  if M.Status().inflight=='spend' then O.charges=O.charges-1;Offer(HIT);H.Advance(.5) end
  if M.Active() and M.Status().inflight~=nil then Taken(410002,2);H.Advance(1) end
 end
 f:Hide();Render()
 C.setup(not M.Active() and tostring(M.Status().reason):find('No safe surplus',1,true)~=nil,'E3: fixture: the run ended for lack of a safe source',
  tostring(M.Status().state)..' '..tostring(M.Status().reason))
 local hub,list,mini=Hub(),Checklist(),Mini()
 print('OBSERVED','E3 hub=['..hub..'] list=['..list..'] mini=['..mini..']')
 C.expect(hub:find('Orb run: No safe surplus copies remain',1,true)~=nil,'E3: the hub hover says no safe surplus copies remain',hub)
 C.expect(list:find('no safe source copies were left',1,true)~=nil,'E3: the checklist says no safe source copies were left',list)
 C.expect(mini:find('No safe surplus copies remain',1,true)~=nil,'E3: the mini panel says no safe surplus copies remain',mini)
end)

-- The reply to /nexus resume says what a run that is still ON does: it
-- continues. It said "Orb runs stay paused." while the held run acted again
-- right after the reply.
local function Resume(lang)
 World({lang=lang});Nexus.Panel.Show();Render()
 local f=Open()
 f.start:Click();H.Advance(.5)
 SlashCmdList.NEXUS('pause');H.Advance(.5)
 O.charges=O.charges-1;Offer(HIT);H.Advance(1)
 local held=Count('take')
 local from=#H.chat
 SlashCmdList.NEXUS('resume')
 local reply={}
 for i=from+1,#H.chat do reply[#reply+1]=clean(H.chat[i]) end
 H.Advance(1)
 return held,Count('take'),table.concat(reply,' / '),M.Active()
end
C.scenario('T1 Resume: the reply says a run that is still ON continues, and it does',function()
 local held,after,reply=Resume(nil)
 print('OBSERVED','T1 takes while paused='..held..' after resume='..after..' reply=['..reply..']')
 C.guard(held==0 and after==1,'T1: the paused run held its pick and took it after Resume',held..'/'..after)
 C.expect(reply:find('An Orb run that is still ON continues, and Stop ends it.',1,true)~=nil,'T1: the reply says the run continues and Stop ends it',reply)
 C.expect(not reply:find('stay paused',1,true),'T1: the reply no longer says Orb runs stay paused',reply)
 local _,afterFr,replyFr=Resume('frFR')
 local L=Nexus.Localization
 local want=clean(L.Text('command.chat.resume_done'))
 print('OBSERVED','T1 frFR reply=['..replyFr..']')
 C.guard(afterFr==1,'T1: the same in a French session',afterFr)
 C.expect(replyFr:find(want,1,true)~=nil and want:find("continue, et Arr",1,true)~=nil and not want:find('restent en pause',1,true),
  'T1: the French reply is its own sentence that the run continues',replyFr)
end)

C.finish('(Orb texts follow the Start/Stop runner; synthetic harness, native drawing not run)')
