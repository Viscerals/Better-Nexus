-- The Auto and Auto-pick by rarity status, wait and hold wording on its visible
-- surfaces in a pseudo session: the Options hover of the main panel (its
-- status line), the recommendation line, the Auto button's hover, the
-- Reference window's live Auto lines, the main panel itself and the chat.
-- tests/prototype/auto_reason_languages.lua owns the scenarios (real triggers)
-- and checks them in English and the six shipped languages; with
-- AUTO_REASON_SCENARIOS_ONLY set it hands them over, and this file drives each
-- once in the pseudo session, where every seam answer is marked, and reads only
-- what a widget, a tooltip or the chat actually received (never a view model or
-- a function's return), so that tools/l10n_consumer_witness.py can observe the
-- rendering.
--
-- EXPECT: for each row of each scenario the surface of its kind, visible,
--   shows the pack's words inside the frame the surface uses:
--     status   a line of the Options hover (panel.tooltip.menu_status);
--     rec      the first line of the recommendation text on the panel;
--     now, because   a whole line of the Reference window's Auto page;
--     held     a line of the Auto button's hover;
--     chat     a chat line (after /nexus status);
--     panel    a text shown on the main panel.
--   Every word of a line that is not cut passed the seam.
-- GUARD: with the entries of the scenario's own keys missing from the pack the
--   same trigger shows the whole English meaning inside the same frame on the
--   same surface, never the pack's words.
-- The action and state words (automation.value.action_* and intent_*) are
-- never shown alone: they stand inside a sentence, as its slot. REACHED_WORDS
-- lists them. Two scenarios are added here for the words no scenario of
-- auto_reason_languages shows: an automatic Banish (a Wishlist, an offer with
-- no wanted Echo) and an automatic Reroll (the same with no Banish left).
-- Three sentences stay without a trigger, recorded and not counted:
--   automation.reason.random_roll_rarity_unknown   a card whose rarity is not
--     a valid number makes the adapter call the offer "not a clean three-card
--     board" first, so the policy's own sentence is never the one shown;
--   automation.reason.wait_action_confirmation and
--   automation.reason.random_roll_wait_action_confirmation   while an action
--     is unconfirmed the status says the action ("submitted take") and the
--     recommendation keeps the decision; the policy's own wait was not shown
--     in any state tried.
-- Synthetic offline evidence only: no fit, wrapping, glyph or native claim.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
AUTO_REASON_SCENARIOS_ONLY=true
local A=dofile('tests/prototype/auto_reason_languages.lua')
AUTO_REASON_SCENARIOS_ONLY=nil
assert(type(A)=='table' and type(A.SCENARIOS)=='table' and #A.SCENARIOS>20,'the Auto scenarios are handed over')

local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end
local function Format(key,args) return (Nexus.Localization.Format(key,args)) end
local function Has(list,line)
 for _,text in ipairs(list or {}) do if text==line then return true end end
 return false
end
-- The lines of a real hover of a visible button (its own OnEnter).
local function Hover(button)
 if not button or not button:IsVisible() then return {} end
 local enter=button:GetScript('OnEnter')
 if not enter then return {} end
 local lines={}
 for _,line in ipairs(S.CaptureTooltip(enter,button)) do lines[#lines+1]=tostring(line) end
 return lines
end
local function Texts(root)
 local out={}
 for _,item in ipairs(S.VisibleTexts(root)) do out[#out+1]=item.text end
 return out
end
-- What the surfaces received in this scenario.
local function Collect(H)
 local c={}
 c.options=Hover(NexusPanel and NexusPanel._menuBtn)
 c.auto=Hover(NexusPanel and NexusPanel._autoBtn)
 local roll=NexusPanel and NexusPanel._rollRec
 c.rec=roll and roll:IsVisible() and (roll:GetText() or ''):match('^[^\n]*') or nil
 c.panel=Texts(NexusPanel)
 SlashCmdList.NEXUS('status');H.Advance(.5)
 c.chat={}
 for i=1,#H.chat do c.chat[i]=H.chat[i] end
 -- The Auto page's "right now" lines close its complete text, which the
 -- player's Show details click shows under the short article.
 Nexus.Help.Show('rolling');H.Advance(.3)
 if not _G.NexusHelpWindow.detailsOpen then _G.NexusHelpWindow.details:Click();H.Advance(.3) end
 c.reference='\n'..table.concat(Texts(_G.NexusHelpWindow),'\n')..'\n'
 Nexus.Help.Hide()
 return c
end
local SHOWN={
 status=function(c,line) return Has(c.options,Format('panel.tooltip.menu_status',{status=line})),table.concat(c.options,' | ') end,
 rec=function(c,line) return c.rec==line,c.rec end,
 now=function(c,line) return c.reference:find('\n'..line..'\n',1,true)~=nil,#c.reference..' bytes on the Reference page' end,
 because=function(c,line) return c.reference:find('\n'..line..'\n',1,true)~=nil,#c.reference..' bytes on the Reference page' end,
 held=function(c,line) return Has(c.auto,line),table.concat(c.auto,' | ') end,
 chat=function(c,line) return Has(c.chat,line),table.concat(c.chat,' | ') end,
 panel=function(c,line) return Has(c.panel,line),#c.panel..' panel texts' end,
}
-- Words that are data, never translated: the chat prefix and a level tag.
local function Data(word) return word=='Nexus' end

local PSEUDO=S.PseudoEntries()
-- The scenarios handed over, then the two added here.
local SCENARIOS={}
for index,scenario in ipairs(A.SCENARIOS) do SCENARIOS[index]=scenario end
do
 local JUNK={{spellId=200020,quality=0},{spellId=200021,quality=1},{spellId=200022,quality=2}}
 local function Action(action,before)
  local word='automation.value.action_'..action
  SCENARIOS[#SCENARIOS+1]={name='Wishlist: an automatic '..action..' sent',run=function(language)
    local H=A.FirstRun(language,{before=before})
    H.Board(JUNK);H.Notify();H.Advance(.5);SlashCmdList.NEXUS('auto');H.Advance(1.2)
    local sent=H.actions[#H.actions]
    assert(sent and sent[1]==action,'fixture: Auto sent the '..action..' ('..tostring(sent and sent[1])..')')
    return H
   end,rows={
    {'status',A.FRAME.plain,{'automation.status.action_wait',state='automation.value.intent_submitted',action=word}},
    {'now',A.NOW.waiting,{'automation.reason.action_result_wait',action=word,state='automation.value.intent_submitted'}}}}
 end
 Action('banish')
 Action('reroll',function(h) h.run.remainingBanishes=0 end)
end
local function Run(scenario,entries)
 S.InstallBootHook(nil,entries)
 local H=scenario.run('frFR')
 assert(Nexus.Localization.ActiveLanguage()=='frFR','pseudo session')
 return Collect(H)
end

local reached,words={},{}
for _,scenario in ipairs(SCENARIOS) do
 local where=scenario.name..': '
 local scenarioKeys={}
 -- EXPECT: the pack's words on each row's surface.
 local ok,err=pcall(function()
  local c=Run(scenario,PSEUDO)
  for index,row in ipairs(scenario.rows) do
   local kind,frame,spec=row[1],row[2],row[3]
   local label=where..kind..' #'..index..': '
   local meaning=A.Meaning(spec,PSEUDO)
   if check(meaning~=nil,label..'the pseudo pack has every part of the meaning') then
    local line=frame.loc(meaning)
    local shown,detail=SHOWN[kind](c,line)
    if check(shown,label..'the pack\'s words are shown: '..line,detail) then
     for key in pairs(A.MeaningKeys(spec)) do
      scenarioKeys[key]=true
      if key:find('^automation%.value%.action_') or key:find('^automation%.value%.intent_') then words[key]=true
      else reached[key]=true end
     end
    end
    local _,balanced=S.Unmarked(line)
    if balanced then check(S.LooksUntranslated(line,Data)==nil,label..'every word passed the seam',S.LooksUntranslated(line,Data)) end
   end
  end
 end)
 check(ok,where..'the scenario runs in the pseudo session',err)
 A.Done()
 -- GUARD: without the scenario's own entries the same surfaces show English.
 ok,err=pcall(function()
  local entries={}
  for key,text in pairs(PSEUDO) do entries[key]=text end
  for _,row in ipairs(scenario.rows) do for key in pairs(A.MeaningKeys(row[3])) do entries[key]=nil end end
  local c=Run(scenario,entries)
  for index,row in ipairs(scenario.rows) do
   local kind,frame,spec=row[1],row[2],row[3]
   local english=A.Meaning(spec,A.ENGLISH)
   local line=frame.loc(english)
   local shown,detail=SHOWN[kind](c,line)
   check(shown,where..kind..' #'..index..': with the entries missing the whole English is shown: '..line,detail)
   -- (The frame's own marks hide a slot from the pseudo scan, so the English
   -- line is told apart from the pack's by its bytes.)
   check(line~=frame.loc(A.Meaning(spec,PSEUDO)) and line:find(english,1,true)~=nil,
    where..kind..' #'..index..': that line holds the English meaning, not the words of the pack')
  end
 end)
 check(ok,where..'the scenario runs with its entries missing',err)
 A.Done()
end

-- The words shown only inside a sentence, and the ones no scenario shows.
local REACHED_WORDS={'automation.value.action_take','automation.value.action_banish','automation.value.action_freeze',
 'automation.value.action_reroll','automation.value.action_reveal','automation.value.intent_submitted',
 'automation.value.intent_uncertain','automation.value.intent_expired','automation.value.intent_rejected'}
for _,key in ipairs(REACHED_WORDS) do check(words[key]==true,'a scenario shows the word inside a sentence: '..key) end
local sentences,unreached=0,{}
for key in pairs(A.NEW) do
 if not key:find('^automation%.value%.action_') and not key:find('^automation%.value%.intent_') then
  if reached[key] then sentences=sentences+1 else unreached[#unreached+1]=key end
 end
end
table.sort(unreached)

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_auto_reasons: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print(('PASS l10n_auto_reasons scenarios=%d sentences=%d words_in_sentences=%d checks=%d; no scenario: %s (synthetic offline; native NOT_RUN)')
 :format(#SCENARIOS,sentences,#REACHED_WORDS,checks,table.concat(unreached,', ')))
