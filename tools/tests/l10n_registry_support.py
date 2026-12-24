"""Registry-bound localization catalog: the nonexecuting declaration parser
and the five-input API and report v2 of tools/l10n_catalog.py (Refs #147,
slices S2 and S5 of the R union).

core/Localization.lua holds one literal declaration table between the exact
lines "-- NEXUS-L10N-REGISTRY BEGIN" and "-- NEXUS-L10N-REGISTRY END". The
runtime derives its format schemas and English admission from it.
parse_registry_declarations reads the same bytes without evaluating,
importing or executing Lua. validate_registry_catalog_data and
registry_catalog_report take the exact bytes of the English base, the packs,
KEY_CONTEXT.json, RELEASE_LANGUAGES.json and core/Localization.lua; the parsed
declarations, never the four-input tool's fixed constants, govern them. The
four-input validate_catalog_data and catalog_report keep report schemaVersion
1 and their scoped label. F7: the tool's product list is checked here against
the uiLanguages enum of data/DefaultProfile.lua by an explicit equality test
on its bytes, which are not an API input.

S7 adds the required-CI check of the current per-pack provenance records of
RELEASE_LANGUAGES.json through pack_provenance_diagnostics: the real UNKNOWN
records are technically valid with support held, while malformed and stale
variants of the real bytes are refused.

S8 adds the required-CI static consumer binding of the current repository
through consumer_binding_report: the real registry inputs, both TOCs and every
Lua file they load bind all 28 declared keys (23 direct, 5 mapped) with no
problem, each counted site with a proven output, and in-memory mutants of
the real bytes (a removed last consumer with fakes retained, a broken map
chain, a wrong method kind, a TOC or source omission, hash drift and path
collisions) fail the same gate. Review fix 1 adds discarded, overwritten,
compared and unused-helper results, review fix 2 a dispatcher overwritten
through a module alias, and review fix 3 the closed two-TOC contract. The
V15 review fixes add trusted globals, string library fields and the global
environment replaced by any route (C27), format arguments that are never
shown (C28), definitions an initializer never runs at load (C29) and the
digest-cache and parse-memo byte bounds (StateBoundTests). Since Dec 2026 the
whole repository's own receipt (C2) blocks on a broken reference only, and the
keys the analysis leaves unbound there are a diagnostic: see
assert_binding_receipt. The rule controls on the dated 28 are unchanged.

Shared non-test support of the registry test files (Refs #147). The single file
tools/tests/test_l10n_registry.py was split into five registered test files so that each runs
under the whole-file limit. This module holds every top-level statement of that file other
than its test classes, its docstring and its main block, verbatim and in order, plus two
members moved out of test classes verbatim: provenance_blocked_calls (the body of
ProvenanceTests.blocked_calls) and _ConsumerBindingMixin (the setUpClass and helper methods
of ConsumerBindingTests). It defines no TestCase and no test, and is not a test_*.py file.
Each test file loads it once per process and binds every name it defines. Synthetic offline
evidence only: no Lua runs. Python 3.9+, standard library only.
"""

import ast
import hashlib
import importlib.util
import inspect
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG_TOOL = ROOT / "tools" / "l10n_catalog.py"
INPUTS = ("data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
          "docs/localization/KEY_CONTEXT.json", "docs/localization/RELEASE_LANGUAGES.json",
          "core/Localization.lua")
OPEN = "-- NEXUS-L10N-REGISTRY BEGIN"
CLOSE = "-- NEXUS-L10N-REGISTRY END"
CHARGE = "readout.charge_counts"
CHARGE_FIELDS = ("banish", "reroll", "freeze")
# Independent oracle: the 28 current English meanings, in source order. The
# charge row is the only template.
CURRENT_KEYS = (
    "reason.save_in_progress", "reason.list_preparing", "reason.saved_data_reading",
    "reason.wait_three_choices", "reason.wait_pending_pick_count", CHARGE,
    "panel.button.my_builds", "panel.tooltip.open_my_builds",
    "panel.tooltip.my_builds_destination", "panel.button.assign_wishlist",
    "panel.tooltip.assignment_heading", "panel.tooltip.assignment_chooser",
    "panel.button.create_wishlist", "panel.tooltip.create_wishlist_heading",
    "panel.tooltip.create_wishlist_source", "panel.tooltip.create_wishlist_draft",
    "panel.heading.locked_targets", "panel.tooltip.locked_remaining",
    "panel.tooltip.locked_plan", "panel.tooltip.locked_acquire",
    "panel.tooltip.locked_placement", "panel.tooltip.locked_not_freeze",
    "panel.tooltip.locked_acquire_list", "panel.tooltip.open_wishlist_editor",
    "panel.heading.progress", "panel.heading.still_needed", "panel.heading.extra_copies",
    "panel.button.options",
)
CHARGE_DECLARATION = {"kind": "format", "fields": CHARGE_FIELDS, "slot": "count",
                      "resultLimit": 254}
# Full visible-UI scope (#143-#148): the reviewed catalog declares 4096 keys
# (the bounded runtime limit is 5120), the dated 28 above first and
# unchanged. The full key order and each row's kind, slot types, limit and
# lines flag are read from KEY_CONTEXT.json with the json module, apart from
# the tool under test.
# v33 slice A: exact 35 (ea812b41) declares and holds 4096 English meanings.
# KEY_CONTEXT.json has 4078 rows, without the 18 SLICE_A_LEGACY_ROWS below.
# Slice A adds those rows and no meaning, so 4096 is the count after A. Until
# then full_context_rows() reports the real gap. RUNTIME_CAP is an
# independent restatement of the bounded limit (not read from the tool): 5120
# declarations parse and 5121 are refused (registry-too-many). A tool still at
# 4096 refuses the 5120-declaration block.
# v39 (B/C RED): the 20 accepted new meanings (SLICE_BC_NEW_ROWS below) are
# appended after the 4096, so the catalog declares 4116; the bounded limit
# stays 5120 (not patched for the features).
# v47 (2026-11-19, user/coordinator-approved Start/Stop wording): one more
# hand-reviewed Orb meaning, then the Tome checkbox; the obsolete Tome info row is retired (4117 active).
# 2026-11-27 (Russian auto-pick hover): the 15 meanings of RARITY_TOOLTIP_NEW_ROWS below are
# appended after those (4132 active); the bounded limit stays 5120.
# 2026-11-28 (auto-pick choice in every language): the 43 meanings of RARITY_CHOICE_NEW_ROWS below
# are appended after those (4175 active); the bounded limit stays 5120.
# 2026-11-30 (reachable English): the 106 meanings of REACHABLE_ENGLISH_NEW_ROWS below are appended
# after those (4281 active); the bounded limit stays 5120.
# 2026-12-02 (one setup route in the coach's Welcome): the 2 meanings of the retired "I already have
# a Saved Build" row are removed (4279 active).
# 2026-12-05 (the guided setup lists every Wishlist): the "More Wishlists are listed in the
# Wishlist Editor." note is retired (4278 active).
# Six unused Changelog meanings were retired (4272 active).
# 2026-12-14 (Settings in four sections): the 3 meanings of SETTINGS_SECTIONS_NEW_ROWS below are
# appended after those (4275 active).
# 2026-12-14 (Settings in four sections): the 4 meanings only the paged window showed
# (settings.button.next, settings.button.previous, settings.label.long_setting,
# settings.note.hover_explanation) are retired (4271 active).
# Orbs adds eight reviewed meanings (4279 active); capacity stays fixed.
# Reference retires eight former navigation labels.
# 2026-12-15 (private integration): the 7 meanings of COMMUNITY_ON_REQUEST_NEW_ROWS below are
# appended after those (4278 active); the bounded limit stays 5120.
# 2026-12-15 (recent Library list): the 4 meanings of RECENT_LIBRARY_NEW_ROWS below are appended
# after those (4282 active); the bounded limit stays 5120.
# 2026-12-15 (Reference short topics): 3 meanings of the Reference window retire (its scroll hint
# and the two lines of the Questions summary) and the 16 of REFERENCE_SHORT_NEW_ROWS below are
# appended last (4295 active).
# 2026-12-15 (Share minimum): the 1 meaning of SHARE_MINIMUM_NEW_ROWS below is appended last
# (4296 active); the bounded limit stays 5120.
# 2026-12-16 (Per-Echo or-better matching): the 7 meanings of OR_BETTER_NEW_ROWS below are
# appended last (4303 active); the bounded limit stays 5120.
# 2026-12-20 (Or better save lines): the 3 meanings of OR_BETTER_SAVE_NEW_ROWS below are appended
# last (4306 active); the bounded limit stays 5120.
# 2026-12-22 (support copy): the 3 meanings of SUPPORT_COPY_NEW_ROWS below are appended last
# (4309 active); the bounded limit stays 5120.
# 2026-12-22 (one support entry): the View diagnostic logs button joins those rows; the Log viewer
# rows of Options and Settings and the About topic's own action retire (4307 active).
# 2026-12-24 (free-pick credit): the 1 meaning of ORB_FREE_PICK_NEW_ROWS below is appended last
# (4308 active).
CURRENT_FULL_UI_KEYS = 4308
RUNTIME_CAP = 5120
# v39 (B/C): the 20 accepted new meanings, an independent oracle restated from
# the v33 PLAN newKeys20 (opacity: the v23 Theme reference; FAQ: FAQ_DRAFT r3).
# Each row: key, kind, exact English, (field, slot type) pairs in declared
# order, result limit (None for text and block). They are the LAST 20
# declarations, English entries and context rows, in this order.
SLICE_BC_NEW_ROWS = (
    ("theme.menu.opacity_choice", "template", "Background opacity: {percent}%",
     (("percent", "count"),), 256),
    ("theme.menu.opacity_default", "text", "Background opacity: 100% (default)", (), None),
    ("theme.menu.unknown_opacity", "template",
     "Saved background opacity \"{value}\" is not in this build; it stays saved.",
     (("value", "text"),), 256),
    ("theme.tooltip.opacity", "text",
     "Changes only how see-through Nexus window backgrounds are; text, buttons and the difficulty "
     "card stay solid. 100% is the default look and clears the choice.", (), None),
    ("help.label.faq_echo_not_counted_question", "text",
     "Why doesn't an Echo I can see count for my Wishlist?", (), None),
    ("help.body.faq_echo_not_counted_answer", "block",
     "A target is one exact Echo at one exact quality. A lower-quality copy does not count for a "
     "higher-quality target; on the panel, an offer at another quality can show Wrong quality. An "
     "Echo your Wishlist does not ask for never counts. Only copies you have count, up to the copies "
     "the plan asks for; locked copies count only up to its locked targets. Copies above a target "
     "are extras. See the Wishlists topic.", (), None),
    ("help.label.faq_orb_start_maximum_question", "text",
     "Does Auto ON start an Orb run, and is there a maximum?", (), None),
    ("help.body.faq_orb_start_maximum_answer", "block",
     "No. Auto never starts an Orb run. A run starts only when you open Orbs and click Start; "
     "starting it leaves ordinary Automation as it is. There is no maximum: Nexus uses one Orb per "
     "replacement and stops when your rolled targets are complete, when you press Stop, or when no "
     "Orb can be used safely.", (), None),
    ("help.label.faq_orb_blocked_question", "text",
     "Why can't I start an Orb run, or why did it stop early?", (), None),
    ("help.body.faq_orb_blocked_answer", "block",
     "Open the Orb window: it shows what is blocked, then what you can do now. An Orb action from "
     "before a reload without a confirmed result is kept as history; it does not hold a new Start. A "
     "run ends when your rolled targets are complete, when no Orb or safe source is left, when you "
     "press Stop, or when the active loadout changes. Orb mode never changes locked Echo slots. A "
     "reload does not settle an unknown result. Do not clear saved data. See the Orbs topic.", (), None),
    ("help.label.faq_auto_replace_build_question", "text",
     "Can Auto replace a Saved Build that has Echoes I value?", (), None),
    ("help.body.faq_auto_replace_build_answer", "block",
     "Yes, while Auto is ON. After a finished run, Nexus may save it over your active Saved Build "
     "when overall Wishlist progress is higher, or equal with cleanup. It counts Wishlist progress, "
     "not Orbs spent, so an Echo you got with Orbs can be lost. At level 80 after a finished run, "
     "turning Auto ON or changing the assigned Wishlist can lead to a replacement without a new run. "
     "Saving edits to the assigned Wishlist can also lead to a replacement without a new run. Nexus "
     "cannot undo a save, and Unassign does not restore a Saved Build. There is no separate "
     "automatic-save switch: keep Auto OFF to leave it unchanged.", (), None),
    ("help.label.faq_hidden_panel_reload_question", "text",
     "Does a hidden panel stay hidden after a reload?", (), None),
    ("help.body.faq_hidden_panel_reload_answer", "block",
     "Yes. Hide Nexus Panel is saved as your choice, so the panel stays hidden after a reload or "
     "login. Type /nexus panel to show it again. If Nexus's saved data is read-only, the choice lasts "
     "this session only. Hiding changes no Auto setting.", (), None),
    ("help.label.faq_library_empty_question", "text", "Why is the Build Library empty?", (), None),
    ("help.body.faq_library_empty_answer", "block",
     "Check the scope: All Shared, or Mine (your Saved Builds and shared listings). The Current Class "
     "Only filter can limit the list to your current class; click it to show all classes. Require "
     "both DPS records lists only builds with both a Training Dummy and a Lich King record this "
     "client holds; click it to drop that requirement. The + menu puts a filter back. Updating "
     "results... means a "
     "filter change is still applying, and a gray Explore control means shared views are loading or "
     "unavailable (/nexus loading). The list shows only what this client has stored. See the Sharing "
     "topic.", (), None),
    ("help.label.faq_before_reload_question", "text",
     "Something went wrong. What do I do before a reload?", (), None),
    ("help.body.faq_before_reload_answer", "block",
     "Do not reload, relog or change builds first. Type /nexus report and click Copy Discord summary. The "
     "text is selected: press Ctrl+C (if it is not, click in it and press Ctrl+A first) and paste it into "
     "your report; it starts with Nexus support summary. Add your exact build (/nexus update shows it), what happened versus what "
     "you expected, and Auto ON or OFF. If reporting fails or says Not prepared, say so and send what "
     "you have. Never post the report file in public. See the Problems topic.", (), None),
    ("help.label.faq_random_roll_leveling_question", "text",
     "Can Nexus pick Echoes while I level without a Wishlist?", (), None),
    ("help.body.faq_random_roll_leveling_answer", "block",
     "Yes, with Auto-pick by rarity, an optional mode. Type /nexus leveling on or /nexus leveling off; "
     "/nexus leveling alone shows whether it is ON or OFF. It picks only when no Wishlist is "
     "assigned, at levels 2 to 79, with Auto ON and its Take permission allowed. Turning it on does "
     "not turn Auto ON. It takes the highest-rarity Echo offered (the first offer on a tie), not a "
     "random one. If an offer's rarity is unknown, it waits: pick by hand. It never rerolls, "
     "banishes, freezes, spends, saves or uses Orbs, and it makes no new pick at level 80. An "
     "assigned Wishlist always uses the normal rules instead.", (), None),
)
# 2026-11-27 (Russian auto-pick hover): the 15 meanings of the hover of Plan's
# Auto-pick by rarity button and chooser row, an independent oracle restated
# from the English that hover showed from ui/Readout.lua at 640e19c3 (RARITY:
# tip_heading, rule, the nine state reasons, tip_select, tip_deselect,
# target_first_run, target_unknown). Same row shape as SLICE_BC_NEW_ROWS. They
# are the LAST 15 declarations, English entries and context rows, in this
# order, after the Orb Start/Stop line and the Tome checkbox.
RARITY_TOOLTIP_NEW_ROWS = (
    ("editor.tooltip.rarity_heading", "text", "Use auto-pick instead of a Wishlist", (), None),
    ("editor.tooltip.rarity_rule", "block",
     "Used instead of a Wishlist: at levels 2 to 79, Auto takes the highest-rarity Echo of an "
     "ordinary level-up offer, the first current offer on a tie. It is not random. It never rerolls, "
     "banishes, freezes, spends, saves or uses Orbs.", (), None),
    ("editor.tooltip.rarity_state_off", "text", "Not selected.", (), None),
    ("editor.tooltip.rarity_state_running", "text",
     "Running: Auto is ON and takes the next eligible offer. Press Auto to stop.", (), None),
    ("editor.tooltip.rarity_state_assigned", "text",
     "Not in use: a Wishlist is assigned here, so that Wishlist is followed.", (), None),
    ("editor.tooltip.rarity_state_unknown", "text",
     "Not in use yet: Nexus does not know whether a Wishlist is assigned here, and assumes "
     "nothing.", (), None),
    ("editor.tooltip.rarity_state_level", "text",
     "Selected, not running: it picks only at levels 2 to 79.", (), None),
    ("editor.tooltip.rarity_state_no_permission", "text",
     "Selected, not running: the autoPick permission is off, and Nexus does not turn it on for "
     "you.", (), None),
    ("editor.tooltip.rarity_state_paused", "text",
     "Selected, not running: Nexus is paused for this session.", (), None),
    ("editor.tooltip.rarity_state_auto_off", "text",
     "Selected, not running: Auto is OFF. Press Auto on the main panel to start it; selecting "
     "this never starts Auto.", (), None),
    ("editor.tooltip.rarity_state_waiting", "text",
     "Selected and Auto is ON, but it is not picking right now (waiting or on hold).", (), None),
    ("editor.tooltip.rarity_select", "template",
     "Click to select it for {target}. It asks before it removes an assignment, and it never "
     "starts Auto.", (("target", "text"),), 2048),
    ("editor.tooltip.rarity_deselect", "text",
     "Click to turn it off. Nothing is assigned or unassigned.", (), None),
    ("editor.tooltip.rarity_target_first_run", "text", "your first run (no Saved Build in use)",
     (), None),
    ("editor.tooltip.rarity_target_unknown", "text", "the current Saved Build", (), None),
)
# 2026-11-28 (auto-pick choice in every language): the 43 meanings of the chat
# lines, the confirmation, the unknown-assignment reasons and the short state
# words of the auto-pick by rarity choice, and of the /nexus leveling lines:
# an independent oracle restated from the English those surfaces showed from
# ui/Readout.lua (RARITY.text, RARITY.states) and core/Main.lua at 9349a995.
# The two lines that named the command hold it as {command} (an entry may
# hold no "|"). Same row shape as SLICE_BC_NEW_ROWS; every template here is a
# lines = true template, for length room only. They are the LAST 43
# declarations, English entries and context rows, in this order, after the 15
# of RARITY_TOOLTIP_NEW_ROWS.
RARITY_CHOICE_NEW_ROWS = (
    ("journal.chat.rarity_selected", "template",
     "Auto-pick by rarity is selected for {target}. {status}", (("target", "text"), ("status", "text"),), 2048),
    ("journal.chat.rarity_unconfirmed", "template",
     "The assignment was removed. Nexus is still waiting to confirm that no Wishlist is "
     "assigned to {target}.", (("target", "text"),), 2048),
    ("journal.chat.rarity_unknown", "template",
     "Nothing was changed: Nexus cannot confirm right now whether a Wishlist is assigned to "
     "{target} ({reason}). Try again when it has loaded, or use Unassign Wishlist in the Echo "
     "Journal.", (("target", "text"), ("reason", "text"),), 2048),
    ("journal.chat.rarity_deselected", "block",
     "Auto-pick by rarity is turned off. Nothing was assigned or unassigned.", (), None),
    ("journal.chat.rarity_changed", "block",
     "Nothing was changed: the Saved Build or its assignment changed while the question was "
     "open. Check it and choose again.", (), None),
    ("journal.chat.rarity_owner_changed", "block",
     "Nothing was changed: this character's saved data changed after you were asked.", (), None),
    ("journal.chat.rarity_write_failed", "block",
     "Nothing was changed: the assignment could not be removed.", (), None),
    ("journal.chat.rarity_option_failed", "block",
     "Auto-pick by rarity could not be turned on. Turn Auto-pick by rarity on in Options.", (), None),
    ("journal.chat.rarity_option_failed_removed", "block",
     "The assignment was removed, but auto-pick by rarity could not be turned on. Turn Auto-pick by rarity "
     "on in Options.", (), None),
    ("journal.chat.rarity_auto_stopped", "block",
     "Auto was turned OFF. Press Auto when you want it to pick.", (), None),
    ("journal.chat.rarity_auto_not_stopped", "block",
     "Nothing was changed: Auto could not be turned OFF, so auto-pick by rarity was not "
     "selected.", (), None),
    ("journal.chat.rarity_pending_save", "block",
     "Nothing was changed: finish or cancel the pending Save first.", (), None),
    ("journal.chat.rarity_consent_unavailable", "block",
     "Nothing was changed: the confirmation could not be shown.", (), None),
    ("journal.popup.rarity_unassign", "template",
     "Stop using '{wishlist}' on {target} and auto-pick by rarity instead?", (("wishlist", "text"), ("target", "text"),), 2048),
    ("journal.popup.rarity_keep", "block",
     "The Wishlist stays saved; only this assignment is removed. No other Saved Build changes.", (), None),
    ("journal.popup.rarity_select", "template",
     "Use auto-pick by rarity on {target}? No Wishlist is assigned there.", (("target", "text"),), 2048),
    ("journal.popup.rarity_auto_off", "block",
     "This does not start Auto. Press Auto on the main panel when you want it to pick.", (), None),
    ("journal.popup.rarity_auto_on", "block",
     "Auto is ON: choosing this turns Auto OFF. Press Auto again when you want it to pick by "
     "rarity.", (), None),
    ("journal.button.rarity_confirm", "text",
     "Use auto-pick", (), None),
    ("journal.value.rarity_reason_loading", "text",
     "still loading", (), None),
    ("journal.value.rarity_reason_restoring", "text",
     "restoring", (), None),
    ("journal.value.rarity_reason_unavailable", "text",
     "temporarily unavailable", (), None),
    ("journal.value.rarity_reason_empty_slot", "text",
     "this Saved Build holds no Echoes", (), None),
    ("journal.value.rarity_reason_first_run_plan", "text",
     "this Saved Build follows the first-run plan", (), None),
    ("journal.value.rarity_reason_first_run_plan_pending", "text",
     "a first-run plan is stored and would be assigned here in its place", (), None),
    ("journal.value.rarity_reason_no_saved_build", "text",
     "no Saved Build is selected", (), None),
    ("journal.value.rarity_reason_owner", "text",
     "the character is not known", (), None),
    ("journal.value.rarity_reason_not_confirmed", "text",
     "not confirmed", (), None),
    ("journal.value.rarity_reason_unreadable", "text",
     "not readable", (), None),
    ("editor.value.rarity_short_running", "text",
     "ON", (), None),
    ("editor.value.rarity_short_assigned", "text",
     "not in use", (), None),
    ("editor.value.rarity_short_unknown", "text",
     "not known", (), None),
    ("editor.value.rarity_short_level", "text",
     "levels 2-79 only", (), None),
    ("editor.value.rarity_short_no_permission", "text",
     "autoPick off", (), None),
    ("editor.value.rarity_short_paused", "text",
     "paused", (), None),
    ("editor.value.rarity_short_auto_off", "text",
     "Auto OFF", (), None),
    ("editor.value.rarity_short_waiting", "text",
     "waiting", (), None),
    ("command.chat.leveling_usage", "template",
     "usage: {command}", (("command", "text"),), 2048),
    ("command.chat.leveling_state_on", "text",
     "Auto-pick by rarity: ON", (), None),
    ("command.chat.leveling_state_off", "text",
     "Auto-pick by rarity: OFF", (), None),
    ("command.chat.leveling_state_on_session", "text",
     "Auto-pick by rarity: ON (this session only: saved data is read-only)", (), None),
    ("command.chat.leveling_state_off_session", "text",
     "Auto-pick by rarity: OFF (this session only: saved data is read-only)", (), None),
    ("command.chat.leveling_explanation", "template",
     "Auto-pick by rarity (optional, off by default) picks by rarity, not at random: with no Wishlist "
     "assigned, at levels 2 to 79, Auto takes the highest-rarity Echo offered, the first "
     "current offer on a tie. It needs Auto ON and autoPick; turning it on does not turn Auto "
     "ON. It never rerolls, banishes, freezes, spends, saves or uses Orbs, and makes no new "
     "pick at level 80. {command}", (("command", "text"),), 2048),
)
# 2026-11-30 (reachable English): 106 meanings a session in another language showed in English (95 driven
# through real triggers; 11 Orb fallback siblings of the same book that no harness route reaches): the level-1 Echo Tome dialog (core/AutomationRuntime.lua), Orb run reasons
# (core/OrbRuntime.lua, core/OrbAdapter.lua), Auto-pick by rarity and Auto reasons (core/AutomationRuntime.lua,
# logic/Policy.lua, logic/EchoWeaver.lua, core/GameAdapter.lua) and Echo Journal and Wishlist editor
# refusals (ui/JournalTab.lua, core/GameAdapter.lua, core/WishlistController.lua, core/Store.lua): an
# independent oracle restated from the English those producers hold at dc9f972e, with each variable
# part as a named slot. Same row shape as SLICE_BC_NEW_ROWS; a slot is "text" or "count"; every
# template here is a lines = true template, for length room only. They are the LAST 106 declarations,
# English entries and context rows, in this order, after the 43 of RARITY_CHOICE_NEW_ROWS.
REACHABLE_ENGLISH_NEW_ROWS = (
    ("automation.popup.tome_prompt", "block",
     "Your wishlist requires Echo Tome changes, but Auto is OFF. Enable Auto to configure them"
     " before you level past 1?", (), None),
    ("automation.popup.tome_progress", "template",
     "Configuring Echo Tomes: {done} / {total} ({percent}%) \u2014 Please wait before leveling "
     "up...", (("done", "count"), ("total", "count"), ("percent", "count"),), 2048),
    ("automation.popup.tome_stalled", "template",
     "Echo Tomes: {done} of {total} confirmed. Remaining tomes are unconfirmed or unreadable \u2014"
     " Nexus will not send another automatic change.", (("done", "count"), ("total", "count"),), 2048),
    ("automation.popup.tome_done", "template",
     "Echo Tomes configured ({done} / {total})! You may now level up.", (("done", "count"), ("total", "count"),), 2048),
    ("automation.button.tome_ok", "text",
     "OK", (), None),
    ("automation.button.tome_hide", "text",
     "Hide", (), None),
    ("orb.runtime.auto_wait_offer", "text",
     "Waiting for the Orb offer.", (), None),
    ("orb.runtime.auto_wait_redrawn_offer", "text",
     "Waiting for the redrawn Orb offer.", (), None),
    ("orb.runtime.auto_wait_chosen_echo", "text",
     "Waiting for the chosen Echo.", (), None),
    ("orb.runtime.auto_no_answer", "block",
     "Nexus did not see an answer to the earlier Orb request. Nothing is repeated; Stop ends "
     "automation.", (), None),
    ("orb.runtime.auto_stopped", "text",
     "Stopped. No further Orb action will be sent.", (), None),
    ("orb.runtime.auto_orb_spent", "text",
     "One Orb spent; waiting for its offer.", (), None),
    ("orb.runtime.auto_offer_redrawn", "text",
     "Orb offer redrawn; waiting for the new offer.", (), None),
    ("orb.runtime.auto_echo_chosen", "text",
     "Needed Echo chosen; waiting for the result.", (), None),
    ("orb.runtime.auto_paused_resume_first", "text",
     "Nexus is paused for this session. Resume Nexus first.", (), None),
    ("orb.runtime.auto_paused_no_action", "text",
     "Nexus is paused for this session. No Orb action is sent.", (), None),
    ("orb.runtime.auto_wait_after_loading", "text",
     "Waiting after loading.", (), None),
    ("orb.runtime.auto_choice_left_to_you", "text",
     "An Echo choice is open. Nexus leaves it to you and spends no Orb while it is open.", (), None),
    ("orb.runtime.auto_wait_pending_action", "text",
     "Waiting for the game's pending action.", (), None),
    ("orb.runtime.auto_loadout_changed", "text",
     "The active loadout changed. Orb automation ended.", (), None),
    ("orb.runtime.auto_pick_refused_offer", "text",
     "The game did not take the chosen Echo. The offer is left to you.", (), None),
    ("orb.runtime.auto_pick_refused_choice", "text",
     "The game did not take the chosen Echo. The Echo choice is left to you.", (), None),
    ("orb.runtime.auto_no_orbs_to_redraw", "text",
     "No Orbs left to redraw. The Orb offer is left to you.", (), None),
    ("orb.runtime.auto_no_redraw_on_client", "text",
     "This game client offers no Orb redraw. The Orb offer is left to you.", (), None),
    ("orb.runtime.auto_redraw_not_allowed", "text",
     "The game does not allow an Orb redraw now. The Orb offer is left to you.", (), None),
    ("orb.adapter.choice_memory_card", "text",
     "The Orb offer shows a memory card. Nexus leaves that choice to you; no choice was sent.", (), None),
    ("orb.adapter.client_spec_draw", "block",
     "The game's Echo choice data reports a specialization draw, which is not an Orb choice. "
     "No Orb or choice was sent. Use the game's own Orb and choice windows.", (), None),
    ("orb.adapter.redraw_call_failed", "text",
     "The redraw call failed; its outcome is unknown. No repeat will be sent.", (), None),
    ("orb.runtime.auto_unavailable", "text",
     "Orb mode is unavailable.", (), None),
    ("orb.runtime.auto_ownership_lost", "text",
     "Orb ownership was lost.", (), None),
    ("orb.runtime.auto_assign_wishlist_first", "text",
     "Assign a resolved Wishlist to the active loadout first.", (), None),
    ("orb.runtime.auto_request_refused", "text",
     "The game refused the Orb request.", (), None),
    ("orb.runtime.auto_request_refused_unsent", "text",
     "The game refused the Orb request. Nothing was sent.", (), None),
    ("orb.runtime.auto_request_unknown", "text",
     "The last Orb request has an unknown outcome. Nothing is repeated.", (), None),
    ("orb.runtime.auto_state_unreadable", "text",
     "The current Orb state cannot be read.", (), None),
    ("orb.adapter.choice_not_three_cards", "text",
     "The Orb offer is not a complete three-card choice. No choice was sent.", (), None),
    ("orb.adapter.spend_choice_open", "text",
     "An Echo choice is open. No Orb was spent.", (), None),
    ("orb.adapter.client_unreadable", "text",
     "The game's Echo choice state cannot be read. No Orb or choice was sent.", (), None),
    ("orb.adapter.redraw_state_check_failed", "text",
     "The Orb state check failed. No redraw was sent.", (), None),
    ("automation.status.random_roll_idle_level1", "text",
     "Auto-pick by rarity: idle at level 1 (no level-up offer yet; no tome setup)", (), None),
    ("automation.status.random_roll_stopped_level80", "text",
     "Auto-pick by rarity: stopped at level 80 (it picks only at levels 2-79; no save or search)", (), None),
    ("automation.status.random_roll_stopped_level80_sent", "block",
     "Auto-pick by rarity: stopped at level 80; the Echo selection already sent still waits for its "
     "result (nothing is resent)", (), None),
    ("automation.status.level_unknown", "text",
     "the character level is unknown", (), None),
    ("automation.status.save_unavailable", "text",
     "Automatic saving is not available with this game client -- finished run not saved", (), None),
    ("automation.chat.save_unavailable", "block",
     "Automatic saving is not available with this game client. This finished run was not saved"
     " and Nexus will not keep retrying; your Saved Builds are unchanged.", (), None),
    ("automation.reason.random_roll_highest_rarity", "text",
     "Auto-pick by rarity: highest-rarity offer (first current offer on a tie)", (), None),
    ("automation.reason.random_roll_not_clean_board", "text",
     "Auto-pick by rarity: the offer is not a clean three-card board; pick manually", (), None),
    ("automation.reason.random_roll_two_rarities", "text",
     "Auto-pick by rarity: one Echo is offered at two rarities", (), None),
    ("automation.reason.random_roll_rarity_unknown", "text",
     "Auto-pick by rarity: the rarity of an offer is unknown; pick manually", (), None),
    ("automation.reason.random_roll_wait_pending_pick_count", "text",
     "Auto-pick by rarity: waiting for pending-pick count", (), None),
    ("automation.reason.random_roll_wait_three_card_board", "text",
     "Auto-pick by rarity: waiting for three-card board", (), None),
    ("automation.reason.random_roll_wait_action_confirmation", "text",
     "Auto-pick by rarity: waiting for action confirmation", (), None),
    ("automation.reason.random_roll_wait_pick_window", "text",
     "Auto-pick by rarity: waiting for the game's own pick window to pass", (), None),
    ("automation.reason.random_roll_orb_active_or_unknown", "text",
     "Auto-pick by rarity: Orb state active or unknown", (), None),
    ("automation.reason.random_roll_wait_owned_sync", "text",
     "Auto-pick by rarity waits: owned Echoes not synchronized", (), None),
    ("automation.reason.random_roll_wait_unassigned", "text",
     "Auto-pick by rarity waits: no Wishlist is not positively known (unassigned)", (), None),
    ("automation.reason.random_roll_wait_loading", "text",
     "Auto-pick by rarity waits: no Wishlist is not positively known (loading)", (), None),
    ("automation.reason.random_roll_wait_restoring", "text",
     "Auto-pick by rarity waits: no Wishlist is not positively known (restoring)", (), None),
    ("automation.reason.random_roll_wait_unavailable", "text",
     "Auto-pick by rarity waits: no Wishlist is not positively known (unavailable)", (), None),
    ("automation.reason.assign_wishlist", "text",
     "assign a Wishlist", (), None),
    ("automation.reason.wait_locked_echo_state", "text",
     "waiting for locked Echo state", (), None),
    ("automation.reason.wait_action_confirmation", "text",
     "waiting for action confirmation", (), None),
    ("automation.reason.wait_pick_window", "text",
     "waiting for the game's own pick window to pass", (), None),
    ("automation.reason.souvenir_reveal", "text",
     "Give up the unneeded souvenir and reveal three Echoes (EchoWeaver)", (), None),
    ("automation.reason.souvenir_reveal_sent", "text",
     "souvenir given up; waiting for the three revealed Echoes", (), None),
    ("automation.reason.souvenir_player_choice", "text",
     "souvenir: take it or draw three random Echoes; the choice is left to the player", (), None),
    ("automation.reason.auto_off", "text",
     "Auto is OFF: no rechecks and no automatic actions", (), None),
    ("automation.reason.nothing_holds", "text",
     "nothing known here holds it", (), None),
    ("automation.reason.game_action_pending", "text",
     "the game shows an Echo action or selection pending; Nexus sends no Echo action until it "
     "clears", (), None),
    ("automation.reason.hold_manual_mode", "text",
     "manual mode", (), None),
    ("automation.reason.hold_loading_screen", "text",
     "loading screen (waiting for world entry)", (), None),
    ("automation.reason.hold_settling", "text",
     "settling after world entry", (), None),
    ("automation.reason.hold_user_acting", "text",
     "user acting", (), None),
    ("automation.reason.hold_client_auto_accept", "text",
     "client auto-accept re-enabled", (), None),
    ("automation.reason.hold_other_addon", "text",
     "Another Echo automation addon is loaded -- disable it", (), None),
    ("automation.value.action_take", "text",
     "take", (), None),
    ("automation.value.action_banish", "text",
     "banish", (), None),
    ("automation.value.action_freeze", "text",
     "freeze", (), None),
    ("automation.value.action_reroll", "text",
     "reroll", (), None),
    ("automation.value.action_reveal", "text",
     "reveal", (), None),
    ("automation.value.intent_submitted", "text",
     "submitted", (), None),
    ("automation.value.intent_uncertain", "text",
     "uncertain", (), None),
    ("automation.value.intent_expired", "text",
     "expired", (), None),
    ("automation.value.intent_rejected", "text",
     "rejected", (), None),
    ("automation.value.no_improvement_farther", "text",
     "this run finished farther from the wishlist than your saved snapshot", (), None),
    ("automation.value.no_improvement_no_exact_gain", "text",
     "no exact gain (wishlist +0, filler +0)", (), None),
    ("automation.status.action_wait", "template",
     "{state} {action}", (("state", "text"), ("action", "text"),), 2048),
    ("automation.reason.action_result_wait", "template",
     "waiting for the result of the automatic {action} ({state})", (("action", "text"), ("state", "text"),), 2048),
    ("automation.reason.action_refused", "template",
     "the game refused the last automatic {action} on this choice; waiting for a new choice", (("action", "text"),), 2048),
    ("automation.reason.world_pending", "template",
     "no confirmed result for {action} sent before the loading screen -- turn Auto off and on "
     "to continue", (("action", "text"),), 2048),
    ("automation.status.loadout_empty", "template",
     "Loadout {slot} is empty. A Wishlist can be assigned once it holds Echoes.", (("slot", "count"),), 2048),
    ("automation.status.loadout_unassigned", "template",
     "Loadout {slot} has no wishlist association. Set it in the Echo Journal.", (("slot", "count"),), 2048),
    ("editor.reason.that_saved_build_changed_or_could_not_be_read", "block",
     "That Saved Build changed or could not be read after you chose it. Nothing was assigned. "
     "Open the Wishlist list and choose again.", (), None),
    ("editor.reason.wishlist_changed_refresh_and_try_again", "text",
     "wishlist changed; refresh and try again", (), None),
    ("editor.reason.wishlist_identity_is_ambiguous_refresh", "text",
     "wishlist identity is ambiguous; refresh and try again", (), None),
    ("editor.notify.server_slot_refused_entries", "template",
     "Not saved: server Wishlist slot {slot} refuses some Echoes. The Nexus editor shows only "
     "its wanted Echoes and cannot keep those refusals, so saving it from Nexus would remove "
     "those refusals. Nothing was uploaded or assigned, and your edits are kept. Change this "
     "Wishlist in the game's Echo Journal instead.", (("slot", "text"),), 2048),
    ("editor.notify.apply_refused_entries", "block",
     "this server Wishlist refuses some Echoes, and saving it from Nexus would remove those "
     "refusals; nothing was saved -- change it in the game's Echo Journal instead", (), None),
    ("editor.notify.note_saved_format_read_only", "template",
     "saved data format {number} is kept unchanged and read-only", (("number", "count"),), 2048),
    ("editor.notify.note_saved_format_invalid", "block",
     "the saved data format marker is not valid, so saved data is kept unchanged and read-only", (), None),
    ("editor.value.write_reason_saved_format", "text",
     "saved-format", (), None),
    ("editor.value.write_reason_database", "text",
     "database", (), None),
    ("editor.value.write_reason_identity", "text",
     "identity", (), None),
    ("editor.value.write_reason_lifecycle", "text",
     "lifecycle", (), None),
    ("editor.value.write_reason_migration_marker", "text",
     "migration-marker", (), None),
    ("editor.value.write_reason_container", "text",
     "container", (), None),
    ("editor.value.write_reason_row", "text",
     "row", (), None),
)
# 2026-12-14 (Settings in four sections): the read-only "Now" box heading and the two new section
# names of the Nexus Options window (ui/SettingsWindow.lua): an independent oracle restated from the
# accepted design. Same row shape as SLICE_BC_NEW_ROWS; all three are plain text. They are the 3 before the 8 Orb
# declarations, English entries and context rows, in this order, after the 106 of
# REACHABLE_ENGLISH_NEW_ROWS.
SETTINGS_SECTIONS_NEW_ROWS = (
    ("settings.label.now", "text", "Now", (), None),
    ("settings.label.section_look", "text", "Look & display", (), None),
    ("settings.label.section_sharing", "text", "Sharing & notices", (), None),
)

# Orb prerequisites and history scope, in their appended order.
ORB_START_NEEDS_NEW_ROWS = (
    ("orb.heading.start_needs", "text",
     "Start needs", (), None),
    ("orb.label.need_wishlist", "text",
     "A ready Wishlist assigned to the active Saved Build", (), None),
    ("orb.label.need_orb", "text",
     "At least 1 confirmed Orb", (), None),
    ("orb.label.need_source", "text",
     "At least 1 safe surplus copy", (), None),
    ("orb.status.need_met", "text",
     "Met", (), None),
    ("orb.status.need_missing", "text",
     "Missing", (), None),
    ("orb.status.need_source_waits", "text",
     "Not checked yet: this is checked once a ready Wishlist is assigned.", (), None),
    ("orb.body.history_scope", "block",
     "This page lists recorded Orb operations of the current run and the one before it. For a run started with Start, the Run controls page and the Mini panel show its state and how it ended.", (), None),
)

# 2026-12-14 (Community Builds on request): the 7 meanings of the saved choice to load the other
# players' builds only when asked: the Load action and the "Not loaded" title of the shared-view
# startup window (ui/CommunityBuilds.lua), its state sentence, body and saved-build count
# (ui/LoadingStatus.lua) and the Options row with its note (ui/SettingsWindow.lua). An independent
# oracle restated from the reviewed English. Same row shape as SLICE_BC_NEW_ROWS; the one template is
# a lines = true template with a "text" slot (a whole number formatted by code). They are the LAST 7
# declarations, English entries and context rows, in this order, after the 8 of
# ORB_START_NEEDS_NEW_ROWS.
COMMUNITY_ON_REQUEST_NEW_ROWS = (
    ("library.button.startup_load_community", "text", "Load Community Builds", (), None),
    ("library.status.startup_not_loaded", "text", "Not loaded", (), None),
    ("loading.status.community_not_loaded", "text", "Community Builds are not loaded", (), None),
    ("loading.body.community_on_request", "block",
     "Your own builds, Wishlists, Auto and Orbs work as usual. Saved Community Builds stay on disk"
     " until you load them.", (), None),
    ("loading.status.community_held_count", "template", "Saved builds not loaded: {count}",
     (("count", "text"),), 2048),
    ("settings.label.community_on_request", "text", "Load Community Builds only when I ask", (), None),
    ("settings.note.community_on_request", "block",
     "Other players' builds are not read at login: the Build Library and Leaderboard load only when"
     " you ask for them there. Your saved builds are kept and your own DPS records are still saved."
     " Applies from the next login or /reload.", (), None),
)
# 2026-12-15 (recent Library list): the 4 meanings of the Build Library's older-builds chip
# (ui/CommunityRenderer.lua): its offer with the count of older builds the recent list leaves out,
# its label once they are shown, its statement that a search includes them, and its hover. An
# independent oracle restated from the reviewed English; same row shape as
# COMMUNITY_ON_REQUEST_NEW_ROWS, the one template a lines = true template with a "text" slot (a
# whole number formatted by code). They are 4 consecutive declarations, English entries and
# context rows, in this order, after the 7 of COMMUNITY_ON_REQUEST_NEW_ROWS and before the 16 of
# REFERENCE_SHORT_NEW_ROWS.
RECENT_LIBRARY_NEW_ROWS = (
    ("library.button.show_older_builds", "template", "Show older builds: {count}",
     (("count", "text"),), 2048),
    ("library.label.older_builds_shown", "text", "Older builds shown", (), None),
    ("library.label.search_includes_older", "text", "Search includes older builds", (), None),
    ("library.tooltip.recent_list", "block",
     "This list starts with your own builds, builds shared or updated in the last 30 days and the"
     " ten best ranked older builds of each class. Older builds are kept: you can show them here,"
     " and a search always includes them.", (), None),
)
# 2026-12-15 (Reference short topics): the 16 meanings the Reference window's short topics add
# (ui/Help.lua): the list label, the label before a topic's action, Show details / Hide details,
# the five short questions with their answers, the Orbs topic's Stop line and the Sync manual's
# on-request paragraph. An independent oracle restated from the approved English. Same row shape
# as COMMUNITY_ON_REQUEST_NEW_ROWS; none is a template. They are 16 consecutive declarations,
# English entries and context rows, in this order, before the 1 of SHARE_MINIMUM_NEW_ROWS.
REFERENCE_SHORT_NEW_ROWS = (
    ("help.label.reference_group", "text",
     "Reference", (), None),
    ("help.label.in_game", "text",
     "In the game", (), None),
    ("help.button.details_show", "text",
     "Show details", (), None),
    ("help.button.details_hide", "text",
     "Hide details", (), None),
    ("help.label.short_faq_next_question", "text",
     "What do I do next?", (), None),
    ("help.body.short_faq_next_answer", "block",
     "Set up Nexus if you haven't yet: the guide takes you through choosing a Wishlist and the Saved Build that follows it. Otherwise, follow the step the Nexus panel shows.", (), None),
    ("help.label.short_faq_assign_question", "text",
     "How do I assign a Wishlist to a Saved Build?", (), None),
    ("help.body.short_faq_assign_answer", "block",
     "Save the Wishlist, then choose the Saved Build it should follow. A Saved Build that holds no Echoes cannot be assigned yet.", (), None),
    ("help.label.short_faq_auto_off_question", "text",
     "Why is Auto OFF?", (), None),
    ("help.body.short_faq_auto_off_answer", "block",
     "Auto starts OFF each session. Turn it on from the Nexus panel.", (), None),
    ("help.label.short_faq_sends_question", "text",
     "What does Nexus send to other players?", (), None),
    ("help.body.short_faq_sends_answer", "block",
     "Sync on Automatic (not Auto): login requests, replies, and best DPS with its Echoes. A first best on a previously unshared loadout stays local until both bests are on it or you share it. Off sends nothing. With Load Community Builds only when I ask on, no requests before loading.", (), None),
    ("help.label.short_faq_orb_start_question", "text",
     "Why can't I start an Orb run?", (), None),
    ("help.body.short_faq_orb_start_answer", "block",
     "Assign a Wishlist to the active Saved Build. You'll also need an Orb and a spare Echo that can be replaced.", (), None),
    ("help.body.topic_orbs_stop", "text",
     "Press Stop to end a run. Closing the window doesn't stop it.", (), None),
    ("help.body.sharing_sync_on_request", "block",
     "With Load Community Builds only when I ask on, logging in joins no channel and sends nothing. Loading Community Builds turns on the requests that discover other players' builds. Confirming a Share can join the channel and send your listing even while Community Builds are not loaded.", (), None),
)
# 2026-12-15 (Share minimum): the refusal text of a Share whose loadout has 30 or fewer ordinary Echo
# copies (core/CommunityController.lua REASON_KEYS). An independent oracle restated from the reviewed
# English. Same row shape as COMMUNITY_ON_REQUEST_NEW_ROWS. It is the LAST declaration, English entry
# and context row.
SHARE_MINIMUM_NEW_ROWS = (
    ("library.error.share_min_echoes", "text", "a build needs at least 31 Echoes to be shared", (), None),
)
# 2026-12-16 (Per-Echo or-better matching): 7 meanings for the per-Echo Exact / Or better button
# in the Wishlist editor and the local-only export/share notices.
OR_BETTER_NEW_ROWS = (
    ("editor.button.match_exact", "text", "Exact", (), None),
    ("editor.button.match_or_better", "text", "Or better", (), None),
    ("editor.tooltip.or_better_heading", "text", "Rarity matching", (), None),
    ("editor.tooltip.or_better_common_body", "text",
     "Exact matches only Common. Or better accepts Common, Uncommon, or Rare of this Echo. Local to this character; not included in exported or shared builds.", (), None),
    ("editor.tooltip.or_better_uncommon_body", "text",
     "Exact matches only Uncommon. Or better accepts Uncommon or Rare of this Echo. Local to this character; not included in exported or shared builds.", (), None),
    ("wishlist.status.export_or_better_omitted", "text",
     "Local 'or better' choices are not included in exported codes; imported copies use exact rarities", (), None),
    ("library.status.share_or_better_omitted", "text",
     "Local 'or better' choices are not included when sharing; shared builds use exact rarities.", (), None),
)
# 2026-12-20 (Or better save lines): the 3 Wishlist editor save lines that say what became of the
# per-Echo Or better choices of a save (session-only saved data; not stored; kept on the assignment
# only). Each is a one-line template with the planned-copies count.
OR_BETTER_SAVE_NEW_ROWS = (
    ("editor.notify.saved_session_only_or_better", "template",
     "Wishlist saved ({count}/79 rolled copies planned; planned locked targets are saved separately). "
     "Saved data cannot be written right now, so its assignment, locked targets and 'Or better' choices "
     "on this character last this session only.", (("count", "count"),), 2048),
    ("editor.notify.saved_or_better_not_stored", "template",
     "Wishlist saved ({count}/79 rolled copies planned; planned locked targets are saved separately). "
     "The 'Or better' choices of this save could not be stored on this character; reopening this "
     "Wishlist uses the earlier ones, or exact rarities if there were none.", (("count", "count"),), 2048),
    ("editor.notify.saved_or_better_assignment_only", "template",
     "Wishlist saved ({count}/79 rolled copies planned; planned locked targets are saved separately). "
     "The 'Or better' choices of this save stay with this assignment, but could not be stored with the "
     "Wishlist itself; once it is no longer assigned here, reopening it uses the earlier ones, or exact "
     "rarities if there were none.", (("count", "count"),), 2048),
)
# 2026-12-22 (support copy): the Copy folder path button of the Support report window, its note, and
# the note of the longer private copy shown when no report file could be prepared.
SUPPORT_COPY_NEW_ROWS = (
    ("support.button.copy_folder_path", "text", "Copy folder path", (), None),
    ("support.status.copy_folder_note", "block",
     "Folder path selected: press Ctrl+C (if it is not selected, click in it and press Ctrl+A first). In "
     "Windows press Win+R, then Ctrl+V and Enter, and search there for NexusSupport.lua. Manual installs: "
     "open WTF\\Account in the game folder.", (), None),
    ("support.status.private_copy_note", "template",
     "No file was prepared. This longer copy is private: press Ctrl+C (if it is not selected, click in it "
     "and press Ctrl+A first) and send it privately, not in a public channel. {bytes} bytes.", (("bytes", "text"),), 800),
    ("support.button.view_diagnostic_logs", "text", "View diagnostic logs", (), None),
)
# 2026-12-24 (free-pick credit): the end reason of an Orb run whose accepted free pick the game's list
# does not show.
ORB_FREE_PICK_NEW_ROWS = (
    ("orb.runtime.auto_free_pick_not_listed", "block",
     "The game accepted an Echo picked from a free draw, but its list does not show that copy. The run "
     "ended without spending more Orbs on it; Start can search for it again.", (), None),
)
# v33 slice A: the 18 meanings that are declared and in English at exact 35
# but have no KEY_CONTEXT.json row (CONTEXT_SHAPE.json legacyMissingKeys).
# Independent oracle of their declarations, restated from the reviewed block
# of core/Localization.lua at ea812b41 (lines 414-416, 1238-1240, 1271-1273,
# 2426-2427, 2467, 2495, 2789, 4077, 4117, 4166-4167): kind, then for a
# template its (field, slot type) pairs in declared order and result limit.
SLICE_A_LEGACY_ROWS = (
    ("command.chat.reference_random_roll", "template",
     (("command", "text"), ("rule", "text"), ("limits", "text")), 720),
    ("command.chat.reference_random_roll_limits", "text", (), None),
    ("command.chat.reference_random_roll_rule", "text", (), None),
    ("readout.body.scope_random_roll", "template",
     (("value", "text"), ("rule", "text"), ("limits", "text"), ("command", "text")), 816),
    ("readout.body.scope_random_roll_limits", "text", (), None),
    ("readout.body.scope_random_roll_rule", "text", (), None),
    ("readout.menu.random_roll", "template",
     (("value", "text"), ("rule", "text"), ("limits", "text")), 657),
    ("readout.menu.random_roll_limits", "text", (), None),
    ("readout.menu.random_roll_rule", "text", (), None),
    ("panel.button.hub_builds", "text", (), None),
    ("panel.button.hub_wishlist", "text", (), None),
    ("panel.heading.your_offers", "text", (), None),
    ("panel.label.offer_wrong_quality", "text", (), None),
    ("panel.value.wishlist_rarity_mode", "template", (("state", "text"),), 256),
    ("editor.button.rarity_mode", "text", (), None),
    ("editor.chat.manage_restored_from_first_run", "template",
     (("name", "text"), ("slot", "text"), ("state", "text")), 2048),
    ("editor.menu.rarity_mode", "text", (), None),
    ("editor.menu.rarity_mode_state", "template", (("state", "text"),), 256),
)


def full_context_rows():
    """The KEY_CONTEXT.json rows of the current source, in order; the dated
    28 must be first."""
    rows = json.loads((ROOT / INPUTS[2]).read_text(encoding="utf-8"))["keys"]
    if [row["key"] for row in rows[:len(CURRENT_KEYS)]] != list(CURRENT_KEYS) \
            or len(rows) != CURRENT_FULL_UI_KEYS:
        raise AssertionError("the context rows are not the dated 28 then the full catalog")
    return rows


def full_keys():
    return [row["key"] for row in full_context_rows()]


def row_edit(data, key, old, new):
    """KEY_CONTEXT bytes (LF) with old replaced by new exactly once inside the
    row of key, every other byte kept."""
    anchor = b'"key": "%s",' % key.encode()
    if data.count(anchor) != 1:
        raise AssertionError("expected exactly one row %s" % key)
    start = data.index(anchor)
    end = data.index(b"\n    }", start)
    row = data[start:end]
    if row.count(old) != 1:
        raise AssertionError("expected exactly one %r in row %s" % (old, key))
    return data[:start] + row.replace(old, new) + data[end:]
EXPECTED_REGISTRY_CODES = (
    "registry-marker", "registry-structure", "registry-too-many", "registry-key",
    "registry-kind", "registry-field", "registry-placeholders", "registry-slot",
    "registry-limit", "undeclared-entry", "english-incomplete",
    "context-declaration-mismatch",
)
V1_SCOPE_LABEL = "IMPLEMENTED_DRAFT"


def load_catalog(path=CATALOG_TOOL):
    """Load tools/l10n_catalog.py from its file path without writing bytecode."""
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location("l10n_catalog_registry_under_test", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


def current_inputs():
    """The exact physical bytes of the five registry inputs."""
    return [(ROOT / relative).read_bytes() for relative in INPUTS]


def cli_process(*args):
    """The command line as a real process, the repository root as its working
    directory."""
    return subprocess.run([sys.executable, "-B", str(CATALOG_TOOL), *[str(a) for a in args]],
                          capture_output=True, cwd=str(ROOT))


def cli_in_process(*args):
    """main() of the shared loaded tool (s8_catalog) in this process, with
    the exact stdout and stderr bytes it writes and its exit status. Each
    command-line class keeps one real process run that must equal it."""
    import io
    out, err = io.TextIOWrapper(io.BytesIO()), io.TextIOWrapper(io.BytesIO())
    saved = sys.stdout, sys.stderr
    sys.stdout, sys.stderr = out, err
    try:
        code = s8_catalog().main([str(arg) for arg in args])
    finally:
        sys.stdout, sys.stderr = saved
    return subprocess.CompletedProcess(args, code, out.buffer.getvalue(), err.buffer.getvalue())


def block(*items, head="local DECLARATIONS = {", tail="}", newline="\n"):
    """A synthetic core/Localization.lua around one declaration block."""
    lines = ["-- synthetic core/Localization.lua", "local L = {}", OPEN, head]
    lines += ["    " + item for item in items]
    lines += [tail, CLOSE, "return L", ""]
    return newline.join(lines).encode("utf-8")


TEXT_ITEM = '["reason.alpha"] = {kind = "text"},'
CHARGE_ITEM = ('["readout.charge_counts"] = {fields = {"banish", "reroll", "freeze"},'
               ' kind = "format", slot = "count", resultLimit = 254},')


def replace_once(data, old, new):
    if data.count(old) != 1:
        raise AssertionError("expected exactly one %r" % old)
    return data.replace(old, new)


OPTIONS_LINE = b'    ["panel.button.options"] = "Options",'


def representations(data):
    """The canonical LF (Git blob) and the CRLF (checkout) representation of
    source bytes that are one of the two; a lone CR is refused."""
    lf = data.replace(b"\r\n", b"\n")
    if b"\r" in lf:
        raise AssertionError("lone CR")
    return {"lf": lf, "crlf": lf.replace(b"\n", b"\r\n")}


def without_line(data, line):
    """data without its one whole line equal to line, whichever line break
    (LF or CRLF) ends it; every other byte is kept. The line must occur
    exactly once, and the removal must change the bytes by that line and
    its break."""
    lines = data.split(b"\n")
    hits = [index for index, text in enumerate(lines)
            if (text[:-1] if text.endswith(b"\r") else text) == line]
    if len(hits) != 1:
        raise AssertionError("expected exactly one line %r, found %d" % (line, len(hits)))
    del lines[hits[0]]
    result = b"\n".join(lines)
    if result == data or len(data) - len(result) not in (len(line) + 1, len(line) + 2):
        raise AssertionError("the line was not removed exactly once")
    return result


# S6 (Refs #147): opt-in static diagnostics. Synthetic inputs are built in
# memory from the real bytes; the synthetic retired and never-known keys
# below exist only here, never in a shipped input.
RETIRED = "reason.retired_example"
NEVER_KNOWN = "reason.never_known"
EXPECTED_DIAGNOSTIC_CODES = ("retired-structure", "retired-key", "retired-duplicate",
                             "retired-order", "retired-active")
FIRST_PACK_TEXT = b"[\"reason.save_in_progress\"] = \"L'enregistrement"
FRENCH_CHARGE = b'"Ban:{banish} Rel:{reroll} Gel:{freeze}"'


def add_entries(packs, pack_id, *lines):
    """packs with lines inserted as the first entries of pack_id, in the line
    break of the source."""
    newline = b"\r\n" if b"\r\n" in packs else b"\n"
    pattern = re.compile(rb"(\n    " + pack_id.encode() + rb" = \{\r?\n        name = "
                         rb"\"[^\"\r\n]*\",\r?\n        entries = \{)")
    if len(pattern.findall(packs)) != 1:
        raise AssertionError("expected exactly one pack %s" % pack_id)
    added = b"".join(newline + b"            " + line for line in lines)
    return pattern.sub(lambda match: match.group(1) + added, packs, count=1)


def with_retired(context, keys):
    """KEY_CONTEXT bytes with retiredKeys.keys replaced (None removes the
    whole member)."""
    document = json.loads(context.decode("utf-8"))
    if keys is None:
        del document["retiredKeys"]
    else:
        document["retiredKeys"]["keys"] = keys
    return json.dumps(document, ensure_ascii=False, indent=2).encode("utf-8")


def with_declaration(release, product_id, key, text, decision="translated"):
    """RELEASE_LANGUAGES bytes with one synthetic, structurally qualified
    entry-review declaration. It is not language or rights evidence."""
    document = json.loads(release.decode("utf-8"))
    document["entryReview"]["declarations"].append({
        "productId": product_id, "key": key,
        "translatedTextSha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
        "reviewer": "Synthetic Fixture Reviewer", "decision": decision,
        "evidenceReference": "https://example.invalid/synthetic", "status": "declared"})
    return json.dumps(document, ensure_ascii=False, indent=2).encode("utf-8")


def multi_error_inputs(inputs):
    """D1: one structurally valid catalog whose frFR pack has two invalid
    active entries, a known retired entry and a never-known orphan, and whose
    deDE pack has a malformed key."""
    english, packs, context, release, localization = inputs
    packs = replace_once(packs, FIRST_PACK_TEXT, FIRST_PACK_TEXT + b"|")
    packs = replace_once(packs, FRENCH_CHARGE, b'"Ban:{banish} Rel:{reroll}"')
    packs = add_entries(packs, "frFR", b'["%s"] = "Retired text",' % RETIRED.encode(),
                        b'["%s"] = "Unknown text",' % NEVER_KNOWN.encode())
    packs = add_entries(packs, "deDE", b'["Bad Key"] = "Schlecht",')
    return [english, packs, with_retired(context, [RETIRED]), release, localization]


# S7 (Refs #147): per-pack provenance metadata and the opt-in provenance
# receipt. The real records hold UNKNOWN facts; every DECLARED record below is
# a synthetic in-memory edit of the real bytes and is not rights, authorship
# or drafting-history evidence. No URL is fetched.
OPTIONAL_IDS = ("frFR", "deDE", "esES", "plPL", "ptBR", "ruRU")
FACTS = ("authorship", "attribution", "rightsStatement", "importedCorpus")
BASIS = "exact-supplied-english-bytes"
EXPECTED_PROVENANCE_CODES = (
    "provenance-contract", "provenance-structure", "provenance-field",
    "provenance-unknown-product", "provenance-duplicate-product", "provenance-missing-product",
    "provenance-status", "provenance-reason", "provenance-value", "provenance-reference",
    "provenance-basis", "provenance-hash-format", "provenance-stale",
)
# The historical document-level declarations of the accepted predecessor
# 83417bc, kept verbatim; they never fill a per-pack fact.
HISTORICAL_LINEAGE = {
    "kind": "independently_drafted_nexus_presentation_text",
    "newHumanRightsAttestation": "none",
    "importedCorpus": "none",
    "excludedSources": ["another addon's translation corpus", "game client text",
                        "player or private client content"],
}
HISTORICAL_PACK_REVIEW = (
    "data/LocalizationPacks.lua states that the pack wording was drafted and has had a "
    "technical review only, and that no competent human reviewer of each language has "
    "accepted it. No reviewer identity or date is recorded, so no review record is entered "
    "here.")
SYNTHETIC_REFERENCE = "https://example.invalid/synthetic-provenance"


def fact_pattern(product_id, fact):
    """The one-line fact object of one provenance record in the release bytes."""
    return re.compile(rb'("productId": "' + product_id.encode() + rb'",'
                      rb'(?:\r?\n {8}"[A-Za-z]+": \{[^{}\r\n]*\},)*?\r?\n {8}"'
                      + fact.encode() + rb'": )(\{[^{}\r\n]*\})(,?)')


def with_fact(release, product_id, fact, value):
    """release with only the fact object of one record replaced by the JSON of
    value; every other byte is kept."""
    pattern = fact_pattern(product_id, fact)
    found = list(pattern.finditer(release))
    if len(found) != 1:
        raise AssertionError("expected exactly one %s.%s" % (product_id, fact))
    start, end = found[0].span(2)
    text = json.dumps(value, ensure_ascii=False).encode("utf-8")
    return release[:start] + text + release[end:]


def without_fact_line(release, product_id, fact):
    """release without the whole line of one fact (not the last of a record),
    in whichever line break it uses."""
    found = list(fact_pattern(product_id, fact).finditer(release))
    if len(found) != 1 or found[0].group(3) != b",":
        raise AssertionError("expected exactly one inner %s.%s" % (product_id, fact))
    start = release.rindex(b"\n", 0, found[0].start(2))
    start -= 1 if release[start - 1:start] == b"\r" else 0
    return release[:start] + release[found[0].end(3):]


def with_record_id(release, product_id, new_id):
    """release with the productId of one provenance record replaced."""
    old = re.compile(rb'"productId": "' + product_id.encode() + rb'",(?=\r?\n {8}"englishBase")')
    if len(old.findall(release)) != 1:
        raise AssertionError("expected exactly one record %s" % product_id)
    return old.sub(b'"productId": ' + json.dumps(new_id).encode() + b",", release)


def with_provenance(release, change):
    """release re-encoded with change applied to its packProvenance member
    (structural controls only)."""
    document = json.loads(release.decode("utf-8"))
    change(document)
    return json.dumps(document, ensure_ascii=False, indent=2).encode("utf-8")


def declared_base(digest, **extra):
    record = {"status": "DECLARED", "algorithm": "SHA-256", "basis": BASIS, "sha256": digest,
              "evidenceReference": SYNTHETIC_REFERENCE}
    record.update(extra)
    return record


def declared_fact(value, **extra):
    record = {"status": "DECLARED", "value": value, "evidenceReference": SYNTHETIC_REFERENCE}
    record.update(extra)
    return record


def assert_current_provenance(test, catalog, inputs):
    """The required-CI gate on the current repository metadata: technically
    valid, every declared base still matching, every pack held. Returns the
    receipt."""
    receipt = catalog.pack_provenance_diagnostics(*inputs)
    test.assertIs(receipt["valid"], True, receipt["metadata"]["problems"])
    test.assertEqual(receipt["catalogVerdict"], {"result": "valid"})
    test.assertEqual((receipt["metadata"]["technicalValidity"], receipt["metadata"]["problems"]),
                     ("VALID", []))
    test.assertEqual([row["productId"] for row in receipt["packs"]], list(OPTIONAL_IDS))
    test.assertEqual(receipt["baseRelations"]["STALE"], 0)
    for row in receipt["packs"]:
        test.assertIn(row["englishBase"]["relation"], ("UNKNOWN", "MATCHED"))
        test.assertEqual((row["attestedFacts"], row["supportEligibility"]),
                         ("NOT_ESTABLISHED", "HELD"))
    test.assertEqual((receipt["attestedFacts"], receipt["supportEligibility"]),
                     ("NOT_ESTABLISHED", "HELD"))
    test.assertIs(receipt["completeness"]["established"], False)
    return receipt


# S8 (Refs #147): static consumer binding. The gate reads the real registry
# inputs, both TOCs and every Lua file they load; every mutant below is an
# in-memory edit of those real bytes and is never written to the checkout.
CONSUMER_TOCS = ("Nexus.toc", "companion/NexusSupport/NexusSupport.toc")
MAPPED_KEYS = CURRENT_KEYS[:5]
DIRECT_KEYS = CURRENT_KEYS[5:]
HUD_FAMILY = "Main panel (HUD)"
DISPATCHER = "Nexus.UserText.Message"
EXPECTED_CONSUMER_CODES = (
    "consumer-input-structure", "consumer-path", "consumer-duplicate-path",
    "consumer-hash-mismatch", "consumer-length-mismatch", "consumer-toc-required",
    "consumer-toc-unknown", "consumer-toc-not-utf8", "consumer-toc-entry", "consumer-toc-duplicate",
    "consumer-source-missing", "consumer-source-unlisted", "consumer-registry-unloaded",
    "consumer-registry-order", "consumer-registry-conflict",
)
EXPECTED_BINDING_PROBLEM_CODES = (
    "binding-unparsed", "binding-unbound", "binding-orphan", "binding-kind",
    "binding-unresolved", "binding-mutation",
)
PANEL, READOUT, USER_TEXT = "ui/Panel.lua", "ui/Readout.lua", "core/UserText.lua"
# LocalizedReason's consumer call and the two lines after it, the one place in
# core/UserText.lua that holds them (Say and SeamReason share its first line).
LOCALIZED_REASON_CALL = (b'local text,source=localization.Text(key,englishPack)\n'
                         b'        if type(text)=="string" and text~="" then\n'
                         b'            if source=="unavailable" then return text.." "..T.Details(code) end')
PROGRESS_CALL = b'progressLabel:SetText((Nexus.Localization.Text("panel.heading.progress")))'
# The progress label loses its only consumer. A long comment, a string
# holding the call text, an unrelated object with a Text method, a local
# Nexus with a Text method, a Has query, a data table and a closing short
# comment keep the key literal on the same line, so no line number moves.
PROGRESS_FAKE_CODE = (
    b'progressLabel:SetText("Progress")'
    b' --[[ Nexus.Localization.Text("panel.heading.progress") ]]'
    b' local fakeCall = \'Nexus.Localization.Text("panel.heading.progress")\''
    b' local Other = {Text = tostring}; Other.Text("panel.heading.progress")'
    b' do local Nexus = {Localization = {Text = tostring}}; Nexus.Localization.Text("panel.heading.progress") end'
    b' local known = Nexus.Localization.Has("panel.heading.progress")'
    b' local data = {["panel.heading.progress"] = "Progress"}')
PROGRESS_FAKE_COMMENT = b' -- Nexus.Localization.Text("panel.heading.progress")'
PROGRESS_FAKES = PROGRESS_FAKE_CODE + PROGRESS_FAKE_COMMENT


def edit(data, old, new):
    """data with its one occurrence of old replaced by new. The match runs on
    the LF form of data, and the result keeps the line breaks of data (LF or
    CRLF), so one edit serves both representations."""
    lf = data.replace(b"\r\n", b"\n")
    crlf = lf != data
    if crlf and b"\n" in data.replace(b"\r\n", b""):
        raise AssertionError("mixed line breaks")
    result = replace_once(lf, old, new)
    return result.replace(b"\n", b"\r\n") if crlf else result


def toc_listing(toc, data):
    """Independent oracle: the Lua paths one TOC loads, in order."""
    base = toc.rpartition("/")[0]
    paths = []
    for line in data.decode("utf-8", "replace").splitlines():
        entry = line.strip()
        if entry and not entry.startswith("#"):
            paths.append((base + "/" if base else "") + entry.replace("\\", "/"))
    return paths


def current_files():
    """The exact physical bytes of the five registry inputs, both TOCs and
    every Lua file the TOCs load, keyed by repository path."""
    files = {path: (ROOT / path).read_bytes() for path in INPUTS + CONSUMER_TOCS}
    for toc in CONSUMER_TOCS:
        for path in toc_listing(toc, files[toc]):
            files[path] = (ROOT / path).read_bytes()
    return files


def record(path, data):
    return {"path": path, "sha256": hashlib.sha256(data).hexdigest(),
            "byteLength": len(data), "data": data}


def binding_args(files, omit=(), extra=()):
    """The seven arguments of consumer_binding_report for files: the five
    registry inputs, a record per TOC and a record per loaded Lua file
    (except omit, plus the extra (path, bytes) records)."""
    tocs = [record(path, files[path]) for path in CONSUMER_TOCS if path in files]
    sources = [record(path, files[path]) for toc in CONSUMER_TOCS if toc in files
               for path in toc_listing(toc, files[toc]) if path in files and path not in omit]
    sources += [record(path, data) for path, data in extra]
    return [files[path] for path in INPUTS] + [tocs, sources]


def with_file(files, path, data):
    changed = dict(files)
    changed[path] = data
    return changed


def assert_current_bindings(test, catalog, args):
    """The binding assertion (every key bound, no problem) over the receipt of
    args, through the test's own report seam (the cohort view for the rule controls)."""
    report = getattr(test, "report", catalog.consumer_binding_report)
    return assert_binding_receipt(test, report(*args))


# Full visible-UI scope (Source25 continuation). C2 is
# assert_binding_receipt(full=True) over the real repository: the dated 28
# keep their pilot classes and nothing is orphaned, mismatched, unparsed or
# mutated. It no longer requires a static consumer for every declared key
# (see assert_binding_receipt): that part of the receipt is a diagnostic.
# The binder's rule controls (C3 onward) judge the dated 28, the cohort whose
# consumers, dispatch and outputs these controls were written for, on a
# real-bytes cohort substrate: the five registry inputs, both product TOCs
# (Nexus.toc keeping only the lines of the files below) and the exact bytes
# of every file a control edits or that carries a dated-28 consumer, map
# chain or output. On it the dated 28 bind exactly as on the full repository
# (the same classes, sites, outputs and single map chain) and nothing else
# is a problem except other keys left without a consumer there. cohort_view
# restricts a receipt to the dated 28 and drops only those binding-unbound
# problems of other keys; every other problem (orphan, kind, unresolved,
# mutation, unparsed) stays, so each rule control still fails for its own
# reason. The full-repository receipt itself is never judged through the view.
COHORT_SOURCES = (USER_TEXT, READOUT, PANEL, "core/Main.lua", "core/SessionPause.lua",
                  "core/WishlistController.lua", "ui/JournalTab.lua", "ui/WishlistEditor.lua")
_S8_COHORT_FILES = []


def s8_cohort_files():
    """The real-bytes cohort substrate (see above), read once (callers copy)."""
    if not _S8_COHORT_FILES:
        files = s8_files()
        wanted = set(INPUTS) | set(COHORT_SOURCES)
        toc = b"".join(line for line in files["Nexus.toc"].splitlines(True)
                       if not line.strip() or line.strip().startswith(b"#")
                       or line.strip().replace(b"\\", b"/").decode("utf-8") in wanted)
        companion = set(toc_listing(CONSUMER_TOCS[1], files[CONSUMER_TOCS[1]]))
        cohort = {path: data for path, data in files.items()
                  if path in wanted or path in CONSUMER_TOCS or path in companion}
        cohort["Nexus.toc"] = toc
        _S8_COHORT_FILES.append(cohort)
    return dict(_S8_COHORT_FILES[0])


_S8_SETTLED = []


def s8_settle_memo(catalog, files):
    """Once per test process: parse the real repository into the shared
    tool's memo (one receipt, discarded), then move every object alive now
    into the collector's permanent generation (gc.freeze). Later cyclic
    collections then skip the long-lived memoized syntax trees instead of
    rescanning millions of them; garbage made afterwards is still collected,
    and the collector's enabled state (checked by C12) is unchanged. A test
    process memory measure only: no receipt depends on it."""
    if not _S8_SETTLED:
        import gc
        catalog.consumer_binding_report(*binding_args(files))
        gc.freeze()
        _S8_SETTLED.append(True)


_S8_FULL_RECEIPT = []


def s8_full_receipt(catalog, files):
    """The receipt of the real repository (files is s8_files()), made once per test
    process for the tests that only read it; a test that adds to it works on a copy."""
    if not _S8_FULL_RECEIPT:
        _S8_FULL_RECEIPT.append(catalog.consumer_binding_report(*binding_args(files)))
    return _S8_FULL_RECEIPT[0]


def cohort_view(receipt):
    """The dated-28 view of a receipt (see above): its rows and counts for the
    dated 28 only, without the binding-unbound problems of other keys."""
    cohort = set(CURRENT_KEYS)
    view = dict(receipt)
    view["keys"] = [row for row in receipt["keys"] if row["key"] in cohort]
    view["problems"] = [problem for problem in receipt["problems"]
                        if problem["code"] != "binding-unbound" or problem.get("key") in cohort]
    view["valid"] = not view["problems"]
    counts = dict(receipt["counts"])
    rows = view["keys"]
    counts.update({
        "keys": len(rows),
        "DIRECT_LITERAL_CONSUMER": sum(1 for row in rows if row["binding"] == "DIRECT_LITERAL_CONSUMER"),
        "MAPPED_TO_CONSUMER": sum(1 for row in rows if row["binding"] == "MAPPED_TO_CONSUMER"),
        "UNBOUND": sum(1 for row in rows if row["binding"] == "UNBOUND"),
        "sites": sum(len(row["sites"]) for row in rows),
        "unprovenSites": sum(len(row["unprovenSites"]) for row in rows),
        "problems": len(view["problems"])})
    view["counts"] = counts
    return view


# The two problem codes that say only that the static analysis found no proof of a path from
# a declared key to an output: no site of the key reaches one (binding-unbound), or a map or
# dispatch shape is not one it resolves (binding-unresolved). Over the whole repository these
# are a diagnostic (see assert_binding_receipt); every other code names a broken reference.
REACHABILITY_DIAGNOSTIC_CODES = ("binding-unbound", "binding-unresolved")


def assert_binding_receipt(test, receipt, full=False):
    """The receipt of the dated 28 of the cohort view (the rule controls): every
    one of them has a genuine static consumer of the expected class, nothing is
    unresolved, orphaned or mismatched, the mapped reasons reach their exported
    dispatcher, and family declarations stay apart from binding.

    full: the receipt of the real repository (C2). The same holds for the dated
    28 there, and no problem is a broken reference: an unparsed loaded file, a
    key no declaration knows, a key asked for as the other kind, or a mutation
    of the seam. That every one of the declared keys has a proved path to an
    output is NOT asserted (it was, until Dec 2026, and never held: the
    analysis proves a path for about a fifth of them and cannot follow a text
    through a table, a list, another file or a phrase book). The keys it leaves
    unbound and the shapes it does not resolve stay in the receipt as a
    diagnostic; what is shown is checked where it is shown, by the
    rendered-output regressions of tools/tests/test_l10n_consumer_witness.py
    and the fixtures they run. The receipt must still say so itself: it is
    valid only without a problem, and its counts are those of its lists."""
    rows = {row["key"]: row for row in receipt["keys"]}
    expected = dict.fromkeys(MAPPED_KEYS, "MAPPED_TO_CONSUMER")
    expected.update(dict.fromkeys(DIRECT_KEYS, "DIRECT_LITERAL_CONSUMER"))
    if full:
        test.assertEqual([problem for problem in receipt["problems"]
                          if problem["code"] not in REACHABILITY_DIAGNOSTIC_CODES], [])
        test.assertIs(receipt["valid"], not receipt["problems"])
        unbound = [problem["key"] for problem in receipt["problems"]
                   if problem["code"] == "binding-unbound"]
        test.assertEqual(unbound, [row["key"] for row in receipt["keys"]
                                   if row["binding"] == "UNBOUND"])
        test.assertEqual((receipt["counts"]["UNBOUND"], receipt["counts"]["problems"]),
                         (len(unbound), len(receipt["problems"])))
        test.assertEqual([row["key"] for row in receipt["keys"]], full_keys())
        test.assertEqual({key: rows[key]["binding"] for key in CURRENT_KEYS}, expected)
    else:
        test.assertEqual(receipt["problems"], [])
        test.assertIs(receipt["valid"], True)
        test.assertEqual([row["key"] for row in receipt["keys"]], list(CURRENT_KEYS))
        test.assertEqual({key: row["binding"] for key, row in rows.items()}, expected)
        test.assertEqual((receipt["counts"]["DIRECT_LITERAL_CONSUMER"],
                          receipt["counts"]["MAPPED_TO_CONSUMER"], receipt["counts"]["UNBOUND"]),
                         (23, 5, 0))
    for key in DIRECT_KEYS:
        test.assertTrue({site["site"] for site in rows[key]["sites"]}
                        & {"direct-call", "wrapper-call"}, key)
        test.assertEqual(rows[key]["family"]["state"], "DECLARED")
        test.assertEqual([family["name"] for family in rows[key]["family"]["families"]],
                         [HUD_FAMILY])
    for key in MAPPED_KEYS:
        test.assertEqual({site["site"] for site in rows[key]["sites"]}, {"map-value"})
        test.assertEqual(rows[key]["family"], {
            "state": "UNCLASSIFIED", "families": [],
            "familySurface": ("PENDING: shared reason text; the families and surfaces "
                              "that show it are not classified")})
    # Review fix 1 (SPEC-147-S8-1): a counted site is one whose localization
    # result reaches an output, never merely a call location.
    for row in receipt["keys"]:
        for site in row["sites"]:
            test.assertTrue(site["outputs"], (row["key"], site))
    chain = map_chain(test, receipt, "LocalizedReason")
    if not full:
        # The real core/UserText.lua has exactly two map chains: the dated
        # mapped reasons and the reasons table's keys (reasonKeys, below).
        test.assertEqual(len(receipt["mapChains"]), 2)
    test.assertEqual((chain["wrapper"]["name"], chain["wrapper"]["method"],
                      chain["dispatcher"]), ("LocalizedReason", "Text", DISPATCHER))
    test.assertEqual((chain["established"], chain["wrapperReturnsResult"]), (True, True))
    test.assertTrue(chain["outputs"])
    test.assertEqual(sorted(chain["boundKeys"]), sorted(MAPPED_KEYS))
    # The second real chain: T.Message's first dispatch, guarded by the
    # parallel reasons table, through SeamReason (seam accessor wrapper).
    second = map_chain(test, receipt, "SeamReason")
    test.assertEqual((second["map"]["name"], second["map"]["path"], second["wrapper"]["method"],
                      second["dispatcher"], second["entries"]),
                     ("reasonKeys", USER_TEXT, "Text", DISPATCHER, 39))
    test.assertEqual((second["established"], second["wrapperReturnsResult"]), (True, True))
    test.assertEqual(second["shadowedEntries"], [])
    test.assertEqual(sorted(second["boundKeys"]), sorted(REASON_KEYS))
    test.assertEqual(chain_outputs(second), chain_outputs(chain))
    return receipt


def map_chain(test, receipt, wrapper):
    """The one map chain of receipt dispatched by Nexus.UserText.Message
    through this wrapper (a stable identity, never a list position)."""
    chains = [chain for chain in receipt["mapChains"]
              if chain["dispatcher"] == DISPATCHER and chain["wrapper"]["name"] == wrapper]
    test.assertEqual(len(chains), 1, wrapper)
    return chains[0]


def chain_outputs(chain):
    return {(output["path"], output["output"]) for output in chain["outputs"]}


# The 36 distinct keys the 39 entries of core/UserText.lua's reasonKeys name
# (reason.wait_echo_data three times, reason.take_needed twice).
REASON_KEYS = (
    "reason.wait_echo_data", "reason.no_wishlist_advisor", "reason.assign_wishlist_targets",
    "reason.wait_remaining_choice_count", "reason.orb_active_or_unconfirmed",
    "reason.orb_state_not_confirmed", "reason.orb_state_unreadable",
    "reason.orb_state_unexposed", "reason.orb_knownness_unreported", "reason.orb_offer_active",
    "reason.take_needed", "reason.take_available", "reason.freeze_needed_before_search",
    "reason.banish_find_targets", "reason.reroll_no_requested", "reason.reroll_none_needed",
    "reason.take_outside_wishlist", "reason.take_outside_no_search",
    "reason.complete_take_outside", "reason.freeze_one_needed",
    "reason.banish_unneeded_before_reroll", "reason.take_held_needed",
    "reason.wishlist_unusable", "reason.saved_build_invalid", "reason.library_preparing",
    "reason.record_key_unsupported", "reason.shared_data_preparing",
    "reason.removing_expired_requests", "reason.wait_send_rate",
    "reason.guaranteed_offer_marked", "reason.no_guarantee_after_activate",
    "reason.reroll_unneeded_guaranteed", "reason.few_selections_remain",
    "reason.use_shown_offer", "term.echo_availability_controls",
    "reason.safety_disablements_cleared",
)
# The twelve literal keys that T.Message returns directly through Say or SayF
# (seam accessor wrappers), in file order.
MESSAGE_KEYS = (
    "usertext.status.disabling_control", "usertext.status.enabling_control",
    "usertext.status.control_detail", "reason.choose_locked_targets",
    "reason.wait_locked_echo_list", "reason.wait_server_wishlist", "reason.draft_changed",
    "reason.not_saved_fewer_copies", "reason.not_saved_adds_excess",
    "reason.not_saved_no_gain", "reason.not_saved_coverage_lost", "reason.unknown_code",
)


_S8_CATALOG, _S8_FILES = [], []


def s8_catalog():
    """One loaded tool for every S8 class, so its parse memo is shared."""
    if not _S8_CATALOG:
        _S8_CATALOG.append(load_catalog())
    return _S8_CATALOG[0]


def s8_files():
    """The current input files, read once for every S8 class (callers copy)."""
    if not _S8_FILES:
        _S8_FILES.append(current_files())
    return dict(_S8_FILES[0])


# The V15 host label (C26 to C29) and the Spec toy module (C29): the toy
# differs between its cases only by INSTALL_MARKER.
V15_LABEL = b'\nlocal specLabel = UIParent:CreateFontString(nil, "OVERLAY")\n'
TOY_SHOW = b'DEFAULT_CHAT_FRAME:AddMessage(Nexus.UserText.Message("STORE_PENDING"))\n'
TOY_USER_TEXT = b'''Nexus = Nexus or {}
local T = {}
Nexus.UserText = T
local keys = {["STORE_PENDING"] = "reason.saved_data_reading"}
local function LocalizedReason(key, code)
    local localization = Nexus.Localization
    return localization.Text(key)
end
local function Install()
    function T.Message(value)
        local s = tostring(value or "")
        if keys[s] then return LocalizedReason(keys[s], s) end
        return s
    end
end
INSTALL_MARKER
setmetatable(T, {__index = function(_, name)
    if name == "Message" then
        return function(value) return "constant" end
    end
end})
''' + TOY_SHOW


def tearDownModule():
    """After the last test: the s8_settle_memo measure once more, for the
    syntax trees memoized since (gc.freeze). Their node/binding cycles then
    stay out of the interpreter's final collection, which would only rescan
    them on the way out of the process. Every test has already run, so no
    result depends on it; the collector's enabled state is unchanged."""
    if _S8_SETTLED:
        import gc
        gc.freeze()


# Moved verbatim from ProvenanceTests.blocked_calls (a staticmethod there); ProvenanceTests
# and ConsumerBindingTests C12 call it.
def provenance_blocked_calls():
    import builtins
    import io
    import socket

    def refuse(*args, **kwargs):
        raise AssertionError("I/O or process access during the provenance call")

    saved = [(builtins, "open"), (io, "open"), (os, "open"), (os, "listdir"),
             (os, "scandir"), (os, "stat"), (subprocess, "Popen"), (socket, "socket")]
    saved = [(owner, name, getattr(owner, name)) for owner, name in saved]
    for owner, name, _ in saved:
        setattr(owner, name, refuse)

    def restore():
        for owner, name, value in saved:
            setattr(owner, name, value)
    return restore


class _ConsumerBindingMixin:
    """The setUpClass and helper methods of the original ConsumerBindingTests, verbatim and
    in their original order, shared by its two parts (test_l10n_registry_consumers.py and
    test_l10n_registry_consumer_flow.py). A plain class, not a TestCase: it holds no test and
    is never collected."""

    @classmethod
    def setUpClass(cls):
        cls.catalog = s8_catalog()
        # The rule controls: the cohort substrate and its dated-28 view (see
        # cohort_view); C2 and the command line keep the full repository.
        cls.files = s8_cohort_files()
        cls.full_files = s8_files()
        catalog = cls.catalog
        s8_settle_memo(catalog, cls.full_files)
        cls.report = staticmethod(lambda *args: cohort_view(catalog.consumer_binding_report(*args)))

    def receipt(self, files, **options):
        return self.report(*binding_args(files, **options))

    def refuse(self, args, code):
        with self.assertRaises(self.catalog.CatalogConsumerError) as raised:
            self.report(*args)
        self.assertEqual(raised.exception.code, code)
        return raised.exception

    def gate_fails(self, files, **options):
        """The receipt of files, after the same gate failed on it."""
        receipt = self.receipt(files, **options)
        with self.assertRaises(AssertionError):
            assert_binding_receipt(self, receipt)
        return receipt

    def problems(self, receipt, code=None):
        return [problem for problem in receipt["problems"]
                if code is None or problem["code"] == code]

    def binding(self, receipt, key):
        return next(row for row in receipt["keys"] if row["key"] == key)

    def assert_unbound_exactly(self, receipt, unbound):
        """The gate fails on receipt with exactly these keys left UNBOUND,
        each with its own binding-unbound problem."""
        with self.assertRaises(AssertionError):
            assert_binding_receipt(self, receipt)
        self.assertEqual(sorted(row["key"] for row in receipt["keys"]
                                if row["binding"] == "UNBOUND"), sorted(unbound))
        self.assertEqual(sorted(problem.get("key") for problem
                                in self.problems(receipt, "binding-unbound")), sorted(unbound))

    def hosted(self, code):
        """The progress heading's only consumer removed from the real Panel,
        then code appended to the real core/SessionPause.lua after a proved
        client label specLabel (the C26 host)."""
        bare = with_file(self.files, PANEL, edit(self.files[PANEL], PROGRESS_CALL,
                                                 b'progressLabel:SetText("Progress")'))
        host = "core/SessionPause.lua"
        return with_file(bare, host, self.files[host] + V15_LABEL + code + b'\n')

    def per_site(self, cases):
        """One receipt for cases of the progress heading that act only on
        their own site (no global write): each case's code on its own line
        in its own do block, then each judged by its own site. A case that
        binds has its site among the proved sites, with an output; one that
        does not has it among the unproven sites only."""
        host = "core/SessionPause.lua"
        first = (self.files[host] + V15_LABEL).count(b"\n") + 1
        code = b"\n".join(b"do " + case + b" end" for _, case, _ in cases)
        row = self.binding(self.receipt(self.hosted(code)), "panel.heading.progress")
        proved = {site["line"] for site in row["sites"] if site["outputs"]}
        unproven = {site["line"] for site in row["unprovenSites"]}
        for line, (name, _, binds) in enumerate(cases, first):
            with self.subTest(case=name):
                self.assertEqual((line in proved, line in unproven), (binds, not binds))
        return row

    def dispatch_line(self, call):
        """The line of the one occurrence of call in the real core/UserText.lua."""
        lf = self.files[USER_TEXT].replace(b"\r\n", b"\n")
        self.assertEqual(lf.count(call), 1)
        return lf[:lf.index(call)].count(b"\n") + 1
