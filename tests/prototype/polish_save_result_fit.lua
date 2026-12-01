-- Nexus: tests/prototype/polish_save_result_fit.lua
-- The Wishlist editor's save-result line in Polish (native test of 9127
-- without ElvUI: a Polish editor status line was cut off with "...").
--
-- TRACE at 1764c8a2 (ui/WishlistRenderer.lua EnsureSaveResultRow,
-- RenderSaveResult). The result is one unwrapped line, 456 units wide, or 330
-- while Assign now stands beside it (an unassigned or kept result); the
-- client cuts a longer line with "..." and the line's hover repeats it whole.
-- A Polish session draws it in the bundled PT Sans. Measured in that face
-- from the font's own advance widths, of the five texts the 330 form shows
-- only one fits in English and not in Polish: the result of Save changes
-- without an assignment (editor.status.result_save_only after the heading
-- editor.status.result_saved_not_assigned), the common Create unassigned /
-- Save changes outcome. Its Polish body said "zapisano" (saved) again after
-- the heading "Zapisano • Nie przypisano". Of the other four, one (Saved
-- Build data not loaded) fits in both languages and three are wider than the
-- box in English too in that face (the line's existing cut-and-hover design);
-- they are not changed here. A longer plan name is still cut in Polish
-- (sooner in English), whole on hover.
--
-- NATIVE CALIBRATION (test.9130-869463c5, Polish, read-only geometry, an
-- unconstrained FontString in the row's actual font and effective scale):
--   without ElvUI (row font nominal 10): the 9130 line ("...: bez
--   przypisania, z twojego wyboru", 'Plan A') 332.64 UI units, the same line
--   ending " (twój wybór)" 306.67, against the 330 the row has;
--   with ElvUI (row font PT Sans at 12, row and test scale 0.72): those two
--   lines 392.1 and 359.5.
-- From the font file's advance widths these are an effective size of 11.17 /
-- 11.25 and 13.17 / 13.18. f85b4da7 and 869463c5 measured at a nominal 10
-- and called the line a fit; natively it was not in either configuration.
-- This test measures in both configurations, at the larger effective size of
-- each (11.25 and 13.2, from the " (twój wybór)" reading without ElvUI and,
-- rounded up, with it), checks the model against all four native readings
-- (the 9130-line reading of each configuration is the independent one), and
-- keeps 10 units of headroom in each. The calibration is native readings
-- of one font in two configurations, not the client's rule.
--
-- SETUP: real TOC boots (format5_support) with Saved Build 2 active and a new
-- draft for it; the real Create unassigned button and its confirmation.
-- EXPECT (fails at 1764c8a2, 869463c5 and 9368cb33): in a Polish session the
-- shown result line leaves at least 10 units of the width the editor gives it
-- with Assign now (330) in both measured configurations, and is no wider than
-- the English line in the same face; after the heading "Zapisano • Nie
-- przypisano" (saved, not assigned) the body names the plan and that this was
-- the player's own choice ("'Plan A' (twój wybór)"), without repeating "bez
-- przypisania" (not assigned).
-- GUARD: the English line is exactly the English text it was, at the same
-- width; the line's hover repeats the whole line; an open, idle editor sets
-- the line no more often in Polish than in English, and far less than once a
-- frame (no per-frame work is added).
-- Offline: advance widths are the font file's at a size calibrated from the
-- two native readings above; English is drawn natively in the client's own
-- face, whose width is not measured here. That the line shows whole in the
-- client is native evidence this test does not give.
local F=dofile('tests/prototype/format5_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- Advance widths of the bundled face (cmap format 4, hmtx), as
-- russian_catalog_complete.lua measures them.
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
 return function(text,size)
  text=text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
  local total,at=0,1
  while at<=#text do
   local a=text:byte(at)
   local code,n
   if a<128 then code,n=a,1
   elseif a<224 then code,n=(a-192)*64+(text:byte(at+1)-128),2
   else code,n=(a-224)*4096+(text:byte(at+1)-128)*64+(text:byte(at+2)-128),3 end
   local glyph=map[code]
   if not glyph then return nil,code end
   total=total+u16(hmtx+4*math.min(glyph,metrics-1))
   at=at+n
  end
  return total*size/unitsPerEm
 end
end
local Width=Advance('third_party/PTSans/PT_Sans-Web-Regular.ttf')
-- The row's font (GameFontHighlightSmall, in the bundled face) in the two
-- measured configurations, at the effective sizes of the calibration above.
local CONFIGS={
 {name='without ElvUI',size=11.25,native={332.64,306.67}},
 {name='with ElvUI',size=13.2,native={392.1,359.5}},
}
local HEADROOM=10
-- The model against the four native readings (within 1 percent).
for _,config in ipairs(CONFIGS) do
 local head="Zapisano \226\128\162 Nie przypisano 'Plan A': bez przypisania"
 local was,mid=Width(head..", z twojego wyboru",config.size),Width(head.." (tw\195\179j wyb\195\179r)",config.size)
 check(was and math.abs(was-config.native[1])<=config.native[1]/100,
  'calibration '..config.name..': the 9130 line models its native '..config.native[1],was)
 check(mid and math.abs(mid-config.native[2])<=config.native[2]/100,
  'calibration '..config.name..': the "bez przypisania (twój wybór)" line models its native '..config.native[2],mid)
 check(was and was>330,'calibration '..config.name..': the 9130 line does not fit 330, as observed natively',was)
end
local SMALL=CONFIGS[#CONFIGS].size -- the wider configuration

local E={{spellId=201175,quality=0,stacks=1}}
local function Boot(language)
 local db=F.Database({version=2})
 if language then db.settings.uiLanguage=language end
 for _,name in ipairs({'NexusEditorFrame','NexusWishlistNameInput','NexusWishlistSaveOnlyButton',
  'NexusWishlistAssignNowButton','NexusWishlistEditorLoadoutMenu','NexusWishlistEditorSwitchButton'}) do _G[name]=nil end
 local H=F.Boot(db,function(H)
  H.playerLevel=80
  H.AddEcho(201175,'Echo Fire',0,5)
  H.service.GetServerMaxSlots=function() return 6 end
  H.perks.serverBuildSlots={[2]={name='Fire PvE',verified=true,echoes=E}}
  H.perks.serverActiveSlot=2
 end)
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(1)
 return H
end

-- A new draft for the active Saved Build (the first catalog Echo), saved
-- through Create unassigned.
local function SaveUnassigned(tag,H)
 SlashCmdList.NEXUS('editor')
 NexusWishlistNameInput:SetText('Plan A')
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId then f:Click();break end
 end
 Nexus.WishlistEditor.Refresh()
 local only=NexusWishlistSaveOnlyButton
 if not check(only and only:IsVisible(),tag..': fixture: Create unassigned is offered') then return nil end
 local before=H.popup
 only:Click()
 local p=H.popup~=before and H.popup or nil
 if not check(p~=nil,tag..': fixture: Create unassigned asks first') then return nil end
 H.popup=nil
 StaticPopupDialogs[p.which].OnAccept(p.frame,p.data)
 local row=NexusEditorFrame._saveResultText
 check(row and row:IsShown(),tag..': the result line is shown')
 check(NexusWishlistAssignNowButton and NexusWishlistAssignNowButton:IsShown(),tag..': fixture: Assign now stands beside it')
 return row
end

local function Plain(text) return (tostring(text or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end

-- How often an open, idle editor sets the line over 100 frames of 0.05 s.
local FRAMES=100
local function IdleSets(H,row)
 local sets,set=0,row.SetText
 row.SetText=function(self,...) sets=sets+1;return set(self,...) end
 for _=1,FRAMES do H.Advance(.05,.05) end
 row.SetText=set
 return sets
end

-- English.
local H=Boot(nil)
local row=SaveUnassigned('english',H)
local english={}
if row then
 english.text=Plain(row:GetText())
 english.width=row:GetWidth()
 english.drawn=Width(english.text,SMALL)
 check(english.text=="Saved \226\128\162 Not assigned 'Plan A': saved without an assignment, as you chose",
  'english: the result line is the English text it was',english.text)
 check(english.width==330,'english: the line is 330 wide beside Assign now',english.width)
 english.idle=IdleSets(H,row)
 check(Plain(row:GetText())==english.text,'english: the line stands unchanged while the editor is idle')
end

-- Polish.
H=Boot('plPL')
check(Nexus.Localization.ActiveLanguage()=='plPL','polish: the session language')
row=SaveUnassigned('polish',H)
if row then
 local text=Plain(row:GetText())
 local drawn,missing=Width(text,SMALL)
 print('OBSERVED','polish line',text,drawn and string.format('%.1f',drawn),'english',english.drawn and string.format('%.1f',english.drawn))
 check(drawn~=nil,'polish: the bundled face maps every character of the line',missing)
 check(row:GetWidth()==330,'polish: the line is 330 wide beside Assign now',row:GetWidth())
 for _,config in ipairs(CONFIGS) do
  local width=Width(text,config.size)
  check(width and width<=row:GetWidth()-HEADROOM,'polish '..config.name..': the line fits its width with headroom',
   width and string.format('%.1f > %s - %d',width,tostring(row:GetWidth()),HEADROOM))
 end
 check(drawn and english.drawn and drawn<=english.drawn,'polish: the line is no wider than the English line in the same face',
  drawn and english.drawn and string.format('%.1f > %.1f',drawn,english.drawn))
 check(text=="Zapisano \226\128\162 Nie przypisano 'Plan A' (tw\195\179j wyb\195\179r)",
  'polish: the heading says saved and not assigned; the body names the plan and the player\'s own choice, once',text)
 -- The hover repeats the whole line.
 local hover=NexusEditorFrame._saveResultHover
 local lines={}
 local add,setOwner,show=GameTooltip.AddLine,GameTooltip.SetOwner,GameTooltip.Show
 GameTooltip.AddLine=function(self,t,...) lines[#lines+1]=t;return add(self,t,...) end
 if hover and hover:GetScript('OnEnter') then hover:GetScript('OnEnter')(hover) end
 GameTooltip.AddLine=add
 check(Plain(lines[1])==text,'polish: the hover repeats the whole line',lines[1])
 -- No per-frame work: the open, idle editor sets the line no more often
 -- than in English (its existing refresh cadence), and far less than once a
 -- frame.
 local sets=IdleSets(H,row)
 print('OBSERVED','idle sets over',FRAMES,'frames: polish',sets,'english',english.idle)
 check(english.idle and sets<=english.idle and sets<FRAMES/4,'polish: an idle editor sets the line no more often than in English',
  tostring(sets)..' / '..tostring(english.idle))
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('polish_save_result_fit: '..#failures..' failure(s)')
end
print('polish_save_result_fit: ok')
