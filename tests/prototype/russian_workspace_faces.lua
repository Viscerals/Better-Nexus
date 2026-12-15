-- Nexus: tests/prototype/russian_workspace_faces.lua
-- Tester screenshots on a private Russian test build (exact build not
-- stated): question marks in the Explore (Build Library) and Records
-- (Leaderboard) windows themselves, and on every tab of the Help window.
--
-- TRACE at 9627fee. Two tab implementations, both of client template buttons:
--  * the workspace tabs Plan / Explore / Records (FullUIWorkspaces.BindTabs
--    labels them; FullUIWorkspaces.ApplyHeader then sets each tab's, Help's
--    and Reference's label and the window title back to the client's
--    GameFontNormal / GameFontNormalLarge, after any window-wide font pass);
--  * the Help window's page tabs (ui/Help.lua: UIPanelButtonTemplate; the
--    open page's tab is the disabled one).
-- The Records window and the Help window are built wholly from GameFont*
-- templates. The Build Library passes its labels to the Nexus-owned fonts
-- (LayoutMetrics.ApplyFontTree), which sets a template button's label but
-- leaves the button the client's state font objects, shown again on hover,
-- disable and enable; its sync dialog, detail panel and detail status have no
-- such pass.
--
-- SETUP: real TOC boots (format5_support) over the synthetic client font
-- model of russian_session_face.lua.
-- EXPECT (fails at 9627fee): in a Russian session, in each of the three
-- windows, every label is in the bundled face at the size it has in an
-- English session, and every template button (each workspace tab, the open
-- one and the others; each Help page tab, the disabled open one and the
-- enabled others; Help; Reference; the other buttons) holds for its normal,
-- highlight and disabled state a bundled-face copy of the client object it
-- had. That stays so after another workspace header pass and after a Help
-- page change. Rows of the Records list take the face where they are made.
-- GUARD: an English and a French session read and change nothing in those
-- windows beyond what they did (the client's objects on every button, no
-- copy made); the open tab keeps its gold label and the open Help page its
-- disabled tab in every language; no client font object is set.
-- WORDING: no Russian text says "список желаний" in any case or number; the
-- short "Новый вишлист", "Назначить вишлист" and "Сменить вишлист" stand;
-- the five other packs are pinned unchanged by tools/tests/test_l10n_catalog.py.
-- Synthetic; no game client: glyphs, fit and the client's own button state
-- changes are native evidence this does not give.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
local NATIVE_SIZES={GameFontNormal=12,GameFontHighlight=12,GameFontDisable=12,
 GameFontNormalSmall=10,GameFontHighlightSmall=10,GameFontDisableSmall=10,
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16,NumberFontNormalSmall=10}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model

local function Install()
 model={nativeSets=0,native={}}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name:find('^NumberFont') or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont'
   or name=='NexusCommunityBuildsFrame' or name=='NexusLeaderboardFrame' or name=='NexusHelpWindow'
   or name=='NexusEditorFrame') then stale[#stale+1]=name end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 STANDARD_TEXT_FONT=CLIENT_FACE
 local m=G.RegionMethods()
 local function Resolve(region)
  local o,guard=region,0
  while type(o)=='table' and guard<8 do
   if rawget(o,'_fontSize') then return rawget(o,'_fontPath'),rawget(o,'_fontSize'),rawget(o,'_fontFlags') or '' end
   o=rawget(o,'_fontObject');guard=guard+1
  end
  return nil
 end
 m.SetFont=function(self,path,size,flags)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  self._fontPath,self._fontSize,self._fontFlags=path,tonumber(size),flags or ''
  if self.kind~='Font' then self._fontObject=nil end
  return true
 end
 m.SetFontObject=function(self,font)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  if type(font)=='string' then font=_G[font] end
  self._fontObject=font
  if self.kind~='Font' then self._fontPath,self._fontSize,self._fontFlags=nil,nil,nil end
 end
 m.GetFontObject=function(self) return rawget(self,'_fontObject') end
 m.GetFont=function(self)
  local path,size,flags=Resolve(self)
  if path then return path,size,flags end
  return CLIENT_FACE,12,''
 end
 local create=m.CreateFontString
 m.CreateFontString=function(self,name,layer,template)
  local region=create(self,name)
  if template then m.SetFontObject(region,template) end
  return region
 end
 for _,state in ipairs(STATES) do
  m['Set'..state..'FontObject']=function(self,font)
   if type(font)=='string' then font=_G[font] end
   local held=rawget(self,'_stateFonts')
   if not held then held={};rawset(self,'_stateFonts',held) end
   held[state]=font
  end
  m['Get'..state..'FontObject']=function(self)
   local held=rawget(self,'_stateFonts')
   return held and held[state] or nil
  end
 end
 -- A template button's label is its own font string, as on the client (the
 -- workspace header reads it through GetFontString).
 m.GetFontString=function(self)
  if not rawget(self,'_stateFonts') then return nil end
  local label=rawget(self,'_label')
  if not label then
   label=create(self)
   m.SetFontObject(label,self._stateFonts.Normal)
   rawset(self,'_label',label)
  end
  return label
 end
 local createFrame=CreateFrame
 CreateFrame=function(kind,name,parent,template)
  local frame=createFrame(kind,name,parent)
  if template=='UIPanelButtonTemplate' then
   frame._stateFonts={}
   for state,font in pairs(TEMPLATE_BUTTON) do frame._stateFonts[state]=_G[font] end
  end
  return frame
 end
 CreateFont=function(name) return createFrame('Font',name) end
 for name,size in pairs(NATIVE_SIZES) do
  local font=createFrame('Font',name)
  font._fontPath,font._fontSize,font._fontFlags=CLIENT_FACE,size,''
  font._native=true
  model.native[name]=font
 end
end

local function Face(widget) return (widget:GetFont()) end
local function Size(widget) local _,size=widget:GetFont();return size end
local function Collect(root)
 local strings,buttons,seen={},{},{}
 local function Walk(widget)
  if seen[widget] then return end
  seen[widget]=true
  if widget.kind=='FontString' then strings[#strings+1]=widget end
  if rawget(widget,'_stateFonts') then buttons[#buttons+1]=widget end
  for _,region in ipairs(widget.regions or {}) do Walk(region) end
  for _,child in ipairs(widget.children or {}) do Walk(child) end
 end
 Walk(root)
 return strings,buttons
end
-- 'client': the three client objects the template gave; 'bundled': three
-- bundled-face copies of client objects at their sizes; else a description.
local function ButtonFonts(button)
 local client,bundled=true,true
 for _,state in ipairs(STATES) do
  local font=button['Get'..state..'FontObject'](button)
  if not font then return 'no '..state..' font' end
  if not rawget(font,'_native') then client=false end
  local parent=font:GetFontObject()
  if not (parent and rawget(parent,'_native') and font:GetName()=='NexusFace'..tostring(parent:GetName())
   and Face(font)==BUNDLED and Size(font)==Size(parent)) then bundled=false end
 end
 return client and 'client' or bundled and 'bundled' or 'other'
end

local PANEL_MODEL={
 progress={wishlistName='Synthetic Wishlist',total=79,owned=12,activeSlot=3,activeSlotName='Synthetic Build',
  missing={'Echo 1','Echo 2','Echo 3'},shed={},toLock={},unknownTomes={}},
 auto=false,level=40,character='Synthetic',assignment={state='ready',name='Synthetic Wishlist'},
}

-- One window as it is shown: sizes of its labels, fonts of its buttons.
local function Read(frame)
 local strings,buttons=Collect(frame)
 local seen={strings={},buttons={},frame=frame}
 for index,fontString in ipairs(strings) do
  seen.strings[index]={face=Face(fontString),size=Size(fontString),text=fontString:GetText()}
 end
 for index,button in ipairs(buttons) do
  seen.buttons[index]={fonts=ButtonFonts(button),text=button:GetText(),enabled=button:IsEnabled(),widget=button}
 end
 return seen
end

local function Windows(tag,russian)
 local L,W=Nexus.Localization,Nexus.FullUIWorkspaces
 check(Nexus.Panel.Render(PANEL_MODEL),tag..': the main panel renders')
 local out={}
 local function Tabs(id,frame,active)
  -- Both of Explore's views stand under the Explore tab; the view switch
  -- (Builds, Records) names the open one.
  local tabs,views=frame._workspaceTabs,frame._workspaceViews
  if not check(type(tabs)=='table' and tabs.plan and tabs.builds and type(views)=='table' and views.builds and views.records,
   tag..': the '..id..' window has the workspace tabs and the view switch') then return end
  local shown={
   {key='plan',tab=tabs.plan,label=L.Text('workspace.tab.plan'),open=false},
   {key='builds',tab=tabs.builds,label=L.Text('workspace.tab.explore'),open=true},
   {key='view builds',tab=views.builds,label=L.Text('leaderboard.button.nav_builds'),open=active=='builds'},
   {key='view records',tab=views.records,label=L.Text('workspace.tab.records'),open=active=='records'},
  }
  for _,entry in ipairs(shown) do
   local key,tab,label=entry.key,entry.tab,entry.label
   local text=tostring(tab:GetText())
   -- The open tab's label is gold, the others plain: in every language.
   check(text==(entry.open and '|cffffd200'..label..'|r' or label),tag..': '..id..' tab '..key..' shows its label, gold when open',text)
   check(ButtonFonts(tab)==(russian and 'bundled' or 'client'),
    tag..': '..id..' tab '..key..' ('..(entry.open and 'open' or 'not open')..') holds '..(russian and 'bundled' or 'client')..' state fonts',
    ButtonFonts(tab))
   local own=tab:GetFontString()
   check(own and Face(own)==(russian and BUNDLED or CLIENT_FACE) and Size(own)==12,
    tag..': '..id..' tab '..key..' label is drawn in the '..(russian and 'bundled' or 'client')..' face at size 12',own and Face(own))
  end
  local title=frame._title or frame._workspaceTitle
  if title then
   check(Face(title)==(russian and BUNDLED or CLIENT_FACE) and Size(title)==16,
    tag..': the '..id..' title is in the '..(russian and 'bundled' or 'client')..' face at size 16',Face(title)..' '..tostring(Size(title)))
  end
 end
 -- Explore: the Build Library through its owner.
 check(W.Show('explore'),tag..': Explore opens')
 local library=NexusCommunityBuildsFrame
 if check(library and library:IsShown(),tag..': the Build Library is shown') then
  Tabs('Explore',library,'builds')
  out.explore=Read(library)
 end
 -- Records: through the Build Library's view switch (the real click).
 if library and library._workspaceViews then library._workspaceViews.records:Click() end
 local records=NexusLeaderboardFrame
 if check(records and records:IsShown(),tag..': the Records view opens the Leaderboard') then
  Tabs('Records',records,'records')
  -- Another header pass (a re-layout) leaves the tabs as they are.
  if records._workspaceHeader then
   W.ApplyHeader(records,records,{title=records._title})
   Tabs('Records after another header pass',records,'records')
  end
  out.records=Read(records)
 end
 -- Help.
 Nexus.Help.Show()
 local help=NexusHelpWindow
 if check(help and help:IsShown() and type(help.tabs)=='table' and #help.tabs>=3,tag..': the Help window shows its page tabs') then
  local function Pages(when)
   local open=0
   for index,tab in ipairs(help.tabs) do
    if not tab:IsEnabled() then open=open+1 end
    if ButtonFonts(tab)~=(russian and 'bundled' or 'client') then
     check(false,tag..': Help page tab '..index..' ('..(tab:IsEnabled() and 'enabled' or 'the open, disabled one')..') holds '
      ..(russian and 'bundled' or 'client')..' state fonts '..when,ButtonFonts(tab));break
    end
   end
   check(open==1,tag..': exactly one Help page tab is the open, disabled one '..when,open)
  end
  Pages('at first')
  -- Another page through its tab's own click.
  local other
  for _,tab in ipairs(help.tabs) do if tab:IsEnabled() then other=tab end end
  other:Click()
  check(not other:IsEnabled(),tag..': a Help page tab opens its page')
  Pages('after a page change')
  out.help=Read(help)
 end
 for id,seen in pairs(out) do
  check(#seen.strings>=8 and #seen.buttons>=3,tag..': fixture: the '..id..' window has labels and buttons',#seen.strings..' / '..#seen.buttons)
 end
 out.copies=0
 for name in pairs(_G) do
  if type(name)=='string' and name:find('^NexusFace') then out.copies=out.copies+1 end
 end
 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 for name,size in pairs(NATIVE_SIZES) do
  local font=model.native[name]
  check(_G[name]==font and font._fontPath==CLIENT_FACE and font._fontSize==size and font._fontObject==nil,
   tag..': the client font '..name..' is untouched')
 end
 return out
end

local function Boot(language)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.Boot(db,Install)
end

-- A session in the client's face: nothing in these windows is in the bundled
-- face, every template button holds the client's objects, no copy is made.
local function ClientFace(tag,seen)
 for _,id in ipairs({'explore','records','help'}) do
  local window=seen[id]
  if window then
   for index,entry in ipairs(window.strings) do
    if entry.face==BUNDLED then check(false,tag..': '..id..' label '..index..' is not in the bundled face',tostring(entry.text));break end
   end
   for index,entry in ipairs(window.buttons) do
    -- The client's objects, or the Nexus-owned fonts the Build Library gives
    -- its controls (in the client's face here): never a bundled-face copy.
    local ok=entry.fonts=='client'
    if not ok then
     ok=true
     for _,state in ipairs(STATES) do
      local font=entry.widget['Get'..state..'FontObject'](entry.widget)
      if not font or Face(font)~=CLIENT_FACE or tostring(font:GetName()):find('^NexusFace') then ok=false end
     end
    end
    if not ok then check(false,tag..': '..id..' button '..index..' holds fonts in the client face',tostring(entry.text)..' -> '..entry.fonts);break end
   end
  end
 end
 check(seen.copies==0,tag..': no font copy is made',seen.copies)
end

Boot(nil)
local english=Windows('english',false)
ClientFace('english',english)

Boot('ruRU')
local russian=Windows('russian',true)
for _,id in ipairs({'explore','records','help'}) do
 local window,before=russian[id],english[id]
 if window and before then
  check(#window.strings==#before.strings and #window.buttons==#before.buttons,
   'russian: the '..id..' window has the widgets of the English session',#window.strings..' / '..#before.strings)
  local cyrillic=0
  for index,entry in ipairs(window.strings) do
   if tostring(entry.text):find('[\208\209]') then cyrillic=cyrillic+1 end
   local was=before.strings[index]
   if entry.face~=BUNDLED or not was or entry.size~=was.size then
    check(false,'russian: '..id..' label '..index..' is in the bundled face at its English size',
     tostring(entry.text)..' | '..tostring(entry.face)..' '..tostring(entry.size)..' / '..tostring(was and was.size));break
   end
  end
  check(cyrillic>=3,'russian: fixture: the '..id..' window shows Russian text',cyrillic)
  for index,entry in ipairs(window.buttons) do
   -- A control the window gave Nexus-owned fonts keeps them (bundled too).
   local ok=entry.fonts=='bundled'
   if not ok then
    ok=true
    for _,state in ipairs(STATES) do
     local font=entry.widget['Get'..state..'FontObject'](entry.widget)
     if not (font and Face(font)==BUNDLED) then ok=false end
    end
   end
   if not ok then check(false,'russian: '..id..' button '..index..' holds bundled state fonts',tostring(entry.text)..' -> '..entry.fonts);break end
  end
 end
end
-- A Records row is faced where it is made (the list makes rows on demand).
do
 local records=NexusLeaderboardFrame
 local made=0
 for _,fontString in ipairs((Collect(records))) do
  local parent=fontString.parent
  if parent and rawget(parent,'rank')==fontString then
   made=made+1
   for _,part in ipairs({'rank','player','build','extra','dps'}) do
    if Face(parent[part])~=BUNDLED then check(false,'russian: a Records row is in the bundled face',part);break end
   end
  end
 end
 model.rows=made
end

-- Wording, through the runtime loader of the Russian session.
do
 local L=Nexus.Localization
 local phrase,total=nil,0
 for _,key in ipairs(L.Keys()) do
  local declared=type(L.Declaration)=='function' and L.Declaration(key) or nil
  local text
  if declared and declared.kind=='template' then
   local sample={}
   for _,field in ipairs(declared.fields or {}) do sample[field]='7' end
   local ok,value=pcall(L.Format,key,sample)
   text=ok and value or nil
  else
   text=L.Text(key)
  end
  if type(text)=='string' then
   total=total+1
   local lower=text:gsub('\208\150','\208\182'):gsub('\208\149','\208\181'):gsub('\208\155','\208\187')
   if lower:find('\208\182\208\181\208\187\208\176\208\189\208\184',1,true) and not phrase then phrase=key end
  end
 end
 check(total>=4000,'russian: fixture: the catalog was read',total)
 check(phrase==nil,'russian: no text says "список желаний" in any case or number',phrase)
 local W='\208\178\208\184\209\136\208\187\208\184\209\129\209\130'
 for key,value in pairs({['editor.button.new_wishlist']='\208\157\208\190\208\178\209\139\208\185 '..W,
  ['panel.button.assign_wishlist']='\208\157\208\176\208\183\208\189\208\176\209\135\208\184\209\130\209\140 '..W,
  ['panel.tooltip.change_wishlist_heading']='\208\161\208\188\208\181\208\189\208\184\209\130\209\140 '..W,
  ['panel.button.hub_wishlist']='\208\146\208\184\209\136\208\187\208\184\209\129\209\130',
  ['journal.button.new_wishlist']='\208\157\208\190\208\178\209\139\208\185 '..W}) do
  check(L.Text(key)==value,'russian: '..key..' uses the short term',L.Text(key))
 end
end

Boot('frFR')
ClientFace('french',Windows('french',false))

-- English wording is as it was.
do
 Boot(nil)
 local L=Nexus.Localization
 check(L.Text('panel.button.hub_wishlist')=='Wishlist' and L.Text('editor.button.new_wishlist')=='New Wishlist',
  'english: the English texts are unchanged')
end

if #failures>0 then
 io.stderr:write('russian_workspace_faces: '..#failures..' failure(s)\n - '..table.concat(failures,'\n - ')..'\n')
 os.exit(1)
end
print('russian_workspace_faces: ok')
