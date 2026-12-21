-- The auto-pick by rarity words and the level-1 Echo Tome dialog on their
-- visible surfaces in a pseudo session.
-- Three fixtures own the real triggers and the checks, in English and the six
-- shipped languages: rarity_choice_real_triggers (each state of the mode on the
-- Play header, Plan's destination row and the chooser's row; the red chat line
-- for each real reason), rarity_choice_languages (the real choice: its chat
-- lines, the confirmation's question and buttons) and tome_popup_languages
-- (the dialog's question, progress, stalled and finished lines and buttons).
-- With L10N_PSEUDO_SESSION set each of them runs once in that one session
-- instead of its seven languages and returns its failures; this file sets it
-- and runs them, so that every one of their checks is made on marked text and
-- tools/l10n_consumer_witness.py can observe what product code showed.
--
-- EXPECT: each of the three reports no failure in the pseudo session.
-- GUARD: with one entry of a kind missing from the pack (a state word, a
--   reason, a line of the confirmation, the dialog's finished line) the fixture
--   that shows it reports failures, and with the entries back it does not.
-- What these fixtures cannot show, recorded and not counted:
--   journal.value.rarity_reason_unreadable   no real state gives this reason
--     (rarity_choice_real_triggers says so); it is worded only by a direct
--     call of the display function.
--   editor.value.rarity_short_auto_off ("Auto OFF") and
--   automation.button.tome_hide ("Hide")   each is shown, but two other keys
--     of the catalog have the same English, so in a pseudo session their
--     marked text is the same bytes and the witness cannot say which key a
--     surface shows. The fixtures above check them against the pack's entry;
--     that is not evidence of which key was asked for.
-- Synthetic offline evidence only: no fit, wrapping, glyph or native claim.
-- The harness popup has no text or button widgets: what the dialog shows is
-- the dialog table product code fills before it calls StaticPopup_Show.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local FIXTURES={'rarity_choice_real_triggers','rarity_choice_languages','tome_popup_languages'}
-- One run of a fixture in a pseudo session whose pack lacks `missing`.
local function Run(name,missing)
 local entries=S.PseudoEntries()
 for _,key in ipairs(missing or {}) do
  assert(entries[key]~=nil,'a key of the catalog: '..key)
  entries[key]=nil
 end
 L10N_PSEUDO_SESSION={language='frFR',entries=entries,install=function() S.InstallBootHook(nil,entries) end}
 local realPrint=print
 local ok,result=pcall(dofile,'tests/prototype/'..name..'.lua')
 print=realPrint
 L10N_PSEUDO_SESSION=nil
 if not ok then return nil,result end
 return result
end

for _,name in ipairs(FIXTURES) do
 local result,err=Run(name)
 if check(type(result)=='table',name..': runs in the pseudo session and returns its failures',err) then
  check(#result==0,name..': no failure in the pseudo session ('..#result..')',result[1])
 end
end

-- GUARD: an entry missing from the pack is a failure of the fixture that shows it.
local CONTROLS={
 {'rarity_choice_real_triggers','editor.value.rarity_short_paused'},
 {'rarity_choice_real_triggers','journal.value.rarity_reason_owner'},
 {'rarity_choice_languages','journal.popup.rarity_keep'},
 {'tome_popup_languages','automation.popup.tome_done'},
}
for _,control in ipairs(CONTROLS) do
 local name,key=control[1],control[2]
 local result,err=Run(name,{key})
 if check(type(result)=='table',name..' without '..key..': runs and returns its failures',err) then
  check(#result>0,name..' without '..key..': the missing entry is reported')
 end
end

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_rarity_tome_reach: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print(('PASS l10n_rarity_tome_reach fixtures=%d controls=%d checks=%d (synthetic offline; native NOT_RUN)'):format(#FIXTURES,#CONTROLS,checks))
