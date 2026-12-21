-- Nexus: tests/prototype/unit_tooltip_row_faces.lua
-- Field report (Fresh Realm test; build, line and UI addons unconfirmed):
-- question marks in the Nexus text of another player's hover tooltip, in a
-- Russian session.
--
-- TRACE. ui/Nameplate.lua adds its badge and rank rows to the client's shared
-- GameTooltip from the OnTooltipSetUnit script and shows the tooltip again.
-- That tooltip belongs to another frame (the world, a unit frame), so
-- ui/LayoutMetrics.lua, which gives the bundled face only to the tooltip of a
-- Nexus frame, leaves every line in the client's own font object. On a client
-- whose tooltip face has no Cyrillic the two Russian rows are then "?".
--
-- SETUP: real TOC boots (format5_support, the leaderboard fixture) over a
-- synthetic tooltip. Its rows are font strings the client creates once and
-- reuses, the header object on row 1 and the text object below. A fill by
-- the client (ClientSetUnit, ClientSetItem) clears the lines, writes the
-- client's own, runs the unit script as the client does, and shows the
-- tooltip without calling its Show method. GetFont gives the path as it was
-- set. What a font set on a row does to the row's font object is driven two
-- ways, and every session below runs under each:
--   `assumed`: the row leaves its font object, and setting that object again
--   brings its face, size and flags back, with the object's colour. That is
--   what ui/LayoutMetrics.lua relied on up to private build 52c02346.
--   `reported`: what was reported from a live 3.3.5 client on 2026-12-11
--   (enUS client, Russian Nexus, ElvUI off; no client was run here). After
--   row:SetFont(the bundled face) the row still returns its font object,
--   and that object's GetFont is the client's face while the row's is the
--   bundled one; row:SetFontObject(row:GetFontObject()) leaves the row's
--   font as it is; row:SetFont(object:GetFont()) brings the client's face
--   back. So rows 4 and 5 of a player's tooltip kept the bundled face in
--   the Hearthstone tooltip that reused them, also after Hide, SetOwner and
--   SetHyperlink.
-- Two answers are not in any file read offline, so both are driven. `quiet`
-- is the client that gives nothing of its own: a clear does not run the
-- OnTooltipCleared script (the client's tooltip template declares it, but
-- when the client runs it is its own code) and a new owner does not hide
-- the tooltip. The other sessions run the script on every clear and hide
-- the tooltip for a new owner.
--
-- EXPECT (fails before the correction): in a Russian and in a Polish session
-- exactly the rows Nexus added are in the bundled face at the size and flags
-- they had, and stay so through every later Show of the tooltip, their own
-- and another addon's. Each such row holds the client's font object again,
-- with no font of its own, as soon as the lines are cleared: by a new owner,
-- a hide, a ClearLines call under the same owner with no hide, and (where
-- the client runs OnTooltipCleared) an item the client fills under the same
-- owner with no hide. A unit the client fills under the same owner with no
-- hide, with Nexus rows or with none, with more lines or fewer, gives the
-- last unit's rows back wherever the unit script runs, on the quiet client
-- too, and a row the client has written by then keeps the colour the client
-- gave it. The same holds for the three kinds of row (leaderboard rank,
-- network peer, build author). A row that still shows what Nexus wrote keeps
-- the face whatever the unit script does when it runs again for the same
-- fill: Nexus no longer knowing the player, no unit, a reader that raises, a
-- Show that raises; and when another addon rewrites the row at Nexus's own
-- Show. An error while the rows take the face does not cost the Show. Where
-- the client refuses the unit script, the SetUnit wrap ui/Nameplate.lua
-- falls back to does the same for the fills Lua makes.
-- Under `reported` (fails on 52c02346, where every row that took a face
-- kept it): a row given back shows exactly the face, size and flags it had
-- and still holds its font object: after the reported sequences (a new
-- owner and an item; Hide, SetOwner and SetHyperlink), under the same owner
-- with no hide, and through 25 rounds of player and item with one font call
-- per row to take the face and one to give it back. The lines of a Nexus
-- frame's tooltip and the Russian label of the Language settings in another
-- session are given back by the same code and are driven too.
-- GUARD: every other row (the client's, another addon's) keeps the object it
-- had, in every session; a row that had a font of its own, with no font
-- object, gets that font back; another UI's tooltip font (face, size, flags)
-- comes back as it was; a tooltip that is not GameTooltip is not touched; a
-- player Nexus does not know gets no row; an English and a French session
-- read and change nothing and do not hook the tooltip for a face, for a
-- player Nexus knows and for one it does not; no client font object is ever
-- set. Under `assumed` a row given back has no font of its own: it follows
-- its object again, also when another UI changed that object meanwhile.
-- Under `reported` a row that had a font of its own beside its font object
-- gets that font back, not the object's.
-- STATED, not corrected: a font another addon sets on a row while the row
-- holds the face is replaced by what the row had when the row is given back
-- (the owner-scoped rule of ui/LayoutMetrics.lua does the same); a Nexus row
-- whose text another addon has rewritten gives the face back at the next run
-- of the unit script, while it may still be shown; under `reported`, a row
-- given back holds the font it had as a font of its own (no call is known
-- that takes a set font off a row there), so if another UI changes the font
-- object while the row holds the face, the row gets the font it had.
-- Synthetic; no game client. Not shown here: which glyphs the client draws,
-- that it keeps a font set on a tooltip row, which of the two font models a
-- client follows beyond the one report, what the client does when a row is
-- given a different font object, whether a row whose own font equals its
-- object's still follows a later change of that object, what path GetFont
-- returns, that
-- GetText gives a row's text back as it was set, that the client sizes the
-- tooltip on the second Show, when it runs OnTooltipCleared, and what ElvUI
-- itself does (the "other UI" below is a stand-in with another face, size
-- and outline).
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local CLIENT_FACE='Fonts\\FRIZQT__.TTF'
local BUNDLED='Interface\\AddOns\\Nexus\\third_party\\PTSans\\PT_Sans-Web-Regular.ttf'
local OTHER_FACE='Interface\\AddOns\\OtherUI\\Media\\Fonts\\Narrow.ttf'
local THEIR_FACE='Interface\\AddOns\\Third\\Their.ttf'
-- The colour the model's client gives each row it writes.
local CLIENT_COLOUR='0.5 0.5 1'
local OBJECTS={GameTooltipHeaderText=14,GameTooltipText=12}
local KNOWN={Alicia=true,Bravo=true}
local model

local function Install(H,options)
 model={nativeSets=0,native={},clears=0,hides=0,unit=nil,shows={},reported=options.fonts=='reported',rowFonts=0,
  links={['item:6948']={'Hearthstone','Soulbound','Unique','Use: Returns you to Dalaran.','Cooldown remaining: 12 min'}}}
 local stale={}
 for name in pairs(_G) do
  if type(name)=='string' and (name:find('^NexusFont') or name:find('^NexusFace') or name:find('^GameTooltipText')
   or name:find('^OtherTooltipText')) then stale[#stale+1]=name end
 end
 for _,name in ipairs(stale) do _G[name]=nil end
 STANDARD_TEXT_FONT=CLIENT_FACE
 local m=G.RegionMethods()
 m.SetFont=function(self,path,size,flags)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  if rawget(self,'_counted') then model.rowFonts=model.rowFonts+1 end
  self._fontPath,self._fontSize,self._fontFlags=path,tonumber(size),flags or ''
  -- `assumed`: a font set on a font string leaves its font object.
  -- `reported`: the string still returns the object.
  if self.kind~='Font' and not model.reported then self._fontObject=nil end
 end
 m.SetTextColor=function(self,r,g,b) self._colour=r..' '..g..' '..b end
 m.GetTextColor=function(self)
  local r,g,b=tostring(rawget(self,'_colour') or '1 1 1'):match('^(%S+) (%S+) (%S+)$')
  return tonumber(r),tonumber(g),tonumber(b),1
 end
 m.SetFontObject=function(self,font)
  if rawget(self,'_native') then model.nativeSets=model.nativeSets+1 end
  if type(font)=='string' then font=_G[font] end
  -- `reported`: setting the object a string already holds changes nothing.
  -- What a different object does there was not reported; here it takes over.
  if model.reported and self.kind~='Font' and rawget(self,'_fontObject')==font then return end
  self._fontObject=font
  -- `assumed`: the string takes the object's font and its colour.
  if self.kind~='Font' then self._fontPath,self._fontSize,self._fontFlags,self._colour=nil,nil,nil,nil end
 end
 -- The test's own acts, not client calls: a new font string on a font
 -- object, and a row put back on its object with no font of its own.
 model.NewString=function(name,object)
  local row=m.CreateFontString(UIParent,name)
  m.SetFontObject(row,object)
  return row
 end
 model.Reset=function(row,object)
  row._fontObject=_G[object]
  row._fontPath,row._fontSize,row._fontFlags,row._colour=nil,nil,nil,nil
 end
 m.GetFontObject=function(self) return rawget(self,'_fontObject') end
 m.GetFont=function(self)
  local o,guard=self,0
  while type(o)=='table' and guard<8 do
   if rawget(o,'_fontSize') then return rawget(o,'_fontPath'),rawget(o,'_fontSize'),rawget(o,'_fontFlags') or '' end
   o=rawget(o,'_fontObject');guard=guard+1
  end
  return CLIENT_FACE,12,''
 end
 local createFrame=CreateFrame
 CreateFont=function(name) return createFrame('Font',name) end
 for name,size in pairs(OBJECTS) do
  local font=createFrame('Font',name)
  font._fontPath,font._fontSize,font._fontFlags=CLIENT_FACE,size,''
  -- Another UI set the client's tooltip font objects before Nexus loaded.
  if options.otherUi then font._fontPath,font._fontSize,font._fontFlags=OTHER_FACE,size+1,'OUTLINE' end
  font._native=true
  model.native[name]=font
 end
 local unitName,isPlayer=UnitName,UnitIsPlayer
 UnitName=function(unit,...)
  if unit=='mouseover' then return model.unit and model.unit.name end
  return unitName(unit,...)
 end
 UnitIsPlayer=function(unit,...)
  if unit=='mouseover' then return model.unit~=nil and model.unit.player end
  return isPlayer(unit,...)
 end

 local function Tooltip(tip,prefix)
  tip._count=0
  local function Row(side,index)
   local name=prefix..side..index
   local row=_G[name]
   if not row then
    row=m.CreateFontString(tip,name)
    m.SetFontObject(row,index==1 and 'GameTooltipHeaderText' or 'GameTooltipText')
   end
   return row
  end
  local function Add(self,left,right,r,g,b)
   self._count=self._count+1
   local row=Row('Left',self._count)
   row:SetText(left);row:SetTextColor(r or 1,g or .82,b or 0)
   Row('Right',self._count):SetText(right or '')
  end
  local function ClientAdd(self,left) Add(self,left,nil,.5,.5,1) end
  -- The client's clear: no lines; the rows keep their text and their font.
  local function Clear(self)
   self._count,self._unit=0,nil
   local cleared=not options.quiet and self:GetScript('OnTooltipCleared')
   if cleared then cleared(self) end
  end
  local function ClientShow(self)
   if not self:IsShown() then m.Show(self) end
  end
  tip.GetOwner=function(self) return self._owner end
  tip.NumLines=function(self) return self._count end
  tip.GetUnit=function(self) if self._unit then return model.unit.name,self._unit end end
  tip.AddLine=function(self,text,r,g,b) Add(self,text,nil,r,g,b) end
  tip.AddDoubleLine=function(self,left,right) Add(self,left,right) end
  tip.ClearLines=function(self) Clear(self) end
  tip.SetOwner=function(self,owner)
   self._owner=owner;Clear(self)
   if not options.quiet then m.Hide(self) end
  end
  tip.Show=function(self)
   local faces={}
   for index=1,self._count do faces[index]=(Row('Left',index):GetFont()) end
   model.shows[#model.shows+1]=faces
   m.Show(self)
  end
  tip.Hide=function(self) m.Hide(self) end
  tip.ClientSetUnit=function(self,lines)
   Clear(self)
   self._unit='mouseover'
   for _,line in ipairs(lines) do ClientAdd(self,line) end
   local script=self:GetScript('OnTooltipSetUnit')
   if script then script(self) end
   ClientShow(self)
  end
  -- A fill Lua asks for (the SetUnit wrap of ui/Nameplate.lua wraps this).
  tip.SetUnit=function(self,unit)
   Clear(self)
   self._unit=unit
   for _,line in ipairs(model.unit.lines) do ClientAdd(self,line) end
   ClientShow(self)
  end
  tip.ClientSetItem=function(self,lines)
   Clear(self)
   for _,line in ipairs(lines) do ClientAdd(self,line) end
   ClientShow(self)
  end
  -- A fill Lua asks for with no unit in it.
  tip.SetHyperlink=function(self,link) self:ClientSetItem(model.links[link]) end
  -- The client's own handlers of the tooltip template.
  tip:SetScript('OnTooltipCleared',function() model.clears=model.clears+1 end)
  tip:SetScript('OnHide',function() model.hides=model.hides+1 end)
  tip.shown=false
 end
 Tooltip(GameTooltip,'GameTooltipText')
 model.setOwner,model.clearLines,model.setUnit=GameTooltip.SetOwner,GameTooltip.ClearLines,GameTooltip.SetUnit
 -- A client that refuses the unit script: ui/Nameplate.lua then wraps SetUnit.
 if options.noUnitScript then
  local hook=GameTooltip.HookScript
  GameTooltip.HookScript=function(self,script,...)
   if script=='OnTooltipSetUnit' then error('no such script') end
   return hook(self,script,...)
  end
 end
 model.cleared=GameTooltip:GetScript('OnTooltipCleared')
 model.Tooltip=Tooltip
 -- Another UI's unit hook that was installed before Nexus's.
 if options.otherUi then
  GameTooltip:HookScript('OnTooltipSetUnit',function(self)
   self:AddLine('Targeting: nobody')
   self:Show()
  end)
 end
end

local function Boot(language,options)
 local fx=L.New({players={
  {name='Alicia',class='MAGE',dps={dummy=40000},locked=0},
  {name='Bravo',class='PRIEST',dps={dummy=20000},locked=0},
 }})
 local db=fx:Install(F.Database({version=2}))
 db.settings.uiLanguage=language
 local H=F.Boot(db,function(harness) Install(harness,options or {}) end)
 for _=1,400 do H.Advance(.05,.05) end
 check(Nexus.Localization.ActiveLanguage()==language,'SETUP the session language is '..language)
 local info=Nexus.DpsCapture.GetPlayerInfo('Alicia')
 check(type(info)=='table' and info.rank==1,'SETUP the real DPS reader ranks Alicia first')
 if options and options.noUnitScript then
  check(GameTooltip:GetScript('OnTooltipSetUnit')==nil and GameTooltip.SetUnit~=model.setUnit,
   'SETUP the real start-up wrapped SetUnit where the unit script is refused')
 else
  check(GameTooltip:GetScript('OnTooltipSetUnit')~=nil,'SETUP the real start-up hooked the unit tooltip')
 end
 return H
end

local function Row(index,side,prefix)
 local row=_G[(prefix or 'GameTooltipText')..(side or 'Left')..index]
 local face,size,flags=row:GetFont()
 return {face=face,size=size,flags=flags,object=row:GetFontObject(),own=rawget(row,'_fontPath'),text=row:GetText(),
  colour=tostring(rawget(row,'_colour')),row=row}
end
-- The row holds the client's font object and no font of its own. Under
-- `reported` no call is known that takes a set font off a row: there it
-- holds the object and shows exactly that object's face, size and flags.
local function Client(index,side)
 local state=Row(index,side)
 local object=model.native[index==1 and 'GameTooltipHeaderText' or 'GameTooltipText']
 if state.object~=object then return false end
 if not model.reported then return state.own==nil end
 local face,size,flags=object:GetFont()
 return state.face==face and state.size==size and state.flags==flags
end
-- A row in the bundled face: off its font object under `assumed`, still on
-- the text object under `reported`.
local function Bundled(index,size,flags)
 local state=Row(index)
 local object=nil
 if model.reported then object=model.native.GameTooltipText end
 return state.face==BUNDLED and state.size==size and state.flags==flags and state.object==object
end
local function Describe()
 local out={}
 for index=1,40 do
  if not _G['GameTooltipTextLeft'..index] then break end
  local state=Row(index)
  out[#out+1]=index..':'..(Client(index) and 'client' or tostring(state.face)..'@'..tostring(state.size)..tostring(state.flags))
 end
 return table.concat(out,' ')
end
-- Every row the client ever made, left and right, is the client's again.
local function AllClient()
 for index=1,40 do
  if not _G['GameTooltipTextLeft'..index] then break end
  if not (Client(index) and Client(index,'Right')) then return false end
 end
 return true
end
-- Rows first..last are the client's.
local function ClientRows(first,last)
 for index=first,last do if not Client(index) then return false end end
 return true
end

local ALICIA={'Alicia','<Simple Guild>','Level 80 Mage'}
local BRAVO={'Bravo','Level 80 Priest'}
local ALICIA_LONG={'Alicia','<Simple Guild>','Level 80 Mage','PvP','Alliance'}
local ITEM={'Worn Blade','Binds when equipped','Main Hand','12 - 20 Damage','Durability 20 / 20','Sell Price: 1'}
local world,bag
local function Unit(name,lines) model.unit={name=name,player=name~='A wolf',lines=lines} end
-- A world mouseover as the client does it: the default anchor (a new owner),
-- then the fill and the unit script.
local function Hover(name,lines)
 Unit(name)
 GameTooltip:SetOwner(world,'ANCHOR_NONE')
 GameTooltip:ClientSetUnit(lines)
end
-- The same unit filled again with no new owner and no hide.
local function Refill(name,lines)
 Unit(name)
 GameTooltip:ClientSetUnit(lines)
end

-- A session whose language has its own face. size and flags are what the
-- client's (or the other UI's) text object gives a row; extra is the number
-- of rows another UI's earlier hook adds before Nexus's.
local function Faced(tag,size,flags,extra,cleared)
 world,bag=UIParent,CreateFrame('Button','OtherAddonBagButton',UIParent)
 local Text=Nexus.Localization.Text
 local first=#ALICIA+extra+1
 local function AliciaShown(what)
  check(GameTooltip:NumLines()==first+1 and Bundled(first,size,flags) and Bundled(first+1,size,flags)
   and ClientRows(1,first-1),tag..': '..what..': the two Nexus rows are in the bundled face at their own size and flags, the rows above are the client\'s ['..Describe()..']')
 end

 Hover('Alicia',ALICIA)
 AliciaShown('a known player')
 check(Row(first).text=='|cff7fd5ff'..Text('unit_tooltip.label.nexus_user')..'|r'
  and tostring(Row(first+1).text):find(Text('unit_tooltip.value.category_dummy'),1,true),
  tag..': the two rows are the badge and the rank line: '..tostring(Row(first+1).text))
 local last=model.shows[#model.shows]
 check(GameTooltip:IsShown() and last and last[first]==BUNDLED and last[first+1]==BUNDLED,
  tag..': the tooltip was shown again after the rows took the face')
 check(Client(first,'Right') and Client(first+1,'Right'),tag..': the right strings of the two rows are the client\'s')

 -- Another addon adds a row afterwards and shows the tooltip again.
 GameTooltip:AddLine(' ')
 GameTooltip:Show()
 check(Bundled(first,size,flags) and Bundled(first+1,size,flags) and Client(first+2),
  tag..': another addon\'s later Show keeps the two rows faced and its own row the client\'s ['..Describe()..']')

 -- An item in a bag: a new owner, then the client's fill.
 GameTooltip:SetOwner(bag,'ANCHOR_RIGHT')
 GameTooltip:ClientSetItem(ITEM)
 check(GameTooltip:NumLines()==#ITEM and AllClient(),tag..': an item under a new owner: every row is the client\'s ['..Describe()..']')
 local state=Row(first)
 check(state.face==model.native.GameTooltipText._fontPath and state.size==size and state.flags==flags,
  tag..': the reused row has the face, size and flags it had: '..tostring(state.face)..' '..tostring(state.size)..' '..tostring(state.flags))

 -- ClearLines under the same owner with no hide, then another addon's lines.
 Hover('Alicia',ALICIA)
 AliciaShown('a known player again')
 local hides=model.hides
 GameTooltip:ClearLines()
 for index=1,5 do GameTooltip:AddLine('Other line '..index) end
 GameTooltip:Show()
 check(model.hides==hides and GameTooltip:GetOwner()==world and AllClient(),
  tag..': ClearLines under the same owner, no hide: every row is the client\'s ['..Describe()..']')

 -- A hide.
 Hover('Alicia',ALICIA)
 GameTooltip:Hide()
 check(AllClient(),tag..': a hide: every row is the client\'s ['..Describe()..']')

 -- The owner's periodic update: the same unit under a new owner each time.
 for _=1,40 do
  Hover('Alicia',ALICIA)
  if not (GameTooltip:NumLines()==first+1 and Bundled(first,size,flags) and Bundled(first+1,size,flags)) then break end
 end
 AliciaShown('after 40 updates of the same unit')

 if cleared then
  -- A refill by the client under the same owner with no hide.
  hides=model.hides
  local clears=model.clears
  GameTooltip:ClientSetItem(ITEM)
  check(model.hides==hides and GameTooltip:GetOwner()==world and model.clears==clears+1 and AllClient(),
   tag..': an item filled by the client under the same owner, no hide: every row is the client\'s ['..Describe()..']')
 end

 -- Another player under the same owner with no hide, one client row fewer:
 -- the rows move up by one. On the quiet client nothing announces the fill.
 Hover('Alicia',ALICIA)
 hides=model.hides
 Refill('Bravo',BRAVO)
 local moved=#BRAVO+extra+1
 check(GameTooltip:NumLines()==moved+1 and Bundled(moved,size,flags) and Bundled(moved+1,size,flags)
  and ClientRows(1,moved-1) and Client(moved+2),
  tag..': another player with no new owner: his two rows are faced and the row below is the client\'s ['..Describe()..']')
 check(model.hides==hides and GameTooltip:GetOwner()==world,tag..': no hide and no new owner in between')

 -- The annotation body called directly, as older tests call it, with no
 -- unit script before it: the rows of the last unit still go back before
 -- the new rows take the face.
 Hover('Alicia',ALICIA)
 Unit('Bravo',BRAVO)
 GameTooltip:ClientSetItem(BRAVO)
 GameTooltip._unit='mouseover'
 Nexus.Nameplate._AugmentUnitTooltip(GameTooltip)
 check(GameTooltip:NumLines()==#BRAVO+2 and Bundled(#BRAVO+1,size,flags) and Bundled(#BRAVO+2,size,flags)
  and ClientRows(1,#BRAVO) and Client(#BRAVO+3),
  tag..': the annotation called directly after another unit: its two rows are faced, the row below is the client\'s ['..Describe()..']')

 -- The same player again with two client rows more: the client has written
 -- the two rows of the last fill by the time they are given back.
 Hover('Alicia',ALICIA)
 Refill('Alicia',ALICIA_LONG)
 check(GameTooltip:NumLines()==first+3 and Bundled(first+2,size,flags) and Bundled(first+3,size,flags)
  and ClientRows(1,first+1),
  tag..': the same player with two rows more, no new owner: the rows moved down are faced, the two above are the client\'s ['..Describe()..']')
 check(Row(first).colour==CLIENT_COLOUR,tag..': the row the client wrote there keeps its colour: '..Row(first).colour)

 -- A unit with no Nexus row under the same owner with no hide: a player
 -- Nexus does not know, a creature, yourself.
 local me=UnitName('player')
 check(type(me)=='string' and me~='' and not KNOWN[me],'SETUP the player has a name: '..tostring(me))
 -- With fewer lines than the player had, a row that took the face is no
 -- longer among the lines and still holds what Nexus wrote: every count
 -- around the two rows is driven.
 for _,unit in ipairs({{'Stranger',5},{'Stranger',4},{'Stranger',3},{'A wolf',5},{'A wolf',2},{me,5}}) do
  local name,count=unit[1],unit[2]
  local filled={name,'Level 80','PvP','Alliance','Tauren'}
  for index=#filled,count+1,-1 do filled[index]=nil end
  Hover('Alicia',ALICIA)
  hides=model.hides
  Refill(name,filled)
  check(model.hides==hides and GameTooltip:GetOwner()==world and GameTooltip:NumLines()==count+extra and AllClient(),
   tag..': '..name..' ('..count..' lines) under the same owner, no hide: every row is the client\'s ['..Describe()..']')
  if count>=first then
   check(Row(first).colour==CLIENT_COLOUR,tag..': '..name..': the row the client wrote keeps its colour: '..Row(first).colour)
  end
 end

 -- The unit script run twice for one fill adds no row and keeps the face.
 Hover('Alicia',ALICIA)
 local lines=GameTooltip:NumLines()
 GameTooltip:GetScript('OnTooltipSetUnit')(GameTooltip)
 check(GameTooltip:NumLines()==lines+extra and Bundled(first,size,flags) and Bundled(first+1,size,flags)
  and ClientRows(1,first-1),
  tag..': the unit script run twice for one fill: no Nexus row is added and the two keep the face ['..Describe()..']')

 -- The script run again for the same fill when Nexus no longer knows the
 -- player, and when the tooltip gives no unit: the rows are still shown.
 local reader,isAuthor=Nexus.DpsCapture.GetPlayerInfo,Nexus.BuildCatalog.IsAuthor
 Nexus.DpsCapture.GetPlayerInfo=function() return nil end
 Nexus.BuildCatalog.IsAuthor=function() return false end
 GameTooltip:GetScript('OnTooltipSetUnit')(GameTooltip)
 Nexus.DpsCapture.GetPlayerInfo,Nexus.BuildCatalog.IsAuthor=reader,isAuthor
 check(Bundled(first,size,flags) and Bundled(first+1,size,flags) and ClientRows(1,first-1),
  tag..': the script again, the player no longer known: the two rows still shown keep the face ['..Describe()..']')
 GameTooltip._unit=nil
 GameTooltip:GetScript('OnTooltipSetUnit')(GameTooltip)
 GameTooltip._unit='mouseover'
 check(Bundled(first,size,flags) and Bundled(first+1,size,flags) and ClientRows(1,first-1),
  tag..': the script again, no unit: the two rows still shown keep the face ['..Describe()..']')
 Nexus.DpsCapture.GetPlayerInfo=function() error('no reader') end
 GameTooltip:GetScript('OnTooltipSetUnit')(GameTooltip)
 Nexus.DpsCapture.GetPlayerInfo=reader
 check(Bundled(first,size,flags) and Bundled(first+1,size,flags) and ClientRows(1,first-1),
  tag..': the script again, a reader that raises: the two rows still shown keep the face ['..Describe()..']')

 -- A Show that raises after the rows took the face (stock hooks only: the
 -- other UI's own hook calls Show first).
 if extra==0 then
  GameTooltip:Hide()
  local show=GameTooltip.Show
  GameTooltip.Show=function() error('no show') end
  Hover('Alicia',ALICIA)
  GameTooltip.Show=show
  check(GameTooltip:NumLines()==first+1 and Bundled(first,size,flags) and Bundled(first+1,size,flags),
   tag..': a Show that raises: the two rows keep the face ['..Describe()..']')
 end

 -- Another addon that rewrites the last line at every Show, Nexus's own too.
 GameTooltip:Hide()
 local rewriting=true
 hooksecurefunc(GameTooltip,'Show',function(self)
  if not rewriting then return end
  local row=_G['GameTooltipTextLeft'..self:NumLines()]
  row:SetText(tostring(row:GetText())..' +')
 end)
 Hover('Alicia',ALICIA)
 rewriting=false
 check(GameTooltip:NumLines()==first+1 and tostring(Row(first+1).text):sub(-2)==' +'
  and Bundled(first,size,flags) and Bundled(first+1,size,flags),
  tag..': a row another addon rewrites at Nexus\'s Show keeps the face ['..Describe()..']')
 GameTooltip:Hide()
 check(AllClient(),tag..': after that and a hide every row is the client\'s ['..Describe()..']')

 -- The other two kinds of row: a peer seen on the network (the badge with
 -- its version) and a community build author. Both readers are stand-ins.
 local sync,catalog=Nexus.Sync,Nexus.BuildCatalog
 local peerOf,authorOf=sync.GetPeerInfo,catalog.IsAuthor
 sync.GetPeerInfo=function(name) if name=='Carol' then return {version='9.9.9'} end return peerOf(name) end
 catalog.IsAuthor=function(name) if name=='Dora' then return true end return authorOf(name) end
 Hover('Carol',{'Carol','<Simple Guild>','Level 80 Rogue'})
 check(GameTooltip:NumLines()==first+1 and Bundled(first,size,flags) and Bundled(first+1,size,flags) and ClientRows(1,first-1)
  and tostring(Row(first).text):find('v9.9.9',1,true) and tostring(Row(first+1).text):find(Text('unit_tooltip.label.network_peer'),1,true),
  tag..': a network peer: the badge with its version and the peer row are faced ['..Describe()..']')
 Hover('Dora',{'Dora','<Simple Guild>','Level 80 Druid'})
 check(GameTooltip:NumLines()==first+1 and Bundled(first,size,flags) and Bundled(first+1,size,flags) and ClientRows(1,first-1)
  and tostring(Row(first+1).text):find(Text('unit_tooltip.label.build_author'),1,true),
  tag..': a build author: the badge and the author row are faced ['..Describe()..']')
 sync.GetPeerInfo,catalog.IsAuthor=peerOf,authorOf

 -- An error while the second row takes the face: the tooltip is still shown
 -- again by Nexus, as it was before the rows took a face at all.
 GameTooltip:Hide()
 local broken=Row(first+1).row
 broken.GetFontObject=function() error('no font object') end
 local shows=#model.shows
 Hover('Alicia',ALICIA)
 check(#model.shows==shows+1+extra,tag..': an error in the face step does not cost the Show ('..(#model.shows-shows)..' shows)')
 broken.GetFontObject=nil
 GameTooltip:Hide()
 check(AllClient(),tag..': after that error and a hide every row is the client\'s ['..Describe()..']')

 -- A row another addon gave a font of its own: with no font object under
 -- `assumed`, beside the text object under `reported`.
 GameTooltip:Hide()
 Row(first).row:SetFont(THEIR_FACE,11,'THICKOUTLINE')
 Hover('Alicia',ALICIA)
 check(Bundled(first,11,'THICKOUTLINE') and Bundled(first+1,size,flags),
  tag..': a row with a font of its own takes the face at that size and flags ['..Describe()..']')
 GameTooltip:ClearLines()
 state=Row(first)
 local held=nil
 if model.reported then held=model.native.GameTooltipText end
 check(state.own==THEIR_FACE and state.size==11 and state.flags=='THICKOUTLINE' and state.object==held and Client(first+1),
  tag..': that row has its own font again, the other row is the client\'s ['..Describe()..']')
 model.Reset(state.row,'GameTooltipText')

 -- Players Nexus does not know, and a creature, get no row and no face.
 for _,name in ipairs({'Stranger','A wolf'}) do
  Hover(name,{name,'Level 80'})
  check(GameTooltip:NumLines()==2+extra and AllClient(),tag..': '..name..' gets no Nexus row and no face ['..Describe()..']')
 end
 GameTooltip:Hide()

 -- Nexus's own tooltip (the minimap button) before and after a player's:
 -- every line of its own is faced as before, and given back when it leaves.
 local minimap=assert(NexusMinimapButton,'the minimap button')
 minimap:GetScript('OnEnter')(minimap)
 check(GameTooltip:NumLines()>=2 and Row(1).face==BUNDLED and Row(2).face==BUNDLED,
  tag..': a tooltip of a Nexus frame has its lines in the bundled face ['..Describe()..']')
 Hover('Alicia',ALICIA)
 AliciaShown('a known player right after a Nexus tooltip')
 minimap:GetScript('OnEnter')(minimap)
 check(Row(1).face==BUNDLED and Row(2).face==BUNDLED,tag..': the Nexus tooltip again, right after the player\'s')
 minimap:GetScript('OnLeave')(minimap)
 check(AllClient(),tag..': after the Nexus tooltip leaves every row is the client\'s ['..Describe()..']')

 -- A unit filled into a shown tooltip of a Nexus frame: its lines have the
 -- face by the owner's rule already, and the hide gives every row back.
 minimap:GetScript('OnEnter')(minimap)
 for index=1,6 do GameTooltip:AddLine('Nexus line '..index) end
 GameTooltip:Show()
 Unit('Alicia')
 GameTooltip:ClientSetUnit(ALICIA)
 local faced=GameTooltip:NumLines()==first+1
 for index=1,GameTooltip:NumLines() do faced=faced and Row(index).face==BUNDLED end
 check(faced,tag..': a unit under a Nexus owner: every line is in the bundled face ['..Describe()..']')
 GameTooltip:Hide()
 check(AllClient(),tag..': after that tooltip hides every row is the client\'s ['..Describe()..']')

 -- A tooltip that is not GameTooltip has no hook to give a row back: untouched.
 local other=CreateFrame('GameTooltip','OtherTooltip',UIParent)
 model.Tooltip(other,'OtherTooltipText')
 other:AddLine('One');other:AddLine('Two')
 local face=Nexus.LayoutMetrics.FaceAddedTooltipRows
 if face then face(other,1) end
 check(face and Row(1,'Left','OtherTooltipText').own==nil and Row(2,'Left','OtherTooltipText').own==nil and AllClient(),
  tag..': another tooltip is not touched, nor GameTooltip through it ['..Describe()..']')

 check(AllClient(),tag..': at the end every row is the client\'s ['..Describe()..']')
 check(model.nativeSets==0,tag..': no client font object was set ('..model.nativeSets..')')
 for name,font in pairs(model.native) do
  check(_G[name]==font and font._fontObject==nil and font._fontSize==size+(name=='GameTooltipHeaderText' and 2 or 0),
   tag..': the client font object '..name..' is as it was')
 end
 check(STANDARD_TEXT_FONT==CLIENT_FACE,tag..': STANDARD_TEXT_FONT is as it was')
 check(cleared and model.clears>0 or not cleared and model.clears==0,
  tag..': the client\'s own OnTooltipCleared handler ran '..model.clears..' times')
 check(model.hides>0,tag..': the client\'s own OnHide handler still runs')
end

-- A session in the client's own face: nothing is read, changed or hooked.
local function Plain(tag)
 world=UIParent
 Hover('Alicia',ALICIA)
 check(GameTooltip:NumLines()==#ALICIA+2 and AllClient(),tag..': the two rows are added and every row is the client\'s ['..Describe()..']')
 check(Row(#ALICIA+1).text=='|cff7fd5ff'..Nexus.Localization.Text('unit_tooltip.label.nexus_user')..'|r',
  tag..': the badge row is there: '..tostring(Row(#ALICIA+1).text))
 GameTooltip:AddLine(' ')
 GameTooltip:Show()
 GameTooltip:Hide()
 check(AllClient() and model.nativeSets==0,tag..': after another Show and a hide every row is the client\'s')
 Hover('Stranger',{'Stranger','Level 80'})
 check(GameTooltip:NumLines()==2 and AllClient() and model.nativeSets==0,
  tag..': a player Nexus does not know gets no row and every row is the client\'s')
 GameTooltip:Hide()
 -- Other Nexus modules hook Show and OnHide in every session; these three
 -- are hooked for the face alone.
 check(GameTooltip.SetOwner==model.setOwner and GameTooltip.ClearLines==model.clearLines
  and GameTooltip:GetScript('OnTooltipCleared')==model.cleared,
  tag..': the shared tooltip is not hooked for a face')
end

-- A client that refuses the unit script, and is quiet too: the SetUnit wrap
-- sees the fills Lua makes, and only those.
local function Wrapped(tag)
 world=UIParent
 local first=#ALICIA+1
 GameTooltip:SetOwner(world,'ANCHOR_NONE')
 Unit('Alicia',ALICIA)
 GameTooltip:SetUnit('mouseover')
 check(GameTooltip:NumLines()==first+1 and Bundled(first,12,'') and Bundled(first+1,12,'') and ClientRows(1,first-1),
  tag..': a known player: the two Nexus rows are in the bundled face ['..Describe()..']')
 Unit('Stranger',{'Stranger','Level 80','PvP','Alliance','Tauren'})
 GameTooltip:SetUnit('mouseover')
 check(GameTooltip:GetOwner()==world and GameTooltip:NumLines()==5 and AllClient(),
  tag..': a player Nexus does not know under the same owner, no hide: every row is the client\'s ['..Describe()..']')
 Unit('Alicia',ALICIA)
 GameTooltip:SetUnit('mouseover')
 GameTooltip:Hide()
 check(AllClient() and model.nativeSets==0,tag..': after a hide every row is the client\'s ['..Describe()..']')
end

-- `reported` only: the three probes of the report, then its sequences. The
-- item is the one of the report; its five lines reuse rows 4 and 5.
local function Reported(tag)
 world,bag=UIParent,CreateFrame('Button','ReportedBagButton',UIParent)
 local first=#ALICIA+1
 local object=model.native.GameTooltipText
 local item=model.links['item:6948']
 local probe=model.NewString('ReportedProbe','GameTooltipText')
 probe:SetFont(BUNDLED,12,'')
 check(probe:GetFontObject()==object and (object:GetFont())==CLIENT_FACE and (probe:GetFont())==BUNDLED,
  'SETUP '..tag..': a string with the bundled face set on it still returns its object, whose face is the client\'s')
 probe:SetFontObject(probe:GetFontObject())
 check((probe:GetFont())==BUNDLED,'SETUP '..tag..': setting the object the string holds leaves the bundled face on it')
 probe:SetFont(object:GetFont())
 local face,size,flags=probe:GetFont()
 check(face==CLIENT_FACE and size==12 and flags=='' and probe:GetFontObject()==object,
  'SETUP '..tag..': setting the object\'s own font on the string brings the client\'s face back')

 -- Row `index` shows the client's face at 12 with no flags, holds the text
 -- object, and is the line the client wrote in the client's colour.
 local function Stock(index,lines)
  local state=Row(index)
  return state.face==CLIENT_FACE and state.size==12 and state.flags=='' and state.object==object
   and state.text==lines[index] and state.colour==CLIENT_COLOUR
 end
 local function Given(what,lines)
  check(GameTooltip:NumLines()==#lines and Stock(first,lines) and Stock(first+1,lines) and AllClient(),
   tag..': '..what..': rows 4 and 5 show the client\'s face at their size and flags and hold their object ['..Describe()..']')
 end

 Hover('Alicia',ALICIA)
 check(GameTooltip:NumLines()==first+1 and Bundled(first,12,'') and Bundled(first+1,12,'') and ClientRows(1,first-1),
  tag..': a known player: rows 4 and 5 are in the bundled face, rows 1 to 3 the client\'s ['..Describe()..']')
 local fourth,fifth=Row(first).row,Row(first+1).row
 check((fourth:GetFontObject():GetFont())==CLIENT_FACE and (fifth:GetFontObject():GetFont())==CLIENT_FACE,
  tag..': each faced row still returns its font object, whose face is the client\'s')

 -- The mouse goes from the player to an item in a bag.
 GameTooltip:SetOwner(bag,'ANCHOR_RIGHT')
 GameTooltip:ClientSetItem(item)
 Given('a player, then an item in a bag',item)

 -- The explicit sequence of the report.
 Hover('Alicia',ALICIA)
 GameTooltip:Hide()
 GameTooltip:SetOwner(UIParent,'ANCHOR_CURSOR')
 GameTooltip:SetHyperlink('item:6948')
 Given('a player, then Hide, SetOwner and SetHyperlink',item)

 -- The same owner, no hide: an item link Lua fills (this client announces
 -- the clear), and a player Nexus does not know (the unit script).
 Hover('Alicia',ALICIA)
 local hides=model.hides
 GameTooltip:SetHyperlink('item:6948')
 check(model.hides==hides and GameTooltip:GetOwner()==world,tag..': no hide and no new owner before the item link')
 Given('a player, then SetHyperlink under the same owner',item)
 local stranger={'Stranger','Level 80','PvP','Alliance','Tauren'}
 Hover('Alicia',ALICIA)
 hides=model.hides
 Refill('Stranger',stranger)
 check(model.hides==hides and GameTooltip:GetOwner()==world,tag..': no hide and no new owner before the other player')
 Given('a player, then another player under the same owner',stranger)

 -- Repeated reuse: nothing accumulates on the two rows.
 fourth._counted,fifth._counted=true,true
 model.rowFonts=0
 local rounds,clean=25,true
 for _=1,rounds do
  Hover('Alicia',ALICIA)
  clean=clean and GameTooltip:NumLines()==first+1 and Bundled(first,12,'') and Bundled(first+1,12,'')
  GameTooltip:Hide()
  GameTooltip:SetOwner(bag,'ANCHOR_RIGHT')
  GameTooltip:SetHyperlink('item:6948')
  clean=clean and Stock(first,item) and Stock(first+1,item) and AllClient()
 end
 check(clean,tag..': '..rounds..' rounds of player and item: the two rows take the face and give it back each time ['..Describe()..']')
 check(model.rowFonts==rounds*4,
  tag..': one font call per row to take the face and one to give it back, none else: '..model.rowFonts..' in '..rounds..' rounds')
 fourth._counted,fifth._counted=nil,nil
 GameTooltip:Hide()
 check(AllClient() and model.nativeSets==0,tag..': after the report\'s sequences every row is the client\'s and no client font object was set')
end

-- `assumed` only: another UI changes the client's text object while the two
-- rows hold the face. A row given back follows its object again, so it shows
-- the object's font of now and has none of its own.
local function ObjectChanged(tag)
 world=UIParent
 local first=#ALICIA+1
 local object=model.native.GameTooltipText
 local path,size,flags=object._fontPath,object._fontSize,object._fontFlags
 Hover('Alicia',ALICIA)
 object._fontPath,object._fontSize,object._fontFlags=OTHER_FACE,15,'OUTLINE'
 GameTooltip:Hide()
 local state=Row(first)
 check(AllClient() and state.own==nil and state.face==OTHER_FACE and state.size==15 and state.flags=='OUTLINE',
  tag..': a row given back follows the font its object has now: '..tostring(state.face)..' '..tostring(state.size)..' '..tostring(state.flags))
 object._fontPath,object._fontSize,object._fontFlags=path,size,flags
end

-- The Russian row of the Language settings, in a session of another
-- language: its label takes the bundled face and is given back by the same
-- code as a tooltip row. Run last: it hooks the tooltip for a face.
local function Label(tag)
 local object=model.native.GameTooltipText
 local label=model.NewString('LanguageRowLabel','GameTooltipText')
 label:SetTextColor(1,.82,0)
 local set=Nexus.LayoutMetrics.SetLabelFace
 check(set(label,BUNDLED)==true and (label:GetFont())==BUNDLED,tag..': the label takes the bundled face')
 check(set(label,nil)==true,tag..': the label is given back')
 local face,size,flags=label:GetFont()
 local own=rawget(label,'_fontPath')
 check(face==CLIENT_FACE and size==12 and flags=='' and label:GetFontObject()==object
  and (model.reported or own==nil) and rawget(label,'_colour')=='1 0.82 0',
  tag..': the label shows the font it had, holds its object and keeps its colour: '..tostring(face)..' '..tostring(size)
   ..' own='..tostring(own)..' colour='..tostring(rawget(label,'_colour')))
 check(model.nativeSets==0,tag..': no client font object was set for the label')
end

for _,fonts in ipairs({'assumed','reported'}) do
local function Session(language,options)
 options=options or {}
 options.fonts=fonts
 return Boot(language,options)
end
local function Tag(text) return fonts=='reported' and text..', reported fonts' or text end

-- 1. Russian, the stock tooltip: size 12, no flags.
Session('ruRU')
check(Nexus.Localization.Text('unit_tooltip.label.nexus_user'):find('[\208\209]'),'SETUP the Russian badge is Cyrillic')
if fonts=='reported' then Reported(Tag('russian')) end
Faced(Tag('russian'),12,'',0,true)
if fonts=='assumed' then ObjectChanged(Tag('russian')) end

-- 2. Russian, the quiet client: a new owner, a hide and a ClearLines call
-- still give the rows back, each through the call Lua can see, and the next
-- unit's fill gives the last unit's rows back itself. An item the client
-- fills under the same owner is not driven here: without OnTooltipCleared
-- nothing tells Nexus of it. That is the native gate.
Session('ruRU',{quiet=true})
Faced(Tag('russian, quiet client'),12,'',0,false)

-- 3. Russian beside another UI: its face, size and outline on the client's
-- tooltip objects, and its own unit hook before Nexus's.
Session('ruRU',{otherUi=true})
Faced(Tag('russian, other UI'),13,'OUTLINE',1,true)

-- 4. Russian on a client that refuses the unit script.
Session('ruRU',{noUnitScript=true,quiet=true})
Wrapped(Tag('russian, SetUnit wrap'))

-- 5. Polish has the bundled face too.
Session('plPL')
Faced(Tag('polish'),12,'',0,true)

-- 6. English and French: the client's face, nothing hooked; then the one
-- label of such a session that takes a face.
Session('enUS')
Plain(Tag('english'))
Label(Tag('english, the Russian label'))
Session('frFR')
Plain(Tag('french'))
end

print('PASS unit_tooltip_row_faces: '..checks..' checks')
