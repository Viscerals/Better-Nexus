-- The words of the auto-pick by rarity choice in every language (request of
-- 2026-11-28: the chat lines, the confirmation and the state words of the
-- choice were English in every session, as were the /nexus leveling lines the
-- choice prints through its command).
--
-- EXPECT (fails at 9349a995, where these words have no catalog key):
--   in each of the six languages the chat lines of the choice, the
--   confirmation's question and both its buttons, the short state word in
--   the Play header and the /nexus leveling lines are the session pack's own
--   entries, with the destination, the state sentence and the reason from
--   the same pack; a chat line or the confirmation is never built from two
--   languages; Plan's destination row and the chooser's row say the same
--   state word; the 43 meanings are catalog keys with a valid entry in every
--   pack, and no two states share a short word in any language.
-- GUARD: an English session shows every one of those lines byte for byte as
--   before (restated here, never read from the code under test); a missing
--   part, an absent seam and a destination without its parts show the whole
--   English sentence and English buttons (the short state word alone falls
--   back entry by entry: it is one slot of the mode's line); the choice changes exactly what it
--   changed before (option, assignment, Auto), in every language; the
--   language of the words survives a second boot with the same saved data.
-- Synthetic; no game client: the fluency of the wording, the popup's width
-- and wrapping, the button fit, glyphs and faces in the 3.3.5a client are
-- native and human evidence this does not give.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- tests/prototype/l10n_rarity_tome_reach.lua runs this file once more in one pseudo
-- session: with L10N_PSEUDO_SESSION set ({language, entries, install}) every boot
-- below takes that session, the seven languages are not run, and the failures
-- are returned instead of ending the process.
local PSEUDO=L10N_PSEUDO_SESSION
local said={}
local realPrint=print
local function Boot(language,o)
 o=o or {}
 Nexus=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusEditorFrame=nil
 NexusWishlistEditorSwitchMenu=nil;NexusWishlistEditorSwitchButton=nil;NexusWishlistEditorRarityButton=nil
 NexusWishlistEditorRarityRow=nil;NexusWishlistNameInput=nil
 if not o.keepSaved then NexusDB=nil end
 print=realPrint
 local L=dofile('tests/prototype/harness.lua');L.pendingRolls=40;L.playerLevel=o.level or 10
 if language and not o.keepSaved then NexusDB={settings={uiLanguage=language}} end
 if o.before then o.before(L) end
 if PSEUDO then PSEUDO.install() end
 L.Boot()
 said={}
 print=function(...) said[#said+1]=tostring((...)) end
 if o.after then o.after(L) end
 Nexus.Panel.Show();L.Advance(1)
 return L
end
local function Done() print=realPrint end

local SLOTS={[1]={name='Build one',verified=true,echoes={{spellId=200001,quality=1,stacks=2}}},
 [2]={name='Build two',verified=true,echoes={{spellId=200002,quality=2,stacks=1}}}}
local function TwoBuilds(h) h.perks.serverActiveSlot=1;h.perks.serverBuildSlots=h.Clone(SLOTS) end
local function Assigned()
 local GA=Nexus.GameAdapter
 assert(GA.SetLoadoutWishlistIdentity(1,'Plan one',{{spellId=200001,quality=1,stacks=2}}))
 assert(GA.SetLoadoutWishlistIdentity(2,'Plan two',{{spellId=200002,quality=2,stacks=1}}))
end

-- The English these surfaces showed at 9349a995, restated.
local EN={
 chat={
  chat_deselected='Auto-pick by rarity is turned off. Nothing was assigned or unassigned.',
  chat_changed='Nothing was changed: the Saved Build or its assignment changed while the question was open. Check it and choose again.',
  chat_owner_changed='Nothing was changed: this character\'s saved data changed after you were asked.',
  chat_write_failed='Nothing was changed: the assignment could not be removed.',
  chat_option_failed='Auto-pick by rarity could not be turned on. Turn Auto-pick by rarity on in Options.',
  chat_option_failed_removed='The assignment was removed, but auto-pick by rarity could not be turned on. Turn Auto-pick by rarity on in Options.',
  chat_auto_stopped='Auto was turned OFF. Press Auto when you want it to pick.',
  chat_auto_not_stopped='Nothing was changed: Auto could not be turned OFF, so auto-pick by rarity was not selected.',
  chat_pending_save='Nothing was changed: finish or cancel the pending Save first.',
  chat_consent_unavailable='Nothing was changed: the confirmation could not be shown.',
 },
 selected='Auto-pick by rarity is selected for {target}. {status}',
 unconfirmed='The assignment was removed. Nexus is still waiting to confirm that no Wishlist is assigned to {target}.',
 unknown='Nothing was changed: Nexus cannot confirm right now whether a Wishlist is assigned to {target} ({reason}). '
  ..'Try again when it has loaded, or use Unassign Wishlist in the Echo Journal.',
 unassign='Stop using \'{wishlist}\' on {target} and auto-pick by rarity instead?',
 keep='The Wishlist stays saved; only this assignment is removed. No other Saved Build changes.',
 select='Use auto-pick by rarity on {target}? No Wishlist is assigned there.',
 auto_off='This does not start Auto. Press Auto on the main panel when you want it to pick.',
 auto_on='Auto is ON: choosing this turns Auto OFF. Press Auto again when you want it to pick by rarity.',
 confirm='Use auto-pick',cancel='Cancel',
 reason={loading='still loading',restoring='restoring',unavailable='temporarily unavailable',
  empty_slot='this Saved Build holds no Echoes',first_run_plan='this Saved Build follows the first-run plan',
  first_run_plan_pending='a first-run plan is stored and would be assigned here in its place',
  no_saved_build='no Saved Build is selected',owner='the character is not known',
  not_confirmed='not confirmed',unreadable='not readable'},
 short={running='ON',assigned='not in use',unknown='not known',level='levels 2-79 only',
  no_permission='autoPick off',paused='paused',auto_off='Auto OFF',waiting='waiting'},
 state={
  running='Running: Auto is ON and takes the next eligible offer. Press Auto to stop.',
  level='Selected, not running: it picks only at levels 2 to 79.',
  no_permission='Selected, not running: the autoPick permission is off, and Nexus does not turn it on for you.',
  paused='Selected, not running: Nexus is paused for this session.',
  auto_off='Selected, not running: Auto is OFF. Press Auto on the main panel to start it; selecting this never starts Auto.',
  waiting='Selected and Auto is ON, but it is not picking right now (waiting or on hold).',
 },
 rule='Used instead of a Wishlist: at levels 2 to 79, Auto takes the highest-rarity Echo of an ordinary '
  ..'level-up offer, the first current offer on a tie. It is not random. '
  ..'It never rerolls, banishes, freezes, spends, saves or uses Orbs.',
 first_run='your first run (no Saved Build in use)',
 target_unknown='the current Saved Build',
 usage='usage: /nexus leveling on|off',
 on='Auto-pick by rarity: ON',off='Auto-pick by rarity: OFF',
 on_session='Auto-pick by rarity: ON (this session only: saved data is read-only)',
 off_session='Auto-pick by rarity: OFF (this session only: saved data is read-only)',
 explanation='Auto-pick by rarity (optional, off by default) picks by rarity, not at random: with no Wishlist '
  ..'assigned, at levels 2 to 79, Auto takes the highest-rarity Echo offered, the first current '
  ..'offer on a tie. It needs Auto ON and autoPick; turning it on does not turn Auto ON. It never '
  ..'rerolls, banishes, freezes, spends, saves or uses Orbs, and makes no new pick at level 80. '
  ..'/nexus leveling on|off',
}
local COMMAND='/nexus leveling on|off'
local CHAT_KEY={}
for id in pairs(EN.chat) do CHAT_KEY[id]='journal.chat.rarity_'..id:sub(6) end
local K={selected='journal.chat.rarity_selected',unconfirmed='journal.chat.rarity_unconfirmed',
 unknown='journal.chat.rarity_unknown',unassign='journal.popup.rarity_unassign',keep='journal.popup.rarity_keep',
 select='journal.popup.rarity_select',auto_off='journal.popup.rarity_auto_off',auto_on='journal.popup.rarity_auto_on',
 confirm='journal.button.rarity_confirm',cancel='journal.button.assign_cancel',
 usage='command.chat.leveling_usage',on='command.chat.leveling_state_on',off='command.chat.leveling_state_off',
 on_session='command.chat.leveling_state_on_session',off_session='command.chat.leveling_state_off_session',
 explanation='command.chat.leveling_explanation',rule='editor.tooltip.rarity_rule',
 first_run='editor.tooltip.rarity_target_first_run',target_unknown='editor.tooltip.rarity_target_unknown'}
local function ReasonKey(code) return 'journal.value.rarity_reason_'..code end
local function ShortKey(state) return 'editor.value.rarity_short_'..state end
local function StateKey(state) return 'editor.tooltip.rarity_state_'..state end
-- The 43 meanings this change gives keys, with their kinds.
local NEW={}
do
 local function add(key,kind) NEW[#NEW+1]={key,kind} end
 add(K.selected,'template');add(K.unconfirmed,'template');add(K.unknown,'template')
 for _,id in ipairs({'chat_deselected','chat_changed','chat_owner_changed','chat_write_failed','chat_option_failed',
  'chat_option_failed_removed','chat_auto_stopped','chat_auto_not_stopped','chat_pending_save','chat_consent_unavailable'}) do
  add(CHAT_KEY[id],'block')
 end
 add(K.unassign,'template');add(K.keep,'block');add(K.select,'template');add(K.auto_off,'block');add(K.auto_on,'block')
 add(K.confirm,'text')
 for _,code in ipairs({'loading','restoring','unavailable','empty_slot','first_run_plan','first_run_plan_pending',
  'no_saved_build','owner','not_confirmed','unreadable'}) do add(ReasonKey(code),'text') end
 for _,state in ipairs({'running','assigned','unknown','level','no_permission','paused','auto_off','waiting'}) do
  add(ShortKey(state),'text')
 end
 add(K.usage,'template');add(K.on,'text');add(K.off,'text');add(K.on_session,'text');add(K.off_session,'text')
 add(K.explanation,'template')
end

-- The English base text each of the 43 keys must hold: the restated English
-- above, with the command of the two /nexus leveling lines as {command}.
local BASE={[K.selected]=EN.selected,[K.unconfirmed]=EN.unconfirmed,[K.unknown]=EN.unknown,[K.unassign]=EN.unassign,
 [K.keep]=EN.keep,[K.select]=EN.select,[K.auto_off]=EN.auto_off,[K.auto_on]=EN.auto_on,[K.confirm]=EN.confirm,
 [K.usage]='usage: {command}',[K.on]=EN.on,[K.off]=EN.off,[K.on_session]=EN.on_session,[K.off_session]=EN.off_session,
 [K.explanation]=EN.explanation:sub(1,#EN.explanation-#'/nexus leveling on|off')..'{command}'}
for id,english in pairs(EN.chat) do BASE[CHAT_KEY[id]]=english end
for code,english in pairs(EN.reason) do BASE[ReasonKey(code)]=english end
for state,english in pairs(EN.short) do BASE[ShortKey(state)]=english end

local function Fill(template,values)
 return (tostring(template):gsub('{(%w+)}',function(slot) return values[slot] end))
end
local FACTS={
 running={option=true,running=true},
 level={option=true,assignment='unassigned',levelOk=false},
 no_permission={option=true,assignment='unassigned',levelOk=true,autoPick=false},
 paused={option=true,assignment='unassigned',levelOk=true,autoPick=true,sessionPaused=true},
 auto_off={option=true,assignment='unassigned',levelOk=true,autoPick=true,auto=false},
 waiting={option=true,assignment='unassigned',levelOk=true,autoPick=true,auto=true},
 assigned={option=true,assignment='assigned'},
 unknown={option=true,assignment='loading'},
}
-- Destinations: the English label the choice built before, and its parts.
local PLACES={
 {label=EN.first_run,place={kind='firstRun'}},
 {label=EN.target_unknown,place={kind='unknown'}},
 {label='Saved Build slot 3',place={kind='savedBuild',slot='3',name=''}},
 {label='Saved Build \'Build one\' (slot 1)',place={kind='savedBuild',slot='1',name='Build one'}},
}
local POPUP='NEXUS_USE_RARITY_AUTO_PICK'
local PREFIX='|cff7fd5ffNexus:|r '
local YELLOW,RED='|cffffd200Nexus:|r ','|cffff6060Nexus:|r '
local function Said(line) for _,s in ipairs(said) do if s==line then return true end end return false end
local function Chat(L,line) for _,s in ipairs(L.chat) do if s==line then return true end end return false end
local function Line()
 local caption=NexusPanel._contextWishlistCaption
 local c=caption and caption:IsShown() and (caption:GetText() or '') or ''
 local value=NexusPanel._contextWishlist:GetText()
 return c~='' and (c..' '..tostring(value)) or value
end
local function Question() return tostring(StaticPopupDialogs[POPUP].text) end
local function Accept(L)
 local p=L.popup
 if check(p~=nil and p.which==POPUP,'fixture: the confirmation is open') then StaticPopupDialogs[POPUP].OnAccept(p.frame,p.data) end
end

for _,language in ipairs(PSEUDO and {PSEUDO.language} or {false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 language=language or nil
 local tag=(language or 'English')..': '
 local L=Boot(language)
 local Loc,R=Nexus.Localization,Nexus.Readout
 check(Loc.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language',tostring(Loc.ActiveLanguage()))
 local pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
 -- What a key is expected to show: the pack's entry, or the old English.
 local function Shown(key,english) return pack and pack[key] or english end
 local have=type(R.RarityChat)=='function' and type(R.RarityConfirmation)=='function'
  and type(R.RarityShortShown)=='function'
 check(have,tag..'Readout words the chat lines, the confirmation and the state words')

 -- 1. The catalog: every meaning is a key of its kind, English as before,
 -- and in a language the pack's own valid entry.
 for _,row in ipairs(NEW) do
  local key,kind=row[1],row[2]
  check(Loc.Has(key)==true and Loc.Kind(key)==kind,tag..'the meaning is a catalog key of its kind: '..key,tostring(Loc.Kind(key)))
  local base=Nexus.LocalizationEnglish[key]
  check(type(base)=='string' and not base:find('|',1,true),tag..'its English is in the base and holds no bar: '..key)
  check(base==BASE[key],tag..'its English is the English its surface showed before: '..key,tostring(base))
  if pack then
   local entry=pack[key]
   check(type(entry)=='string' and entry~=base and not entry:find('[%c|]'),tag..'the pack holds its own entry: '..key,tostring(entry))
   local text,source
   if kind=='template' then
    local args={}
    for slot in tostring(base):gmatch('{(%w+)}') do args[slot]='X' end
    text,source=Loc.Format(key,args)
   else
    text,source=Loc.Text(key)
   end
   check(source=='candidate' and type(text)=='string',tag..'the seam answers with the pack\'s entry: '..key,tostring(source))
  end
 end

 if have then
  -- 2. Chat lines without a slot.
  for id,english in pairs(EN.chat) do
   check(R.RarityChat(id)==Shown(CHAT_KEY[id],english),tag..'chat line '..id,R.RarityChat(id))
  end
  -- 3. Chat lines with slots, whole and in one language, for every destination.
  for _,d in ipairs(PLACES) do
   local where
   if not pack then where=d.label
   elseif d.place.kind=='firstRun' then where=pack[K.first_run]
   elseif d.place.kind=='unknown' then where=pack[K.target_unknown]
   elseif d.place.name=='' then where=Loc.Format('term.saved_build_slot',{slot=d.place.slot})
   else where=Loc.Format('editor.value.saved_build_named_slot',{name=d.place.name,slot=d.place.slot}) end
   for state,sentence in pairs(EN.state) do
    local line=R.RarityChat('chat_selected',{target=d.label,place=d.place,state=state,status=sentence})
    check(line==Fill(Shown(K.selected,EN.selected),{target=where,status=Shown(StateKey(state),sentence)}),
     tag..'selected line, '..d.place.kind..' / '..state,line)
    check(not line:find('[{}]'),tag..'selected line holds no brace, '..state,line)
   end
   local line=R.RarityChat('chat_unconfirmed',{target=d.label,place=d.place})
   check(line==Fill(Shown(K.unconfirmed,EN.unconfirmed),{target=where}),tag..'unconfirmed line, '..d.place.kind,line)
   for code,english in pairs(EN.reason) do
    line=R.RarityChat('chat_unknown',{target=d.label,place=d.place,reason=code})
    check(line==Fill(Shown(K.unknown,EN.unknown),{target=where,reason=Shown(ReasonKey(code),english)}),
     tag..'unknown line, '..d.place.kind..' / '..code,line)
   end
   -- 4. The confirmation: question and both buttons.
   for _,assigned in ipairs({true,false}) do
    for _,auto in ipairs({true,false}) do
     local q,b1,b2=R.RarityConfirmation({assigned=assigned,wishlist='Plan 100% {x}',target=d.label,place=d.place,auto=auto})
     local first=assigned and (Fill(Shown(K.unassign,EN.unassign),{wishlist='Plan 100% {x}',target=where})
       ..'\n'..Shown(K.keep,EN.keep)) or Fill(Shown(K.select,EN.select),{target=where})
     local expected=first..'\n'..(auto and Shown(K.auto_on,EN.auto_on) or Shown(K.auto_off,EN.auto_off))
     check(q==expected,tag..'confirmation, '..d.place.kind..(assigned and ' assigned' or ' unassigned')
      ..(auto and ' Auto ON' or ' Auto OFF'),q)
     check(b1==Shown(K.confirm,EN.confirm) and b2==Shown(K.cancel,EN.cancel),tag..'confirmation buttons',tostring(b1)..' / '..tostring(b2))
    end
   end
  end
  -- 5. The short state words, alone and in the mode's line.
  for state,english in pairs(EN.short) do
   local mode=R.RarityMode(FACTS[state])
   check(mode.state==state and mode.short==english,tag..'fixture: RarityMode still answers the English short word for '..state,mode.short)
   local short=R.RarityShortShown(mode.state,mode.short)
   check(short==Shown(ShortKey(state),english),tag..'short word for '..state,short)
   if pack then
    local line=Loc.Format('panel.value.wishlist_rarity_mode',{state=short})
    check(line==Fill(pack['panel.value.wishlist_rarity_mode'],{state=pack[ShortKey(state)]}),tag..'the mode\'s line holds the pack\'s short word for '..state,line)
   end
  end
  check(R.RarityShortShown('off','off')=='off' and R.RarityShortShown(nil,'x')=='x',tag..'a state without a key keeps the caller\'s word')
  -- The header's settled render tells one state from another by this word.
  do
   local seen={}
   for state,english in pairs(EN.short) do
    local word=Shown(ShortKey(state),english)
    check(seen[word]==nil,tag..'no two states share a short word: '..state,tostring(word)..' / '..tostring(seen[word]))
    seen[word]=state
   end
  end
  check(R.RarityRuleShown()==Shown(K.rule,EN.rule),tag..'the rule',R.RarityRuleShown())
  for state,sentence in pairs(EN.state) do
   check(R.RarityReasonShown(state,sentence)==Shown(StateKey(state),sentence),tag..'the reason for '..state)
  end

  -- 6. Never two languages in one sentence: a part the pack lacks, an absent
  -- seam and a destination without its parts give the whole English.
  local named=PLACES[4]
  local englishSelected=Fill(EN.selected,{target=named.label,status=EN.state.auto_off})
  local englishUnknown=Fill(EN.unknown,{target=named.label,reason=EN.reason.loading})
  local englishQuestion=Fill(EN.unassign,{wishlist='Plan one',target=named.label})..'\n'..EN.keep..'\n'..EN.auto_off
  local function Whole(what)
   local a=R.RarityChat('chat_selected',{target=named.label,place=named.place,state='auto_off',status=EN.state.auto_off})
   local b=R.RarityChat('chat_unknown',{target=named.label,place=named.place,reason='loading'})
   local q,b1,b2=R.RarityConfirmation({assigned=true,wishlist='Plan one',target=named.label,place=named.place,auto=false})
   return a,b,q,b1,b2
  end
  local text,format=Loc.Text,Loc.Format
  local function Without(keys)
   Loc.Text=function(key,p) if keys[key] then return text(key,{}) end return text(key,p) end
   Loc.Format=function(key,args,p) if keys[key] then return format(key,args,{}) end return format(key,args,p) end
  end
  local function Restore() Loc.Text,Loc.Format=text,format end
  Without({[StateKey('auto_off')]=true})
  local a=Whole();Restore()
  check(a==englishSelected,tag..'a selected line whose state sentence the pack lacks is the whole English line',a)
  Without({[ReasonKey('loading')]=true})
  local _,b=Whole();Restore()
  check(b==englishUnknown,tag..'an unknown line whose reason the pack lacks is the whole English line',b)
  for _,lacking in ipairs({K.keep,K.unassign,K.auto_off,K.confirm,K.cancel,'editor.value.saved_build_named_slot'}) do
   Without({[lacking]=true})
   local _,_,q,b1,b2=Whole();Restore()
   check(q==englishQuestion and b1==EN.confirm and b2==EN.cancel,
    tag..'a confirmation with a part the pack lacks ('..lacking..') is English whole, buttons too',q..' / '..tostring(b1)..' / '..tostring(b2))
  end
  Loc.Text=function() return Loc.UNAVAILABLE,'unavailable','test' end
  Loc.Format=function() return Loc.UNAVAILABLE,'unavailable','test' end
  local a2,b2,q2,c1,c2=Whole()
  local stopped=R.RarityChat('chat_auto_stopped')
  local short=R.RarityShortShown('paused','paused')
  Restore()
  check(a2==englishSelected and b2==englishUnknown and q2==englishQuestion and c1==EN.confirm and c2==EN.cancel
   and stopped==EN.chat.chat_auto_stopped and short=='paused',tag..'while the seam cannot answer every line is English, whole',a2)
  local noPlace=R.RarityChat('chat_selected',{target=named.label,state='auto_off',status=EN.state.auto_off})
  local q3,d1,d2=R.RarityConfirmation({assigned=true,wishlist='Plan one',target=named.label,auto=false})
  check(noPlace==englishSelected and q3==englishQuestion and d1==EN.confirm and d2==EN.cancel,
   tag..'a destination without its parts gives the whole English line and question',noPlace)
  -- A name's own bytes pass through unparsed.
  local odd=R.RarityConfirmation({assigned=true,wishlist='A {target} %s',target='Saved Build "B {wishlist} %d" (slot 2)',auto=false,
   place={kind='savedBuild',slot='2',name='B {wishlist} %d'}})
  check(odd:find('A {target} %s',1,true) and odd:find('B {wishlist} %d',1,true),tag..'names holding braces and percent signs are shown as they are',odd)
 end

 -- 7. The real choice on the first run, Auto OFF: selected at once.
 local firstRun=pack and pack[K.first_run] or EN.first_run
 local before=#L.chat
 local result=Nexus.JournalTab.UseRarityAutoPick();L.Advance(1)
 check(result==false and Nexus.Store.Settings().autoPickLeveling==true,tag..'fixture: the first-run choice selected the mode at once',tostring(result))
 check(Said(YELLOW..Fill(Shown(K.selected,EN.selected),{target=firstRun,status=Shown(StateKey('auto_off'),EN.state.auto_off)})),
  tag..'the choice says in chat that it is selected, for where, and that Auto is OFF',table.concat(said,' // '))
 check(Chat(L,PREFIX..Shown(K.on,EN.on)),tag..'its command says the option is ON',tostring(L.chat[before+1]))
 check(Chat(L,PREFIX..Fill(Shown(K.explanation,EN.explanation:gsub('/nexus leveling on|off$','{command}')),{command=COMMAND})),
  tag..'its command explains the option, with the command as written',tostring(L.chat[#L.chat]))
 local header=Line()
 local expectedHeader=pack and Fill(pack['panel.value.wishlist_rarity_mode'],{state=pack[ShortKey('auto_off')]})
  or 'Auto-pick by rarity (Auto OFF)'
 check(header==expectedHeader,tag..'the Play header says the mode and Auto OFF',header)
 local hover=NexusPanel._contextWishlistHit and NexusPanel._contextWishlistHit._nexusFull
 check(type(hover)=='string' and hover:find(Shown(StateKey('auto_off'),EN.state.auto_off),1,true)
  and hover:find(Shown(K.rule,EN.rule),1,true),tag..'the header\'s hover gives the reason and the rule',tostring(hover))
 if pack and not PSEUDO and type(hover)=='string' then
  check(not hover:find(EN.state.auto_off,1,true) and not hover:find(EN.rule,1,true),tag..'and holds neither in English',hover)
 end
 -- Plan, with the mode still selected: its destination row and the chooser's
 -- row say the same mode and state word.
 local modeLine=pack and Fill(pack['panel.value.wishlist_rarity_mode'],{state=pack[ShortKey('auto_off')]})
  or 'Auto-pick by rarity (Auto OFF)'
 local rowLine=pack and Fill(pack['editor.menu.rarity_mode_state'],{state=pack[ShortKey('auto_off')]})
  or 'No Wishlist: auto-pick by rarity (Auto OFF)'
 Nexus.WishlistEditor.NewWishlist();L.Advance(1)
 local heldMode=NexusEditorFrame and NexusEditorFrame._rarityMode
 check(type(heldMode)=='table' and heldMode.text==modeLine,tag..'Plan holds the mode and Auto OFF for its destination row',
  type(heldMode)=='table' and heldMode.text)
 local destinationRow=NexusEditorFrame and NexusEditorFrame._destinationRow
 local cell=destinationRow and destinationRow.cells and destinationRow.cells[3] and tostring(destinationRow.cells[3]:GetText()) or ''
 check(cell:find(modeLine,1,true)~=nil and (not pack or PSEUDO or cell:find('Auto OFF',1,true)==nil),
  tag..'Plan\'s destination row says the mode and Auto OFF',cell)
 local switch=NexusWishlistEditorSwitchButton
 if check(switch~=nil,tag..'fixture: Plan has the chooser button') then switch:GetScript('OnClick')(switch) end
 local chooser=NexusWishlistEditorSwitchMenu
 local rowLabel=chooser and chooser.modeRow and chooser.modeRow._label:GetText()
 check(rowLabel==rowLine,tag..'the chooser\'s row says the mode and Auto OFF',tostring(rowLabel))
 -- Chosen again: turned off.
 said={}
 result=Nexus.JournalTab.UseRarityAutoPick();L.Advance(1)
 check(result==false and Nexus.Store.Settings().autoPickLeveling==false,tag..'fixture: choosing it again turned the option off')
 check(Said(YELLOW..Shown(CHAT_KEY.chat_deselected,EN.chat.chat_deselected)),tag..'chat says it is turned off',table.concat(said,' // '))
 check(Chat(L,PREFIX..Shown(K.off,EN.off)),tag..'its command says the option is OFF')
 -- The command's usage line.
 SlashCmdList.NEXUS('leveling sideways')
 check(Chat(L,PREFIX..Fill(Shown(K.usage,'usage: {command}'),{command=COMMAND})),tag..'a wrong argument gets the usage line',tostring(L.chat[#L.chat]))
 check(Nexus.Store.Settings().autoPickLeveling==false,tag..'and changes nothing')
 -- On a read-only saved root the command says its change is for this
 -- session only; the bare status line never does.
 do
  local internals=Nexus.MainInternals
  local readOnly=internals.SavedRootReadOnlyV1
  internals.SavedRootReadOnlyV1=function() return true end
  SlashCmdList.NEXUS('leveling on')
  check(Chat(L,PREFIX..Shown(K.on_session,EN.on_session)),tag..'on a read-only root the command says ON for this session only',tostring(L.chat[#L.chat-1]))
  SlashCmdList.NEXUS('leveling off')
  check(Chat(L,PREFIX..Shown(K.off_session,EN.off_session)),tag..'on a read-only root the command says OFF for this session only',tostring(L.chat[#L.chat-1]))
  local mark=#L.chat
  SlashCmdList.NEXUS('leveling')
  local status,noted=false,false
  for index=mark+1,#L.chat do
   if L.chat[index]==PREFIX..Shown(K.off,EN.off) then status=true end
   if L.chat[index]==PREFIX..Shown(K.off_session,EN.off_session) then noted=true end
  end
  check(status and not noted,tag..'the bare status line carries no session note',tostring(L.chat[mark+1]))
  internals.SavedRootReadOnlyV1=readOnly
 end
 Done()

 -- 8. A Wishlist assigned to a Saved Build: asked first, in one language.
 L=Boot(language,{before=TwoBuilds,after=Assigned})
 Loc,R=Nexus.Localization,Nexus.Readout
 local where=pack and Loc.Format('editor.value.saved_build_named_slot',{name='Build one',slot='1'})
  or 'Saved Build \'Build one\' (slot 1)'
 result=Nexus.JournalTab.UseRarityAutoPick()
 check(result==true and L.popup and L.popup.which==POPUP,tag..'fixture: the choice asks before it removes an assignment',tostring(result))
 local dialog=StaticPopupDialogs[POPUP]
 local question=Fill(Shown(K.unassign,EN.unassign),{wishlist='Plan one',target=where})..'\n'..Shown(K.keep,EN.keep)
  ..'\n'..Shown(K.auto_off,EN.auto_off)
 check(Question()==question:gsub('%%','%%%%'),tag..'the question names the Wishlist and the Saved Build',Question())
 check(dialog.button1==Shown(K.confirm,EN.confirm) and dialog.button2==Shown(K.cancel,EN.cancel),
  tag..'the question\'s buttons',tostring(dialog.button1)..' / '..tostring(dialog.button2))
 check(Nexus.Store.Settings().autoPickLeveling~=true and type(Nexus.Store.State().loadoutWishlists[1])=='table',tag..'asking changes nothing')
 said={}
 Accept(L);L.Advance(1)
 check(Nexus.Store.State().loadoutWishlists[1]==nil and type(Nexus.Store.State().loadoutWishlists[2])=='table'
  and Nexus.Store.Settings().autoPickLeveling==true and Nexus.RecomputeStats().autoEnabled~=true,
  tag..'accepting removes that one assignment, selects the mode and leaves Auto OFF')
 check(Said(YELLOW..Fill(Shown(K.selected,EN.selected),{target=where,status=Shown(StateKey('auto_off'),EN.state.auto_off)})),
  tag..'chat names the exact Saved Build after the accept',table.concat(said,' // '))
 Done()

 -- 9. Auto selected ON: the question says so, and the accept says Auto was turned OFF.
 L=Boot(language)
 SlashCmdList.NEXUS('auto');L.Advance(1)
 check(Nexus.RecomputeStats().autoEnabled==true,tag..'fixture: Auto is ON')
 result=Nexus.JournalTab.UseRarityAutoPick()
 check(result==true,tag..'fixture: with Auto ON the choice asks',tostring(result))
 check(Question()==(Fill(Shown(K.select,EN.select),{target=firstRun})..'\n'..Shown(K.auto_on,EN.auto_on)):gsub('%%','%%%%'),
  tag..'the question says that choosing this turns Auto OFF',Question())
 said={}
 Accept(L);L.Advance(1)
 check(Nexus.RecomputeStats().autoEnabled~=true and Nexus.Store.Settings().autoPickLeveling==true,tag..'the accept turns Auto OFF, then the option on')
 check(Said(YELLOW..Shown(CHAT_KEY.chat_auto_stopped,EN.chat.chat_auto_stopped)),tag..'chat says Auto was turned OFF',table.concat(said,' // '))
 Done()

 -- 10. The same saved data on a second boot: the same language.
 if language then
  L=Boot(language,{keepSaved=true})
  check(Nexus.Localization.ActiveLanguage()==language and Nexus.Store.Settings().autoPickLeveling==true,
   tag..'fixture: the second boot keeps the language and the selected mode',tostring(Nexus.Localization.ActiveLanguage()))
  check(have and Nexus.Readout.RarityChat('chat_auto_stopped')==pack[CHAT_KEY.chat_auto_stopped],tag..'the words follow the saved language after a second boot')
  Done()
 end
end

print=realPrint
if PSEUDO then return failures end
if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('rarity_choice_languages: '..#failures..' failure(s)')
 os.exit(1)
end
print('rarity_choice_languages: PASS')
