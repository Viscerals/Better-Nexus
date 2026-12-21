-- Nexus: tests/prototype/orb_usage_reference_wording.lua
-- Two Orb texts outside the Orb window still described the earlier runtime
-- after Start/Stop replaced it (found reviewing test.9137, 2026-12-02):
-- * the hover of the mini panel's usage line (orb.tooltip.mini_usage): "Orbs
--   this run has used, against its current approved maximum." A Start/Stop
--   run has no maximum and leaves that line empty (ui/OrbPanel.lua
--   miniUsage); only a run kept from an earlier version is counted against
--   its maximum there.
-- * the setup coach's Orbs reference topic
--   (guide.body.reference_topics_orbs_paras_1/2): "... or using Max spends
--   nothing." and "... within the maximum you approve. Closing the window
--   does not stop a run: use Pause or Stop." There is no Max, no maximum and
--   no Orb Pause; Start rolls until the goal is met, Stop is pressed or no Orb
--   can be used safely, and closing the window leaves the run going
--   (the window's OnHide stops nothing).
--
-- EXPECT (fails at d2a31a4a): in English and the six languages, the coach's
-- Orbs topic, opened through its own Reference and topic buttons, shows the
-- session's two paragraphs whole, with no maximum, Max or Pause in them; the
-- usage line's own hover (its OnEnter) shows the session's mini_usage text
-- whole, which claims no approval.
-- GUARD: English shows the new English byte for byte (restated here), and
-- core/UserText.lua's guide copy says the same; each pack shows its own
-- entry, never the English; while a Start/Stop run is active the usage line
-- is empty and its hover still explains it; closing the Orb window leaves
-- the run active.
-- Synthetic; no game client: wording quality, fit and glyphs are native and
-- human evidence this does not give.
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local NEW_USAGE='Orbs used against its maximum by a run kept from an earlier version. A Start/Stop run has no maximum and leaves this line empty. Unavailable means it could not be read; it is not 0.'
local NEW_PARA1='Orb runs are optional and separate from setup. Opening the Orbs window or reading it spends nothing.'
local NEW_PARA2='A run spends Orbs only after you press Start. It rolls until your Wishlist goal is met, you press Stop, or no Orb can be used safely. Closing the window does not stop a run: press Stop to end it.'
-- Words the topic must not use, in each language's own form: a maximum
-- (stems), the old Max button and the old Orb Pause.
local TOPIC_GONE={
 enUS={'aximum','Max','Pause'},frFR={'aximum','Max','Pause'},deDE={'aximum','Max','Pause'},
 esES={'áxim','Máx','Pausar'},plPL={'aksim','Maks','Wstrzymaj'},ptBR={'áxim','Máx','Pausar'},
 ruRU={'аксим','Макс','Пауза'}}
-- The approval the earlier runtime asked for, in each language's own form.
local APPROVAL={enUS='approv',frFR='approuv',deDE='genehmigt',esES='aprob',plPL='zatwierdz',ptBR='aprov',ruRU='одобрен'}

local function Reset()
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 NexusGuidedSetup=nil;NexusGuidedSetupEscape=nil;NexusQuickStart=nil;NexusQuickStartEscape=nil;NexusHelpWindow=nil
end
local function World(language)
 Reset()
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/orbs_support.lua')
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 return H
end
local function Visible(r) local ok,v=pcall(function() return r:IsVisible() end) return ok and v and true or false end
local function Has(list,text)
 for _,t in ipairs(list) do if t==text then return true end end
 return false
end

-- The coach's visible text regions after Reference, then the Orbs topic.
local function CoachTopic(T)
 local U=Nexus.GuidedSetupUI
 U.Show()
 local g=_G.NexusGuidedSetup
 local function Button(match)
  for _,c in ipairs(g and g.children or {}) do
   if c.kind=='Button' and c:IsShown() then
    local t=c:GetText() or ''
    if match(t) then return c end
   end
  end
 end
 local reference=Button(function(t) return t==T('guide.button.help') end)
 if not reference then return nil,'no Reference button' end
 reference:Click()
 local title=T('guide.title.reference_topics_orbs_title')
 local topic=Button(function(t) return t:find(title,1,true)~=nil end)
 if not topic then return nil,'no Orbs topic row' end
 topic:Click()
 local texts={}
 for _,fs in ipairs(U.TextRegions()) do
  if Visible(fs) and (fs:GetText() or '')~='' then texts[#texts+1]=fs:GetText() end
 end
 return texts
end

-- The usage line's own hover: what its OnEnter puts in the game tooltip.
local function UsageHover(f)
 local lines={}
 local set,add,show=GameTooltip.SetText,GameTooltip.AddLine,GameTooltip.Show
 GameTooltip.SetText=function(self,t,...) lines[#lines+1]=tostring(t or '');return set(self,t,...) end
 GameTooltip.AddLine=function(self,t,...) lines[#lines+1]=tostring(t or '') end
 GameTooltip.Show=function(self,...) self._shownByTest=true;return show(self,...) end
 GameTooltip._shownByTest=false
 local hit=f.usageHit
 local enter=hit and hit:GetScript('OnEnter')
 if enter then enter(hit) end
 local shown=GameTooltip._shownByTest
 GameTooltip.SetText,GameTooltip.AddLine,GameTooltip.Show=set,add,show
 return lines,shown,enter~=nil
end

-- core/UserText.lua's guide copy (the English source of the coach).
do
 local H=World(nil)
 local topics=Nexus.UserText.Guide.reference.topics
 local paras
 for _,t in ipairs(topics) do if t.page=='orbs' then paras=t.paras end end
 check(type(paras)=='table' and paras[1]==NEW_PARA1 and paras[2]==NEW_PARA2,
  'UserText guide: the Orbs topic says the new English',paras and table.concat(paras,' | '))
end

for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 local name=language or 'enUS'
 local ok,err=pcall(function()
  local H=World(language)
  local L=Nexus.Localization
  check(L.ActiveLanguage()==name,name..': fixture: the session language',L.ActiveLanguage())
  local T=function(key) return (L.Text(key)) end
  local para1,para2,usage=T('guide.body.reference_topics_orbs_paras_1'),T('guide.body.reference_topics_orbs_paras_2'),T('orb.tooltip.mini_usage')
  if language then
   check(para1~=NEW_PARA1 and para2~=NEW_PARA2 and usage~=NEW_USAGE,name..': the pack has its own entries',para1)
  else
   check(para1==NEW_PARA1 and para2==NEW_PARA2 and usage==NEW_USAGE,name..': English is the new English',para1..' | '..para2..' | '..usage)
  end

  -- The coach's Orbs topic, through its own buttons.
  local texts,why=CoachTopic(T)
  if check(texts~=nil,name..': fixture: the coach opens its Orbs topic',why) then
   check(Has(texts,para1),name..': the topic shows paragraph 1 whole',para1)
   check(Has(texts,para2),name..': the topic shows paragraph 2 whole',para2)
   for _,w in ipairs(TOPIC_GONE[name]) do
    check(not para1:find(w,1,true) and not para2:find(w,1,true),name..': the topic names no '..w,para1..' | '..para2)
   end
   -- Paragraph 2 names the window's own Start and Stop buttons (Stop ends
   -- the run; closing the window does not).
   local start,stop=T('orb.button.start'),T('orb.button.stop')
   check(para2:find(start,1,true)~=nil and para2:find(stop,1,true)~=nil,
    name..': paragraph 2 names the session\'s Start and Stop buttons',start..' / '..stop..' | '..para2)
  end
  if _G.NexusGuidedSetup then NexusGuidedSetup:Hide() end

  -- The mini panel's usage hover, idle.
  local mini=Nexus.OrbPanel.ShowMini();H.Advance(.3)
  local f=_G.NexusOrbMini
  if check(f~=nil and f.usage~=nil,name..': fixture: the mini panel and its usage line') then
   local lines,shown,has=UsageHover(f)
   check(has and shown,name..': fixture: the usage line has a hover and it is shown')
   check(Has(lines,usage),name..': the usage hover says mini_usage whole',table.concat(lines,' || '))
   check(not usage:find(APPROVAL[name],1,true),name..': the usage hover claims no approval',usage)
  end

  -- A Start/Stop run: the usage line is empty and its hover still explains it;
  -- closing the Orb window leaves the run active.
  -- Started with no offer on screen: the run waits for the Orb offer
  -- (orb_reason_languages' auto_wait_offer trigger).
  local panel=Nexus.OrbPanel.Show();H.Advance(.3)
  panel.start:Click();H.Advance(3)
  local auto=Nexus.OrbAuto
  if check(auto.Active()==true,name..': fixture: a Start/Stop run is active',auto.Status().state) then
   Nexus.OrbPanel.ShowMini();H.Advance(.3)
   check((f.usage:GetText() or '')=='',name..': the usage line is empty during a Start/Stop run',f.usage:GetText())
   local lines=UsageHover(f)
   check(Has(lines,usage),name..': its hover still says mini_usage',table.concat(lines,' || '))
   -- The window's own Close button.
   if check(panel.closeButton~=nil and panel.closeButton:IsShown(),name..': fixture: the Orb window has its Close button') then
    panel.closeButton:Click();H.Advance(1)
   end
   check(not panel:IsShown(),name..': fixture: the Orb window closed')
   check(auto.Active()==true,name..': closing the Orb window leaves the run active',auto.Status().state)
   auto.Stop()
  end
 end)
 check(ok,name..': the scenario runs',err)
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('orb_usage_reference_wording: '..#failures..' failure(s) of '..checks)
end
print('orb_usage_reference_wording: '..checks..' checks OK')
