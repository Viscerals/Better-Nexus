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
--
-- The A + B prototype's handoff, in each language. EXPECT (fails at
-- 3382a5a5, where the look-around Finish's primary action was Close guide
-- and the panel had no setup button): the look-around Finish says nothing
-- was set up or changed, its primary action is the setup row's own title
-- and Close guide a link beside it; that action returns to Welcome with the
-- setup route chosen, done by nothing and with no step marked; the panel's
-- Set up Nexus (GuidedSetupUI.ShowSetup) does the same from a look-around
-- place, chooses the setup route at a fresh Welcome, leaves a setup under
-- way at its step and refuses over an open Auto warning. GUARD: none of it
-- acts, sends or turns Auto ON.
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
 -- The look-around Finish hands over to the real setup.
 local f=NexusGuidedSetup
 local function Chosen()
  for _,c in ipairs(f.children or {}) do
   if c.kind=='Button' and c:IsShown() and c.radio and c.radio:IsShown() and c.radio:GetChecked() then
    return ((c:GetText() or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''))
   end
  end
 end
 local function Passive() return #H.actions==beforeActions and #H.sent==beforeSends and not Nexus.RecomputeStats().autoEnabled end
 local function AtWelcomeOnSetup(why)
  local s=G.State()
  check(f:IsShown() and G.StepId()=='welcome' and s.path=='new' and Chosen()==title and next(s.skipped or {})==nil and Passive(),
   language..': '..why..': Welcome with the setup route chosen, no step marked, nothing done',tostring(G.StepId())..' / '..tostring(s.path))
 end
 G.SetPath('explore');G.GoTo('summary');U.Render()
 local finish=Loc.Text('guide.button.finish')
 check((U.VisibleText() or ''):find(Loc.Text('guide.body.finish_sub_explore'),1,true)~=nil,
  language..': the look-around Finish says nothing was set up or changed')
 check(f.next:IsShown() and f.next:GetText()==title and f.next._nexusPrimary==true,
  language..': its primary action is Set up Nexus',f.next:GetText())
 check(f.skip:IsShown() and f.skip:GetText()==finish and f.skip._nexusPrimary~=true,language..': Close guide is a link beside it',f.skip:GetText())
 f.next:Click()
 AtWelcomeOnSetup('Set up Nexus on the look-around Finish')
 -- The setup route's own Finish keeps Close guide as its action.
 G.GoTo('summary');U.Render()
 check(f.next:IsShown() and f.next:GetText()==finish,language..': the Finish of the setup route still closes the guide',f.next:GetText())
 -- The panel's Set up Nexus: the same hand-over from a look-around place...
 G.SetPath('explore');G.GoTo('manual');f:Hide()
 check(U.ShowSetup()==true,language..': Set up Nexus on the panel opens the coach')
 AtWelcomeOnSetup('Set up Nexus on the panel, from a look-around place')
 -- ...a setup under way resumes at its step...
 G.GoTo('target');f:Hide()
 check(U.ShowSetup()==true and f:IsShown() and G.StepId()=='target' and G.State().path=='new' and Passive(),
  language..': a setup under way resumes at its step',G.StepId())
 -- ...a fresh Welcome has the setup route chosen...
 G.Replay();f:Hide()
 check(G.State().path==nil,language..': fixture: a fresh Welcome has no route')
 check(U.ShowSetup()==true,language..': Set up Nexus on the panel opens a fresh coach')
 AtWelcomeOnSetup('Set up Nexus on the panel, at a fresh Welcome')
 -- ...and nothing is reset over an Auto warning that waits for its answer.
 G.SetPath('explore');f:Hide()
 local isOpen=Nexus.OverwriteWarning.IsOpen
 Nexus.OverwriteWarning.IsOpen=function() return true end
 local shown,why=U.ShowSetup()
 Nexus.OverwriteWarning.IsOpen=isOpen
 check(shown==false and why=='warning-open' and not f:IsShown() and G.State().path=='explore',
  language..': over an open Auto warning Set up Nexus opens nothing and resets nothing',tostring(why))
 if NexusGuidedSetup then NexusGuidedSetup:Hide() end
end

if #failures>0 then
 for _,failure in ipairs(failures) do realPrint('FAIL '..failure) end
 error('guide_one_setup_route: '..#failures..' failure(s)')
end
realPrint('guide_one_setup_route: ok')
