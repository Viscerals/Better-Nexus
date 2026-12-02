-- Nexus: tests/prototype/orb_balance_run_line.lua
-- The Orb window's balance line cut its Start/Stop run sentence with ElvUI
-- (native QA of test.9133, Russian: readable without ElvUI, ellipsized with
-- it).
--
-- TRACE at 0d71ef7a. ui/OrbPanel.lua shows the confirmed balance and, on a
-- new line before a run, orb.status.run_until_goal ("Start rolls until ...
-- may be sent once more, which can spend another Orb") in frame.balance,
-- 580 wide, measured up to 34 units (flowBands). At the client's small font
-- (10) three rows fit; at ElvUI's (12) two, so the sentence had one row. No
-- Russian wording that keeps its meaning fits one 580-unit row at that size
-- (580-603 units in PT Sans; the English is 1282), so the line now takes up
-- to 72 units while it holds that sentence (34 otherwise, as before).
--
-- SETUP: real TOC boots (format5_support) with the synthetic font model of
-- reference_face_after_activation.lua, in a client mode (small font 10) and
-- an ElvUI-like mode (12); wrapped heights from the bundled PT Sans advance
-- widths at the native-calibrated sizes (x1.125 at 10, x1.1 at 12; see
-- polish_save_result_fit.lua) and rows of 11 and 13 units, which reproduce
-- the native result at the old cap (Russian whole without ElvUI, cut with
-- it); the fake Orb service gives a confirmed balance; the Orb window opened
-- through its own entry.
-- EXPECT (fails at 0d71ef7a in 11 cases: all seven languages in the ElvUI
-- mode, and French, German, Spanish and Portuguese in the client mode): in
-- each of the seven languages, in both modes, the balance line is at least
-- as tall as its wrapped text (the run sentence is whole).
-- SETUP check: the line shows the session's run sentence.
-- Not checked here: the 34-unit cap while no run sentence is shown (an
-- active run, or no Orb mode), which the code keeps as before.
-- Offline: modelled widths and rows. Every language is measured in PT Sans,
-- but only Russian and Polish are drawn in it; the other languages' numbers
-- are not calibrated to their own faces. Native fit with and without ElvUI is
-- pending.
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


local Em do
 local src=io.open('tests/prototype/russian_catalog_complete.lua'):read('*a')
 local Advance=assert(loadstring(src:match('(local function Advance%(path%).-\nend)\n')..'\nreturn Advance'))()
 local width,upem=Advance('third_party/PTSans/PT_Sans-Web-Regular.ttf')
 Em=function(text) local w=width(text);return (w or #text*500)/upem end
end
-- Wrapped height: words wrapped at the region's width in PT Sans at the
-- calibrated size, times the row height of the mode.
local function InstallHeights()
 local m=G.RegionMethods()
 m.GetStringHeight=function(self)
  local text=tostring(rawget(self,'text') or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
  if text=='' then return 0 end
  local _,size=m.GetFont(self)
  size=tonumber(size) or 12
  local scale=size>=12 and 1.1 or 1.125
  local row=size>=12 and 13 or 11
  local width=tonumber(rawget(self,'width')) or 580
  local rows=0
  for para in (text..'\n'):gmatch('([^\n]*)\n') do
   local cur,n=nil,1
   for word in para:gmatch('%S+') do
    local j=cur and (cur..' '..word) or word
    if Em(j)*size*scale>width and cur then n=n+1;cur=word else cur=j end
   end
   rows=rows+n
  end
  return rows*row
 end
end

local function Boot(language)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 local H=F.Boot(db,function(h) Install(h);F.OrbService(h) end)
 InstallHeights()
 return H
end

for _,m in ipairs({'client','elvui'}) do
 mode=m
 for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
  local H=Boot(language~='enUS' and language or nil)
  for _=1,20 do H.Advance(.05,.05) end
  Nexus.OrbPanel.Show();Nexus.OrbPanel.Refresh()
  local fs=NexusOrbPanel.balance
  local text=fs:GetText() or ''
  local sentence=Nexus.Localization.Text('orb.status.run_until_goal')
  local tag=m..' '..language
  check(text:find(sentence,1,true)~=nil,tag..': fixture: the balance line shows the run sentence')
  local need,height=fs:GetStringHeight(),fs:GetHeight()
  print('OBSERVED',tag,'balance line',height,'needs',need)
  check(height>=need,tag..': the balance line holds its whole wrapped text',height..' < '..need)
  NexusOrbPanel:Hide()
  check(model.nativeSets==0,tag..': no client font object is set',model.nativeSets)
 end
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('orb_balance_run_line: '..#failures..' failure(s)')
end
print('orb_balance_run_line: ok')
