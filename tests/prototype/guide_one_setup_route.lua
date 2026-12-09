-- Nexus: tests/prototype/guide_one_setup_route.lua
-- The guided setup coach's Welcome step offered "New to Nexus" and "I
-- already have a Saved Build", which chose the same seven steps (independent
-- first-use review, rank 2). It now offers one localized setup action, "Set
-- up Nexus", beside "Just look around".
--
-- TRACE at d6792bde. core/UserText.lua T.Guide.welcome.paths held three rows;
-- core/GuidedSetup.lua gave 'new' and 'existing' the same G.STEPS and only
-- 'explore' G.EXPLORE; nothing else read the difference.
--
-- SETUP: real TOC boots over the synthetic harness, one per language, the
-- language set in the saved settings before the boot; the coach opened
-- through Help (Help.OpenGuide, as Help, /nexus guide and the Setup menu do).
-- EXPECT (fails at d6792bde): in each of the seven languages the Welcome
-- step shows the session pack's setup row and "Just look around", and
-- neither persona title ("New to Nexus", "I already have a Saved Build" in
-- that language).
-- GUARD: the setup route is the seven setup steps and "Just look around"
-- the four-step lesson, as before; a place kept as 'existing' (before the
-- merge) is still read as the setup route and is not rewritten by showing
-- the coach; English shows the English base.
-- Synthetic; no game client. The six translations are draft wording,
-- checked by model only.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local realPrint=print
local function Boot(language)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusHelpWindow=nil
 NexusGuidedSetup=nil;NexusQuickStart=nil
 print=realPrint
 local H=dofile('tests/prototype/harness.lua')
 if language then NexusDB={settings={uiLanguage=language}} end
 H.Boot()
 print=function() end
 if H.AcknowledgeOverwriteWarnings then H.AcknowledgeOverwriteWarnings() end
 Nexus.Panel.Show();H.Advance(1)
 if NexusQuickStart and NexusQuickStart:IsShown() then NexusQuickStart:Hide() end
 return H
end

-- The two persona titles each language showed before.
local PERSONAS={
 enUS={'New to Nexus','I already have a Saved Build'},
 frFR={'Nouveau sur Nexus',"J'ai déjà un Saved Build"},
 deDE={'Neu bei Nexus','Ich habe schon einen Saved Build'},
 esES={'Soy nuevo en Nexus','Ya tengo un Saved Build'},
 plPL={'Nowy w Nexus','Mam już Saved Build'},
 ptBR={'Novo no Nexus','Já tenho um Saved Build'},
 ruRU={'Впервые в Nexus','У меня уже есть Saved Build'},
}
local function Same(list,want)
 if #list~=#want then return false end
 for i=1,#want do if list[i]~=want[i] then return false end end
 return true
end

for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 local H=Boot(language~='enUS' and language or nil)
 local Loc=Nexus.Localization
 local pack=language~='enUS' and Nexus.LocalizationPacks[language].entries or nil
 local G,U=Nexus.GuidedSetup,Nexus.GuidedSetupUI
 check(language=='enUS' or Loc.ActiveLanguage()==language,language..': fixture: the session language',Loc.ActiveLanguage())
 local opened=Nexus.Help.OpenGuide()
 check(opened and NexusGuidedSetup and NexusGuidedSetup:IsShown(),language..': Help opens the coach')
 check(G.StepId()=='welcome',language..': the coach starts at its Welcome step',G.StepId())
 U.Render()
 -- The shown choice rows (buttons with their radio mark shown) and the
 -- coach's text regions, as the player sees them.
 local rows={}
 for _,c in ipairs(NexusGuidedSetup.children or {}) do
  if c.kind=='Button' and c:IsShown() and c.radio and c.radio:IsShown() then
   rows[#rows+1]=(c:GetText() or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
  end
 end
 local shown=(table.concat(rows,'\n')..'\n'..(U.VisibleText() or '')):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
 check(#rows==2,language..': the Welcome step shows exactly two choices',#rows)
 local title,source=Loc.Text('guide.title.welcome_paths_new_title')
 local desc=Loc.Text('guide.body.welcome_paths_new_desc')
 local look=Loc.Text('guide.title.welcome_paths_explore_title')
 if pack then
  check(source=='candidate' and title==pack['guide.title.welcome_paths_new_title'],language..': the setup row is the pack\'s own entry',source)
 else
  check(title=='Set up Nexus','enUS: the setup row reads Set up Nexus',title)
 end
 check(shown:find(title,1,true)~=nil and shown:find(desc,1,true)~=nil,language..': the Welcome step shows the setup row',title)
 check(shown:find(look,1,true)~=nil,language..': the Welcome step shows Just look around',look)
 for _,persona in ipairs(PERSONAS[language]) do
  check(not shown:find(persona,1,true),language..': the Welcome step no longer shows "'..persona..'"')
 end
 check(not Loc.Has('guide.title.welcome_paths_existing_title') and not Loc.Has('guide.body.welcome_paths_existing_desc'),
  language..': the retired row\'s keys are gone from the catalog')
 -- The routes: setup is the seven setup steps, Just look around the lesson.
 check(G.SetPath('new') and Same(G.Order(),G.STEPS) and #G.Order()==7,language..': the setup route is the seven setup steps')
 check(G.SetPath('explore') and Same(G.Order(),G.EXPLORE) and #G.Order()==4,language..': Just look around is the four-step lesson')
 -- A place kept as 'existing' before the merge: still the setup route, not
 -- rewritten by showing the coach.
 local tourWords=({enUS='4 steps',frFR='4 étapes',deDE='4 Schritte',esES='4 pasos',plPL='4 kroki',ptBR='4 etapas',ruRU='4 шага'})[language]
 check(shown:find(tourWords,1,true),language..': the four-step tour is labeled before choosing')
 G.GoTo('summary'); U.Render()
 local lessonTitle=Loc.Text('guide.title.finish_lessons_orbs_title')
 local beforeActions,beforeSends=#H.actions,#H.sent
 for _,c in ipairs(NexusGuidedSetup.children or {}) do
  if c.kind=='Button' and c:IsShown() and (c:GetText() or ''):find(lessonTitle,1,true) then c:Click(); break end
 end
 local lesson=U.VisibleText() or ''
 local copy=Loc.Text('guide.body.finish_lessons_orbs_lines_2')
 local stop=Loc.Text('orb.button.stop')
 check(lesson:find(copy,1,true) and copy:find(stop,1,true),language..': the inline Orb lesson names the localized Stop control')
 if language=='enUS' then
  check(not shown:find('Step 1 of 7',1,true) and not shown:find('Seven short steps',1,true),'enUS: no setup-only total before route selection')
  check(lesson:find('Step 4 of 4',1,true),'enUS: the tour totals four steps after selection')
  check(lesson:find('Closing the window does not stop the run.',1,true),'enUS: the inline lesson explains that closing does not stop it')
 end
 for _,c in ipairs(NexusGuidedSetup.children or {}) do
  if c.kind=='Button' and c:IsShown() and (c:GetText() or ''):find(lessonTitle,1,true) then c:Click(); break end
 end
 check(not (U.VisibleText() or ''):find(copy,1,true),language..': Hide collapses the inline lesson')
 check(#H.actions==beforeActions and #H.sent==beforeSends and not Nexus.RecomputeStats().autoEnabled,language..': reading remains passive')
 check(G.SetPath('existing') and Same(G.Order(),G.STEPS),language..': a kept "existing" place is the setup route')
 U.Render()
 check(G.State().path=='existing',language..': showing the coach does not rewrite a kept "existing" place',G.State().path)
 if NexusGuidedSetup then NexusGuidedSetup:Hide() end
end

if #failures>0 then
 for _,failure in ipairs(failures) do realPrint('FAIL '..failure) end
 error('guide_one_setup_route: '..#failures..' failure(s)')
end
realPrint('guide_one_setup_route: ok')
