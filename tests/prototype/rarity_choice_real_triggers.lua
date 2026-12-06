-- The auto-pick by rarity words reached through real triggers in every
-- language (release check of 2026-12-03; rarity_choice_languages.lua proves
-- the same words through Readout's own calls and one first-run state).
--
-- EXPECT: in English and each of the six languages,
--   A. each state of the mode, reached in one session as a player reaches
--      it (Plan's rarity button at level 1, the level rising through
--      PLAYER_LEVEL_UP, /nexus pause and /nexus resume, /nexus auto on an
--      offer whose rarity is not known, then a clean offer), or from its own
--      saved data (autoPick off; a Wishlist assigned; an empty Saved Build),
--      says the pack's own state word, inside the pack's whole lines, on the
--      Play header and on Plan's destination row (its field label, cell
--      and hover line) while the mode is in use, and on the chooser's row
--      always;
--   B. Plan's rarity button, pressed while the assignment cannot be known,
--      prints one whole red line in the session's language naming the
--      destination and the pack's own words for the reason each real state
--      gives (loading, restoring, unavailable, empty_slot, first_run_plan,
--      first_run_plan_pending, no_saved_build, owner, not_confirmed;
--      `unreadable` has no real trigger), and selects and asks nothing.
--   A missing pack entry for a state word or a reason fails here; it is not
--   accepted as an English part of the session's sentence.
-- GUARD: English shows every line byte for byte as before (restated here,
--   never read from the code under test). Plan's destination row fits its
--   width: its visible cell may cut the mode line with "..." inside the
--   state word, never before it, and its hover holds the line whole; cut
--   rows are listed in the output as native layout evidence to look at.
-- Synthetic; no game client: the fluency of the wording, widths, wrapping,
-- glyphs and faces in the 3.3.5a client are native and human evidence this
-- does not give.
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
 NexusDB=nil
 print=realPrint
 local L=dofile('tests/prototype/harness.lua');L.pendingRolls=40;L.playerLevel=o.level or 10
 if language then NexusDB={settings={uiLanguage=language}} end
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
local function EmptyBuild(h) h.perks.serverActiveSlot=1
 h.perks.serverBuildSlots={[1]={name='Empty build',verified=true,echoes={}},[2]=h.Clone(SLOTS[2])} end

-- The English these surfaces showed at 9349a995, restated.
local EN={
 unknown='Nothing was changed: Nexus cannot confirm right now whether a Wishlist is assigned to {target} ({reason}). '
  ..'Try again when it has loaded, or use Unassign Wishlist in the Echo Journal.',
 reason={loading='still loading',restoring='restoring',unavailable='temporarily unavailable',
  empty_slot='this Saved Build holds no Echoes',first_run_plan='this Saved Build follows the first-run plan',
  first_run_plan_pending='a first-run plan is stored and would be assigned here in its place',
  no_saved_build='no Saved Build is selected',owner='the character is not known',not_confirmed='not confirmed'},
 short={running='ON',assigned='not in use',unknown='not known',level='levels 2-79 only',
  no_permission='autoPick off',paused='paused',auto_off='Auto OFF',waiting='waiting'},
 mode='Auto-pick by rarity ({state})',
 row='No Wishlist: auto-pick by rarity ({state})',
 target_unknown='the current Saved Build',
 slot='Saved Build slot {slot}',
 named='Saved Build \'{name}\' (slot {slot})',
 field='Wishlist',
 fieldLine='{label}: {value}',
}
local K={unknown='journal.chat.rarity_unknown',target_unknown='editor.tooltip.rarity_target_unknown',
 slot='term.saved_build_slot',named='editor.value.saved_build_named_slot',
 mode='panel.value.wishlist_rarity_mode',row='editor.menu.rarity_mode_state',
 field='usertext.label.field_wishlist',fieldLine='usertext.tooltip.field_line'}
local function ReasonKey(code) return 'journal.value.rarity_reason_'..code end
local function ShortKey(state) return 'editor.value.rarity_short_'..state end
local RED='|cffff6060Nexus:|r '
local function Fill(template,values)
 if type(template)~='string' then return nil end
 for _,value in pairs(values) do if type(value)~='string' then return nil end end
 return (template:gsub('{(%w+)}',function(slot) return values[slot] end))
end
local function Line()
 local caption=NexusPanel._contextWishlistCaption
 local c=caption and caption:IsShown() and (caption:GetText() or '') or ''
 local value=NexusPanel._contextWishlist:GetText()
 return c~='' and (c..' '..tostring(value)) or value
end
local cut={}

for _,language in ipairs(PSEUDO and {PSEUDO.language} or {false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 language=language or nil
 local tag=(language or 'English')..': '
 local pack -- the session pack's entries, read after the first boot
 -- What a key shows: the pack's entry in a language (a missing one fails
 -- here and leaves the expected line nil), the old English otherwise.
 local function Own(key,english,label)
  if not pack then return english end
  local entry=pack[key]
  check(type(entry)=='string',label..'the pack has an entry: '..key,entry)
  return entry
 end

 -- A. The state words.
 do
  local function OpenPlan(B) Nexus.WishlistEditor.NewWishlist();B.Advance(1) end
  -- No forced redraw: the surfaces follow the trigger by their own refresh.
  local function Settle(B) B.Advance(1) end
  local function Read(state,inUse)
   local label=tag..'state word, '..state..': '
   local status=Nexus.JournalTab.RarityAutoPickStatus()
   check(status.mode and status.mode.state==state,label..'fixture: the mode is in this state',status.mode and status.mode.state)
   local word=Own(ShortKey(state),EN.short[state],label)
   local template=Own(K.mode,EN.mode,label)
   local modeLine=Fill(template,{state=word})
   local rowLine=Fill(Own(K.row,EN.row,label),{state=word})
   if inUse then
    check(modeLine~=nil and Line()==modeLine,label..'the Play header',Line())
    -- Plan's destination row: the field label, ": " (the row's own) and
    -- the mode line in its cell; the same as one line of its hover.
    local field=Own(K.field,EN.field,label)
    local cellLine=field and modeLine and (field..': '..modeLine)
    local hoverLine=Fill(Own(K.fieldLine,EN.fieldLine,label),{label=field,value=modeLine})
    local destination=NexusEditorFrame and NexusEditorFrame._destinationRow
    local third=destination and destination.cells and destination.cells[3]
    local cell=third and tostring(third:GetText()) or ''
    local inHover=false
    for line in (tostring(third and third._nexusFullText or '')..'\n'):gmatch('([^\n]*)\n') do
     if line==hoverLine then inHover=true end
    end
    check(hoverLine~=nil and inHover,label..'Plan\'s destination row\'s hover holds the line whole: '..tostring(hoverLine),
     third and third._nexusFullText)
    -- The visible cell is that line whole, or its exact start cut with "..."
    -- at a character boundary inside the state word, never before it.
    local ok=cellLine~=nil and cell==cellLine
    if not ok and cellLine and cell:sub(-3)=='...' then
     local stem=cell:sub(1,-4)
     local slot=#field+2+template:find('{state}',1,true)
     local nextByte=cellLine:byte(#stem+1)
     ok=#stem>=slot and #stem<#cellLine and cellLine:sub(1,#stem)==stem and not (nextByte and nextByte>=128 and nextByte<192)
     if ok then cut[#cut+1]=label..cell end
    end
    check(ok,label..'Plan\'s destination row shows the line whole or cut inside the state word',cell..' // '..tostring(cellLine))
   end
   local switch=NexusWishlistEditorSwitchButton
   local shown
   if check(switch~=nil,label..'fixture: Plan has the chooser button') then
    switch:GetScript('OnClick')(switch)
    local menu=NexusWishlistEditorSwitchMenu
    shown=menu and menu:IsVisible() and menu.modeRow and menu.modeRow:IsShown() and menu.modeRow._label:GetText() or nil
    if menu and menu:IsVisible() then switch:GetScript('OnClick')(switch) end
   end
   check(rowLine~=nil and shown==rowLine,label..'the chooser\'s row',tostring(shown))
  end
  -- One session, as a player's: chosen at level 1, then level 10, a pause
  -- and its end, Auto ON on an offer whose rarity is not known, a clean offer.
  local B=Boot(language,{level=1})
  pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
  check(Nexus.Localization.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language')
  OpenPlan(B)
  local button=NexusWishlistEditorRarityButton
  if check(button~=nil,tag..'fixture: Plan has the rarity button') then button:GetScript('OnClick')(button) end
  B.Advance(1);Settle(B)
  check(Nexus.Store.Settings().autoPickLeveling==true,tag..'fixture: the button selected the mode')
  Read('level',true)
  B.playerLevel=10;B.Fire('PLAYER_LEVEL_UP',10);B.Advance(1);Settle(B)
  Read('auto_off',true)
  SlashCmdList.NEXUS('pause');Settle(B)
  Read('paused',true)
  SlashCmdList.NEXUS('resume');Settle(B)
  SlashCmdList.NEXUS('auto');B.Board({{spellId=200001,quality=1},{spellId=200004}});B.Notify();B.Advance(3);Settle(B)
  Read('waiting',true)
  B.Board({{spellId=200001,quality=1},{spellId=200004,quality=4},{spellId=200003,quality=4}})
  B.Notify();B.Advance(3);B.Advance(2);Settle(B)
  Read('running',true)
  Done()
  -- autoPick off (rarity_auto_pick_mode.lua M4's fixture), then chosen.
  B=Boot(language,{after=function() Nexus.Store.Settings().autoPick=false end})
  OpenPlan(B)
  button=NexusWishlistEditorRarityButton
  if check(button~=nil,tag..'fixture: Plan has the rarity button (autoPick off)') then button:GetScript('OnClick')(button) end
  B.Advance(1);Settle(B)
  Read('no_permission',true)
  Done()
  -- Not in use: a Wishlist assigned, and an empty Saved Build.
  B=Boot(language,{before=TwoBuilds,after=Assigned})
  SlashCmdList.NEXUS('leveling on');B.Advance(1);OpenPlan(B)
  Read('assigned',false)
  Done()
  B=Boot(language,{before=EmptyBuild})
  SlashCmdList.NEXUS('leveling on');B.Advance(1);OpenPlan(B)
  Read('unknown',false)
  Done()
 end

 -- B. The rarity button while the assignment cannot be known.
 do
  local CURRENT={label=EN.target_unknown,place={kind='unknown'}}
  local BUILD_ONE={label='Saved Build \'Build one\' (slot 1)',place={kind='savedBuild',slot='1',name='Build one'}}
  local EMPTY={label='Saved Build \'Empty build\' (slot 1)',place={kind='savedBuild',slot='1',name='Empty build'}}
  local SLOT3={label='Saved Build slot 3',place={kind='savedBuild',slot='3',name=''}}
  -- An assignment saved by an older version, to a slot this session cannot read.
  local function Legacy() assert(Nexus.MainInternals.StoreAuthorityOwner.UpdateStateV1(function(s) s.loadoutWishlists={[1]=101} end)) end
  local CASES={
   {'loading',CURRENT,{before=function(h) h.perks.serverActiveSlot=nil end}},
   {'restoring',CURRENT,{before=TwoBuilds,after=function(B) Assigned();B.perks.serverActiveSlot=nil end}},
   {'unavailable',BUILD_ONE,{before=TwoBuilds,after=Legacy}},
   {'empty_slot',EMPTY,{before=EmptyBuild}},
   {'first_run_plan',BUILD_ONE,{before=function(h) h.perks.serverActiveSlot=1
     h.perks.serverBuildSlots={[1]=h.Clone(SLOTS[1]),[101]={name='Plan A',verified=false,
      echoes={[1]={spellId=200003,quality=3,stacks=1},[3]={spellId=200004,quality=0,stacks=1}}}} end,after=Legacy}},
   {'first_run_plan_pending',BUILD_ONE,{before=TwoBuilds,after=function()
     assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,'Slot plan',{{spellId=200003,quality=3,stacks=1}}))
     assert(Nexus.GameAdapter.SetFirstLoadoutWishlistIdentity('Other first plan',{{spellId=200002,quality=2,stacks=1}})) end}},
   {'no_saved_build',CURRENT,{before=function(h) h.perks.serverActiveSlot=7;h.perks.serverBuildSlots=h.Clone(SLOTS) end}},
   {'owner',CURRENT,{before=TwoBuilds,after=function() UnitName=function() return 'Unknown','Ebonhold' end end}},
   {'not_confirmed',SLOT3,{before=function(h) h.perks.serverActiveSlot=3;h.perks.serverBuildSlots=h.Clone(SLOTS) end}},
  }
  local realUnitName=UnitName
  for _,case in ipairs(CASES) do
   local code,d=case[1],case[2]
   local label=tag..'the rarity button while not known, '..code..': '
   local B=Boot(language,case[3])
   local status=Nexus.JournalTab.RarityAutoPickStatus()
   check(status.assignment=='unknown' and status.reason==code,label..'fixture: the reason the state gives',
    tostring(status.assignment)..' / '..tostring(status.reason))
   Nexus.WishlistEditor.NewWishlist();B.Advance(1)
   local button=NexusWishlistEditorRarityButton
   said={}
   if check(button~=nil and button:IsVisible(),label..'fixture: Plan shows the rarity button') then
    button:GetScript('OnClick')(button)
   end
   B.Advance(1)
   local where=d.label
   if pack then
    if d.place.kind=='unknown' then where=Own(K.target_unknown,EN.target_unknown,label)
    elseif d.place.name=='' then where=Fill(Own(K.slot,EN.slot,label),{slot=d.place.slot})
    else where=Fill(Own(K.named,EN.named,label),{name=d.place.name,slot=d.place.slot}) end
   end
   local reason=Own(ReasonKey(code),EN.reason[code],label)
   local line=Fill(Own(K.unknown,EN.unknown,label),{target=where,reason=reason})
   line=line and RED..line
   local red={}
   for _,s in ipairs(said) do if s:sub(1,#RED)==RED then red[#red+1]=s end end
   check(line~=nil and #red==1 and red[1]==line,label..'the one red line is the expected line',
    'expected '..tostring(line)..' // shown '..table.concat(red,' // '))
   check(Nexus.Store.Settings().autoPickLeveling~=true and not B.popup,label..'nothing is selected and nothing is asked')
   UnitName=realUnitName
   Done()
  end
 end
end

print=realPrint
if PSEUDO then return failures,cut end
for _,c in ipairs(cut) do print('NOTE cut by width (whole in its hover): '..c) end
if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('rarity_choice_real_triggers: '..#failures..' failure(s)')
 os.exit(1)
end
print('rarity_choice_real_triggers: PASS')
