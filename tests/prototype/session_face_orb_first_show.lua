-- Nexus: tests/prototype/session_face_orb_first_show.lua
-- Polish main Orb window on test.9128-431c907a (native, no ElvUI, Legacy):
-- after choosing Polish and /reload, the Orb window's Wishlist line
-- ("Przypisana lista życzeń: brak", frame.plan) was still drawn in
-- Fonts\FRIZQT__.TTF when the window was opened. Calling
-- LayoutMetrics.ApplySessionFace(NexusOrbPanel) on the open window in the
-- same session gave it the bundled PT Sans, and it kept it across hide and
-- reopen. Template buttons, which take bundled-face copies of their font
-- objects, were not reported wrong.
--
-- TRACE at 431c907a (ui/OrbPanel.lua). The window takes the session face
-- once, at the end of ensure(), while it has never been shown, and its run
-- page's text lines (frame.plan among them) are still empty. A font string
-- keeps that face only through SetFont on itself. Nothing in Nexus sets
-- frame.plan's font afterwards (no SetFontObject, no font walk, no Theme
-- font call), and every route that builds the window is a player's click,
-- after the session language is active. The client is recorded (native QA
-- test.163037, ui/Panel.lua "First-show widths") to treat the text of a
-- frame that has never been shown differently once it is first shown; why
-- it does is not known. The native result above is what such a reset
-- gives: a SetFont made before the first Show is gone after it, and one
-- made on the shown window stays.
-- Second route covered: a window built before the session language is
-- active (no face then) gets none later, because the pass ran only once.
--
-- SETUP: real TOC boots (format5_support) over the synthetic font model of
-- russian_session_face.lua, plus one modelled client rule: the SetFont a
-- font string took while its window had never been shown is dropped at that
-- window's first Show (it follows its font object again). This models the
-- native observation; it is not proof of the client's mechanism.
-- EXPECT (fails at 431c907a): in a Polish and a Russian session, opening
-- the Orb window leaves frame.plan, with the session's text, and every other
-- run-page label in the bundled face at its own size, and the history page's
-- labels too; after hiding and opening it again they still are; a window
-- built before the session language was active is in the bundled face once
-- it is opened in that session.
-- GUARD: English and French read and change nothing (the client face, no
-- font copy); no client font object is set; no font is set on a refresh
-- tick of the open window.
-- Synthetic; no game client: the client's own rule and glyphs are native
-- evidence this does not give.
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
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16,ChatFontNormal=14}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model

-- Whether the frame or one of its ancestors has ever been shown.
local function EverShown(region)
 local node,guard=region,0
 while type(node)=='table' and guard<32 do
  if rawget(node,'_everShown') then return true end
  node=rawget(node,'parent');guard=guard+1
 end
 return false
end

local function Install()
 model={nativeSets=0,native={},instanceSets=0,dropped=0,setLog={}}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name=='ChatFontNormal' or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont') then
   stale[#stale+1]=name
  end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 for _,name in ipairs({'NexusOrbPanel','NexusOrbRunLog','NexusOrbHistoryCopy','NexusOrbHistoryTechnical',
  'NexusOrbHistoryCopyScroll','NexusOrbHistoryDetailScroll'}) do _G[name]=nil end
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
  if self.kind=='FontString' then
   model.instanceSets=model.instanceSets+1
   model.setLog[#model.setLog+1]=self
   -- What it followed before, and whether its window had been shown.
   if rawget(self,'_fontObject') then self._inherited=self._fontObject end
   self._setUnshown=not EverShown(self)
  end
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
 -- The modelled client rule: at a frame's first Show, a font string under
 -- it that took SetFont while it had never been shown follows its font
 -- object again.
 local show=m.Show
 m.Show=function(self,...)
  if not rawget(self,'_everShown') and self.kind~='FontString' and self.kind~='Texture' then
   local function Walk(widget)
    for _,region in ipairs(widget.regions or {}) do
     if region.kind=='FontString' and rawget(region,'_setUnshown') and rawget(region,'_fontPath') then
      region._fontPath,region._fontSize,region._fontFlags=nil,nil,nil
      region._fontObject=rawget(region,'_inherited')
      region._setUnshown=nil
      model.dropped=model.dropped+1
     end
    end
    for _,child in ipairs(widget.children or {}) do if not rawget(child,'_everShown') then Walk(child) end end
   end
   Walk(self)
   self._everShown=true
  end
  return show(self,...)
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
local function Strings(root)
 local out,seen={},{}
 local function Walk(widget)
  if seen[widget] then return end
  seen[widget]=true
  if widget.kind=='FontString' then out[#out+1]=widget end
  for _,region in ipairs(widget.regions or {}) do Walk(region) end
  for _,child in ipairs(widget.children or {}) do Walk(child) end
 end
 Walk(root)
 return out
end
local function Copies()
 local n=0
 for name in pairs(_G) do if type(name)=='string' and name:find('^NexusFace') then n=n+1 end end
 return n
end

-- Every font string under `root`: the expected face, sizes as `sizes` (when given).
local function AllIn(tag,root,face,sizes)
 local list=Strings(root)
 check(#list>=10,tag..': fixture: labels found',#list)
 for index,fs in ipairs(list) do
  if Face(fs)~=face or (sizes and sizes[index]~=Size(fs)) then
   check(false,tag..': label '..index..' is in '..(face==BUNDLED and 'the bundled' or 'the client')..' face at its own size',
    tostring(Face(fs))..' '..tostring(Size(fs))..' / '..tostring(sizes and sizes[index]));break
  end
 end
 local sizesNow={}
 for index,fs in ipairs(list) do sizesNow[index]=Size(fs) end
 return sizesNow
end

local function Boot(language,hooks)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.fileHooks=hooks
 local H=F.Boot(db,Install)
 F.fileHooks=nil
 return H
end

-- How many font strings under `root` took SetFont since log entry `from`.
local function SetsUnder(root,from)
 local n=0
 for index=from+1,#model.setLog do
  local node,guard=model.setLog[index],0
  while type(node)=='table' and guard<32 do
   if node==root then n=n+1;break end
   node=rawget(node,'parent');guard=guard+1
  end
 end
 return n
end

-- One session: open, read, a refresh tick, history, hide and open again.
local function Session(tag,language,english)
 local face=(language=='plPL' or language=='ruRU') and BUNDLED or CLIENT_FACE
 local H=Boot(language)
 check(Nexus.Localization.ActiveLanguage()==(language or 'enUS'),tag..': the session language')
 Nexus.OrbPanel.Show()
 local orb=assert(NexusOrbPanel,tag..': the Orb window')
 check(model.dropped>0 or face==CLIENT_FACE,tag..': fixture: the modelled first-Show rule dropped an early face',model.dropped)
 local plan=orb.plan
 local text=plan and plan:GetText() or ''
 check(text~='' and (english==nil or text~=english.plan),tag..': fixture: the Wishlist line shows the session text',text)
 check(plan and Face(plan)==face,tag..': the Wishlist line (frame.plan) is drawn in '..(face==BUNDLED and 'the bundled' or 'the client')..' face',plan and Face(plan))
 local seen={plan=text}
 seen.run=AllIn(tag..' run page',orb,face,english and english.run)
 -- A refresh tick of the open window sets no font.
 local from=#model.setLog
 H.Advance(.3,.3)
 check(SetsUnder(orb,from)==0,tag..': a refresh tick of the open window sets no font in it',SetsUnder(orb,from))
 Nexus.OrbPanel.ShowLog()
 local log=assert(NexusOrbRunLog,tag..': the history page')
 seen.history=AllIn(tag..' history page',log,face,english and english.history)
 orb:Hide()
 Nexus.OrbPanel.Show()
 check(Face(plan)==face,tag..': the Wishlist line keeps its face after hide and reopen',Face(plan))
 AllIn(tag..' window reopened',orb,face)
 seen.copies=Copies()
 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 if face==CLIENT_FACE then check(seen.copies==0,tag..': no font copy is made',seen.copies) end
 return seen
end

local english=Session('english',nil)
Session('polish','plPL',english)
Session('russian','ruRU',english)
Session('french','frFR',english)

-- Opened on its history page first (the window is built there), then the
-- run page through its tab.
do
 Boot('plPL')
 Nexus.OrbPanel.ShowLog()
 local orb=assert(NexusOrbPanel,'history first: the Orb window')
 AllIn('history first: history page',NexusOrbRunLog,BUNDLED)
 orb.runTab:Click()
 check(orb.plan and orb.plan:IsShown() and Face(orb.plan)==BUNDLED,
  'history first: the Wishlist line is in the bundled face on the run page',orb.plan and Face(orb.plan))
end

-- The window built before the session language is active (no face then),
-- here at the end of the TOC load, before ADDON_LOADED initializes the
-- language. Opened in the Polish session, it takes the bundled face.
do
 local early
 local lines={}
 for line in io.lines('Nexus.toc') do
  line=line:gsub('\r','')
  if line~='' and not line:match('^#') then lines[#lines+1]=line end
 end
 local H=Boot('plPL',{[lines[#lines]]=function()
  local initialized=select(2,Nexus.Localization.ActiveLanguage())
  pcall(Nexus.OrbPanel.Show)
  early={initialized=initialized,built=NexusOrbPanel~=nil}
  if NexusOrbPanel then NexusOrbPanel:Hide() end
 end})
 check(early and early.built and not early.initialized,'early: fixture: the window was built before the language was active',
  early and tostring(early.built)..' '..tostring(early.initialized))
 check(Nexus.Localization.ActiveLanguage()=='plPL','early: the Polish session is active afterwards')
 Nexus.OrbPanel.Show()
 local orb=NexusOrbPanel
 check(orb and orb.plan and Face(orb.plan)==BUNDLED,'early: the Wishlist line is in the bundled face once opened',orb and orb.plan and Face(orb.plan))
 AllIn('early run page',orb,BUNDLED,english.run)
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('session_face_orb_first_show: '..#failures..' failure(s)')
end
print('session_face_orb_first_show: ok')
