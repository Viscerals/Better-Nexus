-- Nexus: tests/prototype/russian_surface_faces.lua
-- Russian text outside the HUD and the Wishlist editor (field reports on
-- private test 9118, a client without another UI addon: question marks in
-- the first-launch Saved Build warning, in the onboarding window after it, in
-- hover tooltips and the minimap button's tooltip, and, in an English
-- session, on the Russian row of the Language settings).
--
-- TRACE. Each of these is drawn in the client's own font objects, not in the
-- Nexus-owned ones: the warning (ui/OverwriteWarning.lua), the Welcome and
-- the checklist (ui/QuickStart.lua), the guided setup coach
-- (ui/GuidedSetup.lua) and the settings window (ui/SettingsWindow.lua) build
-- their labels from GameFont* templates and their buttons from
-- UIPanelButtonTemplate; every hover text is shown in the shared GameTooltip,
-- whose lines hold GameTooltipHeaderText / GameTooltipText. Test 9117 gave
-- the bundled face only to the owned fonts and to the Wishlist editor.
--
-- SETUP: real TOC boots (format5_support) over the synthetic client font
-- model of russian_session_face.lua, with a GameTooltip that holds an owner
-- and one FontString per line in the client's two tooltip font objects.
--
-- EXPECT (fails before the correction): in a Russian session every label and
-- button of those five windows is in the bundled face at the size it has in
-- an English session; a tooltip of a Nexus frame (the minimap button, a
-- settings row) has every line in the bundled face at its own size, and gets
-- its own font objects back when it hides or another owner takes it. In an
-- English and in a French session the Russian row of the Language settings,
-- and its hover text, are in the bundled face.
-- GUARD: in an English and a French session nothing else is read or changed:
-- the client's face on every other label, the client's objects on every
-- button, the tooltip lines of the minimap button in the client's objects,
-- and the shared tooltip not hooked at all until the Language settings show
-- the Russian row. In every session a tooltip of a frame that is not Nexus's
-- keeps the client's font objects, no client font object is set, and
-- STANDARD_TEXT_FONT is as it was.
-- The cramped "+ New Wishlist" button of the editor (112 wide) has the
-- shorter Russian label; the journal's wider button keeps the long one.
-- Synthetic; no game client. That the 3.3.5a client keeps a font set on a
-- shared tooltip line until it is given back, and sizes the tooltip again on
-- the second Show, is native evidence this does not give.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
local NATIVE_SIZES={GameFontNormal=12,GameFontHighlight=12,GameFontDisable=12,
 GameFontNormalSmall=10,GameFontHighlightSmall=10,GameFontDisableSmall=10,
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16,
 GameTooltipHeaderText=14,GameTooltipText=12}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model,tipSetOwner

local function Install(H)
 H.keepOverwriteWarningPrompts=true
 model={nativeSets=0,native={},H=H}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name:find('^GameTooltipText') or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont') then
   stale[#stale+1]=name
  end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 -- Nor with a window of the session before.
 for _,name in ipairs({'NexusOverwriteWarning','NexusQuickStart','NexusSetupChecklist','NexusGuidedSetup',
  'NexusSettingsWindow','NexusMinimapButton'}) do _G[name]=nil end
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
  -- As the client: a font set on a font string leaves its font object.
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
 -- The shared tooltip: an owner, and one left font string per line that the
 -- client creates once and reuses (the header object on line 1).
 local tip=GameTooltip
 tip._lines=0
 tip.SetOwner=function(self,owner)
  self._owner=owner;self._lines=0
  m.Hide(self)
 end
 tipSetOwner=tip.SetOwner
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
 tip.ClearLines=function(self) self._lines=0 end
 tip.Show=function(self) m.Show(self) end
 tip.Hide=function(self) m.Hide(self) end
 tip.shown=false
end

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
local function Face(widget) return (widget:GetFont()) end
local function Size(widget) local _,size=widget:GetFont();return size end

-- The lines of the shared tooltip as they are now.
local function TipLines()
 local out={}
 for index=1,GameTooltip:NumLines() do
  local line=_G['GameTooltipTextLeft'..index]
  out[index]={face=Face(line),size=Size(line),object=line:GetFontObject(),own=rawget(line,'_fontPath'),text=line:GetText()}
 end
 return out
end
-- Every tooltip line the client ever made holds its own font object again.
local function TipRestored(tag)
 for index=1,40 do
  local line=_G['GameTooltipTextLeft'..index]
  if not line then break end
  local expected=model.native[index==1 and 'GameTooltipHeaderText' or 'GameTooltipText']
  if line:GetFontObject()~=expected or rawget(line,'_fontPath')~=nil then
   check(false,tag..': tooltip line '..index..' has its client font object back',tostring(rawget(line,'_fontPath')));return
  end
 end
end
local function Hover(frame)
 local enter=frame:GetScript('OnEnter')
 assert(enter,'the frame has a hover script')
 enter(frame)
end
local function Leave(frame)
 local leave=frame:GetScript('OnLeave')
 if leave then leave(frame) end
end
-- A tooltip of a frame that is not Nexus's (the game's, another addon's).
local function Foreign(tag)
 local other=CreateFrame('Button','OtherAddonButton',UIParent)
 GameTooltip:SetOwner(other,'ANCHOR_RIGHT')
 GameTooltip:AddLine('\208\167\209\131\208\182\208\190\208\185 \209\130\208\181\208\186\209\129\209\130')
 GameTooltip:AddLine('Second line')
 GameTooltip:Show()
 local lines=TipLines()
 check(#lines==2 and lines[1].object==model.native.GameTooltipHeaderText and lines[1].own==nil
  and lines[2].object==model.native.GameTooltipText and lines[2].own==nil,
  tag..': a tooltip of another frame keeps the client font objects',lines[1] and lines[1].face)
 GameTooltip:Hide()
 TipRestored(tag..' (after another frame)')
end

local WINDOWS={'warning','welcome','checklist','coach','settings'}

-- What one session shows on the reported surfaces.
local function Observe(tag)
 local LM,L=Nexus.LayoutMetrics,Nexus.Localization
 local seen={language=(L.ActiveLanguage()),windows={},tips={}}
 local function Window(id,frame)
  check(frame~=nil,tag..': the '..id..' window exists')
  if not frame then return end
  local strings,buttons=Collect(frame)
  local entry={strings={},buttons={},frame=frame}
  for index,fontString in ipairs(strings) do
   entry.strings[index]={face=Face(fontString),size=Size(fontString),own=rawget(fontString,'_fontPath'),
    text=fontString:GetText(),widget=fontString}
  end
  for index,button in ipairs(buttons) do
   local states={}
   for _,state in ipairs(STATES) do
    local font=button['Get'..state..'FontObject'](button)
    states[state]=font and {object=font,face=Face(font),size=Size(font),name=font:GetName()} or nil
   end
   entry.buttons[index]=states
  end
  seen.windows[id]=entry
 end
 -- The minimap button's tooltip, before any window was built.
 seen.hookedEarly=GameTooltip.SetOwner~=tipSetOwner
 local minimap=assert(NexusMinimapButton,tag..': the minimap button')
 Hover(minimap)
 seen.tips.minimap=TipLines()
 Leave(minimap)
 TipRestored(tag..' (minimap)')
 -- The first-launch Saved Build warning, as the first open asks it.
 if not NexusOverwriteWarning then
  check(Nexus.OverwriteWarning.EnsureOnboarding()=='pending',tag..': fixture: the first-launch warning asks')
 end
 check(NexusOverwriteWarning and NexusOverwriteWarning:IsShown(),tag..': fixture: the first-launch warning is open')
 Window('warning',NexusOverwriteWarning)
 model.H.AcknowledgeOverwriteWarnings()
 -- The onboarding windows after it.
 Nexus.QuickStart.ShowSetup()
 Window('welcome',NexusQuickStart)
 Nexus.QuickStart.ShowChecklist()
 Window('checklist',NexusSetupChecklist)
 if Nexus.QuickStart.HideChecklist then Nexus.QuickStart.HideChecklist() end
 Nexus.GuidedSetupUI.Show()
 Window('coach',NexusGuidedSetup)
 Nexus.GuidedSetupUI.Hide()
 -- Options > Language.
 seen.hookedBeforeLanguage=GameTooltip.SetOwner~=tipSetOwner
 Nexus.SettingsWindow.Show('language')
 Window('settings',NexusSettingsWindow)
 -- The row slots of the Language page: the Russian row and another one.
 local rows=Nexus.SettingsWindow.Rows('language')
 local russianIndex,otherIndex
 for index,row in ipairs(rows) do
  if row.text:find('\208\160\209\131\209\129\209\129\208\186\208\184\208\185',1,true) and not russianIndex then russianIndex=index end
  if row.text:find('Fran',1,true) and not otherIndex then otherIndex=index end
 end
 check(russianIndex and otherIndex,tag..': fixture: the Language page lists Russian and French')
 seen.russianRowText=russianIndex and rows[russianIndex].text
 -- Find the shown slot of a row by its label text, paging as a player does.
 local function Slot(index)
  if not index then return nil end
  local text=rows[index].text
  for _=1,12 do
   for _,entry in ipairs(seen.windows.settings.strings) do
    local widget=entry.widget
    local parent=widget.parent
    if parent and rawget(parent,'_nexusFullLabel')==widget and parent:IsShown()
     and tostring(widget:GetText()):find(text,1,true) then return parent,widget end
   end
   -- Next page (the Next button's click), then look again.
   local turned=false
   for _,child in ipairs(NexusSettingsWindow.children) do
    if child.GetText and child:GetText()==L.Text('settings.button.next') and child:IsEnabled() then
     child:Click();turned=true;break
    end
   end
   if not turned then break end
  end
  return nil
 end
 Nexus.SettingsWindow.Select('language')
 local button,label=Slot(russianIndex)
 check(button~=nil,tag..': the Russian row is shown on the Language page')
 if button then
  seen.russianRow={face=Face(label),size=Size(label),text=label:GetText()}
  Hover(button)
  seen.tips.russianRow=TipLines()
  Leave(button)
  TipRestored(tag..' (Russian row)')
  -- The slot then shows another category's row.
  Nexus.SettingsWindow.Select('support')
  seen.slotAfter={face=Face(label),object=label:GetFontObject(),own=rawget(label,'_fontPath')}
  Hover(button)
  seen.tips.otherRow=TipLines()
  Leave(button)
 end
 Nexus.SettingsWindow.Select('language')
 local other,otherLabel=Slot(otherIndex)
 check(other~=nil,tag..': the French row is shown on the Language page')
 if other then seen.frenchRow={face=Face(otherLabel),object=otherLabel:GetFontObject(),own=rawget(otherLabel,'_fontPath')} end
 Nexus.SettingsWindow.Hide()
 -- A tooltip that passes from a Nexus frame to another frame without a hide.
 Hover(minimap)
 Foreign(tag)
 seen.copies=0
 for name in pairs(_G) do
  if type(name)=='string' and name:find('^NexusFace') then seen.copies=seen.copies+1 end
 end
 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 check(STANDARD_TEXT_FONT==CLIENT_FACE,tag..': STANDARD_TEXT_FONT is as it was',STANDARD_TEXT_FONT)
 for name,size in pairs(NATIVE_SIZES) do
  local font=model.native[name]
  check(_G[name]==font and font._fontPath==CLIENT_FACE and font._fontSize==size and font._fontObject==nil,
   tag..': the client font '..name..' is untouched')
 end
 return seen
end

local function Boot(language)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 db.overwriteWarnings=nil -- a first launch: the warning asks
 F.Boot(db,Install)
end
local function Reload()
 NexusDB.overwriteWarnings=nil
 F.Reload(Install)
end

-- A session in the client's own face: only the Russian row of the Language
-- page, and its hover text, are in the bundled face.
local function ClientFace(tag,seen,language)
 check(seen.language==language,tag..': the session language',seen.language)
 for _,id in ipairs(WINDOWS) do
  local window=seen.windows[id]
  if window then
   check(#window.strings>=3,tag..': fixture: the '..id..' window has labels',#window.strings)
   for index,entry in ipairs(window.strings) do
    if entry.own~=nil or entry.face~=CLIENT_FACE then
     check(false,tag..': '..id..' label '..index..' keeps the client template face',tostring(entry.text));break
    end
   end
   for index,states in ipairs(window.buttons) do
    for _,state in ipairs(STATES) do
     if states[state] and not rawget(states[state].object,'_native') then
      check(false,tag..': '..id..' button '..index..' keeps the client '..state..' font object',states[state].name);break
     end
    end
   end
  end
 end
 check(seen.copies==0,tag..': no font copy is made',seen.copies)
 check(not seen.hookedEarly and not seen.hookedBeforeLanguage,
  tag..': the shared tooltip is not hooked before the Language page shows the Russian row')
 local tip=seen.tips.minimap
 check(#tip>=3 and tip[1].object==model.native.GameTooltipHeaderText and tip[1].own==nil
  and tip[2].object==model.native.GameTooltipText and tip[2].own==nil,
  tag..': the minimap tooltip is in the client font objects')
 check(type(seen.russianRowText)=='string' and seen.russianRowText:find('\208\160\209\131\209\129\209\129\208\186\208\184\208\185',1,true),
  tag..': fixture: the Russian row names the language in Cyrillic',seen.russianRowText)
 check(seen.russianRow and seen.russianRow.face==BUNDLED and seen.russianRow.size==12,
  tag..': the Russian row of the Language page is in the bundled face at its size',
  seen.russianRow and (tostring(seen.russianRow.face)..' '..tostring(seen.russianRow.size)))
 tip=seen.tips.russianRow or {}
 check(#tip>=1 and tip[1].face==BUNDLED and tip[1].size==14 and tostring(tip[1].text):find('[\208\209]'),
  tag..': the Russian row\'s hover text is in the bundled face at its size',tip[1] and tip[1].face)
 check(seen.slotAfter and seen.slotAfter.object==model.native.GameFontNormal and seen.slotAfter.own==nil,
  tag..': the slot has its client font object back for another row',seen.slotAfter and seen.slotAfter.face)
 tip=seen.tips.otherRow or {}
 check(#tip>=1 and tip[1].object==model.native.GameTooltipHeaderText and tip[1].own==nil,
  tag..': another row\'s hover text is in the client font objects')
 check(seen.frenchRow and seen.frenchRow.object==model.native.GameFontNormal and seen.frenchRow.own==nil,
  tag..': another language row keeps the client font object')
end

-- A Russian session against the English one.
local function Russian(tag,seen,english)
 check(seen.language=='ruRU',tag..': the session language',seen.language)
 for _,id in ipairs(WINDOWS) do
  local window,before=seen.windows[id],english.windows[id]
  if window and before then
   check(#window.strings==#before.strings and #window.buttons==#before.buttons,
    tag..': the '..id..' window has the widgets of the English session',#window.strings..' / '..#before.strings)
   local cyrillic=false
   for index,entry in ipairs(window.strings) do
    if tostring(entry.text):find('[\208\209]') then cyrillic=true end
    local was=before.strings[index]
    if entry.face~=BUNDLED or not was or entry.size~=was.size then
     check(false,tag..': '..id..' label '..index..' is in the bundled face at its own size',
      tostring(entry.text)..' | '..tostring(entry.face)..' '..tostring(entry.size)..' / '..tostring(was and was.size));break
    end
   end
   check(cyrillic,tag..': fixture: the '..id..' window shows Russian text')
   local wrong
   for index,states in ipairs(window.buttons) do
    for _,state in ipairs(STATES) do
     local held,was=states[state],before.buttons[index] and before.buttons[index][state]
     if held and not wrong and (held.face~=BUNDLED or not was or held.size~=was.size
      or held.name~='NexusFace'..tostring(was.name)) then
      wrong=index..' '..state..': '..tostring(held.name)..' '..tostring(held.face)
     end
    end
   end
   check(not wrong,tag..': every '..id..' button state font is a bundled-face copy of the client object it had',wrong)
  end
 end
 for _,name in ipairs({'minimap','russianRow','otherRow'}) do
  local tip,before=seen.tips[name] or {},english.tips[name] or {}
  check(#tip>=1 and #tip==#before,tag..': the '..name..' tooltip has the lines of the English session',#tip..' / '..#before)
  for index,line in ipairs(tip) do
   local size=index==1 and 14 or 12
   if line.face~=BUNDLED or line.size~=size then
    check(false,tag..': '..name..' tooltip line '..index..' is in the bundled face at its own size',
     tostring(line.face)..' '..tostring(line.size));break
   end
  end
 end
 local summary=(seen.tips.minimap or {})[2]
 check(summary and tostring(summary.text):find('[\208\209]'),tag..': fixture: the minimap tooltip shows Russian text')
 check(seen.russianRow and seen.russianRow.face==BUNDLED,tag..': the Russian row is in the bundled face')
 check(seen.frenchRow and seen.frenchRow.face==BUNDLED,tag..': every row is in the session face')
end

-- 1. English.
Boot(nil)
local english=Observe('english')
ClientFace('english',english,'enUS')

-- 2. Russian, and again after a reload.
Boot('ruRU')
Russian('russian',Observe('russian'),english)
Reload()
Russian('russian reload',Observe('russian reload'),english)

-- 3. Back to English: the client face again.
NexusDB.settings.uiLanguage='enUS'
Reload()
ClientFace('english after russian',Observe('english after russian'),'enUS')

-- 4. Another translated language keeps the client face.
Boot('frFR')
ClientFace('french',Observe('french'),'frFR')

-- 5. The cramped "+ New Wishlist" button of the editor: the shorter Russian
-- label, no wider in the bundled face than the room the 112-wide button
-- leaves its text at the template's size 12 (the client pads a panel
-- button's text by 5 on each side: an assumption of this measure, as the
-- hinting and rounding are the client's). The journal's 150-wide button
-- keeps the long label.
do
 Boot('ruRU')
 local L=Nexus.Localization
 local short=L.Text('editor.button.new_wishlist')
 check(short=='\208\157\208\190\208\178\209\139\208\185 \208\178\208\184\209\136\208\187\208\184\209\129\209\130',
  'the editor\'s New Wishlist button has the shorter Russian label',short)
 check(L.Text('journal.button.new_wishlist')
  =='\208\157\208\190\208\178\209\139\208\185 \209\129\208\191\208\184\209\129\208\190\208\186 \208\182\208\181\208\187\208\176\208\189\208\184\208\185',
  'the journal\'s New Wishlist button keeps its Russian label',L.Text('journal.button.new_wishlist'))
 local file=assert(io.open('third_party/PTSans/PT_Sans-Web-Regular.ttf','rb'))
 local data=file:read('*a');file:close()
 local function u16(at) local a,b=data:byte(at+1,at+2);return a*256+b end
 local function u32(at) return u16(at)*65536+u16(at+2) end
 local tables={}
 for index=0,u16(4)-1 do local at=12+16*index;tables[data:sub(at+1,at+4)]=u32(at+8) end
 local metrics,hmtx,unitsPerEm=u16(tables.hhea+34),tables.hmtx,u16(tables.head+18)
 local map,cmap={},tables.cmap
 for index=0,u16(cmap+2)-1 do
  local record=cmap+4+8*index
  local at=cmap+u32(record+4)
  if u16(record)==3 and u16(at)==4 then
   local count=u16(at+6)/2
   local ends,starts,deltas,ranges=at+14,at+16+2*count,at+16+4*count,at+16+6*count
   for segment=0,count-1 do
    local first,last=u16(starts+2*segment),u16(ends+2*segment)
    local delta,range=u16(deltas+2*segment),u16(ranges+2*segment)
    for code=first,math.min(last,65534) do
     local glyph
     if range==0 then glyph=(code+delta)%65536
     else
      glyph=u16(ranges+2*segment+range+2*(code-first))
      if glyph~=0 then glyph=(glyph+delta)%65536 end
     end
     if glyph~=0 then map[code]=glyph end
    end
   end
  end
 end
 local function Width(text,size)
  local total,at=0,1
  while at<=#text do
   local a=text:byte(at)
   local code,step
   if a<128 then code,step=a,1 else code,step=(a-192)*64+(text:byte(at+1)-128),2 end
   local glyph=map[code]
   if not glyph then return nil end
   total=total+u16(hmtx+4*math.min(glyph,metrics-1))
   at=at+step
  end
  return total*size/unitsPerEm
 end
 local shown=Width('+ '..short,12)
 local former=Width('+ \208\157\208\190\208\178\209\139\208\185 \209\129\208\191\208\184\209\129\208\190\208\186 \208\182\208\181\208\187\208\176\208\189\208\184\208\185',12)
 check(shown and shown<=112-10,'the shorter label fits the 112-wide button in the bundled face',shown)
 check(former and former>112-10,'control: the former label did not fit the 112-wide button',former)
end

if #failures>0 then
 io.stderr:write('russian_surface_faces: '..#failures..' failure(s)\n - '..table.concat(failures,'\n - ')..'\n')
 os.exit(1)
end
print('russian_surface_faces: ok')
