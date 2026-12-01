-- Nexus: tests/prototype/session_face_orb_journal.lua
-- Russian and Polish glyphs in the Orb window and the Journal's Wishlist
-- strip (native 3.3.5a test of 9127 without another UI addon: question marks
-- and wrong diacritics there; applying LayoutMetrics.ApplySessionFace by hand
-- to NexusOrbPanel and NexusLoadoutAssociationPanel restored the glyphs at
-- once).
--
-- TRACE at 867cdeb. ui/OrbPanel.lua builds the Orb window's run page, its
-- history page (ensureLog, made on first open) and the copy view
-- (ensureCopyView, made on first Copy report) from GameFontHighlightSmall /
-- GameFontNormal labels and UIPanelButtonTemplate buttons; ui/JournalTab.lua
-- builds the association strip on the Journal (EnsureAssociationPanel) and
-- its Wishlist picker (title, rows, the empty row and the Unassign row, each
-- made when first needed) the same way. Neither file gives any of them the
-- session face, so a Russian or Polish session draws them in the client's
-- Latin face.
--
-- SETUP: real TOC boots (format5_support) over the synthetic client font
-- model of russian_session_face.lua / russian_workspace_faces.lua; a Journal
-- frame of the game's name; the picker opened first with no live Wishlist
-- (its empty row), then with two, one assigned (rows and the Unassign row).
-- EXPECT (fails at 867cdeb): in a Russian and in a Polish session every label
-- of the Orb window's run page, history page and copy view, of the Journal
-- strip and of its picker is in the bundled face at the size it has in an
-- English session, and every template button there holds for its normal,
-- highlight and disabled state a bundled-face copy of the client object it
-- had; that holds for picker rows made at a later open too.
-- GUARD: an English and a French session read and change nothing there (the
-- client face on every label, the client's objects on every button, no copy
-- made); no client font object is set and STANDARD_TEXT_FONT is as it was in
-- every session; no widget is added or removed by the pass.
-- Synthetic; no game client: glyphs, fit and the Polish editor's clipping are
-- native evidence this does not give.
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
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16,
 ChatFontNormal=14}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local WINDOWS={'NexusOrbPanel','NexusOrbRunLog','NexusOrbHistoryCopy','NexusOrbHistoryTechnical',
 'NexusOrbHistoryCopyScroll','NexusOrbHistoryDetailScroll','NexusLoadoutAssociationPanel',
 'NexusActiveWishlistSelector','NexusAssociatedWishlistDesignButton','NexusWishlistOnlyPicker',
 'NexusLoadoutAssociationScanner','ProjectEbonholdEchoJournal','NexusEditorFrame'}
local model

local function Install()
 model={nativeSets=0,native={}}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameFont')
   or name=='ChatFontNormal' or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont') then
   stale[#stale+1]=name
  end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 for _,name in ipairs(WINDOWS) do _G[name]=nil end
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
-- 'client': the client objects the template gave; 'bundled': bundled-face
-- copies of client objects at their sizes; else 'other'.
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

-- One part as it is shown: each label's face and size, each button's fonts.
local function Read(root)
 local strings,buttons=Collect(root)
 local seen={strings={},buttons={}}
 for index,fontString in ipairs(strings) do
  seen.strings[index]={face=Face(fontString),size=Size(fontString)}
 end
 for index,button in ipairs(buttons) do seen.buttons[index]=ButtonFonts(button) end
 return seen
end

local function ButtonNamed(root,text)
 local _,buttons=Collect(root)
 for _,button in ipairs(buttons) do if button:GetText()==text then return button end end
end

local function Copies()
 local n=0
 for name in pairs(_G) do if type(name)=='string' and name:find('^NexusFace') then n=n+1 end end
 return n
end

-- Two live Wishlists; the active Saved Build is assigned the second.
local function Wishlists(H)
 local rows=H.perks.serverBuildSlots[1].echoes
 H.perks.serverBuildSlots[101]={name='Plan A',verified=false,echoes=H.Clone(rows)}
 H.perks.serverBuildSlots[102]={name='Plan B',verified=false,echoes=H.Clone(rows)}
 H.Notify();Nexus.GameAdapter.Poll()
 local A=Nexus.GameAdapter
 for _,c in ipairs(A.GetWishlistCandidates() or {}) do
  if c.name=='Plan B' then A.SetLoadoutWishlist(1,c.slot,c) end
 end
 Nexus.JournalTab.RefreshAssociations()
end

-- The parts each session shows, opened through their own entries.
local PARTS={'orb run','orb history','orb copy','journal strip','journal picker empty','journal picker','journal picker again'}
local function Observe(tag,H)
 local L=Nexus.Localization
 local out={}
 -- The Orb window: run page, then the history page and its copy view.
 Nexus.OrbPanel.Show()
 local orb=NexusOrbPanel
 if check(orb and orb:IsShown(),tag..': the Orb window opens') then
  -- (Read without the history page: it is made on its first open below.)
  out['orb run']=Read(orb)
  Nexus.OrbPanel.ShowLog()
  local log=NexusOrbRunLog
  if check(log and log:IsShown(),tag..': the Orb history page opens') then
   out['orb history']=Read(log)
   local copy=ButtonNamed(log,L.Text('orb.button.copy_report'))
   if check(copy~=nil,tag..': the history page has Copy report') then copy:Click() end
   local view=NexusOrbHistoryCopy
   if check(view and view:IsShown(),tag..': Copy report opens the copy view') then out['orb copy']=Read(view) end
  end
  orb:Hide()
 end
 -- The Journal strip and its picker.
 local journal=ProjectEbonholdEchoJournal or CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent)
 journal:Show();Nexus.JournalTab.RefreshAssociations()
 local strip=NexusLoadoutAssociationPanel
 if check(strip and strip:IsShown(),tag..': the Journal shows the Wishlist strip') then
  out['journal strip']=Read(strip)
  -- No live Wishlist yet: the picker says so on its empty row.
  NexusActiveWishlistSelector:Click()
  local picker=NexusWishlistOnlyPicker
  if check(picker and picker:IsShown() and picker.emptyRow and picker.emptyRow:IsShown(),
   tag..': fixture: with no Wishlist the picker shows its empty row') then
   out['journal picker empty']=Read(picker)
  end
  NexusActiveWishlistSelector:Click()
  Wishlists(H)
  NexusActiveWishlistSelector:Click()
  if check(picker and picker:IsShown(),tag..': the selector opens the Wishlist picker') then
   out['journal picker']=Read(picker)
   check(#out['journal picker'].strings>=3 and picker.clearRow and picker.clearRow:IsShown(),
    tag..': fixture: the picker has its title, rows and Unassign row',#out['journal picker'].strings)
   NexusActiveWishlistSelector:Click()
   -- A third live Wishlist: the next open makes another row.
   H.perks.serverBuildSlots[103]={name='Plan C',verified=false,echoes=H.Clone(H.perks.serverBuildSlots[101].echoes)}
   H.Notify();Nexus.GameAdapter.Poll()
   NexusActiveWishlistSelector:Click()
   out['journal picker again']=Read(picker)
   check(#out['journal picker again'].strings>#out['journal picker'].strings,
    tag..': fixture: a later open makes another picker row',#out['journal picker again'].strings)
   NexusActiveWishlistSelector:Click()
  end
 end
 out.copies=Copies()
 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 check(STANDARD_TEXT_FONT==CLIENT_FACE,tag..': STANDARD_TEXT_FONT is as it was',STANDARD_TEXT_FONT)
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
 local H=F.Boot(db,Install)
 -- A populated active Saved Build; its live Wishlists come later (Wishlists).
 local rows={}
 for i=1,6 do rows[i]={spellId=200000+i,stacks=1,quality=i%4} end
 H.perks.serverBuildSlots[1]={name='Main',verified=true,echoes=H.Clone(rows)}
 H.perks.serverActiveSlot=1;H.Notify();Nexus.GameAdapter.Poll()
 return H
end

-- English and French: the client face everywhere, nothing copied.
local function ClientFace(tag,seen)
 for _,part in ipairs(PARTS) do
  local read=seen[part]
  if check(read~=nil,tag..': '..part..' was read') then
   for index,s in ipairs(read.strings) do
    if s.face~=CLIENT_FACE then check(false,tag..': '..part..' label '..index..' keeps the client face',s.face);break end
   end
   for index,fonts in ipairs(read.buttons) do
    if fonts~='client' then check(false,tag..': '..part..' button '..index..' keeps the client font objects',fonts);break end
   end
  end
 end
 check(seen.copies==0,tag..': no font copy is made',seen.copies)
end

-- Russian and Polish: the bundled face, every size and widget as in English.
local function Bundled(tag,seen,english)
 local strings,buttons=0,0
 for _,part in ipairs(PARTS) do
  local read,before=seen[part],english[part]
  if check(read~=nil and before~=nil,tag..': '..part..' was read') then
   check(#read.strings==#before.strings and #read.buttons==#before.buttons,
    tag..': '..part..' has the widgets of the English session',#read.strings..'/'..#before.strings..' '..#read.buttons..'/'..#before.buttons)
   for index,s in ipairs(read.strings) do
    local b=before.strings[index]
    if s.face~=BUNDLED or not b or s.size~=b.size then
     check(false,tag..': '..part..' label '..index..' is in the bundled face at its own size',
      tostring(s.face)..' '..tostring(s.size)..' / '..tostring(b and b.size));break
    end
   end
   for index,fonts in ipairs(read.buttons) do
    if fonts~='bundled' then check(false,tag..': '..part..' button '..index..' holds bundled-face copies',fonts);break end
   end
   strings,buttons=strings+#read.strings,buttons+#read.buttons
  end
 end
 check(strings>=60 and buttons>=20,tag..': fixture: the parts have labels and template buttons',strings..' / '..buttons)
 check(seen.copies>=3,tag..': the buttons take copies of the client objects',seen.copies)
end

-- 1. English.
local H=Boot(nil)
local english=Observe('english',H)
ClientFace('english',english)

-- 2. Russian and Polish.
for _,language in ipairs({'ruRU','plPL'}) do
 H=Boot(language)
 check(Nexus.Localization.ActiveLanguage()==language,language..': the session language',Nexus.Localization.ActiveLanguage())
 Bundled(language,Observe(language,H),english)
end

-- 3. French keeps the client face.
H=Boot('frFR')
ClientFace('frFR',Observe('frFR',H))

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('session_face_orb_journal: '..#failures..' failure(s)')
end
print('session_face_orb_journal: ok')
