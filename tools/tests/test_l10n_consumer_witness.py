"""Runtime consumer witness (Refs #147): the controls of tools/l10n_consumer_witness.py and its
probe tests/prototype/l10n_witness_support.lua.

Registered in PYTHON_TESTS of tools/run_prototype_tests.py; tools/ci_check.py runs it as its own
process within PYTHON_TEST_TIMEOUT_SECONDS. The runtime controls need `luajit` on PATH, as the CI
suite does: a missing runtime fails them, it is never skipped.

Two things are tested. The evidence rule itself (every class but the last). And, in
RenderedOutputRegressionTests, that the keys listed in COVERED are still shown on their output:
since Dec 2026 this is the blocking check of what the product shows, in place of the assertion of
C2 (test_l10n_registry_consumers.py) that every declared key has a statically proved path to an
output, which never held. It covers three real paths and the listed keys only. This file never
asserts that every declared key is witnessed (it is not: see the tool's report), and it neither
reads nor judges the static receipt, which C2 still checks for broken references.

RecordAndReportTests need no runtime: the record parser accepts only a complete well-formed
record, a failed driver contributes nothing, and the classes follow the stated rule.
RuntimeControlTests boot the real TOC in the pseudo session of
tests/prototype/l10n_pseudo_support.lua under the probe, four times: unchanged; with a control
module appended in memory to the real bytes of ui/LoadingStatus.lua (so its calls are product
calls); and with the real consumer of one booted key replaced by its English literal, then by a
discarded call. CrossFileMenuFlowTests do the same for one real flow that crosses files, the
Options menu (ui/Panel.lua builds the rows, ui/Theme.lua gives them to the client's EasyMenu):
the listed fixture l10n_menu_reach unchanged, its click without expectations, no click, the
row's text read and discarded in ui/Panel.lua, and the list never handed on in ui/Theme.lua.
RenderedOutputRegressionTests run the unchanged checkout three times (the boot with the Auto
command given twice, the Options click, and every page of the Settings window for the rows the
short Options menu left out) and four in-memory mutants of the first two, on which the same
check fails.
No file of the checkout is written. Synthetic offline evidence only.
"""
import importlib.util, pathlib, sys, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


def _load(name, path):
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location(name, path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


W = _load('l10n_consumer_witness_under_test', ROOT / 'tools' / 'l10n_consumer_witness.py')

HOST = 'ui/LoadingStatus.lua'
# The real consumer the two real-bytes mutants edit, with its exact English.
REAL_KEY, REAL_ENGLISH = 'loading.button.wishlists', 'Wishlists'
REAL_CALL = b'f.localButton:SetText(T("loading.button.wishlists"))'

# Declared keys no product code asks for during a plain boot (checked by the baseline run), each
# used by exactly one control. TWIN_A and TWIN_B share their English; so does SOLO with keys that
# are never asked for, and INJECTED is only ever named inside another key's bytes. Every other key
# has English no other key has. FRENCH_QUOTED is a key whose real frFR entry holds a quotation in
# guillemets.
CONTROL = {
    'VISIBLE': 'support.button.copy_summary',
    'SHOWN_LATER': 'support.button.prepare_report_file',
    'NEVER_VISIBLE': 'log.tab.advanced_peer',
    'DISCARDED': 'support.button.inspect_prepared',
    'OVERWRITTEN': 'log.tab.dps',
    'HIDDEN_AGAIN': 'support.status.storage_not_loaded',
    'REPLACED_AT_ONCE': 'support.status.storage_not_ready',
    'CHAT': 'support.reason.component_not_loaded',
    'PRINT': 'log.button.select_page',
    'TOOLTIP': 'support.reason.component_no_answer',
    'TOOLTIP_AGAIN': 'log.tab.roll_trace',
    'TOOLTIP_NOT_SHOWN': 'support.reason.component_refused',
    'TOOLTIP_HIDDEN_OWNER': 'support.reason.component_not_installed',
    'TOOLTIP_AFTER_HIDE': 'support.status.no_prepared_report',
    'TOOLTIP_REPLACED': 'log.status.diagnostic_history_cleared',
    'TOOLTIP_OTHER_SET': 'log.tab.locked_echoes',
    'TOOLTIP_HIDDEN_AT_ONCE': 'log.tab.manual_overrides',
    'TOOLTIP_TEST_SHOWS': 'log.body.preparing_report_steps',
    'TWIN_A': 'command.chat.sync_unavailable',
    'TWIN_B': 'leaderboard.chat.sync_unavailable',
    'SOLO': 'main.value.quality_epic',
    'CUT': 'support.label.advanced_private',
    'TEMPLATE': 'command.chat.dps_current_key',
    'MENU_TEXT': 'log.tab.errors',
    'MENU_TITLE': 'log.button.prepare_full_report',
    'MENU_HOVER': 'support.reason.cannot_load_on_demand',
    'MENU_BUTTON': 'log.label.peer_event_filter',
    'POPUP_TEXT': 'log.body.large_report_cancel',
    'POPUP_BUTTON': 'log.button.clear_log',
    'NESTED_OUTER': 'command.chat.dps_selected_key',
    'NESTED_INNER': 'support.status.builder_unavailable',
    'BLOCK_LINE': 'help.body.rolling_experimental_strategy_1',
    'TEST_ASKS_TEST_SHOWS': 'log.button.clear_failed',
    'TEST_ASKS_PRODUCT_SHOWS': 'log.button.cleared',
    'PRODUCT_ASKS_TEST_SHOWS': 'log.button.next_page',
    'SHOWN_BEFORE_ASKED': 'log.button.previous_page',
    'DRIVER_FED': 'log.button.refresh',
    'TEST_CHATS': 'log.status.building_full_log',
    'TEST_PRINTS': 'log.status.clear_failed',
    'TEST_MENU': 'log.status.copy_pages_in_order',
    'TEST_MENU_BUTTON': 'support.status.storage_ready_none',
    'TEST_POPUP': 'log.status.error_history_cleared',
    'TEST_TOOLTIP': 'support.body.copy_or_prepare',
    'TEST_LINE_PRODUCT_SHOWS': 'log.tab.recent_choices',
    'TEXT_CHANGED_UNSEEN': 'log.status.export_failed',
    'ENGLISH_ONLY': 'log.status.preparing_export',
    'INJECTED': 'support.button.close',
    'LATE_SEAM': 'log.tab.performance',
    'FRENCH_QUOTED': 'journal.provider.design_hint',
    'TAIL_HIDE': 'log.tab.slot_actions',
    'TAIL_TOOLTIP_HIDE': 'log.title.data_log',
    'COROUTINE_LOOK': 'log.tooltip.clear_history_title',
    'SAME_TICK': 'log.error.export_builder_unavailable',
    'TOOLTIP_MOVED': 'log.tooltip.prepare_report_pages',
    'TOOLTIP_HOOKED': 'support.reason.report_not_completed',
    'OTHER_SPELLING': 'log.tooltip.prepare_report_title',
    'CALLBACK_TOOLTIP': 'support.reason.step_budget',
    'POPUP_PERCENT': 'automation.popup.tome_progress',
}
DISCARDED_ENGLISH = 'Inspect prepared report'
UNKNOWN_KEY = 'witness.control.no_such_key'

# Appended to the real bytes of HOST: every call below is made by a product chunk.
CONTROL_MODULE = r'''
do
 local function Ask(key) return (Nexus.Localization.Text(key)) end
 local C = {}
 Nexus.WitnessControl = C
 function C.Ask(key) return Ask(key) end
 function C.AskEnglish(key) return (Nexus.Localization.Text(key, {})) end
 function C.Show(text)
  local frame = CreateFrame("Frame", nil, UIParent)
  frame:CreateFontString():SetText(text)
 end
 function C.Hidden(key)
  local frame = CreateFrame("Frame", nil, UIParent); frame:Hide()
  local label = frame:CreateFontString(); label:SetText(Ask(key))
  return frame, label
 end
 function C.Tip(owner, key) GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:Show() end
 function C.TipNotShown(owner, key) GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)) end
 function C.TipWithoutOwner(key) GameTooltip:AddLine(Ask(key)); GameTooltip:Show() end
 function C.TipReplaced(owner, key)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:SetText("plain"); GameTooltip:Show()
 end
 function C.TipOtherSet(owner, key)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:SetHyperlink("item:1"); GameTooltip:Show()
 end
 function C.TipHiddenAtOnce(owner, key)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:Show(); GameTooltip:Hide()
 end
 function C.TipHide() GameTooltip:Hide() end
 function C.TipShow() GameTooltip:Show() end
 -- The tooltip is placed again after Show, as product code does: its lines stay.
 function C.TipMoved(owner, key)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:Show()
  GameTooltip:ClearAllPoints(); GameTooltip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, 0)
 end
 -- A product hook around a tooltip method calls that method again from inside.
 function C.TipHooked(owner, key)
  if not C.hooked then C.hooked = true; hooksecurefunc(GameTooltip, "SetText", function() end) end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:SetText(Ask(key)); GameTooltip:Show()
 end
 -- The last call of each of these is a tail call: no frame of this file is left on the stack
 -- while the text is hidden again.
 function C.TailHide(key)
  local frame = CreateFrame("Frame", nil, UIParent)
  frame:CreateFontString():SetText(Ask(key))
  return frame:Hide()
 end
 function C.TailTipHide(owner, key)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT"); GameTooltip:AddLine(Ask(key)); GameTooltip:Show()
  return GameTooltip:Hide()
 end
 -- A callback run between showing and hiding: in its own coroutine, or directly.
 function C.WithCallback(key, callback, direct)
  local frame = CreateFrame("Frame", nil, UIParent)
  frame:CreateFontString():SetText(Ask(key))
  if direct then callback() else coroutine.wrap(callback)() end
  frame:Hide()
 end
 -- Two update handlers of one clock value: the first shows the text, the second hides it.
 function C.SameTick(key)
  local first = CreateFrame("Frame", nil, UIParent)
  local label = first:CreateFontString()
  local second = CreateFrame("Frame", nil, UIParent)
  local text = Ask(key)
  first:SetScript("OnUpdate", function(self) self:SetScript("OnUpdate", nil); label:SetText(text) end)
  second:SetScript("OnUpdate", function(self) self:SetScript("OnUpdate", nil); first:Hide() end)
 end
 function C.Run(K)
  local shown = CreateFrame("Frame", nil, UIParent)
  shown:CreateFontString():SetText(Ask(K.VISIBLE))
  local later = CreateFrame("Frame", nil, UIParent); later:Hide()
  later:CreateFontString():SetText(Ask(K.SHOWN_LATER)); later:Show()
  local never = CreateFrame("Frame", nil, UIParent); never:Hide()
  never:CreateFontString():SetText(Ask(K.NEVER_VISIBLE))
  local discarded = Ask(K.DISCARDED)
  shown:CreateFontString():SetText(K.DISCARDED_ENGLISH)
  local replaced = CreateFrame("Frame", nil, UIParent); replaced:Hide()
  local label = replaced:CreateFontString()
  label:SetText(Ask(K.OVERWRITTEN)); label:SetText("other"); replaced:Show()
  -- Shown and then hidden, or replaced, before this call returns: never on screen.
  local brief = CreateFrame("Frame", nil, UIParent)
  brief:CreateFontString():SetText(Ask(K.HIDDEN_AGAIN)); brief:Hide()
  local flicker = shown:CreateFontString()
  flicker:SetText(Ask(K.REPLACED_AT_ONCE)); flicker:SetText("other")
  DEFAULT_CHAT_FRAME:AddMessage(Ask(K.CHAT))
  print(Ask(K.PRINT))
  local twinA, twinB = Ask(K.TWIN_A), Ask(K.TWIN_B)
  shown:CreateFontString():SetText(twinA)
  shown:CreateFontString():SetText(Ask(K.SOLO))
  local whole = Ask(K.CUT)
  shown:CreateFontString():SetText(whole:sub(1, #whole - 2) .. "...")
  shown:CreateFontString():SetText((Nexus.Localization.Format(K.TEMPLATE, {key = "K-17"})))
  EasyMenu({{text = Ask(K.MENU_TEXT), tooltipTitle = Ask(K.MENU_TITLE), tooltipText = Ask(K.MENU_HOVER)}}, shown, "cursor")
  UIDropDownMenu_AddButton({text = Ask(K.MENU_BUTTON)}, 1)
  StaticPopupDialogs.NEXUS_WITNESS_CONTROL = {text = Ask(K.POPUP_TEXT), button1 = Ask(K.POPUP_BUTTON)}
  StaticPopup_Show("NEXUS_WITNESS_CONTROL")
  -- A dialog text holding a percent sign is written doubled for the client's format call.
  local count = function(n) return Nexus.Localization.Count(n) end
  local percent = Nexus.Localization.Format(K.POPUP_PERCENT, {done = count(1), total = count(4), percent = count(25)})
  StaticPopupDialogs.NEXUS_WITNESS_PERCENT = {text = (percent:gsub("%%", "%%%%"))}
  StaticPopup_Show("NEXUS_WITNESS_PERCENT")
  -- A formatted answer holding another key's answer, and one line of a block shown alone.
  shown:CreateFontString():SetText((Nexus.Localization.Format(K.NESTED_OUTER, {key = Ask(K.NESTED_INNER)})))
  local block = Ask(K.BLOCK_LINE)
  shown:CreateFontString():SetText(block:match("([^\n]+)$"))
  local unknown = Ask(K.UNKNOWN)
  return shown, never
 end
end
'''

DRIVER_HEAD = r'''
local S = dofile('tests/prototype/l10n_pseudo_support.lua')
S.InstallBootHook()
local H = dofile('tests/prototype/harness.lua'); H.Boot()
assert(Nexus.Localization.ActiveLanguage() == 'frFR', 'pseudo session')
'''
DRIVER_CONTROLS = r'''
local K = %s
EasyMenu = function() end
UIDropDownMenu_AddButton = function() end
local C = assert(Nexus.WitnessControl, 'the control module is loaded')
-- Control back in this file, seen by the probe: a checkpoint.
local function look() return UIParent:IsShown() end
local shown, never = C.Run(K)
look()
C.Tip(shown, K.TOOLTIP); look(); C.TipHide()
-- Hide ended the ownership: a line and a Show without a new SetOwner show nothing.
C.TipWithoutOwner(K.TOOLTIP_AFTER_HIDE); look(); C.TipHide()
C.TipNotShown(shown, K.TOOLTIP_NOT_SHOWN); look(); C.TipHide()
C.Tip(never, K.TOOLTIP_HIDDEN_OWNER); look(); C.TipHide()
-- A second tooltip on the visible owner counts like the first. It stays up, so the tooltip is
-- still shown when product code then adds a line without showing it and this file calls Show.
C.Tip(shown, K.TOOLTIP_AGAIN); look()
C.TipNotShown(shown, K.TOOLTIP_TEST_SHOWS); GameTooltip:Show(); look(); C.TipHide()
C.TipReplaced(shown, K.TOOLTIP_REPLACED); look(); C.TipHide()
C.TipOtherSet(shown, K.TOOLTIP_OTHER_SET); look(); C.TipHide()
C.TipHiddenAtOnce(shown, K.TOOLTIP_HIDDEN_AT_ONCE); look()
C.TailTipHide(shown, K.TAIL_TOOLTIP_HIDE); look()
C.TipMoved(shown, K.TOOLTIP_MOVED); look(); C.TipHide()
C.TipHooked(shown, K.TOOLTIP_HOOKED); look(); C.TipHide()
C.TailHide(K.TAIL_HIDE); look()
C.WithCallback(K.COROUTINE_LOOK, function() return UIParent:IsShown() end); look()
C.WithCallback(K.CALLBACK_TOOLTIP, function() GameTooltip:AddLine('plain') end, true); look()
C.SameTick(K.SAME_TICK); H.Advance(.05, .05); look()
local L = Nexus.Localization
-- A test file asks and a test file shows.
local mine = CreateFrame('Frame', nil, UIParent)
mine:CreateFontString():SetText((L.Text(K.TEST_ASKS_TEST_SHOWS)))
-- A test file asks; product code only shows what it is handed.
C.Show((L.Text(K.TEST_ASKS_PRODUCT_SHOWS)))
-- Product code asks; a test file shows the answer, on each kind of output.
mine:CreateFontString():SetText(C.Ask(K.PRODUCT_ASKS_TEST_SHOWS))
DEFAULT_CHAT_FRAME:AddMessage(C.Ask(K.TEST_CHATS))
print(C.Ask(K.TEST_PRINTS))
EasyMenu({{text = C.Ask(K.TEST_MENU)}}, mine, 'cursor')
UIDropDownMenu_AddButton({text = C.Ask(K.TEST_MENU_BUTTON)}, 1)
StaticPopupDialogs.NEXUS_WITNESS_TEST = {text = C.Ask(K.TEST_POPUP)}
StaticPopup_Show('NEXUS_WITNESS_TEST')
GameTooltip:SetOwner(mine, 'ANCHOR_RIGHT'); GameTooltip:AddLine(C.Ask(K.TEST_TOOLTIP)); GameTooltip:Show(); look(); GameTooltip:Hide()
-- This file adds the line; product code only shows the tooltip.
GameTooltip:SetOwner(mine, 'ANCHOR_RIGHT'); GameTooltip:AddLine(C.Ask(K.TEST_LINE_PRODUCT_SHOWS)); C.TipShow(); look(); C.TipHide()
-- A hidden label loses its text outside the widget methods before its frame is shown.
local frame, label = C.Hidden(K.TEXT_CHANGED_UNSEEN); label.text = 'other'; frame:Show()
-- Product code is only ever answered the English of this key (an explicit empty pack); the
-- marked answer on the product output comes from this driver's own request.
C.AskEnglish(K.ENGLISH_ONLY); C.Show((L.Text(K.ENGLISH_ONLY)))
-- Shown (from a test request) before product code ever asks.
C.Show((L.Text(K.SHOWN_BEFORE_ASKED))); C.Ask(K.SHOWN_BEFORE_ASKED)
-- The stated trusted-driver limit: product code asks and discards, then this driver feeds its
-- own answer for the same key into a product output.
C.Ask(K.DRIVER_FED); C.Show((L.Text(K.DRIVER_FED)))
-- A key holding the bytes of record rows: nothing it names may appear as a row.
C.Ask('x\tunknown_key\tui/Panel.lua:1\nR\t' .. K.INJECTED .. '\t1\t1\t\tui/Panel.lua:1\nS\t' .. K.INJECTED .. '\twidget\nU\ty')
-- A seam chunk that is loaded, then run only after another load: its instance is instrumented
-- when it runs, so the product request it answers is seen.
local late = assert(loadfile('core/Localization.lua'))
assert(loadfile('data/Release.lua'))
late('Nexus', {})
C.Ask(K.LATE_SEAM)
-- The same file under another spelling of its path is the seam too.
assert(loadfile('./core/Localization.lua'))('Nexus', {})
C.Ask(K.OTHER_SPELLING)
-- A real French session on a fresh instance: its guillemets are quotation marks, not the marks
-- of a pseudo entry, so the answer is not MARKED and nothing it shows counts.
dofile('core/Localization.lua')
assert(Nexus.Localization.InitializeActiveLanguage('frFR') == 'frFR', 'real French session')
local french = C.Ask(K.FRENCH_QUOTED)
assert(french:find('\194\171', 1, true) and french:sub(1, 2) ~= '\194\171', 'SETUP a quotation inside the French entry')
C.Show(french)
C.Show(french:match('\194\171.-\194\187'))
'''


# The cross-file menu flow (CrossFileMenuFlowTests): the listed fixture, the files of the flow, one
# real row of ui/Panel.lua with its exact English and its hover title, and the one line of
# ui/Theme.lua that gives the list to the client.
MENU_FIXTURE = 'l10n_menu_reach'
MENU_PANEL, MENU_THEME = 'ui/Panel.lua', 'ui/Theme.lua'
MENU_KEY, MENU_ENGLISH = 'panel.menu.auto_explained', 'Auto explained (full details)'
MENU_HOVER_KEY = 'panel.tooltip.auto_explained_title'
MENU_ITEM = b'Add({ text = LT("panel.menu.auto_explained"), notCheckable = true,'
MENU_ITEM_DISCARDED = (b'local unused = LT("panel.menu.auto_explained"); Add({ text = "%s", notCheckable = true,'
                       % MENU_ENGLISH.encode('ascii'))
MENU_HANDOVER = b'EasyMenu(items, frame, anchor, x or 0, y or 0, "MENU")'
# The fixture's trigger without its expectations: boot, show the panel, click Options (or not).
MENU_DRIVER = r'''
local S = dofile('tests/prototype/l10n_pseudo_support.lua')
local F = dofile('tests/prototype/format5_support.lua')
EasyMenu = function() end
S.InstallBootHook()
local H = F.Boot(F.Database(), function(h) F.OrbService(h) end)
assert(Nexus.Localization.ActiveLanguage() == 'frFR', 'pseudo session')
Nexus.Panel.Show(); H.Advance(1, .1)
local button = assert(NexusPanel and NexusPanel._menuBtn, 'the Options button')
assert(button:IsVisible(), 'the Options button is visible')
if %s then button:GetScript('OnClick')(button) end
'''


# The rendered-output regressions (RenderedOutputRegressionTests). Three real paths, each with the
# keys a run of the unchanged checkout shows on it (the same set in every one of six runs in a
# row when this list was made, Dec 2026). The list says what is covered; it is not the catalog,
# and a key that is not in it is not checked here.
#   widget  labels of the first boot (loading window, consent, welcome, main panel), each set on
#           a widget by its own consumer. The loading window's status and title lines, which
#           follow the progress of the load, are left out. Four labels the first boot showed
#           until the first-player reading cuts are not listed: the login warning's level 80
#           paragraph (read where Auto is turned on), Welcome's step position (shown once a
#           route is picked) and its WHAT YOU WILL SEE label and line. The guide's own
#           fixtures check that these are not shown there.
#   chat    the boot's loaded line (core/MainLifecycle.lua) and the two answers of the Auto
#           command, which core/Main.lua prints through its shared Say helper.
#   menu    the rows of the Options menu after a real click: built in ui/Panel.lua, worded there
#           and in ui/Readout.lua, handed to the client's EasyMenu in ui/Theme.lua. Rows whose
#           English another key also has are left out (the witness never tells twins apart),
#           and so are the hover fields of a row.
# The A + B prototype made that menu short. SETTINGS_ROWS are the keys of the rows it no longer
# has that the Settings window shows as widget text instead (SETTINGS_DRIVER opens every page).
# Nine keys the click used to show are on neither output and are no longer covered here: the
# Appearance row (the window has a page for it, under its own key), the
# three long random-roll lines and the save-this-run line (the window shows them only on hover),
# the unset value word, the two Appearance titles and the Appearance summary.
COVERED = {
    'widget': (
        'consent.body.onboarding_choices', 'consent.body.overwrite_risk',
        'consent.button.onboarding_close',
        'consent.button.onboarding_continue', 'consent.label.dont_warn_again',
        'consent.status.read_countdown', 'consent.status.understand', 'consent.title.overwrite_warning',
        'guide.body.welcome_body',
        'guide.body.welcome_paths_explore_desc', 'guide.body.welcome_paths_new_desc',
        'guide.body.why_welcome', 'guide.button.checklist_show', 'guide.button.later', 'guide.button.next',
        'guide.heading.do_label', 'guide.heading.why_label', 'guide.label.char_line',
        'guide.label.character_level', 'guide.label.step_welcome',
        'guide.status.gate_welcome', 'guide.title.welcome_paths_explore_title',
        'guide.title.welcome_paths_new_title', 'guide.title.welcome_title', 'guide.title.window',
        'loading.button.wishlists', 'panel.body.setup_assign_or_create', 'panel.button.assign_wishlist',
        'panel.button.change_wishlist', 'panel.button.create_wishlist', 'panel.button.hub_builds',
        'panel.button.hub_wishlist', 'panel.button.my_builds', 'panel.button.options', 'panel.button.orbs',
        'panel.status.setup_assign', 'usertext.value.wishlist_none_assigned_cell',
    ),
    'chat': ('command.chat.automation_off', 'command.chat.automation_on', 'main.chat.loaded'),
    'menu': (
        'editor.menu.rarity_mode', 'panel.label.auto_state_off', 'panel.menu.auto_explained',
        'panel.menu.language_active', 'panel.menu.language_automatic', 'panel.menu.language_in_use',
        'panel.menu.language_row_pending', 'panel.menu.language_saved_after_reload',
        'panel.menu.language_title', 'panel.menu.log_viewer', 'panel.menu.open_settings',
        'panel.menu.reference', 'panel.menu.reset_position', 'panel.menu.section_help',
        'panel.menu.section_notices', 'panel.menu.section_panel', 'panel.menu.section_session', 'panel.menu.setup_checklist',
        'panel.menu.setup_information', 'panel.menu.size_larger', 'panel.menu.size_reset',
        'panel.menu.size_row', 'panel.menu.size_smaller', 'panel.menu.support_report',
        'panel.note.language_automatic', 'panel.note.language_reload', 'panel.note.language_scope',
        'panel.note.pause_scope', 'panel.note.pause_sent_may_finish', 'readout.menu.allow_freeze',
        'readout.menu.allow_reroll', 'readout.menu.auto_manage_tomes', 'readout.value.setting_on',
        'update.menu.no_verified_info', 'workspace.tab.records',
    ),
}
SETTINGS_ROWS = (
    'panel.menu.dps_records_show', 'panel.menu.hud_use_server_undetected', 'panel.menu.notices_announce',
    'panel.menu.notices_off', 'panel.menu.notices_on', 'panel.menu.notices_row_on_test',
    'panel.menu.notices_stable_and_test', 'panel.menu.notices_stable_only', 'readout.menu.activate_never',
    'readout.menu.auto_reference', 'readout.menu.auto_selected_off', 'readout.menu.banish',
    'readout.menu.lock_echoes', 'readout.menu.orb_never', 'readout.menu.take_needed',
    'readout.value.setting_off', 'theme.label.palette_amethyst', 'theme.label.palette_auric',
    'theme.label.palette_ember', 'theme.label.palette_emerald', 'theme.label.palette_graphite',
    'theme.label.palette_sapphire', 'theme.label.style_slate', 'theme.label.style_vista',
    'theme.menu.colour_choice', 'theme.menu.colour_default', 'theme.menu.opacity_choice',
    'theme.menu.opacity_default', 'theme.menu.style_default', 'theme.value.hue_blue',
    'theme.value.hue_gold', 'theme.value.hue_gray', 'theme.value.hue_green', 'theme.value.hue_orange',
    'theme.value.hue_purple',
)
# The same boot without the Options click, then the page of every section of the Settings window
# (a page shows every row of its categories at once).
SETTINGS_DRIVER = MENU_DRIVER % 'false' + r'''
local W = assert(Nexus.SettingsWindow, 'the Settings window')
for _, id in ipairs(W.Sections()) do
    W.Show(id); H.Advance(.2, .1)
end
'''
# The driver of the widget and chat paths: the boot, then the Auto command twice (on, then off).
BOOT_DRIVER = DRIVER_HEAD + r'''
SlashCmdList.NEXUS('auto'); H.Advance(.2, .1)
SlashCmdList.NEXUS('auto'); H.Advance(.2, .1)
'''
# The shared chat helper of core/Main.lua, and the same helper reading the text and printing the
# key's name instead.
CHAT_HOST = 'core/Main.lua'
CHAT_SAY = b'local function Say(key) PrintText(UiText(key)) end'
CHAT_SAY_DISCARDED = b'local function Say(key) local unused = UiText(key); Print(key) end'


def not_shown(record, output, keys):
    """The keys among `keys` that a driver's record does not show on `output`. A key is shown
    there when product code asked the seam for it in the pseudo session, the answer's own marked
    bytes then stood on that output (the probe's rule), and for the sampled calls every optional
    pack returned its own entry."""
    missing = []
    for key in keys:
        request = record['requests'].get(key)
        if not (request and request['marked'] and request['languages'] == record['packs']
                and len(record['packs']) > 1 and output in record['rendered'].get(key, ())):
            missing.append(key)
    return missing


def lua_table(mapping):
    def quote(value):
        assert '"' not in value and '\\' not in value and '\n' not in value
        return '"' + value + '"'
    return '{' + ', '.join('%s = %s' % (name, quote(value)) for name, value in sorted(mapping.items())) + '}'


def record(*rows, status='ok', packs='deDE,frFR', session=('0', '0', '0', '0')):
    lines = ['WITNESS\t2', 'DRIVER\ttests/prototype/x.lua', 'STATUS\t%s\t' % status,
             'SESSION\t' + '\t'.join(session), 'PACKS\t' + packs]
    return '\n'.join(lines + ['\t'.join(row) for row in rows] + ['END']) + '\n'


def passed(name, text):
    return {'name': name, 'status': 'PASS', 'seconds': 0.0, 'record': W.parse_record(text), 'detail': ''}


class RecordAndReportTests(unittest.TestCase):
    """No runtime: the record contract, the merge and the classes."""

    def test_a_complete_record_is_read_whole(self):
        parsed = W.parse_record(record(
            ('R', 'a.one', '3', '1', 'deDE,frFR', 'ui/Panel.lua:10,ui/Panel.lua:20'),
            ('S', 'a.one', 'chat,widget'),
            ('R', 'a.two', '1', '0', 'deDE', 'core/Main.lua:5'),
            ('U', 'a.gone', 'unknown_key', 'ui/Panel.lua:30')))
        self.assertEqual(parsed['requests']['a.one'], {
            'count': 3, 'marked': True, 'languages': ['deDE', 'frFR'],
            'sites': ['ui/Panel.lua:10', 'ui/Panel.lua:20']})
        self.assertEqual(parsed['rendered'], {'a.one': ['chat', 'widget']})
        self.assertEqual(parsed['refused'], [{'key': 'a.gone', 'reason': 'unknown_key', 'site': 'ui/Panel.lua:30'}])
        self.assertEqual((parsed['status'], parsed['packs']), ('ok', ['deDE', 'frFR']))

    def test_a_malformed_or_partial_record_is_refused_whole(self):
        good = record(('R', 'a.one', '1', '1', 'deDE', 'ui/Panel.lua:10'), ('S', 'a.one', 'widget'))
        cases = {
            'record-incomplete': good.replace('END\n', ''),
            'record-incomplete/header-only': 'WITNESS\t2\nDRIVER\tx\n',
            'record-version': good.replace('WITNESS\t2', 'WITNESS\t1'),
            'record-structure': good.replace('STATUS\tok\t', 'STATUS\tmaybe\t'),
            'record-row': good.replace('S\ta.one\twidget', 'S\ta.one\tscreen'),
        }
        # An output row needs a marked product request of the same key before it.
        cases['record-row/unrequested'] = record(('S', 'a.one', 'widget'))
        cases['record-row/unmarked'] = record(('R', 'a.one', '1', '0', '', 'ui/Panel.lua:1'), ('S', 'a.one', 'widget'))
        cases['record-row/duplicate'] = record(('R', 'a.one', '1', '1', '', 'x:1'), ('R', 'a.one', '1', '1', '', 'x:1'))
        cases['record-row/twice-shown'] = record(('R', 'a.one', '1', '1', '', 'x:1'), ('S', 'a.one', 'widget'),
                                                 ('S', 'a.one', 'chat'))
        cases['record-row/repeated-output'] = record(('R', 'a.one', '1', '1', '', 'x:1'), ('S', 'a.one', 'chat,chat'))
        cases['record-row/no-call'] = record(('R', 'a.one', '0', '1', '', 'x:1'))
        cases['record-row/other-digit'] = record(('R', 'a.one', '\u00b2', '1', '', 'x:1'))
        cases['record-row/language'] = record(('R', 'a.one', '1', '1', 'ruRU', 'x:1'))
        cases['record-row/unknown'] = record(('Z', 'a.one'))
        cases['record-incomplete/after-end'] = good + 'S\ta.one\tchat\n'
        for code, text in cases.items():
            with self.subTest(code=code):
                with self.assertRaises(W.WitnessError) as raised:
                    W.parse_record(text)
                self.assertEqual(raised.exception.code, code.split('/')[0])

    def test_only_a_clean_exit_with_an_ok_record_and_loaded_packs_passes(self):
        good = W.parse_record(record(('R', 'a.one', '1', '1', 'deDE', 'ui/Panel.lua:10')))
        self.assertEqual(W.judge(0, good), ('PASS', ''))
        self.assertEqual(W.judge(1, good)[0], 'FAIL')
        self.assertEqual(W.judge(0, W.parse_record(record(status='error')))[0], 'FAIL')
        self.assertEqual(W.judge(0, W.parse_record(record(session=('9', '1', '0', '0'))))[0], 'FAIL')
        # Without a loaded pack the language clause would be vacuously true.
        self.assertEqual(W.judge(0, W.parse_record(record(packs='')))[0], 'FAIL')

    def test_classes_follow_the_rule_and_a_failed_driver_gives_nothing(self):
        first = passed('one', record(
            ('R', 'k.rendered', '2', '1', 'deDE,frFR', 'ui/A.lua:1'), ('S', 'k.rendered', 'widget'),
            ('R', 'k.static', '1', '1', 'deDE,frFR', 'ui/A.lua:2'), ('S', 'k.static', 'chat'),
            ('R', 'k.requested', '1', '0', 'deDE,frFR', 'ui/A.lua:3'),
            ('R', 'k.fallback', '1', '1', 'deDE', 'ui/A.lua:4'), ('S', 'k.fallback', 'widget'),
            ('R', 'k.undeclared', '1', '0', 'deDE,frFR', 'ui/A.lua:5'),
            ('U', 'k.typo', 'unknown_key', 'ui/A.lua:6'),
            ('U', 'k.rendered', 'invalid_arguments', 'ui/A.lua:7'),
            ('U', 'k.none', 'unknown_key', 'ui/A.lua:8'),
            ('U', 'k.requested', 'wrong_key_kind', 'ui/A.lua:9')))
        failed = {'name': 'two', 'status': 'FAIL', 'seconds': 0.0, 'detail': 'exit 1', 'record': None}
        results = [first, failed]
        declared = ['k.rendered', 'k.static', 'k.requested', 'k.fallback', 'k.none']
        report = W.evidence_report(declared, {'k.static': 'DIRECT_LITERAL_CONSUMER'}, W.merge(results), results)
        self.assertEqual({row['key']: row['class'] for row in report['keys']}, {
            'k.rendered': 'RENDERED', 'k.static': 'STATIC', 'k.requested': 'REQUESTED',
            'k.fallback': 'REQUESTED', 'k.none': 'NONE'})
        self.assertEqual(report['counts'], {'STATIC': 1, 'RENDERED': 1, 'REQUESTED': 2, 'NONE': 1,
                                            'keys': 5, 'problems': 5})
        # An undeclared key and a key asked for as the other kind are broken references.
        self.assertEqual(sorted((problem['code'], problem.get('key') or problem.get('driver'))
                                for problem in report['problems']),
                         [('witness-broken-reference', 'k.requested'), ('witness-broken-reference', 'k.typo'),
                          ('witness-driver-failed', 'two'), ('witness-language-fallback', 'k.fallback'),
                          ('witness-undeclared-key', 'k.undeclared')])
        # A refused argument set is the seam's documented fallback path, and a declared key is
        # unknown only to an instance a fixture loaded with a reduced catalog: neither is a problem.
        self.assertEqual([(row['key'], row['reason']) for row in report['refusedRequests']],
                         [('k.rendered', 'invalid_arguments'), ('k.none', 'unknown_key')])
        self.assertIs(report['complete'], False)
        self.assertEqual(report['status'], 'EVIDENCE_REPORT_NOT_A_GATE')

    def test_complete_needs_every_key_static_or_rendered_and_no_problem(self):
        one = passed('one', record(('R', 'k.a', '1', '1', 'deDE,frFR', 'ui/A.lua:1'), ('S', 'k.a', 'widget')))
        report = W.evidence_report(['k.a', 'k.b'], {'k.b': 'MAPPED_TO_CONSUMER'}, W.merge([one]), [one])
        self.assertIs(report['complete'], True)
        # Without the static receipt nothing is STATIC, so the same witness is not complete.
        report = W.evidence_report(['k.a', 'k.b'], None, W.merge([one]), [one])
        self.assertEqual((report['complete'], report['staticReceipt']), (False, 'not_read'))
        self.assertEqual({row['key']: row['class'] for row in report['keys']}, {'k.a': 'RENDERED', 'k.b': 'NONE'})
        failed = {'name': 'two', 'status': 'TIMEOUT', 'seconds': 0.0, 'detail': '', 'record': None}
        report = W.evidence_report(['k.a'], None, W.merge([one, failed]), [one, failed])
        self.assertIs(report['complete'], False)

    def test_rendering_in_one_driver_does_not_hide_a_fallback_seen_in_another(self):
        one = passed('one', record(('R', 'k.a', '1', '1', 'deDE,frFR', 'ui/A.lua:1'), ('S', 'k.a', 'widget')))
        two = passed('two', record(('R', 'k.a', '1', '0', 'frFR', 'ui/B.lua:9')))
        report = W.evidence_report(['k.a'], None, W.merge([one, two]), [one, two])
        row = report['keys'][0]
        self.assertEqual((row['class'], row['languageFallback'], row['requestedBy']), ('REQUESTED', ['deDE'], 2))
        self.assertEqual(row['sites'], ['ui/A.lua:1', 'ui/B.lua:9'])

    def test_outputs_count_only_from_the_drivers_named_as_rendering(self):
        one = passed('one', record(('R', 'k.a', '1', '1', 'deDE,frFR', 'ui/A.lua:1'), ('S', 'k.a', 'widget')))
        for rendering, expected in ((None, 'RENDERED'), ({'one'}, 'RENDERED'), ({'other'}, 'REQUESTED'), (set(), 'REQUESTED')):
            with self.subTest(rendering=rendering):
                report = W.evidence_report(['k.a'], None, W.merge([one], rendering), [one])
                self.assertEqual(report['keys'][0]['class'], expected)

    def test_the_marked_drivers_are_derived_from_the_listed_fixtures(self):
        listed = W.listed_fixtures(ROOT)
        marked = W.marked_drivers(ROOT)
        self.assertTrue(marked and set(marked) <= set(listed))
        fixtures = ROOT / 'tests' / 'prototype'
        direct = [name for name in listed if b'l10n_pseudo_support.lua' in (fixtures / (name + '.lua')).read_bytes()]
        self.assertTrue(set(direct) <= set(marked))
        self.assertIn('l10n_ui_panel', direct)
        # A fixture that reaches the pseudo session through its own support file is followed.
        through = sorted(set(marked) - set(direct))
        self.assertIn('l10n_orb_run_reasons', through)
        for name in through:
            self.assertIn(b'_support.lua', (fixtures / (name + '.lua')).read_bytes())
        self.assertNotIn('boot', marked)
        self.assertNotIn('orb_reason_languages', marked)


class RuntimeControlTests(unittest.TestCase):
    """The probe on the real TOC boot: what counts, and each thing that must not."""

    @classmethod
    def setUpClass(cls):
        cls.luajit = W.find_luajit()
        if not cls.luajit:
            raise AssertionError('no luajit on PATH: the runtime controls are NOT_RUN and fail')
        cls.scratch = tempfile.TemporaryDirectory(prefix='nexus-l10n-witness-controls-')
        scratch = pathlib.Path(cls.scratch.name)
        host = (ROOT / HOST).read_bytes()
        assert host.count(REAL_CALL) == 1, 'the real consumer line of ' + REAL_KEY
        keys = dict(CONTROL, DISCARDED_ENGLISH=DISCARDED_ENGLISH, UNKNOWN=UNKNOWN_KEY)

        def write(name, data):
            path = scratch / name
            path.write_bytes(data if isinstance(data, bytes) else data.encode('utf-8'))
            return path

        def overlay(name, data):
            replacement = write(name + '.host.lua', data)
            return write(name + '.overlay.lua', 'return {["%s"] = "%s"}\n' % (HOST, replacement.as_posix()))

        plain = write('plain.lua', DRIVER_HEAD)
        controls = write('controls.lua', DRIVER_HEAD + DRIVER_CONTROLS % lua_table(keys))
        literal = host.replace(REAL_CALL, b'f.localButton:SetText("%s")' % REAL_ENGLISH.encode('ascii'))
        discarded = host.replace(REAL_CALL, b'local unused=T("%s");f.localButton:SetText("%s")' % (
            REAL_KEY.encode('ascii'), REAL_ENGLISH.encode('ascii')))
        cls.runs = {
            'plain': W.run_driver(ROOT, 'plain', cls.luajit, driver_path=plain),
            'controls': W.run_driver(ROOT, 'controls', cls.luajit, driver_path=controls,
                                     overlay=overlay('controls', host + CONTROL_MODULE.encode('ascii'))),
            'literal': W.run_driver(ROOT, 'literal', cls.luajit, driver_path=plain, overlay=overlay('literal', literal)),
            'discarded': W.run_driver(ROOT, 'discarded', cls.luajit, driver_path=plain,
                                      overlay=overlay('discarded', discarded)),
        }

    @classmethod
    def tearDownClass(cls):
        cls.scratch.cleanup()

    def run_record(self, name):
        result = self.runs[name]
        self.assertEqual((result['status'], result['detail']), ('PASS', ''), name)
        return result['record']

    def asked_not_shown(self, names, marked=True):
        controls = self.run_record('controls')
        for name in names:
            with self.subTest(name=name):
                self.assertIs(controls['requests'][CONTROL[name]]['marked'], marked)
                self.assertNotIn(CONTROL[name], controls['rendered'])

    def test_the_plain_boot_is_the_baseline_of_every_control(self):
        plain = self.run_record('plain')
        # No control key is asked for by a plain boot, so each control below is caused by its own call.
        self.assertEqual(sorted(set(CONTROL.values()) & set(plain['requests'])), [])
        self.assertEqual(len(set(CONTROL.values())), len(CONTROL))
        # The boot runs in the pseudo session and shows real keys through their real consumers.
        self.assertEqual(plain['rendered'].get(REAL_KEY), ['widget'])
        self.assertTrue(plain['requests'][REAL_KEY]['marked'])
        self.assertIn('ui/LoadingStatus.lua:17', plain['requests'][REAL_KEY]['sites'])
        self.assertGreater(len(plain['rendered']), 20)
        # Every optional pack returns its own entry for the booted key.
        self.assertEqual(plain['requests'][REAL_KEY]['languages'], plain['packs'])
        self.assertGreater(len(plain['packs']), 1)

    def test_a_literal_in_place_of_the_real_consumer_is_not_witnessed(self):
        literal = self.run_record('literal')
        self.assertNotIn(REAL_KEY, literal['requests'])
        self.assertNotIn(REAL_KEY, literal['rendered'])
        self.assertGreater(len(literal['rendered']), 20)

    def test_a_real_consumer_whose_result_is_discarded_is_requested_but_not_rendered(self):
        discarded = self.run_record('discarded')
        self.assertTrue(discarded['requests'][REAL_KEY]['marked'])
        self.assertNotIn(REAL_KEY, discarded['rendered'])

    def test_each_observed_output_counts_for_a_product_request(self):
        controls = self.run_record('controls')
        expected = {'VISIBLE': ['widget'], 'SHOWN_LATER': ['widget'], 'CHAT': ['chat'], 'PRINT': ['chat'],
                    'TOOLTIP': ['tooltip'], 'TOOLTIP_AGAIN': ['tooltip'], 'TOOLTIP_MOVED': ['tooltip'],
                    'TOOLTIP_HOOKED': ['tooltip'], 'SOLO': ['widget'], 'TEMPLATE': ['widget'], 'MENU_TEXT': ['menu'],
                    'MENU_BUTTON': ['menu'], 'POPUP_TEXT': ['popup'], 'POPUP_BUTTON': ['popup'],
                    'POPUP_PERCENT': ['popup'],
                    'NESTED_OUTER': ['widget'], 'NESTED_INNER': ['widget'], 'BLOCK_LINE': ['widget']}
        self.assertEqual({name: controls['rendered'].get(CONTROL[name]) for name in expected}, expected)
        for name in expected:
            with self.subTest(name=name):
                request = controls['requests'][CONTROL[name]]
                self.assertTrue(request['marked'])
                self.assertEqual({site.rpartition(':')[0] for site in request['sites']}, {HOST})

    def test_what_is_asked_but_never_on_screen_is_not_rendered(self):
        self.asked_not_shown(('NEVER_VISIBLE', 'DISCARDED', 'OVERWRITTEN', 'CUT'))
        # Shown and hidden again, or replaced, inside the one product call: also when the hiding
        # call is a tail call, when a callback looks from its own coroutine or touches the tooltip
        # in between, and when two update handlers of one clock value show and hide it.
        self.asked_not_shown(('HIDDEN_AGAIN', 'REPLACED_AT_ONCE', 'TAIL_HIDE', 'COROUTINE_LOOK', 'CALLBACK_TOOLTIP',
                              'SAME_TICK'))
        # The stock dropdown's hover fields are not counted.
        self.asked_not_shown(('MENU_TITLE', 'MENU_HOVER'))

    def test_a_tooltip_line_counts_only_while_product_code_shows_it_on_a_visible_owner(self):
        self.asked_not_shown(('TOOLTIP_NOT_SHOWN', 'TOOLTIP_HIDDEN_OWNER', 'TOOLTIP_AFTER_HIDE', 'TOOLTIP_REPLACED',
                              'TOOLTIP_OTHER_SET', 'TOOLTIP_HIDDEN_AT_ONCE', 'TOOLTIP_TEST_SHOWS',
                              'TAIL_TOOLTIP_HIDE'))
        self.assertGreaterEqual(self.run_record('controls')['tooltipsNotShown'], 7)

    def test_two_keys_with_the_same_text_are_never_told_apart(self):
        self.asked_not_shown(('TWIN_A', 'TWIN_B'))

    def test_a_test_file_is_never_the_consumer_or_the_output(self):
        controls = self.run_record('controls')
        for name in ('TEST_ASKS_TEST_SHOWS', 'TEST_ASKS_PRODUCT_SHOWS'):
            with self.subTest(name=name):
                self.assertNotIn(CONTROL[name], controls['requests'])
                self.assertNotIn(CONTROL[name], controls['rendered'])
        self.asked_not_shown(('PRODUCT_ASKS_TEST_SHOWS', 'SHOWN_BEFORE_ASKED', 'TEST_CHATS', 'TEST_PRINTS', 'TEST_MENU',
                              'TEST_MENU_BUTTON', 'TEST_POPUP', 'TEST_TOOLTIP', 'TEST_LINE_PRODUCT_SHOWS'))

    def test_a_marked_text_counts_only_for_a_marked_product_answer_still_held(self):
        # Product code was answered only the English of this key: the marked bytes on its output
        # cannot be its own answer.
        self.asked_not_shown(('ENGLISH_ONLY',), marked=False)
        # The label no longer held the answer when its frame became visible.
        self.asked_not_shown(('TEXT_CHANGED_UNSEEN',))

    def test_guillemets_of_a_real_pack_are_not_the_marks_of_a_pseudo_entry(self):
        self.asked_not_shown(('FRENCH_QUOTED',), marked=False)
        self.assertIn('frFR', self.run_record('controls')['requests'][CONTROL['FRENCH_QUOTED']]['languages'])

    def test_a_seam_instance_run_after_a_later_load_is_still_instrumented(self):
        self.asked_not_shown(('LATE_SEAM', 'OTHER_SPELLING'), marked=False)

    def test_bytes_of_a_key_never_forge_a_row(self):
        controls = self.run_record('controls')
        self.assertNotIn(CONTROL['INJECTED'], controls['requests'])
        self.assertNotIn(CONTROL['INJECTED'], controls['rendered'])
        forged = [row for row in controls['refused'] if CONTROL['INJECTED'] in row['key']]
        self.assertEqual([(row['reason'], row['site'].rpartition(':')[0]) for row in forged], [('invalid_key', HOST)])

    def test_limit_a_driver_that_feeds_its_own_answer_into_product_code_is_trusted(self):
        # Stated limit, pinned so it is not mistaken for a guarantee: after a product request of a
        # key, the same marked bytes handed to a product output by the driver itself do count.
        self.assertEqual(self.run_record('controls')['rendered'].get(CONTROL['DRIVER_FED']), ['widget'])

    def test_a_request_for_an_unknown_key_is_a_broken_reference(self):
        controls = self.run_record('controls')
        refused = [row for row in controls['refused'] if row['key'] == UNKNOWN_KEY]
        self.assertEqual([(row['reason'], row['site'].rpartition(':')[0]) for row in refused], [('unknown_key', HOST)])
        self.assertNotIn(UNKNOWN_KEY, controls['requests'])
        result = self.runs['controls']
        declared = sorted(set(controls['requests']) | {'k.absent'})
        report = W.evidence_report(declared, None, W.merge([result]), [result])
        self.assertEqual(sorted((problem['code'], problem['reason']) for problem in report['problems']),
                         [('witness-broken-reference', 'invalid_key'), ('witness-broken-reference', 'unknown_key')])
        classes = {row['key']: row['class'] for row in report['keys']}
        self.assertEqual((classes[CONTROL['VISIBLE']], classes[CONTROL['DISCARDED']], classes['k.absent']),
                         ('RENDERED', 'REQUESTED', 'NONE'))

    def test_a_driver_that_fails_gives_no_evidence(self):
        scratch = pathlib.Path(self.scratch.name)
        failing = scratch / 'failing.lua'
        failing.write_text(DRIVER_HEAD + "error('a driver expectation failed')\n", encoding='utf-8')
        result = W.run_driver(ROOT, 'failing', self.luajit, driver_path=failing)
        self.assertEqual((result['status'], result['record']), ('FAIL', None))
        self.assertIn('a driver expectation failed', result['detail'])
        report = W.evidence_report([REAL_KEY], None, W.merge([result]), [result])
        self.assertEqual(report['keys'], [{'key': REAL_KEY, 'class': 'NONE', 'staticBinding': None}])
        self.assertEqual([problem['code'] for problem in report['problems']], ['witness-driver-failed'])
        missing = W.run_driver(ROOT, 'missing', self.luajit, driver_path=scratch / 'no-such-driver.lua')
        self.assertEqual((missing['status'], missing['record']), ('FAIL', None))


class CrossFileMenuFlowTests(unittest.TestCase):
    """One real flow that crosses files, at its output: the Options menu. The item tables are built
    in ui/Panel.lua (and worded by ui/Readout.lua and ui/Theme.lua), handed to Theme.OpenMenu in
    ui/Theme.lua and given by it to the client's EasyMenu. The listed fixture l10n_menu_reach is
    run unchanged; the mutants use MENU_DRIVER, the same click without expectations, because the
    fixture's own checks fail on them (also shown)."""

    @classmethod
    def setUpClass(cls):
        cls.luajit = W.find_luajit()
        if not cls.luajit:
            raise AssertionError('no luajit on PATH: the menu flow controls are NOT_RUN and fail')
        cls.scratch = tempfile.TemporaryDirectory(prefix='nexus-l10n-witness-menu-')
        scratch = pathlib.Path(cls.scratch.name)
        panel, theme = (ROOT / MENU_PANEL).read_bytes(), (ROOT / MENU_THEME).read_bytes()
        assert panel.count(MENU_ITEM) == 1, 'the real item line of ' + MENU_KEY
        assert theme.count(MENU_HANDOVER) == 1, 'the one EasyMenu call of Theme.OpenMenu'

        def write(name, data):
            path = scratch / name
            path.write_bytes(data if isinstance(data, bytes) else data.encode('utf-8'))
            return path

        def overlay(name, host, data):
            replacement = write(name + '.host.lua', data)
            return write(name + '.overlay.lua', 'return {["%s"] = "%s"}\n' % (host, replacement.as_posix()))

        click = write('click.lua', MENU_DRIVER % 'true')
        idle = write('idle.lua', MENU_DRIVER % 'false')
        # The panel asks the seam for the row's text, discards it and gives the row its English.
        discarded = overlay('discarded', MENU_PANEL, panel.replace(MENU_ITEM, MENU_ITEM_DISCARDED))
        # Theme takes the list from the panel and never gives it to the client.
        dropped = overlay('dropped', MENU_THEME, theme.replace(MENU_HANDOVER, b'local kept = items'))
        cls.runs = {
            'fixture': W.run_driver(ROOT, MENU_FIXTURE, cls.luajit),
            'click': W.run_driver(ROOT, 'click', cls.luajit, driver_path=click),
            'idle': W.run_driver(ROOT, 'idle', cls.luajit, driver_path=idle),
            'discarded': W.run_driver(ROOT, 'discarded', cls.luajit, driver_path=click, overlay=discarded),
            'dropped': W.run_driver(ROOT, 'dropped', cls.luajit, driver_path=click, overlay=dropped),
            'fixture-discarded': W.run_driver(ROOT, MENU_FIXTURE, cls.luajit, overlay=discarded),
            'fixture-dropped': W.run_driver(ROOT, MENU_FIXTURE, cls.luajit, overlay=dropped),
        }

    @classmethod
    def tearDownClass(cls):
        cls.scratch.cleanup()

    def run_record(self, name):
        result = self.runs[name]
        self.assertEqual((result['status'], result['detail']), ('PASS', ''), name)
        return result['record']

    @staticmethod
    def on_menu(record):
        return sorted(key for key, outputs in record['rendered'].items() if 'menu' in outputs)

    def test_the_real_click_puts_the_rows_of_two_files_on_the_menu_output(self):
        for name in ('fixture', 'click'):
            with self.subTest(driver=name):
                record = self.run_record(name)
                shown = self.on_menu(record)
                # The row asked for in ui/Panel.lua is on the dropdown, and only there.
                self.assertEqual(record['rendered'].get(MENU_KEY), ['menu'])
                self.assertTrue(record['requests'][MENU_KEY]['marked'])
                self.assertEqual({site.rpartition(':')[0] for site in record['requests'][MENU_KEY]['sites']},
                                 {MENU_PANEL})
                # Rows worded in each of the two files arrive through the one hand-over.
                files = {site.rpartition(':')[0] for key in shown for site in record['requests'][key]['sites']}
                self.assertLessEqual({MENU_PANEL, 'ui/Readout.lua'}, files)
                self.assertGreaterEqual(len(shown), len(COVERED['menu']))
                # Every optional pack returns its own entry for the row.
                self.assertEqual(record['requests'][MENU_KEY]['languages'], record['packs'])
                self.assertGreater(len(record['packs']), 1)
        # The fixture's later sessions add no key: the click alone is the cause.
        self.assertEqual(self.on_menu(self.run_record('fixture')), self.on_menu(self.run_record('click')))

    def test_without_the_click_nothing_is_on_the_menu_output(self):
        idle = self.run_record('idle')
        self.assertEqual(self.on_menu(idle), [])
        self.assertNotIn(MENU_KEY, idle['requests'])

    def test_a_row_text_that_is_read_and_discarded_is_requested_but_not_rendered(self):
        discarded, click = self.run_record('discarded'), self.run_record('click')
        self.assertTrue(discarded['requests'][MENU_KEY]['marked'])
        self.assertNotIn(MENU_KEY, discarded['rendered'])
        # Every other row is counted as before: only the discarded answer is lost.
        self.assertEqual(self.on_menu(discarded), [key for key in self.on_menu(click) if key != MENU_KEY])

    def test_a_list_that_never_reaches_the_client_puts_no_key_on_the_menu_output(self):
        dropped, click = self.run_record('dropped'), self.run_record('click')
        self.assertEqual(self.on_menu(dropped), [])
        # The panel still asked for every row: all of them are requested, none is rendered there.
        for key in self.on_menu(click):
            with self.subTest(key=key):
                self.assertTrue(dropped['requests'][key]['marked'])
        self.assertNotIn(MENU_KEY, dropped['rendered'])

    def test_a_hover_field_of_a_row_is_requested_but_not_counted(self):
        # Stated limit, on the real row: its tooltipTitle is asked for and handed to the client in
        # the same item table, and the client shows it only for a hovered row.
        click = self.run_record('click')
        self.assertTrue(click['requests'][MENU_HOVER_KEY]['marked'])
        self.assertNotIn(MENU_HOVER_KEY, click['rendered'])

    def test_the_fixture_itself_fails_on_both_mutants_and_then_gives_no_evidence(self):
        for name in ('fixture-discarded', 'fixture-dropped'):
            with self.subTest(mutant=name):
                result = self.runs[name]
                self.assertEqual((result['status'], result['record']), ('FAIL', None))
                # Its own verdict (it exits 1 after reporting its failed checks: the plain row for
                # the first mutant, no list at the client for the second), not an error raised.
                self.assertEqual(result['detail'], 'exit 1; driver exit 1')
        report = W.evidence_report([MENU_KEY], None, W.merge([self.runs['fixture-discarded']]),
                                   [self.runs['fixture-discarded']])
        self.assertEqual(report['keys'], [{'key': MENU_KEY, 'class': 'NONE', 'staticBinding': None}])

    def test_the_report_classes_of_the_flow_follow_the_rule(self):
        declared = [MENU_KEY, MENU_HOVER_KEY]
        for name, expected in (('click', 'RENDERED'), ('discarded', 'REQUESTED'), ('dropped', 'REQUESTED')):
            with self.subTest(run=name):
                result = self.runs[name]
                report = W.evidence_report(declared, None, W.merge([result]), [result])
                classes = {row['key']: row['class'] for row in report['keys']}
                self.assertEqual((classes[MENU_KEY], classes[MENU_HOVER_KEY]), (expected, 'REQUESTED'))
                # The static receipt is neither read nor changed by any of this.
                self.assertEqual((report['staticReceipt'], report['status']),
                                 ('not_read', 'EVIDENCE_REPORT_NOT_A_GATE'))


class RenderedOutputRegressionTests(unittest.TestCase):
    """The blocking check of what the product shows, for the three paths of COVERED: on the
    unchanged checkout every listed key is on its output, with every optional pack's own entry.
    It fails when the text of a listed key is read and discarded, replaced, or never handed to
    the client, which the mutants show with the same check. A key outside COVERED is not checked."""

    @classmethod
    def setUpClass(cls):
        cls.luajit = W.find_luajit()
        if not cls.luajit:
            raise AssertionError('no luajit on PATH: the rendered-output regressions are NOT_RUN and fail')
        cls.scratch = tempfile.TemporaryDirectory(prefix='nexus-l10n-witness-covered-')
        cls.boot = cls.write('boot.lua', BOOT_DRIVER)
        cls.click = cls.write('click.lua', MENU_DRIVER % 'true')
        # The unchanged checkout. Nothing here depends on the text of a product line, and neither
        # driver has expectations of its own (l10n_menu_reach, the same click with its own
        # checks, is a listed fixture and is run by CrossFileMenuFlowTests), so a key that is no
        # longer shown is named by the check below.
        cls.runs = {
            'boot': W.run_driver(ROOT, 'boot', cls.luajit, driver_path=cls.boot),
            'menu': W.run_driver(ROOT, 'click', cls.luajit, driver_path=cls.click),
            'settings': W.run_driver(ROOT, 'settings', cls.luajit,
                                     driver_path=cls.write('settings.lua', SETTINGS_DRIVER)),
        }

    @classmethod
    def tearDownClass(cls):
        cls.scratch.cleanup()

    @classmethod
    def write(cls, name, data):
        path = pathlib.Path(cls.scratch.name) / name
        path.write_bytes(data if isinstance(data, bytes) else data.encode('utf-8'))
        return path

    def mutant(self, name, driver, host, old, new):
        """The run of `driver` with the one occurrence of `old` in the real bytes of `host`
        replaced by `new`, in memory."""
        data = (ROOT / host).read_bytes()
        self.assertEqual(data.count(old), 1, host)
        replacement = self.write(name + '.host.lua', data.replace(old, new))
        overlay = self.write(name + '.overlay.lua', 'return {["%s"] = "%s"}\n' % (host, replacement.as_posix()))
        return W.run_driver(ROOT, name, self.luajit, driver_path=driver, overlay=overlay)

    def assert_shown(self, result, output):
        """The check: the driver passed and every key of COVERED[output] is on that output."""
        self.assertEqual((result['status'], result['detail']), ('PASS', ''), result['name'])
        self.assertEqual(not_shown(result['record'], output, COVERED[output]), [],
                         'covered keys no longer shown on the %s output' % output)

    def test_every_covered_key_is_shown_on_its_output_in_every_pack(self):
        for output, run in (('widget', 'boot'), ('chat', 'boot'), ('menu', 'menu')):
            with self.subTest(output=output):
                self.assert_shown(self.runs[run], output)

    def test_the_rows_the_short_menu_left_out_are_shown_in_the_settings_window(self):
        result = self.runs['settings']
        self.assertEqual((result['status'], result['detail']), ('PASS', ''))
        self.assertEqual(not_shown(result['record'], 'widget', SETTINGS_ROWS), [],
                         'rows moved off the Options menu that the Settings window no longer shows')
        # They are rows the click no longer shows, and declared keys.
        self.assertEqual(list(SETTINGS_ROWS), sorted(set(SETTINGS_ROWS)))
        self.assertEqual(len(not_shown(self.runs['menu']['record'], 'menu', SETTINGS_ROWS)), 35)
        self.assertLessEqual(set(SETTINGS_ROWS), set(W.declared_keys(ROOT)))

    def test_the_covered_keys_are_declared_keys_and_not_the_catalog(self):
        declared = W.declared_keys(ROOT)
        for output, keys in COVERED.items():
            with self.subTest(output=output):
                self.assertEqual(list(keys), sorted(set(keys)))
                self.assertLessEqual(set(keys), set(declared))
        self.assertEqual({output: len(keys) for output, keys in COVERED.items()},
                         {'widget': 37, 'chat': 3, 'menu': 35})
        self.assertEqual(len(set().union(*COVERED.values())), 75)
        # Stated limit: these are 75 of the declared keys, not all of them.
        self.assertGreater(len(declared), 4000)

    def test_a_text_read_and_discarded_or_never_handed_on_fails_the_same_check(self):
        click = self.click
        chat = [key for key in COVERED['chat'] if key.startswith('command.')]
        cases = (
            # The loading window asks for its button's text, discards it and sets the English.
            ('widget-discarded', self.boot, 'widget', HOST, REAL_CALL,
             b'local unused=T("%s");f.localButton:SetText("%s")' % (REAL_KEY.encode('ascii'),
                                                                   REAL_ENGLISH.encode('ascii')),
             [REAL_KEY]),
            # The shared chat helper asks for the text and prints the key's name.
            ('chat-discarded', self.boot, 'chat', CHAT_HOST, CHAT_SAY, CHAT_SAY_DISCARDED, chat),
            # The panel asks for one row's text, discards it and gives the row its English.
            ('menu-discarded', click, 'menu', MENU_PANEL, MENU_ITEM, MENU_ITEM_DISCARDED, [MENU_KEY]),
            # Theme takes the whole list from the panel and never gives it to the client.
            ('menu-dropped', click, 'menu', MENU_THEME, MENU_HANDOVER, b'local kept = items',
             list(COVERED['menu'])),
        )
        for name, driver, output, host, old, new, lost in cases:
            with self.subTest(mutant=name):
                result = self.mutant(name, driver, host, old, new)
                self.assertEqual((result['status'], result['detail']), ('PASS', ''))
                record = result['record']
                self.assertEqual(not_shown(record, output, COVERED[output]), lost)
                with self.assertRaises(AssertionError) as raised:
                    self.assert_shown(result, output)
                self.assertIn(lost[0], str(raised.exception))
                # Each lost text was still asked for: a request alone never passes the check.
                for key in lost:
                    self.assertTrue(record['requests'][key]['marked'], key)
                # The other path of the same run is as before.
                if driver == self.boot:
                    self.assert_shown(result, 'chat' if output == 'widget' else 'widget')

    def test_a_driver_that_does_not_pass_fails_the_check(self):
        # A failed or missing run is never read as nothing to report.
        boot = self.runs['boot']
        for status, detail in (('FAIL', 'exit 1; driver exit 1'), ('PASS', 'a detail')):
            with self.subTest(status=status, detail=detail):
                with self.assertRaises(AssertionError):
                    self.assert_shown(dict(boot, status=status, detail=detail), 'chat')
        with self.assertRaises(AssertionError):
            self.assert_shown(dict(boot, record=dict(boot['record'], packs=['frFR'])), 'chat')


if __name__ == '__main__':
    unittest.main()
