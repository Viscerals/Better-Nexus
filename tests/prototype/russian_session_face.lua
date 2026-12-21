-- Russian font rendering (in-game reports on public test 9116: question
-- marks on the HUD's Options button and on Wishlist editor labels while
-- Russian chat was readable).
--
-- TRACE. The HUD's controls are drawn in Nexus-owned font objects that
-- ui/LayoutMetrics.lua builds from one file (SetFont with the client's
-- STANDARD_TEXT_FONT), so they hold whatever glyphs that one file has. The
-- Wishlist editor is drawn in the client's own font objects (GameFont*
-- templates). Both are different paths; both get the same remedy in a
-- Russian session only: the bundled PT Sans face.
--
-- SETUP: real TOC boots (format5_support) with a synthetic client font model
-- installed on the harness before any module loads: CreateFont; font objects
-- and font strings with SetFont / GetFont / SetFontObject / GetFontObject;
-- font strings that take the template they are created with; template
-- buttons that hold the client's three state font objects; the client's
-- GameFont* objects, each marked native and drawn in the client's Latin face.
-- A reload here is a fresh harness and module load over the round-tripped
-- saved data (F.Reload), not a client reload; like the client it starts with
-- no font object of the session before.
--
-- EXPECT (fails before the correction): in a Russian session every owned
-- font, the Options button's font and every label and button of the Wishlist
-- editor and its display popup resolve to the bundled face, at the size they
-- have in an English session; the bundled file is in the tree at the path the
-- addon names; the face follows a language that is initialized after the
-- fonts were first built; a reload keeps it and a reload into English drops
-- it.
-- GUARD (holds before and after): an English and a French session read and
-- change nothing: the client's face everywhere, no instance font set on an
-- editor label, the client's own objects on its buttons, no copy made. In
-- every session no client font object is set and STANDARD_TEXT_FONT is as it
-- was.
-- Synthetic; no game client. Which glyphs the 3.3.5a client draws from the
-- bundled file, and that it loads the file at all, is native evidence this
-- does not give.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail and (' ['..tostring(detail)..']') or '') end
end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
local NATIVE_SIZES={GameFontNormal=12,GameFontHighlight=12,GameFontDisable=12,
 GameFontNormalSmall=10,GameFontHighlightSmall=10,GameFontDisableSmall=10,
 GameFontNormalLarge=16,GameFontHighlightLarge=16,GameFontDisableLarge=16}
local TEMPLATE_BUTTON={Normal='GameFontNormal',Highlight='GameFontHighlight',Disabled='GameFontDisable'}
local STATES={'Normal','Highlight','Disabled'}
local model

local function Install()
 model={nativeSets=0,instanceSets=0,native={}}
 -- A client reload starts without the font objects of the session before.
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace')
   or name:find('^GameFont') or name=='NexusHudOrbMiniFont' or name=='NexusPanelAutoFont') then
   stale[#stale+1]=name
  end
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
  if self.kind=='FontString' then model.instanceSets=model.instanceSets+1 end
  self._fontPath,self._fontSize,self._fontFlags=path,tonumber(size),flags or ''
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

-- Every font string and button under a root, in creation order.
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

local OWNED={'small','normal','large','secondary','title'}
local PANEL_MODEL={
 progress={wishlistName='Synthetic Wishlist',total=79,owned=12,activeSlot=3,activeSlotName='Synthetic Build',
  missing={'Echo 1','Echo 2','Echo 3'},shed={},toLock={},unknownTomes={}},
 auto=false,level=40,character='Synthetic',assignment={state='ready',name='Synthetic Wishlist'},
}

-- What one session shows: the owned fonts, the Options button and the
-- Wishlist editor with its display popup.
local function Observe(tag)
 local LM,L=Nexus.LayoutMetrics,Nexus.Localization
 -- (Read as present: at the pin before the correction neither function
 -- exists, and the checks below then state what is missing on screen.)
 local seen={language=(L.ActiveLanguage()),face=LM.SessionFace and LM.SessionFace() or nil,owned={},strings={},buttons={}}
 for _,kind in ipairs(OWNED) do
  local font=_G[LM.FontObject(kind)]
  check(font~=nil,tag..': the owned '..kind..' font object exists')
  seen.owned[kind]=font and {face=Face(font),size=Size(font)} or {}
 end
 check(Nexus.Panel.Render(PANEL_MODEL),tag..': the main panel renders')
 local menu=NexusPanel and NexusPanel._menuBtn
 check(menu~=nil,tag..': the HUD has its Options button')
 if menu then
  seen.optionsText=menu:GetText()
  local font=menu:GetNormalFontObject()
  check(font~=nil,tag..': the Options button holds a font object')
  seen.options=font and {face=Face(font),size=Size(font),name=font:GetName()} or {}
 end
 local setsBefore=model.instanceSets
 Nexus.WishlistEditor.Show()
 local frame=assert(NexusEditorFrame,tag..': the editor frame')
 Nexus.WishlistEditor.ToggleDisplayPopup(frame)
 seen.instanceSets=model.instanceSets-setsBefore
 local strings,buttons=Collect(frame)
 check(#strings>=20 and #buttons>=10,tag..': fixture: the editor has labels and template buttons',#strings..' / '..#buttons)
 for index,fontString in ipairs(strings) do
  seen.strings[index]={face=Face(fontString),size=Size(fontString),own=rawget(fontString,'_fontPath')}
 end
 for index,button in ipairs(buttons) do
  local states={}
  for _,state in ipairs(STATES) do
   local font=button['Get'..state..'FontObject'](button)
   states[state]=font and {object=font,face=Face(font),size=Size(font),name=font:GetName()} or nil
  end
  seen.buttons[index]=states
 end
 seen.copies=0
 for name in pairs(_G) do
  if type(name)=='string' and name:find('^NexusFace') then seen.copies=seen.copies+1 end
 end
 seen.applied=LM.ApplySessionFace and LM.ApplySessionFace(frame) or 0
 -- No client font object is set and the client's face global is as it was.
 check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 check(STANDARD_TEXT_FONT==CLIENT_FACE,tag..': STANDARD_TEXT_FONT is as it was',STANDARD_TEXT_FONT)
 for name,size in pairs(NATIVE_SIZES) do
  local font=model.native[name]
  check(_G[name]==font and font._fontPath==CLIENT_FACE and font._fontSize==size and font._fontObject==nil,
   tag..': the client font '..name..' is untouched')
 end
 return seen
end

local function Boot(language,early)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.fileHooks=early and {['ui\\LayoutMetrics.lua']=early} or nil
 F.Boot(db,Install)
 F.fileHooks=nil
end

-- A session in the client's own face: nothing read into an instance, nothing
-- copied, the client's objects on the editor's buttons.
local function Untouched(tag,seen,language)
 check(seen.language==language,tag..': the session language',seen.language)
 check(seen.face==nil,tag..': no session face',seen.face)
 for _,kind in ipairs(OWNED) do
  check(seen.owned[kind].face==CLIENT_FACE,tag..': the owned '..kind..' font is the client face',seen.owned[kind].face)
 end
 check(seen.options and seen.options.face==CLIENT_FACE,tag..': the Options button is drawn in the client face',
  seen.options and seen.options.face)
 check(seen.instanceSets==0,tag..': no editor label has a font set on it',seen.instanceSets)
 for index,fontString in ipairs(seen.strings) do
  if fontString.own~=nil or fontString.face~=CLIENT_FACE then
   check(false,tag..': editor label '..index..' keeps the client template face',tostring(fontString.face));break
  end
 end
 for index,states in ipairs(seen.buttons) do
  for _,state in ipairs(STATES) do
   local held=states[state]
   if held and not rawget(held.object,'_native') then
    check(false,tag..': editor button '..index..' keeps the client '..state..' font object',held.name);break
   end
  end
 end
 check(seen.copies==0,tag..': no font copy is made',seen.copies)
 check(seen.applied==0,tag..': the session face pass changes nothing',seen.applied)
end

-- A Russian session against the English one: the bundled face everywhere,
-- every size as it was.
-- (`language`: the session's language, Russian unless given. A Polish session
-- takes the same face for its Latin Extended-A letters.)
local function Russian(tag,seen,english,language)
 language=language or 'ruRU'
 check(seen.language==language,tag..': the session language',seen.language)
 check(seen.face==BUNDLED,tag..': the session face is the bundled font',seen.face)
 for _,kind in ipairs(OWNED) do
  check(seen.owned[kind].face==BUNDLED,tag..': the owned '..kind..' font is the bundled face',seen.owned[kind].face)
  check(seen.owned[kind].size==english.owned[kind].size,tag..': the owned '..kind..' font keeps its size',
   tostring(seen.owned[kind].size)..' / '..tostring(english.owned[kind].size))
 end
 check(type(seen.optionsText)=='string' and (language~='ruRU' or seen.optionsText:find('[\208\209]'))
  and seen.optionsText~=english.optionsText,tag..': the Options button shows its translated label',seen.optionsText)
 check(seen.options and seen.options.face==BUNDLED,tag..': the Options button is drawn in the bundled face',
  seen.options and seen.options.face)
 check(seen.options and english.options and seen.options.size==english.options.size
  and seen.options.name==english.options.name,tag..': the Options button keeps its font object and size')
 check(#seen.strings==#english.strings and #seen.buttons==#english.buttons,
  tag..': the editor has the widgets of the English session',#seen.strings..' / '..#english.strings)
 for index,fontString in ipairs(seen.strings) do
  local before=english.strings[index]
  if fontString.face~=BUNDLED or not before or fontString.size~=before.size then
   check(false,tag..': editor label '..index..' is in the bundled face at its own size',
    tostring(fontString.face)..' '..tostring(fontString.size)..' / '..tostring(before and before.size));break
  end
 end
 -- (The client object a copy stands for is this session's own: a reload
 -- starts with new client font objects under the same names.)
 local swapped,wrong,used,distinct=0,nil,{},0
 for index,states in ipairs(seen.buttons) do
  for _,state in ipairs(STATES) do
   local held,before=states[state],english.buttons[index] and english.buttons[index][state]
   if held then
    swapped=swapped+1
    if before and not used[before.name] then used[before.name]=true;distinct=distinct+1 end
    if not wrong and (held.face~=BUNDLED or not before or held.size~=before.size
     or held.name~='NexusFace'..tostring(before.name)
     or held.object:GetFontObject()~=model.native[before.name]) then
     wrong=index..' '..state..': '..tostring(held.name)..' '..tostring(held.face)..' '..tostring(held.size)
    end
   end
  end
 end
 check(not wrong,tag..': every editor button state font is a bundled-face copy of the client object it had',wrong)
 check(swapped>=30 and distinct>=3,tag..': fixture: the editor buttons hold state font objects',swapped..' / '..distinct)
 check(seen.copies==distinct,tag..': one copy per client font object the buttons use',seen.copies..' / '..distinct)
end

-- 1. English: nothing changes.
Boot(nil)
local english=Observe('english')
Untouched('english',english,'enUS')

-- 2. The bundled file is in the tree at the path the addon names (the
-- packager pins its bytes: tools/build_package.py FONT_ASSETS).
do
 local prefix='Interface\\AddOns\\Nexus\\'
 check(BUNDLED:sub(1,#prefix)==prefix,'the bundled face is inside the Nexus addon folder')
 local file=io.open((BUNDLED:sub(#prefix+1):gsub('\\','/')),'rb')
 check(file~=nil,'the bundled font file is in the tree')
 if file then
  check(file:read(4)=='\0\1\0\0','the bundled font is a TrueType file')
  file:close()
 end
end

-- 3. Russian, with the owned fonts first built before the session's language
-- is initialized (the client face then), as a consumer that runs at load.
local earlyFace
Boot('ruRU',function()
 Nexus.LayoutMetrics.EnsureFonts()
 earlyFace=Face(NexusFontSecondary)
end)
check(earlyFace==CLIENT_FACE,'russian: fixture: the fonts were first built before the language was set',earlyFace)
local russian=Observe('russian')
Russian('russian',russian,english)
check(russian.applied>0,'russian: a repeated session face pass is accepted',russian.applied)
local again=Collect(NexusEditorFrame)
for index,fontString in ipairs(again) do
 if Face(fontString)~=BUNDLED or Size(fontString)~=english.strings[index].size then
  check(false,'russian: a repeated pass leaves label '..index..' as it was');break
 end
end

-- 4. Reload: the saved Russian preference keeps the face.
F.Reload(Install)
Russian('russian reload',Observe('russian reload'),english)

-- 5. Reload into English: the client face again, nothing left of the session
-- before.
NexusDB.settings.uiLanguage='enUS'
F.Reload(Install)
Untouched('english after russian',Observe('english after russian'),'enUS')

-- 6. The languages whose packs use only letters and marks the English text
-- already uses keep the client face.
for _,language in ipairs({'frFR','deDE','esES','ptBR'}) do
 Boot(language)
 Untouched(language,Observe(language),language)
end

-- 7. Polish (2026-11-28): its pack needs the Polish letters of Latin
-- Extended-A, which the client's Latin face is not known to hold, so a Polish
-- session takes the bundled face exactly as a Russian one does, and keeps it
-- across a reload. (Fails before the correction: the client face.)
Boot('plPL')
Russian('polish',Observe('polish'),english,'plPL')
F.Reload(Install)
Russian('polish reload',Observe('polish reload'),english,'plPL')

-- 8. The bundled face maps every character the Polish and Russian packs use
-- in what Nexus draws itself. (The arrow U+2192 is in three chat lines only,
-- which the client's chat frame draws, in English as well.)
do
 local file=assert(io.open('third_party/PTSans/PT_Sans-Web-Regular.ttf','rb'))
 local data=file:read('*a')
 file:close()
 local function u16(at) local a,b=data:byte(at+1,at+2);return a*256+b end
 local function u32(at) return u16(at)*65536+u16(at+2) end
 local tables={}
 for index=0,u16(4)-1 do
  local at=12+16*index
  tables[data:sub(at+1,at+4)]=u32(at+8)
 end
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
     if glyph~=0 then map[code]=true end
    end
   end
  end
 end
 check(map[0x41] and map[0x105] and map[0x142] and map[0x17C] and map[0x416],
  'fixture: the bundled face maps Latin, Polish and Cyrillic letters')
 for _,language in ipairs({'plPL','ruRU'}) do
  local entries=Nexus.LocalizationPacks[language].entries
  local count,polish,unmapped=0,0,nil
  for key,text in pairs(entries) do
   count=count+1
   local at=1
   while at<=#text do
    local a=text:byte(at)
    local code,size
    if a<128 then code,size=a,1
    elseif a<224 then code,size=(a-192)*64+(text:byte(at+1)-128),2
    elseif a<240 then code,size=(a-224)*4096+(text:byte(at+1)-128)*64+(text:byte(at+2)-128),3
    else code,size=0x10000,4 end
    if code>=0x104 and code<=0x17C then polish=polish+1 end
    if code>=32 and code~=0x2192 and not map[code] and not unmapped then
     unmapped=key..' U+'..string.format('%04X',code)
    end
    at=at+size
   end
  end
  check(count>4000 and not unmapped,language..': the bundled face maps every character of the pack',unmapped)
  if language=='plPL' then
   check(polish>5000,'plPL: fixture: the pack uses the Polish letters of Latin Extended-A',polish)
  end
 end
end

if #failures>0 then
 io.stderr:write('russian_session_face: '..#failures..' failure(s)\n - '..table.concat(failures,'\n - ')..'\n')
 os.exit(1)
end
print('russian_session_face: ok')
