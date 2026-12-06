-- Nexus: tests/prototype/orb_idle_no_maximum.lua
-- The Orb window no longer has a maximum: UI.ApplyAutoControls hides its
-- maximum label, box and Max button on every refresh of the run page. Two
-- idle texts still told the player to review or choose one, in every
-- language: the mini panel's no-run reason (orb.status.mini_open_to_start)
-- and the Orb window's status box before Start (the earlier runtime's idle
-- reason, said as orb.status.run_idle). Found by a runtime check of the
-- visible Orb texts after their real triggers (2026-12-02), and present
-- unchanged in the published 9116 source (9f7a26e8).
--
-- EXPECT (fails at e78510b8): in English and the six languages, with the Orb
-- window and the mini panel open and no run (idle), and again after Nexus is
-- paused, no visible text of any Nexus frame names a maximum; the status box
-- shows the session's run_idle text and the mini reason its
-- mini_open_to_start text. While Nexus is paused Start is refused, so the
-- status box shows Start's own reason (the one on the "Start:" line) in place
-- of run_idle, which says what a press of Start would do.
-- GUARD: English shows the new English byte for byte (restated here); the
-- earlier runtime's raw idle reason is that same English (the RUNTIME_TEXT
-- book's lookup); each of the six languages shows its own pack entry, never
-- the English; the maximum controls stay hidden (unchanged behaviour).
-- Synthetic; no game client: wording quality, fit and glyphs are native and
-- human evidence this does not give.
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local NEW_MINI='Open Orbs to start a run.'
local NEW_IDLE='Press Start to use safe surplus copies for the assigned Wishlist.'
-- A maximum, in each shipped language's own words.
-- Stems without their first letter, so 'Maximum', 'maximale', 'Máximo', 'máxima',
-- 'Maksimum', 'maksymalny' and 'Максимум' all match.
local WORDS={'axim','áxim','aksim','aksym','аксим'}

local function World(language)
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/orbs_support.lua')
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 local f=Nexus.OrbPanel.Show();H.Advance(.3)
 Nexus.Panel.Show();H.Advance(.3)
 local mini=Nexus.OrbPanel.ShowMini();H.Advance(.3)
 return H,f,mini
end
local function Redraw()
 Nexus.OrbPanel.Refresh()
 Nexus.OrbPanel.ShowMini()
end
local function Visible(r) local ok,v=pcall(function() return r:IsVisible() end) return ok and v end
-- Every visible text of every frame the harness made that names a maximum.
local function Maximums(H)
 local out={}
 for _,f in ipairs(H.frames or {}) do
  local list={f}
  for _,r in ipairs(f.regions or {}) do list[#list+1]=r end
  for _,r in ipairs(list) do
   local text=Visible(r) and r.GetText and r:GetText() or nil
   if type(text)=='string' then
    for _,w in ipairs(WORDS) do if text:find(w,1,true) then out[#out+1]=text;break end end
   end
  end
 end
 return out
end

for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 local name=language or 'enUS'
 for _,phase in ipairs({'idle','paused'}) do
  local tag=name..' '..phase..': '
  local ok,err=pcall(function()
   local H,f,mini=World(language)
   if phase=='paused' then
    Nexus.SessionPause.Pause();H.Advance(1)
    check(Nexus.SessionPause.IsPaused()==true,tag..'fixture: the session is paused')
   end
   Redraw()
   local Loc=Nexus.Localization
   check(Loc.ActiveLanguage()==name,tag..'fixture: the session language',Loc.ActiveLanguage())
   local pack=language and Nexus.LocalizationPacks[language].entries or nil
   local idle=pack and pack['orb.status.run_idle'] or NEW_IDLE
   local open=pack and pack['orb.status.mini_open_to_start'] or NEW_MINI
   if pack then
    check(idle~=NEW_IDLE and open~=NEW_MINI,tag..'the pack has its own entries',tostring(idle)..' | '..tostring(open))
   end
   -- EXPECT: no visible text names a maximum.
   local found=Maximums(H)
   check(#found==0,tag..'no visible Orb text names a maximum',table.concat(found,' || '))
   -- EXPECT: the two idle texts are the session's own.
   local status=f.status and Visible(f.status) and f.status:GetText() or ''
   if phase=='paused' then
    local line=f.startWhy and Visible(f.startWhy) and f.startWhy:GetText() or ''
    local reason=line:sub(#Loc.Text('orb.label.start_reason')+2)
    -- The reason is said once, on the Start line; the box keeps its headline.
    check(reason~='' and status~='' and not status:find(reason,1,true) and not status:find(idle,1,true),
     tag..'the Start line gives the reason once; the status box says neither it nor run_idle',status..' | '..line)
   else
    check(status:find(idle,1,true)~=nil,tag..'the status box says run_idle',status)
   end
   local reason=NexusOrbMini and NexusOrbMini.reason
   local shown=reason and Visible(reason) and reason:GetText() or ''
   check(shown:find(open,1,true)~=nil,tag..'the mini reason says mini_open_to_start',shown)
   -- GUARD: English bytes; the runtime's raw reason is the book's lookup text.
   if not language then
    check((phase=='paused' or status:find(NEW_IDLE,1,true)~=nil) and shown==NEW_MINI,tag..'English shows the new English',status..' | '..shown)
   else
    check(not status:find(NEW_IDLE,1,true) and shown~=NEW_MINI,tag..'never the English',status..' | '..shown)
   end
   local st=Nexus.OrbRuntime and Nexus.OrbRuntime.Status and Nexus.OrbRuntime.Status()
   check(type(st)=='table' and st.state=='IDLE',tag..'fixture: the earlier runtime is idle',type(st)=='table' and st.state or st)
   check(type(st)=='table' and st.reason==NEW_IDLE,tag..'the runtime keeps one idle English reason, the book key',type(st)=='table' and st.reason or st)
   -- GUARD: the maximum controls stay hidden.
   for _,k in ipairs({'limitLabel','limit','max'}) do
    check(f[k]~=nil and not Visible(f[k]),tag..'the '..k..' control exists and stays hidden')
   end
  end)
  check(ok,tag..'the scenario runs',err)
 end
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('orb_idle_no_maximum: '..#failures..' failure(s) of '..checks)
end
print('orb_idle_no_maximum: '..checks..' checks OK')
