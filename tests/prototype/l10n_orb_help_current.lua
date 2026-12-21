-- Nexus: tests/prototype/l10n_orb_help_current.lua
-- Request of 2026-11-28: get all the languages working.
--
-- TRACE at b4bfcc89. The Orb rework (119d815b) rewrote the English of 32
-- Help, hover and FAQ texts: an Orb run has no maximum, no Pause, no Resume,
-- no Continue and no Recheck any more, and Start leaves ordinary Automation
-- as it is. 55f97d25 changed three more: the panel moves only while Shift is
-- held. No pack entry followed either change, so every language but English
-- still told the player to set and approve a maximum, to use Pause and
-- Resume, and to drag the panel without Shift.
--
-- SETUP: real TOC boots over the synthetic harness, one per language, the
-- language set in the saved settings before the boot.
-- EXPECT (fails at b4bfcc89): in each of the six languages, each of those
-- entries resolves from the session's pack and
--  * says nothing of a maximum where the English says nothing of one;
--  * names no Pause or Resume control where the English names none;
--  * names the Shift key where the English does (the two drag hovers and the
--    panel-size answer);
--  * names the Tome checkbox by the pack's own label where the English names
--    it;
--  and the Help window's Orbs page, opened as the player opens it, shows the
--  pack's "no maximum to set" step and no approved-maximum wording.
-- GUARD: an English session shows the English of each key; each entry keeps
-- its slash commands; the two entries that say there is no maximum, or no
-- Pause or Resume, still say so.
-- Synthetic; no game client. The wording is draft_unreviewed: this checks
-- named terms, not fluency or full equivalence.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local realPrint=print
local function Boot(language)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusHelpWindow=nil
 print=realPrint
 local L=dofile('tests/prototype/harness.lua')
 if language then NexusDB={settings={uiLanguage=language}} end
 L.Boot()
 print=function() end
 Nexus.Panel.Show();L.Advance(1)
 return L
end

-- The keys whose English changed, restated here apart from the data.
local KEYS={'help.body.about_engine','help.body.faq_pause_hide_answer_2','help.body.orbs_after_run',
 'help.body.orbs_before_start','help.body.orbs_blocked_1','help.body.orbs_blocked_2','help.body.orbs_blocked_3',
 'help.body.orbs_blocked_4','help.body.orbs_blocked_5','help.body.orbs_blocked_6','help.body.orbs_closing',
 'help.body.orbs_continue_exit_1','help.body.orbs_continue_exit_2','help.body.orbs_continue_exit_3',
 'help.body.orbs_continue_exit_4','help.body.orbs_reloading_1','help.body.orbs_reloading_2',
 'help.body.orbs_requirements','help.body.orbs_run_steps_2','help.body.orbs_run_steps_3',
 'help.body.orbs_run_steps_4','help.body.orbs_run_steps_5','help.body.orbs_run_steps_6',
 'help.body.orbs_unresolved_1','help.body.orbs_unresolved_2','help.body.rolling_permissions_2',
 'help.body.topic_orbs_1','help.body.topic_orbs_2','orb.tooltip.mini_close','orb.tooltip.mini_panel_open',
 'orb.tooltip.mini_pending','panel.tooltip.orbs_closing_continues','help.body.faq_panel_size_answer',
 'panel.tooltip.drag_explained','panel.tooltip.drag_title'}
-- The one entry that names the maximum (to say there is none to set) and the
-- one that names Pause and Resume (to say a run has neither).
local SAYS_NO_MAXIMUM={['help.body.orbs_run_steps_2']=true}
local SAYS_NO_PAUSE={['help.body.orbs_blocked_2']=true}
-- "Resume Nexus" is the session pause's own control, not an Orb one.
local NAMES_RESUME_NEXUS={['help.body.faq_pause_hide_answer_2']=true}
local SHIFT_KEYS={['help.body.faq_panel_size_answer']=true,['panel.tooltip.drag_explained']=true,
 ['panel.tooltip.drag_title']=true}
-- Each language's words for the removed things (the pack's own control names,
-- as its other entries write them) and for the Shift key.
local WORDS={
 enUS={maximum={'maximum'},pause={'Pause','Resume'},shift='Shift'},
 frFR={maximum={'maximum'},pause={'Pause','Reprendre'},shift='Maj'},
 deDE={maximum={'Maximum'},pause={'Pause','Fortsetzen'},shift='Umschalt'},
 esES={maximum={'máximo'},pause={'Pausar','Reanudar'},shift='Mayús'},
 plPL={maximum={'maksimum'},pause={'Wstrzymaj','Wznów'},shift='Shift'},
 ptBR={maximum={'máximo'},pause={'Pausar','Retomar'},shift='Shift'},
 ruRU={maximum={'максимум','Максимум'},pause={'Пауза','Паузы','Возобновить'},shift='Shift'},
}
local function Holds(text,words)
 for _,word in ipairs(words) do
  if text:find(word,1,true) then return word end
 end
 return nil
end
-- The page's complete text: a topic opens as its short article, and the
-- player's Show details click shows the rest in place.
local function Document()
 local w=NexusHelpWindow
 if not w.detailsOpen then w.details:Click() end
 local out={}
 for _,part in ipairs(w.parts) do out[#out+1]=part:GetText() or '' end
 return table.concat(out,'\n')
end

for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 Boot(language~='enUS' and language or nil)
 local Loc=Nexus.Localization
 local english=Nexus.LocalizationEnglish
 local words=WORDS[language]
 local pack=language~='enUS' and Nexus.LocalizationPacks[language].entries or nil
 check(language=='enUS' or Loc.ActiveLanguage()==language,language..': fixture: the session language',Loc.ActiveLanguage())
 check(#KEYS==35,'fixture: the 35 changed meanings',#KEYS)
 for _,key in ipairs(KEYS) do
  local text,source=Loc.Text(key)
  if pack then
   check(source=='candidate' and text==pack[key] and text~=english[key],language..': '..key..' is the pack\'s own entry',source)
  else
   check(source=='base' and text==english[key],'enUS: '..key..' is the English base',source)
  end
  if type(text)=='string' then
   if not SAYS_NO_MAXIMUM[key] then
    check(not Holds(text,words.maximum),language..': '..key..' says nothing of a maximum',Holds(text,words.maximum))
   else
    check(Holds(text,words.maximum)~=nil,language..': '..key..' still says there is no maximum to set',text)
   end
   if SAYS_NO_PAUSE[key] then
    check(Holds(text,words.pause)~=nil,language..': '..key..' still says a run has no Pause or Resume',text)
   elseif not NAMES_RESUME_NEXUS[key] then
    check(not Holds(text,words.pause),language..': '..key..' names no Pause or Resume control',Holds(text,words.pause))
   end
   if SHIFT_KEYS[key] then
    check(text:find(words.shift,1,true)~=nil,language..': '..key..' names the Shift key',text)
   end
   for command in english[key]:gmatch('/nexus [a-z]+') do
    check(text:find(command,1,true)~=nil,language..': '..key..' keeps '..command)
   end
  end
 end
 local tomes=Loc.Text('readout.menu.auto_manage_tomes')
 check(Loc.Text('help.body.rolling_permissions_2'):find(tomes,1,true)~=nil,
  language..': the permissions paragraph names the Tome checkbox by its own label',tomes)
 -- The Help window's Orbs page, as the player opens it.
 Nexus.Help.Show('orbs')
 local page=Document()
 local step=Loc.Text('help.body.orbs_run_steps_2')
 check(NexusHelpWindow:IsShown() and page:find(step,1,true)~=nil,language..': the Orbs page shows the "no maximum to set" step',step)
 check(page:find((Loc.Text('help.body.orbs_run_steps_3')),1,true)~=nil and page:find((Loc.Text('help.body.orbs_blocked_2')),1,true)~=nil,
  language..': the Orbs page shows the current Start step and the no-Pause paragraph')
 -- Away from the two lines that say there is none, the page names no maximum.
 local rest=page:gsub(step:gsub('%p','%%%0'),'')
 rest=rest:gsub((Loc.Text('help.body.faq_orb_start_maximum_answer')):gsub('%p','%%%0'),'')
 check(not Holds(rest,words.maximum),language..': the Orbs page names a maximum nowhere else',Holds(rest,words.maximum))
 Nexus.Help.Hide()
end

print=realPrint
if #failures>0 then
 for index=1,math.min(#failures,40) do print('FAIL '..failures[index]) end
 print('l10n_orb_help_current: '..#failures..' failed')
 os.exit(1)
end
print('l10n_orb_help_current: PASS')
