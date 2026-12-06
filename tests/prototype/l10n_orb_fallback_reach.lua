-- Reach of the ten Orb fallback sentences added to the Orb phrase book in this
-- release (ui/OrbPanel.lua ORB_REMAINDER): which of them real product code can
-- put on the visible Orb UI, in a pseudo session, and which it cannot.
-- tests/prototype/orb_reason_languages.lua checks all ten at the display
-- function only (its UNREACHED list); this file drives the four that have a
-- route through the unchanged engine and adapter, and records why the other
-- six have none. Nothing here replaces or patches Nexus code: every trigger is
-- a value or a function of the fake game (the ProjectEbonhold services of
-- tests/prototype/orbs_support.lua, or the game global IsAddOnLoaded).
--
-- REACHED, only under a host fault (4). Each is a refusal the adapter makes at
-- its send boundary when the game's memory disagrees with the read it made a
-- moment before, or when its state check throws. A consistent host cannot show
-- them: the adapter's Read of the same data refuses first with its own
-- sentence (checked below as the controls). The fake game is therefore made
-- inconsistent on purpose; whether the real client can ever be is not known
-- and is not claimed.
--   orb.adapter.spend_choice_open        updated client; the choice getter
--     answers "none" while Perks.currentChoice holds a card (RunAdmission
--     "spend" at O.Spend's host boundary).
--   orb.adapter.client_unreadable        updated client; the getter answers
--     "none" while Perks.currentChoice is not a table.
--   orb.adapter.choice_not_three_cards   updated client; an Orb offer whose
--     getter gives three cards while Perks.currentChoice holds a fourth
--     (RunAdmission "choice" inside O.Select).
--   orb.adapter.redraw_state_check_failed  IsAddOnLoaded throws inside the
--     redraw's own validation, after the engine's read of the same pass passed.
-- EXPECT for each: the engine keeps the adapter's English sentence as its
--   reason; the Orb window's status box, the main-panel Orb strip and the mini
--   panel's reason, each visible, show the session pack's entry for the key.
-- GUARD for each: without the fault the same steps show another sentence on
--   every one of those surfaces; with the key's entry missing from the pack the
--   same fault shows the exact English, which the pseudo scan reports.
--
-- NO ROUTE (6). Read against core/OrbRuntime.lua and core/OrbAdapter.lua at
-- 2d48f8e2; reaching any of them needs Nexus code replaced, which no test here
-- does, so they stay without display evidence beyond the display function:
--   orb.runtime.auto_unavailable       said only when Nexus.GameAdapter.Orbs
--     is absent; core/OrbAdapter.lua sets it when it loads (checked below).
--   orb.runtime.auto_ownership_lost    said only when O.RunRebind refuses the
--     run's own token; only the run itself releases that token.
--   orb.runtime.auto_state_unreadable  the "err or ..." default of O.Read;
--     every nil return of O.Read carries its own sentence.
--   orb.runtime.auto_request_refused, auto_request_refused_unsent and
--   auto_request_unknown               the "why or ..." defaults of the
--     engine's send(); every refusal of O.Spend, O.Select and O.Redraw carries
--     its own sentence.
-- Synthetic offline evidence only; native NOT_RUN.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
local MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}

-- A fresh pseudo-session boot on the fake game, with the Orb window, the main
-- panel's Orb strip and the mini panel open (as orb_reason_languages does).
local function World(entries)
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 S.InstallBootHook(nil,entries)
 local H=dofile('tests/prototype/orbs_support.lua')
 assert(Nexus.Localization.ActiveLanguage()=='frFR','pseudo session')
 local orb=ProjectEbonhold.OrbService
 orb.CanRerollOffer=function() return H.O.charges>0 end
 orb.RerollOffer=function() H.actions[#H.actions+1]={'orb-redraw'};return true end
 -- The updated provider, as the game marks it (its loadout reader).
 ProjectEbonhold.PerkService.WantsMoreOfEcho=function() return false end
 H.OrbPlan({{spellId=410002,quality=2,stacks=1}})
 local ui={}
 ui.f=Nexus.OrbPanel.Show();H.Advance(.3)
 Nexus.Panel.Show();H.Advance(.3)
 ui.strip=NexusPanel._orbControls
 ui.mini=Nexus.OrbPanel.ShowMini();H.Advance(.3)
 return H,ui
end
-- Every surface redrawn without game time passing, so the sentence under test
-- is not replaced by the engine's next pass.
local function Redraw(ui)
 Nexus.OrbPanel.Refresh()
 if ui.strip and ui.strip.refresh then ui.strip.refresh() end
 ui.mini=Nexus.OrbPanel.ShowMini()
end
-- What a visible widget shows (its hover text when the box cut it), else nil.
local function Seen(widget)
 if not widget or not widget:IsVisible() then return nil end
 return rawget(widget,'_nexusFullText') or widget:GetText()
end
local function Surfaces(ui)
 return {['status box']=Seen(ui.f.status),['strip']=ui.strip and Seen(ui.strip.summary) or nil,
  ['mini reason']=Seen(ui.mini and ui.mini.reason)}
end

-- The four reached keys: the exact English the adapter writes (restated), the
-- steps a player-visible run takes, and the host fault put under them.
local CASES={
 {key='orb.adapter.spend_choice_open',english='An Echo choice is open. No Orb was spent.',
  fault=function(H)
   H.perks.currentChoice=H.Clone(MISS)
   ProjectEbonhold.PerkService.GetCurrentChoice=function() return nil end
  end},
 {key='orb.adapter.client_unreadable',english="The game's Echo choice state cannot be read. No Orb or choice was sent.",
  fault=function(H)
   H.perks.currentChoice=0
   ProjectEbonhold.PerkService.GetCurrentChoice=function() return nil end
  end},
 {key='orb.adapter.choice_not_three_cards',english='The Orb offer is not a complete three-card choice. No choice was sent.',
  steps=function(H) H.O.offer=true;H.Board(HIT) end,
  fault=function(H)
   local three=H.perks.currentChoice
   local four=H.Clone(three);four[4]={spellId=410006,quality=3}
   H.perks.currentChoice=four
   ProjectEbonhold.PerkService.GetCurrentChoice=function() return three end
  end},
 {key='orb.adapter.redraw_state_check_failed',english='The Orb state check failed. No redraw was sent.',
  steps=function(H) H.O.offer=true;H.Board(MISS) end,
  fault=function(H)
   -- Start asks once when it takes ownership; the redraw's validation is the
   -- second question of this click, and only that one fails.
   local real,asked=IsAddOnLoaded,0
   IsAddOnLoaded=function(...)
    asked=asked+1
    if asked==2 then IsAddOnLoaded=real;error('synthetic IsAddOnLoaded failure') end
    return real(...)
   end
  end},
}
local OPEN,CLOSE=S.OPEN,S.CLOSE

local function Run(c,entries,withFault)
 local H,ui=World(entries)
 if c.steps then c.steps(H) end
 if withFault then c.fault(H) end
 ui.f.start:Click()
 Redraw(ui)
 return H,ui,Nexus.OrbAuto.Status().reason
end

for _,c in ipairs(CASES) do
 local tag=c.key..': '
 local marked=OPEN..c.english..CLOSE
 -- EXPECT: the fault puts the pack's entry on every surface.
 local ok,err=pcall(function()
  local H,ui,reason=Run(c,nil,true)
  check(reason==c.english,tag..'the engine keeps the adapter\'s English sentence',reason)
  check(H.Count('orb-spend')==0 and H.Count('orb-redraw')==0 and H.Count('take')==0,tag..'the refusal sent nothing to the game')
  local shown=Surfaces(ui)
  for _,name in ipairs({'status box','strip','mini reason'}) do
   check(shown[name]==marked,tag..'the pack entry is visible on the '..name,shown[name])
  end
 end)
 check(ok,tag..'the faulted scenario runs',err)
 -- GUARD: the same steps on a consistent host never say it.
 ok,err=pcall(function()
  local _,ui,reason=Run(c,nil,false)
  check(reason~=c.english,tag..'a consistent host gives another reason',reason)
  for name,text in pairs(Surfaces(ui)) do
   check(text~=marked and not tostring(text):find(c.english,1,true),tag..'a consistent host does not show it on the '..name,text)
  end
 end)
 check(ok,tag..'the consistent scenario runs',err)
 -- GUARD: without the pack entry the same fault shows the English, unmarked.
 ok,err=pcall(function()
  local entries=S.PseudoEntries();entries[c.key]=nil
  local _,ui,reason=Run(c,entries,true)
  check(reason==c.english,tag..'the fault is the same without the entry',reason)
  local shown=Surfaces(ui)
  for _,name in ipairs({'status box','strip','mini reason'}) do
   check(shown[name]==c.english and S.LooksUntranslated(shown[name])~=nil,
    tag..'a missing entry shows the unmarked English on the '..name,shown[name])
  end
 end)
 check(ok,tag..'the missing-entry scenario runs',err)
end

-- NO ROUTE: the one fact of that list a test can state. The other five rest on
-- the reading in the header; they are not shown here and nothing counts them.
do
 World(nil)
 check(type(Nexus.GameAdapter)=='table' and type(Nexus.GameAdapter.Orbs)=='table'
  and type(Nexus.GameAdapter.Orbs.Read)=='function','the Orb adapter is present after a boot (auto_unavailable has no route)')
end

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_orb_fallback_reach: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print('PASS l10n_orb_fallback_reach checks='..checks..' reached=4 (host fault only) no_route=6 (synthetic offline; native NOT_RUN)')
