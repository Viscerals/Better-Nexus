-- The Auto and Auto-pick by rarity status, wait and hold wording in every language
-- (l10n reachable sweep, surface "auto"): the main panel's status (Options
-- hover), its recommendation line, the "Now:" / "held" / "Paused because:"
-- lines of the Auto hover and of the Reference window's live Auto lines, the
-- setup hint of an empty Saved Build, the chat notices and the /nexus status
-- advisor line showed a raw English runtime sentence inside (or instead of) a
-- translated line.
--
-- EXPECT (fails until the keys of NEW below are catalog keys with an entry in
--   every pack): in each of the six languages each of those texts is the
--   session pack's own entry for its key, with every worded slot (an action
--   or state word) from the same pack, inside the frame the surface already
--   used; the meanings are catalog keys of their kind whose English base is
--   the former English.
-- GUARD (holds now): an English session shows every line byte for byte as
--   before (restated here, never read from the code under test); the raw
--   status, recommendation and reason the engine reports are the English
--   they were, in every language; with the seam answering its English base
--   for these keys, with one part of a worded sentence missing, and with the
--   seam absent, the whole English is shown, never a sentence in two
--   languages.
-- Synthetic; no game client: fluency, width, wrapping and glyphs in the
-- 3.3.5a client are native and human evidence this does not give.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local realPrint=print
local afterBoot
local function Boot(language,o)
 o=o or {}
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusEditorFrame=nil;NexusHelpWindow=nil
 NexusWishlistEditorRail=nil;NexusWishlistNameInput=nil
 EchoOptimizer=nil
 print=realPrint
 local H=dofile('tests/prototype/harness.lua');H.pendingRolls=40;H.playerLevel=o.level or 10
 if language then NexusDB={settings={uiLanguage=language}} end
 if o.before then o.before(H) end
 H.Boot()
 if afterBoot then afterBoot() end
 print=function() end
 Nexus.Panel.Show();H.Advance(1)
 return H
end
local function Done() print=realPrint end

local EM='\226\128\148'
local PREFIX='|cff7fd5ffNexus:|r '

-- The new meanings: key -> {kind, the English shown before (restated)}.
local NEW={}
local ORDER={}
local function add(key,kind,english) NEW[key]={kind=kind,english=english};ORDER[#ORDER+1]=key end
add('automation.status.random_roll_idle_level1','text','Auto-pick by rarity: idle at level 1 (no level-up offer yet; no tome setup)')
add('automation.status.random_roll_stopped_level80','text','Auto-pick by rarity: stopped at level 80 (it picks only at levels 2-79; no save or search)')
add('automation.status.random_roll_stopped_level80_sent','block','Auto-pick by rarity: stopped at level 80; the Echo selection already sent still waits for its result (nothing is resent)')
add('automation.status.level_unknown','text','the character level is unknown')
add('automation.status.save_unavailable','text','Automatic saving is not available with this game client -- finished run not saved')
add('automation.chat.save_unavailable','block','Automatic saving is not available with this game client. This finished run was not saved and Nexus will not keep retrying; your Saved Builds are unchanged.')
add('automation.reason.random_roll_highest_rarity','text','Auto-pick by rarity: highest-rarity offer (first current offer on a tie)')
add('automation.reason.random_roll_not_clean_board','text','Auto-pick by rarity: the offer is not a clean three-card board; pick manually')
add('automation.reason.random_roll_two_rarities','text','Auto-pick by rarity: one Echo is offered at two rarities')
add('automation.reason.random_roll_rarity_unknown','text','Auto-pick by rarity: the rarity of an offer is unknown; pick manually')
add('automation.reason.random_roll_wait_pending_pick_count','text','Auto-pick by rarity: waiting for pending-pick count')
add('automation.reason.random_roll_wait_three_card_board','text','Auto-pick by rarity: waiting for three-card board')
add('automation.reason.random_roll_wait_action_confirmation','text','Auto-pick by rarity: waiting for action confirmation')
add('automation.reason.random_roll_wait_pick_window','text','Auto-pick by rarity: waiting for the game\'s own pick window to pass')
add('automation.reason.random_roll_orb_active_or_unknown','text','Auto-pick by rarity: Orb state active or unknown')
add('automation.reason.random_roll_wait_owned_sync','text','Auto-pick by rarity waits: owned Echoes not synchronized')
add('automation.reason.random_roll_wait_unassigned','text','Auto-pick by rarity waits: no Wishlist is not positively known (unassigned)')
add('automation.reason.random_roll_wait_loading','text','Auto-pick by rarity waits: no Wishlist is not positively known (loading)')
add('automation.reason.random_roll_wait_restoring','text','Auto-pick by rarity waits: no Wishlist is not positively known (restoring)')
add('automation.reason.random_roll_wait_unavailable','text','Auto-pick by rarity waits: no Wishlist is not positively known (unavailable)')
add('automation.reason.assign_wishlist','text','assign a Wishlist')
add('automation.reason.wait_locked_echo_state','text','waiting for locked Echo state')
add('automation.reason.wait_action_confirmation','text','waiting for action confirmation')
add('automation.reason.wait_pick_window','text','waiting for the game\'s own pick window to pass')
add('automation.reason.souvenir_reveal','text','Give up the unneeded souvenir and reveal three Echoes (EchoWeaver)')
add('automation.reason.souvenir_reveal_sent','text','souvenir given up; waiting for the three revealed Echoes')
add('automation.reason.souvenir_player_choice','text','souvenir: take it or draw three random Echoes; the choice is left to the player')
add('automation.reason.auto_off','text','Auto is OFF: no rechecks and no automatic actions')
add('automation.reason.nothing_holds','text','nothing known here holds it')
add('automation.reason.game_action_pending','text','the game shows an Echo action or selection pending; Nexus sends no Echo action until it clears')
add('automation.reason.hold_manual_mode','text','manual mode')
add('automation.reason.hold_loading_screen','text','loading screen (waiting for world entry)')
add('automation.reason.hold_settling','text','settling after world entry')
add('automation.reason.hold_user_acting','text','user acting')
add('automation.reason.hold_client_auto_accept','text','client auto-accept re-enabled')
add('automation.reason.hold_other_addon','text','Another Echo automation addon is loaded -- disable it')
add('automation.value.action_take','text','take')
add('automation.value.action_banish','text','banish')
add('automation.value.action_freeze','text','freeze')
add('automation.value.action_reroll','text','reroll')
add('automation.value.action_reveal','text','reveal')
add('automation.value.intent_submitted','text','submitted')
add('automation.value.intent_uncertain','text','uncertain')
add('automation.value.intent_expired','text','expired')
add('automation.value.intent_rejected','text','rejected')
add('automation.value.no_improvement_farther','text','this run finished farther from the wishlist than your saved snapshot')
add('automation.value.no_improvement_no_exact_gain','text','no exact gain (wishlist +0, filler +0)')
add('automation.status.action_wait','template','{state} {action}')
add('automation.reason.action_result_wait','template','waiting for the result of the automatic {action} ({state})')
add('automation.reason.action_refused','template','the game refused the last automatic {action} on this choice; waiting for a new choice')
add('automation.reason.world_pending','template','no confirmed result for {action} sent before the loading screen -- turn Auto off and on to continue')
add('automation.status.loadout_empty','template','Loadout {slot} is empty. A Wishlist can be assigned once it holds Echoes.')
add('automation.status.loadout_unassigned','template','Loadout {slot} has no wishlist association. Set it in the Echo Journal.')

-- A meaning to show: a key (static), or {key, slot=meaning or value, ...}.
-- Said(spec, entries) is its text from `entries` (key -> text), nil when an
-- entry is missing.
local function Fill(template,values)
 local missing=false
 local text=tostring(template):gsub('{(%w+)}',function(slot)
  if values[slot]==nil then missing=true;return '' end
  return tostring(values[slot])
 end)
 if missing then return nil end
 return text
end
local function Said(spec,entries)
 if type(spec)=='string' then
  if NEW[spec] then return entries[spec] end
  return spec
 end
 if type(spec)=='number' then return tostring(spec) end
 local template=entries[spec[1]]
 if type(template)~='string' then return nil end
 local values={}
 for name,part in pairs(spec) do
  if name~=1 then
   local shown=Said(part,entries)
   if shown==nil then return nil end
   values[name]=shown
  end
 end
 return Fill(template,values)
end
local ENGLISH={}
for key,row in pairs(NEW) do ENGLISH[key]=row.english end
local function Keys(spec,into)
 into=into or {}
 if type(spec)=='string' then if NEW[spec] then into[spec]=true end
 elseif type(spec)=='table' then for _,part in pairs(spec) do Keys(part,into) end end
 return into
end

-- The frames these texts already had (existing keys, not under test): the
-- former English restated, and the same frame through the seam.
local function Format(key,args) return (Nexus.Localization.Format(key,args)) end
local FRAME={
 plain={en=function(x) return x end,loc=function(x) return x end},
 level10={en=function(x) return 'L10 -- '..x end,loc=function(x) return 'L10 -- '..x end},
 paused={en=function(x) return 'auto paused: '..x end,
  loc=function(x) return Format('automation.status.auto_paused',{reason=x}) end},
 because={en=function(x) return 'Paused because: '..x end,
  loc=function(x) return Format('readout.body.scope_paused_because',{reason=x}) end},
 -- The hover bounds its reason to 160 bytes at a character boundary.
 held={en=function(x) return 'Auto is selected ON but held: '..Nexus.Identity.Utf8Prefix(x,160) end,
  loc=function(x) return Format('panel.tooltip.auto_on_held',{reason=Nexus.Identity.Utf8Prefix(x,160)}) end},
 chatPaused={en=function(x) return PREFIX..'Auto is ON but paused: '..x end,
  loc=function(x) return PREFIX..Format('automation.chat.auto_on_paused',{reason=x}) end},
 chat={en=function(x) return PREFIX..x end,loc=function(x) return PREFIX..x end},
 advisor={en=function(x) return PREFIX..'WISHLIST: none -- advisor only  ('..x..')' end,
  loc=function(x) return PREFIX..Format('command.chat.status_target_none_note',{note=x}) end},
}
local function Now(word,key)
 return {en=function(x) return 'Now: '..word..' -- '..x end,
  loc=function(x) return Format('panel.tooltip.auto_now_reason',{state=(Nexus.Localization.Text(key)),reason=x}) end}
end
local function NoImprovement(name)
 return {en=function(x) return 'Working toward \''..name..'\' '..EM..' run complete, no improvement ('..x..')' end,
  loc=function(x) return Format('automation.status.no_improvement',{wishlist=name,detail=x}) end}
end
local NOW={ready=Now('ready','panel.value.auto_now_ready'),off=Now('off','panel.value.auto_now_off'),
 waiting=Now('waiting','panel.value.auto_now_waiting'),paused=Now('paused','panel.value.auto_now_paused')}

-- What a scenario shows, read from the real surfaces.
local function VisibleTexts(root,out,seen)
 out=out or {};seen=seen or {}
 if type(root)~='table' or seen[root] then return out end
 seen[root]=true
 if root.IsShown and not root:IsShown() then return out end
 if root.GetText then
  local ok,text=pcall(root.GetText,root)
  if ok and type(text)=='string' and text~='' then out[#out+1]=text end
 end
 for _,region in ipairs(rawget(root,'regions') or {}) do VisibleTexts(region,out,seen) end
 for _,child in ipairs(rawget(root,'children') or {}) do VisibleTexts(child,out,seen) end
 return out
end
local function Hover(script,owner)
 local lines={}
 local tip=GameTooltip
 local addLine,setText=rawget(tip,'AddLine'),rawget(tip,'SetText')
 rawset(tip,'AddLine',function(_,text) lines[#lines+1]=tostring(text) end)
 rawset(tip,'SetText',function(_,text) lines[#lines+1]=tostring(text) end)
 pcall(script,owner)
 rawset(tip,'AddLine',addLine);rawset(tip,'SetText',setText)
 return lines
end
local function Capture(H)
 local c={}
 local model=Nexus.Panel._lastModel or {}
 local record=rawget(model,'_nexusPanelPresentation')
 local raw=type(record)=='table' and type(record.raw)=='table' and record.raw or {}
 c.rawStatus,c.status=raw.status,model.status
 c.rawRec,c.rec=raw.recommendation,model.recommendation
 c.rawNow=type(model.effective)=='table' and model.effective.reason or nil
 c.rawHeld=model.paused
 c.hover=Nexus.Panel.StatusTooltipText()
 c.menuHover={}
 local menu=NexusPanel and NexusPanel._menuBtn
 local enter=menu and menu.GetScript and menu:GetScript('OnEnter')
 if enter then c.menuHover=Hover(enter,menu) end
 c.detail=Nexus.Panel.AutoDetailLines() or {}
 c.summary=Nexus.Panel.AutoSummaryLines() or {}
 local roll=NexusPanel and NexusPanel._rollRec
 c.recText=roll and roll:IsShown() and roll:GetText() or nil
 c.panel=VisibleTexts(NexusPanel)
 c.chat={}
 for i=1,#H.chat do c.chat[i]=H.chat[i] end
 local before=#H.chat
 SlashCmdList.NEXUS('status');H.Advance(.5)
 for i=before+1,#H.chat do c.chat[#c.chat+1]=H.chat[i] end
 return c
end
local function Has(list,line)
 for _,text in ipairs(list or {}) do if text==line then return true end end
 return false
end
-- where -> shown(c, line): whether the surface shows exactly `line`; raw(c):
-- the engine's own string for it.
local WHERE={
 status={shown=function(c,line)
   local menu=Format('panel.tooltip.menu_status',{status=line})
   return c.status==line and c.hover==line and Has(c.menuHover,menu),
    tostring(c.status)..' / hover '..tostring(c.hover)..' / '..table.concat(c.menuHover,' | ')
  end,raw=function(c) return c.rawStatus end},
 rec={shown=function(c,line)
   local first=c.recText and c.recText:match('^[^\n]*') or nil
   return c.rec==line and first==line,tostring(c.rec)..' / '..tostring(first)
  end,raw=function(c) return c.rawRec end},
 now={shown=function(c,line) return c.detail[#c.detail]==line,tostring(c.detail[#c.detail]) end,
  raw=function(c) return c.rawNow end},
 because={shown=function(c,line) return Has(c.detail,line),table.concat(c.detail,' | ') end,
  raw=function(c) return c.rawHeld end},
 held={shown=function(c,line) return c.summary[1]==line,tostring(c.summary[1]) end,
  raw=function(c) return c.rawHeld end},
 chat={shown=function(c,line) return Has(c.chat,line),table.concat(c.chat,' | ') end},
 panel={shown=function(c,line) return Has(c.panel,line),'panel texts: '..#c.panel end},
}

-- The scenarios: the real triggers (fixtures of rarity_auto_pick_mode.lua,
-- automation.lua, updated_provider_settle_runtime.lua,
-- automation_souvenir_reveal.lua). rows: {where, frame, meaning, raw}.
local BOARD={{spellId=200001,quality=1},{spellId=200004,quality=4},{spellId=200003,quality=4}}
local SCENARIOS={}
local function Scenario(name,run,rows) SCENARIOS[#SCENARIOS+1]={name=name,run=run,rows=rows} end
local function RandomRoll(o)
 return function(language)
  local H=Boot(language,{level=o.level or 10,before=o.before})
  SlashCmdList.NEXUS('leveling on')
  if o.pre then o.pre(H) end
  if o.board~=false then H.Board(o.board or BOARD);H.Notify() end
  if o.auto~=false then SlashCmdList.NEXUS('auto') end
  H.Advance(o.wait or 3)
  if o.post then o.post(H) end
  return H
 end
end
local HIGHEST='automation.reason.random_roll_highest_rarity'
local NOTHING={'now',NOW.ready,'automation.reason.nothing_holds','nothing known here holds it'}
local function StatusAndRec(key)
 return {{'status',FRAME.plain,key,'waiting: '..NEW[key].english},{'rec',FRAME.plain,key,NEW[key].english}}
end
Scenario('Auto-pick by rarity at level 1',RandomRoll({level=1,board=false}),{
 {'status',FRAME.plain,'automation.status.random_roll_idle_level1','Auto-pick by rarity: idle at level 1 (no level-up offer yet; no tome setup)'},
 NOTHING})
Scenario('Auto-pick by rarity at level 80',RandomRoll({level=80,board=false}),{
 {'status',FRAME.plain,'automation.status.random_roll_stopped_level80','Auto-pick by rarity: stopped at level 80 (it picks only at levels 2-79; no save or search)'}})
Scenario('Auto-pick by rarity: a Take sent at 79, then level 80',
 RandomRoll({level=79,post=function(H) H.playerLevel=80;H.Fire('PLAYER_LEVEL_UP',80);H.Notify();H.Advance(3) end}),{
 {'status',FRAME.plain,'automation.status.random_roll_stopped_level80_sent','Auto-pick by rarity: stopped at level 80; the Echo selection already sent still waits for its result (nothing is resent)'}})
Scenario('the character level is not a number',function(language)
  local H=Boot(language,{level=10});H.playerLevel='ten';SlashCmdList.NEXUS('auto');H.Notify();H.Advance(3);return H
 end,{{'status',FRAME.plain,'automation.status.level_unknown','waiting: the character level is unknown'}})
Scenario('Auto-pick by rarity offer with Auto OFF',RandomRoll({auto=false}),{
 {'status',FRAME.paused,'automation.reason.hold_manual_mode','auto paused: manual mode'},
 {'rec',FRAME.plain,HIGHEST,'Auto-pick by rarity: highest-rarity offer (first current offer on a tie)'},
 {'now',NOW.off,'automation.reason.auto_off','Auto is OFF: no rechecks and no automatic actions'}})
Scenario('Auto-pick by rarity: a two-card offer',RandomRoll({board={BOARD[1],BOARD[2]}}),StatusAndRec('automation.reason.random_roll_not_clean_board'))
Scenario('Auto-pick by rarity: one Echo at two rarities',
 RandomRoll({board={{spellId=200001,quality=1},{spellId=200001,quality=2},{spellId=200003,quality=3}}}),
 StatusAndRec('automation.reason.random_roll_two_rarities'))
Scenario('Auto-pick by rarity: no pending-pick count',RandomRoll({pre=function(H) H.pendingRolls='x' end}),
 StatusAndRec('automation.reason.random_roll_wait_pending_pick_count'))
Scenario('Auto-pick by rarity: Orb state unknown',RandomRoll({pre=function() ProjectEbonhold.OrbService={} end}),
 StatusAndRec('automation.reason.random_roll_orb_active_or_unknown'))
Scenario('Auto-pick by rarity: the game\'s own pick window',
 RandomRoll({before=function(h) h.service.GetServerActiveDesign=function() return 0 end end,level=2,wait=.3}),
 StatusAndRec('automation.reason.random_roll_wait_pick_window'))
Scenario('Auto-pick by rarity: owned Echoes not synchronized',RandomRoll({before=function(h) h.granted=nil end}),
 StatusAndRec('automation.reason.random_roll_wait_owned_sync'))
-- A fourth card on the offer: the decision waits for a three-card board.
Scenario('Auto-pick by rarity: a four-card offer',RandomRoll({board={BOARD[1],BOARD[2],BOARD[3],{spellId=200002,quality=2}}}),
 StatusAndRec('automation.reason.random_roll_wait_three_card_board'))
-- The Wishlist is not positively known: no Saved Build data yet (loading);
-- a Wishlist assigned, then the Saved Build data gone (restoring); a
-- Wishlist assigned whose Echo this client's catalog does not list
-- (unavailable). The player assigns through the adapter's own call.
Scenario('Auto-pick by rarity: the Saved Builds are still loading',
 RandomRoll({before=function(h) h.perks.serverBuildSlots=nil;h.perks.serverActiveSlot=nil end}),
 StatusAndRec('automation.reason.random_roll_wait_loading'))
Scenario('Auto-pick by rarity: the assigned Wishlist is being restored',RandomRoll({pre=function(H)
  H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=200001,quality=1,stacks=1}}}}
  H.perks.serverActiveSlot=1;H.Notify();H.Advance(1)
  assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,'First',{{spellId=200001,quality=1,stacks=1}}))
  H.perks.serverBuildSlots=nil;H.perks.serverActiveSlot=nil;H.Notify();H.Advance(1)
 end}),StatusAndRec('automation.reason.random_roll_wait_restoring'))
Scenario('Auto-pick by rarity: the assigned Wishlist cannot be resolved',RandomRoll({pre=function(H)
  H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=499999,quality=2,stacks=1}}}}
  H.perks.serverActiveSlot=1;H.Notify();H.Advance(1)
  assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,'First',{{spellId=499999,quality=2,stacks=1}}))
 end}),StatusAndRec('automation.reason.random_roll_wait_unavailable'))
local TWO_BUILDS={[1]={name='Build one',verified=true,echoes={{spellId=200001,quality=1,stacks=2}}},
 [2]={name='Build two',verified=true,echoes={}}}
local function Builds(active)
 return function(h) h.perks.serverActiveSlot=active;h.perks.serverBuildSlots=h.Clone(TWO_BUILDS) end
end
do
 local rows=StatusAndRec('automation.reason.random_roll_wait_unassigned')
 rows[#rows+1]={'chat',FRAME.advisor,{'automation.status.loadout_empty',slot=2},nil,
  'Loadout 2 is empty. A Wishlist can be assigned once it holds Echoes.'}
 rows[#rows+1]={'panel',FRAME.plain,{'automation.status.loadout_empty',slot=2},nil,
  'Loadout 2 is empty. A Wishlist can be assigned once it holds Echoes.'}
 Scenario('Auto-pick by rarity: the active Saved Build is empty',RandomRoll({before=Builds(2)}),rows)
end
Scenario('Auto-pick by rarity: a Take sent, Saved Build without a Wishlist',RandomRoll({before=Builds(1)}),{
 {'status',FRAME.plain,{'automation.status.action_wait',state='automation.value.intent_submitted',action='automation.value.action_take'},
  'waiting: submitted take','submitted take'},
 {'chat',FRAME.advisor,{'automation.status.loadout_unassigned',slot=1},nil,
  'Loadout 1 has no wishlist association. Set it in the Echo Journal.'}})
do
 local refused={'automation.reason.action_refused',action='automation.value.action_take'}
 local english='the game refused the last automatic take on this choice; waiting for a new choice'
 Scenario('Auto-pick by rarity: the game refuses the Take',
  RandomRoll({pre=function(H) H.service.SelectPerk=function() return false end end}),{
  {'status',FRAME.plain,{'automation.status.action_wait',state='automation.value.intent_rejected',action='automation.value.action_take'},
   'waiting: rejected take','rejected take'},
  {'now',NOW.waiting,refused,english,english},{'because',FRAME.because,refused,english,english},
  {'held',FRAME.held,refused,english,english}})
end
do
 local pending='automation.reason.game_action_pending'
 local english='the game shows an Echo action or selection pending; Nexus sends no Echo action until it clears'
 Scenario('Auto-pick by rarity: a reroll pending outside Nexus',RandomRoll({pre=function(H) H.perks.pendingReroll=true end}),{
  {'status',FRAME.level10,HIGHEST,'L10 -- Auto-pick by rarity: highest-rarity offer (first current offer on a tie)',
   'Auto-pick by rarity: highest-rarity offer (first current offer on a tie)'},
  {'now',NOW.waiting,pending,english},{'because',FRAME.because,pending,english},{'held',FRAME.held,pending,english}})
 Scenario('Auto-pick by rarity: the player picks in the game\'s window',
  RandomRoll({board=false,post=function(H)
   H.Board(BOARD);H.Notify();H.service.SelectPerk(200001);H.Fire('PLAYER_LEVEL_UP',11);H.Advance(.2)
  end}),{
  {'status',FRAME.paused,'automation.reason.hold_user_acting','auto paused: user acting','user acting'},
  {'now',NOW.paused,{'JOIN','automation.reason.hold_user_acting',pending},'user acting; '..english,'user acting; '..english}})
end
-- Another Echo automation addon is loaded (the game environment
-- rival_picker_detection.lua uses: its EchoOptimizer global, which
-- GameAdapter.RivalDetected reads), then Auto is turned on.
Scenario('Auto-pick by rarity: another Echo automation addon is loaded',
 RandomRoll({board=false,pre=function() EchoOptimizer={} end}),{
 {'now',NOW.paused,'automation.reason.hold_other_addon','Another Echo automation addon is loaded -- disable it'}})
local function FirstRun(language,o)
 o=o or {}
 local H=Boot(language,{level=10,before=function(h) h.pendingRolls=2;if o.before then o.before(h) end end})
 H.pendingRolls=2
 assert(Nexus.GameAdapter.SetFirstLoadoutWishlistIdentity('EchoWeaver planned',{{spellId=200001,quality=1,stacks=2}}))
 return H
end
local FREEZE_BOARD={{spellId=200001,quality=1},{spellId=200001,quality=1},{spellId=200021,quality=1}}
local PLAN_BOARD={{spellId=200001,quality=1},{spellId=200020,quality=0},{spellId=200021,quality=1}}
local function Frozen(language,seconds)
 local H=FirstRun(language);H.Board(FREEZE_BOARD);H.Notify();H.Advance(.5);SlashCmdList.NEXUS('auto');H.Advance(seconds)
 return H
end
do
 local function Wait(state) return {'automation.reason.action_result_wait',action='automation.value.action_freeze',state=state} end
 local function Status(state) return {'automation.status.action_wait',state=state,action='automation.value.action_freeze'} end
 Scenario('Wishlist: an automatic Freeze sent',function(language) return Frozen(language,1.2) end,{
  {'status',FRAME.plain,Status('automation.value.intent_submitted'),'waiting: submitted freeze','submitted freeze'},
  {'now',NOW.waiting,Wait('automation.value.intent_submitted'),'waiting for the result of the automatic freeze (submitted)',
   'waiting for the result of the automatic freeze (submitted)'}})
 local english='waiting for the result of the automatic freeze (expired)'
 local expired=Wait('automation.value.intent_expired')
 Scenario('Wishlist: the automatic Freeze not answered',function(language) return Frozen(language,13) end,{
  {'status',FRAME.plain,Status('automation.value.intent_expired'),'waiting: expired freeze','expired freeze'},
  {'now',NOW.waiting,expired,english,english},{'because',FRAME.because,expired,english,english},
  {'held',FRAME.held,expired,english,english}})
 -- The game clears its pending-freeze marker while the same offer stays and
 -- no freeze is granted: the result is uncertain (AutomationRuntime).
 local uncertainEnglish='waiting for the result of the automatic freeze (uncertain)'
 local uncertain=Wait('automation.value.intent_uncertain')
 Scenario('Wishlist: the automatic Freeze uncertain on the same offer',function(language)
  local H=Frozen(language,1.2);H.perks.pendingFreezeIndex=nil;H.Advance(1);return H end,{
  {'status',FRAME.plain,Status('automation.value.intent_uncertain'),'waiting: uncertain freeze','uncertain freeze'},
  {'now',NOW.waiting,uncertain,uncertainEnglish,uncertainEnglish},{'because',FRAME.because,uncertain,uncertainEnglish,uncertainEnglish},
  {'held',FRAME.held,uncertain,uncertainEnglish,uncertainEnglish}})
 local world={'automation.reason.world_pending',action='automation.value.action_freeze'}
 local worldEnglish='no confirmed result for freeze sent before the loading screen -- turn Auto off and on to continue'
 Scenario('Wishlist: a Freeze unanswered across a loading screen',function(language)
   local H=Frozen(language,1.2)
   H.Fire('PLAYER_LEAVING_WORLD');H.Board({});H.Notify();H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(1)
   H.Board(FREEZE_BOARD);H.Notify();H.Advance(14)
   return H
  end,{
  {'status',FRAME.paused,world,'auto paused: '..worldEnglish,worldEnglish},
  {'now',NOW.paused,world,worldEnglish,worldEnglish},{'because',FRAME.because,world,worldEnglish,worldEnglish},
  {'held',FRAME.held,world,worldEnglish,worldEnglish},{'chat',FRAME.chatPaused,world,nil,worldEnglish}})
 Scenario('Wishlist: a loading screen in progress',function(language)
   local H=Frozen(language,1.2);H.Fire('PLAYER_LEAVING_WORLD');H.Board({});H.Notify();H.Advance(1);return H
  end,{
  {'status',FRAME.paused,'automation.reason.hold_loading_screen','auto paused: loading screen (waiting for world entry)'},
  {'now',NOW.paused,'automation.reason.hold_loading_screen','loading screen (waiting for world entry)'}})
 Scenario('Wishlist: just after a loading screen',function(language)
   local H=Frozen(language,1.2)
   H.Fire('PLAYER_LEAVING_WORLD');H.Board({});H.Notify();H.Advance(2);H.Fire('PLAYER_ENTERING_WORLD');H.Advance(.3)
   return H
  end,{
  {'status',FRAME.paused,'automation.reason.hold_settling','auto paused: settling after world entry'},
  {'now',NOW.paused,'automation.reason.hold_settling','settling after world entry'}})
end
Scenario('Wishlist: the game\'s own auto-accept is on',function(language)
  local H=FirstRun(language);ProjectEbonholdOptionsService:SetSetting('autoAcceptLoadoutEchoes',true)
  H.Board(PLAN_BOARD);H.Notify();H.Advance(.5);SlashCmdList.NEXUS('auto');H.Advance(3)
  return H
 end,{
 {'status',FRAME.paused,'automation.reason.hold_client_auto_accept','auto paused: client auto-accept re-enabled'},
 {'now',NOW.paused,'automation.reason.hold_client_auto_accept','client auto-accept re-enabled'}})
Scenario('Wishlist: the locked Echo list is not readable',function(language)
  local H=FirstRun(language,{before=function(h) h.locked=nil end})
  H.Board(PLAN_BOARD);H.Notify();H.Advance(.5);SlashCmdList.NEXUS('auto');H.Advance(3)
  return H
 end,StatusAndRec('automation.reason.wait_locked_echo_state'))
Scenario('nothing assigned, Auto ON, an offer',function(language)
  local H=Boot(language,{level=10});SlashCmdList.NEXUS('auto');H.Advance(2);H.Board(BOARD);H.Notify();H.Advance(3);return H
 end,StatusAndRec('automation.reason.assign_wishlist'))
local function LevelEighty(id,name,noSave)
 return function(language)
  local H=Boot(language,{level=40,before=function(h)
   ProjectEbonhold.OrbService={IsStateKnown=function() return true end,IsOfferPending=function() return false end}
   local saved={}
   for i=1,79 do saved[#saved+1]={spellId=200000+i,quality=i%4,stacks=1} end
   h.perks.serverBuildSlots[1]={name='Main',verified=true,echoes=saved};h.perks.serverActiveSlot=1
   if noSave then h.service.SaveServerBuildSlot=nil end
  end})
  assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,name,{{spellId=id,quality=id%4,stacks=1}}))
  H.Notify();H.Advance(1)
  H.Board({{spellId=200002,quality=2},{spellId=200020,quality=0},{spellId=200021,quality=1}});H.Notify();H.Advance(1)
  H.perks.currentChoice=nil
  local granted={}
  for i=2,80 do granted['Echo '..i]={{spellId=200000+i,quality=i%4}} end
  H.granted=granted;H.playerLevel=80;H.Notify();H.Advance(1)
  SlashCmdList.NEXUS('auto');H.Advance(.2,.1);H.Notify();H.Advance(8,.1)
  return H
 end
end
Scenario('level 80: the run is farther from the Wishlist',LevelEighty(200001,'Plan A'),{
 {'status',NoImprovement('Plan A'),'automation.value.no_improvement_farther',
  'Working toward \'Plan A\' '..EM..' run complete, no improvement (this run finished farther from the wishlist than your saved snapshot)',
  'this run finished farther from the wishlist than your saved snapshot'}})
Scenario('level 80: no gain for the Wishlist',LevelEighty(200002,'Plan C'),{
 {'status',NoImprovement('Plan C'),'automation.value.no_improvement_no_exact_gain',
  'Working toward \'Plan C\' '..EM..' run complete, no improvement (no exact gain (wishlist +0, filler +0))',
  'no exact gain (wishlist +0, filler +0)'}})
Scenario('level 80: this game client has no save action',LevelEighty(200080,'Plan B',true),{
 {'status',FRAME.plain,'automation.status.save_unavailable','Automatic saving is not available with this game client -- finished run not saved'},
 {'chat',FRAME.chat,'automation.chat.save_unavailable'}})
local function Souvenir(o)
 local X,Y,Z=200001,200002,200030
 return function(language)
  local H=Boot(language,{level=10,before=function(h)
   h.pendingRolls=5;h.granted={};h.locked={}
   h.service.GetServerActiveDesign=function() return 0 end
   h.service.WantsMoreOfEcho=function(id) return o.wanted==true and id==Z end
  end})
  ProjectEbonhold.CS=ProjectEbonhold.CS or {};ProjectEbonhold.CS.REQUEST_PERK_MEMORY_DRAW=349
  ProjectEbonhold.sendToServer=function() end
  assert(Nexus.GameAdapter.SetFirstLoadoutWishlistIdentity('Synthetic Reveal',
   {{spellId=X,quality=X%4,stacks=1},{spellId=Y,quality=Y%4,stacks=1}},{})==true)
  H.perks.pendingRollsCount=4
  H.Board({{spellId=Z,quality=Z%4,isGuaranteed=true,memoryRemaining=1}});H.Notify();H.Advance(.5)
  if o.auto~=false then SlashCmdList.NEXUS('auto') end
  H.Advance(1.5)
  return H
 end
end
Scenario('souvenir: reveal recommended, Auto OFF',Souvenir({auto=false}),{
 {'rec',FRAME.plain,'automation.reason.souvenir_reveal','Give up the unneeded souvenir and reveal three Echoes (EchoWeaver)'}})
do
 local rows=StatusAndRec('automation.reason.souvenir_reveal_sent')
 rows[#rows+1]={'now',NOW.waiting,{'automation.reason.action_result_wait',action='automation.value.action_reveal',
  state='automation.value.intent_submitted'},'waiting for the result of the automatic reveal (submitted)',
  'waiting for the result of the automatic reveal (submitted)'}
 Scenario('souvenir: the reveal is sent',Souvenir({}),rows)
end
Scenario('souvenir: the game\'s own build wants it',Souvenir({wanted=true}),StatusAndRec('automation.reason.souvenir_player_choice'))

-- A row's meaning in English (restated) and from a pack. "JOIN" is the
-- code-owned "; " between a pause and the wait under it.
local function Meaning(spec,entries)
 if type(spec)=='table' and spec[1]=='JOIN' then
  local head,tail=Said(spec[2],entries),Said(spec[3],entries)
  return head and tail and (head..'; '..tail) or nil
 end
 return Said(spec,entries)
end
local function MeaningKeys(spec)
 if type(spec)=='table' and spec[1]=='JOIN' then return Keys(spec[3],Keys(spec[2])) end
 return Keys(spec)
end

-- The seam answering its English base for some keys (a missing entry).
local function Without(keys)
 local Loc=Nexus.Localization
 local text,format=Loc.Text,Loc.Format
 Loc.Text=function(key,p) if keys[key] then return text(key,{}) end return text(key,p) end
 Loc.Format=function(key,args,p) if keys[key] then return format(key,args,{}) end return format(key,args,p) end
 return function() Loc.Text,Loc.Format=text,format end
end
local ALL_NEW={}
for key in pairs(NEW) do ALL_NEW[key]=true end

-- Scenarios run again with every new key missing: the panel path shows the
-- whole English inside its frames.
local REPEATED={['Wishlist: the automatic Freeze not answered']=true,['Auto-pick by rarity: the active Saved Build is empty']=true,
 ['Wishlist: a Freeze unanswered across a loading screen']=true}

-- tests/prototype/l10n_auto_reasons.lua drives the scenarios above once more in a
-- pseudo session. With this global set it receives them and nothing below runs.
if AUTO_REASON_SCENARIOS_ONLY then
 return {SCENARIOS=SCENARIOS,NEW=NEW,ENGLISH=ENGLISH,Meaning=Meaning,MeaningKeys=MeaningKeys,Done=Done,
  RandomRoll=RandomRoll,FirstRun=FirstRun,StatusAndRec=StatusAndRec,FRAME=FRAME,NOW=NOW}
end

for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 language=language or nil
 local tag=(language or 'English')..': '
 local packs
 for _,scenario in ipairs(SCENARIOS) do
  local okRun,H=pcall(scenario.run,language)
  local where=tag..scenario.name..': '
  if check(okRun,where..'fixture: the scenario runs',H) then
   local Loc=Nexus.Localization
   check(Loc.ActiveLanguage()==(language or 'enUS'),where..'fixture: the session language',tostring(Loc.ActiveLanguage()))
   packs=Nexus.LocalizationPacks
   local pack=language and packs[language] and packs[language].entries or nil
   local c=Capture(H)
   for index,row in ipairs(scenario.rows) do
    local place,frame,spec,raw,inner=WHERE[row[1]],row[2],row[3],row[4],row[5]
    local label=where..row[1]..' #'..index..': '
    local english=Meaning(spec,ENGLISH)
    -- (d) the engine's own string is the English it was.
    if raw and place.raw then
     check(place.raw(c)==raw,label..'the raw engine text is the former English',tostring(place.raw(c)))
    end
    if inner then check(english==inner,label..'fixture: the restated English of the meaning',tostring(english)) end
    if not language then
     -- (a) English: the exact former bytes.
     local ok,detail=place.shown(c,frame.en(english))
     check(ok,label..'English shows the former bytes: '..frame.en(english),detail)
    else
     -- (b) the pack's own entry, inside the same frame, and not the English.
     local shown=Meaning(spec,pack or {})
     if check(shown~=nil,label..'the pack has an entry for every part of the meaning') then
      local ok,detail=place.shown(c,frame.loc(shown))
      check(ok,label..'the pack\'s text is shown: '..frame.loc(shown),detail)
      check(shown~=english,label..'the pack\'s text is not the English',shown)
     end
    end
   end
   -- (c) every raw text through the display with the new keys missing, one
   -- part missing, and the seam absent: the whole former English.
   local user=Nexus.UserText
   for index,row in ipairs(scenario.rows) do
    local spec=row[3]
    local english=Meaning(spec,ENGLISH)
    local label=where..row[1]..' #'..index..': '
    local restore=Without(ALL_NEW)
    local all=user.Message(english)
    local recognized=user.Recognized(english)
    restore()
    check(all==english and recognized==english,label..'with the keys missing the whole English is shown',tostring(all))
    for key in pairs(MeaningKeys(spec)) do
     restore=Without({[key]=true})
     local one=user.Message(english)
     restore()
     check(one==english,label..'with one part missing ('..key..') the whole English is shown',tostring(one))
    end
    local seam=Nexus.Localization
    Nexus.Localization=nil
    local okAbsent,absent=pcall(user.Message,english)
    Nexus.Localization=seam
    check(okAbsent and absent==english,label..'with the seam absent the whole English is shown',tostring(absent))
    check(user.EnglishMessage(english)==english,label..'the English presentation keeps the former bytes')
   end
   -- (e) The Reference window's Auto page (ui/Help.lua, page 'rolling'),
   -- opened through its own Show, draws each Now and Paused-because line of
   -- the scenario whole (the session's words inside the same frame; English
   -- byte for byte), and the Orbs page of the same window draws none of them.
   local lines={}
   for index,row in ipairs(scenario.rows) do
    if row[1]=='now' or row[1]=='because' then
     local frame,spec,text=row[2],row[3],nil
     if language then
      local shown=Meaning(spec,pack or {})
      text=shown and frame.loc(shown) or nil
     else
      text=frame.en(Meaning(spec,ENGLISH))
     end
     if text then lines[#lines+1]={label=where..row[1]..' #'..index..': ',text=text} end
    end
   end
   if #lines>0 then
    -- A topic opens as its short article; the player's Show details click
    -- shows the page's complete text (with the Auto page's "right now"
    -- lines) in place.
    local function Page(id)
     Nexus.Help.Show(id);H.Advance(.3)
     local w=_G.NexusHelpWindow
     if not w.detailsOpen then w.details:Click();H.Advance(.3) end
     return table.concat(VisibleTexts(_G.NexusHelpWindow),'\n')
    end
    -- Each line whole: the page's text lines are compared, not substrings.
    local auto='\n'..Page('rolling')..'\n'
    for _,l in ipairs(lines) do
     check(auto:find('\n'..l.text..'\n',1,true)~=nil,l.label..'the Reference Auto page draws the line: '..l.text,#auto..' bytes shown')
    end
    local orbs=Page('orbs')
    check(orbs:find(Nexus.Localization.Text('help.title.page_orbs'),1,true)~=nil,where..'fixture: the Reference Orbs page is drawn')
    for _,l in ipairs(lines) do
     check(orbs:find(l.text,1,true)==nil,l.label..'the Reference Orbs page does not draw the line')
    end
    Nexus.Help.Hide()
   end
  end
  -- (c) on the panel path: the scenario again with every new key missing
  -- from the first frame on.
  if language and REPEATED[scenario.name] then
   afterBoot=function() Without(ALL_NEW) end
   local okAgain,again=pcall(scenario.run,language)
   afterBoot=nil
   if check(okAgain,where..'fixture: the scenario runs again',again) then
    local c=Capture(again)
    for index,row in ipairs(scenario.rows) do
     local place,frame,spec=WHERE[row[1]],row[2],row[3]
     local english=Meaning(spec,ENGLISH)
     local ok,detail=place.shown(c,frame.loc(english))
     check(ok,where..row[1]..' #'..index..': with the keys missing the surface shows the whole English in its frame: '
      ..frame.loc(english),detail)
    end
   end
  end
 end

 -- The catalog: every meaning is a key of its kind whose English base is the
 -- former English, and each pack has its own valid entry for it.
 Boot(language)
 local Loc=Nexus.Localization
 local pack=language and Nexus.LocalizationPacks[language] and Nexus.LocalizationPacks[language].entries or nil
 for _,key in ipairs(ORDER) do
  local row=NEW[key]
  check(Loc.Has(key)==true and Loc.Kind(key)==row.kind,tag..'the meaning is a catalog key of its kind: '..key,tostring(Loc.Kind(key)))
  check(Nexus.LocalizationEnglish[key]==row.english,tag..'its English base is the former English: '..key,
   tostring(Nexus.LocalizationEnglish[key]))
  if pack then
   local entry=pack[key]
   check(type(entry)=='string' and entry~='' and not entry:find('|',1,true) and not entry:find('\n',1,true),
    tag..'the pack has an entry without a bar or a line break: '..key)
   if type(entry)=='string' then
    for slot in row.english:gmatch('{(%w+)}') do
     check(entry:find('{'..slot..'}',1,true)~=nil,tag..'the pack entry keeps the slot {'..slot..'}: '..key)
    end
   end
  end
 end
 -- The book the display consults names exactly these keys, and the raw
 -- producer text of each static meaning is its English base.
 local book=type(Nexus.MainAutoBook)=='function' and Nexus.MainAutoBook() or nil
 if check(type(book)=='table' and type(book.EXACT)=='table',tag..'the Auto phrase book is exported') then
  for raw,key in pairs(book.EXACT) do
   check(NEW[key]~=nil and NEW[key].english==raw,tag..'an exact entry maps its raw English to a listed key: '..key,raw)
  end
  for _,map in ipairs({book.ACTIONS,book.STATES,book.NO_IMPROVEMENT}) do
   for raw,key in pairs(map) do
    check(NEW[key]~=nil and NEW[key].english==raw,tag..'a worded value maps its raw English to a listed key: '..key,raw)
   end
  end
 end
 -- Texts no trigger above reaches (same map, static sentences): their raw
 -- English through the display, English and with the keys missing.
 for _,key in ipairs(ORDER) do
  local row=NEW[key]
  if row.kind~='template' and not key:find('^automation%.value%.') then
   local shown=Nexus.UserText.Message(row.english)
   if not language then
    check(shown==row.english,tag..'English shows the former bytes for the raw text of '..key,shown)
   elseif pack and type(pack[key])=='string' then
    check(shown==pack[key],tag..'the raw text of '..key..' is said from the pack',shown)
   end
  end
 end
 -- A sentence is never said in two languages: an unknown action or state
 -- word, a longer hold label and a joined pair with an unknown tail stay raw.
 for _,raw in ipairs({'submitted polish','waiting for the result of the automatic polish (submitted)',
  'no confirmed result for freeze and take sent before the loading screen -- turn Auto off and on to continue',
  'no confirmed result for 2 take requests sent before the loading screen -- turn Auto off and on to continue',
  'Nexus did not send the last automatic take on this choice (the memory card would be given up); waiting for a new choice',
  'user acting; something nobody words','Loadout 02 is empty. A Wishlist can be assigned once it holds Echoes.'}) do
  check(Nexus.UserText.Message(raw)==raw,tag..'a text outside the fixed set stays whole and raw: '..raw,Nexus.UserText.Message(raw))
 end
 -- The hold codes keep their plain-words sentences where the surface used
 -- them (ui/Readout.lua HOLD_TEXT is asked first).
 check(Nexus.Readout.AutoHoldText('user acting')==(Loc.Text('readout.status.hold_user_acting')),
  tag..'the held line keeps the plain-words sentence of a hold code')
end
Done()

-- Review follow-up (2026-11-30). (1) The Auto summary hover bounds its held
-- reason to 160 bytes (ui/Panel.lua HoldWords): the three long hold reasons
-- must fit that bound whole in every pack, with every action word, so the
-- hover never ends mid-sentence. (2) The setup hint says the adapter's
-- restoring / loading note through its key, as the status line does.
for _,language in ipairs({'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua')
 NexusDB={settings={uiLanguage=language}}
 H.perks.serverBuildSlots=nil;H.perks.serverActiveSlot=nil
 H.Boot()
 local quiet=print;print=function() end
 Nexus.Panel.Show();H.Advance(1)
 print=quiet
 local pack=Nexus.LocalizationPacks[language].entries
 local function Filled(key,word) return (tostring(pack[key]):gsub('{action}',function() return word end)) end
 for _,action in ipairs({'take','banish','freeze','reroll','reveal'}) do
  local word=tostring(pack['automation.value.action_'..action])
  for _,key in ipairs({'automation.reason.action_refused','automation.reason.world_pending'}) do
   check(#Filled(key,word)<=160,language..': the held reason fits the hover\'s 160-byte bound whole: '..key..' / '..action,#Filled(key,word))
  end
 end
 check(#tostring(pack['automation.reason.game_action_pending'])<=160,
  language..': the held reason fits the hover\'s 160-byte bound whole: automation.reason.game_action_pending',
  #tostring(pack['automation.reason.game_action_pending']))
 local model=Nexus.Panel._lastModel
 local raw=type(model)=='table' and type(model.assignment)=='table' and model.assignment.note or nil
 check(raw=='Waiting for loadout data...',language..': fixture: the adapter\'s raw loading note is unchanged',tostring(raw))
 local seen,english=false,false
 for _,region in ipairs({NexusPanel:GetRegions()}) do
  if region.GetText and region:IsVisible() then
   local text=region:GetText()
   if text==pack['orb.assignment.waiting_loadout'] then seen=true end
   if text=='Waiting for loadout data...' then english=true end
  end
 end
 check(seen and not english and pack['orb.assignment.waiting_loadout']~='Waiting for loadout data...',
  language..': the setup hint says the loading note from the pack, not in English')
end
do
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 local H=dofile('tests/prototype/harness.lua')
 H.perks.serverBuildSlots=nil;H.perks.serverActiveSlot=nil
 H.Boot()
 local quiet=print;print=function() end
 Nexus.Panel.Show();H.Advance(1)
 print=quiet
 local seen=false
 for _,region in ipairs({NexusPanel:GetRegions()}) do
  if region.GetText and region:IsVisible() and region:GetText()=='Waiting for loadout data...' then seen=true end
 end
 check(seen,'English: the setup hint says the loading note as before')
end

if #failures>0 then
 for _,failure in ipairs(failures) do io.stderr:write('FAIL: '..failure..'\n') end
 error(#failures..' auto reason language check(s) failed',0)
end
print('PASS: Auto and Auto-pick by rarity status, wait and hold wording in English and six languages')
