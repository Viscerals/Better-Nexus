-- Nexus Options in four sections by effect (the accepted "Four sections by
-- effect" design): Auto, Look & display, Sharing & notices, Help & support.
-- Every page starts with a read-only Now box whose lines are no controls;
-- every row is drawn as what it is (a check box for an on/off permission, a
-- round mark for one choice among several, a button for an action, plain
-- text for a fact); every choice the seven tabs offered is still offered,
-- through its owner's own callback; opening and reading write nothing. A
-- Russian session shows every label whole, each row under the one before.
-- Synthetic offline evidence; native NOT_RUN.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local function Boot(language)
 _G.NexusSettingsWindow,_G.NexusSettingsScroll=nil,nil
 return F.Boot(F.Database({mutate=function(db) db.settings.uiLanguage=language end}),function(h) F.OrbService(h) end)
end
local function Content() return NexusSettingsScroll.scrollChild end
-- The Now box: the page's one child that is not a line.
local function NowBox()
 for _,child in ipairs(Content().children) do
  if not rawget(child,'_nexusFullLabel') then return child end
 end
end
local function Shown(parent)
 local out={}
 for _,child in ipairs(parent.children) do
  if child:IsShown() and rawget(child,'_nexusFullLabel') then out[#out+1]=child end
 end
 return out
end
-- The shown line of a row of a category.
local function Line(category,index)
 for _,line in ipairs(Shown(Content())) do
  if rawget(line,'_nexusCategory')==category and rawget(line,'_nexusIndex')==index then return line end
 end
end
local function Texts(lines)
 local out={}
 for i,line in ipairs(lines) do out[i]=line._nexusFullLabel:GetText() end
 return out
end
local function Has(list,text)
 for _,item in ipairs(list) do if item==text then return true end end
 return false
end
local MARK={toggle=22,choice=16}

local H=Boot(nil)
local S,P,L=assert(Nexus.SettingsWindow),assert(Nexus.Panel),assert(Nexus.Localization)
local baseline,actions,sends=F.Serialize(NexusDB),#H.actions,#H.sent
UIParent:SetSize(1024,768)

-- 1. Four sections, in the design's order, under the design's names; each
-- of the seven categories belongs to exactly one, and its id still opens it.
check(table.concat(S.Sections(),',')=='auto,look,sharing,help','the four sections, in order: '..table.concat(S.Sections(),','))
check(table.concat(S.Categories(),',')=='automation,sync,appearance,language,display,notices,support',
 'the seven categories keep their identities')
S.Show()
local window=assert(NexusSettingsWindow)
local nav={}
for _,child in ipairs(window.children) do
 if child:GetObjectType()=='Button' and rawget(child,'_nexusFullLabel') then nav[#nav+1]=child end
end
check(table.concat(Texts(nav),'|')=='Auto|Look & display|Sharing & notices|Help & Support',
 'the section buttons are named as designed: '..table.concat(Texts(nav),'|'))
local PAGE={automation='auto',appearance='look',display='look',language='look',sync='sharing',notices='sharing',support='help'}
for _,category in ipairs(S.Categories()) do
 check(S.Select(category)==true and Line(category,#S.Rows(category))~=nil,category..' opens the page that shows its rows')
 for _,section in ipairs(S.Sections()) do
  S.Select(section)
  local on=false
  for _,line in ipairs(Shown(Content())) do if rawget(line,'_nexusCategory')==category then on=true end end
  check(on==(PAGE[category]==section),category..' is on the '..PAGE[category]..' page only ('..section..')')
 end
end
check(S.Select('not-a-section')==false,'an unknown section is refused')
nav[3]:Click()
check(Line('sync',2)~=nil and Line('notices',1)~=nil and Line('automation',2)==nil,
 'a section button opens its page: Sync and notices together')

-- 2. Every row is drawn as its kind says, all at once (no paging), with the
-- owner's own tick state; a fact is never a control and an action is never a
-- tick box.
local kinds={toggle=0,choice=0,action=0,status=0}
for _,category in ipairs(S.Categories()) do
 S.Select(category)
 for index,row in ipairs(S.Rows(category)) do
  local line=Line(category,index)
  check(MARK[row.kind] or row.kind=='action' or row.kind=='status',category..' row '..index..' has a kind: '..tostring(row.kind))
  if row.now then
   check(line==nil and row.kind=='status','a line of the Now box is not drawn again among the controls: '..row.text)
  else
   check(line and line._nexusFullLabel:GetText()==row.text,category..' row '..index..' is shown whole: '..row.text)
   kinds[row.kind]=kinds[row.kind]+1
   if MARK[row.kind] then
    check(line:GetObjectType()=='CheckButton' and line:GetWidth()==MARK[row.kind],row.text..' is drawn with the '..row.kind..' mark')
    check(line:GetChecked()==row.checked,row.text..' shows its owner\'s tick state')
    check((line:IsEnabled()==true)==(row.action~=nil),row.text..' is clickable only with an action')
   elseif row.kind=='action' then
    check(line:GetObjectType()=='Button' and line:GetChecked()==false,row.text..' is a button, never ticked')
    check((line:IsEnabled()==true)==(row.action~=nil),row.text..' is enabled only with an action')
   else
    check(line:GetObjectType()=='Frame' and line.scripts.OnClick==nil and row.action==nil,row.text..' is plain text, not a control')
   end
  end
 end
end
check(kinds.toggle>=4 and kinds.choice>=20 and kinds.action>=8 and kinds.status>=5,
 'the pages hold every kind: '..kinds.toggle..' toggles, '..kinds.choice..' choices, '..kinds.action..' actions, '..kinds.status..' facts')
for _,row in ipairs(S.Rows('automation')) do check(row.kind~='choice','a permission is on or off, never one of several: '..row.text) end
for _,category in ipairs({'appearance','language','notices','display','sync','support'}) do
 -- Integration 2026-12-15: Share & Sync holds one saved on/off choice, Community Builds on request;
 -- no other row of these categories is an on/off box.
 local boxes=0
 for _,row in ipairs(S.Rows(category)) do
  if category=='sync' and row.id=='community_on_request' then
   boxes=boxes+1
   check(row.kind=='toggle' and row.checked==false and row.text==L.Text('settings.label.community_on_request') and row.detail==L.Text('settings.note.community_on_request'),'Community Builds on request is an on/off box, off by default, with its own words')
  else check(row.kind~='toggle',category..' has no other on/off box: '..row.text) end
 end
 check(boxes==(category=='sync' and 1 or 0),category..' holds '..boxes..' on/off boxes')
end
-- One choice is marked in each list of choices.
local function Marked(category,heading)
 local n=0
 for _,row in ipairs(S.Rows(category)) do
  if row.kind=='choice' and row.checked and (heading==nil or row.heading==heading) then n=n+1 end
 end
 return n
end
check(Marked('appearance',nil)==3 and Marked('appearance',L.Text('theme.menu.style_title'))==1
 and Marked('appearance',L.Text('theme.menu.colour_title'))==1,'one opacity, one style and one colour are marked')
check(Marked('notices',L.Text('panel.menu.notices_title'))==1 and Marked('notices',L.Text('panel.menu.notices_announce'))==1,
 'notices are on or off, and one release choice is marked')
check(Marked('display',nil)==1 and Marked('language',nil)==1,'one panel size and one language are marked')
-- The DPS records row says what a click does and the state now, so it is an
-- action, not a tick box that would read as the opposite.
local dps=S.Rows('display')[1]
check(dps.id=='dps_records' and dps.kind=='action' and dps.text==L.Text('panel.menu.dps_records_show'),
 'Show DPS records (now hidden) is an action: '..dps.text)

-- 3. The Now box: the owners' own words for what is in effect, as plain
-- lines of a box of their own; nothing in it is a control.
local function NowTexts(section)
 local out={}
 for i,line in ipairs(S.Now(section)) do out[i]=line.text end
 return out
end
local policy=Nexus.SyncModePolicy
local EXPECT={
 auto={(L.Text('readout.menu.auto_selected_off'))},
 look={(L.Format('panel.menu.appearance',{summary=Nexus.Theme.Summary()})),P.PanelSizeMenuItem().text,(P.LanguageMenuLabel())},
 sharing={(L.Format('settings.label.current_sync',{mode=(L.Text('settings.value.sync_manual'))})),(L.Text('panel.menu.notices_row_on_test'))},
 help={},
}
for _,section in ipairs(S.Sections()) do
 S.Select(section)
 local want,box=EXPECT[section],NowBox()
 check(table.concat(NowTexts(section),'|')==table.concat(want,'|'),section..' Now says what is in effect: '..table.concat(NowTexts(section),'|'))
 check(box:IsShown()==(#want>0),section..': the Now box is shown only with something to say')
 if #want>0 then
  local lines=Shown(box)
  local texts=Texts(lines)
  check(texts[1]=='Now','the box is headed Now: '..tostring(texts[1]))
  for _,text in ipairs(want) do check(Has(texts,text),section..' Now shows: '..text) end
  for _,line in ipairs(lines) do
   check(line:GetObjectType()=='Frame' and line.scripts.OnClick==nil and line.parent==box,
    'a Now line is plain text inside the box: '..line._nexusFullLabel:GetText())
  end
  for _,line in ipairs(Shown(Content())) do
   check(not Has(want,line._nexusFullLabel:GetText()),'a Now line is not repeated as a row: '..line._nexusFullLabel:GetText())
  end
 end
end
S.Select('sharing')
check(Has(Texts(Shown(NowBox())),policy.DisplayText('manual')),'the Sync line carries its owner\'s sentence in the box')

-- 4. Every choice the owners offer is still offered here, with its callback.
local routes
local function Offered(category,items,seen)
 seen=seen or {}
 for _,item in ipairs(items) do
  if type(item)=='table' and type(item.text)=='string' and not item.isTitle then
   local text=item.text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
   local found
   if item.nexusRoute=='wishlistEditor' then
    -- The one row that reports a state and only opens the Wishlist Editor:
    -- its words are a plain line, and its callback is the button after it,
    -- named for what it opens (not a switch, not a button full of state).
    local rows=S.Rows(category)
    for index,row in ipairs(rows) do
     local open=rows[index+1]
     if row.text==text and row.kind=='status' and row.action==nil and open and open.kind=='action'
      and open.text==L.Text('help.button.topic_wishlists') and type(open.action)=='function'
      and open.detail==text and open.checked~=true then found=true end
    end
    check(found,category..' shows the owner\'s state as text and its click as the button Open Wishlist Editor: '..text)
    routes=(routes or 0)+1
   else
    for _,row in ipairs(S.Rows(category)) do
     if row.text==text and (row.action~=nil)==(type(item.func)=='function' and not item.disabled) then found=true end
    end
    check(found,category..' keeps the owner\'s row with its callback: '..text)
   end
   seen[#seen+1]=text
   if type(item.func)~='function' and type(item.menuList)=='table' then Offered(category,item.menuList,seen) end
  end
 end
 return #seen
end
local identity=function(fn) return fn end
check(Offered('automation',P.AutomationMenuItems(identity))>=10,'every Automation row is kept')
check(routes==1,'one Automation row is a state with a link: Lock Wishlist Echoes ('..tostring(routes)..')')
-- The link's button, clicked as the player clicks it. Native fa6029fa: the
-- editor opened under this window (drawn above it), its middle covered.
do
 local function OpenButton()
  S.Show();S.Select('auto')
  for _,line in ipairs(Shown(Content())) do
   if line:GetObjectType()=='Button' and line._nexusFullLabel:GetText()==L.Text('help.button.topic_wishlists') then return line end
  end
  error('the Open Wishlist Editor button is not shown on the Auto page')
 end
 local function Covers(over,under)
  local a,b=G.Rect(over,UIParent),G.Rect(under,UIParent)
  return over:IsShown() and under:IsShown() and a[1]<b[3] and b[1]<a[3] and a[2]<b[4] and b[2]<a[4]
 end
 -- The editor cannot open: this window stays, on the same page.
 local help,realOpen=Nexus.Help,Nexus.Help.OpenEditor
 help.OpenEditor=function() end
 local button=OpenButton()
 local saved,sent,actions=F.Serialize(NexusDB),#H.sent,#H.actions
 button:Click()
 check(NexusSettingsWindow:IsShown() and (not NexusEditorFrame or not NexusEditorFrame:IsShown()),
  'with no editor opened, Nexus Options stays open')
 check(Has(Texts(Shown(Content())),L.Text('help.button.topic_wishlists')),'and still shows the Auto page')
 help.OpenEditor=realOpen
 -- The editor opens: nothing of this window is left over it.
 button=OpenButton()
 button:Click()
 check(NexusEditorFrame~=nil and NexusEditorFrame:IsShown(),'Open Wishlist Editor opens the Wishlist editor')
 check(not Covers(NexusSettingsWindow,NexusEditorFrame),'and Nexus Options no longer stands over it: the editor is in reach')
 check(not NexusSettingsWindow:IsShown(),'Nexus Options closed, as by its own Close')
 check(F.Serialize(NexusDB)==saved and #H.sent==sent and #H.actions==actions,'opening the editor from here saved, sent and did nothing: saved='..tostring(F.Serialize(NexusDB)==saved)..' sent='..(#H.sent-sent)..' actions='..(#H.actions-actions))
 -- Reopened, the window is on the page it was left on, unchanged.
 NexusEditorFrame:Hide()
 S.Show()
 check(NexusSettingsWindow:IsShown() and Has(Texts(Shown(Content())),L.Text('help.button.topic_wishlists')),
  'reopened, Nexus Options is on the Auto page again')
end
check(Offered('appearance',Nexus.Theme.MenuItems())>=13,'every Appearance choice is kept')
check(Offered('language',P.LanguageMenuItems(identity))>=7,'every Language row is kept')
check(Offered('display',{P.HudModeMenuItem(),P.PanelSizeMenuItem()})>=9,'the HUD choice and the panel sizes are kept')
check(Offered('notices',{P.UpdateNoticesMenuItem()})==5,'every update notice choice is kept')
local support={}
for i,row in ipairs(S.Rows('support')) do support[i]=row.text end
check(table.concat(support,'|')=='Guided setup|Welcome information|Support report|Log viewer' and Marked('support',nil)==0,
 'the four support routes are kept: '..table.concat(support,'|'))
check(S.Rows('sync')[2].text==L.Text('settings.button.open_library_sync') and S.Rows('sync')[2].action~=nil,
 'the Build Library / Sync route is kept')
-- The Sync group and the two diagnostic views stand under their own short titles.
S.Select('sharing')
local titles=Texts(Shown(Content()))
check(Has(titles,'Sync') and Has(titles,'Notices') and not Has(titles,'Share & Sync'),'the Sharing page names its Sync and Notices groups')
S.Select('help')
local at={}
for _,line in ipairs(Shown(Content())) do at[line._nexusFullLabel:GetText()]=-select(5,line:GetPoint(1)) end
check(at['Support'] and at['Welcome information']<at['Support'] and at['Support']<at['Support report'] and at['Support report']<at['Log viewer'],
 'the Help page titles the Support report and the Log viewer Support, below the two setup routes')
check(F.Serialize(NexusDB)==baseline and #H.actions==actions and #H.sent==sends,
 'opening every page and reading every row writes, performs and sends nothing')

-- 5. A click on the drawn control runs its owner's setter; the control then
-- shows the owner's state, also when the click was refused.
local function Find(category,want)
 for index,row in ipairs(S.Rows(category)) do if want(row) then return index,row end end
end
S.Select('automation')
local freeze=Find('automation',function(row) return row.kind=='toggle' and row.text:find('Allow Freeze',1,true) end)
local box=Line('automation',freeze)
check(box:GetChecked()==true and Nexus.Store.Settings().autoFreeze~=false,'SETUP Freeze is allowed')
-- The client flips a clicked box before OnClick runs.
box:SetChecked(false);box:Click()
check(Nexus.Store.Settings().autoFreeze==false,'the Freeze box runs the Freeze setter')
local after=Line('automation',freeze)
check(after:GetChecked()==false and after._nexusFullLabel:GetText()==S.Rows('automation')[freeze].text,
 'the box then shows the saved value and its new words: '..after._nexusFullLabel:GetText())
check(not Nexus.RecomputeStats().autoEnabled and #H.actions==actions,'a permission never turns Auto ON or performs anything')
after:SetChecked(true);after._nexusFullText='stale words';after:Click()
check(Nexus.Store.Settings().autoFreeze==false and Line('automation',freeze):GetChecked()==false,
 'a stale click changes nothing, and the box is drawn again as saved')
SlashCmdList.NEXUS('freeze on')
S.Select('appearance')
local slate=Find('appearance',function(row) return row.text:find('Slate',1,true) and row.action end)
Line('appearance',slate):Click()
check(Nexus.Theme.Current().style=='slate' and Line('appearance',slate):GetChecked()==true
 and Marked('appearance',L.Text('theme.menu.style_title'))==1,'a style mark chooses that style, and only it is marked')
check(Has(NowTexts('look'),(L.Format('panel.menu.appearance',{summary=Nexus.Theme.Summary()}))) and Nexus.Theme.Summary():find('Slate',1,true),
 'the Now box follows the choice: '..Nexus.Theme.Summary())
Nexus.Theme.SetStyle(Nexus.Theme.DEFAULT_STYLE)
local larger=Find('display',function(row) return row.text==L.Text('panel.menu.size_larger') end)
local size=P.PanelScale()
S.Select('display');Line('display',larger):Click()
check(P.PanelScale()>size and Has(NowTexts('look'),P.PanelSizeMenuItem().text),'Larger steps the panel size, and Now says the new size')
P.ResetPanelScale()
local guide=0
local realGuide=Nexus.Help.OpenGuide
Nexus.Help.OpenGuide=function() guide=guide+1 end
S.Select('support');Line('support',1):Click()
Nexus.Help.OpenGuide=realGuide
check(guide==1,'the Guided setup button opens the coach route')
S.Hide()

-- 6. A Russian session: translated section names, every label whole in its
-- column, and each line under the one before it (the conservative text model
-- stands in for the client's measurement, which the harness does not have).
H=Boot('ruRU')
S,L=Nexus.SettingsWindow,Nexus.Localization
check(L.ActiveLanguage()=='ruRU','SETUP a Russian session')
local LM=Nexus.LayoutMetrics
LM.WrapHeight=function(label,width,minimum)
 local _,line=LM.ConservativeText(1)
 local height=math.max(minimum,LM.TextRows(label:GetText(),width,1)*line)
 label:SetWidth(width);label:SetHeight(height)
 return height,false
end
UIParent:SetSize(1024,768)
S.Show()
nav={}
for _,child in ipairs(NexusSettingsWindow.children) do
 if child:GetObjectType()=='Button' and rawget(child,'_nexusFullLabel') then nav[#nav+1]=child end
end
local names=Texts(nav)
check(names[1]==L.Text('help.tab.rolling') and names[2]==L.Text('settings.label.section_look')
 and names[3]==L.Text('settings.label.section_sharing') and names[4]==L.Text('settings.label.category_support'),
 'the section buttons are named from the catalog')
for index,name in ipairs(names) do
 check(name:find('[\208\209]') and name~=Texts(nav)[index%4+1],'section '..index..' is named in Russian: '..name)
 local label=nav[index]._nexusFullLabel
 check(LM.TextRows(name,label:GetWidth(),1)<=2 and label:GetHeight()>=30,'the name fits its two lines: '..name)
end
local wrapped=0
for _,section in ipairs(S.Sections()) do
 S.Select(section)
 local page=Content()
 local columns={}
 local function Place(line,width)
  local _,_,_,x,y=line:GetPoint(1)
  local label=line._nexusFullLabel
  local marked=line:GetObjectType()=='CheckButton'
  local mark=marked and line:GetWidth()+4 or 0
  -- A mark's label starts a little below the mark's top.
  local drop=marked and -select(5,label:GetPoint(1)) or 0
  check(x>=0 and x+mark+label:GetWidth()<=width,section..': a label stays inside the page: '..label:GetText())
  check(label:GetHeight()>=LM.TextRows(label:GetText(),label:GetWidth(),1)*17,section..': a label has the lines its text needs: '..label:GetText())
  if label:GetHeight()>17 then wrapped=wrapped+1 end
  columns[x]=columns[x] or {}
  check(not marked or drop>0,section..': the label of a mark is level with it: '..label:GetText())
  table.insert(columns[x],{top=-y,bottom=-y+math.max(drop+label:GetHeight(),marked and line:GetHeight() or 0),text=label:GetText()})
 end
 for _,line in ipairs(Shown(page)) do Place(line,page:GetWidth()) end
 local lowest=0
 for x,lines in pairs(columns) do
  table.sort(lines,function(a,b) return a.top<b.top end)
  for i=2,#lines do
   check(lines[i].top>=lines[i-1].bottom,section..': a line starts under the one before it: '..lines[i].text)
  end
  lowest=math.max(lowest,lines[#lines].bottom)
 end
 check(page:GetHeight()>=lowest,section..': the scrolled page holds every line ('..page:GetHeight()..' / '..lowest..')')
 local box=NowBox()
 if box:IsShown() then
  local inside={}
  for _,line in ipairs(Shown(box)) do
   local _,_,_,x,y=line:GetPoint(1)
   local label=line._nexusFullLabel
   check(x+label:GetWidth()<=box:GetWidth() and -y+label:GetHeight()<=box:GetHeight(),section..': a Now line stays inside its box: '..label:GetText())
   inside[#inside+1]={top=-y,bottom=-y+label:GetHeight(),text=label:GetText()}
  end
  table.sort(inside,function(a,b) return a.top<b.top end)
  for i=2,#inside do check(inside[i].top>=inside[i-1].bottom,section..': a Now line starts under the one before it: '..inside[i].text) end
  for _,lines in pairs(columns) do
   check(lines[1].top>=box:GetHeight(),section..': the controls start under the Now box')
  end
 end
end
check(wrapped>=10,'the Russian pages wrap their long labels instead of cutting them ('..wrapped..')')
S.Hide()
print('PASS settings_sections checks='..checks..' (synthetic; native NOT_RUN)')
