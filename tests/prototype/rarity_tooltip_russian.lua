-- Nexus: tests/prototype/rarity_tooltip_russian.lua
-- Tester report on private test 9121 (Russian session, no question marks
-- left on the checked screens): the hover of Plan's "Auto-pick by rarity"
-- button still read in English, "Use auto-pick instead of a Wishlist".
--
-- TRACE at 640e19c3 (since then the A + B prototype made the choice one
-- ticked row of Plan's Options menu, which has no hover of its own; the
-- words below are still shown by the Play header). The button
-- (frame._rarityBtn) and the chooser's last row shared one hover: a
-- heading, the rule, the state's reason and the click line, with the exact
-- destination in the click line. All four came from literals of
-- ui/Readout.lua (RARITY), which had no catalog key, so every language saw
-- the English. The catalog holds 4117 of its 5120 entries, so the room is
-- there.
--
-- SETUP: real TOC boots over the synthetic harness, the language set in the
-- saved settings before the boot (as the client's saved data would).
-- EXPECT (fails at 640e19c3): in a Russian session each of the hover's lines
-- is the ruRU pack's entry for its meaning, on the button and on the row, on
-- each path the hover has (not selected with a named Saved Build, with an
-- unnamed one and on the first run; selected; every state's reason), with
-- the destination's name and slot in place; no English sentence is left.
-- EXPECT (2026-11-28, all languages; fails at 44b0f1fa, where only the
-- Russian pack held these meanings and the other five showed English): in a
-- French, German, Spanish, Polish and Portuguese session the hover is that
-- pack's four lines too, with the destination in that pack's shared wording.
-- GUARD: an English session shows the four English lines exactly as before;
-- the English
-- catalog text of each meaning is the English this hover showed before;
-- Readout.RarityMode still answers its English reason (the chat line and the
-- confirmation of the choice have had their own keys since 2026-11-28:
-- tests/prototype/rarity_choice_languages.lua); a missing or
-- refused pack entry, an absent seam and an over-long destination show the
-- whole English line; hovering changes no setting, assignment or action.
-- Synthetic; no game client: the tooltip's width, wrapping, glyphs and face
-- in the 3.3.5a client are native evidence this does not give.
local V=dofile('tests/prototype/view_regression_support.lua')
-- The A + B prototype: Plan's footer button for the mode is gone; the mode is a
-- row of the editor's Options menu, driven here as the client's list drives a
-- row (its click; its tooltipTitle and tooltipText on hover).
local Options=dofile('tests/prototype/editor_options_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local realPrint=print
local function Boot(language,o)
 o=o or {}
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusEditorFrame=nil
 NexusWishlistEditorRail=nil;NexusWishlistNameInput=nil
 print=realPrint
 local L=dofile('tests/prototype/harness.lua');L.pendingRolls=40;L.playerLevel=o.level or 10
 if language then NexusDB={settings={uiLanguage=language}} end
 if o.before then o.before(L) end
 L.Boot()
 print=function() end
 Nexus.Panel.Show();L.Advance(1)
 return L
end
local function Done() print=realPrint end

local SLOTS={[1]={name='Build one',verified=true,echoes={{spellId=200001,quality=1,stacks=2}}},
 [2]={name='Build two',verified=true,echoes={{spellId=200002,quality=2,stacks=1}}}}
local function TwoBuilds(h) h.perks.serverActiveSlot=1;h.perks.serverBuildSlots=h.Clone(SLOTS) end
local function Unnamed(h)
 h.perks.serverActiveSlot=1
 h.perks.serverBuildSlots={[1]={name='',verified=true,echoes={{spellId=200001,quality=1,stacks=2}}}}
end

-- The English this hover showed at 640e19c3, restated here and never read
-- from the code under test.
local EN={
 heading='Use auto-pick instead of a Wishlist',
 rule='Used instead of a Wishlist: at levels 2 to 79, Auto takes the highest-rarity Echo of an ordinary '
  ..'level-up offer, the first current offer on a tie. It is not random. '
  ..'It never rerolls, banishes, freezes, spends, saves or uses Orbs.',
 select='Click to select it for {target}. It asks before it removes an assignment, and it never starts Auto.',
 deselect='Click to turn it off. Nothing is assigned or unassigned.',
 first_run='your first run (no Saved Build in use)',
 unknown='the current Saved Build',
 state={
  off='Not selected.',
  running='Running: Auto is ON and takes the next eligible offer. Press Auto to stop.',
  assigned='Not in use: a Wishlist is assigned here, so that Wishlist is followed.',
  unknown='Not in use yet: Nexus does not know whether a Wishlist is assigned here, and assumes nothing.',
  level='Selected, not running: it picks only at levels 2 to 79.',
  no_permission='Selected, not running: the autoPick permission is off, and Nexus does not turn it on for you.',
  paused='Selected, not running: Nexus is paused for this session.',
  auto_off='Selected, not running: Auto is OFF. Press Auto on the main panel to start it; selecting this never starts Auto.',
  waiting='Selected and Auto is ON, but it is not picking right now (waiting or on hold).',
 },
}
local STATES={'off','running','assigned','unknown','level','no_permission','paused','auto_off','waiting'}
-- Facts that give each state (Readout.RarityMode's own order).
local FACTS={
 off={option=false},
 running={option=true,running=true},
 assigned={option=true,assignment='assigned'},
 unknown={option=true,assignment='loading'},
 level={option=true,assignment='unassigned',levelOk=false},
 no_permission={option=true,assignment='unassigned',levelOk=true,autoPick=false},
 paused={option=true,assignment='unassigned',levelOk=true,autoPick=true,sessionPaused=true},
 auto_off={option=true,assignment='unassigned',levelOk=true,autoPick=true,auto=false},
 waiting={option=true,assignment='unassigned',levelOk=true,autoPick=true,auto=true},
}
local KEY={heading='editor.tooltip.rarity_heading',rule='editor.tooltip.rarity_rule',
 select='editor.tooltip.rarity_select',deselect='editor.tooltip.rarity_deselect',
 first_run='editor.tooltip.rarity_target_first_run',unknown='editor.tooltip.rarity_target_unknown'}
local function StateKey(state) return 'editor.tooltip.rarity_state_'..state end
local NEW_KEYS={KEY.heading,KEY.rule,KEY.select,KEY.deselect,KEY.first_run,KEY.unknown}
for _,state in ipairs(STATES) do NEW_KEYS[#NEW_KEYS+1]=StateKey(state) end

local function Fill(template,target) return (template:gsub('{target}',function() return target end)) end
-- English words that may stand in a Russian line: product, game and
-- code-owned terms, and the player's own Saved Build name.
local ALLOWED={Saved=true,Build=true,Echo=true,Nexus=true,Orb=true,autoPick=true,one=true}
local function EnglishWord(text)
 for word in tostring(text):gmatch('[A-Za-z]+') do
  if not ALLOWED[word] then return word end
 end
 return nil
end
local function Cyrillic(text) return tostring(text):find('\208[\144-\191]')~=nil or tostring(text):find('\209[\128-\143]')~=nil end

local function Pack(id) return Nexus.LocalizationPacks[id].entries end
local function Hover(widget) return V.TooltipLines(widget:GetScript('OnEnter'),widget) end
local function Facts(L)
 local s,st=Nexus.Store.Settings(),Nexus.Store.State()
 local lw=type(st.loadoutWishlists)=='table' and st.loadoutWishlists or {}
 local function Record(r) return type(r)=='table' and (tostring(r.name)..'#'..tostring(r.key)) or tostring(r) end
 return table.concat({'actions='..#L.actions,'auto='..tostring(Nexus.RecomputeStats().autoEnabled==true),
  'option='..tostring(s.autoPickLeveling),'autoPick='..tostring(s.autoPick),'reroll='..tostring(s.autoReroll),
  'freeze='..tostring(s.autoFreeze),'banish='..tostring(s.autoBanish),'one='..Record(lw[1]),'two='..Record(lw[2]),
  'first='..Record(st.firstRunWishlist),'language='..tostring(s.uiLanguage)},' ')
end
-- Plan open on a new draft, with its Options row for the mode (design C: the
-- Wishlist list beside it lists Wishlists only, so the mode has this one
-- hover; the loops below still name a second control, which is absent).
local function OpenPlan(L,tag)
 Nexus.WishlistEditor.NewWishlist();L.Advance(1)
 check(NexusEditorFrame~=nil and NexusEditorFrame:IsVisible(),tag..': fixture: Plan is open')
 local button=Options.Widget('editor.button.rarity_mode')
 check(button:IsVisible(),tag..': fixture: Plan\'s Options menu holds the auto-pick row')
 return button
end
local function Same(lines,expected,what)
 local ok=#lines==#expected
 for i=1,#expected do if lines[i]~=expected[i] then ok=false end end
 return check(ok,what,table.concat(lines,' / '))
end
local function Language() return Nexus.Localization.ActiveLanguage() end

-- A whole English hover, as before, on both controls.
local function EnglishHover(tag,L,target,state,click)
 local before=Facts(L)
 local button,row=OpenPlan(L,tag)
 for name,widget in pairs({button=button,row=row}) do
  Same(Hover(widget),{EN.heading,EN.rule,EN.state[state],click or Fill(EN.select,target)},
   tag..': the '..name..'\'s hover is the four English lines, exactly as before')
 end
 check(Facts(L)==before,tag..': hovering changed nothing',Facts(L))
end

------------------------------------------------------------------------
-- English: unchanged.
------------------------------------------------------------------------
do
 local L=Boot(nil,{before=TwoBuilds})
 check(Language()=='enUS' or Language()==nil or Pack(Language())==nil,'English: fixture: no pack is active',Language())
 EnglishHover('English',L,'Saved Build \'Build one\' (slot 1)','off')
 -- The catalog's English for each meaning is the English shown before.
 local Loc=Nexus.Localization
 local function Base(key,args)
  if not Loc.Has(key) then return nil end
  if args then return (Loc.Format(key,args,{})) end
  return (Loc.Text(key,{}))
 end
 check(Base(KEY.heading)==EN.heading,'English: the catalog heading is the heading shown before',Base(KEY.heading))
 check(Base(KEY.rule)==EN.rule,'English: the catalog rule is the rule shown before',Base(KEY.rule))
 check(Base(KEY.select,{target='T'})==Fill(EN.select,'T'),'English: the catalog select line is the line shown before',
  Base(KEY.select,{target='T'}))
 check(Base(KEY.deselect)==EN.deselect,'English: the catalog turn-off line is the line shown before',Base(KEY.deselect))
 check(Base(KEY.first_run)==EN.first_run,'English: the catalog first-run destination is the one shown before',Base(KEY.first_run))
 check(Base(KEY.unknown)==EN.unknown,'English: the catalog unknown destination is the one shown before',Base(KEY.unknown))
 for _,state in ipairs(STATES) do
  check(Base(StateKey(state))==EN.state[state],'English: the catalog reason for '..state..' is the reason shown before',
   Base(StateKey(state)))
  -- The reason and the rule other surfaces read (chat, the confirmation).
  local mode=Nexus.Readout.RarityMode(FACTS[state])
  check(mode.state==state and mode.reason==EN.state[state] and mode.rule==EN.rule,
   'English: RarityMode still answers '..state..' with its English reason and rule',tostring(mode.state)..': '..tostring(mode.reason))
 end
 local words=Nexus.Readout.RarityText
 check(words('tip_heading')==EN.heading and words('tip_select',{target='T'})==Fill(EN.select,'T')
  and words('tip_deselect')==EN.deselect and words('target_first_run')==EN.first_run
  and words('target_unknown')==EN.unknown and words('target_slot',{slot='3'})=='Saved Build slot 3'
  and words('target_saved_build',{name='N',slot='3'})=='Saved Build \'N\' (slot 3)',
  'English: RarityText still answers its English words')
 Done()
end
do
 local L=Boot(nil)
 EnglishHover('English first run',L,EN.first_run,'off')
 -- Selected (nothing assigned on the first run, Auto OFF): the turn-off line.
 local button=Options.Widget('editor.button.rarity_mode')
 button:GetScript('OnClick')(button);L.Advance(1)
 check(Nexus.Store.Settings().autoPickLeveling==true,'English selected: fixture: the click selected the mode')
 Same(Hover(button),{EN.heading,EN.rule,EN.state.auto_off,EN.deselect},
  'English selected: the hover says Auto OFF and the turn-off line, exactly as before')
 Done()
end
do
 local L=Boot(nil,{before=Unnamed})
 EnglishHover('English unnamed',L,'Saved Build slot 1','off')
 Done()
end

------------------------------------------------------------------------
-- French, German, Spanish, Polish and Portuguese: every line from the pack.
------------------------------------------------------------------------
for _,language in ipairs({'frFR','deDE','esES','plPL','ptBR'}) do
 local L=Boot(language,{before=TwoBuilds})
 check(Language()==language,language..': fixture: the pack is active',Language())
 local pack=Pack(language)
 local complete=true
 for _,key in ipairs(NEW_KEYS) do
  local text=pack[key]
  complete=check(type(text)=='string' and text~=Nexus.LocalizationEnglish[key],
   language..': the pack holds its own entry for '..key,text) and complete
  if type(text)=='string' then
   check(text:find('|',1,true)==nil and text:find('\n',1,true)==nil,language..': the entry for '..key..' is one plain paragraph')
  end
 end
 if complete then
  local select=pack[KEY.select]
  local _,count=select:gsub('{target}','')
  check(count==1 and not select:gsub('{target}',''):find('[{}]'),language..': the select line keeps {target} once and no other brace',select)
  local Loc=Nexus.Localization
  local named,source=Loc.Format('editor.value.saved_build_named_slot',{name='Build one',slot='1'})
  check(source=='candidate' and named:find('Build one',1,true) and named:find('1',1,true),
   language..': fixture: the shared named destination is the pack\'s and holds the name and slot',named)
  local before=Facts(L)
  local button,row=OpenPlan(L,language)
  for name,widget in pairs({button=button,row=row}) do
   local lines=Hover(widget)
   Same(lines,{pack[KEY.heading],pack[KEY.rule],pack[StateKey('off')],Fill(select,named)},
    language..': the '..name..'\'s hover is the four lines of the pack')
   check(lines[1]~=EN.heading and lines[2]~=EN.rule and lines[3]~=EN.state.off
    and lines[4]~=Fill(EN.select,'Saved Build \'Build one\' (slot 1)'),
    language..': no line of the '..name..'\'s hover is the English one',lines[1])
  end
  check(Facts(L)==before,language..': hovering changed nothing',Facts(L))
  -- Every state and both click lines, and the other destinations.
  local R=Nexus.Readout
  for _,state in ipairs(STATES) do
   local mode=R.RarityMode(FACTS[state])
   local tip=R.RarityTip(mode,'Saved Build \'Build one\' (slot 1)',{kind='savedBuild',slot='1',name='Build one'})
   local click=mode.selected and pack[KEY.deselect] or Fill(select,named)
   check(tip.heading==pack[KEY.heading] and tip.rule==pack[KEY.rule] and tip.reason==pack[StateKey(state)] and tip.click==click,
    language..': state '..state..' is said with the pack\'s heading, rule, reason and click line',
    tostring(tip.reason)..' / '..tostring(tip.click))
  end
  local mode=R.RarityMode(FACTS.off)
  check(R.RarityTip(mode,EN.first_run,{kind='firstRun'}).click==Fill(select,pack[KEY.first_run])
   and R.RarityTip(mode,EN.unknown,{kind='unknown'}).click==Fill(select,pack[KEY.unknown])
   and R.RarityTip(mode,'Saved Build slot 4',{kind='savedBuild',slot='4',name=''}).click
    ==Fill(select,(Loc.Format('term.saved_build_slot',{slot='4'}))),
   language..': the first run, an unknown destination and an unnamed Saved Build are named in the pack\'s words')
 end
 Done()
end

------------------------------------------------------------------------
-- Russian: every line from the pack, on each path.
------------------------------------------------------------------------
local function RussianEntries(tag)
 local ru=Pack('ruRU')
 local ok=true
 for _,key in ipairs(NEW_KEYS) do
  local text=ru[key]
  ok=check(type(text)=='string' and Cyrillic(text),tag..': the Russian pack holds a Russian entry for '..key,text) and ok
  if type(text)=='string' then
   check(EnglishWord(text:gsub('{target}',''))==nil,tag..': the entry for '..key..' leaves no English word',
    EnglishWord(text:gsub('{target}','')))
   check(text:find('|',1,true)==nil and text:find('\n',1,true)==nil,tag..': the entry for '..key..' is one plain paragraph')
  end
 end
 local select=ru[KEY.select]
 if type(select)=='string' then
  local _,count=select:gsub('{target}','')
  check(count==1 and not select:gsub('{target}',''):find('[{}]'),tag..': the select line keeps {target} once and no other brace',select)
 end
 return ok and ru or nil
end
local function RussianHover(tag,L,ru,target,state,selected)
 local before=Facts(L)
 local button,row=OpenPlan(L,tag)
 local click=selected and ru[KEY.deselect] or Fill(ru[KEY.select],target)
 for name,widget in pairs({button=button,row=row}) do
  local lines=Hover(widget)
  Same(lines,{ru[KEY.heading],ru[KEY.rule],ru[StateKey(state)],click},
   tag..': the '..name..'\'s hover is the four Russian lines of the pack')
  for index,line in ipairs(lines) do
   check(Cyrillic(line) and EnglishWord(line)==nil,tag..': line '..index..' of the '..name..'\'s hover is Russian',
    tostring(EnglishWord(line))..' in '..line)
  end
  check(#lines==4 and not table.concat(lines,' '):find('auto-pick',1,true),
   tag..': the '..name..'\'s hover no longer says "Use auto-pick instead of a Wishlist"',lines[1])
 end
 check(Facts(L)==before,tag..': hovering changed nothing',Facts(L))
 return button,row
end
do
 local L=Boot('ruRU',{before=TwoBuilds})
 check(Language()=='ruRU','Russian: fixture: the Russian pack is active',Language())
 local ru=RussianEntries('Russian')
 if ru then
  -- The destination with its name and slot: the pack's shared wording.
  local Loc=Nexus.Localization
  local named=Loc.Format('editor.value.saved_build_named_slot',{name='Build one',slot='1'})
  check(named:find('Build one',1,true) and named:find('1',1,true) and Cyrillic(named),
   'Russian: fixture: the shared named destination is Russian and holds the name and slot',named)
  RussianHover('Russian named',L,ru,named,'off',false)

  -- Every state's reason and both click lines, through the hover's own
  -- owner of the words.
  local R=Nexus.Readout
  check(type(R.RarityTip)=='function','Russian: Readout words the hover')
  if type(R.RarityTip)=='function' then
   for _,state in ipairs(STATES) do
    local mode=R.RarityMode(FACTS[state])
    local tip=R.RarityTip(mode,'Saved Build \'Build one\' (slot 1)',{kind='savedBuild',slot='1',name='Build one'})
    local click=mode.selected and ru[KEY.deselect] or Fill(ru[KEY.select],named)
    check(tip.heading==ru[KEY.heading] and tip.rule==ru[KEY.rule] and tip.reason==ru[StateKey(state)] and tip.click==click,
     'Russian: state '..state..' is said with the pack\'s heading, rule, reason and click line',
     tostring(tip.reason)..' / '..tostring(tip.click))
    check(mode.reason==EN.state[state],'Russian: the reason RarityMode itself answers stays English for '..state,mode.reason)
   end
   local mode=R.RarityMode(FACTS.off)
   local slot=Loc.Format('term.saved_build_slot',{slot='4'})
   check(R.RarityTip(mode,'Saved Build slot 4',{kind='savedBuild',slot='4',name=''}).click==Fill(ru[KEY.select],slot)
    and Cyrillic(slot) and slot:find('4',1,true),'Russian: an unnamed Saved Build is named by its slot, in the pack\'s shared wording',slot)
   check(R.RarityTip(mode,EN.first_run,{kind='firstRun'}).click==Fill(ru[KEY.select],ru[KEY.first_run]),
    'Russian: the first run is named in Russian')
   check(R.RarityTip(mode,EN.unknown,{kind='unknown'}).click==Fill(ru[KEY.select],ru[KEY.unknown])
    and R.RarityTip(mode,EN.unknown,nil).click==Fill(EN.select,EN.unknown),
    'Russian: an unknown destination is named in Russian, and a destination without its parts shows the whole English line')
   -- A name's own bytes pass through unparsed.
   local odd=R.RarityTip(mode,'x',{kind='savedBuild',slot='2',name='A {target} %s ||B'}).click
   check(odd==Fill(ru[KEY.select],Loc.Format('editor.value.saved_build_named_slot',{name='A {target} %s ||B',slot='2'})),
    'Russian: a name holding braces, a percent sign and an escaped bar is shown as it is',odd)
   -- A destination too long for the reviewed limit: the whole English line.
   local long=string.rep('n',900)
   local english='Saved Build \''..long..'\' (slot 1)'
   local limit=R.RarityTip(mode,english,{kind='savedBuild',slot='1',name=long})
   check(limit.click==Fill(EN.select,english) or limit.click==Fill(ru[KEY.select],
    Loc.Format('editor.value.saved_build_named_slot',{name=long,slot='1'})),
    'Russian: a very long name shows one whole line, Russian or English, never a cut or mixed one',#limit.click)
   -- A seam that cannot answer: the English lines, whole.
   local text,format=Loc.Text,Loc.Format
   Loc.Text=function() return Loc.UNAVAILABLE,'unavailable','test' end
   Loc.Format=function() return Loc.UNAVAILABLE,'unavailable','test' end
   local none=R.RarityTip(mode,'Saved Build \'Build one\' (slot 1)',{kind='savedBuild',slot='1',name='Build one'})
   Loc.Text,Loc.Format=text,format
   check(none.heading==EN.heading and none.rule==EN.rule and none.reason==EN.state.off
    and none.click==Fill(EN.select,'Saved Build \'Build one\' (slot 1)'),
    'Russian: while the seam cannot answer, the four English lines are shown whole',tostring(none.click))
   -- A pack entry that answers from the English base only (as in a pack
   -- without it): that line is English, with its English destination.
   Loc.Format=function(key,args,pack)
    if key==KEY.select then return format(key,args,{}) end
    return format(key,args,pack)
   end
   local base=R.RarityTip(mode,'Saved Build \'Build one\' (slot 1)',{kind='savedBuild',slot='1',name='Build one'})
   Loc.Format=format
   check(base.click==Fill(EN.select,'Saved Build \'Build one\' (slot 1)') and base.heading==ru[KEY.heading],
    'Russian: a click line without a pack entry is the whole English line with the English destination',base.click)
  end
 end
 Done()
end
do
 local L=Boot('ruRU')
 local ru=Pack('ruRU')
 if ru[KEY.select] and ru[KEY.first_run] and ru[KEY.deselect] then
  local button=RussianHover('Russian first run',L,ru,ru[KEY.first_run],'off',false)
  -- The chat line of the same choice (its own keys since 2026-11-28) is the
  -- pack's sentence with the pack's destination and state sentence.
  local said={}
  print=function(...) said[#said+1]=tostring((...)) end
  button:GetScript('OnClick')(button);L.Advance(1)
  print=function() end
  check(Nexus.Store.Settings().autoPickLeveling==true,'Russian selected: fixture: the click selected the mode')
  local chat=type(ru['journal.chat.rarity_selected'])=='string' and (ru['journal.chat.rarity_selected']:gsub('{(%w+)}',
   {target=ru[KEY.first_run],status=ru[StateKey('auto_off')]})) or nil
  check(chat~=nil and table.concat(said,' '):find(chat,1,true)~=nil
   and table.concat(said,' '):find('Auto-pick by rarity is selected',1,true)==nil,
   'Russian selected: the chat line of the choice is the pack\'s sentence, not the English one',table.concat(said,' '))
  local lines=Hover(button)
  Same(lines,{ru[KEY.heading],ru[KEY.rule],ru[StateKey('auto_off')],ru[KEY.deselect]},
   'Russian selected: the hover says Auto OFF and the turn-off line in Russian')
 else
  check(false,'Russian first run: the Russian pack holds the hover\'s entries')
 end
 Done()
end
do
 local L=Boot('ruRU',{before=Unnamed})
 local ru=Pack('ruRU')
 if ru[KEY.select] then
  RussianHover('Russian unnamed',L,ru,Nexus.Localization.Format('term.saved_build_slot',{slot='1'}),'off',false)
 else
  check(false,'Russian unnamed: the Russian pack holds the hover\'s entries')
 end
 Done()
end

print=realPrint
if #failures>0 then
 for _,line in ipairs(failures) do print('FAIL '..line) end
 print('rarity_tooltip_russian: '..#failures..' failed')
 os.exit(1)
end
print('rarity_tooltip_russian: PASS')
