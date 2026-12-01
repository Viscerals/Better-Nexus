-- Nexus: tests/prototype/polish_destination_row_fit.lua
-- The Wishlist editor's top context row in Polish, for an empty Saved Build
-- whose refused assignment is remembered (native test of
-- test.9130-869463c5, no ElvUI: the row read "Postać: Nexusvibe Saved
-- Build: Loadout 1 (miejsce 1) Lista życzeń: Odrzucone Stan: Zapamiętane;
-- pusty: nie zawiera żadnych Echo, więc przypisanie do niego jest
-- odrzuca..." and was visibly cut at the right).
--
-- TRACE at 869463c5. The row is Nexus.Panel's destination row in its editor
-- presentation (ui/WishlistRenderer.lua: CreateDestinationRow(frame,
-- editContextText, {presentation = "editor"}), 972 x 18, updated with
-- Controller.DestinationPresentation). It shows "Label: value" for the
-- character, the Saved Build, the Wishlist (a refusal shows its compact
-- words) and, for a warning such as an empty Saved Build, the state. When
-- they do not fit whole, the cells share the row and the longest value is
-- cut with "..." (DestEditorFit / DestEditorCut), the hover keeping every
-- line. The state words are UserText.DestinationFields: for a remembered
-- (captured) empty Saved Build, usertext.value.state_captured around
-- usertext.value.build_empty. The Polish build_empty ("pusty: nie zawiera
-- żadnych Echo, więc przypisanie do niego jest odrzucane") made the row the
-- widest of the seven languages in this state.
--
-- SETUP: real TOC boots (format5_support) in English and Polish; a row made
-- as the editor makes it and updated with the descriptor whose words are the
-- native ones above (Saved Build 1 'Loadout 1', captured, empty, character
-- 'Nexusvibe'). Cell widths: the bundled PT Sans advance widths at the
-- cells' nominal 12, scaled by the native calibration of
-- polish_save_result_fit.lua (effective 11.25 for a nominal 10: x1.125).
-- At that scale the 9130 Polish row needs about 1003 of the 972 units,
-- consistent with the native cut.
-- EXPECT (fails at 869463c5): in Polish every shown cell is whole (no "..."),
-- the four cells leave at least 40 units of the row, and the state still says
-- remembered, empty, no Echo, and that assignment is refused.
-- GUARD: English shows its exact four cells whole, as before; a second
-- update with the same inputs is settled (no refit, no text set).
-- Offline: the widths are a calibrated model (English is drawn natively in
-- the client's own face, not measured here). That the row shows whole in
-- the client is native evidence this test does not give. French (about 996)
-- and Russian (about 979) are over the row in this state by the same model;
-- they are not changed here.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- Advance widths of the bundled face (cmap format 4, hmtx), in font units.
local function Advance(path)
 local file=assert(io.open(path,'rb'))
 local data=file:read('*a')
 file:close()
 local function u16(at) local a,b=data:byte(at+1,at+2);return a*256+b end
 local function u32(at) return u16(at)*65536+u16(at+2) end
 local tables={}
 for index=0,u16(4)-1 do local at=12+16*index;tables[data:sub(at+1,at+4)]=u32(at+8) end
 local metrics,hmtx,cmap,map=u16(tables.hhea+34),tables.hmtx,tables.cmap,{}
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
     else glyph=u16(ranges+2*segment+range+2*(code-first));if glyph~=0 then glyph=(glyph+delta)%65536 end end
     if glyph~=0 then map[code]=glyph end
    end
   end
  end
 end
 local unitsPerEm=u16(tables.head+18)
 return function(text)
  text=tostring(text or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''):gsub('||','|')
  local total,at=0,1
  while at<=#text do
   local a=text:byte(at)
   local code,n
   if a<128 then code,n=a,1
   elseif a<224 then code,n=(a-192)*64+(text:byte(at+1)-128),2
   else code,n=(a-224)*4096+(text:byte(at+1)-128)*64+(text:byte(at+2)-128),3 end
   local glyph=map[code]
   if not glyph then return nil end
   total=total+u16(hmtx+4*math.min(glyph,metrics-1))
   at=at+n
  end
  return total/unitsPerEm
 end
end
local Em=Advance('third_party/PTSans/PT_Sans-Web-Regular.ttf')
local CELL_SIZE=12*1.125 -- nominal 12 at the native calibration
local ROW_W,ROW_H,HEADROOM=972,18,40

local DESCRIPTOR={kind='savedBuild',slot=1,name='Loadout 1',captured=true,empty=true,character='Nexusvibe'}

local sets
local function Install()
 local m=G.RegionMethods()
 m.GetStringWidth=function(self)
  local em=Em(rawget(self,'text') or (self.GetText and self:GetText()) or '')
  return em and em*CELL_SIZE or 0
 end
 local set=m.SetText
 m.SetText=function(self,...) sets=sets+1;return set(self,...) end
end

local function Row(language)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 F.Boot(db)
 Install()
 sets=0
 local parent=CreateFrame('Frame',nil,UIParent)
 local first=parent:CreateFontString(nil,'OVERLAY','GameFontHighlight')
 local row=Nexus.Panel.CreateDestinationRow(parent,first,{presentation='editor'})
 local refit=Nexus.Panel.UpdateDestinationRow(row,DESCRIPTOR,ROW_W,ROW_H)
 local shown,used={},0
 for index=1,4 do
  local cell=row.cells[index]
  local text=cell:GetText() or ''
  shown[index]=text
  if text~='' then used=used+math.ceil(Em(text)*CELL_SIZE)+1 end
 end
 -- The settled update: same inputs, nothing set again.
 local before=sets
 local again=Nexus.Panel.UpdateDestinationRow(row,DESCRIPTOR,ROW_W,ROW_H)
 return {shown=shown,used=used,refit=refit,again=again,setsAgain=sets-before}
end

local function Cut(shown)
 for index=1,4 do if shown[index]:find('%.%.%.$') then return index end end
end

-- English: the exact four cells, whole, as before.
local english=Row(nil)
check(english.refit==true,'english: fixture: the first update fits the row')
local EN={'Character: Nexusvibe','Saved Build: Loadout 1 (slot 1)','Wishlist: Refused',
 'State: Captured; empty: it holds no Echoes, so assigning to it is refused'}
for index=1,4 do
 check(english.shown[index]==EN[index],'english: cell '..index..' shows its whole English text',english.shown[index])
end
check(english.again==false and english.setsAgain==0,'english: a repeated update is settled and sets no text',
 tostring(english.again)..' '..english.setsAgain)

-- Polish.
local polish=Row('plPL')
print('OBSERVED','polish row',table.concat(polish.shown,' | '),'used',polish.used,'of',ROW_W,'english used',english.used)
local cut=Cut(polish.shown)
check(cut==nil,'polish: every cell is shown whole (no "...")',cut and polish.shown[cut])
check(polish.used<=ROW_W-HEADROOM,'polish: the cells leave at least '..HEADROOM..' units of the row at the calibrated size',
 polish.used..' of '..ROW_W)
check(polish.shown[1]=='Posta\196\135: Nexusvibe' and polish.shown[2]=='Saved Build: Loadout 1 (miejsce 1)'
 and polish.shown[3]=='Lista \197\188ycze\197\132: Odrzucone','polish: the character, Saved Build and refused Wishlist cells as observed natively',
 table.concat(polish.shown,' | ',1,3))
local state=polish.shown[4]
check(state:find('^Stan: Zapami\196\153tane; pusty')~=nil and state:find('nie zawiera Echo',1,true)~=nil
 and state:find('przypisanie jest odrzucane',1,true)~=nil,
 'polish: the state says remembered, empty, no Echo, and that assignment is refused',state)
check(polish.again==false and polish.setsAgain==0,'polish: a repeated update is settled and sets no text',
 tostring(polish.again)..' '..polish.setsAgain)
-- The model against the native cut: the 9130 words did not fit.
do
 local old='Stan: Zapami\196\153tane; pusty: nie zawiera \197\188adnych Echo, wi\196\153c przypisanie do niego jest odrzucane'
 local others=0
 for index=1,3 do others=others+math.ceil(Em(polish.shown[index])*CELL_SIZE)+1 end
 local need=others+math.ceil(Em(old)*CELL_SIZE)+1+3*4
 check(need>ROW_W,'calibration: the 9130 Polish row needs more than the row, as cut natively',need)
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('polish_destination_row_fit: '..#failures..' failure(s)')
end
print('polish_destination_row_fit: ok')
