-- Nexus: tests/prototype/reference_face_after_activation.lua
-- Native QA of test.9131 and test.9132 (Ebonhold 3.3.5a, Russian, without
-- ElvUI): the Reference window's Orbs page body and topic text showed
-- question marks; with ElvUI the page was readable. Repro on a Latin client:
-- open Reference > Orbs (/run Nexus.Help.OpenReference("orbs")) while the
-- session language is still English (start-up has not set the saved Russian
-- language yet), then open it again once Russian is active.
--
-- TRACE at ef39a6aa. ui/Help.lua gives the window the session face once, in
-- ensure() when it is built, and each new part when it is made (NewPart). A
-- window built before the language is set has no face to take; every later
-- open reuses those parts with Russian text in the client's Latin face.
--
-- SETUP: real TOC boots (format5_support) with the synthetic font model of
-- russian_session_face.lua, in two modes: the client's own Latin face, and
-- an ElvUI-like client whose font objects use another face at size 12. The
-- early opens run at the end of the TOC load, before ADDON_LOADED sets the
-- saved Russian language (checked).
-- EXPECT (fails at ef39a6aa): in both modes, Reference > Orbs opened early
-- and opened again after the language is set shows every body part (the
-- short article the topic opens as, and the page's complete text once Show
-- details is clicked) and the topic heading and action label in the bundled
-- face, in Russian, at the sizes and
-- wrapped heights of a session that opened it only after the language was
-- set; the Orb window opened early and left open shows its Russian lines in
-- the bundled face from its next refresh (on 9131 and 9132 alike it kept
-- the client face until it was opened again).
-- GUARD: the Orb window opened early and opened again is in the bundled face
-- (as at 9132); opening Reference again without a change, and later Orb
-- refresh ticks, set no font (the face is given once per face); an English
-- session reads and changes nothing; no client font object is set.
-- Also: Reference opened early and left open shows the next page the player
-- opens in it (a tab) in the bundled face.
-- Wrapping: offline, Reference's part heights are the larger of the reading
-- and LayoutMetrics' conservative row model, which does not depend on the
-- face, so equal heights here show the same layout path as a late open, not
-- face-specific wrapping (the settled layout is kept only for the same
-- per-part fonts: Help.lua KeepLayout). Real wrapping is native evidence.
-- Synthetic; no game client: glyphs, real wrapping and the client's own
-- font rendering are native evidence (pending).
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local ELVUI_FACE='Interface\\AddOns\\ElvUI\\Media\\Fonts\\PT_Sans_Narrow.ttf'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
local CLIENT_SIZES={GameFontNormal=12,GameFontHighlight=12,GameFontDisable=12,
 GameFontNormalSmall=10,GameFontHighlightSmall=10,GameFontDisableSmall=10,
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16,ChatFontNormal=14,
 GameTooltipHeaderText=14,GameTooltipText=12}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model,mode

local function Install()
 model={nativeSets=0,native={},fontSets=0}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name=='ChatFontNormal' or name:find('^GameTooltip') or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont') then
   stale[#stale+1]=name
  end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 for _,name in ipairs({'NexusHelpWindow','NexusOrbPanel','NexusOrbRunLog','NexusGuidedSetup'}) do _G[name]=nil end
 local face=mode=='elvui' and ELVUI_FACE or CLIENT_FACE
 STANDARD_TEXT_FONT=face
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
  if self.kind=='FontString' then model.fontSets=model.fontSets+1 end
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
  return face,12,''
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
 -- Wrapped height by the face's width: the bundled face is narrower than the
 -- client's (as the real fonts are), so a part measured in the wrong face
 -- wraps to another height.
 m.GetStringHeight=function(self)
  local text=tostring(rawget(self,'text') or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
  if text=='' then return 0 end
  local path,size=m.GetFont(self)
  local char=(tonumber(size) or 12)*(path==BUNDLED and 0.45 or 0.55)
  local width=tonumber(rawget(self,'width')) or 0
  local chars=#(text:gsub('[\128-\191]',''))
  local per=width>0 and math.max(1,math.floor(width/char)) or chars
  return math.max(1,math.ceil(chars/per))*((tonumber(size) or 12)+2)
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
 for name,size in pairs(CLIENT_SIZES) do
  local font=createFrame('Font',name)
  -- ElvUI sets the client's font objects to its own face at size 12 (the
  -- larger ones keep their size).
  font._fontPath,font._fontSize,font._fontFlags=face,(mode=='elvui' and size<12) and 12 or size,''
  font._native=true
  model.native[name]=font
 end
end

local function LastTocLine()
 local last
 for line in io.lines('Nexus.toc') do
  line=line:gsub('\r','')
  if line~='' and not line:match('^#') then last=line end
 end
 return last
end

local function Boot(language,early)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.fileHooks=early and {[LastTocLine()]=early} or nil
 local H=F.Boot(db,Install)
 F.fileHooks=nil
 return H
end

-- What the Reference window shows: each shown body part, the topic heading
-- and the label before its action. A topic opens as its short article;
-- `details` clicks Show details first (the player's click), so the parts are
-- the short article and then the page's complete text.
local function Reference(details)
 local w=assert(NexusHelpWindow,'the Reference window')
 if details and not w.detailsOpen then w.details:GetScript('OnClick')(w.details,'LeftButton') end
 local out={parts={},topic={}}
 for i,part in ipairs(w.parts or {}) do
  local text=part:GetText() or ''
  if part:IsShown() and text~='' then
   local path,size=part:GetFont()
   out.parts[#out.parts+1]={i=i,text=text,face=path,size=size,height=part:GetHeight()}
  end
 end
 for _,key in ipairs({'topicTitle','inGame'}) do
  local fs=w[key]
  if fs and (fs:GetText() or '')~='' then
   local path,size=fs:GetFont()
   out.topic[key]={text=fs:GetText(),face=path,size=size,height=fs:GetHeight()}
  end
 end
 return out
end
local function Cyrillic(text) return tostring(text or ''):find('[\208\209][\128-\191]')~=nil end

local ORB_LINES={'plan','status','targets'}
local function OrbFaces()
 local o=assert(NexusOrbPanel,'the Orb window')
 local out={}
 for _,key in ipairs(ORB_LINES) do
  local fs=o[key]
  if fs then local path=fs:GetFont();out[key]={face=path,text=fs:GetText() or ''} end
 end
 return out
end

for _,m in ipairs({'client','elvui'}) do
 mode=m
 -- Control: a Russian session that opens Reference > Orbs only after the
 -- language is set.
 Boot('ruRU')
 Nexus.Help.OpenReference('orbs')
 local short=Reference()
 local control=Reference(true)
 Nexus.Help.Hide()
 check(#short.parts>=1 and #control.parts>=#short.parts+3,
  m..': fixture: the Orbs page shows its short article, then its complete text in parts',#short.parts..' / '..#control.parts)

 -- Early: opened while the language is still English, then again after.
 local early
 Boot('ruRU',function()
  early={initialized=select(2,Nexus.Localization.ActiveLanguage())}
  pcall(Nexus.Help.OpenReference,'orbs')
  early.reference=NexusHelpWindow and NexusHelpWindow:IsShown() and true or false
  pcall(Nexus.OrbPanel.Show)
  early.orb=NexusOrbPanel and NexusOrbPanel:IsShown() and true or false
  if NexusHelpWindow then NexusHelpWindow:Hide() end
  if NexusOrbPanel then NexusOrbPanel:Hide() end
 end)
 check(early and not early.initialized and early.reference and early.orb,
  m..': fixture: Reference and the Orb window opened before the language was set',
  early and (tostring(early.initialized)..' '..tostring(early.reference)..' '..tostring(early.orb)))
 check(Nexus.Localization.ActiveLanguage()=='ruRU',m..': the saved Russian language is active afterwards')
 Nexus.Help.OpenReference('orbs')
 local brief=Reference()
 check(#brief.parts==#short.parts,m..': the reopened page opens as the short article of the control',#brief.parts..' / '..#short.parts)
 for n,part in ipairs(brief.parts) do
  local want=short.parts[n]
  check(part.face==BUNDLED and Cyrillic(part.text) and want and part.text==want.text and part.size==want.size and part.height==want.height,
   m..': reopened short part '..part.i..' is the control\'s, Russian in the bundled face',tostring(part.face))
 end
 local again=Reference(true)
 check(#again.parts==#control.parts,m..': the reopened page shows the parts of the control',#again.parts..' / '..#control.parts)
 for n,part in ipairs(again.parts) do
  local want=control.parts[n]
  if not check(part.face==BUNDLED and Cyrillic(part.text),m..': reopened part '..part.i..' is Russian in the bundled face',tostring(part.face)) then break end
  if not check(want and part.text==want.text and part.size==want.size and part.height==want.height,
   m..': reopened part '..part.i..' has the control\'s text, size and wrapped height',
   want and (tostring(part.height)..' / '..tostring(want.height)..', size '..tostring(part.size)..' / '..tostring(want.size))) then break end
 end
 -- The label before the action is window chrome: like the list labels it
 -- gets its words once, when the window is built (here before the language
 -- was set), so only its face and height are the control's; the heading is
 -- written on every render.
 for key,want in pairs(control.topic) do
  local got=again.topic[key]
  check(got and got.face==BUNDLED and got.height==want.height
   and Cyrillic(got.text)==Cyrillic(want.text) and got.text==want.text,
   m..': the reopened topic '..key..' has the control text in the bundled face, wrapped as the control',got and (tostring(got.face)..' h='..tostring(got.height)..'/'..tostring(want.height)))
 end
 -- Opening it again without a change sets no font.
 Nexus.Help.Hide()
 local sets=model.fontSets
 Nexus.Help.OpenReference('orbs')
 check(model.fontSets==sets,m..': opening it again without a change sets no font',model.fontSets-sets)
 Nexus.Help.Hide()
 -- The Orb window opened early, then again.
 Nexus.OrbPanel.Show()
 for key,line in pairs(OrbFaces()) do
  check(line.face==BUNDLED,m..': the reopened Orb window '..key..' line is in the bundled face',line.face)
 end
 NexusOrbPanel:Hide()
 check(model.nativeSets==0,m..': no client font object is set',model.nativeSets)

 -- Reference opened early and left open while the language is set: the next
 -- page the player opens in it (a tab) is in the bundled face.
 local open
 Boot('ruRU',function()
  pcall(Nexus.Help.OpenReference,'orbs')
  open={initialized=select(2,Nexus.Localization.ActiveLanguage()),shown=NexusHelpWindow and NexusHelpWindow:IsShown()}
 end)
 check(open and not open.initialized and open.shown,m..': fixture: Reference opened early and stays open')
 local w=NexusHelpWindow
 local tab=w and type(w.tabs)=='table' and w.tabs[2]
 if check(tab and tab:GetScript('OnClick'),m..': fixture: Reference has a second page tab') then
  tab:GetScript('OnClick')(tab,'LeftButton')
  local page=Reference(true)
  check(#page.parts>=2,m..': fixture: the page opened by the tab shows its short article and its complete text',#page.parts)
  local russian=0
  for _,part in ipairs(page.parts) do
   if Cyrillic(part.text) then russian=russian+1 end
   if not check(part.face==BUNDLED,m..': Reference left open, then a tab: part '..part.i..' is in the bundled face',part.face) then break end
  end
  for key,got in pairs(page.topic) do
   check(got.face==BUNDLED,m..': Reference left open, then a tab: the topic '..key..' is in the bundled face',got.face)
  end
  check(russian>=1,m..': fixture: the page opened by the tab is Russian',russian)
 end
 if w then w:Hide() end

 -- The Orb window opened early and left open while the language is set: its
 -- next refresh shows Russian text, in the bundled face.
 local kept
 Boot('ruRU',function()
  pcall(Nexus.OrbPanel.Show)
  kept={initialized=select(2,Nexus.Localization.ActiveLanguage()),shown=NexusOrbPanel and NexusOrbPanel:IsShown()}
 end)
 check(kept and not kept.initialized and kept.shown,m..': fixture: the Orb window opened early and stays open')
 Nexus.OrbPanel.Refresh()
 local russian=0
 for key,line in pairs(OrbFaces()) do
  if Cyrillic(line.text) then russian=russian+1 end
  check(line.face==BUNDLED,m..': the Orb window left open shows its '..key..' line in the bundled face after its next refresh',line.face)
 end
 check(russian>=2,m..': fixture: the Orb window left open shows Russian text after its next refresh',russian)
 local sets=model.fontSets
 Nexus.OrbPanel.Refresh();Nexus.OrbPanel.Refresh()
 check(model.fontSets==sets,m..': later refresh ticks set no font',model.fontSets-sets)
 NexusOrbPanel:Hide()
end

-- English: nothing read or changed.
mode='client'
Boot(nil,function() pcall(Nexus.Help.OpenReference,'orbs');if NexusHelpWindow then NexusHelpWindow:Hide() end end)
Nexus.Help.OpenReference('orbs')
local english=Reference(true)
for _,part in ipairs(english.parts) do
 if not check(part.face==CLIENT_FACE,'english: part '..part.i..' keeps the client face',part.face) then break end
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('reference_face_after_activation: '..#failures..' failure(s)')
end
print('reference_face_after_activation: ok')
