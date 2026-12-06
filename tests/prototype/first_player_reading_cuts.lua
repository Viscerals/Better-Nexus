-- The five first-player reading cuts (owner decision after the reading
-- audit of the native first-time-player walkthrough): what is shown, and
-- that nothing acts.
--  1 Login warning: "Auto is OFF and stays OFF", then the whole overwrite
--    and spent-Orb risk; the level 80 paragraph only where Auto is turned on.
--    (overwrite_warning_welcome and l10n_ui_guide P2 hold the exact bodies.)
--  2 Welcome: the instruction stands above the two choices; one reassurance.
--  3 Practice pick: one instruction, the simulated banner, no second
--    instruction slot or footer hint; a pick still reports WHAT HAPPENED.
--  4 Look-around finish: nothing changed; its own two steps only; the next
--    thing offered is Set up Nexus, which opens Welcome with that route
--    chosen. The setup route's summary is unchanged.
--  5 Orb window: Start/Stop and that one unanswered redraw may be sent once
--    more and can spend another Orb; the 20 seconds stay in Help.
-- Every language: the five changed texts are the session pack's own entries
-- (no English fallback) and fit the catalog's 256-byte text limit.
-- Synthetic offline evidence only; no client was read.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function plain(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local H
local function Boot(language)
 Nexus=nil;NexusDB=language and {settings={uiLanguage=language}} or nil
 WishlistRealizerDB=nil;SlashCmdList=nil;NexusGuidedSetup=nil;NexusOrbPanel=nil
 H=dofile('tests/prototype/harness.lua')
 H.Boot()
end
local function Shown() return plain(Nexus.GuidedSetupUI.VisibleText() or '') end
local function Buttons()
 local out={}
 for _,c in ipairs(NexusGuidedSetup.children or {}) do
  if c.kind=='Button' and c:IsShown() and (c:GetText() or '')~='' then out[plain(c:GetText())]=c end
 end
 return out
end
local function Count(text,needle)
 local n,from=0,1
 while true do
  local a,b=text:find(needle,from,true)
  if not a then return n end
  n=n+1;from=b+1
 end
end
local function Effects() return #H.actions..'/'..#H.sent..'/'..tostring(Nexus.RecomputeStats().autoEnabled) end

Boot(nil)
local G,U=Nexus.GuidedSetup,Nexus.GuidedSetupUI
local before=Effects()
check(Nexus.Help.OpenGuide() and NexusGuidedSetup:IsShown() and G.StepId()=='welcome','fixture: the coach opens at Welcome')
U.Render()
-- 2 Welcome.
local t=Shown()
local ask=t:find('Pick how you want to start.',1,true)
local define=t:find('A Wishlist lists the Echoes you want.',1,true)
check(ask and define and define<ask and Count(t,'Pick how you want to start.')==1,
 '2: the one instruction follows the two terms and is said once: '..t)
check(Count(t,'Nothing changes in game until you confirm a step.')==1
 and not t:find('never assigns, spends Orbs, sends data, or changes Auto',1,true)
 and not t:find('WHAT YOU WILL SEE',1,true),'2: one reassurance and no second instruction slot: '..t)
local b=Buttons()
check(b['Set up Nexus'] and b['Just look around'] and b['Continue'] and not b['Continue']:IsEnabled(),
 '2: both routes are offered and Continue waits for a choice')
b['Just look around']:Click();U.Render()
t=Shown()
check(t:find('WHAT HAPPENED',1,true) and not t:find('Pick how you want to start.',1,true) and Buttons()['Continue']:IsEnabled(),
 '2: after the choice the step says what happened and Continue is offered: '..t)
-- 3 Practice pick.
Buttons()['Continue']:Click();U.Render()
check(G.StepId()=='manual','fixture: the look-around\'s second step is the practice pick')
t=Shown()
check(Count(t,'Click an Echo to practice. Nothing is picked in game.')==1
 and Count(t,'SIMULATED PREVIEW - NOTHING IS CHOSEN IN GAME')==1
 and Count(t,'Nexus marks the Echo your Wishlist wants. You still choose.')==1,'3: one instruction, the banner and what the mark means: '..t)
check(not t:find('Try it below',1,true) and not t:find('A sample recommendation appears below',1,true)
 and not t:find('Try one pick in the preview',1,true) and not t:find('WHAT YOU WILL SEE',1,true),
 '3: no second or third instruction: '..t)
b=Buttons()
check(b['Continue'] and not b['Continue']:IsEnabled() and b['Skip for now'] and b['Sample Ember'],'3: Continue waits; Skip and the sample cards are offered')
b['Sample Frost']:Click();U.Render()
t=Shown()
check(t:find('WHAT HAPPENED',1,true) and Buttons()['Continue']:IsEnabled(),'3: a pick reports what happened and Continue is offered: '..t)
check(Effects()==before,'3: the practice pick acts on nothing and leaves Auto as it was ('..Effects()..')')
-- 4 Look-around finish.
G.GoTo('summary');U.Render()
t=Shown()
check(Count(t,'Nothing was set up or changed.')==1 and not t:find('Run the guide again',1,true),'4: it says nothing changed, once: '..t)
check(not t:find('Not part of a look-around',1,true) and not t:find('Pick the Saved Build',1,true)
 and not t:find('Assign & confirm',1,true) and not t:find('Only steps Nexus confirmed',1,true)
 and t:find('Read a recommendation',1,true) and t:find('Auto (optional)',1,true)
 and t:find('This guide sent nothing and used no Orbs.',1,true),'4: its own two steps only, and that nothing was sent: '..t)
b=Buttons()
check(b['Set up Nexus'] and not b['Run the guide again'] and b['Close guide'],'4: Set up Nexus and Close guide are offered')
b['Set up Nexus']:Click();U.Render()
check(G.StepId()=='welcome' and G.State().path=='new' and Buttons()['Continue']:IsEnabled(),
 '4: Set up Nexus opens Welcome with the setup route chosen; Continue is the player\'s ('..tostring(G.StepId())..', '..tostring(G.State().path)..')')
check(Effects()==before,'4: the route change acts on nothing and leaves Auto as it was ('..Effects()..')')
-- The setup route's summary is as it was.
for _=1,6 do local skip=Buttons()['Skip for now'] or Buttons()['Continue'];if skip and G.StepId()~='summary' then skip:Click();U.Render() end end
check(G.StepId()=='summary','fixture: the setup route reaches its summary ('..tostring(G.StepId())..')')
for _=1,6 do U.ScrollBy(-100000) end
t=''
for _=1,12 do t=t..'\n'..Shown();U.ScrollBy(120);U.Render() end
check(t:find('Choose a Wishlist',1,true) and t:find('Pick the Saved Build',1,true) and t:find('Assign & confirm',1,true)
 and t:find('Only steps Nexus confirmed are marked done',1,true),'4: the setup summary keeps its five rows and its rule: '..t:sub(1,600))
local replay
for _=1,12 do replay=replay or Buttons()['Run the guide again'];U.ScrollBy(-120);U.Render() end
U.ScrollBy(100000);U.Render()
replay=replay or Buttons()['Run the guide again']
check(replay~=nil and Buttons()['Set up Nexus']==nil,'4: the setup summary keeps Run the guide again')
NexusGuidedSetup:Hide()
-- 5 Orb window.
SlashCmdList.NEXUS('orbs');H.Advance(.5);Nexus.OrbPanel.Refresh()
local line=plain(NexusOrbPanel.balance:GetText())
check(line:find('Start rolls until your Wishlist goal is met, you press Stop, or no Orb can be used safely. One unanswered redraw may be sent once more, which can spend another Orb.',1,true)
 and not line:find('20',1,true),'5: the Orb window keeps Start, Stop and the one redraw that can spend another Orb, without the timing: '..line)
check(Nexus.Localization.Text('help.body.orbs_run_steps_5'):find('20 seconds',1,true),'5: Help keeps the 20 seconds')
check(NexusOrbPanel.start:IsShown() and NexusOrbPanel.stop:IsShown(),'5: Start and Stop are shown')
check(Effects()==before,'5: opening the Orb window acts on nothing ('..Effects()..')')

-- Every language: the pack's own entries, within the text limit, rendered.
local KEYS={'consent.body.onboarding_choices','guide.body.sim_body','guide.body.why_manual','guide.body.finish_sub_explore','orb.status.run_until_goal'}
for _,language in ipairs({'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 Boot(language)
 local L=Nexus.Localization
 check(L.ActiveLanguage()==language,language..': fixture: the session language')
 local pack=Nexus.LocalizationPacks[language].entries
 for _,key in ipairs(KEYS) do
  local text,source=L.Text(key)
  check(source=='candidate' and text==pack[key] and text~=Nexus.LocalizationEnglish[key],language..': '..key..' is the pack\'s own entry ('..tostring(source)..')')
  check(#text<=L.MAX_TEXT_BYTES,language..': '..key..' fits the text limit ('..#text..')')
 end
 check(not pack['orb.status.run_until_goal']:find('20',1,true) and pack['help.body.orbs_run_steps_5']:find('20',1,true),
  language..': the 20 seconds are in Help, not on the Orb window line')
 check(pack['orb.status.run_until_goal']:find(pack['orb.button.start'],1,true) and pack['orb.status.run_until_goal']:find(pack['orb.button.stop'],1,true),
  language..': the Orb line names the pack\'s own Start and Stop labels')
 Nexus.Help.OpenGuide();Nexus.GuidedSetupUI.Render()
 Nexus.GuidedSetup.SetPath('explore');Nexus.GuidedSetup.GoTo('manual');Nexus.GuidedSetupUI.Render()
 local shown=plain(Nexus.GuidedSetupUI.VisibleText() or '')
 check(shown:find(pack['guide.body.sim_body'],1,true) and shown:find(pack['guide.body.why_manual'],1,true),language..': the practice step shows both pack entries')
 Nexus.GuidedSetup.GoTo('summary');Nexus.GuidedSetupUI.Render()
 shown=plain(Nexus.GuidedSetupUI.VisibleText() or '')
 check(shown:find(pack['guide.body.finish_sub_explore'],1,true) and not shown:find(pack['guide.body.finish_explore'],1,true),
  language..': the look-around finish shows its short line and no setup rows')
 local setup=false
 for _,c in ipairs(NexusGuidedSetup.children or {}) do
  if c.kind=='Button' and c:IsShown() and plain(c:GetText() or '')==pack['guide.title.welcome_paths_new_title'] then setup=true end
 end
 check(setup,language..': the look-around finish offers the pack\'s own "Set up Nexus"')
end
print('PASS first_player_reading_cuts checks='..checks)
