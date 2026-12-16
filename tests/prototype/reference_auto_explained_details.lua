-- The two rows that promise Auto's full details open them.
--
-- BASELINE 0ce0ff44 (review ordinal 15, REVISE): the Reference opens every
-- topic as its short article, and the two panel rows that open the Auto
-- topic, "Auto explained (full details)" (the Options menu, ui/Panel.lua
-- MoreMenuItems) and "What Auto may do (Reference)..." (the Auto permissions
-- list, Panel.AutomationMenuItems), called Help.Show('rolling').
-- They landed on the two-line Auto article, with each permission's current
-- value and the hold reason one more click away, also while Auto was ON.
--
-- EXPECT (fails at 0ce0ff44): each of the two rows opens the Auto topic with
-- its complete text shown at once: every permission row with its current
-- value for Auto OFF, ON and ON but held, with the "Now" line while Auto is
-- ON and the hold reason while it is held. The one Show details / Hide details button reads Hide
-- details and closes them.
-- GUARD: opening changes no saved value, sends nothing and performs nothing;
-- the short article with its overwrite warning stays above the details; every
-- other way to the Auto topic (the topic list, Help.Show('rolling'), the
-- window's own Auto entry after another topic) still opens the short article.
-- The reads here never click Show details (V.HelpShown only reads and raises
-- while the details are closed).
-- Real TOC boot over the harness; synthetic model. Native drawing NOT RUN.
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('reference_auto_explained_details')

local H=F.Boot(F.Database(),function(h) F.OrbService(h) end)
local P,Help,L=Nexus.Panel,Nexus.Help,Nexus.Localization
local function Model(auto,effective,paused)
 return {status='ready',level=40,auto=auto,paused=paused,effective=effective,cards={},recommendation='',
  progress={wishlistName='Auto plan',total=6,owned=2,missing={'Hollow Bell'},shed={},toLock={},unknownTomes={}}}
end
local function Effects()
 return table.concat({'actions='..#H.actions,'sent='..#H.sent,'granted='..tostring(H.grantedRequests or 0),
  'slots='..tostring(H.slotRequests or 0),'saved='..F.Serialize(NexusDB),
  'auto='..tostring(Nexus.RecomputeStats().autoEnabled==true)},' ')
end
local function Row(items,label)
 for _,item in ipairs(items) do
  if type(item.text)=='string' and V.Plain(item.text)==label and type(item.func)=='function' then return item end
 end
end
local ROUTES={
 {name='Options menu',label='Auto explained (full details)',
  row=function(label) return Row(P.MoreMenuItems(NexusPanel._menuBtn),label) end},
 {name='Auto permissions list',label='What Auto may do (Reference)...',
  row=function(label) return Row(P.AutomationMenuItems(function(fn) return fn end),label) end},
}
local STATES={
 {name='Auto OFF',model=function() return Model(false) end},
 {name='Auto ON',model=function() return Model(true,{state='ready'}) end,now='Now: ready'},
 {name='Auto ON, held',model=function() return Model(true,{state='paused',hold=true,reason='user acting'},'user acting') end,
  now='Now: paused',because=function() return 'Paused because: '..V.Plain(Nexus.Readout.AutoHoldText('user acting')) end},
}
local PERMISSIONS={'(autoPick): ','(autoBanish): ','(autoReroll): ','(autoFreeze): ','(autoDisable): ','(autoSave): ',
 '(autoLockEchoes): ','Activate a Saved Build: never','Orb runs: never by Auto'}

for _,route in ipairs(ROUTES) do
 for _,state in ipairs(STATES) do
  C.scenario(route.name..', '..state.name,function()
   local tag=route.name..', '..state.name
   Help.Show('start');Help.Hide()
   P.Render(state.model())
   local row=route.row(route.label)
   if not C.setup(row~=nil,tag..': the row "'..route.label..'" is offered') then return end
   local before=Effects()
   row.func(row)
   local w=NexusHelpWindow
   C.expect(w and w:IsShown() and V.HelpOpenPage(w)=='rolling' and w.detailsOpen==true,
    tag..': the row opens the Auto topic with its details shown',w and tostring(w.detailsOpen))
   local ok,body=pcall(V.HelpShown,w)
   if not C.expect(ok,tag..': the complete text is shown without a Show details click',body) then Help.Hide();return end
   local missing={}
   for _,want in ipairs(PERMISSIONS) do if not body:find(want,1,true) then missing[#missing+1]=want end end
   C.expect(#missing==0,tag..': every permission row is shown with its current value',table.concat(missing,' | '))
   if state.now then
    C.expect(body:find(state.now,1,true)~=nil and (not state.because or body:find(state.because(),1,true)~=nil),
     tag..': the current state'..(state.because and ' and the hold reason are' or ' is')..' shown',state.now)
   end
   C.guard(V.HelpShort(w):find((L.Text('help.body.topic_rolling_2')),1,true)~=nil,
    tag..': the short article with the overwrite warning stays above the details')
   C.guard(w.details:IsShown() and w.details:GetText()==(L.Text('help.button.details_hide')),
    tag..': the one details button reads Hide details',w.details:GetText())
   C.guard(Effects()==before,tag..': opening changed, sent and performed nothing',Effects())
   w.details:Click()
   C.guard(not w.detailsOpen and #assert(V.HelpParts(w))==w.document.shortCount
    and w.details:GetText()==(L.Text('help.button.details_show')),tag..': Hide details closes them')
   Help.Hide()
  end)
 end
end

C.scenario('every other way to the Auto topic opens its short article',function()
 P.Render(Model(true,{state='ready'}))
 local function Short(tag)
  local w=NexusHelpWindow
  C.guard(w:IsShown() and V.HelpOpenPage(w)=='rolling' and not w.detailsOpen
   and #assert(V.HelpParts(w))==w.document.shortCount and w.details:GetText()==(L.Text('help.button.details_show')),
   tag..': the Auto topic opens as its short article')
 end
 local rolling
 for i,p in ipairs(Help.Pages) do if p.id=='rolling' then rolling=i end end
 Help.Show('start');Help.Show('rolling');Short('Help.Show')
 Help.Show('start');NexusHelpWindow.tabs[rolling]:Click();Short('the topic list')
 -- After the row opened the details: another topic, then Auto again.
 local row=ROUTES[1].row(ROUTES[1].label)
 row.func(row)
 local w=NexusHelpWindow
 C.setup(w.detailsOpen==true,'the row opened the details')
 w.tabs[1]:Click()
 C.guard(V.HelpOpenPage(w)=='start' and not w.detailsOpen,'another topic opens as its short article after the row')
 w.tabs[rolling]:Click();Short('the topic list after the row')
 Help.Hide()
end)

C.finish('(both panel rows to the full details of Auto over the harness; native drawing NOT RUN)')
