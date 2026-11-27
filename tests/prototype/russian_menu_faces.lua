-- Nexus: tests/prototype/russian_menu_faces.lua
-- Russian tester reports on private test 9119 and the review of that build:
-- question marks in the compact Options menu and its submenus (and on the
-- Russian row of the Language submenu in an English session), a window after
-- /reload that showed question marks, the drag grip's hover that did not say
-- to hold Shift, and the style of a Language settings row after it had shown
-- the Russian row.
--
-- TRACE. A Nexus menu is shown by the client in its shared DropDownList<n>
-- frames, whose rows hold the client's own font objects (ui/Theme.lua
-- OpenMenu only gave those lists a fill). The loading window
-- (ui/LoadingStatus.lua), the release note (ui/Changelog.lua) and the shared
-- start-up window (ui/CommunityBuilds.lua) are built from GameFont* templates
-- and were not among the windows of 9119. LayoutMetrics.SetLabelFace handed a
-- settings label back with SetFontObject alone, which on the client also
-- gives the label that object's colour and alignment.
--
-- SETUP: real TOC boots (format5_support) over the synthetic client font
-- model of russian_surface_faces.lua, extended with a text colour and an
-- alignment per font string that a SetFontObject resets to the font object's
-- (the client behaviour the review named; assumed, not verified natively),
-- and a stand-in for the client's dropdown as in native_dropdown_ownership.lua
-- whose rows hold state font objects set when a row is made (normal,
-- highlight) or filled (disabled), measure their label in the face they
-- hold, and size their list from those labels when it shows.
--
-- EXPECT (fails at 9119):
--  E1 Russian: every shown row of the Options menu, of its Automation and
--     Language submenus and of the Appearance menu holds, per state, a bundled-face
--     copy of the client font object it had, at that object's size; the list
--     and its rows are as wide as the client would have made them for the
--     labels in that face; a row's hover hint is in the bundled face.
--  E2 English and French: only the Russian row of the Language submenu is so
--     drawn; every other row holds the client objects.
--  E3 the rows get the very client objects back when the menu closes, when a
--     plain row closes the submenu, and when another addon's menu reuses the
--     lists (also without a close in between); that menu is sized by the
--     client alone and its hover hint keeps the client font objects.
--  E4 English: a Language settings slot that showed the Russian row has, for
--     the next row, its client font object, and the colour and alignment it
--     had while it showed the Russian row.
--  E5 Russian: the loading window, also one built before the session's
--     language was set, the release note and the shared start-up window are
--     in the bundled face at their own sizes.
--  E6 Russian: the drag grip's hover says to hold Shift and drag with the
--     left mouse button, that a plain click does not move the panel, and
--     names the Options row that resets the position by that row's own
--     Russian label; the assign and change actions use the short names.
-- GUARD: the menu's rows, handlers and order are the items Nexus gave
-- EasyMenu; in every session no client font object is set; in English the
-- loading window, the release note and the start-up window keep the client
-- face; both hovers of "Auto-manage locked slots" in the Plan editor (the
-- check box and the caption) are tooltips of a Nexus frame: bundled in a
-- Russian session and given back, client objects in English.
-- Synthetic; no game client. The client's own dropdown code, how it sizes a
-- list, when it sets a row's font objects and what a row's hover hint is
-- owned by are modelled, not observed.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
-- name -> size, colour, alignment (the client's Left variants align left).
local NATIVE={GameFontNormal={12,{1,.82,0},'CENTER'},GameFontHighlight={12,{1,1,1},'CENTER'},
 GameFontDisable={12,{.5,.5,.5},'CENTER'},GameFontNormalSmall={10,{1,.82,0},'CENTER'},
 GameFontHighlightSmall={10,{1,1,1},'CENTER'},GameFontDisableSmall={10,{.5,.5,.5},'CENTER'},
 GameFontNormalLarge={16,{1,.82,0},'CENTER'},GameFontHighlightLarge={16,{1,1,1},'CENTER'},
 GameFontDisableLarge={16,{.5,.5,.5},'CENTER'},
 GameFontNormalSmallLeft={10,{1,.82,0},'LEFT'},GameFontHighlightSmallLeft={10,{1,1,1},'LEFT'},
 GameFontDisableSmallLeft={10,{.5,.5,.5},'LEFT'},
 GameTooltipHeaderText={14,{1,1,1},'LEFT'},GameTooltipText={12,{1,1,1},'LEFT'}}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model,D

local function Letters(text)
 local _,count=tostring(text or ''):gsub('[^\128-\191]','')
 return count
end

local function Install(H)
 model={nativeSets=0,native={},H=H}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name:find('^GameTooltipText') or name:find('^DropDownList') or name=='NexusHudOrbMiniFont'
   or name=='NexusPanelAutoFont' or name=='NexusLoadingStatusFrame' or name=='NexusChangelogPopup'
   or name=='NexusSharedStartupFrame' or name=='NexusSettingsWindow' or name=='NexusEditorFrame'
   or name=='NexusPanel' or name=='OtherAddonMenu') then
   stale[#stale+1]=name
  end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 STANDARD_TEXT_FONT=CLIENT_FACE
 local m=G.RegionMethods()
 local function Resolve(region,field)
  local o,guard=region,0
  while type(o)=='table' and guard<8 do
   local value=rawget(o,field)
   if value~=nil then return value end
   o=rawget(o,'_fontObject');guard=guard+1
  end
  return nil
 end
 m.SetFont=function(self,path,size,flags)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  -- A font set on a font string leaves its font object; only the font
  -- changes, so the colour and alignment it showed stay.
  if self.kind~='Font' then
   self._color,self._justifyH=Resolve(self,'_color'),Resolve(self,'_justifyH')
   self._fontObject=nil
  end
  self._fontPath,self._fontSize,self._fontFlags=path,tonumber(size),flags or ''
  return true
 end
 -- As the review states for the client: a font object set on a font string
 -- also gives it that object's colour and alignment.
 m.SetFontObject=function(self,font)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  if type(font)=='string' then font=_G[font] end
  if self.kind~='Font' then
   self._fontPath,self._fontSize,self._fontFlags=nil,nil,nil
   self._color,self._justifyH=nil,nil
  end
  self._fontObject=font
 end
 m.GetFontObject=function(self) return rawget(self,'_fontObject') end
 m.GetFont=function(self)
  local size=Resolve(self,'_fontSize')
  if size then return Resolve(self,'_fontPath'),size,Resolve(self,'_fontFlags') or '' end
  return CLIENT_FACE,12,''
 end
 m.SetTextColor=function(self,r,g,b,a)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  self._color={r,g,b,a or 1}
 end
 m.GetTextColor=function(self)
  local c=Resolve(self,'_color') or {1,1,1,1}
  return c[1],c[2],c[3],c[4] or 1
 end
 m.SetJustifyH=function(self,value)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  self._justifyH=value
 end
 m.GetJustifyH=function(self) return Resolve(self,'_justifyH') or 'CENTER' end
 m.SetJustifyV=function(self,value) self._justifyV=value end
 m.GetJustifyV=function(self) return rawget(self,'_justifyV') or 'MIDDLE' end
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
 for name,spec in pairs(NATIVE) do
  local font=createFrame('Font',name)
  font._fontPath,font._fontSize,font._fontFlags=CLIENT_FACE,spec[1],''
  font._color,font._justifyH={spec[2][1],spec[2][2],spec[2][3],1},spec[3]
  font._native=true
  model.native[name]=font
 end
 -- The shared tooltip (as in russian_surface_faces.lua), with SetText.
 local tip=GameTooltip
 tip._lines=0
 tip.SetOwner=function(self,owner) self._owner=owner;self._lines=0;m.Hide(self) end
 tip.GetOwner=function(self) return self._owner end
 tip.NumLines=function(self) return self._lines end
 tip.AddLine=function(self,text)
  self._lines=self._lines+1
  local name='GameTooltipTextLeft'..self._lines
  local line=_G[name]
  if not line then
   line=create(self,name)
   m.SetFontObject(line,self._lines==1 and 'GameTooltipHeaderText' or 'GameTooltipText')
  end
  line:SetText(text)
 end
 tip.SetText=function(self,text) self._lines=0;self:AddLine(text);self:Show() end
 tip.ClearLines=function(self) self._lines=0 end
 tip.Show=function(self) m.Show(self) end
 tip.Hide=function(self) m.Hide(self) end
 tip.shown=false

 -- The client's dropdown (the stand-in of native_dropdown_ownership.lua),
 -- with row fonts and list sizing.
 D={levels=0,maxButtons=8,easy={}}
 local function ListName(level) return 'DropDownList'..level end
 local function RowWidth(row)
  local font=row['Get'..(row:IsEnabled() and 'Normal' or 'Disabled')..'FontObject'](row)
  local face=font and (font:GetFont()) or CLIENT_FACE
  return Letters(row:GetText())*(face==BUNDLED and 7 or 6)
 end
 D.RowWidth=RowWidth
 local function NewRow(list,index)
  local row=createFrame('Button',list:GetName()..'Button'..index,list)
  row:Hide()
  -- Set when the row is made (the template): never again by the stand-in.
  row._stateFonts={Normal=_G.GameFontHighlightSmallLeft,Highlight=_G.GameFontHighlightSmallLeft,
   Disabled=_G.GameFontDisableSmallLeft}
  row._label={GetStringWidth=function() return RowWidth(row) end}
  row.GetFontString=function(self) return self._label end
  row:SetScript('OnClick',function(self)
   local checked=self.checked
   if not self.keepShownOnClick then self:GetParent():Hide() end
   if self.func then self.func(self,self.arg1,self.arg2,checked) end
  end)
  row:SetScript('OnEnter',function(self)
   local level=self:GetParent():GetID()
   if self.hasArrow then ToggleDropDownMenu(level+1,self.value,nil,nil,nil,nil,self.menuList,self)
   else CloseDropDownMenus(level+1) end
   if self.tooltipTitle then
    GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
    GameTooltip:SetText(self.tooltipTitle)
    if self.tooltipText then GameTooltip:AddLine(self.tooltipText) end
    GameTooltip:Show()
   end
  end)
  row:SetScript('OnLeave',function() GameTooltip:Hide() end)
  return row
 end
 local function NewList(level)
  local name=ListName(level)
  local list=createFrame('Button',name,UIParent)
  list:Hide()
  list.GetID=function() return level end
  for _,suffix in ipairs({'Backdrop','MenuBackdrop'}) do createFrame('Frame',name..suffix,list):Hide() end
  -- The list and its rows take the widest row's width when the list shows.
  list:SetScript('OnShow',function(self)
   for i=1,D.maxButtons do _G[name..'Button'..i]:SetWidth(self.maxWidth) end
   self:SetWidth(self.maxWidth+25)
  end)
  list:SetScript('OnHide',function(self) CloseDropDownMenus(level+1) end)
  for index=1,D.maxButtons do NewRow(list,index) end
  return list
 end
 function UIDropDownMenu_CreateFrames(level,index)
  while D.levels<level do D.levels=D.levels+1;NewList(D.levels) end
  if index>D.maxButtons then
   for l=1,D.levels do for i=D.maxButtons+1,index do NewRow(_G[ListName(l)],i) end end
   D.maxButtons=index
  end
 end
 local FIELDS={'text','value','func','arg1','arg2','checked','hasArrow','menuList','tooltipTitle','tooltipText',
  'keepShownOnClick','notCheckable','isTitle','disabled'}
 function UIDropDownMenu_AddButton(info,level)
  level=level or 1
  local list=_G[ListName(level)]
  local index=(list.numButtons or 0)+1
  UIDropDownMenu_CreateFrames(level,index)
  local row=_G[list:GetName()..'Button'..index]
  for _,k in ipairs(FIELDS) do row[k]=info[k] end
  -- The disabled font is the client's default for each filled row, a
  -- title's is the normal small font.
  row:SetDisabledFontObject(info.isTitle and GameFontNormalSmallLeft or GameFontDisableSmallLeft)
  if info.isTitle or info.disabled then row:Disable() else row:Enable() end
  row:SetText(info.text or '')
  row:Show()
  list.numButtons=index
  list.maxWidth=math.max(list.maxWidth or 0,RowWidth(row)+40)
 end
 UIDROPDOWNMENU_MENU_LEVEL=1
 function UIDropDownMenu_Initialize(frame,init,displayMode,level,menuList)
  frame.menuList=menuList
  if frame~=UIDROPDOWNMENU_OPEN_MENU then UIDROPDOWNMENU_MENU_LEVEL=1 end
  for i=1,D.levels do
   local list=_G[ListName(i)]
   if list and (i>=UIDROPDOWNMENU_MENU_LEVEL or frame~=UIDROPDOWNMENU_OPEN_MENU) then
    for j=1,D.maxButtons do _G[list:GetName()..'Button'..j]:Hide() end
    list.numButtons,list.maxWidth=0,0
    list:Hide()
   end
  end
  if init then frame.initialize=init;init(frame,level,frame.menuList) end
 end
 function ToggleDropDownMenu(level,value,dropDownFrame,anchorName,xOffset,yOffset,menuList,button)
  level=level or 1
  UIDropDownMenu_CreateFrames(level,0)
  UIDROPDOWNMENU_MENU_LEVEL,UIDROPDOWNMENU_MENU_VALUE=level,value
  local list=_G[ListName(level)]
  if not dropDownFrame then dropDownFrame=UIDROPDOWNMENU_OPEN_MENU end
  if level==1 and list:IsShown() and UIDROPDOWNMENU_OPEN_MENU==dropDownFrame then list:Hide();return end
  list:Hide()
  if level==1 then UIDROPDOWNMENU_OPEN_MENU=dropDownFrame end
  UIDropDownMenu_Initialize(dropDownFrame,dropDownFrame.initialize,nil,level,menuList)
  if (list.numButtons or 0)==0 then return end
  list:Show()
 end
 function CloseDropDownMenus(level)
  for i=level or 1,D.levels do
   local list=_G[ListName(i)]
   if list then list:Hide() end
  end
 end
 function EasyMenu(menuList,menuFrame,anchor,x,y,displayMode)
  D.easy[#D.easy+1]={list=menuList,frame=menuFrame}
  if displayMode=='MENU' then menuFrame.displayMode=displayMode end
  UIDropDownMenu_Initialize(menuFrame,function(frame,lvl,items)
   for _,info in ipairs(items or {}) do UIDropDownMenu_AddButton(info,lvl) end
  end,displayMode,nil,menuList)
  ToggleDropDownMenu(1,nil,menuFrame,anchor,x,y,menuList,nil)
 end
 UIDROPDOWNMENU_OPEN_MENU=nil
 UIDropDownMenu_CreateFrames(2,0)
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
local function List(level) return _G['DropDownList'..level] end
local function Rows(level)
 local list,out=List(level),{}
 for i=1,(list and list:IsShown() and list.numButtons or 0) do
  local row=_G[list:GetName()..'Button'..i]
  if row:IsShown() then out[#out+1]=row end
 end
 return out
end
local function RowWith(level,text)
 for _,row in ipairs(Rows(level)) do
  if tostring(row:GetText()):find(text,1,true) then return row end
 end
end
-- The state fonts of a row: 'client' (all three are the client's own
-- objects), 'bundled' (all three are bundled-face copies of the client object
-- of that state, at its size, colour and alignment) or a description.
local function RowFonts(row)
 local client,bundled=true,true
 for _,state in ipairs(STATES) do
  local font=row['Get'..state..'FontObject'](row)
  if not font then return 'no '..state..' font' end
  if not rawget(font,'_native') then client=false end
  local parent=font:GetFontObject()
  if not (parent and rawget(parent,'_native') and font:GetName()=='NexusFace'..tostring(parent:GetName())
   and Face(font)==BUNDLED and Size(font)==Size(parent) and font:GetJustifyH()==parent:GetJustifyH()
   and select(1,font:GetTextColor())==select(1,parent:GetTextColor())
   and select(3,font:GetTextColor())==select(3,parent:GetTextColor())) then bundled=false end
 end
 return client and 'client' or bundled and 'bundled' or 'mixed'
end
local function AllRows(level,want,tag)
 local rows=Rows(level)
 check(#rows>0,tag..': fixture: the list shows rows',#rows)
 for index,row in ipairs(rows) do
  local got=RowFonts(row)
  if got~=want then check(false,tag..': row '..index..' holds '..want..' fonts',tostring(row:GetText())..' -> '..got);return false end
 end
 return true
end
-- Every row of the shared lists, shown or not, holds the client's objects.
local function AllClient(tag)
 for level=1,D.levels do
  for i=1,D.maxButtons do
   local row=_G['DropDownList'..level..'Button'..i]
   if RowFonts(row)~='client' then check(false,tag..': every row of the shared lists has its client font objects',level..'/'..i);return end
  end
 end
end
-- The list and its rows are as wide as the client makes them for the labels
-- as they are drawn now.
local function Sized(level,tag)
 local list,widest=List(level),0
 for _,row in ipairs(Rows(level)) do widest=math.max(widest,D.RowWidth(row)+40) end
 local rowsOk=true
 for _,row in ipairs(Rows(level)) do if row:GetWidth()~=widest then rowsOk=false end end
 check(list:GetWidth()==widest+25 and rowsOk,tag..': the list and its rows fit the labels as drawn',
  tostring(list:GetWidth())..' / '..(widest+25))
end
local function TipLines()
 local out={}
 for index=1,GameTooltip:NumLines() do
  local line=_G['GameTooltipTextLeft'..index]
  out[index]={face=Face(line),size=Size(line),object=line:GetFontObject(),text=line:GetText(),justify=line:GetJustifyH()}
 end
 return out
end
local function TipClient(tag)
 for index=1,40 do
  local line=_G['GameTooltipTextLeft'..index]
  if not line then break end
  local expected=model.native[index==1 and 'GameTooltipHeaderText' or 'GameTooltipText']
  if line:GetFontObject()~=expected or rawget(line,'_fontPath')~=nil or line:GetJustifyH()~='LEFT' then
   check(false,tag..': tooltip line '..index..' has its client font object and alignment back',
    tostring(line:GetFontObject()==expected)..' '..tostring(rawget(line,'_fontPath'))..' '..tostring(line:GetJustifyH()));return
  end
 end
end
local function TipBundled(tag,lines)
 check(#lines>=1,tag..': the hover shows lines',#lines)
 for index,line in ipairs(lines) do
  if line.face~=BUNDLED or line.size~=(index==1 and 14 or 12) then
   check(false,tag..': hover line '..index..' is in the bundled face at its own size',tostring(line.face)..' '..tostring(line.size));return
  end
 end
end
local function Hover(frame) local f=frame:GetScript('OnEnter');assert(f,'hover script');f(frame) end
local function Leave(frame) local f=frame:GetScript('OnLeave');if f then f(frame) end end

local PANEL_MODEL={
 progress={wishlistName='Synthetic Wishlist',total=79,owned=12,activeSlot=3,activeSlotName='Synthetic Build',
  missing={'Echo 1','Echo 2','Echo 3'},shed={},toLock={},unknownTomes={}},
 auto=false,level=40,character='Synthetic',assignment={state='ready',name='Synthetic Wishlist'},
}
local RUSSIAN_NAME='\208\160\209\131\209\129\209\129\208\186\208\184\208\185'

-- Another addon's menu in the shared lists, with a Cyrillic label of its own.
local function ForeignMenu(tag)
 local other=_G.OtherAddonMenu or CreateFrame('Frame','OtherAddonMenu',UIParent)
 local items={{text='\208\167\209\131\208\182\208\190\208\181 \208\188\208\181\208\189\209\142',tooltipTitle='\208\167\209\131\208\182\208\176\209\143'},
  {text='Other row'},{text='Title',isTitle=true}}
 EasyMenu(items,other,'cursor',0,0,'MENU')
 check(#Rows(1)==3,tag..': fixture: the other addon\'s menu shows its rows',#Rows(1))
 AllRows(1,'client',tag..' (other addon\'s menu)')
 Sized(1,tag..' (other addon\'s menu)')
 local row=Rows(1)[1]
 Hover(row)
 local lines=TipLines()
 check(#lines==1 and lines[1].object==model.native.GameTooltipHeaderText and lines[1].face==CLIENT_FACE,
  tag..': the other addon\'s hover hint keeps the client font object')
 Leave(row)
 AllClient(tag..' (other addon\'s menu shown)')
 CloseDropDownMenus()
end

local function Session(tag,russian)
 local LM,L,P=Nexus.LayoutMetrics,Nexus.Localization,Nexus.Panel
 check(P.Render(PANEL_MODEL),tag..': the main panel renders')
 local options=assert(NexusPanel._menuBtn,tag..': the Options button')
 local want=russian and 'bundled' or 'client'

 -- The Options menu through its button.
 local before=#D.easy
 options:Click()
 check(#D.easy==before+1 and List(1):IsShown(),tag..': the Options button opens its menu once')
 local items=D.easy[#D.easy].list
 local rows=Rows(1)
 local same=#rows==#items
 for index,item in ipairs(items) do
  local row=rows[index]
  if not (row and row:GetText()==tostring(item.text or '') and row.func==item.func and row.menuList==item.menuList) then same=false end
 end
 check(same and #items>=8,tag..': the menu shows the rows, order and handlers Nexus gave it',#rows..' / '..#items)
 AllRows(1,want,tag..' Options')
 Sized(1,tag..' Options')
 if russian then
  local cyrillic=0
  for _,row in ipairs(rows) do if tostring(row:GetText()):find('[\208\209]') then cyrillic=cyrillic+1 end end
  check(cyrillic>=6,tag..': fixture: the Options menu is Russian',cyrillic)
  -- A row with a hover hint (the client shows these with beginner tips on).
  local hinted
  for _,row in ipairs(rows) do if row.tooltipTitle and not row.hasArrow then hinted=row;break end end
  if check(hinted~=nil,tag..': fixture: an Options row has a hover hint') then
   Hover(hinted)
   TipBundled(tag..' Options row',TipLines())
   Leave(hinted)
   TipClient(tag..' (after an Options row)')
  end
 end

 -- Its submenus still open: Automation (the first arrow row) and Language.
 local automation
 for _,row in ipairs(rows) do if row.hasArrow then automation=row;break end end
 local language
 for _,row in ipairs(rows) do
  if row.hasArrow and type(row.menuList)=='table' then
   for _,item in ipairs(row.menuList) do
    if tostring(item.text):find(RUSSIAN_NAME,1,true) then language=row end
   end
  end
 end
 check(automation~=nil and language~=nil and automation~=language,tag..': fixture: the menu has submenu rows and a Language row')
 if automation then
  Hover(automation)
  check(List(2):IsShown() and #Rows(2)==#automation.menuList,tag..': the first submenu opens with its rows',#Rows(2))
  AllRows(2,want,tag..' first submenu')
  Sized(2,tag..' first submenu')
 end
 if language then
  Hover(language)
  check(List(2):IsShown() and #Rows(2)==#language.menuList,tag..': the Language submenu opens with its rows',#Rows(2))
  local russianRow=RowWith(2,RUSSIAN_NAME)
  check(russianRow~=nil,tag..': the Language submenu lists Russian')
  for index,row in ipairs(Rows(2)) do
   local expected=(russian or row==russianRow) and 'bundled' or 'client'
   local got=RowFonts(row)
   if got~=expected then
    check(false,tag..': Language row '..index..' holds '..expected..' fonts',tostring(row:GetText())..' -> '..got);break
   end
  end
  Sized(2,tag..' Language submenu')
  -- The handler of the Russian row is the one Nexus gave it.
  local given
  for _,item in ipairs(language.menuList) do if tostring(item.text):find(RUSSIAN_NAME,1,true) then given=item end end
  check(russianRow and given and russianRow.func==given.func and type(given.func)=='function',
   tag..': the Russian row keeps its handler')
  -- A plain row of the first level closes the submenu: its rows are the
  -- client's again.
  local plain
  for _,row in ipairs(Rows(1)) do if not row.hasArrow and not row.isTitle then plain=row;break end end
  Hover(plain);Leave(plain)
  check(not List(2):IsShown(),tag..': a plain row closes the submenu')
  for i=1,D.maxButtons do
   if RowFonts(_G['DropDownList2Button'..i])~='client' then
    check(false,tag..': the closed submenu\'s rows have their client font objects back',i);break
   end
  end
  -- Open again, then another addon's menu takes the lists without a close.
  Hover(language)
  check(List(2):IsShown(),tag..': the Language submenu opens again')
 end
 ForeignMenu(tag)
 -- The Nexus menu again, then a plain close.
 options:Click()
 AllRows(1,want,tag..' Options again')
 CloseDropDownMenus()
 AllClient(tag..' (after the menu closed)')
 -- The Appearance menu (Theme.ShowMenu) goes the same way.
 Nexus.Theme.ShowMenu(options)
 if check(List(1):IsShown(),tag..': the Appearance menu opens') then AllRows(1,want,tag..' Appearance') end
 CloseDropDownMenus()
 AllClient(tag..' (after the Appearance menu closed)')

 -- The Language settings slot (the review's finding).
 Nexus.SettingsWindow.Show('language')
 local slotButton,slotLabel
 local function Find()
  slotButton,slotLabel=nil,nil
  for _,fontString in ipairs((Collect(NexusSettingsWindow))) do
   local parent=fontString.parent
   if parent and rawget(parent,'_nexusFullLabel')==fontString and parent:IsShown()
    and tostring(fontString:GetText()):find(RUSSIAN_NAME,1,true) then slotButton,slotLabel=parent,fontString end
  end
  return slotLabel~=nil
 end
 for _=1,12 do
  if Find() then break end
  local turned=false
  for _,child in ipairs(NexusSettingsWindow.children) do
   if child.GetText and child:GetText()==L.Text('settings.button.next') and child:IsEnabled() then child:Click();turned=true;break end
  end
  if not turned then break end
 end
 if check(slotLabel~=nil,tag..': the Russian row is shown on the Language page') then
  check(Face(slotLabel)==BUNDLED,tag..': the Russian row is in the bundled face')
  local r,g,b=slotLabel:GetTextColor()
  local horizontal,vertical=slotLabel:GetJustifyH(),slotLabel:GetJustifyV()
  check(horizontal=='LEFT',tag..': fixture: a settings row label is left-aligned',horizontal)
  Nexus.SettingsWindow.Select('support')
  local r2,g2,b2=slotLabel:GetTextColor()
  check(not tostring(slotLabel:GetText()):find(RUSSIAN_NAME,1,true),tag..': fixture: the slot shows another row')
  if not russian then
   check(slotLabel:GetFontObject()==model.native.GameFontNormal and rawget(slotLabel,'_fontPath')==nil,
    tag..': the slot has its client font object back')
  end
  check(slotLabel:GetJustifyH()==horizontal and slotLabel:GetJustifyV()==vertical,
   tag..': the slot keeps its alignment for the next row',slotLabel:GetJustifyH()..' / '..horizontal)
  check(r2==r and g2==g and b2==b,tag..': the slot keeps its colour for the next row',
   table.concat({r2,g2,b2},',')..' / '..table.concat({r,g,b},','))
 end
 Nexus.SettingsWindow.Hide()

 -- The windows of the start-up path.
 local function Window(id,frame)
  if not check(frame~=nil,tag..': the '..id..' window exists') then return end
  local strings,buttons=Collect(frame)
  check(#strings>=2,tag..': fixture: the '..id..' window has labels',#strings)
  for index,fontString in ipairs(strings) do
   local face=Face(fontString)
   if face~=(russian and BUNDLED or CLIENT_FACE) or (not russian and rawget(fontString,'_fontPath')~=nil) then
    check(false,tag..': '..id..' label '..index..' is in the '..(russian and 'bundled' or 'client')..' face',
     tostring(fontString:GetText())..' | '..tostring(face));break
   end
  end
  for index,button in ipairs(buttons) do
   local font=button:GetNormalFontObject()
   if font and (Face(font)==BUNDLED)~=russian then
    check(false,tag..': '..id..' button '..index..' is in the '..(russian and 'bundled' or 'client')..' face');break
   end
  end
 end
 Nexus.LoadingStatus.Show()
 Window('loading',NexusLoadingStatusFrame)
 NexusDB.seenRelease=nil;NexusDB.lastSeenRelease=nil
 pcall(Nexus.Changelog.Show or function() end)
 if not NexusChangelogPopup then pcall(Nexus.Changelog.ShowIfNeeded) end
 if NexusChangelogPopup then Window('release note',NexusChangelogPopup) end
 model.changelog=model.changelog or NexusChangelogPopup~=nil

 -- The two hovers of "Auto-manage locked slots" in the Plan editor.
 Nexus.WishlistEditor.Show()
 local editor=assert(NexusEditorFrame,tag..': the editor')
 local caption=editor._autoLockLabel
 local box,hit
 for _,child in ipairs(editor.children) do
  if child.kind=='CheckButton' and child:GetScript('OnEnter') and not box then
   Hover(child)
   local lines=TipLines()
   if lines[1] and lines[1].text==L.Text('editor.tooltip.autolock_heading') then box=child end
   Leave(child)
  end
  if rawget(child,'_nexusText')==caption then hit=child end
 end
 if check(box~=nil and hit~=nil and caption~=nil,tag..': fixture: the editor has the Auto-manage check box and caption hover') then
  for name,owner in pairs({['check box']=box,caption=hit}) do
   caption._nexusFullText=caption._nexusFullText or caption:GetText()
   Hover(owner)
   local lines=TipLines()
   if russian then TipBundled(tag..' Auto-manage '..name,lines)
   else
    check(#lines>=1 and lines[1].object==model.native.GameTooltipHeaderText and lines[1].face==CLIENT_FACE,
     tag..': the Auto-manage '..name..' hover keeps the client font objects')
   end
   Leave(owner)
   TipClient(tag..' (after the Auto-manage '..name..')')
  end
 end
 if Nexus.WishlistEditor.Hide then Nexus.WishlistEditor.Hide() end

 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 for name,spec in pairs(NATIVE) do
  local font=model.native[name]
  check(_G[name]==font and font._fontPath==CLIENT_FACE and font._fontSize==spec[1] and font._fontObject==nil,
   tag..': the client font '..name..' is untouched')
 end
end

local function Boot(language,early)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.Boot(db,Install,early)
end

-- 1. English, 2. Russian, 3. French.
Boot(nil)
Session('english',false)
local earlyFace,earlyFrame
Boot('ruRU',function()
 -- The loading window asked for before any scheduler turn of the start-up.
 Nexus.LoadingStatus.Show()
 earlyFrame=NexusLoadingStatusFrame
 earlyFace=Nexus.LayoutMetrics.SessionFace()
end)
check(earlyFrame~=nil,'russian: fixture: the loading window was built during start-up')
if earlyFrame then
 Nexus.LoadingStatus.Show()
 check(NexusLoadingStatusFrame==earlyFrame,'russian: fixture: the loading window is the one built during start-up')
 for index,fontString in ipairs((Collect(earlyFrame))) do
  if Face(fontString)~=BUNDLED then
   check(false,'russian: the loading window built during start-up is in the bundled face',
    index..' (session face at build: '..tostring(earlyFace)..')');break
  end
 end
end
Session('russian',true)

-- The shared start-up window (opening a shared view before its data is ready).
do
 local builds=Nexus.CommunityBuilds
 local status=Nexus.StartupStatus
 Nexus.StartupStatus=function() return {state='pending',coreReady=true} end
 local ok=pcall(builds.WaitForStartup,'Community',function() end)
 Nexus.StartupStatus=status
 if check(ok and NexusSharedStartupFrame~=nil,'russian: fixture: the shared start-up window opens') then
  local strings=Collect(NexusSharedStartupFrame)
  check(#strings>=2,'russian: fixture: the shared start-up window has labels',#strings)
  for index,fontString in ipairs(strings) do
   if Face(fontString)~=BUNDLED then check(false,'russian: the shared start-up window is in the bundled face',index);break end
  end
  NexusSharedStartupFrame:Hide()
 end
end

-- E6: the drag grip's hover and the short action names, through the widgets.
do
 local L=Nexus.Localization
 local grip=assert(NexusPanel._dragGrip,'the drag grip')
 Hover(grip)
 local lines=TipLines()
 TipBundled('russian drag grip',lines)
 local body=lines[2] and lines[2].text or ''
 local reset,options=L.Text('panel.menu.reset_position'),L.Text('panel.button.options')
 check(lines[1] and lines[1].text==L.Text('panel.tooltip.drag_title') and #lines[1].text<=60,
  'the drag grip\'s hover keeps its short Russian title',lines[1] and lines[1].text)
 check(body:find('Shift',1,true) and body:find('\208\187\208\181\208\178\208\190\208\185 \208\186\208\189\208\190\208\191\208\186\208\190\208\185 \208\188\209\139\209\136\208\184',1,true),
  'the drag grip\'s hover says to hold Shift and drag with the left mouse button',body)
 local first=body:find('Shift',1,true)
 check(first and body:find('Shift',first+1,true),'the drag grip\'s hover says that releasing Shift stops the move',body)
 check(body:find('\209\137\208\181\208\187\209\135\208\190\208\186',1,true) and body:find('\208\189\208\181 \208\180\208\178\208\184\208\179\208\176\208\181\209\130',1,true),
  'the drag grip\'s hover says a plain click does not move the panel',body)
 check(body:find(options..' > '..reset,1,true),'the drag grip\'s hover names the reset row by its own labels',body)
 Leave(grip)
 -- The row it names is in the Options menu.
 NexusPanel._menuBtn:Click()
 check(RowWith(1,reset)~=nil,'the Options menu has the reset row the hover names',reset)
 CloseDropDownMenus()
 local ASSIGN='\208\157\208\176\208\183\208\189\208\176\209\135\208\184\209\130\209\140 \208\178\208\184\209\136\208\187\208\184\209\129\209\130'
 local CHANGE='\208\161\208\188\208\181\208\189\208\184\209\130\209\140 \208\178\208\184\209\136\208\187\208\184\209\129\209\130'
 for key,value in pairs({['panel.button.assign_wishlist']=ASSIGN,['panel.tooltip.assignment_heading']=ASSIGN,
  ['panel.menu.assign_wishlist']=ASSIGN..'...',['help.button.assign_wishlist']=ASSIGN..'...',
  ['setup.button.assign_wishlist']=ASSIGN..'...',['journal.tooltip.picker_row_heading']=ASSIGN,
  ['editor.tooltip.assign_heading']=ASSIGN,['panel.tooltip.change_wishlist_heading']=CHANGE,
  ['editor.tooltip.switch_heading']=CHANGE}) do
  check(L.Text(key)==value,'russian: '..key..' has the short name',L.Text(key))
 end
 -- No text still quotes the action by its former name.
 local former='\208\157\208\176\208\183\208\189\208\176\209\135\208\184\209\130\209\140 \209\129\208\191\208\184\209\129\208\190\208\186 \208\182\208\181\208\187\208\176\208\189\208\184\208\185'
 for _,key in ipairs(L.Keys()) do
  local declared=L.Declaration and L.Declaration(key) or nil
  local text=(not declared or declared.kind~='template') and L.Text(key) or nil
  if type(text)=='string' and text:find(former,1,true) then check(false,'russian: no text names the action by its former name',key);break end
 end
end

Boot('frFR')
Session('french',false)

-- English texts are as they were.
do
 Boot(nil)
 local L=Nexus.Localization
 check(L.Text('panel.tooltip.drag_title')=='Hold Shift and drag to move' and L.Text('panel.button.assign_wishlist')=='Assign Wishlist'
  and L.Text('panel.tooltip.change_wishlist_heading')=='Change Wishlist','english: the English texts are unchanged')
end

if #failures>0 then
 io.stderr:write('russian_menu_faces: '..#failures..' failure(s)\n - '..table.concat(failures,'\n - ')..'\n')
 os.exit(1)
end
print('russian_menu_faces: ok')
