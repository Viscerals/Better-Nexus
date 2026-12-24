"""Metadata-contract tests for the declarative Nexus localization documents.

Refs #139, #147. Checks docs/localization/RELEASE_LANGUAGES.json,
docs/localization/KEY_CONTEXT.json and docs/localization/FULL_COVERAGE.md
against independent literal requirements and plain substrings of the current
source. Python 3.9+, standard library only. Files are read as strict UTF-8
bytes. No Lua is executed, imported or evaluated, and no live or private data
is read.

Later sections append public tests of tools/l10n_catalog.py: the parser, the
pure schema API validate_catalog_data and the pure coverage report API
catalog_report on exact in-memory bytes, then subprocess tests of its
read-only confined-root report command line (B3b) on this repository and on
temporary public-only roots. The tool is an implemented draft. This file is
registered in PYTHON_TESTS of tools/run_prototype_tests.py, and
tools/ci_check.py runs it as its own process. Still pending are independent
review, and the human, native and UI gates. Author execution: NOT_RUN; host
results are recorded separately.

Run directly:  python tools/tests/test_l10n_catalog.py -v
"""

import codecs
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = "5c77eec5b791f64468576e37a70b3855375b7fcb"
TREE = "692c6693ba50ba5ffc2bf8f3f724b0bceeeda65c"
INVENTORY_PIN = "18dc5b0313033dbc522bec1ab89c304078aa5645"

MAX_KEY_BYTES = 64
MAX_TEXT_BYTES = 256
CHARGE_RESULT_LIMIT = MAX_TEXT_BYTES - 2
KEY_RE = re.compile(r"^[a-z][a-z0-9_]*(?:[.][a-z][a-z0-9_]*)+$")
ASCII_WHITESPACE = {9, 10, 11, 12, 13, 32}

EXPECTED_PRODUCTS = [
    ("enUS", "english_baseline", "English", "English"),
    ("frFR", "optional_ui_pack", "French", "Fran\u00e7ais"),
    ("deDE", "optional_ui_pack", "German", "Deutsch"),
    ("esES", "optional_ui_pack", "Spanish", "Espa\u00f1ol"),
    ("plPL", "optional_ui_pack", "Polish", "Polski"),
    ("ptBR", "optional_ui_pack", "Brazilian Portuguese", "Portugu\u00eas (Brasil)"),
    ("ruRU", "optional_ui_pack", "Russian",
     "\u0420\u0443\u0441\u0441\u043a\u0438\u0439"),
]
PACK_IDS = [row[0] for row in EXPECTED_PRODUCTS[1:]]

STATIC_AT_BASE = ["reason.save_in_progress", "reason.list_preparing",
                  "reason.saved_data_reading"]
MISSING_AT_BASE = ["reason.wait_three_choices", "reason.wait_pending_pick_count",
                   "readout.charge_counts"]

# (key, kind, exact English, producer code mapped in core/UserText.lua)
EXPECTED_KEYS = [
    ("reason.save_in_progress", "text",
     "Saving is still in progress; wait for its final result", "ROOT_MUTATION_PENDING"),
    ("reason.list_preparing", "text",
     "This list is still being prepared", "CURSOR_REQUIRED"),
    ("reason.saved_data_reading", "text",
     "Reading your saved data", "STORE_PENDING"),
    ("reason.wait_three_choices", "text",
     "Waiting for the next three Echo choices", "waiting for three-card board"),
    ("reason.wait_pending_pick_count", "text",
     "waiting for pending-pick count", "waiting for pending-pick count"),
    ("readout.charge_counts", "format",
     "B:{banish} R:{reroll} F:{freeze}", None),
]
CHARGE_FIELDS = ["banish", "reroll", "freeze"]

# The Window families table of docs/localization/INVENTORY.md, with the
# proposed key families of KEYS_AND_GLOSSARY.md and the owning issue.
EXPECTED_FAMILIES = [
    ("Main panel (HUD)", "panel", 143,
     ["ui/Panel.lua", "ui/Readout.lua", "ui/LayoutMetrics.lua", "ui/Theme.lua",
      "ui/ServerStatus.lua"]),
    ("First-launch setup", "setup", 145, ["ui/QuickStart.lua"]),
    ("Help", "help", 145, ["ui/Help.lua"]),
    ("Auto overwrite consent", "consent", 145, ["ui/OverwriteWarning.lua"]),
    ("Orb window", "orb", 143, ["ui/OrbPanel.lua", "ui/OrbHistory.lua"]),
    ("Echo Journal tab", "journal", 143, ["ui/JournalTab.lua"]),
    ("Wishlist editor", "editor", 144, ["ui/WishlistEditor.lua", "ui/WishlistRenderer.lua"]),
    ("On-screen Wishlist", "overlay", 144, ["ui/WishlistOverlay.lua"]),
    ("Build Library", "library", 144, ["ui/CommunityBuilds.lua", "ui/CommunityRenderer.lua"]),
    ("Leaderboard", "leaderboard", 144, ["ui/Leaderboard.lua"]),
    ("Unit tooltip", "unit_tooltip", 144, ["ui/Nameplate.lua"]),
    ("Loading status", "loading", 145, ["ui/LoadingStatus.lua"]),
    ("Support report", "support", 145, ["ui/SupportReport.lua"]),
    ("Log viewer", "log", 145, ["ui/LogViewer.lua"]),
    ("Release note", "release_note", 145, ["ui/Changelog.lua"]),
]


def read_text(relative):
    data = (ROOT / relative).read_bytes()
    if data.startswith(codecs.BOM_UTF8):
        raise AssertionError(relative + " starts with a UTF-8 byte order mark")
    return data.decode("utf-8")


def _unique_object(pairs):
    out = {}
    for key, value in pairs:
        if key in out:
            raise AssertionError("duplicate JSON member: " + key)
        out[key] = value
    return out


def load_document(name):
    return json.loads(read_text("docs/localization/" + name),
                      object_pairs_hook=_unique_object)


def walk(value, path="$"):
    yield path, value
    if isinstance(value, dict):
        for key, item in value.items():
            yield from walk(item, path + "." + key)
    elif isinstance(value, list):
        for index, item in enumerate(value):
            yield from walk(item, "%s[%d]" % (path, index))


# The one structural true value: the code-owned `lines = true` schema flag of
# a template key row of KEY_CONTEXT.json (core/Localization.lua "Full-UI
# kinds"). It is a text contract, not acceptance; anywhere else, including a
# text, block or format row, true still fails.
_SCHEMA_LINES = re.compile(r"^\$\.keys\[(\d+)\]\.lines$")


def schema_lines_flag(document, path):
    found = _SCHEMA_LINES.match(path)
    if not found or not isinstance(document, dict) or not isinstance(document.get("keys"), list):
        return False
    rows = document["keys"]
    index = int(found.group(1))
    return index < len(rows) and isinstance(rows[index], dict) and rows[index].get("kind") == "template"


def assert_no_true(test, document):
    for path, value in walk(document):
        if value is True and schema_lines_flag(document, path):
            continue
        test.assertIsNot(value, True, path + " is true; no boolean may imply acceptance")


# Historical fixture and actual current-source expectations (Refs #139, #143,
# #147, #148). EXPECTED_KEYS above and CATALOG_CURRENT_ENGLISH and
# CATALOG_CURRENT_PACKS below keep their old names for compatibility only.
# They are historical, synthetic fixture expectations of the six-key base
# pin: six independently literal English meanings, including the typed
# charge template, and 18 inherited draft pack entries (three per pack) with
# the six autonyms. They are not facts of the current 28-key catalog. The
# helpers below build a coherent six-key historical fixture from those
# literals and the unchanged six key-context rows, for the existing negative
# and partial-data controls. The actual current source is checked separately
# against the independent literals that follow. The helpers are functions,
# called only while a test runs, after this module has defined every name
# they use. No Lua, Git or network is used.

# The 21 static ui/Panel.lua meanings bound at the historical technical
# reference below and still current, from the scoped key and meaning
# requirements: (key, kind, exact English, producer code).
CURRENT_PANEL_KEYS = [
    ("panel.button.my_builds", "text", "My Builds", None),
    ("panel.tooltip.open_my_builds", "text", "Open My Builds", None),
    ("panel.tooltip.my_builds_destination", "text",
     "Open the server My Builds page. Choosing a different Saved Build there changes "
     "the active loadout.", None),
    ("panel.button.assign_wishlist", "text", "Assign Wishlist", None),
    ("panel.tooltip.assignment_heading", "text", "Assign Wishlist", None),
    ("panel.tooltip.assignment_chooser", "text",
     "Opens the Echo Journal with its Wishlist chooser for this loadout. Nothing is "
     "assigned until you choose a Wishlist there.", None),
    ("panel.button.create_wishlist", "text", "Create Wishlist", None),
    ("panel.tooltip.create_wishlist_heading", "text", "Import or create a wishlist", None),
    ("panel.tooltip.create_wishlist_source", "text",
     "Paste a wishlist string or build one directly in Nexus.", None),
    ("panel.tooltip.create_wishlist_draft", "text",
     "This opens the Wishlist editor with a draft. Nothing is saved or assigned until "
     "you press Create & assign or Create unassigned there.", None),
    ("panel.heading.locked_targets", "text", "LOCKED TARGETS", None),
    ("panel.tooltip.locked_remaining", "text", "Locked targets remaining", None),
    ("panel.tooltip.locked_plan", "text",
     "These targets are planned for your locked Echo slots (a plan designs at most six "
     "target copies).", None),
    ("panel.tooltip.locked_acquire", "text",
     "Acquire the exact requested Echo and quality first.", None),
    ("panel.tooltip.locked_placement", "text",
     "Owned copies still need to be placed in locked Echo slots.", None),
    ("panel.tooltip.locked_not_freeze", "text",
     "Current locked Echo slots and card Freeze are separate.", None),
    ("panel.tooltip.locked_acquire_list", "text", "Still need to acquire:", None),
    ("panel.tooltip.open_wishlist_editor", "text", "Click to open Wishlist Editor", None),
    ("panel.heading.progress", "text", "PROGRESS", None),
    ("panel.heading.still_needed", "text", "STILL NEEDED", None),
    ("panel.heading.extra_copies", "text", "EXTRA COPIES", None),
]
# Issue #165: the HUD Options button label, an independent literal. The
# "! " trusted-notice mark is added by ui/Panel.lua and is never part of
# this text. The dated packs held no entry for it; each complete current
# pack does (CURRENT_PACK_VALUE_MAPS).
CURRENT_OPTIONS_KEYS = [("panel.button.options", "text", "Options", None)]
# The 27 keys observed at the historical technical reference: the six
# historical rows, then the 21 panel rows. Its observed counts stay 27.
HISTORICAL_TECHNICAL_KEYS = EXPECTED_KEYS + CURRENT_PANEL_KEYS
# The current-source oracle: those 27 rows, then the Options row.
CURRENT_KEYS = HISTORICAL_TECHNICAL_KEYS + CURRENT_OPTIONS_KEYS
# The 27 keys of the dated pack cohort (the historical technical
# observation) and the dated English-only key. Each complete current pack
# holds every English key, these 27 among them; CATALOG_CURRENT_PACKS stays
# the synthetic historical fixture, not the shipped values.
CURRENT_PACK_KEYS = [row[0] for row in HISTORICAL_TECHNICAL_KEYS]
CURRENT_ENGLISH_ONLY_KEYS = [row[0] for row in CURRENT_OPTIONS_KEYS]
HISTORICAL_HUD_ADOPTED_KEYS = ["readout.charge_counts"]
CURRENT_HUD_ADOPTED_KEYS = (HISTORICAL_HUD_ADOPTED_KEYS + [row[0] for row in CURRENT_PANEL_KEYS]
                            + CURRENT_ENGLISH_ONLY_KEYS)

# KEY_CONTEXT.json keeps its immutable historical55d7350 technical observation.
# The last committed data reference is ac2cdf5: English and decoded pack
# values are unchanged from 55d7350; leading pack comments changed the
# canonical pack bytes. The current packs file is still that ac2cdf5 blob.
# The current English file is not: issue #165 added panel.button.options,
# first committed in a50372ba485fd98043d68ec7d4f732ee947b0c28 as Git blob
# CURRENT_ENGLISH_GIT_BLOB below, unchanged through 8393f5f and the current
# source. Historical and reference (SHA-256, length) tables below refer to
# named Git blobs with LF line ends, never to raw Windows CRLF inputs; only
# CHECKOUT_PHYSICAL_INPUTS holds physical bytes, and says so. The real
# parser/schema/report APIs still receive and hash original physical bytes.
HISTORICAL_TECHNICAL_REFERENCE = {"head": "55d7350c0d5c60fc5bf39385f48027cd62498c71",
                                  "tree": "9a7c51f0683a53adae1aecd833b1f13a590e2595"}
CURRENT_TECHNICAL_REFERENCE = {"head": "ac2cdf5f4924c74f1e744990b2e0bb0405cd1c88",
                               "tree": "458b27a74ba2c65cfb752367c8f8607594a45e79"}
HISTORICAL_REFERENCE_INPUTS = {
    "data/LocalizationEnglish.lua":
        ("2325010efc6c052628d70402542dcb9805e89135b72756442841ece97fccb2fc", 3744),
    "data/LocalizationPacks.lua":
        ("3680a57743479df42854027ad3ad35d0df2407c0e957d993a3a4c3a57159676e", 21041),
}
# The English blob at ac2cdf5 (the same as at 55d7350), superseded by the
# issue #165 English blob; the current English bytes must no longer be this blob.
REFERENCE_ENGLISH_INPUT = ("2325010efc6c052628d70402542dcb9805e89135b72756442841ece97fccb2fc",
                           3744)
# Canonical Git (LF) identities of the current data files.
CURRENT_REFERENCE_INPUTS = {
    "data/LocalizationEnglish.lua":
        ("69d3998950b651f5b666f7b6a65a718c97bfb3719bfb4523d5c60037ed7f20a5", 3916),
    "data/LocalizationPacks.lua":
        ("5c8d10bb711474a0374a0ad851e4f3608ede2389fb58fd01b34ad3c4cda3de95", 21168),
}
# The Git blob that holds those canonical English bytes and the commit that
# first holds it.
CURRENT_ENGLISH_GIT_BLOB = {"blob": "024557e8ffb9d6f587080e46b47b33daea25e492",
                            "firstCommit": "a50372ba485fd98043d68ec7d4f732ee947b0c28"}
# Checkout identity, not a Git blob: the physical (CRLF) bytes that a Git
# checkout writes for CURRENT_ENGLISH_GIT_BLOB, since .gitattributes sets
# eol=crlf for *.lua. Compared only with physical bytes.
CHECKOUT_PHYSICAL_INPUTS = {
    "data/LocalizationEnglish.lua":
        ("755f2f5d434a23bbff28ad01f23711e14601e1a4c8df5ee99269038ee13b5cf8", 3970),
}
# Full visible-UI scope (#143-#148): a file named here was intentionally
# changed after its dated reference above. The dated (SHA-256, length) and
# blob identities stay recorded as history, never refreshed; the current
# bytes must differ from them and keep the dated 28 meanings (checked by the
# tests that read the file). No new hash is attested for the successor.
REFERENCE_SUCCESSORS = {
    "data/LocalizationEnglish.lua": "#143-#148 full visible-UI catalog: the 28 dated meanings first, "
                                    "then the generated NEXUS-L10N-FULL-UI section",
    "data/LocalizationPacks.lua": "#143-#148 six complete draft packs: one entry for every English key "
                                  "of the full visible-UI catalog",
}
# Full visible-UI scope: unlike the English successor, the composed packs and
# the release metadata carry a strong current identity. The current packs
# derive from 193d9a1c by removing the obsolete Tome row from each pack; release
# metadata: 539 entry-review declarations in three cohorts (the 529 original
# records, the six neutral-template records and the four frFR Echo quality
# records), first committed in 046c71cc. Canonical Git
# (LF) SHA-256 and length and the Git blob are compared with canonical
# bytes. Only *.lua is checked out with a fixed eol=crlf, so only the packs
# also record their physical checkout bytes; RELEASE_LANGUAGES.json is
# text=auto and its physical bytes depend on the platform. A later intended
# change of either file needs its own reviewed identity here. The values are
# literal facts computed from immutable Git inputs and the explicit
# one-row-per-pack retirement, never from the working bytes under test.
CURRENT_SUCCESSOR_INPUTS = {
    "data/LocalizationPacks.lua": {
        "canonical": ("00b35bcd8d8733e3a5aa5d35b0c09bd018800db9fb69b3c8dcb978daa19aa5a7", 3507818),
        "blob": "b9df22e7216875ef58ee9108a5111247306734fa",
        "derivedFrom": "blob 4a0567f1445a04f4c603f9f38ad049b8399d7279 (193d9a1c with only "
                       "readout.menu.tomes removed; canonical 86f44ca6..., 3316030 bytes): ruRU "
                       "alone gains its 40 missing draft entries, a shorter "
                       "editor.label.list_header and a shorter editor.button.new_wishlist; then "
                       "the Shift wording of panel.tooltip.drag_explained and the short "
                       "assign / change Wishlist action names (9 labels, 7 texts that "
                       "quote them); then \"вишлист\" for every \"список желаний\" (495 texts); "
                       "then (was blob 900f93a7..., canonical f4751f14..., 3321883 bytes) its 15 "
                       "draft entries of the auto-pick hover (RARITY_TOOLTIP_NEW_KEYS), "
                       "appended last; then (2026-11-28, was canonical 7707ac78..., 3324979 "
                       "bytes) frFR, deDE, esES, plPL and ptBR each gain their 55 missing "
                       "draft entries, in English order; then (was canonical 40e327c7..., "
                       "3380989 bytes) all six packs follow the current English of the 35 "
                       "entries the Orb rework and the Shift-drag change rewrote; then (was "
                       "canonical 3594579f..., 3348792 bytes) all six packs gain their 43 draft "
                       "entries of the auto-pick choice (RARITY_CHOICE_NEW_KEYS), appended last; then "
                       "(2026-11-30, was canonical ee0dc68e..., 3383043 bytes) all six packs gain their 106 "
                       "draft entries of REACHABLE_ENGLISH_NEW_KEYS, appended last; then (was "
                       "canonical d4eb5206..., 3468466 bytes) three ruRU hold reasons of that set are "
                       "shortened to fit the 160-byte hover bound; then (was "
                       "canonical 9049894a..., 3468248 bytes) two of those three say again that only Echo "
                       "actions are withheld and that the refused action was the last one; then (was "
                       "canonical 97ca99b8..., 3468281 bytes) the plPL editor.status.result_save_only "
                       "no longer repeats \"zapisano\" after its heading, so the save-result line "
                       "fits beside Assign now; then (was canonical 7d3b5816..., 3468266 bytes) it "
                       "says that the choice was the player's own again (\"z twojego wyboru\"); "
                       "then (was canonical 840ff875..., 3468265 bytes), by native widths of "
                       "test.9130, that line ends \" (twój wybór)\" and usertext.value.build_empty "
                       "is shorter, so the editor's context row fits for a remembered empty Saved "
                       "Build; then (was canonical 49bcb51a..., 3468244 bytes), by native widths "
                       "of test.9130 with ElvUI, that line's body is \"{plan} (twój wybór)\" and "
                       "build_empty shorter again; then (was canonical dbff4051..., 3468209 "
                       "bytes) all six packs' help.body.orbs_run_steps_5 and "
                       "orb.status.run_until_goal say, as the English now does, that an "
                       "unanswered request is not sent again except one redraw after 20 seconds, "
                       "which can spend another Orb; then (was canonical b49e6800..., 3469791 bytes) "
                       "every pack loses its two entries of the retired \"I already have a Saved "
                       "Build\" Welcome row and words the one setup row anew; then (was canonical "
                       "ed767dc4..., 3468553 bytes) the frFR and ruRU orb.status.run_until_goal say, "
                       "as the English does, that the redraw may be sent once more and can cost an Orb; "
                       "then (2026-12-02, was canonical 1f7af063..., 3468553 bytes) "
                       "all six packs drop the removed Orb maximum from "
                       "orb.status.mini_open_to_start and orb.status.run_idle; then (was canonical "
                       "d89ceb0b..., 3468271 bytes) all six packs say orb.tooltip.mini_usage and the "
                       "coach's Orbs topic (guide.body.reference_topics_orbs_paras_1/2) as "
                       "Start/Stop works: no approved maximum, no Max, no Pause; then (2026-12-05, "
                       "was canonical c47b8b48..., 3469133 bytes) all six packs end the two /nexus "
                       "resume replies and panel.note.resume_orb_stays_paused with the clause their "
                       "own help.body.faq_pause_hide_answer_2 already holds (an Orb run that is still "
                       "ON continues, and Stop ends it) in place of \"Orb runs stay paused\", and drop "
                       "the removed Pause from readout.status.help_orb and panel.tooltip.orb_line_open; then "
                       "(was canonical 1083c3ad..., 3469707 bytes) frFR alone says in "
                       "panel.tooltip.orb_line_open that the run can be stopped there, as the English now does; then "
                       "(was canonical 8255d915..., 3469714 bytes) every pack loses its entry of the retired "
                       "guide.body.wishlist_more (the guided setup lists every Wishlist); then "
                       "(was blob bbd42d05..., canonical 1c69834c..., 3469037 bytes) the five "
                       "reviewed newcomer guide strings per pack explain the terms, tour length and "
                       "Orb Stop (the exact pack lines of patch 0a8dc758, whose own pins 0e71c87 "
                       "were taken on blob 887adafb and are rederived here on this successor); then "
                       "(was blob 05651629..., canonical 708afa3e..., 3469345 bytes) those strings "
                       "follow each pack's own usage: guide.body.welcome_body keeps the pack's game "
                       "term for Echo (frFR Echos, esES and ptBR Echoes, plPL and ruRU Echo), ptBR "
                       "guide.body.welcome_paths_explore_desc says etapas as its step line does, and "
                       "deDE, esES and ptBR quote Start and Stop in "
                       "guide.body.finish_lessons_orbs_lines_2 with the straight quotes they use elsewhere; then "
                       "(was blob b009735e..., canonical cf7a0461..., 3469343 bytes) five shortened "
                       "first-player texts in every pack (owner decision after the reading audit): "
                       "consent.body.onboarding_choices says Auto is OFF and stays OFF, guide.body.sim_body "
                       "is the one practice instruction, guide.body.why_manual says Nexus marks and the "
                       "player still chooses, guide.body.finish_sub_explore keeps its first sentence, and "
                       "orb.status.run_until_goal keeps that one unanswered redraw may be sent once more and "
                       "can spend another Orb, without the 20 seconds (those stay in help.body.orbs_run_steps_5); then "
                       "(was blob 0225d6ae..., canonical 3fe30a2f..., 3467804 bytes) orb.status.run_until_goal "
                       "no longer says \"a single\" redraw in esES, plPL, ptBR and ruRU (each unanswered redraw "
                       "may be sent once more, not one per run), and deDE writes its Orb as masculine there; then 2d4634e5 renames Random Roll in six packs, "
                       "and its successor removes six unused Changelog keys; then e698f790 restores "
                       "the two German Journal estimate variants; the French Wishlist header is then shortened to fit; then "
                       "(was blob 178f0a94..., canonical ef54bf5c..., 3463235 bytes) four Orb texts name Start, the "
                       "run control the Orb window shows, in every pack: orb.status.action_continue, "
                       "orb.runtime.blocked_observes_after_reload and orb.runtime.blocked_cannot_confirm no longer "
                       "name the hidden Continue, and orb.status.history_none_started says a run started with "
                       "Start is not recorded on the Run history page; then "
                       "(was blob 6e428322..., canonical 5dd3b702..., 3464167 bytes) the Orb window's "
                       "first line and its Details follow the Start/Stop window in every pack: the four "
                       "orb.status.headline_* texts name what an unresolved record can hold (Saved Build, "
                       "lock and Wishlist upload changes), not a refused Orb run or ordinary roll, and "
                       "where they named continuing past it they name a new run started with Start; "
                       "orb.runtime.no_exit and orb.recovery.offer_open_proposed_exits name that run in "
                       "place of the hidden Continue, orb.recovery.offer_open_proposed_route no longer "
                       "sends the player to a hidden explanation, and orb.recovery.unobservable no "
                       "longer claims a block on new Orb runs and ordinary rolling; then "
                       "(was blob 02b7ac73..., canonical a3d545e8..., 3460671 bytes) orb.runtime.no_exit and "
                       "orb.recovery.offer_open_proposed_route end \"Nexus starts no run by itself\" in every "
                       "pack (a change can itself keep such a record as history, so \"does not clear it\" "
                       "was untrue there), and the four ruRU orb.status.headline_* texts say the changes "
                       "can wait, as the other packs do; then "
                       "(was blob 9e838623..., canonical 4d93a337..., 3460805 bytes) three more Orb texts name "
                       "a new run started with Start in place of the hidden Continue in every pack, for records "
                       "a Start can start with and keeps as history: orb.recovery.attribution, "
                       "orb.runtime.blocked_unattributable_next and orb.runtime.unobserved; then "
                       "(was blob 0d646355..., canonical 0e33dc25..., 3460705 bytes) orb.runtime.unobserved "
                       "says that the new run ends the block, with each pack's own clause from "
                       "orb.runtime.no_exit; then (was blob d48982ba..., canonical 2f2701d5..., "
                       "3460873 bytes) eight texts the Orb window shows stop naming Recheck and "
                       "Resume, which that window hides: seven lose the clause that named the "
                       "control, and orb.error.balance_waiting_recheck closes with each pack's "
                       "own second sentence of orb.error.orb_state_unreadable; then (was blob "
                       "e535e251..., canonical 0dd427bf..., 3458430 bytes) that key says instead "
                       "that the game has not reported the balance yet: frFR, deDE, plPL, ptBR and "
                       "ruRU with their verb of readout.tooltip.charges_legend_unknown, esES with "
                       "\"comunicar\" (its \"informar de\" there takes no object pronoun); then "
                       "(2026-12-14, was blob a4c62a9e..., canonical e45317bb..., 3458464 bytes) "
                       "all six packs gain their 3 draft entries of SETTINGS_SECTIONS_NEW_KEYS (the "
                       "Now box heading and the two new section names of the Nexus Options "
                       "window), appended last (canonical 62e1b7f3..., 3459685 bytes), and lose "
                       "their entries of the 4 retired meanings only the paged window showed "
                       "(settings.button.next, settings.button.previous, "
                       "settings.label.long_setting, settings.note.hover_explanation); "
                       "the exact Orb lane e5d9b673 then appends its eight new entries to each pack; the Reference lane a00155de then retires eight "
                       "navigation entries and rewords the topic references in all six packs; then "
                       "(was blob eaad543d..., canonical 06adaa8f..., 3459693 bytes) four Help texts name the "
                       "Build Library's filters, its + menu and its ACTIONS menu in every pack, where "
                       "they named scope buttons, a class button, a checkbox and a Sync mode button "
                       "(help.body.sharing_library_steps_1 and _2, help.body.sharing_sync_sends_1 and "
                       "help.body.faq_library_empty_answer); then (was blob 1a856ffe..., canonical "
                       "f28b0c2e..., 3460647 bytes) library.tooltip.require_both_records says in every pack "
                       "what the filter shows while it is on, that a click takes it off and that the "
                       "+ menu puts it back, where it explained a checked and an unchecked box "
                       "(draft translations); then (was blob 16b8dcdb..., canonical "
                       "2c4b3bb1..., 3460944 bytes) setup.title.information_only loses its parenthesis in "
                       "every pack: the setup popup holds an action (Set up Nexus), and the line "
                       "under the title (setup.note.information_only) still says what is information "
                       "only; each pack keeps the words it already had before the parenthesis; then (private integration 2026-12-15) all six packs "
                       "gain their 7 draft entries of Community Builds on request "
                       "(COMMUNITY_ON_REQUEST_NEW_KEYS), appended last; then (2026-12-15, was blob "
                       "03a38f59..., canonical ff510bfe..., 3467350 bytes) all six packs gain their 4 "
                       "draft entries of the recent Library list (RECENT_LIBRARY_NEW_KEYS), appended last, the "
                       "French search statement short enough for its chip at the largest font scale; then "
                       "(2026-12-15, was blob 96951770..., canonical 20c8ac4c..., 3471172 bytes) the Reference's short "
                       "topics: every pack loses the 3 retired Reference entries, rewords 17 (four topic "
                       "names and thirteen lines of the seven topics), names the on-request setting in "
                       "one Sync text of the manual and gains its 16 draft entries of "
                       "REFERENCE_SHORT_NEW_KEYS, appended last; then (2026-12-15, was blob d7a84dbc..., "
                       "canonical 55fd5422..., 3478519 bytes) all six packs gain their draft entry of the Share "
                       "minimum (SHARE_MINIMUM_NEW_KEYS), appended last; then (2026-12-16, was blob "
                       "e44fad12..., canonical 6c5ad617..., 3479228 bytes) six existing texts in every "
                       "pack follow the automatic Share of a record page (help.body.sharing_library_steps_4, "
                       "help.body.sharing_sync_sends_3 and _4, help.body.short_faq_sends_answer, "
                       "library.tooltip.sync_now_automatic_dps and "
                       "leaderboard.tooltip.sync_automatic_record_sends): a first character best on a "
                       "loadout not shared before waits for both bests on that exact loadout or its "
                       "Share, and a loadout is sent only with at least 31 ordinary Echo copies (draft "
                       "translations; in ruRU the neighbouring sentences of four of them are shorter so "
                       "that each stays within the 1024-byte block); then (2026-12-16, was blob "
                       "f6c0b627..., canonical cfd3c40b..., 3487154 bytes) all six packs gain their "
                       "7 draft entries of OR_BETTER_NEW_KEYS, appended last; then (2026-12-20, was blob "
                       "13325cd4..., canonical 8dc20e34..., 3493604 bytes) all six packs gain their "
                       "3 draft entries of OR_BETTER_SAVE_NEW_KEYS, appended last; then (2026-12-21, was blob eaef6bf9..., canonical 6fb2aa54..., 3501776 "
                       "bytes) help.body.faq_before_reload_answer in every pack states the manual copy"
                       " after Copy summary: click in the box, select all, copy, and the words the "
                       "pasted text starts with (draft translations); then (2026-12-22, was blob 7583a14c..., canonical 877d0392..., 3502488 "
                       "bytes) every pack takes the Discord summary, private report and one-key copy "
                       "wording of the support window in its Support and Help entries, and gains its 3"
                       " draft entries of SUPPORT_COPY_NEW_KEYS, appended last (draft translations); then (2026-12-22, was blob 54f976ff..., canonical 9b8a8c33..., 3508246 "
                       "bytes) every pack takes the one-support-entry wording (private report file, "
                       "paged log export, View diagnostic logs), gains its draft entry of "
                       "support.button.view_diagnostic_logs and loses panel.menu.log_viewer, "
                       "settings.button.log_viewer and help.button.topic_about (draft translations); then (2026-12-22, was blob d2df92cb..., canonical 59e481f3..., 3508633 "
                       "bytes) the no-file lines of the support window no longer name the public copy,"
                       " and its private-copy and folder notes state the Ctrl+A fallback, in every "
                       "pack (draft translations); then (2026-12-22, was blob 91868111..., canonical 3125f59a..., 3508354 "
                       "bytes) the four Select wait chat lines and help.body.rolling_blocked_2 in every pack no "
                       "longer say the game gives no receipt (draft translations); then (2026-12-22, was blob 2db91238..., "
                       "canonical 51a2dbb0..., 3506406 bytes) help.body.rolling_blocked_2 in every pack no "
                       "longer says a second selection of the same Echo waits until a new run (draft "
                       "translations); then (2026-12-24, was blob a8a15972..., canonical 5acf6a78..., 3505893 "
                       "bytes) help.body.start_experimental_backup and command.chat.prototype_intro in every "
                       "pack no longer call the whole addon experimental; the first names the experimental "
                       "default rolling strategy (draft translations); then (2026-12-24, was blob 616d4757..., "
                       "canonical b98fbc11..., 3505889 bytes) command.chat.prototype_backup in every pack "
                       "names the automatic picks and Orb spending that were not tested in the live game "
                       "(draft translations); then (2026-12-24, was blob 0d292578..., canonical 73bb9acd..., "
                       "3506214 bytes) all six packs gain their draft entry of ORB_FREE_PICK_NEW_KEYS, "
                       "appended last",
        "physical": ("55992b5f2e7d03705c809f55c2f8f4aa836816bc6d3df78c748d54fc6b19584d", 3533735)},
    "docs/localization/RELEASE_LANGUAGES.json": {
        "canonical": ("5a36b22476f9f99342e43c612c8e2c1a1958e3c38544f6010469ee096a8c0462", 267917),
        "blob": "f127ce0a02992f55aeba845b1a4ca414087cff65",
        "firstCommit": "046c71ccfe9c7aa34ff5517ef3879f83d3823ccd"},
}
# The superseded strong identities of the same two files, kept as history and
# never refreshed: the truthful-header packs first committed in 31272db6 and
# the 529-declaration release metadata first committed in dd6d35af, with the
# per-language value maps bound to those packs by the accepted six-language
# input selection. The current bytes must differ from them
# (assert_current_successor_identity); the maps are recorded, not compared.
HISTORICAL_SUCCESSOR_INPUTS = {
    "data/LocalizationPacks.lua": {
        "canonical": ("aef3635a65032ecdd693765a8fcd2ba2feb1aee0fa90206ea798696837f2909a", 3314202),
        "blob": "5104fd091157e6c4f78ce78d611d97971e8e76df",
        "firstCommit": "31272db6f8753a18def930ee771da0ac62e666d2",
        "physical": ("4978bfb03e6374d46f1ecb64d1d1086657e46d37527a77f6799a810b39de8c52", 3338739),
        "valueMaps": {
            "frFR": "4ac02d6ef0ad673b4f86fdf51894a041441f345a209942f3c286025b3f0d7bdc",
            "deDE": "55b62590cc1115a81be3f986e5e1586fd53db610f6d61fbf2be5564a42c68676",
            "esES": "ca2fe45bef40eeac6c1f787452f120024c04b20fca0a47d4f250bab0c7ce6529",
            "plPL": "a8bb86be8022e4519cf0521f1c592fe1782e38e0403a02d9d54145931438fdef",
            "ptBR": "0b4dadcad493c2c1e06ee1a2ff6c22448e4f0371a6fd9158d88736bfb2e56baa",
            "ruRU": "eb93be7df74a1c3b5429d6eacfe9ab379a65c140918574be32645a85ccaad4c0"}},
    "docs/localization/RELEASE_LANGUAGES.json": {
        "canonical": ("b0354a8b48c0ff49c301d06d1990c731ef0af3848d618928573b2447f7276eaf", 263240),
        "blob": "63143c5577bdbc2842b36ecb8dba490b28547e8b",
        "firstCommit": "dd6d35af6769751d7214c36d251e4e775baf3578"},
}
# The decoded entries of each current pack: SHA-256 of canonical JSON
# (ensure_ascii false, sorted keys, separators "," and ":") of the key-to-text
# map independently derived from six prior-map controls plus the 12 reviewed
# caption literals accepted in 193d9a1c (derivation 0841e837; other values exact).
# 2026-11-27: the ruRU map alone changed (was 94f226a3...75687): 40 added draft
# entries (PACK_COMPLETE_IDS) and the shorter editor.label.list_header; then
# (was fe9cec2d...5f2a4) the shorter editor.button.new_wishlist; then (was
# 50e1df46...dd073) panel.tooltip.drag_explained says to hold Shift, and the
# assign / change Wishlist actions have their short names; then (was
# 2026-11-28 (all languages): the frFR, deDE, esES, plPL and ptBR maps changed too
# (were 5e39699b, 87a7ca42, a86c2ff4, b5ad7ceb and 5973ed5d): each gained its 55
# missing draft entries; then (were f866f95b, 0893f5d2, c5ff6dca, 423e10c8 and
# 9b0ac357, and ruRU 6854e258) all six follow the current English of the 35 Help,
# hover and FAQ entries that the Orb rework (119d815b) and the Shift-drag change
# (55f97d25) rewrote (34 in ruRU, whose drag hover was already current). Earlier,
# for ruRU:
# 17ed3dcf...f48c8) every "список желаний" says "вишлист" in its own case; then
# (was 96e40786...cb1f) the 15 draft entries of the auto-pick hover
# (RARITY_TOOLTIP_NEW_KEYS) are appended.
# 2026-11-28 (auto-pick choice in every language): all six maps changed (were
# eb9d3c78, af35786d, 098b5fbb,
# d7f8c986, 7799bc36, d6218cb7): each pack gains its 43 draft
# entries of RARITY_CHOICE_NEW_KEYS, appended last.
# 2026-11-30 (reachable English): all six maps changed (were ddea9ea7, 97036765, 5c876a1c,
# 862f5eac, b957c8f3, a32711b5): each pack gains its 106 draft entries of REACHABLE_ENGLISH_NEW_KEYS, appended last.
# Then the ruRU map alone (was c93890db): three hold reasons shortened to fit the 160-byte
# bound of the Auto summary hover; then (was d1bfc1f6) two of them reworded within that bound.
# 2026-12-01: the plPL map alone (was a0fb45db): editor.status.result_save_only shortened so
# the editor's save-result line fits its 330-unit width beside Assign now; then (was 8537ff0a)
# it says that the choice was the player's own again; then (was 7e0c66ee), by native widths of
# test.9130, it ends " (twój wybór)" and usertext.value.build_empty is shorter (editor context row);
# then (was 1ceae2ba), by native widths with ElvUI, its body is "{plan} (twój wybór)" and
# build_empty is shorter again.
# 2026-12-02 (Orb Help redraw retry): all six maps changed (were ec340e5c, 5cf2a88a, 04665436,
# d90c1e29, 5da9051d, ed2d852d): help.body.orbs_run_steps_5 and orb.status.run_until_goal name
# the one redraw that may be sent again after 20 seconds instead of "never repeated".
# 2026-12-02 (one setup route): all six maps changed again (were 62ca8876, 661c4c38, 9e969444,
# 9f61ae46, 38ee9968, 7c05fea4): the two retired Welcome entries leave, and the setup row
# (guide.title.welcome_paths_new_title, guide.body.welcome_paths_new_desc) is worded anew.
# Then the frFR and ruRU maps (were 643f09e4, c56e9ed8): their orb.status.run_until_goal say
# the redraw may be sent once more and can cost an Orb, as the English does.
# 2026-12-02 (idle Orb texts): all six maps changed (were d58e8466, 638f9403,
# 79ae74eb, e0b32563, b07dab17, e8484471): orb.status.mini_open_to_start and orb.status.run_idle
# no longer name the removed Orb maximum.
# 2026-12-02 (Orb usage hover and coach topic): all six maps changed again (were d35de88d,
# d03fc6b5, e45aea2a, 5dbae38c, 77226775, 6f03a73c): orb.tooltip.mini_usage and
# guide.body.reference_topics_orbs_paras_1/2 describe Start/Stop.
# 2026-12-05 (Resume replies and the removed Pause): all six maps changed (were 6859bbfe,
# da0be84c, 19774301, 65453e53, 6af864a5, 610618e5): command.chat.resume_done,
# command.chat.resume_not_paused and panel.note.resume_orb_stays_paused say that an Orb run
# that is still ON continues and Stop ends it (each pack's own clause of
# help.body.faq_pause_hide_answer_2); readout.status.help_orb and panel.tooltip.orb_line_open
# no longer name Pause. Then the frFR map (was 912f9a9b): panel.tooltip.orb_line_open says the
# run can be stopped in the Orb window ("peut être arrêtée"), not that it is stopped there.
# 2026-12-05 (guided setup lists every Wishlist): all six maps changed (were a6d029b4, 92348994,
# 8859cde9, 5db0ca89, 14a29415, dfa7adb8): the retired guide.body.wishlist_more entry leaves.
# 2026-12-06 (reviewed newcomer strings, patch 0a8dc758): all six maps changed (were f2226590,
# b384da24, 6d2a3551, a81868ae, 4e76e113, 8b7f08a7): guide.body.welcome_body,
# guide.body.welcome_paths_new_desc, guide.body.welcome_paths_explore_desc,
# guide.body.outcome_expect_welcome and guide.body.finish_lessons_orbs_lines_2 define Wishlist
# and Saved Build, drop the seven-step count shown before a route is picked, and name Start and
# Stop. The maps of 0e71c87 were taken on the pack file before the Resume and wishlist_more
# changes above, so they are rederived here from this merged file, not copied.
# 2026-12-06 (independent review of those strings): all six maps changed (were be13ead1,
# 69d2190c, 506d164a, 5959c968, 46266db4, 8280ce57): guide.body.welcome_body uses each pack's
# established game term for Echo in frFR, esES, plPL, ptBR and ruRU; ptBR
# guide.body.welcome_paths_explore_desc says "etapas"; deDE, esES and ptBR quote the Start and
# Stop labels in guide.body.finish_lessons_orbs_lines_2 with straight quotes.
# 2026-12-06 (first-player reading cuts, owner decision): all six maps changed (were cd48b88c,
# 9f469a5b, 82b36b83, 0065df1c, 662b543a, ca7ddd62): consent.body.onboarding_choices,
# guide.body.sim_body, guide.body.why_manual, guide.body.finish_sub_explore and
# orb.status.run_until_goal are the shorter texts in every pack. Then five maps (were dcb65338,
# b0502026, 54a9fecd, 7a63c807, 22081f5b; frFR unchanged): orb.status.run_until_goal says "an
# unanswered redraw", not "a single" one, in esES, plPL, ptBR and ruRU, and "einen weiteren
# Orb" in deDE.
# 2026-12-10 (the Orb window names the control it shows): all six maps changed (were 8f6456fd,
# ddc65a79, b1e1c997, 8b6fc5d5, 8a40885b, c817226c): orb.status.action_continue,
# orb.runtime.blocked_observes_after_reload and orb.runtime.blocked_cannot_confirm name Start
# instead of the hidden Continue, and orb.status.history_none_started says a run started with
# Start is not recorded on the Run history page.
# 2026-12-10 (the Orb window's texts name no hidden Recheck or Resume): all six maps changed
# (were 3855ec9b, 8764e6a0, 87f6c573, 041885b4, 7deba67c, 2a433011, the maps after the later
# Start wording that derivedFrom above records): orb.recovery.unobservable, .wait_result,
# .ownership, .charges, .board and .wait_fresh_asked and orb.runtime.unobserved lose the clause
# that named the control, and orb.error.balance_waiting_recheck says that the game has not
# reported the balance yet (between the two, were 4c3117b8, 0943a647, 23bfd929, e40410fd,
# e948d4bd, 862509a9, it closed as orb.error.orb_state_unreadable does).
# 2026-12-14 (Settings in four sections): all six maps changed (were 8cbf5902, eead4b96, c4af11fb,
# 12c9dc90, ec996e5e, bf77bdf4): each pack gains its 3 draft entries of SETTINGS_SECTIONS_NEW_KEYS,
# appended last (then a0938275, 0de9e7a7, f5e73507, bb437dca, 9d946a4d, 90586b98), and loses its
# entries of the 4 retired meanings only the paged window showed.
# 2026-12-14 (the Reference names Explore's filters and ACTIONS menu): all six maps changed (were
# 77ab10cb, 8faa732e, df57071d, a3de9432, 0d62ba10, b521e64a): help.body.sharing_library_steps_1 and _2,
# help.body.sharing_sync_sends_1 and help.body.faq_library_empty_answer name the filters, the +
# menu and the ACTIONS menu of the Build Library.
# 2026-12-14 (native test of test.99076): all six maps changed (were
# 318f4611, c8894b10, 6184d02e, ecab6868, 2c6aabee, 10d8fe8b): library.tooltip.require_both_records
# explains a filter taken off by a click and put back from the + menu, not a check box.
# 2026-12-14 (private six-menu candidate): all six maps changed (were
# b687f07b, f3e882fe, d541a176, fbdc7ba4, 4b413704, fc26f6ad): setup.title.information_only is the
# setup popup's title without "(information only)".
# 2026-12-15 (private integration): all six maps changed: each pack gains its 7 draft entries of
# COMMUNITY_ON_REQUEST_NEW_KEYS, appended last.
# 2026-12-15 (recent Library list): all six maps changed (were d5df4857, d307d2cb, a49eade6,
# 48ec9900, 5115868d, be16d8a2): each pack gains its 4 draft entries of RECENT_LIBRARY_NEW_KEYS,
# appended last.
# 2026-12-15 (Reference short topics): all six maps changed (were
# 33d36f06, a19623bd, eefcaabc, 90c0009f, 655a94f6, 3d0253a5): 3 retired Reference entries
# leave, 17 are reworded, one Sync text of the manual names the on-request setting and the 16 of
# REFERENCE_SHORT_NEW_KEYS are appended last.
# 2026-12-15 (Share minimum): all six maps changed (were
# 4771f80b, ae8555e9, f0ecae1e, fe85d601, 3706a5c4, 135c7b94): each pack gains its draft entry
# of SHARE_MINIMUM_NEW_KEYS, appended last.
# 2026-12-16: six sharing Help and tooltip values were updated in every pack.
# Previous value-map prefixes: 6ec6e203, 018d326b, 39306ebb, af5b1376, fb057365, 26d867af.
# 2026-12-16: 7 per-Echo or-better draft entries appended to all six packs.
# Previous value-map prefixes: 8d76ff8f, 6ec6d0a3, f5d42581, 39ed09ad, 84bcf93f, d727baf0.
# 2026-12-20: 3 Or better save-line draft entries appended to all six packs.
# 2026-12-21: help.body.faq_before_reload_answer was updated in every pack.
# Previous value-map prefixes: 3ab68237, 09863534, 2e23736b, b4585e74, 0398da95, 6ae7b0a9.
# 2026-12-22: support window and Help copy wording updated and 3 SUPPORT_COPY_NEW_KEYS drafts appended in every pack.
# Previous value-map prefixes: a316f477, b827eaf5, b1521161, 94a9d6ed, f2cb7aff, 1fb2d81e.
# 2026-12-22 (one support entry): wording updated, View diagnostic logs appended and 3 Log viewer entries retired in every pack.
# Previous value-map prefixes: f429cb01, fc00a4b6, 2f89b9ac, 6a135449, 1688f43b, 93a754cd.
# 2026-12-22 (private copy wording): 5 support window status entries updated in every pack.
# Previous value-map prefixes: 44e54717, 27573146, c87e4134, 76a72a74, 0556d0f5, 2af144b3.
# 2026-12-22: the four Select wait chat lines and help.body.rolling_blocked_2 were reworded in every pack.
# Previous value-map prefixes: cac71880, 0b4752ee, 34e9f275, 5516275d, 75dbd2da, b928f3a8.
# 2026-12-22: help.body.rolling_blocked_2 lost its same-Echo clause in every pack.
# Previous value-map prefixes: 38f2a852, 3163e2e8, af6b78e3, 94850846, 65a96770, debb2bf0.
# 2026-12-24: help.body.start_experimental_backup and command.chat.prototype_intro were reworded in every pack.
# Previous value-map prefixes: 382961d5, d18778fe, 099ff619, 7afee6fc, 2f808725, 6b8ff5d8.
# 2026-12-24: command.chat.prototype_backup was reworded in every pack.
# Previous value-map prefixes: 8980b406, aba7e707, bb375495, 0dca4243, 77a7d59b, 53418c86.
# 2026-12-24: 1 free-pick credit draft entry (ORB_FREE_PICK_NEW_KEYS) appended to all six packs.
# Previous value-map prefixes: f0a2fc98, f6ca652e, 7e1e92a4, c7948165, a293e72c, f97ff8c0.
CURRENT_PACK_VALUE_MAPS = {
    "frFR": "3e20c31b9b2790551432ae62ed5a13abc102a04709bc4ff9318dcdccd037ba1d",
    "deDE": "2def7c8d58720e0e38fe295b67c9f5180b89e2968037275729381bbe4de30a68",
    "esES": "63de5d0b8d651fcc4c51ebbc0782177930d423aeeac9a0ce0c3ecea46490c9ff",
    "plPL": "11a10b27adc15223388401986641b586833e693bf1cc20e026c222a63c23377c",
    "ptBR": "a2ca66387bd43a7c967a82b2394f06283736030e2f41a4d4a7325cf345d8bfe7",
    "ruRU": "7bf520dada2645904d98f49a664430a6e2047e444537290046465bf57f4d32b0",
}
# The actual entry-review declarations: three distinct evidence cohorts, in
# this order, all technical metadata, not fluent human, native, rights or
# whole-pack acceptance. The digest and counts cover the whole list.
CURRENT_DECLARATIONS_SHA256 = "1185f4f7e38c8959f6b155d5df6d2fb3202cc3326d7963d8957108ccaa5198e0"
CURRENT_DECLARED_COUNTS = {"frFR": 110, "deDE": 108, "esES": 90, "plPL": 89, "ptBR": 92, "ruRU": 50}
# Cohort 1, first and unchanged: 529 automated, source-paired
# legitimately_identical records bound to one persisted public review.
ORIGINAL_DECLARATION_COUNT = 529
ORIGINAL_DECLARATIONS_SHA256 = "423115440fc785ce68aaa8f9d2e7b1c96042d6de57b77b84fba93f7a45503bd3"
CURRENT_DECLARATION_REVIEWER = "Codex /root/composition_identical_record_assessment (automated)"
CURRENT_DECLARATION_REFERENCE = "https://github.com/Viscerals/Better-Nexus/issues/148#issuecomment-6532515152"
# Cohort 2, appended: the six neutral {reason}. wrapper templates, declared
# legitimately_identical by an independent automated structural review (not
# a human language review) whose retrieved evidence is a private,
# access-restricted page, not a public reference. It covers these six
# entries only.
NEUTRAL_TEMPLATE_KEY = "orb.assignment.identity_found_reason"
NEUTRAL_TEMPLATE_TEXT = "{reason}."
NEUTRAL_TEMPLATE_REVIEWER = "Codex (independent automated structural review)"
NEUTRAL_TEMPLATE_REFERENCE = "https://chatgpt.com/space/page_f0b6446364f08191b862a37611e463ab"
NEUTRAL_TEMPLATE_DECLARATIONS = [
    {"productId": pack_id, "key": NEUTRAL_TEMPLATE_KEY,
     "translatedTextSha256": "04c74dc81035b63d65156f6027cfb8a4caecb8065b6690dc0587bf7af5eab4bf",
     "reviewer": NEUTRAL_TEMPLATE_REVIEWER, "decision": "legitimately_identical",
     "evidenceReference": NEUTRAL_TEMPLATE_REFERENCE, "status": "declared"}
    for pack_id in ("frFR", "deDE", "esES", "plPL", "ptBR", "ruRU")
]
# Cohort 3, appended: the four frFR Echo quality names stay English by the
# recorded product decision of 2026-11-08 (keep the four labels English;
# nexus.frFR.four_quality_wording_decision/1, SHA-256 fca7226d...), recorded
# as an frFR-only exception in the KEY_CONTEXT.json meaning of each key,
# independent of the unknown client language. Each is declared
# legitimately_identical by the independent entry review named below,
# against the entry-review record referenced below, binding the current
# text hash to that judgment. A declaration is a documented claim only: not
# fluent, native, rights or product-level acceptance.
# Its evidence reference is a private, owner-only retrievable record
# (personal scope, no shares); the catalog checks its https form only and
# never fetches it.
ECHO_QUALITY_REVIEWER = ("Independent automated Nexus quality-name entry review (Claude "
                         "Fable 5.1; Root 01a1b7c5; session 0fb51a00) (automated)")
ECHO_QUALITY_REFERENCE = "https://chatgpt.com/space/page_203bc8a964b88191b2294b8ebab9e794"
ECHO_QUALITY_TEXTS = (
    ("editor.value.quality_common", "Common",
     "309955e00850b8afeb148450c7208585a85f8b652d5c625c777726f44837f69c"),
    ("editor.value.quality_epic", "Epic",
     "a93d389804ee0490f1903ab26500a66a695ce65fa7ecb074d79771857d074355"),
    ("editor.value.quality_legendary", "Legendary",
     "c80b041f5d1d11574f40bd79c2ea8f64cfc47a49c6b8846abed3c294931a7946"),
    ("editor.value.quality_uncommon", "Uncommon",
     "ce9b9e6a2b753fcc9983ec052783411178629695a448d9b8cb4e0f5e5afef843"))
ECHO_QUALITY_DECLARATIONS = [
    {"productId": "frFR", "key": key, "translatedTextSha256": digest,
     "reviewer": ECHO_QUALITY_REVIEWER, "decision": "legitimately_identical",
     "evidenceReference": ECHO_QUALITY_REFERENCE, "status": "declared"}
    for key, _, digest in ECHO_QUALITY_TEXTS
]
# English-identical entries without a declaration, sorted per pack. The eight
# Saved Build labels now differ from their English, the six neutral wrappers
# are declared above, and the four frFR Echo quality names keep their English
# text under the cohort 3 declarations, so no undeclared
# deliberate_english_placeholder entry remains (frFR quality_rare is already
# declared). Every pack's list stays present and empty.
CURRENT_ENGLISH_PLACEHOLDER_KEYS = {
    "frFR": [], "deDE": [], "esES": [], "plPL": [], "ptBR": [], "ruRU": [],
}
CURRENT_OBSERVATION_GATES = {"finalComposition": "PENDING", "finalButtonFit": "PENDING",
                             "m7Span": "PENDING", "fullUiCoverage": "PENDING",
                             "fluentHumanAcceptance": "UNASSIGNED",
                             "nativeAcceptance": "NOT_RUN"}


# Full visible-UI scope (#143-#148): the reviewed catalog holds 4116 English
# meanings (4096 before v33 B/C; the bounded runtime limit is 5120 since v33
# slice A, SCHEMA_MAX_ENTRIES below). The dated 28 above stay first and unchanged; the generated rows that
# follow them are read from KEY_CONTEXT.json with the json module, apart from
# the tool under test, so the English file and the context rows are compared,
# not the tool with itself. Each complete current pack holds an entry for
# every one of them.
# v33 slice A: 4096 is the English and declaration count of exact 35
# (ea812b41). It was 4078 when the context last matched; 18 later meanings
# (CONTEXT_SHAPE legacyMissingKeys) reached English and the declarations
# without context rows. Slice A adds those 18 rows and no meaning, so after A
# English = declarations = context = 4096. Until then every test here that
# reads full_english_oracle() reports the real 18-row gap.
# v39 (B/C RED): the 20 accepted new meanings (v33 PLAN newKeys20: 4 opacity,
# 16 FAQ; SLICE_BC_NEW_KEYS below) are appended after the 4096 in English,
# declaration and context order, so the reviewed catalog holds 4116; the
# bounded runtime limit stays 5120. The v40 B/C sources hold those 20, so
# full_english_oracle() and the sources agree at 4116.
# v47 (2026-11-19, user/coordinator-approved Start/Stop wording): one more
# hand-reviewed Orb meaning, then the Tome checkbox; the obsolete Tome info row is retired (4117 active).
# 2026-11-27 (Russian auto-pick hover): the 15 meanings of the hover of Plan's Auto-pick by rarity
# button and chooser row (RARITY_TOOLTIP_NEW_KEYS below) are appended after those, in English,
# declaration and context order (4132 active). Their English is the English that hover already
# showed from ui/Readout.lua; the bounded runtime limit stays 5120.
# 2026-11-28 (auto-pick choice in every language): the 43 meanings of the chat lines, the
# confirmation, the reasons and the short state words of that choice and of the /nexus leveling
# lines (RARITY_CHOICE_NEW_KEYS below) are appended after those (4175 active). Their English is the
# English those surfaces already showed from ui/Readout.lua and core/Main.lua.
# 2026-11-30 (reachable English): 106 meanings a session in another language showed in English (95 driven, 11 unreached Orb siblings)
# (REACHABLE_ENGLISH_NEW_KEYS below) are appended after those (4281 active).
# 2026-12-02 (one setup route in the coach's Welcome): the 2 meanings of the retired "I already have
# a Saved Build" row (guide.body.welcome_paths_existing_desc, guide.title.welcome_paths_existing_title)
# are removed (4279 active).
# 2026-12-05: guide.body.wishlist_more is retired with the guided setup's row bound (4278 active).
# 2026-12-14 (Settings in four sections): the 3 meanings of SETTINGS_SECTIONS_NEW_KEYS below are
# appended last (4275 active; the six Changelog retirements had left 4272).
# 2026-12-14 (Settings in four sections): the 4 meanings only the paged window showed
# (settings.button.next, settings.button.previous, settings.label.long_setting,
# settings.note.hover_explanation) are retired (4271 active).
# Orbs appends eight independent meanings, taking the combined catalog to 4279.
# Reference retires eight navigation labels, leaving 4271 in the combined catalog.
# 2026-12-15 (private integration): the 7 meanings of Community Builds on request
# (COMMUNITY_ON_REQUEST_NEW_KEYS below) are appended after those (4278 active); the bounded
# runtime limit stays 5120.
# 2026-12-15 (recent Library list): the 4 meanings of the Build Library's older-builds chip
# (RECENT_LIBRARY_NEW_KEYS below) are appended after those (4282 active); the limit stays 5120.
# 2026-12-15 (Reference short topics): 3 Reference meanings retire (the scroll hint and the two
# lines of the Questions summary) and the 16 of REFERENCE_SHORT_NEW_KEYS below are appended last
# (4295 active).
# 2026-12-15 (Share minimum): its 1 meaning (SHARE_MINIMUM_NEW_KEYS below) is appended last (4296 active).
# 2026-12-16 (Per-Echo or-better matching): its 7 meanings (OR_BETTER_NEW_KEYS below) are appended last (4303 active).
# 2026-12-20 (Or better save lines): its 3 meanings (OR_BETTER_SAVE_NEW_KEYS below) are appended last (4306 active).
# 2026-12-22 (support copy): its 3 meanings (SUPPORT_COPY_NEW_KEYS below) are appended last (4309 active).
# 2026-12-22 (one support entry): the View diagnostic logs button joins them and the two Log viewer
# rows and the About topic's own action retire (4307 active).
# 2026-12-24 (free-pick credit): its 1 meaning (ORB_FREE_PICK_NEW_KEYS below) is appended last (4308 active).
CURRENT_FULL_UI_KEYS = 4308


def current_english_oracle():
    """The dated 28-meaning English table from the independent literals, in
    source order: the six historical meanings, the 21 panel meanings, then
    the Options label. The current source holds them first and unchanged."""
    table = {key: english for key, _, english, _ in CURRENT_KEYS}
    if (len(table) != len(CURRENT_KEYS) or len(CURRENT_PANEL_KEYS) != 21
            or len(CURRENT_OPTIONS_KEYS) != 1):
        raise AssertionError("the current key oracle repeats or lacks a key")
    if {key: table[key] for key in CATALOG_CURRENT_ENGLISH} != CATALOG_CURRENT_ENGLISH:
        raise AssertionError("the two historical English literal tables disagree")
    return table


def full_english_oracle():
    """The whole current English table, in source order: the dated 28 of
    current_english_oracle(), then each generated full visible-UI meaning of
    the KEY_CONTEXT.json rows."""
    table = current_english_oracle()
    rows = load_document("KEY_CONTEXT.json")["keys"]
    if [(row["key"], row["english"]) for row in rows[:len(table)]] != list(table.items()):
        raise AssertionError("the dated 28 meanings are not the first, unchanged context rows")
    for row in rows[len(CURRENT_KEYS):]:
        if row["key"] in table:
            raise AssertionError("a generated row repeats a key: " + row["key"])
        table[row["key"]] = row["english"]
    if len(table) != CURRENT_FULL_UI_KEYS:
        raise AssertionError("the current catalog holds %d meanings" % len(table))
    return table


# v33 slice A: the English count (CURRENT_FULL_UI_KEYS; 4096 then, 4116 since
# B/C) is kept apart
# from the protected pack cohort. Root's mechanical key-set measurement of
# exact 35 (PACK_KEY_SHAPE: counts and key sets only, no translated value read)
# shows each of the six current packs holding 4078 entries, the historical
# translated cohort, and lacking exactly the 18 English meanings below, with no
# extra key. The documented contract of tools/l10n_catalog.py allows a valid
# partial pack: a missing entry is reported as missing (technicalCatalog
# entryPresence 'PARTIAL') and resolves to the English base, never as a
# translation. This records that measured state only. It does not bless any
# other missing key, deliver or review a translation, or close the coverage,
# language or native gates, which stay OPEN. A pack that loses a cohort key,
# gains any key or lacks any other English key fails, and the cohort's order
# and exact value-map pins (CURRENT_PACK_VALUE_MAPS) differ only by the retired Tome info row.
# 2026-12-02 (one setup route in the coach's Welcome): the 2 meanings of the retired "I already have
# a Saved Build" row leave the cohort with the English and every pack (4075).
# 2026-12-05: guide.body.wishlist_more leaves the cohort with the English and every pack (4074).
# 2026-12-14 (Settings in four sections): the 4 retired paged-window meanings leave the cohort
# with the English and every pack (4064; the six Changelog retirements had left 4068).
# Reference also retires eight cohort meanings.
# 2026-12-15 (Reference short topics): three more Reference meanings leave the cohort with the
# English and every pack (4053).
# 2026-12-22 (one support entry): the two Log viewer rows and the About topic's own action leave the
# cohort with the English and every pack (4050).
CURRENT_PACK_COHORT_KEYS = 4050
SLICE_A_PACK_MISSING_KEYS = (
    "command.chat.reference_random_roll", "command.chat.reference_random_roll_limits",
    "command.chat.reference_random_roll_rule", "editor.button.rarity_mode",
    "editor.chat.manage_restored_from_first_run", "editor.menu.rarity_mode",
    "editor.menu.rarity_mode_state", "panel.button.hub_builds", "panel.button.hub_wishlist",
    "panel.heading.your_offers", "panel.label.offer_wrong_quality",
    "panel.value.wishlist_rarity_mode", "readout.body.scope_random_roll",
    "readout.body.scope_random_roll_limits", "readout.body.scope_random_roll_rule",
    "readout.menu.random_roll", "readout.menu.random_roll_limits",
    "readout.menu.random_roll_rule",
)
# v39 (B/C): the 20 accepted new meanings, in their appended order. No pack
# holds them until competent translations are delivered (no Pack is written
# here), so each pack then lacks exactly these 20 and the 18 above (38). That
# is the expected partial state only: coverage, language and native gates stay
# OPEN, and no other missing key is accepted.
SLICE_BC_NEW_KEYS = (
    "theme.menu.opacity_choice", "theme.menu.opacity_default", "theme.menu.unknown_opacity",
    "theme.tooltip.opacity",
    "help.label.faq_echo_not_counted_question", "help.body.faq_echo_not_counted_answer",
    "help.label.faq_orb_start_maximum_question", "help.body.faq_orb_start_maximum_answer",
    "help.label.faq_orb_blocked_question", "help.body.faq_orb_blocked_answer",
    "help.label.faq_auto_replace_build_question", "help.body.faq_auto_replace_build_answer",
    "help.label.faq_hidden_panel_reload_question", "help.body.faq_hidden_panel_reload_answer",
    "help.label.faq_library_empty_question", "help.body.faq_library_empty_answer",
    "help.label.faq_before_reload_question", "help.body.faq_before_reload_answer",
    "help.label.faq_random_roll_leveling_question", "help.body.faq_random_roll_leveling_answer",
)
# v47 (2026-11-19, user/coordinator-approved Start/Stop wording): one new
# hand-reviewed meaning appended after the B/C cohort; no pack holds it yet
# (it shows English), so each pack lacks 40 including the Tome checkbox.
V47_AND_TOME_NEW_KEYS = ("orb.status.run_until_goal", "readout.menu.auto_manage_tomes")
# 2026-11-27 (Russian auto-pick hover): the 15 meanings of that hover, in their appended order.
# Only ruRU holds them (draft_unreviewed, PACK_COMPLETE_IDS); each other pack lacks them and
# shows their English, so each of those five lacks 55.
RARITY_TOOLTIP_NEW_KEYS = (
    "editor.tooltip.rarity_heading", "editor.tooltip.rarity_rule",
    "editor.tooltip.rarity_state_off", "editor.tooltip.rarity_state_running",
    "editor.tooltip.rarity_state_assigned", "editor.tooltip.rarity_state_unknown",
    "editor.tooltip.rarity_state_level", "editor.tooltip.rarity_state_no_permission",
    "editor.tooltip.rarity_state_paused", "editor.tooltip.rarity_state_auto_off",
    "editor.tooltip.rarity_state_waiting", "editor.tooltip.rarity_select",
    "editor.tooltip.rarity_deselect", "editor.tooltip.rarity_target_first_run",
    "editor.tooltip.rarity_target_unknown",
)
# 2026-11-28 (auto-pick choice in every language): the 43 meanings of that choice and of the
# /nexus leveling lines, in their appended order. Every pack holds a draft entry for each
# (draft_unreviewed, PACK_COMPLETE_IDS); they are outside the protected cohort like the 55 above.
RARITY_CHOICE_NEW_KEYS = (
    "journal.chat.rarity_selected", "journal.chat.rarity_unconfirmed",
    "journal.chat.rarity_unknown", "journal.chat.rarity_deselected", "journal.chat.rarity_changed",
    "journal.chat.rarity_owner_changed", "journal.chat.rarity_write_failed",
    "journal.chat.rarity_option_failed", "journal.chat.rarity_option_failed_removed",
    "journal.chat.rarity_auto_stopped", "journal.chat.rarity_auto_not_stopped",
    "journal.chat.rarity_pending_save", "journal.chat.rarity_consent_unavailable",
    "journal.popup.rarity_unassign", "journal.popup.rarity_keep", "journal.popup.rarity_select",
    "journal.popup.rarity_auto_off", "journal.popup.rarity_auto_on",
    "journal.button.rarity_confirm", "journal.value.rarity_reason_loading",
    "journal.value.rarity_reason_restoring", "journal.value.rarity_reason_unavailable",
    "journal.value.rarity_reason_empty_slot", "journal.value.rarity_reason_first_run_plan",
    "journal.value.rarity_reason_first_run_plan_pending",
    "journal.value.rarity_reason_no_saved_build", "journal.value.rarity_reason_owner",
    "journal.value.rarity_reason_not_confirmed", "journal.value.rarity_reason_unreadable",
    "editor.value.rarity_short_running", "editor.value.rarity_short_assigned",
    "editor.value.rarity_short_unknown", "editor.value.rarity_short_level",
    "editor.value.rarity_short_no_permission", "editor.value.rarity_short_paused",
    "editor.value.rarity_short_auto_off", "editor.value.rarity_short_waiting",
    "command.chat.leveling_usage", "command.chat.leveling_state_on",
    "command.chat.leveling_state_off", "command.chat.leveling_state_on_session",
    "command.chat.leveling_state_off_session", "command.chat.leveling_explanation",
)
# 2026-11-30 (reachable English): 106 meanings (level-1 Echo Tome dialog, Orb run reasons, Random Roll
# and Auto reasons, Echo Journal and Wishlist editor refusals), in their appended order. Every pack
# holds a draft entry for each (draft_unreviewed); they are outside the protected cohort.
REACHABLE_ENGLISH_NEW_KEYS = (
    "automation.popup.tome_prompt", "automation.popup.tome_progress",
    "automation.popup.tome_stalled", "automation.popup.tome_done", "automation.button.tome_ok",
    "automation.button.tome_hide", "orb.runtime.auto_wait_offer",
    "orb.runtime.auto_wait_redrawn_offer", "orb.runtime.auto_wait_chosen_echo",
    "orb.runtime.auto_no_answer", "orb.runtime.auto_stopped", "orb.runtime.auto_orb_spent",
    "orb.runtime.auto_offer_redrawn", "orb.runtime.auto_echo_chosen",
    "orb.runtime.auto_paused_resume_first", "orb.runtime.auto_paused_no_action",
    "orb.runtime.auto_wait_after_loading", "orb.runtime.auto_choice_left_to_you",
    "orb.runtime.auto_wait_pending_action", "orb.runtime.auto_loadout_changed",
    "orb.runtime.auto_pick_refused_offer", "orb.runtime.auto_pick_refused_choice",
    "orb.runtime.auto_no_orbs_to_redraw", "orb.runtime.auto_no_redraw_on_client",
    "orb.runtime.auto_redraw_not_allowed", "orb.adapter.choice_memory_card",
    "orb.adapter.client_spec_draw", "orb.adapter.redraw_call_failed",
    "orb.runtime.auto_unavailable", "orb.runtime.auto_ownership_lost",
    "orb.runtime.auto_assign_wishlist_first", "orb.runtime.auto_request_refused",
    "orb.runtime.auto_request_refused_unsent", "orb.runtime.auto_request_unknown",
    "orb.runtime.auto_state_unreadable", "orb.adapter.choice_not_three_cards",
    "orb.adapter.spend_choice_open", "orb.adapter.client_unreadable",
    "orb.adapter.redraw_state_check_failed", "automation.status.random_roll_idle_level1",
    "automation.status.random_roll_stopped_level80",
    "automation.status.random_roll_stopped_level80_sent", "automation.status.level_unknown",
    "automation.status.save_unavailable", "automation.chat.save_unavailable",
    "automation.reason.random_roll_highest_rarity", "automation.reason.random_roll_not_clean_board",
    "automation.reason.random_roll_two_rarities", "automation.reason.random_roll_rarity_unknown",
    "automation.reason.random_roll_wait_pending_pick_count",
    "automation.reason.random_roll_wait_three_card_board",
    "automation.reason.random_roll_wait_action_confirmation",
    "automation.reason.random_roll_wait_pick_window",
    "automation.reason.random_roll_orb_active_or_unknown",
    "automation.reason.random_roll_wait_owned_sync",
    "automation.reason.random_roll_wait_unassigned", "automation.reason.random_roll_wait_loading",
    "automation.reason.random_roll_wait_restoring",
    "automation.reason.random_roll_wait_unavailable", "automation.reason.assign_wishlist",
    "automation.reason.wait_locked_echo_state", "automation.reason.wait_action_confirmation",
    "automation.reason.wait_pick_window", "automation.reason.souvenir_reveal",
    "automation.reason.souvenir_reveal_sent", "automation.reason.souvenir_player_choice",
    "automation.reason.auto_off", "automation.reason.nothing_holds",
    "automation.reason.game_action_pending", "automation.reason.hold_manual_mode",
    "automation.reason.hold_loading_screen", "automation.reason.hold_settling",
    "automation.reason.hold_user_acting", "automation.reason.hold_client_auto_accept",
    "automation.reason.hold_other_addon", "automation.value.action_take",
    "automation.value.action_banish", "automation.value.action_freeze",
    "automation.value.action_reroll", "automation.value.action_reveal",
    "automation.value.intent_submitted", "automation.value.intent_uncertain",
    "automation.value.intent_expired", "automation.value.intent_rejected",
    "automation.value.no_improvement_farther", "automation.value.no_improvement_no_exact_gain",
    "automation.status.action_wait", "automation.reason.action_result_wait",
    "automation.reason.action_refused", "automation.reason.world_pending",
    "automation.status.loadout_empty", "automation.status.loadout_unassigned",
    "editor.reason.that_saved_build_changed_or_could_not_be_read",
    "editor.reason.wishlist_changed_refresh_and_try_again",
    "editor.reason.wishlist_identity_is_ambiguous_refresh",
    "editor.notify.server_slot_refused_entries", "editor.notify.apply_refused_entries",
    "editor.notify.note_saved_format_read_only", "editor.notify.note_saved_format_invalid",
    "editor.value.write_reason_saved_format", "editor.value.write_reason_database",
    "editor.value.write_reason_identity", "editor.value.write_reason_lifecycle",
    "editor.value.write_reason_migration_marker", "editor.value.write_reason_container",
    "editor.value.write_reason_row",
)
# 2026-12-14 (Settings in four sections): the read-only Now box heading and the two new section
# names of the Nexus Options window, in their appended order. Every pack holds a draft entry for
# each (draft_unreviewed); they are outside the protected cohort.
SETTINGS_SECTIONS_NEW_KEYS = (
    "settings.label.now", "settings.label.section_look", "settings.label.section_sharing",
)

# Orb Start needs and History scope: one draft entry per key in each pack.
ORB_START_NEEDS_NEW_KEYS = (
    "orb.heading.start_needs",
    "orb.label.need_wishlist",
    "orb.label.need_orb",
    "orb.label.need_source",
    "orb.status.need_met",
    "orb.status.need_missing",
    "orb.status.need_source_waits",
    "orb.body.history_scope",
)

# 2026-12-14 (Community Builds on request): 7 meanings (the Load action and "Not loaded" title of the
# shared-view startup window, its state sentence, body and saved-build count, and the Options row
# with its note), in their appended order. Every pack holds a draft entry for each
# (draft_unreviewed); they are outside the protected cohort.
COMMUNITY_ON_REQUEST_NEW_KEYS = (
    "library.button.startup_load_community", "library.status.startup_not_loaded",
    "loading.status.community_not_loaded", "loading.body.community_on_request",
    "loading.status.community_held_count", "settings.label.community_on_request",
    "settings.note.community_on_request",
)
# 2026-12-15 (recent Library list): 4 meanings (the older-builds chip of the Build Library's filter
# row: its offer with a count, its label once the older builds are shown, its statement that a
# search includes them, and its hover), in their appended order. Every pack holds a draft entry
# for each (draft_unreviewed); they are outside the protected cohort.
RECENT_LIBRARY_NEW_KEYS = (
    "library.button.show_older_builds", "library.label.older_builds_shown",
    "library.label.search_includes_older", "library.tooltip.recent_list",
)
# 2026-12-15 (Reference short topics): 16 meanings (the Reference list's label, the label before a
# topic's action, Show details / Hide details, five short questions with their answers, the Orbs
# topic's Stop line and the Sync manual's on-request paragraph), in their appended order. Every
# pack holds a draft entry for each (draft_unreviewed); they are outside the protected cohort.
REFERENCE_SHORT_NEW_KEYS = (
    "help.label.reference_group", "help.label.in_game", "help.button.details_show",
    "help.button.details_hide", "help.label.short_faq_next_question",
    "help.body.short_faq_next_answer", "help.label.short_faq_assign_question",
    "help.body.short_faq_assign_answer", "help.label.short_faq_auto_off_question",
    "help.body.short_faq_auto_off_answer", "help.label.short_faq_sends_question",
    "help.body.short_faq_sends_answer", "help.label.short_faq_orb_start_question",
    "help.body.short_faq_orb_start_answer", "help.body.topic_orbs_stop",
    "help.body.sharing_sync_on_request",
)
# 2026-12-15 (Share minimum): the refusal text of a Share below 31 ordinary Echo copies, appended
# last. Every pack holds a draft entry for it (draft_unreviewed); it is outside the protected cohort.
SHARE_MINIMUM_NEW_KEYS = ("library.error.share_min_echoes",)
# 2026-12-16 (Per-Echo or-better matching): 7 meanings for the per-Echo Exact / Or better button
# in the Wishlist editor and the local-only export/share notices, appended last. Every pack holds
# a draft entry for each (draft_unreviewed); they are outside the protected cohort.
OR_BETTER_NEW_KEYS = (
    "editor.button.match_exact",
    "editor.button.match_or_better",
    "editor.tooltip.or_better_heading",
    "editor.tooltip.or_better_common_body",
    "editor.tooltip.or_better_uncommon_body",
    "wishlist.status.export_or_better_omitted",
    "library.status.share_or_better_omitted",
)
# 2026-12-20 (Or better save lines): the 3 Wishlist editor save lines about the Or better choices of
# a save, appended last. Every pack holds a draft entry for each (draft_unreviewed); they are outside
# the protected cohort.
OR_BETTER_SAVE_NEW_KEYS = (
    "editor.notify.saved_session_only_or_better",
    "editor.notify.saved_or_better_not_stored",
    "editor.notify.saved_or_better_assignment_only",
)
# 2026-12-22 (support copy): 4 texts of the Support report window, appended last. Every pack holds a
# draft entry for each (draft_unreviewed); they are outside the protected cohort.
SUPPORT_COPY_NEW_KEYS = (
    "support.button.copy_folder_path",
    "support.status.copy_folder_note",
    "support.status.private_copy_note",
    "support.button.view_diagnostic_logs",
)
# 2026-12-24 (free-pick credit): the end reason of an Orb run whose accepted free pick the game does
# not list, appended last. Every pack holds a draft entry (draft_unreviewed), outside the cohort.
ORB_FREE_PICK_NEW_KEYS = ("orb.runtime.auto_free_pick_not_listed",)
PACK_MISSING_KEYS = tuple(sorted(SLICE_A_PACK_MISSING_KEYS + SLICE_BC_NEW_KEYS + V47_AND_TOME_NEW_KEYS
                                 + RARITY_TOOLTIP_NEW_KEYS + RARITY_CHOICE_NEW_KEYS
                                 + REACHABLE_ENGLISH_NEW_KEYS + SETTINGS_SECTIONS_NEW_KEYS
                                 + ORB_START_NEEDS_NEW_KEYS + COMMUNITY_ON_REQUEST_NEW_KEYS
                                 + RECENT_LIBRARY_NEW_KEYS + REFERENCE_SHORT_NEW_KEYS
                                 + SHARE_MINIMUM_NEW_KEYS + OR_BETTER_NEW_KEYS
                                 + OR_BETTER_SAVE_NEW_KEYS + SUPPORT_COPY_NEW_KEYS
                                 + ORB_FREE_PICK_NEW_KEYS))


def current_pack_cohort(oracle):
    """The protected pack cohort: every current English key of the oracle
    except the 258 added after it (18 legacy, 20 B/C, 1 v47, 1 Tome checkbox, 15 of the
    auto-pick hover, 43 of the auto-pick choice, 106 of the reachable English, 3 of the Settings
    sections, 8 of the Orb window, 7 of Community Builds on request, 4 of the recent Library
    list, 16 of the Reference's short topics, 1 of the Share minimum, 7 of Per-Echo or-better
    matching, 3 of its save lines, 4 of the support copy and 1 of the free-pick credit), in English (context) order."""
    missing = set(PACK_MISSING_KEYS)
    if (len(SLICE_A_PACK_MISSING_KEYS) != 18 or len(SLICE_BC_NEW_KEYS) != 20 or len(V47_AND_TOME_NEW_KEYS) != 2
            or len(RARITY_TOOLTIP_NEW_KEYS) != 15 or len(RARITY_CHOICE_NEW_KEYS) != 43
            or len(REACHABLE_ENGLISH_NEW_KEYS) != 106 or len(SETTINGS_SECTIONS_NEW_KEYS) != 3
            or len(ORB_START_NEEDS_NEW_KEYS) != 8 or len(COMMUNITY_ON_REQUEST_NEW_KEYS) != 7
            or len(RECENT_LIBRARY_NEW_KEYS) != 4 or len(REFERENCE_SHORT_NEW_KEYS) != 16
            or len(SHARE_MINIMUM_NEW_KEYS) != 1 or len(OR_BETTER_NEW_KEYS) != 7
            or len(OR_BETTER_SAVE_NEW_KEYS) != 3 or len(SUPPORT_COPY_NEW_KEYS) != 4
            or len(ORB_FREE_PICK_NEW_KEYS) != 1 or len(missing) != 258 or not missing <= set(oracle)):
        raise AssertionError("the expected missing keys are 258 distinct current English keys")
    cohort = [key for key in oracle if key not in missing]
    if len(cohort) != CURRENT_PACK_COHORT_KEYS:
        raise AssertionError("the protected pack cohort holds %d keys" % len(cohort))
    return cohort


# 2026-11-27 (Russian UI completion, then the auto-pick hover): ruRU alone holds
# a draft entry for each of the 55 keys of PACK_MISSING_KEYS, so it holds every
# current English key, in English order (CURRENT_FULL_UI_KEYS entries). The
# other five packs are unchanged: each is still the protected cohort and lacks
# exactly those 55. The 55 Russian entries are draft_unreviewed like the rest of the pack:
# no entry-review declaration, language, rights or native gate is changed.
# 2026-11-28 (all languages): frFR, deDE, esES, plPL and ptBR now hold a draft
# entry for each of those 55 too (draft_unreviewed, in English order), so every
# pack holds every current English key and none is missing anywhere. The
# protected cohort of each of those five is unchanged apart from the refreshed
# entries recorded at CURRENT_PACK_VALUE_MAPS; no entry-review declaration,
# language, rights or native gate is changed. The 43 meanings of the auto-pick
# choice (RARITY_CHOICE_NEW_KEYS, the same day) have a draft entry in every
# pack from the start.
PACK_COMPLETE_IDS = ("frFR", "deDE", "esES", "plPL", "ptBR", "ruRU")


def pack_missing_keys(pack_id):
    """The sorted English keys pack_id lacks: none for a complete pack
    (PACK_COMPLETE_IDS), else the 55 of PACK_MISSING_KEYS."""
    return [] if pack_id in PACK_COMPLETE_IDS else sorted(PACK_MISSING_KEYS)


def pack_cohort(oracle, pack_id):
    """The keys pack_id holds, in English (context) order: every key of the
    oracle for a complete pack, else the protected cohort."""
    cohort = current_pack_cohort(oracle)
    return list(oracle) if pack_id in PACK_COMPLETE_IDS else cohort


def pack_entry_count(pack_id):
    """The literal entry count of pack_id."""
    return CURRENT_FULL_UI_KEYS if pack_id in PACK_COMPLETE_IDS else CURRENT_PACK_COHORT_KEYS


# v43 (review S2): the Main panel (HUD) family adoption, restated here as
# literals, apart from KEY_CONTEXT.json and from the tool under test. Before
# v43 the family adopted 569 keys, in this order: the dated 23
# (CURRENT_HUD_ADOPTED_KEYS), the 166 generated HUD keys below (sorted), then
# the 380 generated panel keys below. The accepted v33 PLAN adds the 4 opacity
# meanings of ui/Theme.lua (a path of this family) next to their theme.*
# siblings, in the sorted position of the 166 (HUD_OPACITY_PLACEMENT), so the
# family adopted 573. The Tome checkbox replaced the obsolete Tome info row
# without moving other keys, so there were still 573; the retired Log viewer row leaves 572. The Help family stays [],
# so the 16 FAQ meanings belong to no family. Adoption is not coverage: the
# new meanings have no pack entry, and every family status stays PENDING.
HUD_FULL_UI_ADOPTED_KEYS = [
    "callboard.heading.rewards_by_difficulty", "callboard.label.difficulty_hc1",
    "callboard.label.difficulty_hc2", "callboard.label.difficulty_hc3",
    "callboard.label.difficulty_hc4", "callboard.label.difficulty_hc5",
    "callboard.label.difficulty_normal", "callboard.status.failed",
    "callboard.status.ready_turn_in", "callboard.tooltip.higher_difficulty_rewards",
    "callboard.tooltip.rewards_unavailable", "callboard.value.reward_ash",
    "callboard.value.reward_xp", "layout.button.orb_mini_panel", "layout.button.orb_mini_short",
    "readout.body.recommendation_target", "readout.body.scope_activate",
    "readout.body.scope_auto_off", "readout.body.scope_auto_on", "readout.body.scope_banish",
    "readout.body.scope_freeze", "readout.body.scope_intro", "readout.body.scope_lock",
    "readout.body.scope_orbs", "readout.body.scope_paused_because",
    "readout.body.scope_read_only", "readout.body.scope_reroll", "readout.body.scope_save",
    "readout.body.scope_take", "readout.body.scope_tomes", "readout.body.take_target",
    "readout.body.tome_permission", "readout.heading.auto_on", "readout.heading.offer",
    "readout.heading.offer_auto_on", "readout.heading.offer_auto_on_short",
    "readout.heading.offer_short", "readout.heading.offer_you_choose",
    "readout.heading.offer_you_choose_short", "readout.heading.waiting_offer_data",
    "readout.heading.you_choose", "readout.label.guaranteed_offer", "readout.label.offer_freeze",
    "readout.label.offer_pick", "readout.label.offer_recommended", "readout.menu.activate_never",
    "readout.menu.allow_freeze", "readout.menu.allow_reroll", "readout.menu.auto_reference",
    "readout.menu.auto_selected_off", "readout.menu.auto_selected_on",
    "readout.menu.auto_settings_title", "readout.menu.banish", "readout.menu.lock_echoes",
    "readout.menu.orb_never", "readout.menu.read_only", "readout.menu.save_run",
    "readout.menu.take_needed", "readout.note.auto_on_scope",
    "readout.note.waiting_offer_data", "readout.status.auto_refused",
    "readout.status.auto_refused_orb", "readout.status.auto_refused_status",
    "readout.status.auto_refused_warning", "readout.status.charges_estimated",
    "readout.status.charges_full", "readout.status.help_client_auto_accept",
    "readout.status.help_continues", "readout.status.help_disable_addon",
    "readout.status.help_orb", "readout.status.help_point_auto",
    "readout.status.help_wait_without_choosing", "readout.status.hold_client_auto_accept",
    "readout.status.hold_loading_screen", "readout.status.hold_manual",
    "readout.status.hold_other_addon", "readout.status.hold_settling",
    "readout.status.hold_user_acting", "readout.status.idle", "readout.status.level_prefixed",
    "readout.status.no_wishlist_advisor", "readout.status.paused_reason",
    "readout.status.paused_with_hint", "readout.status.state_awaiting",
    "readout.status.state_choice", "readout.status.state_confirmed",
    "readout.status.state_estimated", "readout.status.state_loading",
    "readout.status.state_not_sent", "readout.status.state_offer", "readout.status.state_paused",
    "readout.status.state_ready", "readout.status.state_refused",
    "readout.status.state_requested", "readout.status.state_sent",
    "readout.status.state_spend_unconfirmed", "readout.status.state_stale",
    "readout.status.state_stored", "readout.status.state_unavailable",
    "readout.status.state_unconfirmed", "readout.status.state_unknown",
    "readout.status.state_with_detail", "readout.status.waiting_echo_data",
    "readout.tooltip.charges_legend_auto", "readout.tooltip.charges_legend_estimated",
    "readout.tooltip.charges_legend_letters", "readout.tooltip.charges_legend_unknown",
    "readout.value.echo_with_quality", "readout.value.quality_common",
    "readout.value.quality_epic", "readout.value.quality_guaranteed",
    "readout.value.quality_legendary", "readout.value.quality_rare",
    "readout.value.quality_uncommon", "readout.value.quality_unknown",
    "readout.value.queue_entry", "readout.value.queue_wanted", "readout.value.setting_not_set",
    "readout.value.setting_off", "readout.value.setting_on",
    "readout.value.setting_unset_acts_off", "readout.value.setting_unset_acts_on",
    "server.chat.hardcore_menu_unavailable", "theme.chat.appearance_applied",
    "theme.chat.colour_unavailable", "theme.chat.style_unavailable",
    "theme.label.palette_amethyst", "theme.label.palette_auric", "theme.label.palette_ember",
    "theme.label.palette_emerald", "theme.label.palette_graphite",
    "theme.label.palette_sapphire", "theme.label.style_slate", "theme.label.style_vista",
    "theme.menu.colour_choice", "theme.menu.colour_default", "theme.menu.colour_title",
    "theme.menu.style_default", "theme.menu.style_title", "theme.menu.unknown_colour",
    "theme.menu.unknown_style", "theme.status.outcome_database_loading",
    "theme.status.outcome_owner_unavailable", "theme.status.outcome_saved",
    "theme.status.outcome_session_read_only", "theme.tooltip.appearance_help",
    "theme.tooltip.style_slate", "theme.tooltip.style_vista", "theme.value.hue_blue",
    "theme.value.hue_gold", "theme.value.hue_gray", "theme.value.hue_green",
    "theme.value.hue_orange", "theme.value.hue_purple", "theme.value.summary",
    "unit_tooltip.label.build_author", "unit_tooltip.label.leaderboard_rank",
    "unit_tooltip.label.network_peer", "unit_tooltip.label.nexus_user",
    "unit_tooltip.value.category_dummy", "unit_tooltip.value.category_lk",
    "unit_tooltip.value.rank_nd", "unit_tooltip.value.rank_rd", "unit_tooltip.value.rank_st",
    "unit_tooltip.value.rank_th",
]
HUD_PANEL_ADOPTED_KEYS = [
    "panel.body.auto_detail_heading", "panel.body.auto_detail_off",
    "panel.body.auto_detail_off_wishlist", "panel.body.auto_detail_paused_because",
    "panel.body.auto_detail_separate", "panel.body.auto_detail_when_on",
    "panel.body.complete_named", "panel.body.complete_unnamed", "panel.body.extra_list_none",
    "panel.body.extra_list_not_known", "panel.body.extra_list_note",
    "panel.body.setup_assign_or_create", "panel.body.setup_waiting", "panel.button.auto_off",
    "panel.button.auto_on", "panel.button.auto_unknown", "panel.button.change_wishlist",
    "panel.button.close_extra_list", "panel.button.details_hide", "panel.button.details_show",
    "panel.button.explore", "panel.button.open_orbs", "panel.button.orb_mini",
    "panel.button.orb_mini_short", "panel.button.orb_open", "panel.button.orbs",
    "panel.button.plan", "panel.button.resume", "panel.chat.assignment_button_missing",
    "panel.chat.language_already_active", "panel.chat.language_already_session",
    "panel.chat.language_refused", "panel.chat.language_saved",
    "panel.chat.language_saved_next_reload", "panel.chat.language_session_only",
    "panel.chat.language_unchanged", "panel.chat.language_unconfirmed",
    "panel.chat.my_builds_button_missing", "panel.chat.panel_hidden",
    "panel.chat.panel_hidden_restore", "panel.chat.pause_failed",
    "panel.chat.pause_reason_error", "panel.chat.pause_reason_unavailable",
    "panel.chat.pause_reason_unconfirmed", "panel.chat.plan_action_open",
    "panel.chat.plan_not_reopened", "panel.chat.plan_protection_unavailable",
    "panel.chat.plan_resume_draft", "panel.chat.resume_failed",
    "panel.chat.setup_information_unavailable", "panel.chat.setup_information_warning_open",
    "panel.chat.setup_welcome_unavailable", "panel.chat.setup_welcome_warning_open",
    "panel.chat.support_report_not_loaded", "panel.heading.callboard",
    "panel.heading.dps_records", "panel.heading.lich_king", "panel.heading.missing_tomes",
    "panel.heading.missing_tomes_stacked", "panel.heading.training_dummy",
    "panel.label.active_prefix", "panel.label.ash_short", "panel.label.auto_state_off",
    "panel.label.auto_state_on", "panel.label.auto_state_unknown", "panel.label.best_dps_dummy",
    "panel.label.best_dps_lk", "panel.label.best_dps_none", "panel.label.best_known",
    "panel.label.best_known_same_build", "panel.label.callboard_no_details",
    "panel.label.callboard_objective", "panel.label.context_build",
    "panel.label.context_wishlist", "panel.label.cue_empty", "panel.label.cue_not_known",
    "panel.label.cue_preview", "panel.label.cue_unconfirmed", "panel.label.difficulty_fallback",
    "panel.label.dummy_best", "panel.label.extra_list_not_current", "panel.label.freeze_tag",
    "panel.label.lich_king_best", "panel.label.more_count", "panel.label.more_count_show_all",
    "panel.label.no_extra_copies", "panel.label.no_remaining_demand",
    "panel.label.play_extra_copies", "panel.label.play_locked_targets",
    "panel.label.play_missing_tomes", "panel.label.play_still_needed", "panel.label.preview_tag",
    "panel.label.slot_number", "panel.label.soul_ash", "panel.label.target_build_copies",
    "panel.label.title_paused", "panel.label.your_best", "panel.label.your_best_dps",
    "panel.label.your_dummy", "panel.label.your_lich_king", "panel.label.yours",
    "panel.label.yours_training_dummy", "panel.menu.appearance", "panel.menu.assign_wishlist",
    "panel.menu.auto_explained", "panel.menu.automation_settings",
    "panel.menu.automation_unavailable", "panel.menu.build_library",
    "panel.menu.dps_records_hide", "panel.menu.dps_records_show", "panel.menu.explore_title",
    "panel.menu.faq", "panel.menu.hud_not_known", "panel.menu.hud_use_nexus_now_server",
    "panel.menu.hud_use_nexus_undetected", "panel.menu.hud_use_server_now_nexus",
    "panel.menu.hud_use_server_undetected", "panel.menu.language", "panel.menu.language_active",
    "panel.menu.language_automatic", "panel.menu.language_in_use", "panel.menu.language_row",
    "panel.menu.language_row_pending", "panel.menu.language_saved_after_reload",
    "panel.menu.language_title", "panel.menu.leaderboard",
    "panel.menu.more_windows", "panel.menu.my_builds_game_page", "panel.menu.notices_announce",
    "panel.menu.notices_announce_when_on", "panel.menu.notices_off", "panel.menu.notices_on",
    "panel.menu.notices_row_off", "panel.menu.notices_row_on_stable",
    "panel.menu.notices_row_on_test", "panel.menu.notices_stable_and_test",
    "panel.menu.notices_stable_only", "panel.menu.notices_title",
    "panel.menu.notices_unavailable", "panel.menu.open_releases", "panel.menu.open_settings",
    "panel.menu.orbs", "panel.menu.pause_not_available", "panel.menu.pause_session",
    "panel.menu.plan_title", "panel.menu.reference", "panel.menu.reset_position",
    "panel.menu.resume_nexus", "panel.menu.section_help", "panel.menu.section_notices",
    "panel.menu.section_panel", "panel.menu.section_session", "panel.menu.section_settings",
    "panel.menu.session_pause_unreadable", "panel.menu.setup_checklist",
    "panel.menu.setup_information", "panel.menu.setup_welcome", "panel.menu.size_larger",
    "panel.menu.size_reduced", "panel.menu.size_reset", "panel.menu.size_row",
    "panel.menu.size_smaller", "panel.menu.support_report", "panel.menu.wishlist_editor",
    "panel.note.best_known_scope", "panel.note.language_automatic",
    "panel.note.language_changes_unavailable", "panel.note.language_reload",
    "panel.note.language_saved_unsupported", "panel.note.language_scope",
    "panel.note.language_session_only", "panel.note.pause_scope",
    "panel.note.pause_sent_may_finish", "panel.note.plan_opens_only",
    "panel.note.resume_auto_continues", "panel.note.resume_orb_stays_paused",
    "panel.note.shared_records_scope", "panel.popup.close", "panel.popup.releases_copy_address",
    "panel.status.auto_stayed_off", "panel.status.extra_list_stale",
    "panel.status.language_reason_authority", "panel.status.language_reason_capacity",
    "panel.status.language_reason_drift", "panel.status.language_reason_failed",
    "panel.status.language_reason_invalid", "panel.status.language_reason_read_only",
    "panel.status.language_reason_refused", "panel.status.language_reason_startup",
    "panel.status.orb_action_before_reload", "panel.status.orb_action_may_settle",
    "panel.status.orb_earlier_unresolved", "panel.status.orb_none_approved",
    "panel.status.orb_not_read_session", "panel.status.orb_not_read_yet",
    "panel.status.orb_run", "panel.status.orb_state_not_recorded",
    "panel.status.orb_state_undescribed", "panel.status.orb_unreadable",
    "panel.status.pause_unknown", "panel.status.pause_unreadable_banner",
    "panel.status.pause_unreadable_note", "panel.status.paused_banner",
    "panel.status.paused_banner_note", "panel.status.roll_auto_off_you_choose",
    "panel.status.roll_auto_rechecking", "panel.status.roll_auto_waiting",
    "panel.status.roll_nexus_paused", "panel.status.roll_recommendation_preview",
    "panel.status.roll_recommendations_active", "panel.status.roll_status",
    "panel.status.roll_you_choose", "panel.status.setup_assign", "panel.status.setup_restoring",
    "panel.status.setup_unavailable", "panel.status.shared_data",
    "panel.status.shared_data_failed", "panel.status.shared_data_local_ready",
    "panel.status.shared_data_local_wait", "panel.status.shared_data_short",
    "panel.status.wishlist_complete", "panel.title.extra_list_count",
    "panel.title.extra_list_none", "panel.title.extra_list_not_known",
    "panel.tooltip.appearance_title", "panel.tooltip.auto_consequence",
    "panel.tooltip.auto_explained_body", "panel.tooltip.auto_explained_title",
    "panel.tooltip.auto_full_details", "panel.tooltip.auto_now",
    "panel.tooltip.auto_now_pause_unknown", "panel.tooltip.auto_now_reason",
    "panel.tooltip.auto_now_session_paused", "panel.tooltip.auto_off_action",
    "panel.tooltip.auto_off_state", "panel.tooltip.auto_on_action",
    "panel.tooltip.auto_on_held", "panel.tooltip.auto_on_held_action",
    "panel.tooltip.auto_on_state", "panel.tooltip.auto_paused_continue",
    "panel.tooltip.auto_paused_session", "panel.tooltip.auto_refused_action",
    "panel.tooltip.auto_refused_last_click", "panel.tooltip.auto_title",
    "panel.tooltip.auto_unknown_action", "panel.tooltip.auto_unknown_state",
    "panel.tooltip.best_dps_heading", "panel.tooltip.best_dps_how",
    "panel.tooltip.best_dps_none", "panel.tooltip.best_dps_record",
    "panel.tooltip.best_known_same_echoes", "panel.tooltip.best_known_target_dps",
    "panel.tooltip.best_known_target_none", "panel.tooltip.build_library_body",
    "panel.tooltip.build_library_title", "panel.tooltip.change_wishlist_heading",
    "panel.tooltip.change_wishlist_plan", "panel.tooltip.charges_heading",
    "panel.tooltip.close_panel", "panel.tooltip.context_unavailable",
    "panel.tooltip.details_body", "panel.tooltip.difficulty_click",
    "panel.tooltip.difficulty_fallback", "panel.tooltip.dps_best_shared",
    "panel.tooltip.dps_duration", "panel.tooltip.dps_exact_match", "panel.tooltip.dps_held_by",
    "panel.tooltip.dps_no_personal", "panel.tooltip.dps_no_shared",
    "panel.tooltip.dps_records_body", "panel.tooltip.dps_records_title",
    "panel.tooltip.dps_your_best", "panel.tooltip.drag_explained", "panel.tooltip.drag_title",
    "panel.tooltip.explore_build_library", "panel.tooltip.explore_leaderboard",
    "panel.tooltip.explore_title", "panel.tooltip.extra_above_targets",
    "panel.tooltip.extra_heading", "panel.tooltip.extra_locked_protected",
    "panel.tooltip.extra_not_delete", "panel.tooltip.extra_show_all_where",
    "panel.tooltip.faq_opening", "panel.tooltip.faq_reading", "panel.tooltip.faq_title",
    "panel.tooltip.hide_note", "panel.tooltip.hide_panel", "panel.tooltip.hide_panel_title",
    "panel.tooltip.intensity", "panel.tooltip.intensity_level", "panel.tooltip.intensity_of_max",
    "panel.tooltip.leaderboard_body", "panel.tooltip.leaderboard_title",
    "panel.tooltip.minimap_drag", "panel.tooltip.minimap_left_click",
    "panel.tooltip.minimap_right_click", "panel.tooltip.minimap_summary",
    "panel.tooltip.missing_tomes_check", "panel.tooltip.missing_tomes_heading",
    "panel.tooltip.missing_tomes_list", "panel.tooltip.missing_tomes_no_source",
    "panel.tooltip.missing_tomes_separate", "panel.tooltip.missing_tomes_undiscovered",
    "panel.tooltip.missing_tomes_where", "panel.tooltip.more_count",
    "panel.tooltip.more_windows_body", "panel.tooltip.more_windows_title",
    "panel.tooltip.notices_body", "panel.tooltip.notices_title", "panel.tooltip.numbers_hint",
    "panel.tooltip.offer_card_passive", "panel.tooltip.options_contents",
    "panel.tooltip.orb_line_open", "panel.tooltip.orb_mini_heading",
    "panel.tooltip.orb_mini_status", "panel.tooltip.orbs_also_footer",
    "panel.tooltip.orbs_closing_continues", "panel.tooltip.orbs_heading",
    "panel.tooltip.orbs_open_inspect", "panel.tooltip.pause_no_control",
    "panel.tooltip.pause_session_title", "panel.tooltip.paused_reload_ends",
    "panel.tooltip.paused_resume_how", "panel.tooltip.paused_title",
    "panel.tooltip.plan_contents", "panel.tooltip.plan_opens_only", "panel.tooltip.plan_title",
    "panel.tooltip.reference_body", "panel.tooltip.reference_title",
    "panel.tooltip.resume_nexus_title", "panel.tooltip.session_pause_title",
    "panel.tooltip.settings_body", "panel.tooltip.settings_title",
    "panel.tooltip.setup_information_body", "panel.tooltip.setup_information_title",
    "panel.tooltip.setup_welcome_explained", "panel.tooltip.setup_welcome_title",
    "panel.tooltip.show_all_extra_body", "panel.tooltip.show_all_extra_title",
    "panel.tooltip.size_explained", "panel.tooltip.size_title", "panel.tooltip.soul_ash",
    "panel.tooltip.soul_ash_multiplier", "panel.tooltip.still_needed_heading",
    "panel.tooltip.still_needed_list", "panel.tooltip.still_needed_not_obtained",
    "panel.tooltip.still_needed_off_wishlist", "panel.tooltip.update_available",
    "panel.tooltip.update_releases_link", "panel.tooltip.wishlist_editor_also_plan",
    "panel.tooltip.wishlist_editor_title", "panel.value.appearance_default",
    "panel.value.auto_now_off", "panel.value.auto_now_paused", "panel.value.auto_now_ready",
    "panel.value.auto_now_rechecking", "panel.value.auto_now_waiting",
    "panel.value.build_none_captured", "panel.value.count_copies", "panel.value.count_copy",
    "panel.value.count_echo", "panel.value.count_echoes", "panel.value.count_listed",
    "panel.value.count_none", "panel.value.count_to_lock",
    "panel.value.intensity_level_unknown", "panel.value.invalid_title",
    "panel.value.no_record_yet", "panel.value.none_received_yet", "panel.value.none_to_lock",
    "panel.value.records_dps", "panel.value.records_dummy_and_lk", "panel.value.records_lk",
    "panel.value.run_progress", "panel.value.run_progress_unavailable",
    "panel.value.shared_data_loading", "panel.value.target_lich_king",
    "panel.value.target_training_dummy", "panel.value.unknown_player",
]
# The 4 opacity meanings (the first four of SLICE_BC_NEW_KEYS), each placed
# right after the named earlier sibling: (sibling, keys that follow it).
HUD_OPACITY_PLACEMENT = (
    ("theme.menu.colour_title", ("theme.menu.opacity_choice", "theme.menu.opacity_default")),
    ("theme.menu.unknown_colour", ("theme.menu.unknown_opacity",)),
    ("theme.tooltip.appearance_help", ("theme.tooltip.opacity",)),
)
HUD_ADOPTED_BEFORE_OPACITY = 567
HUD_ADOPTED_KEYS_NOW = 572
HUD_TOME_KEY = "readout.menu.auto_manage_tomes"
HUD_TOME_SIBLING = "readout.menu.allow_reroll"


def hud_adoption_before_opacity():
    """The 567 earlier HUD keys still retained before adding the new controls:
    the dated 23, the 165 generated HUD keys and the 379 generated panel keys."""
    earlier = CURRENT_HUD_ADOPTED_KEYS + HUD_FULL_UI_ADOPTED_KEYS + HUD_PANEL_ADOPTED_KEYS
    if ((len(CURRENT_HUD_ADOPTED_KEYS), len(HUD_FULL_UI_ADOPTED_KEYS), len(HUD_PANEL_ADOPTED_KEYS))
            != (23, 165, 379) or len(earlier) != HUD_ADOPTED_BEFORE_OPACITY
            or len(set(earlier)) != len(earlier)):
        raise AssertionError("the earlier HUD adoption oracle holds %d keys, %d distinct"
                             % (len(earlier), len(set(earlier))))
    return earlier


def current_hud_adoption_oracle():
    """The HUD family's adopted keys now: exactly the surviving earlier 567, unmoved,
    plus the 4 opacity keys and the Tome checkbox, after their siblings."""
    earlier = hud_adoption_before_opacity()
    follows = dict(HUD_OPACITY_PLACEMENT)
    follows[HUD_TOME_SIBLING] = (HUD_TOME_KEY,)
    opacity = [key for _, keys in HUD_OPACITY_PLACEMENT for key in keys]
    if (opacity != list(SLICE_BC_NEW_KEYS[:4]) or set(opacity) & set(earlier)
            or not set(follows) <= set(HUD_FULL_UI_ADOPTED_KEYS)):
        raise AssertionError("the opacity placement is the 4 new opacity keys after HUD siblings")
    adopted = []
    for key in earlier:
        adopted.append(key)
        adopted.extend(follows.get(key, ()))
    if len(adopted) != HUD_ADOPTED_KEYS_NOW or len(set(adopted)) != len(adopted):
        raise AssertionError("the HUD adoption oracle holds %d keys" % len(adopted))
    return adopted


def pack_value_map_sha256(entries):
    """SHA-256 of the canonical JSON of one decoded key-to-text map (the
    CURRENT_PACK_VALUE_MAPS contract)."""
    return hashlib.sha256(json.dumps(entries, ensure_ascii=False, sort_keys=True,
                                     separators=(",", ":")).encode("utf-8")).hexdigest()


def current_declaration_keys(release, pack_id):
    """The sorted keys of pack_id's actual entry-review declarations."""
    return sorted(row["key"] for row in release["entryReview"]["declarations"]
                  if row["productId"] == pack_id)


def current_categories(release, pack_id, keys):
    """(draft_unreviewed, reviewed_legitimately_identical,
    deliberate_english_placeholder) keys of one complete current pack, from
    keys (the caller's independent English oracle keys), the actual
    declarations and the literal placeholder list: every key is present,
    none missing."""
    declared = current_declaration_keys(release, pack_id)
    placeholder = CURRENT_ENGLISH_PLACEHOLDER_KEYS[pack_id]
    draft = sorted(set(keys) - set(declared) - set(placeholder))
    return draft, declared, placeholder


def historical_release():
    """The actual release metadata with its entry-review declarations removed.
    The historical six-key fixture predates every declaration; the actual
    declarations bind to the complete shipped packs and would contradict the
    tiny fixture. Every other release field stays the actual one."""
    release = load_document("RELEASE_LANGUAGES.json")
    release["entryReview"]["declarations"] = []
    return release


def canonical_git_lf(data):
    """data with each CRLF pair as LF, as Git stores these text blobs. Only
    the reference-hash check uses it; a lone CR is refused. Parser, schema and
    report APIs always receive the unmodified physical bytes."""
    canonical = bytes(data).replace(b"\r\n", b"\n")
    if b"\r" in canonical:
        raise AssertionError("a lone CR is not comparable with the canonical Git bytes")
    return canonical


def assert_current_reference_bytes(test, relative, physical):
    """Compare the physical bytes of relative with their current identity and
    return the canonical bytes. The canonical Git LF bytes are compared with
    their current reference hash and length, and must not be the superseded
    reference English blob; a physical CRLF hash is never claimed to equal
    them. A file with a recorded checkout identity is also compared, as
    physical bytes, with that identity."""
    canonical = canonical_git_lf(physical)
    digest = (hashlib.sha256(canonical).hexdigest(), len(canonical))
    test.assertNotEqual(digest, REFERENCE_ENGLISH_INPUT, relative)
    physical_digest = (hashlib.sha256(bytes(physical)).hexdigest(), len(physical))
    if relative in REFERENCE_SUCCESSORS:
        # A declared successor: its dated identities are history, not current.
        test.assertNotEqual(digest, CURRENT_REFERENCE_INPUTS[relative], relative)
        if relative in CHECKOUT_PHYSICAL_INPUTS:
            test.assertNotEqual(physical_digest, CHECKOUT_PHYSICAL_INPUTS[relative], relative)
        assert_current_successor_identity(test, relative, physical)
        return canonical
    test.assertEqual(digest, CURRENT_REFERENCE_INPUTS[relative], relative)
    if relative in CHECKOUT_PHYSICAL_INPUTS:
        test.assertEqual(physical_digest, CHECKOUT_PHYSICAL_INPUTS[relative], relative)
    return canonical


def assert_current_successor_identity(test, relative, physical):
    """Where CURRENT_SUCCESSOR_INPUTS records it, the exact current identity:
    canonical Git (LF) SHA-256, length and blob, and for the packs the
    physical checkout bytes. The physical CRLF identity is never claimed to
    equal the canonical one. Where HISTORICAL_SUCCESSOR_INPUTS records a
    superseded identity of the same file, the current bytes must not be it."""
    current = CURRENT_SUCCESSOR_INPUTS.get(relative)
    if current is None:
        return
    canonical = canonical_git_lf(physical)
    digest = (hashlib.sha256(canonical).hexdigest(), len(canonical))
    blob = hashlib.sha1(b"blob %d\0" % len(canonical) + canonical).hexdigest()
    physical_digest = (hashlib.sha256(bytes(physical)).hexdigest(), len(physical))
    test.assertEqual(digest, current["canonical"], relative)
    test.assertEqual(blob, current["blob"], relative)
    if "physical" in current:
        test.assertEqual(physical_digest, current["physical"], relative)
        test.assertNotEqual(current["physical"], current["canonical"], relative)
    historical = HISTORICAL_SUCCESSOR_INPUTS.get(relative)
    if historical is not None:
        test.assertNotEqual(digest, historical["canonical"], relative)
        test.assertNotEqual(blob, historical["blob"], relative)
        if "physical" in historical:
            test.assertNotEqual(physical_digest, historical["physical"], relative)


# The commit that first holds the Options label adoption and the current
# fact anchor of KEY_CONTEXT.json, at which it is unchanged.
OPTIONS_ADOPTION_COMMITS = (CURRENT_ENGLISH_GIT_BLOB["firstCommit"],
                            "8393f5f4b61a0d62b5043b861539be868ebf80f6")


def assert_current_adoption_scope(test, scope):
    """The currentAdoption scope names the historical technical reference,
    not the ac2cdf5 data reference, both full Options adoption commits, and
    its pending review."""
    test.assertIn(HISTORICAL_TECHNICAL_REFERENCE["head"], scope)
    test.assertNotIn(CURRENT_TECHNICAL_REFERENCE["head"], scope)
    for sha in OPTIONS_ADOPTION_COMMITS:
        test.assertIn(sha, scope)
    test.assertIn("pending", scope)


# Issue #141, #147: the current Automatic preference, beside the historical
# automaticMode record of the base pin. The blobs are those of the source
# commit, unchanged since 8393f5f.
CURRENT_AUTOMATIC_PREFERENCE = {
    "nature": "current_fact",
    "sourceBinding": {"commit": "dadfc29b960689957afaf4ec136abca3ade4e8f2",
                      "tree": "8aea7f4cdc7e44231842dec221e52d0143470cd7"},
    "unchangedSince": "8393f5f4b61a0d62b5043b861539be868ebf80f6",
    "unchangedSourceBlobs": {"core/Localization.lua": "02f8d8d8dc4e6fe367501da4d868153236e1dd22",
                             "data/DefaultProfile.lua": "a51a675022b5c6195253ed51bc33fd77e4a30b3c"},
    "preferenceValue": "automatic",
    "isLanguageId": False,
    "resolvesTo": "enUS",
    "evidencedMappings": [],
    "evidencedAliases": [],
    "aliasEvidence": "none",
    "offlineEvidence": "tests/prototype/terminology.lua (Lua harness)",
    "historicalRecord": "automaticMode describes the 5c77eec base and is unchanged",
    "nativeAcceptance": "NOT_RUN",
}


def assert_current_automatic_preference(test, record):
    """The current Automatic preference is the exact recorded value, resolves
    to English, and names no mapping, alias or alias evidence."""
    test.assertEqual(record.get("evidencedMappings"), [])
    test.assertEqual(record.get("evidencedAliases"), [])
    test.assertEqual(record.get("aliasEvidence"), "none")
    test.assertEqual(record.get("resolvesTo"), "enUS")
    test.assertEqual(record, CURRENT_AUTOMATIC_PREFERENCE)


# Issue #147 (R union): the dated record's blobs describe its source commit.
# A file named here was intentionally changed after that observation, so its
# dated blob is bound to the recorded Git object, not to the working tree.
# Every other file of the record must still hold its dated blob.
DATED_SOURCE_SUCCESSORS = {
    "core/Localization.lua": "#147 R union: the code-owned declaration registry",
}


def git_object_store():
    """'complete' for a full Git checkout of this repository, 'shallow' for
    a shallow clone (CI checks out one commit), or None without Git."""
    try:
        run = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--is-shallow-repository"],
                             capture_output=True, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    answer = run.stdout.decode("ascii", "replace").strip()
    if run.returncode != 0 or answer not in ("true", "false"):
        return None
    return "shallow" if answer == "true" else "complete"


def git_object_id(revision):
    """The object ID of a revision expression such as <commit>:<path>, or
    None when this object store does not hold it."""
    try:
        run = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--verify", "--quiet",
                              revision], capture_output=True, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    value = run.stdout.decode("ascii", "replace").strip()
    return value if run.returncode == 0 and re.fullmatch("[0-9a-f]{40}", value) else None


def cohort_blob(relative, commit):
    """The Git blob that the frozen CURRENT_COHORT_EVIDENCE.json records for
    relative at its source pin, when that pin is commit; else None."""
    evidence = load_document("CURRENT_COHORT_EVIDENCE.json")
    if evidence["sourcePin"]["commit"] != commit:
        return None
    rows = [row for row in evidence["sourceInputs"]["files"] if row["path"] == relative]
    return rows[0]["gitBlob"] if len(rows) == 1 else None


def assert_dated_source_blobs(test, record, store=None, successors=DATED_SOURCE_SUCCESSORS):
    """Each recorded blob is the Git object of its file at the recorded source
    commit, whose tree is the recorded tree. With a complete object store
    that is read from Git, and a missing commit or object fails. A shallow
    clone without the commit falls back to the independent frozen cohort
    evidence for the same file at the unchangedSince pin, which must agree.
    The working tree must still hold the dated blob, except for a declared
    successor file, which must now differ from it. store is the object-store
    state ('complete', 'shallow' or 'none' for no Git); None reads it."""
    store = git_object_store() if store is None else store
    store = None if store == "none" else store
    binding = record["sourceBinding"]
    commit, tree = binding.get("commit"), binding.get("tree")
    test.assertRegex(commit or "", "^[0-9a-f]{40}$")
    test.assertRegex(tree or "", "^[0-9a-f]{40}$")
    present = store is not None and git_object_id(commit + "^{commit}") is not None
    if store == "complete":
        test.assertTrue(present, "the dated source commit is not in this repository")
    if present:
        test.assertEqual(git_object_id(commit + "^{tree}"), tree, "dated source tree")
    for relative, blob in record["unchangedSourceBlobs"].items():
        test.assertRegex(blob, "^[0-9a-f]{40}$", relative)
        if present:
            test.assertEqual(git_object_id("%s:%s" % (commit, relative)), blob, relative)
        else:
            test.assertEqual(cohort_blob(relative, record["unchangedSince"]), blob, relative)
        canonical = canonical_git_lf((ROOT / relative).read_bytes())
        current = hashlib.sha1(b"blob %d\0" % len(canonical) + canonical).hexdigest()
        if relative in successors:
            test.assertNotEqual(current, blob, relative)
        else:
            test.assertEqual(current, blob, relative)


def historical_context():
    """A coherent six-key historical fixture projected from the actual
    KEY_CONTEXT.json: its six original key rows, unchanged; a six-key
    adoption; window families whose adopted keys are the six-key projection
    (charge only on the HUD). The later 27-key technical observation is
    removed, not relabelled. The source pin, baseline observation, separate
    pending addition and every other pending field are kept as they are."""
    context = load_document("KEY_CONTEXT.json")
    six = [row[0] for row in EXPECTED_KEYS]
    rows = {row["key"]: row for row in context["keys"]}
    context["keys"] = [rows[key] for key in six]
    context["currentAdoption"]["scope"] = (
        "synthetic historical six-key test fixture: the English semantic keys adopted "
        "through the Localization seam at the base pin; not current 27-key metadata")
    context["currentAdoption"]["keys"] = list(six)
    for family in context["windowFamilies"]:
        family["adoptedKeys"] = [key for key in family["adoptedKeys"] if key in six]
    context["packCoverage"].pop("currentTechnicalObservation", None)
    return context


def historical_raw(context):
    """Exact bytes of the historical fixture: the six literal English
    meanings and 18 inherited pack entries serialized by schema_english_source
    and schema_packs_source, the projected context, and the actual release
    metadata without its entry-review declarations (historical_release)."""
    return {"english": schema_english_source(CATALOG_CURRENT_ENGLISH),
            "packs": schema_packs_source(CATALOG_CURRENT_PACKS),
            "context": schema_json(context),
            "release": schema_json(historical_release())}


def current_raw():
    """The unmodified physical bytes of the four actual catalog inputs."""
    return {"english": (ROOT / "data/LocalizationEnglish.lua").read_bytes(),
            "packs": (ROOT / "data/LocalizationPacks.lua").read_bytes(),
            "context": (ROOT / "docs/localization/KEY_CONTEXT.json").read_bytes(),
            "release": (ROOT / "docs/localization/RELEASE_LANGUAGES.json").read_bytes()}


def assert_historical_fixture(catalog, raw, context):
    """Positive setup checks of the historical fixture, through the real
    parser and schema API, so that a broken setup fails instead of letting a
    negative control pass: six literal keys, partial packs, the projected
    context and the accepted fixture bytes."""
    def require(condition, what):
        if not condition:
            raise AssertionError("historical six-key fixture setup: " + what)
    six = [row[0] for row in EXPECTED_KEYS]
    english = catalog.parse_english(raw["english"])
    require(list(english.items()) == [(key, text) for key, _, text, _ in EXPECTED_KEYS],
            "English is not the six literal meanings")
    require(english == CATALOG_CURRENT_ENGLISH, "English literal tables disagree")
    packs = catalog.parse_packs(raw["packs"])
    require(packs == CATALOG_CURRENT_PACKS and list(packs) == PACK_IDS, "pack tables")
    autonyms = {row[0]: row[3] for row in EXPECTED_PRODUCTS}
    for pack_id, pack in packs.items():
        require(pack["name"] == autonyms[pack_id], pack_id + " autonym")
        require(sorted(pack["entries"]) == sorted(STATIC_AT_BASE), pack_id + " entries")
        require(set(pack["entries"]) < set(english), pack_id + " is not partial")
    require(sum(len(pack["entries"]) for pack in packs.values())
            == len(PACK_IDS) * len(STATIC_AT_BASE), "18 inherited entries")
    rows = [(r["key"], r["kind"], r["english"], r.get("producerCode")) for r in context["keys"]]
    require(rows == EXPECTED_KEYS, "the six key-context rows")
    require(context["currentAdoption"]["keys"] == six, "six-key adoption")
    families = context["windowFamilies"]
    require([family["name"] for family in families] == [row[0] for row in EXPECTED_FAMILIES],
            "window families")
    require(families[0]["adoptedKeys"] == HISTORICAL_HUD_ADOPTED_KEYS, "charge-only HUD")
    require(all(family["adoptedKeys"] == [] for family in families[1:]), "other adoption")
    coverage = context["packCoverage"]
    require("currentTechnicalObservation" not in coverage, "later observation segregated")
    baseline = coverage["baselineObservation"]
    require((baseline["pin"], baseline["inheritedStaticDraftKeys"], baseline["missingKeys"])
            == (BASE, STATIC_AT_BASE, MISSING_AT_BASE), "baseline observation")
    require(json.loads(raw["release"].decode("utf-8"))["entryReview"]["declarations"] == [],
            "declaration-free release")
    result = catalog.validate_catalog_data(raw["english"], raw["packs"], raw["context"],
                                           raw["release"])
    require((result["english"], result["packs"], result["keyContext"])
            == (CATALOG_CURRENT_ENGLISH, CATALOG_CURRENT_PACKS, context), "schema API result")


class ReleaseLanguagesContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.doc = load_document("RELEASE_LANGUAGES.json")

    def test_header_and_scope(self):
        d = self.doc
        self.assertEqual(d["schema"], "nexus.l10n.release_languages")
        self.assertEqual(d["schemaVersion"], 1)
        self.assertEqual(d["sourcePin"], {"base": BASE, "tree": TREE})
        self.assertEqual(d["contractKind"], "declarative_metadata_only")
        self.assertEqual(d["validator"], {"path": "tools/l10n_catalog.py",
                                          "status": "IMPLEMENTED_DRAFT_REVIEW_PENDING"})
        self.assertEqual(d["requiredCiRegistration"], "REGISTERED_IN_PYTHON_TESTS")
        self.assertEqual(d["selectionDecision"]["issue"], 139)
        self.assertEqual(d["selectionDecision"]["status"], "resolved")

    def test_exact_seven_product_choices(self):
        rows = [(p["productId"], p["kind"], p["englishName"], p["autonym"])
                for p in self.doc["products"]]
        self.assertEqual(rows, EXPECTED_PRODUCTS)
        self.assertEqual(self.doc["fallbackProductId"], "enUS")

    def test_autonyms_are_stored_as_exact_utf8(self):
        raw = (ROOT / "docs/localization/RELEASE_LANGUAGES.json").read_bytes()
        for _, _, _, autonym in EXPECTED_PRODUCTS:
            self.assertIn(autonym.encode("utf-8"), raw, autonym)

    def test_product_ids_are_not_client_locales(self):
        for product in self.doc["products"]:
            self.assertEqual(product["clientLocaleCode"], "UNKNOWN")
            self.assertEqual(product["evidencedClientAliases"], [])
            self.assertIs(product["productIdIsClientLocale"], False)
        evidence = self.doc["clientEvidence"]
        self.assertEqual(evidence["evidencedClientAliases"], [])
        for field in ("clientManifest", "clientBuild", "clientHash", "runtimeLocale",
                      "fontFace", "glyphCoverage"):
            self.assertEqual(evidence[field], "UNKNOWN", field)
        self.assertEqual(evidence["nativeLayout"], "NOT_RUN")

    def test_installation_guide_is_historical_not_a_manifest(self):
        guide = self.doc["clientEvidence"]["officialInstallationGuideObservation"]
        self.assertEqual(guide, {
            "observedOn": "2026-10-23",
            "nature": "historical_observation",
            "describes": ["English gameplay", "existing English enUS 3.3.5a installation",
                          "launcher 1.0.6"],
            "isExactClientManifest": False,
        })

    def test_review_and_native_states_are_unassigned_and_pending(self):
        for product in self.doc["products"]:
            review = product["review"]
            self.assertEqual(review["technicalAuthorReview"], {"status": "pending", "records": []})
            self.assertEqual(review["fluentHumanAcceptance"],
                             {"responsibility": "UNASSIGNED", "status": "pending", "records": []})
            self.assertEqual(review["nativeAcceptance"], {"status": "NOT_RUN", "records": []})
            expected = ("existing_english_base_bytes" if product["productId"] == "enUS"
                        else "draft_unreviewed")
            self.assertEqual(product["wordingState"], expected)
        self.assertEqual(self.doc["evidenceRule"],
                         "A well-formed evidence record does not prove fluent or native truth.")
        assert_no_true(self, self.doc)

    def test_automatic_and_session_contract(self):
        auto = self.doc["automaticMode"]
        self.assertEqual(auto["chooserProductId"], "NONE_AT_BASE")
        self.assertEqual(auto["existingCodeDefault"], "enUS")
        self.assertEqual(auto["unknownOrUnsupportedResolvesTo"], "enUS")
        self.assertEqual(auto["evidencedMappings"], [])
        self.assertEqual(auto["followUp"],
                         {"issue": 141, "status": "OUTSTANDING", "codeChangeInThisTask": "none"})
        session = self.doc["sessionRefresh"]
        self.assertEqual(session["preference"], "saved for the next user-requested reload or login")
        self.assertEqual(session["activeLanguage"], "fixed for the Lua session")
        self.assertEqual(session["implicitReload"], "none")
        self.assertEqual(session["halfRefreshedWindows"], "none")

    def test_current_automatic_preference_resolves_to_english_without_aliases(self):
        record = self.doc["currentAutomaticPreference"]
        assert_current_automatic_preference(self, record)
        # The historical base record beside it is unchanged.
        self.assertEqual(self.doc["automaticMode"]["chooserProductId"], "NONE_AT_BASE")
        # The current source still declares and resolves the value as recorded.
        profile = read_text("data/DefaultProfile.lua")
        self.assertIn('automatic = "automatic",', profile)
        localization = read_text("core/Localization.lua")
        self.assertIn('local AUTOMATIC = "automatic"', localization)
        self.assertIn("if id == nil or id == AUTOMATIC then return ResolveAutomatic() end",
                      localization)
        self.assertIn("production Automatic holds no evidence and resolves English",
                      read_text("tests/prototype/terminology.lua"))
        # The dated blobs are bound to their recorded source revision (see
        # assert_dated_source_blobs); data/DefaultProfile.lua is still live.
        assert_dated_source_blobs(self, record)
        # Live R control: the current core/Localization.lua is the declared
        # successor, still resolves Automatic as recorded (fragments above) and
        # carries the full declaration registry, in source order, the dated 28
        # first.
        canonical = canonical_git_lf((ROOT / "core/Localization.lua").read_bytes())
        current = hashlib.sha1(b"blob %d\0" % len(canonical) + canonical).hexdigest()
        self.assertNotEqual(current, record["unchangedSourceBlobs"]["core/Localization.lua"])
        declarations = load_catalog_parser().parse_registry_declarations(
            (ROOT / "core/Localization.lua").read_bytes())
        self.assertEqual(len(declarations), CURRENT_FULL_UI_KEYS)
        self.assertEqual(list(declarations), list(full_english_oracle()))
        self.assertEqual(list(declarations)[:len(CURRENT_KEYS)], list(current_english_oracle()))
        # Controls: forged dated evidence fails in each object-store state
        # this checkout can show (Git with the dated commit; no Git, as in a
        # shallow clone without it): the current R blob or another file's
        # blob in place of the dated one, a forged source tree, an unknown
        # commit (Git only), and drift of a dated file that is not a
        # declared successor.
        r_blob = dict(record["unchangedSourceBlobs"], **{"core/Localization.lua": current})
        swapped = dict(record["unchangedSourceBlobs"], **{
            "core/Localization.lua": record["unchangedSourceBlobs"]["data/DefaultProfile.lua"]})
        forged_tree = dict(record["sourceBinding"], tree="0" * 40)
        unknown = dict(record["sourceBinding"], commit="f" * 40)
        forgeries = {"R blob": ("unchangedSourceBlobs", r_blob),
                     "swapped blob": ("unchangedSourceBlobs", swapped),
                     "forged tree": ("sourceBinding", forged_tree),
                     "unknown commit": ("sourceBinding", unknown)}
        with_object = git_object_id(record["sourceBinding"]["commit"] + "^{commit}") is not None
        stores = ["none"] + ([git_object_store()] if with_object else [])
        for store in stores:
            for label, (field, value) in forgeries.items():
                if store == "none" and label in ("forged tree", "unknown commit"):
                    continue  # without the object only the blob is checkable; see below
                with self.subTest(forgery=label, store=store):
                    changed = dict(record)
                    changed[field] = value
                    with self.assertRaises(AssertionError):
                        assert_dated_source_blobs(self, changed, store)
            with self.subTest(forgery="undeclared drift", store=store):
                with self.assertRaises(AssertionError):
                    assert_dated_source_blobs(self, record, store, successors={})
            with self.subTest(store=store):
                assert_dated_source_blobs(self, record, store)
        for label, (field, value) in forgeries.items():
            with self.subTest(forgery=label, check="recorded value"):
                changed = dict(record)
                changed[field] = value
                with self.assertRaises(AssertionError):
                    assert_current_automatic_preference(self, changed)
        # Controls: an invented mapping or alias, a non-English resolution or
        # a missing source commit fails.
        mutations = {
            "mapping": ("evidencedMappings", [{"raw": "frFR", "productId": "frFR"}]),
            "alias": ("evidencedAliases", ["enGB"]),
            "alias-evidence": ("aliasEvidence", "client locale frFR"),
            "resolution": ("resolvesTo", "frFR"),
            "source": ("sourceBinding", {"tree": CURRENT_AUTOMATIC_PREFERENCE["sourceBinding"]["tree"]}),
        }
        for label, (field, value) in mutations.items():
            with self.subTest(control=label):
                changed = dict(record)
                changed[field] = value
                with self.assertRaises(AssertionError):
                    assert_current_automatic_preference(self, changed)

    def test_lineage_names_and_pseudo_data(self):
        lineage = self.doc["sourceLineage"]
        self.assertEqual(lineage["kind"], "independently_drafted_nexus_presentation_text")
        self.assertEqual(lineage["newHumanRightsAttestation"], "none")
        self.assertEqual(lineage["importedCorpus"], "none")
        self.assertEqual(self.doc["names"], {"englishGameNames": "retained",
                                             "userIdentities": "retained_exact",
                                             "transliteration": "none",
                                             "normalization": "none"})
        pseudo = self.doc["pseudoAndTestData"]
        self.assertEqual(pseudo["shippedProductIds"], [])
        self.assertIn("never shipped languages", pseudo["rule"])

    def test_products_match_current_source(self):
        profile = read_text("data/DefaultProfile.lua")
        self.assertIn('default = "enUS",', profile)
        self.assertIn('ids = { "enUS", "frFR", "deDE", "esES", "plPL", "ptBR", "ruRU" },', profile)
        localization = read_text("core/Localization.lua")
        self.assertIn('local DEFAULT_LANGUAGE = "enUS"', localization)
        self.assertIn('local ENGLISH_NAME = "English"', localization)
        packs = read_text("data/LocalizationPacks.lua")
        for pack_id, _, _, autonym in EXPECTED_PRODUCTS[1:]:
            self.assertIn(pack_id + " = {", packs)
            self.assertIn('name = "' + autonym + '",', packs)


class KeyContextContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.doc = load_document("KEY_CONTEXT.json")
        cls.keys = {record["key"]: record for record in cls.doc["keys"]}

    def test_header(self):
        d = self.doc
        self.assertEqual(d["schema"], "nexus.l10n.key_context")
        self.assertEqual(d["schemaVersion"], 1)
        self.assertEqual(d["sourcePin"], {"base": BASE, "tree": TREE})
        self.assertEqual(d["contractKind"], "declarative_metadata_only")
        self.assertEqual(d["authority"], "core/Localization.lua")
        self.assertEqual(d["englishBase"], "data/LocalizationEnglish.lua")

    def test_bounds_and_text_contract(self):
        key_schema = self.doc["keySchema"]
        self.assertEqual((key_schema["minBytes"], key_schema["maxBytes"]), (3, MAX_KEY_BYTES))
        text = self.doc["textContract"]
        self.assertEqual((text["minBytes"], text["maxBytes"]), (1, MAX_TEXT_BYTES))
        self.assertEqual(text["asciiWhitespaceBytes"], sorted(ASCII_WHITESPACE))
        self.assertEqual(text["forbiddenBytes"], "ASCII control bytes 0-31, DEL 127 and | (124)")
        self.assertEqual(text["normalization"], "none")
        self.assertEqual(set(text["notNewlyExcluded"]),
                         {"language punctuation", "combining sequences", "C1 controls",
                          "zero-width scalars", "bidi scalars", "noncharacters"})
        self.assertEqual(self.doc["staticText"], "shown exactly as stored; never formatted")

    def test_template_and_count_grammar(self):
        grammar = self.doc["templateGrammar"]
        self.assertEqual(grammar["literalBraces"], {"{{": "{", "}}": "}"})
        self.assertEqual(grammar["percentSign"], "literal")
        self.assertEqual(set(grammar["invalid"]),
                         {"unknown placeholder name", "missing placeholder", "repeated placeholder",
                          "lone { or }", "positional placeholder such as {1}",
                          "typed format such as {name:d}", "printf-style format"})
        self.assertEqual(grammar["newGrammar"],
                         "none: no plural, date or other placeholder grammar is added")
        self.assertEqual(self.doc["countArgument"], {
            "known": "{known = true, value = N}: N a finite whole number >= 0, shown with tostring",
            "unknown": "{known = false}: shown as ?",
            "zero": "0 is a known count, not unknown",
        })

    def test_current_keys_are_six_historical_rows_21_panel_rows_then_options(self):
        rows = [(r["key"], r["kind"], r["english"], r.get("producerCode"))
                for r in self.doc["keys"]]
        self.assertEqual(rows[:len(EXPECTED_KEYS)], EXPECTED_KEYS)
        self.assertEqual(rows[len(EXPECTED_KEYS):len(HISTORICAL_TECHNICAL_KEYS)],
                         CURRENT_PANEL_KEYS)
        self.assertEqual(rows[len(HISTORICAL_TECHNICAL_KEYS):len(CURRENT_KEYS)], CURRENT_OPTIONS_KEYS)
        self.assertEqual(rows[:len(CURRENT_KEYS)], CURRENT_KEYS)
        self.assertEqual(list(current_english_oracle()), [row[0] for row in rows[:len(CURRENT_KEYS)]])
        # Full visible-UI scope: every later row is a generated full-UI row
        # (cohort fullui:<family>) for a new key; the dated 28 rows carry none.
        later = self.doc["keys"][len(CURRENT_KEYS):]
        self.assertTrue(all(re.fullmatch(r"fullui:[a-z0-9_]+", r.get("cohort", "")) for r in later))
        self.assertTrue(all("cohort" not in r for r in self.doc["keys"][:len(CURRENT_KEYS)]))
        self.assertFalse({r["key"] for r in later} & set(current_english_oracle()))
        for name, _, _, _ in CURRENT_PANEL_KEYS + CURRENT_OPTIONS_KEYS:
            self.assertEqual(self.keys[name]["placeholders"], [], name)
            self.assertNotIn("resultLimitBytes", self.keys[name], name)
        for name, _, english, _ in CURRENT_OPTIONS_KEYS:
            self.assertNotIn("!", english, name)
        adoption = self.doc["currentAdoption"]
        self.assertEqual(adoption["keys"], [row[0] for row in CURRENT_KEYS])
        self.assertEqual(adoption["allWindowSemanticCoverage"], "PENDING")
        assert_current_adoption_scope(self, adoption["scope"])

    def test_no_true_guard_admits_only_the_template_lines_schema_flag(self):
        rows = [row for row in self.doc["keys"] if row.get("lines") is not None]
        self.assertTrue(rows)
        self.assertTrue(all(row["kind"] == "template" and row["lines"] is True for row in rows))
        assert_no_true(self, self.doc)
        allowed = {"keys": [{"key": "a.b", "kind": "template", "lines": True}]}
        assert_no_true(self, allowed)
        for refused in ({"keys": [{"key": "a.b", "kind": "text", "lines": True}]},
                        {"keys": [{"key": "a.b", "kind": "template", "accepted": True}]},
                        {"keys": [{"key": "a.b", "kind": "template", "lines": True, "x": {"lines": True}}]},
                        {"lines": True},
                        {"review": {"fluentHumanAcceptance": True}},
                        {"rows": [{"kind": "template", "lines": True}]}):
            with self.subTest(refused=refused):
                with self.assertRaises(AssertionError):
                    assert_no_true(self, refused)

    def test_current_adoption_scope_names_both_commits_and_no_stale_qualifier(self):
        scope = self.doc["currentAdoption"]["scope"]
        assert_current_adoption_scope(self, scope)
        self.assertNotIn("uncommitted", scope)
        # Controls: a scope lacking either full commit fails.
        for sha in OPTIONS_ADOPTION_COMMITS:
            with self.subTest(missing=sha):
                with self.assertRaises(AssertionError):
                    assert_current_adoption_scope(self, scope.replace(sha, sha[:7]))

    def test_placeholders_are_typed_and_exact(self):
        for name, kind, english, _ in EXPECTED_KEYS:
            record = self.keys[name]
            if kind == "text":
                self.assertEqual(record["placeholders"], [], name)
                self.assertNotIn("resultLimitBytes", record, name)
                continue
            self.assertEqual(record["placeholders"],
                             [{"name": field, "type": "count"} for field in CHARGE_FIELDS])
            self.assertEqual(record["resultLimitBytes"], CHARGE_RESULT_LIMIT)
            for field in CHARGE_FIELDS:
                self.assertEqual(english.count("{" + field + "}"), 1, field)
            self.assertEqual(english.count("{"), len(CHARGE_FIELDS))
            self.assertEqual(english.count("}"), len(CHARGE_FIELDS))

    def test_keys_and_english_inside_current_bounds(self):
        for name, _, english, _ in EXPECTED_KEYS:
            self.assertTrue(3 <= len(name.encode("ascii")) <= MAX_KEY_BYTES, name)
            self.assertRegex(name, KEY_RE)
            data = english.encode("utf-8")
            self.assertTrue(1 <= len(data) <= MAX_TEXT_BYTES, name)
            self.assertFalse(any(b < 32 or b == 127 or b == 124 for b in data), name)
            self.assertTrue(any(b not in ASCII_WHITESPACE for b in data), name)

    def test_key_contract_matches_current_source(self):
        english = read_text("data/LocalizationEnglish.lua")
        for name, _, text, _ in EXPECTED_KEYS:
            self.assertIn('["%s"] = "%s",' % (name, text), english)
        user_text = read_text("core/UserText.lua")
        for name, _, _, code in EXPECTED_KEYS:
            if code is not None:
                self.assertIn('["%s"]="%s",' % (code, name), user_text)
        localization = read_text("core/Localization.lua")
        for fragment in ("local MAX_KEY_BYTES = 64", "local MAX_TEXT_BYTES = 256",
                         "local CHARGE_RESULT_LIMIT = MAX_TEXT_BYTES - 2",
                         '["readout.charge_counts"] = {fields = {"banish", "reroll", "freeze"},'):
            self.assertIn(fragment, localization)
        readout = read_text("ui/Readout.lua")
        self.assertIn('localization.Format("readout.charge_counts",', readout)
        for name, _, text, _ in CURRENT_OPTIONS_KEYS:
            self.assertIn('["%s"] = "%s",' % (name, text), english)
        # The "! " notice mark stays code-owned in ui/Panel.lua, outside the text.
        panel = read_text("ui/Panel.lua")
        for fragment in ('L.Text("panel.button.options")', 'L.Resolve("panel.button.options")',
                         'notice and ("! " .. label) or label'):
            self.assertIn(fragment, panel)

    def test_fifteen_window_families_pending(self):
        families = self.doc["windowFamilies"]
        rows = [(f["name"], f["proposedKeyFamily"], f["issue"], f["paths"]) for f in families]
        self.assertEqual(rows, EXPECTED_FAMILIES)
        toc = read_text("Nexus.toc")
        for family in families:
            self.assertEqual(family["semanticStatus"], "PENDING", family["name"])
            self.assertEqual(family["coverageStatus"], "PENDING", family["name"])
            for path in family["paths"]:
                self.assertTrue((ROOT / path).is_file(), path)
                self.assertIn(path.replace("/", chr(92)), toc)
        adopted = {key for family in families for key in family["adoptedKeys"]}
        self.assertLessEqual(adopted, set(self.keys))

    def test_hud_adopts_earlier_keys_plus_opacity_and_tome_controls(self):
        # The HUD family keeps the earlier 567 surviving keys in order,
        # adds the 4 opacity meanings beside their theme.* siblings, and
        # adds the Tome checkbox next to the other automation controls. The
        # literal oracle and the JSON document are independent.
        families = {family["name"]: family["adoptedKeys"] for family in self.doc["windowFamilies"]}
        self.assertEqual(len(families), len(self.doc["windowFamilies"]))
        hud = families["Main panel (HUD)"]
        opacity = list(SLICE_BC_NEW_KEYS[:4])
        self.assertEqual(opacity, ["theme.menu.opacity_choice", "theme.menu.opacity_default",
                                   "theme.menu.unknown_opacity", "theme.tooltip.opacity"])
        self.assertEqual(hud, current_hud_adoption_oracle())
        self.assertEqual((len(hud), len(set(hud))), (HUD_ADOPTED_KEYS_NOW, HUD_ADOPTED_KEYS_NOW))
        # Every earlier key is kept, in its earlier order.
        added = opacity + [HUD_TOME_KEY]
        self.assertEqual([key for key in hud if key not in added], hud_adoption_before_opacity())
        self.assertEqual(sorted(set(hud) - set(hud_adoption_before_opacity())), sorted(added))
        self.assertEqual(hud[hud.index(HUD_TOME_SIBLING) + 1], HUD_TOME_KEY)
        self.assertEqual(hud[:len(CURRENT_HUD_ADOPTED_KEYS)], CURRENT_HUD_ADOPTED_KEYS)
        # Sorted position: the generated HUD segment (165 earlier, now 170) stays
        # sorted, and each new key directly follows its named sibling.
        start = len(CURRENT_HUD_ADOPTED_KEYS)
        segment = hud[start:start + len(HUD_FULL_UI_ADOPTED_KEYS) + len(added)]
        self.assertEqual(segment, sorted(HUD_FULL_UI_ADOPTED_KEYS + added))
        self.assertEqual(hud[start + len(segment):], HUD_PANEL_ADOPTED_KEYS)
        for sibling, placed in HUD_OPACITY_PLACEMENT:
            index = hud.index(sibling)
            self.assertEqual(hud[index + 1:index + 1 + len(placed)], list(placed), sibling)
        # The 4 are context rows of the Appearance producer, a path of this family.
        self.assertIn("ui/Theme.lua", EXPECTED_FAMILIES[0][3])
        for key in opacity:
            self.assertEqual((self.keys[key]["group"], self.keys[key]["cohort"]),
                             ("theme", "fullui:v33_opacity"), key)
        # No other family adopts one of them; the Help family stays [], so the
        # 16 FAQ meanings are in no family (the accepted plan), not silently.
        for name, adopted in families.items():
            if name != "Main panel (HUD)":
                self.assertEqual(set(adopted) & set(opacity), set(), name)
        self.assertEqual(families["Help"], [])
        everywhere = [key for adopted in families.values() for key in adopted]
        self.assertEqual(set(everywhere) & set(SLICE_BC_NEW_KEYS[4:]), set())
        self.assertEqual([everywhere.count(key) for key in opacity], [1, 1, 1, 1])
        # Adoption is not coverage: the family's statuses stay PENDING.
        family = self.doc["windowFamilies"][0]
        self.assertEqual((family["name"], family["semanticStatus"], family["coverageStatus"]),
                         ("Main panel (HUD)", "PENDING", "PENDING"))

    def test_other_copy_and_historical_leads_are_not_a_denominator(self):
        for item in self.doc["otherVisibleCopy"]:
            self.assertEqual(item["status"], "PENDING_CLASSIFICATION", item["source"])
        sources = {item["source"] for item in self.doc["otherVisibleCopy"]}
        for required in ("core/UserText.lua", "core/Main.lua", "core/SupportReport.lua"):
            self.assertIn(required, sources)
        self.assertEqual(self.doc["visibleTextDenominator"], "NOT_ESTABLISHED")
        leads = {lead["lead"]: lead for lead in self.doc["historicalLeads"]}
        lexical = leads["lexical string-literal inventory"]
        self.assertEqual((lexical["literalRecords"], lexical["files"], lexical["pin"]),
                         (25355, 87, INVENTORY_PIN))
        self.assertEqual(leads["#143 preparation"]["keys"], 21)
        for lead in leads.values():
            self.assertIs(lead["isCurrentSemanticInventory"], False)

    def test_pack_coverage_is_pinned_and_derived(self):
        coverage = self.doc["packCoverage"]
        self.assertIn("derived", coverage["countRule"])
        baseline = coverage["baselineObservation"]
        self.assertEqual(baseline["pin"], BASE)
        self.assertEqual(baseline["appliesTo"], PACK_IDS)
        self.assertEqual(baseline["inheritedStaticDraftKeys"], STATIC_AT_BASE)
        self.assertEqual(baseline["missingKeys"], MISSING_AT_BASE)
        historical_keys = [row[0] for row in EXPECTED_KEYS]
        self.assertEqual(sorted(STATIC_AT_BASE + MISSING_AT_BASE), sorted(historical_keys))
        self.assertLess(set(historical_keys), set(self.keys))
        self.assertEqual(baseline["reviewState"], "draft_unreviewed")
        addition = coverage["separatePendingAddition"]
        self.assertEqual(addition["draftEntries"], len(PACK_IDS) * len(MISSING_AT_BASE))
        self.assertEqual(addition["newEnglishKeys"], 0)
        self.assertEqual(addition["reviewState"], "draft_unreviewed; per-language human review pending")
        self.assertEqual(coverage["fallbackCountsAsTranslation"], "never")
        observation = coverage["currentTechnicalObservation"]
        self.assertEqual(observation["reference"], HISTORICAL_TECHNICAL_REFERENCE)
        self.assertNotEqual(observation["reference"]["head"], CURRENT_TECHNICAL_REFERENCE["head"])
        self.assertIn("historical technical", observation["nature"])
        self.assertIn("not final composition", observation["nature"])
        self.assertEqual(observation["inputSha256"],
                         {path: digest for path, (digest, _) in HISTORICAL_REFERENCE_INPUTS.items()})
        # The observation stays at its own 27 keys; it is not the current count.
        kinds = [row[1] for row in HISTORICAL_TECHNICAL_KEYS]
        self.assertEqual(observation["observedEnglishKeys"], len(HISTORICAL_TECHNICAL_KEYS))
        self.assertNotEqual(observation["observedEnglishKeys"], len(CURRENT_KEYS))
        self.assertEqual(observation["observedEnglishKinds"],
                         {"text": kinds.count("text"), "format": kinds.count("format")})
        self.assertEqual(observation["appliesTo"], PACK_IDS)
        self.assertEqual(observation["observedDraftEntriesPerPack"],
                         len(HISTORICAL_TECHNICAL_KEYS))
        self.assertEqual(observation["reviewState"],
                         "draft_unreviewed; per-language human review pending")
        self.assertIn("not future cardinality", observation["observationScope"])
        self.assertEqual(observation["gates"], CURRENT_OBSERVATION_GATES)
        allowed = {"$.separatePendingAddition.draftEntries",
                   "$.separatePendingAddition.newEnglishKeys",
                   "$.currentTechnicalObservation.observedEnglishKeys",
                   "$.currentTechnicalObservation.observedEnglishKinds.text",
                   "$.currentTechnicalObservation.observedEnglishKinds.format",
                   "$.currentTechnicalObservation.observedDraftEntriesPerPack"}
        for path, value in walk(coverage):
            if isinstance(value, int) and not isinstance(value, bool):
                self.assertIn(path, allowed, "hardcoded coverage count at " + path)
        assert_no_true(self, self.doc)


class FullCoveragePlan(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = read_text("docs/localization/FULL_COVERAGE.md")

    def test_states_pins_gates_and_limits(self):
        for required in (BASE, TREE, "#139", "#141", "#143", "#144", "#145", "#146",
                         "#147", "#148", "#149", "OUTSTANDING", "UNASSIGNED", "NOT_RUN",
                         "at most 60 newly adopted keys", "are not complete",
                         "Fallback English is not translation", "tools/l10n_catalog.py",
                         "final M7 composition"):
            self.assertIn(required, self.text)

    def test_lists_every_window_family(self):
        for name, _, issue, _ in EXPECTED_FAMILIES:
            self.assertIn("| " + name + " | #" + str(issue) + " |", self.text)


# B1 parser foundation (Refs #147): public grammar tests of parse_english,
# parse_packs and CatalogSyntaxError of tools/l10n_catalog.py, on exact bytes,
# against independent literal tables and error codes. No Lua is executed,
# imported or evaluated. The parser class also holds one direct command-line
# characterization: it runs the tool as a script on this repository and
# compares each report record with catalog_report on the same input bytes.
# The schema API, coverage report and command-line cases are in the later
# sections of this file.

import importlib.util
import os
import subprocess
import sys
import tempfile

CATALOG_TOOL = ROOT / "tools" / "l10n_catalog.py"
CATALOG_PYCACHE = ROOT / "tools" / "__pycache__"
CATALOG_BOOTSTRAP = b"Nexus = Nexus or {}\n"
CATALOG_HEADS = {
    "english": CATALOG_BOOTSTRAP + b"Nexus.LocalizationEnglish = ",
    "packs": CATALOG_BOOTSTRAP + b"Nexus.LocalizationPacks = ",
}
CATALOG_NOTICE = {
    "record": "notice",
    "tool": "tools/l10n_catalog.py",
    "status": "IMPLEMENTED_DRAFT_REVIEW_PENDING",
    "fullValidation": "IMPLEMENTED_DRAFT",
    "validationScope": "Scoped draft for the text, block and template keys of the key-context rows and the single code-owned charge-count format, within the runtime entry cap; not whole #147. Plural variants, dynamic-key coverage per family, runtime load/fallback parity, per-pack translator provenance/rights and approved terminology validation are not implemented by this component.",
    "message": "scoped static-catalog draft registered in source for required CI; independent review and human, native and full-UI gates pending",
}

CATALOG_CURRENT_ENGLISH = {
    "reason.save_in_progress": "Saving is still in progress; wait for its final result",
    "reason.list_preparing": "This list is still being prepared",
    "reason.saved_data_reading": "Reading your saved data",
    "reason.wait_three_choices": "Waiting for the next three Echo choices",
    "reason.wait_pending_pick_count": "waiting for pending-pick count",
    "readout.charge_counts": "B:{banish} R:{reroll} F:{freeze}",
}
CATALOG_CURRENT_PACKS = {
    "frFR": {"name": "Français", "entries": {
        "reason.save_in_progress":
            "L'enregistrement est toujours en cours ; attendez son résultat final",
        "reason.list_preparing": "Cette liste est encore en cours de préparation",
        "reason.saved_data_reading": "Lecture de vos données enregistrées",
    }},
    "deDE": {"name": "Deutsch", "entries": {
        "reason.save_in_progress":
            "Speichern läuft noch; bitte auf das endgültige Ergebnis warten",
        "reason.list_preparing": "Diese Liste wird noch vorbereitet",
        "reason.saved_data_reading": "Gespeicherte Daten werden gelesen",
    }},
    "esES": {"name": "Español", "entries": {
        "reason.save_in_progress": "El guardado sigue en curso; espera a su resultado final",
        "reason.list_preparing": "Esta lista aún se está preparando",
        "reason.saved_data_reading": "Leyendo tus datos guardados",
    }},
    "plPL": {"name": "Polski", "entries": {
        "reason.save_in_progress": "Zapisywanie nadal trwa; poczekaj na ostateczny wynik",
        "reason.list_preparing": "Ta lista jest jeszcze przygotowywana",
        "reason.saved_data_reading": "Odczytywanie zapisanych danych",
    }},
    "ptBR": {"name": "Português (Brasil)", "entries": {
        "reason.save_in_progress":
            "O salvamento ainda está em andamento; aguarde o resultado final",
        "reason.list_preparing": "Esta lista ainda está sendo preparada",
        "reason.saved_data_reading": "Lendo seus dados salvos",
    }},
    "ruRU": {"name": "Русский", "entries": {
        "reason.save_in_progress":
            "Сохранение ещё выполняется; дождитесь окончательного результата",
        "reason.list_preparing": "Этот список ещё подготавливается",
        "reason.saved_data_reading": "Чтение сохранённых данных",
    }},
}

# CRLF lines covering: a long comment before the bootstrap; short and long
# comments between tokens; decimal escapes (at most three digits), named
# escapes and unknown escapes; an escaped line break; long-bracket keys and
# values (the line break right after the opening bracket is dropped); and [[
# inside a level-1 long string.
CATALOG_LEXICAL_LINES = (
    rb"--[==[ leading long comment: Nexus = nil ]] still a comment ]==]",
    rb'Nexus = Nexus or {} -- short comment with { and "quote',
    rb'Nexus.LocalizationEnglish = { --[[ ["x.hidden"] = "hidden" ]]',
    rb'    ["e.decimal"] = "\65\066\0671",',
    rb'    ["e.named"] = "tab\tq\"\\\q",',
    b'    ["e.wrap"] = "a\\',
    rb'b",',
    rb"    [ [[e.long]] ] = [[",
    rb"first",
    rb"second]],",
    rb"    ['e.dash'] = '\226\128\148',",
    rb'    ["e.level"] = [=[ has [[ and ]] inside ]=], -- ]]',
    rb"} -- trailing comment",
)
CATALOG_LEXICAL_TABLE = {
    "e.decimal": "ABC1",
    "e.named": "tab\tq\"\\q",
    "e.wrap": "a\nb",
    "e.long": "first\nsecond",
    "e.dash": "\u2014",
    "e.level": " has [[ and ]] inside ",
}

CATALOG_INERT_SOURCE = CATALOG_HEADS["english"] + (
    b"{\n"
    b'    ["t.percent"] = "100% %s %d %% %1$s",\n'
    b'    ["t.braces"] = "{banish} }}{{ {1} {name:d} {",\n'
    b"    [\"t.code\"] = 'os.execute(\"rm -rf /\") -- not a comment',\n"
    b'    ["t.long"] = [==[function() return Nexus end; ]] setmetatable({}, {})]==],\n'
    b'    ["t.markup"] = "|cffff0000red|r \\124",\n'
    b"}\n"
)
CATALOG_INERT_TABLE = {
    "t.percent": "100% %s %d %% %1$s",
    "t.braces": "{banish} }}{{ {1} {name:d} {",
    "t.code": 'os.execute("rm -rf /") -- not a comment',
    "t.long": "function() return Nexus end; ]] setmetatable({}, {})",
    "t.markup": "|cffff0000red|r |",
}

# (case, parser, table after the assignment, expected result)
CATALOG_SHAPES = (
    ("empty English table", "english", b"{}", {}),
    ("empty packs table", "packs", b"{ }", {}),
    ("empty English value, trailing comma", "english", b'{ ["k.a"] = "", }', {"k.a": ""}),
    ("bare, bracketed and escaped pack IDs, either field order", "packs",
     b"{ -- packs\n"
     b"    xxAA = { name = [[Pack A]], entries = { [ [==[k.a]==] ] = 'A %s {x}' } },\n"
     b'    ["x\\121BB"] = { entries = {}, name = "", },\n'
     b'    _z9 = { name = "Z", entries = { ["k.a"] = "1", ["k.b"] = "2", }, }\n'
     b"}",
     {"xxAA": {"name": "Pack A", "entries": {"k.a": "A %s {x}"}},
      "xyBB": {"name": "", "entries": {}},
      "_z9": {"name": "Z", "entries": {"k.a": "1", "k.b": "2"}}}),
)

# (case, parser, whole source, error code)
CATALOG_HEADER_CASES = (
    ("empty source", "english", b"", "bad-bootstrap"),
    ("comment only", "english", b"-- Nexus = Nexus or {}\n", "bad-bootstrap"),
    ("plain table bootstrap", "english",
     b"Nexus = {}\nNexus.LocalizationEnglish = {}\n", "bad-bootstrap"),
    ("local bootstrap", "english",
     b"local Nexus = Nexus or {}\nNexus.LocalizationEnglish = {}\n", "bad-bootstrap"),
    ("and instead of or", "packs",
     b"Nexus = Nexus and {}\nNexus.LocalizationPacks = {}\n", "bad-bootstrap"),
    ("filled bootstrap table", "packs",
     b"Nexus = Nexus or { x = 1 }\nNexus.LocalizationPacks = {}\n", "bad-bootstrap"),
    ("global table bootstrap", "english",
     b"_G.Nexus = Nexus or {}\nNexus.LocalizationEnglish = {}\n", "bad-bootstrap"),
    ("byte order mark", "english", b"\xef\xbb\xbf" + CATALOG_HEADS["english"] + b"{}\n",
     "bad-bootstrap"),
    ("bootstrap only", "english", CATALOG_BOOTSTRAP, "bad-assignment"),
    ("packs assignment parsed as English", "english", CATALOG_HEADS["packs"] + b"{}\n",
     "bad-assignment"),
    ("English assignment parsed as packs", "packs", CATALOG_HEADS["english"] + b"{}\n",
     "bad-assignment"),
    ("indexed assignment", "english",
     CATALOG_BOOTSTRAP + b'Nexus["LocalizationEnglish"] = {}\n', "bad-assignment"),
    ("local assignment", "english",
     CATALOG_BOOTSTRAP + b"local LocalizationEnglish = {}\n", "bad-assignment"),
    ("fallback expression", "english",
     CATALOG_HEADS["english"] + b"Nexus.LocalizationEnglish or {}\n", "bad-assignment"),
    ("metatable wrapper", "english",
     CATALOG_HEADS["english"] + b"setmetatable({}, { __index = function() end })\n",
     "bad-assignment"),
    ("immediately called function", "packs",
     CATALOG_HEADS["packs"] + b"(function() return {} end)()\n", "bad-assignment"),
    ("missing table", "packs", CATALOG_HEADS["packs"], "bad-assignment"),
)

# (case, parser, table after the assignment, error code, (line, column) or None)
CATALOG_DUPLICATE_CASES = (
    ("repeated English key", "english", b'{ ["k.a"] = "1", ["k.a"] = "2" }',
     "duplicate-key", None),
    ("escaped-equal English key", "english", b'{["k.a"] = "1", ["k\\46a"] = "2"}',
     "duplicate-key", (2, 45)),
    ("long-bracket English key", "english", b'{ ["k.a"] = "1", [ [==[k.a]==] ] = "2" }',
     "duplicate-key", None),
    ("single-quoted English key", "english", b"{ [\"k.a\"] = '1', ['k.a'] = '2' }",
     "duplicate-key", None),
    ("repeated pack ID", "packs",
     b'{ frFR = { name = "F", entries = {} }, frFR = { name = "G", entries = {} } }',
     "duplicate-pack", None),
    ("bare and escaped bracketed pack ID", "packs",
     b'{ frFR = { name = "F", entries = {} }, ["fr\\70R"] = { name = "G", entries = {} } }',
     "duplicate-pack", None),
    ("repeated name field", "packs", b'{ frFR = { name = "F", name = "G", entries = {} } }',
     "duplicate-field", None),
    ("repeated entries field", "packs",
     b'{ frFR = { entries = {}, name = "F", entries = {} } }', "duplicate-field", None),
    ("escaped-equal entry key", "packs",
     b'{ frFR = { name = "F", entries = { ["r.x"] = "1", ["r.\\120"] = "2" } } }',
     "duplicate-key", None),
)

# (case, parser, table after the assignment, error code)
CATALOG_MALFORMED_CASES = (
    ("nested table value", "english", b'{ ["k.a"] = { "x" } }', "unexpected-token"),
    ("number value", "english", b'{ ["k.a"] = 1 }', "unexpected-token"),
    ("boolean value", "english", b'{ ["k.a"] = true }', "unexpected-token"),
    ("nil value", "english", b'{ ["k.a"] = nil }', "unexpected-token"),
    ("concatenation", "english", b'{ ["k.a"] = "a" .. "b" }', "unexpected-token"),
    ("parenthesized value", "english", b'{ ["k.a"] = ("a") }', "unexpected-token"),
    ("call value", "english", b'{ ["k.a"] = tostring("a") }', "unexpected-token"),
    ("string call value", "english", b'{ ["k.a"] = f"a" }', "unexpected-token"),
    ("function value", "english", b'{ ["k.a"] = function() return "a" end }',
     "unexpected-token"),
    ("numeric computed key", "english", b'{ [1] = "a" }', "unexpected-token"),
    ("variable computed key", "english", b'{ [k] = "a" }', "unexpected-token"),
    ("concatenated computed key", "english", b'{ ["k" .. ".a"] = "a" }', "unexpected-token"),
    ("bare English key", "english", b'{ k = "a" }', "unexpected-token"),
    ("positional value", "english", b'{ "a" }', "unexpected-token"),
    ("missing separator", "english", b'{ ["k.a"] = "a" ["k.b"] = "b" }', "unexpected-token"),
    ("leading comma", "english", b"{ , }", "unexpected-token"),
    ("double comma", "english", b'{ ["k.a"] = "a",, }', "unexpected-token"),
    ("semicolon separator", "english", b'{ ["k.a"] = "a"; }', "unexpected-token"),
    ("comparison", "english", b'{ ["k.a"] == "a" }', "unexpected-token"),
    ("non-ASCII outside a string", "english", '{ ["k.a"] = "a", \u00e9 }'.encode("utf-8"),
     "unexpected-token"),
    ("unclosed table", "english", b'{ ["k.a"] = "a",', "unexpected-end"),
    ("missing value", "english", b'{ ["k.a"] =', "unexpected-end"),
    ("missing name", "packs", b"{ frFR = { entries = {} } }", "missing-field"),
    ("missing entries", "packs", b'{ frFR = { name = "F" } }', "missing-field"),
    ("empty pack", "packs", b"{ frFR = {} }", "missing-field"),
    ("unknown field", "packs", b'{ frFR = { name = "F", entries = {}, rights = "x" } }',
     "unknown-field"),
    ("reserved word field", "packs",
     b'{ frFR = { name = "F", entries = {}, function = "x" } }', "unexpected-token"),
    ("bracketed field key", "packs", b'{ frFR = { ["name"] = "F", entries = {} } }',
     "unexpected-token"),
    ("name not a string", "packs", b"{ frFR = { name = 1, entries = {} } }", "unexpected-token"),
    ("name expression", "packs", b'{ frFR = { name = "F" .. "x", entries = {} } }',
     "unexpected-token"),
    ("entries not a table", "packs", b'{ frFR = { name = "F", entries = "x" } }',
     "unexpected-token"),
    ("bare entry key", "packs", b'{ frFR = { name = "F", entries = { k = "x" } } }',
     "unexpected-token"),
    ("nested entry value", "packs",
     b'{ frFR = { name = "F", entries = { ["k.a"] = { "x" } } } }', "unexpected-token"),
    ("pack not a table", "packs", b'{ frFR = "F" }', "unexpected-token"),
    ("positional pack", "packs", b'{ { name = "F", entries = {} } }', "unexpected-token"),
    ("reserved word pack ID", "packs", b'{ nil = { name = "F", entries = {} } }',
     "unexpected-token"),
    ("numeric pack ID", "packs", b'{ [1] = { name = "F", entries = {} } }', "unexpected-token"),
    ("metatable pack", "packs",
     b'{ frFR = setmetatable({ name = "F", entries = {} }, {}) }', "unexpected-token"),
    ("function pack", "packs", b"{ frFR = function() end }", "unexpected-token"),
    ("unclosed pack", "packs", b'{ frFR = { name = "F", entries = {}', "unexpected-end"),
)

# (case, parser, whole source, error code, (line, column) or None)
CATALOG_LEXICAL_ERROR_CASES = (
    ("source not UTF-8", "english",
     CATALOG_HEADS["english"] + b'{ ["k.a"] = "caf\xe9" }', "not-utf8", None),
    ("overlong UTF-8 in source", "english",
     CATALOG_HEADS["english"] + b'{ ["k.a"] = "\xc0\xaf" }', "not-utf8", None),
    ("encoded surrogate in source", "english",
     CATALOG_HEADS["english"] + b'{ ["k.a"] = "\xed\xa0\x80" }', "not-utf8", None),
    ("value escape not UTF-8", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = "\\200"}', "value-not-utf8", (2, 40)),
    ("value escapes encode a surrogate", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = "\\237\\160\\128"}', "value-not-utf8", (2, 40)),
    ("key escape not UTF-8", "english",
     CATALOG_HEADS["english"] + b'{["\\255"] = "a"}', "value-not-utf8", (2, 31)),
    ("pack ID escape not UTF-8", "packs",
     CATALOG_HEADS["packs"] + b'{["\\192"] = { name = "F", entries = {} }}',
     "value-not-utf8", (2, 29)),
    ("unfinished string", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = "open\n}', "unfinished-string", (2, 40)),
    ("unfinished long string", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = [==[ open ]] }', "unfinished-string", (2, 40)),
    ("unfinished long comment", "english",
     CATALOG_HEADS["english"] + b"{ --[[ open\n}", "unfinished-comment", (2, 31)),
    ("decimal escape above 255", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = "\\256"}', "invalid-escape", (2, 40)),
    ("[[ inside a level-0 long string", "english",
     CATALOG_HEADS["english"] + b'{["k.a"] = [[a [[ b]]}', "nested-long-bracket", (2, 40)),
    ("[[ inside a level-0 long comment", "english",
     b"--[[ a [[ b ]]\n" + CATALOG_HEADS["english"] + b"{}", "nested-long-bracket", (1, 1)),
)


def load_catalog_parser():
    """Load tools/l10n_catalog.py from its trusted file path. Bytecode caching
    is off while it loads, so no tools/__pycache__ entry is written."""
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location("l10n_catalog_under_test", CATALOG_TOOL)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


def catalog_pycache_names():
    """Return the entries of tools/__pycache__, sorted; empty when it is absent."""
    if not CATALOG_PYCACHE.is_dir():
        return []
    return sorted(entry.name for entry in CATALOG_PYCACHE.iterdir())


class CatalogParserGrammar(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = load_catalog_parser()

    def parser(self, which):
        return getattr(self.catalog, "parse_" + which)

    def assert_rejected(self, parse, source, code, where=None):
        with self.assertRaises(self.catalog.CatalogSyntaxError) as caught:
            parse(source)
        error = caught.exception
        self.assertEqual(error.code, code, source[:300])
        self.assertIn(error.code, self.catalog.CODES)
        if where is not None:
            self.assertEqual((error.line, error.column), where, source[:300])

    def test_current_english_file_parses_to_its_literal_table(self):
        data = (ROOT / "data/LocalizationEnglish.lua").read_bytes()
        table = self.catalog.parse_english(data)
        self.assertIs(type(table), dict)
        expected = current_english_oracle()
        # Full visible-UI scope: the dated 28 meanings keep their exact bytes
        # and order, first; every later key is new, never a changed meaning.
        self.assertEqual({key: table[key] for key in expected}, expected)
        self.assertEqual(list(table)[:len(expected)], list(expected))
        self.assertFalse(set(list(table)[len(expected):]) & set(expected))
        self.assertEqual({key: table[key] for key in CATALOG_CURRENT_ENGLISH},
                         CATALOG_CURRENT_ENGLISH)
        assert_current_reference_bytes(self, "data/LocalizationEnglish.lua", data)

    def test_current_english_is_the_committed_canonical_blob(self):
        name = "data/LocalizationEnglish.lua"
        physical = (ROOT / name).read_bytes()
        canonical = assert_current_reference_bytes(self, name, physical)
        # The Git blob ID of the canonical bytes, computed without Git.
        blob = hashlib.sha1(b"blob %d\0" % len(canonical) + canonical).hexdigest()
        # A declared successor of the dated 28-key blob: that blob is history.
        self.assertIn(name, REFERENCE_SUCCESSORS)
        self.assertNotEqual(blob, CURRENT_ENGLISH_GIT_BLOB["blob"])
        # Where Git can read it, the canonical bytes are exactly the committed blob.
        indexed = git_object_id(":" + name)
        if indexed is not None:
            self.assertEqual(blob, indexed)
        self.assertNotEqual((hashlib.sha256(canonical).hexdigest(), len(canonical)),
                            HISTORICAL_REFERENCE_INPUTS[name])
        # The physical checkout bytes are CRLF, so they are not the canonical bytes.
        self.assertNotEqual(canonical, physical)

    def test_current_packs_file_parses_to_its_literal_tables(self):
        data = (ROOT / "data/LocalizationPacks.lua").read_bytes()
        packs = self.catalog.parse_packs(data)
        self.assertIs(type(packs), dict)
        self.assertEqual(list(packs), ["frFR", "deDE", "esES", "plPL", "ptBR", "ruRU"])
        # Full visible-UI scope: the protected cohort of current English keys,
        # in English source order, with exactly the selected draft values of
        # each language; the English keys it lacks are exactly the 18 measured
        # ones (v33 slice A, SLICE_A_PACK_MISSING_KEYS) and the 20 new ones (v39
        # B/C, SLICE_BC_NEW_KEYS), with no extra key.
        # ruRU alone holds all of them (PACK_COMPLETE_IDS).
        english_keys = list(full_english_oracle())
        autonyms = {row[0]: row[3] for row in EXPECTED_PRODUCTS[1:]}
        self.assertEqual([pack_id for pack_id in packs if not pack_missing_keys(pack_id)],
                         list(PACK_COMPLETE_IDS))
        for pack_id, pack in packs.items():
            keys = pack_cohort(english_keys, pack_id)
            with self.subTest(pack_id):
                self.assertEqual(list(pack), ["name", "entries"])
                self.assertEqual(pack["name"], autonyms[pack_id])
                self.assertEqual(pack["name"], CATALOG_CURRENT_PACKS[pack_id]["name"])
                self.assertEqual(list(pack["entries"]), keys)
                self.assertEqual(len(pack["entries"]), pack_entry_count(pack_id))
                self.assertEqual(sorted(set(english_keys) - set(pack["entries"])),
                                 pack_missing_keys(pack_id))
                self.assertEqual(sorted(set(pack["entries"]) - set(english_keys)), [])
                self.assertLessEqual(set(CATALOG_CURRENT_PACKS[pack_id]["entries"]), set(keys))
                self.assertEqual(pack_value_map_sha256(pack["entries"]),
                                 CURRENT_PACK_VALUE_MAPS[pack_id])
        assert_current_reference_bytes(self, "data/LocalizationPacks.lua", data)

    def test_percent_braces_markup_and_code_in_strings_stay_inert_text(self):
        self.assertEqual(self.catalog.parse_english(CATALOG_INERT_SOURCE), CATALOG_INERT_TABLE)

    def test_comments_long_strings_and_lua_5_1_escapes_decode_exactly(self):
        source = b"\r\n".join(CATALOG_LEXICAL_LINES) + b"\r\n"
        self.assertEqual(self.catalog.parse_english(source), CATALOG_LEXICAL_TABLE)

    def test_pack_ids_fields_commas_and_empty_tables_are_syntax_only(self):
        for label, which, body, expected in CATALOG_SHAPES:
            with self.subTest(label):
                self.assertEqual(self.parser(which)(CATALOG_HEADS[which] + body), expected)

    def test_wrong_bootstrap_or_assignment_is_rejected(self):
        for label, which, source, code in CATALOG_HEADER_CASES:
            with self.subTest(label):
                self.assert_rejected(self.parser(which), source, code)

    def test_duplicates_are_found_after_decoding_before_storing(self):
        for label, which, body, code, where in CATALOG_DUPLICATE_CASES:
            with self.subTest(label):
                self.assert_rejected(self.parser(which), CATALOG_HEADS[which] + body, code, where)

    def test_malformed_nested_expression_function_and_computed_input_is_rejected(self):
        for label, which, body, code in CATALOG_MALFORMED_CASES:
            with self.subTest(label):
                self.assert_rejected(self.parser(which), CATALOG_HEADS[which] + body, code)

    def test_utf8_and_lexical_errors_have_stable_codes(self):
        for label, which, source, code, where in CATALOG_LEXICAL_ERROR_CASES:
            with self.subTest(label):
                self.assert_rejected(self.parser(which), source, code, where)

    def test_executable_prefix_suffix_and_code_are_rejected_and_never_run(self):
        english, packs = self.catalog.parse_english, self.catalog.parse_packs
        with tempfile.TemporaryDirectory() as tmp:
            marker = Path(tmp) / "executed.marker"
            touch = ('io.open("%s", "w"):close()' % marker.as_posix()).encode("utf-8")
            valid = CATALOG_HEADS["english"] + b'{ ["k.a"] = "a" }\n'
            valid_packs = CATALOG_HEADS["packs"] + b'{ frFR = { name = "F", entries = {} } }\n'
            cases = (
                ("code before the bootstrap", english, touch + b"\n" + valid, "bad-bootstrap"),
                ("code after the table", english, valid + touch + b"\n", "trailing-content"),
                ("os.execute after the table", english, valid + b'os.execute("x")\n',
                 "trailing-content"),
                ("return after the table", english, valid + b"return Nexus\n", "trailing-content"),
                ("lone terminal semicolon", english, valid.rstrip(b"\n") + b";\n",
                 "trailing-content"),
                ("semicolon then code", english, valid.rstrip(b"\n") + b"; " + touch,
                 "trailing-content"),
                ("second assignment", english, valid + b"Nexus.LocalizationEnglish = {}\n",
                 "trailing-content"),
                ("metatable after packs", packs,
                 valid_packs + b"setmetatable(Nexus.LocalizationPacks, {})\n", "trailing-content"),
                ("code before packs", packs, touch + b"\n" + valid_packs, "bad-bootstrap"),
                ("code as a value", english,
                 CATALOG_HEADS["english"] + b'{ ["k.a"] = ' + touch + b" }\n", "unexpected-token"),
                ("function value with code", english,
                 CATALOG_HEADS["english"] + b'{ ["k.a"] = (function() ' + touch
                 + b' return "a" end)() }\n', "unexpected-token"),
                ("code as an entry key", packs,
                 CATALOG_HEADS["packs"] + b'{ frFR = { name = "F", entries = { [' + touch
                 + b'] = "a" } } }\n', "unexpected-token"),
            )
            for label, parse, source, code in cases:
                with self.subTest(label):
                    self.assert_rejected(parse, source, code)
            inert = CATALOG_HEADS["english"] + b'{ ["k.a"] = [==[' + touch + b"]==] }\n"
            self.assertEqual(english(inert), {"k.a": touch.decode("utf-8")})
            self.assertFalse(marker.exists())

    def test_public_functions_take_bytes_not_paths_or_text(self):
        path = ROOT / "data/LocalizationEnglish.lua"
        text = CATALOG_HEADS["english"].decode("ascii") + "{}"
        for parse in (self.catalog.parse_english, self.catalog.parse_packs):
            for value in (str(path), path, text, None):
                with self.subTest(parse=parse.__name__, value=type(value).__name__):
                    with self.assertRaises(TypeError):
                        parse(value)
        self.assertEqual(self.catalog.parse_english(bytearray(CATALOG_HEADS["english"] + b"{}")), {})

    def test_direct_invocation_runs_the_read_only_report_command_line(self):
        env = dict(os.environ)
        env.pop("PYTHONDONTWRITEBYTECODE", None)
        names = ("data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
                 "docs/localization/KEY_CONTEXT.json",
                 "docs/localization/RELEASE_LANGUAGES.json", "Nexus.toc")
        inputs = [(ROOT / name).read_bytes() for name in names]
        before = catalog_pycache_names()
        load_catalog_parser()
        runs = [subprocess.run([sys.executable, str(CATALOG_TOOL), *args], capture_output=True,
                               cwd=str(ROOT), env=env)
                for args in ((), ("--root", str(ROOT)), ("--require-complete",))]
        self.assertEqual(catalog_pycache_names(), before)
        self.assertEqual([(ROOT / name).read_bytes() for name in names], inputs)
        expected = self.catalog.catalog_report(*inputs[:4])
        records = []
        for run, code in zip(runs, (0, 0, 1)):
            self.assertEqual(run.returncode, code, run.stderr)
            self.assertEqual(run.stderr, b"")
            self.assertTrue(run.stdout.isascii(), run.stdout[:200])
            lines = run.stdout.decode("ascii").splitlines()
            self.assertEqual(len(lines), 1, run.stdout[:200])
            record = json.loads(lines[0])
            self.assertEqual((record["record"], record["exitCode"]), ("report", code))
            self.assertEqual(record["notice"], CATALOG_NOTICE)
            self.assertEqual(record["report"], expected)
            self.assertEqual(record["toc"]["sha256"], hashlib.sha256(inputs[4]).hexdigest())
            records.append(record)
        self.assertEqual(runs[0].stdout, runs[1].stdout)
        self.assertEqual(expected["completeness"]["state"], "INCOMPLETE")
        self.assertEqual(records[2]["externalReadiness"]["state"], "NOT_ESTABLISHED")
        self.assertEqual(records[2]["externalReadiness"]["reportCompletenessState"],
                         expected["completeness"]["state"])


# B2 schema API (Refs #147): public tests of validate_catalog_data and
# CatalogValidationError. The cases were written against the six-key English
# base and its metadata. Their fixtures are independent of the implementation:
# rebuilt historical six-key English, pack and context inputs from the B1
# literals and historical_context(), plus the actual release bytes and the
# literal scalar and template cases below. Actual current checkout inputs are
# exercised separately. Each case changes one thing in memory and
# passes exact bytes to the real schema API; the expectations are independent
# literals, not the implementation's tables. No Lua is executed and main() is
# not invoked here. Coverage counts and evidence (B3a) and the command line
# (B3b) are tested in the later sections of this file.

import copy

SCHEMA_STATUS = "IMPLEMENTED_DRAFT_REVIEW_PENDING"
SCHEMA_OLD_STATUS = "PARSER_ONLY_" + "FULL_VALIDATION_PENDING"
SCHEMA_CHARGE = "readout.charge_counts"
# The runtime MAX_BASE_ENTRIES of core/Localization.lua (full visible-UI
# scope; it was 64 for the pilot cohort, then 4096). The cap and cap + 1
# controls below use it. v33 slice A: the bounded limit is 5120 (4116 planned
# meanings with 1004 headroom). This is an independent restatement, not read
# from the tool: the 5120-entry English and pack fixtures must be accepted by
# the unchanged tool code and 5121 refused (english-too-many,
# pack-too-many-entries). A tool still at 4096 refuses the 5120 fixtures.
SCHEMA_MAX_ENTRIES = 5120
# C1, Unicode spaces, line separator, zero-width, bidi, combining, BOM inside
# text and noncharacters: scalars the runtime text contract does not exclude.
SCHEMA_ALLOWED_SCALARS = (
    "\u0085", "\u00a0", "\u3000", "\u2028", "\u200b", "\u202e", "\u0301", "e\u0301",
    "a\ufeffb", "\ufdd0", "\uffff", "\U0010ffff",
)
SCHEMA_VALID_TEMPLATES = (
    "B:{banish} R:{reroll} F:{freeze}",
    "{freeze}{reroll}{banish}",
    "{{B}} {banish} {{R}} {reroll} {{F}} {freeze} }}{{",
    "{{{banish}}} {reroll} {freeze}",
    "100% {banish} %d {reroll} %s {freeze} %% %1$s",
    "Bannir\u00a0: {banish} \u2022 {reroll} \u2022 {freeze}",
    "{banish}{reroll}{freeze}" + "x" * 232,
)
SCHEMA_INVALID_TEMPLATES = (
    "{banish} {reroll}",
    "{banish} {banish} {reroll} {freeze}",
    "{banish}{reroll}{freeze}{banish}",
    "{banish} {reroll} {freeze} {other}",
    "{BANISH} {reroll} {freeze}",
    "{1} {banish} {reroll} {freeze}",
    "{banish:d} {reroll} {freeze}",
    "{banish} {reroll} {freeze} %s {0}",
    "{ banish} {reroll} {freeze}",
    "{} {banish} {reroll} {freeze}",
    "{{banish}} {reroll} {freeze}",
    "{banish} {reroll} {freeze} {",
    "{banish} {reroll} {freeze} }",
    "{banish} {reroll} {freeze} }}}",
    "|cff{banish} {reroll} {freeze}",
    "{banish} {reroll}\n{freeze}",
    "{banish}{reroll}{freeze}" + "x" * 233,
    "Charges",
)


def schema_lua_string(text):
    """A double-quoted Lua 5.1 literal of text: raw UTF-8 bytes, with decimal
    escapes for control bytes, the quote and the backslash."""
    out = bytearray(b'"')
    for byte in text.encode("utf-8"):
        if byte < 32 or byte in (34, 92, 127):
            out += b"\\%03d" % byte
        else:
            out.append(byte)
    out += b'"'
    return bytes(out)


def schema_items(table):
    return b"".join(b"[" + schema_lua_string(key) + b"] = " + schema_lua_string(value) + b", "
                    for key, value in table.items())


def schema_english_source(table):
    return CATALOG_HEADS["english"] + b"{ " + schema_items(table) + b"}\n"


def schema_packs_source(packs):
    rows = b"".join(b"[" + schema_lua_string(pack_id) + b"] = { name = "
                    + schema_lua_string(pack["name"]) + b", entries = { "
                    + schema_items(pack["entries"]) + b"} }, "
                    for pack_id, pack in packs.items())
    return CATALOG_HEADS["packs"] + b"{ " + rows + b"}\n"


def schema_json(document):
    return json.dumps(document, ensure_ascii=False).encode("utf-8")


def schema_row(context, key):
    return next(row for row in context["keys"] if row["key"] == key)


def schema_product(release, product_id):
    return next(item for item in release["products"] if item["productId"] == product_id)


def schema_slots(*names, kind="count"):
    return [{"name": name, "type": kind} for name in names]


class CatalogSchemaApi(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = load_catalog_parser()
        # Default inputs of every existing case: the coherent historical
        # six-key fixture (six literal English meanings, 18 inherited pack
        # entries, the projected six-key context) and the actual release
        # metadata without its entry-review declarations.
        cls.context = historical_context()
        cls.release = historical_release()
        cls.raw = historical_raw(cls.context)
        assert_historical_fixture(cls.catalog, cls.raw, cls.context)
        # The actual complete source, unmodified, for the current-source check.
        cls.current_raw = current_raw()
        cls.current_context = load_document("KEY_CONTEXT.json")
        cls.current_release = load_document("RELEASE_LANGUAGES.json")

    def fixture(self):
        return (copy.deepcopy(CATALOG_CURRENT_ENGLISH), copy.deepcopy(CATALOG_CURRENT_PACKS),
                copy.deepcopy(self.context), copy.deepcopy(self.release))

    def mutated(self, change):
        english, packs, context, release = self.fixture()
        change(english, packs, context, release)
        return {"english": english, "packs": packs, "context": context, "release": release}

    def run_api(self, english=None, packs=None, context=None, release=None):
        parts = []
        for name, value, render in (("english", english, schema_english_source),
                                    ("packs", packs, schema_packs_source),
                                    ("context", context, schema_json),
                                    ("release", release, schema_json)):
            if value is None:
                value = self.raw[name]
            elif not isinstance(value, (bytes, bytearray)):
                value = render(value)
            parts.append(value)
        return self.catalog.validate_catalog_data(*parts)

    def assert_invalid(self, code, **parts):
        with self.assertRaises(self.catalog.CatalogValidationError) as caught:
            self.run_api(**parts)
        self.assertEqual(caught.exception.code, code)
        self.assertIn(code, self.catalog.VALIDATION_CODES)

    def assert_cases(self, cases):
        """Each case is (label, change, expected code, or None when accepted)."""
        for label, change, code in cases:
            with self.subTest(label):
                parts = self.mutated(change)
                if code is None:
                    self.run_api(**parts)
                else:
                    self.assert_invalid(code, **parts)

    def replaced(self, name, old, new):
        self.assertEqual(self.raw[name].count(old), 1, old)
        return self.raw[name].replace(old, new)

    @staticmethod
    def add_static(english, context, key, text):
        english[key] = text
        context["keys"].append({"key": key, "kind": "text", "english": text, "placeholders": [],
                                "meaning": "synthetic fixture text for " + key})

    @staticmethod
    def set_charge(english, context, template):
        english[SCHEMA_CHARGE] = template
        schema_row(context, SCHEMA_CHARGE)["english"] = template

    def filled(self, english, context):
        for index in range(SCHEMA_MAX_ENTRIES - len(english)):
            self.add_static(english, context, "bulk.key_%04d" % index, "Bulk text %d" % index)

    def test_current_source_is_accepted_as_partial_data(self):
        result = self.run_api()
        self.assertIs(type(result), dict)
        self.assertEqual(sorted(result), ["english", "keyContext", "packs", "release"])
        self.assertEqual(result["english"], CATALOG_CURRENT_ENGLISH)
        self.assertEqual(result["packs"], CATALOG_CURRENT_PACKS)
        self.assertEqual(result["keyContext"], self.context)
        self.assertEqual(result["release"], self.release)
        self.assertEqual({row["key"] for row in result["keyContext"]["keys"]},
                         set(result["english"]))
        for pack_id, pack in result["packs"].items():
            self.assertLess(set(pack["entries"]), set(result["english"]), pack_id)
        self.assertEqual(result["release"]["validator"]["status"], SCHEMA_STATUS)
        current = self.catalog.validate_catalog_data(
            *[self.current_raw[name] for name in ("english", "packs", "context", "release")])
        self.assertIs(type(current), dict)
        self.assertEqual(sorted(current), ["english", "keyContext", "packs", "release"])
        oracle = full_english_oracle()
        self.assertEqual(current["english"], oracle)
        self.assertEqual(list(current["english"]), list(oracle))
        self.assertEqual(list(current["english"])[:len(CURRENT_KEYS)], list(current_english_oracle()))
        self.assertEqual(current["keyContext"], self.current_context)
        self.assertEqual([(row["key"], row["english"]) for row in current["keyContext"]["keys"]],
                         list(oracle.items()))
        self.assertEqual(current["release"], self.current_release)
        self.assertEqual(list(current["packs"]), PACK_IDS)
        for pack_id, pack in current["packs"].items():
            cohort = pack_cohort(list(oracle), pack_id)
            with self.subTest(pack_id):
                # The protected cohort, lacking exactly the 38 of
                # PACK_MISSING_KEYS (18 of v33 slice A, 20 of B/C); ruRU alone
                # holds every key (PACK_COMPLETE_IDS).
                self.assertEqual(list(pack["entries"]), cohort)
                self.assertEqual(sorted(set(oracle) - set(pack["entries"])),
                                 pack_missing_keys(pack_id))
                self.assertLessEqual(set(CURRENT_PACK_KEYS), set(pack["entries"]))
                self.assertEqual(pack["name"], CATALOG_CURRENT_PACKS[pack_id]["name"])
                self.assertEqual(pack_value_map_sha256(pack["entries"]),
                                 CURRENT_PACK_VALUE_MAPS[pack_id])
        for key, text in CATALOG_CURRENT_ENGLISH.items():
            self.assertEqual(current["english"][key], text, key)
        self.assertEqual(current["release"]["validator"]["status"], SCHEMA_STATUS)
        self.assertEqual((self.catalog.STATUS, self.catalog.NOTICE["fullValidation"]),
                         (SCHEMA_STATUS, "IMPLEMENTED_DRAFT"))

    def test_inputs_are_bytes_or_bytearray_only(self):
        names = ("english", "packs", "context", "release")
        for index, name in enumerate(names):
            for value in (self.raw[name].decode("utf-8"), ROOT / "data/LocalizationEnglish.lua",
                          None, memoryview(self.raw[name])):
                arguments = [self.raw[other] for other in names]
                arguments[index] = value
                with self.subTest(argument=name, value=type(value).__name__):
                    with self.assertRaises(TypeError):
                        self.catalog.validate_catalog_data(*arguments)
        result = self.catalog.validate_catalog_data(*[bytearray(self.raw[n]) for n in names])
        self.assertEqual(result["english"], CATALOG_CURRENT_ENGLISH)

    def test_parser_syntax_errors_keep_their_codes(self):
        twice = b'frFR = { name = "F", entries = {} }'
        cases = (
            ({"english": b""}, "bad-bootstrap"),
            ({"packs": CATALOG_HEADS["packs"] + b"{ " + twice + b", " + twice + b" }"},
             "duplicate-pack"),
            ({"english": CATALOG_HEADS["english"] + b'{ ["k.a"] = "\\200" }'}, "value-not-utf8"),
        )
        for parts, code in cases:
            with self.subTest(code):
                with self.assertRaises(self.catalog.CatalogSyntaxError) as caught:
                    self.run_api(**parts)
                self.assertEqual(caught.exception.code, code)

    def test_json_is_strict_utf8_single_objects_without_duplicates(self):
        version = b'"schemaVersion": 1,'
        cases = (
            ("context", self.raw["context"] + b"\xff", "json-not-utf8"),
            ("release", self.replaced("release", b'"Deutsch"', b'"Deu\xed\xa0\x80tsch"'),
             "json-not-utf8"),
            ("release", self.replaced("release", b'"Polski"', b'"Pol\xc0\xafski"'), "json-not-utf8"),
            ("context", b"\xef\xbb\xbf" + self.raw["context"], "json-invalid"),
            ("release", b'{"schema": "nexus.l10n.release_languages",}', "json-invalid"),
            ("context", self.raw["context"].rstrip()[:-1], "json-invalid"),
            ("context", self.replaced("context", version, version + b" " + version),
             "json-duplicate-member"),
            ("context", self.replaced("context", b'"group": "readout",',
                                      b'"group": "readout", "group": "other",'),
             "json-duplicate-member"),
            ("release", self.replaced("release", b'"fallbackProductId": "enUS",',
                                      b'"fallbackProductId": "enUS", "fallbackProductId": "enUS",'),
             "json-duplicate-member"),
            ("context", self.replaced("context", version, b'"schemaVersion": NaN,'),
             "json-nonstandard-constant"),
            ("release", self.replaced("release", version, b'"schemaVersion": Infinity,'),
             "json-nonstandard-constant"),
            ("release", self.replaced("release", version, b'"schemaVersion": -Infinity,'),
             "json-nonstandard-constant"),
            ("context", self.replaced("context", version, b'"schemaVersion": 1e400,'),
             "json-nonfinite-number"),
            ("release", self.replaced("release", b'"Deutsch"', b'"Deu\\ud800tsch"'),
             "json-surrogate"),
            ("context", self.replaced("context", b'"normalization": "none",',
                                      b'"normalization": "\\udc00\\ud800",'), "json-surrogate"),
            ("context", self.replaced("context", b'"refs": ["#139", "#147"],',
                                      b'"refs": ["#139", "#147"], "\\udfffx": 0,'), "json-surrogate"),
            # Upper-case hex digits name the same lone surrogate.
            ("release", self.replaced("release", b'"Deutsch"', b'"Deu\\uDBFFtsch"'),
             "json-surrogate"),
            ("context", self.replaced("context", b'"normalization": "none",',
                                      b'"normalization": "x\\uDc00",'), "json-surrogate"),
        )
        for which in ("context", "release"):
            for document in (b"[]", b'"text"', b"null", b"1", b"true"):
                cases += ((which, document, "json-top-level"),)
        for which, data, code in cases:
            with self.subTest(which=which, code=code, data=data[:60]):
                self.assert_invalid(code, **{which: data})
        pair = self.replaced("context", b'"meaning": "a list is still being prepared",',
                             b'"meaning": "a list is still being prepared \\ud83d\\ude00",')
        meaning = schema_row(self.run_api(context=pair)["keyContext"],
                             "reason.list_preparing")["meaning"]
        self.assertTrue(meaning.endswith("\U0001f600"))

    def test_context_rows_equal_the_english_key_set(self):
        extra = {"key": "reason.not_in_english", "kind": "text", "english": "Extra",
                 "placeholders": [], "meaning": "a row without an English key"}
        row = schema_row
        cases = (
            ("context row omitted", lambda e, p, c, r: c["keys"].pop(1), "context-key-mismatch"),
            ("extra context row", lambda e, p, c, r: c["keys"].append(dict(extra)),
             "context-key-mismatch"),
            ("English key without a row",
             lambda e, p, c, r: e.update({"reason.no_context_row": "No row"}),
             "context-key-mismatch"),
            ("duplicate context row",
             lambda e, p, c, r: c["keys"].append(copy.deepcopy(c["keys"][0])),
             "context-duplicate-key"),
            ("invalid context key", lambda e, p, c, r: c["keys"][0].update({"key": "Reason.Save"}),
             "invalid-key"),
            ("context row without key", lambda e, p, c, r: c["keys"][0].pop("key"), "invalid-key"),
            ("context row not an object", lambda e, p, c, r: c["keys"].append("reason.extra"),
             "context-structure"),
            ("context English drift", lambda e, p, c, r: row(c, "reason.saved_data_reading")
             .update({"english": "Reading your saved data "}), "context-english-mismatch"),
            ("source English drift",
             lambda e, p, c, r: e.update({"reason.list_preparing": "This list is being prepared"}),
             "context-english-mismatch"),
            ("context English not text",
             lambda e, p, c, r: row(c, "reason.list_preparing").update({"english": None}),
             "context-english-mismatch"),
            ("empty meaning", lambda e, p, c, r: c["keys"][2].update({"meaning": ""}),
             "context-meaning"),
            ("blank meaning", lambda e, p, c, r: c["keys"][2].update({"meaning": " \t "}),
             "context-meaning"),
            ("meaning not text", lambda e, p, c, r: c["keys"][2].update({"meaning": ["x"]}),
             "context-meaning"),
            ("meaning missing", lambda e, p, c, r: c["keys"][5].pop("meaning"), "context-meaning"),
        )
        self.assert_cases(cases)

    def test_coherent_extra_static_key_validates_with_derived_cardinality(self):
        english, packs, context, release = self.fixture()
        text = "Static {banish} }{ {1} {name:d} 100% %d %s"
        self.add_static(english, context, "reason.synthetic_extra", text)
        result = self.run_api(english, packs, context, release)
        self.assertEqual(len(result["english"]), len(CATALOG_CURRENT_ENGLISH) + 1)
        self.assertEqual(result["english"]["reason.synthetic_extra"], text)
        packs["frFR"]["entries"]["reason.synthetic_extra"] = "Texte {statique} }{"
        self.assertEqual(self.run_api(english, packs, context, release)["packs"], packs)

    def test_runtime_key_bounds_and_shape(self):
        for key in ("a.b", "a." + "b" * 62, "x9.y_z.w0", "a_.b_"):
            with self.subTest(accepted=key):
                english, packs, context, release = self.fixture()
                self.add_static(english, context, key, "Synthetic")
                self.assertIn(key, self.run_api(english, packs, context, release)["english"])
        for key in ("a." + "b" * 63, "ab", "abc", "a.", ".a.b", "a..b", "_a.b", "1a.b", "A.b",
                    "a.B", "a.1b", "a._b", "a.b-c", "a.b ", "a.\u00e9"):
            with self.subTest(rejected=key):
                english, packs, context, release = self.fixture()
                self.add_static(english, context, key, "Synthetic")
                self.assert_invalid("invalid-key", english=english, packs=packs, context=context,
                                    release=release)
        english, packs, context, release = self.fixture()
        self.filled(english, context)
        self.assertEqual(len(self.run_api(english, packs, context, release)["english"]),
                         SCHEMA_MAX_ENTRIES)
        self.add_static(english, context, "bulk.key_over", "Over")
        self.assert_invalid("english-too-many", english=english, packs=packs, context=context,
                            release=release)
        self.assert_invalid("english-empty", english={})

    def test_runtime_text_contract_bytes(self):
        accepted = ("x" * 256, "\u00e9" * 128, "\u20ac" * 85 + "a", "!", "a b") + SCHEMA_ALLOWED_SCALARS
        rejected = ("", "x" * 257, "\u00e9" * 128 + "a", " ", "     ", "\t", " \n ", "a\tb",
                    "a\nb", "a\rb", "a\x00b", "a\x1fb", "a\x7fb", "a|b", "|")
        for text in accepted:
            with self.subTest(accepted=ascii(text)[:40]):
                english, packs, context, release = self.fixture()
                self.add_static(english, context, "reason.synthetic_text", text)
                packs["frFR"]["entries"]["reason.list_preparing"] = text
                self.run_api(english, packs, context, release)
        for text in rejected:
            with self.subTest(rejected_english=ascii(text)[:40]):
                english, packs, context, release = self.fixture()
                self.add_static(english, context, "reason.synthetic_text", text)
                self.assert_invalid("invalid-text", english=english, context=context)
            with self.subTest(rejected_entry=ascii(text)[:40]):
                english, packs, context, release = self.fixture()
                packs["frFR"]["entries"]["reason.list_preparing"] = text
                self.assert_invalid("invalid-text", packs=packs)

    def test_packs_match_selected_products_and_may_be_partial(self):
        def autonym(packs, release, pack_id, name):
            packs[pack_id]["name"] = name
            schema_product(release, pack_id)["autonym"] = name
        extra_ids = ["q%sZZ" % chr(97 + index) for index in range(11)]
        cases = (
            ("missing individual entry",
             lambda e, p, c, r: p["frFR"]["entries"].pop("reason.list_preparing"), None),
            ("empty entries", lambda e, p, c, r: p["deDE"]["entries"].clear(), None),
            ("translated reordered template", lambda e, p, c, r: p["ruRU"]["entries"].update(
                {SCHEMA_CHARGE: "{freeze} \u0417 {reroll} \u041f {banish} \u0418"}), None),
            ("newly translated key", lambda e, p, c, r: p["esES"]["entries"].update(
                {"reason.wait_three_choices": "Esperando las pr\u00f3ximas tres opciones"}), None),
            ("64-byte autonym", lambda e, p, c, r: autonym(p, r, "plPL", "\u00e9" * 32), None),
            ("orphan entry", lambda e, p, c, r: p["frFR"]["entries"].update(
                {"reason.not_in_english": "Orphan"}), "orphan-entry"),
            ("invalid entry key", lambda e, p, c, r: p["frFR"]["entries"].update({"Reason.Bad": "x"}),
             "invalid-key"),
            ("unknown pack", lambda e, p, c, r: p.update({"itIT": {"name": "Italiano", "entries": {}}}),
             "pack-unknown"),
            ("missing pack", lambda e, p, c, r: p.pop("ruRU"), "pack-missing"),
            ("English pack", lambda e, p, c, r: p.update({"enUS": {"name": "English", "entries": {}}}),
             "pack-english"),
            ("16 packs", lambda e, p, c, r: p.update(
                {pack_id: {"name": pack_id, "entries": {}} for pack_id in extra_ids[:10]}),
             "pack-unknown"),
            ("17 packs", lambda e, p, c, r: p.update(
                {pack_id: {"name": pack_id, "entries": {}} for pack_id in extra_ids}), "pack-count"),
            ("65-byte autonym", lambda e, p, c, r: autonym(p, r, "plPL", "\u00e9" * 32 + "a"),
             "invalid-autonym"),
            ("autonym with pipe", lambda e, p, c, r: autonym(p, r, "frFR", "Fran|cais"),
             "invalid-autonym"),
            ("empty autonym", lambda e, p, c, r: autonym(p, r, "frFR", ""), "invalid-autonym"),
            ("blank autonym", lambda e, p, c, r: autonym(p, r, "frFR", "  "), "invalid-autonym"),
            ("autonym control", lambda e, p, c, r: autonym(p, r, "frFR", "Fran\ncais"),
             "invalid-autonym"),
            ("autonym differs from release", lambda e, p, c, r: p["frFR"].update({"name": "Francais"}),
             "release-autonym"),
            ("entry with pipe", lambda e, p, c, r: p["deDE"]["entries"].update(
                {"reason.list_preparing": "|cffff0000Liste|r"}), "invalid-text"),
            ("positional translated template", lambda e, p, c, r: p["frFR"]["entries"].update(
                {SCHEMA_CHARGE: "{1} {reroll} {freeze}"}), "invalid-template"),
        )
        self.assert_cases(cases)
        english, packs, context, release = self.fixture()
        self.filled(english, context)
        packs["frFR"]["entries"] = dict(english)
        self.run_api(english, packs, context, release)
        packs["frFR"]["entries"]["bulk.key_over"] = "Over"
        self.assert_invalid("pack-too-many-entries", english=english, packs=packs, context=context,
                            release=release)

    def test_charge_template_grammar_for_english_and_translations(self):
        for template in SCHEMA_VALID_TEMPLATES:
            with self.subTest(valid=template[:40]):
                english, packs, context, release = self.fixture()
                self.set_charge(english, context, template)
                packs["frFR"]["entries"][SCHEMA_CHARGE] = template
                result = self.run_api(english, packs, context, release)
                self.assertEqual(result["english"][SCHEMA_CHARGE], template)
                self.assertEqual(result["packs"]["frFR"]["entries"][SCHEMA_CHARGE], template)
        for template in SCHEMA_INVALID_TEMPLATES:
            with self.subTest(english=template[:40]):
                english, packs, context, release = self.fixture()
                self.set_charge(english, context, template)
                self.assert_invalid("invalid-template", english=english, context=context)
            with self.subTest(translation=template[:40]):
                english, packs, context, release = self.fixture()
                packs["plPL"]["entries"][SCHEMA_CHARGE] = template
                self.assert_invalid("invalid-template", packs=packs)

    def test_context_cannot_redefine_the_code_owned_charge_schema(self):
        save = "reason.save_in_progress"
        charge = lambda c: schema_row(c, SCHEMA_CHARGE)
        slots = lambda value: (lambda e, p, c, r: charge(c).update({"placeholders": value}))
        limit = lambda value: (lambda e, p, c, r: charge(c).update({"resultLimitBytes": value}))

        def invented(e, p, c, r):
            e["readout.extra_counts"] = "{banish} and {reroll}"
            c["keys"].append({"key": "readout.extra_counts", "kind": "format",
                              "english": "{banish} and {reroll}", "meaning": "an invented format",
                              "placeholders": schema_slots("banish", "reroll"),
                              "resultLimitBytes": 254})
        cases = (
            ("charge declared as text",
             lambda e, p, c, r: charge(c).update({"kind": "text", "placeholders": []}), "context-kind"),
            ("charge declared as text without limit", lambda e, p, c, r: (
                charge(c).update({"kind": "text", "placeholders": []}),
                charge(c).pop("resultLimitBytes")), "context-kind"),
            ("static declared as format", lambda e, p, c, r: schema_row(c, save).update(
                {"kind": "format", "placeholders": schema_slots("banish", "reroll", "freeze"),
                 "resultLimitBytes": 254}), "context-kind"),
            ("plural kind", lambda e, p, c, r: charge(c).update({"kind": "plural"}), "context-kind"),
            ("kind missing", lambda e, p, c, r: charge(c).pop("kind"), "context-kind"),
            ("invented format key", invented, "context-kind"),
            ("missing slot", slots(schema_slots("banish", "reroll")), "context-placeholders"),
            ("extra slot", slots(schema_slots("banish", "reroll", "freeze", "total")),
             "context-placeholders"),
            ("repeated slot", slots(schema_slots("banish", "banish", "reroll", "freeze")),
             "context-placeholders"),
            ("renamed slot", slots(schema_slots("banish", "reroll", "thaw")), "context-placeholders"),
            ("number type", slots(schema_slots("banish", "reroll") + schema_slots("freeze", kind="number")),
             "context-placeholders"),
            ("typed format", slots(schema_slots("banish", "reroll", "freeze", kind="d")),
             "context-placeholders"),
            ("extra slot member", slots([{"name": "banish", "type": "count", "format": "%d"}]
                                        + schema_slots("reroll", "freeze")), "context-placeholders"),
            ("slot without type", slots([{"name": "banish"}] + schema_slots("reroll", "freeze")),
             "context-placeholders"),
            ("placeholders not a list", slots("banish reroll freeze"), "context-structure"),
            ("limit 256", limit(256), "context-result-limit"),
            ("limit 253", limit(253), "context-result-limit"),
            ("limit as text", limit("254"), "context-result-limit"),
            ("limit as boolean", limit(True), "context-result-limit"),
            ("limit as float", limit(254.0), "context-result-limit"),
            ("limit missing", lambda e, p, c, r: charge(c).pop("resultLimitBytes"),
             "context-result-limit"),
            ("static claims a limit",
             lambda e, p, c, r: schema_row(c, save).update({"resultLimitBytes": 254}),
             "context-result-limit"),
            ("static claims a slot",
             lambda e, p, c, r: schema_row(c, save).update({"placeholders": schema_slots("banish")}),
             "context-placeholders"),
        )
        self.assert_cases(cases)

    def test_key_context_header_containers_and_runtime_limits(self):
        whitespace = lambda value: (
            lambda e, p, c, r: c["textContract"].update({"asciiWhitespaceBytes": value}))
        cases = (
            ("schema", lambda e, p, c, r: c.update({"schema": "nexus.l10n.other"}), "context-schema"),
            ("boolean version", lambda e, p, c, r: c.update({"schemaVersion": True}), "context-schema"),
            ("float version", lambda e, p, c, r: c.update({"schemaVersion": 1.0}), "context-schema"),
            ("text version", lambda e, p, c, r: c.update({"schemaVersion": "1"}), "context-schema"),
            ("version 2", lambda e, p, c, r: c.update({"schemaVersion": 2}), "context-schema"),
            ("contract kind", lambda e, p, c, r: c.update({"contractKind": "runtime_authority"}),
             "context-schema"),
            ("no contract kind", lambda e, p, c, r: c.pop("contractKind"), "context-schema"),
            ("authority", lambda e, p, c, r: c.update({"authority": "core/UserText.lua"}),
             "context-source"),
            ("English base", lambda e, p, c, r: c.update({"englishBase": "data/LocalizationPacks.lua"}),
             "context-source"),
            ("key bytes above runtime", lambda e, p, c, r: c["keySchema"].update({"maxBytes": 65}),
             "context-limit"),
            ("key minimum", lambda e, p, c, r: c["keySchema"].update({"minBytes": 2}), "context-limit"),
            ("text bytes below runtime",
             lambda e, p, c, r: c["textContract"].update({"maxBytes": 254}), "context-limit"),
            ("text minimum", lambda e, p, c, r: c["textContract"].update({"minBytes": 0}),
             "context-limit"),
            ("whitespace omits 11", whitespace([9, 10, 12, 13, 32]), "context-limit"),
            ("Unicode whitespace added", whitespace([9, 10, 11, 12, 13, 32, 133]), "context-limit"),
            ("whitespace as text", whitespace(["9", "10", "11", "12", "13", "32"]), "context-limit"),
            ("printf percent", lambda e, p, c, r: c["templateGrammar"].update({"percentSign": "printf"}),
             "context-grammar"),
            ("brace escapes",
             lambda e, p, c, r: c["templateGrammar"].update({"literalBraces": {"[[": "{"}}),
             "context-grammar"),
            ("keys object", lambda e, p, c, r: c.update({"keys": {}}), "context-structure"),
            ("no window families", lambda e, p, c, r: c.pop("windowFamilies"), "context-structure"),
            ("pack coverage list", lambda e, p, c, r: c.update({"packCoverage": []}),
             "context-structure"),
            ("adoption text", lambda e, p, c, r: c.update({"currentAdoption": "PENDING"}),
             "context-structure"),
            ("no template grammar", lambda e, p, c, r: c.pop("templateGrammar"), "context-structure"),
            ("historical pin differs",
             lambda e, p, c, r: c.update({"sourcePin": {"base": "0" * 40, "tree": "f" * 40}}), None),
            ("later field", lambda e, p, c, r: c.update({"laterCoverage": {"status": "PENDING"}}),
             None),
        )
        self.assert_cases(cases)

    def test_release_metadata_products_and_sources(self):
        product = schema_product
        cases = (
            ("schema", lambda e, p, c, r: r.update({"schema": "nexus.l10n.other"}), "release-schema"),
            ("boolean version", lambda e, p, c, r: r.update({"schemaVersion": True}), "release-schema"),
            ("contract kind", lambda e, p, c, r: r.update({"contractKind": "release_authority"}),
             "release-schema"),
            ("validator path", lambda e, p, c, r: r["validator"].update({"path": "tools/other.py"}),
             "release-validator"),
            ("previous validator status",
             lambda e, p, c, r: r["validator"].update({"status": SCHEMA_OLD_STATUS}),
             "release-validator"),
            ("validator not an object",
             lambda e, p, c, r: r.update({"validator": "tools/l10n_catalog.py"}), "release-validator"),
            ("fallback product", lambda e, p, c, r: r.update({"fallbackProductId": "frFR"}),
             "release-products"),
            ("products object", lambda e, p, c, r: r.update({"products": {}}), "release-structure"),
            ("duplicate product ID",
             lambda e, p, c, r: r["products"].append(copy.deepcopy(r["products"][1])),
             "release-duplicate-product"),
            ("missing product", lambda e, p, c, r: r["products"].pop(4), "release-products"),
            ("unknown product", lambda e, p, c, r: r["products"].append(
                dict(copy.deepcopy(r["products"][1]), productId="itIT")), "release-products"),
            ("client-style product ID",
             lambda e, p, c, r: product(r, "frFR").update({"productId": "fr"}), "release-products"),
            ("product ID not text",
             lambda e, p, c, r: product(r, "esES").update({"productId": 7}), "release-structure"),
            ("pack declared as baseline",
             lambda e, p, c, r: product(r, "frFR").update({"kind": "english_baseline"}),
             "release-product-kind"),
            ("English declared as pack",
             lambda e, p, c, r: product(r, "enUS").update({"kind": "optional_ui_pack"}),
             "release-product-kind"),
            ("English autonym", lambda e, p, c, r: product(r, "enUS").update({"autonym": "Anglais"}),
             "release-autonym"),
            ("pack autonym", lambda e, p, c, r: product(r, "deDE").update({"autonym": "German"}),
             "release-autonym"),
            ("missing autonym", lambda e, p, c, r: product(r, "ruRU").pop("autonym"),
             "release-structure"),
            ("English text source", lambda e, p, c, r: product(r, "enUS").update(
                {"textSource": "data/LocalizationPacks.lua"}), "release-text-source"),
            ("pack text source", lambda e, p, c, r: product(r, "plPL").update(
                {"textSource": "data/LocalizationEnglish.lua"}), "release-text-source"),
            ("product ID as client locale", lambda e, p, c, r: product(r, "ptBR").update(
                {"productIdIsClientLocale": True}), "release-client-locale"),
        )
        self.assert_cases(cases)
        english, packs, context, release = self.fixture()
        release["laterEvidence"] = {"status": "PENDING", "records": []}
        product(release, "frFR")["laterCoverage"] = {"status": "PENDING"}
        result = self.run_api(release=release)
        self.assertEqual(result["release"], release)
        self.assertEqual(product(result["release"], "frFR")["review"],
                         product(self.release, "frFR")["review"])



# B3a coverage report API (Refs #147): public tests of catalog_report and
# CatalogEvidenceError. Each case builds exact bytes in memory from the
# literal tables above and calls the public API. Expected counts come from
# those tables or from the fixture being built, never from the implementation.
# Reviewer names and evidence URLs here are synthetic, fixture-only values:
# they name no person, record no review and claim no fluent, human or native
# acceptance. No file is written, no Lua is executed and main() is not
# invoked here; the filesystem command line belongs to B3b.

import hashlib

REPORT_CATEGORIES = (
    "translated_and_reviewed", "reviewed_legitimately_identical",
    "deliberate_english_placeholder", "draft_unreviewed", "missing", "invalid", "obsolete",
)
REPORT_IN_DENOMINATOR = REPORT_CATEGORIES[:6]
REPORT_FIXTURE_REVIEWER = "Synthetic Fixture Reviewer A (fixture-only, not a person)"
REPORT_OTHER_REVIEWER = "Synthetic Fixture Reviewer B (fixture-only, not a person)"
REPORT_FIXTURE_REFERENCE = "https://example.invalid/fixture-only/review-evidence"
REPORT_NOT_EVIDENCE = "not evidence of fluent competence, contributor rights or native truth"
REPORT_SAVE = "reason.save_in_progress"
REPORT_LIST = "reason.list_preparing"
REPORT_FILL = {
    "reason.wait_three_choices": "Synthetic fixture wait text",
    "reason.wait_pending_pick_count": "Synthetic fixture pick-count text",
    "readout.charge_counts": "Synthetic fixture {freeze} {reroll} {banish}",
}
REPORT_PENDING_GATES = {
    "technicalAuthorReview": {"status": "pending", "recordCount": 0},
    "fluentHumanAcceptance": {"status": "pending", "recordCount": 0,
                              "responsibility": "UNASSIGNED"},
    "nativeAcceptance": {"status": "NOT_RUN", "recordCount": 0},
}
REPORT_REMAINING_REASONS = {
    "review-gate-not-established", "family-semantic-status", "family-coverage-status",
    "family-no-adopted-key", "keys-without-family", "adoption-semantic-coverage",
    "other-visible-copy", "visible-text-denominator", "terminology-status",
    "native-fact-not-established",
}


def report_sha(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def report_declaration(product_id, key, text, decision="translated", **changes):
    """A synthetic, fixture-only entry-review declaration for text."""
    record = {"productId": product_id, "key": key, "translatedTextSha256": report_sha(text),
              "reviewer": REPORT_FIXTURE_REVIEWER, "decision": decision,
              "evidenceReference": REPORT_FIXTURE_REFERENCE, "status": "declared"}
    record.update(changes)
    return record


def report_without(record, field):
    record = dict(record)
    record.pop(field)
    return record


def report_add_static(english, context, key, text):
    english[key] = text
    context["keys"].append({"key": key, "kind": "text", "english": text, "placeholders": [],
                            "meaning": "synthetic fixture text for " + key})


def report_codes(report):
    return {reason["code"] for reason in report["completeness"]["reasons"]}


def report_reasons(report, code, subject=None):
    return [reason for reason in report["completeness"]["reasons"]
            if reason["code"] == code and (subject is None or reason["subject"] == subject)]


def report_product(report, product_id):
    return next(row for row in report["products"] if row["productId"] == product_id)


class CatalogCoverageReport(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = load_catalog_parser()
        # Every case here reports on the coherent historical six-key fixture
        # with the actual release metadata without its entry-review
        # declarations; actual complete reports are checked in
        # CatalogCurrentSource below, never through this fixture.
        cls.context = historical_context()
        cls.release = historical_release()
        cls.raw = historical_raw(cls.context)
        assert_historical_fixture(cls.catalog, cls.raw, cls.context)

    def fixture(self):
        return (copy.deepcopy(CATALOG_CURRENT_ENGLISH), copy.deepcopy(CATALOG_CURRENT_PACKS),
                copy.deepcopy(self.context), copy.deepcopy(self.release))

    def inputs(self, english=None, packs=None, context=None, release=None):
        parts = []
        for name, value, render in (("english", english, schema_english_source),
                                    ("packs", packs, schema_packs_source),
                                    ("context", context, schema_json),
                                    ("release", release, schema_json)):
            if value is None:
                value = self.raw[name]
            elif not isinstance(value, (bytes, bytearray)):
                value = render(value)
            parts.append(value)
        return parts

    def report(self, **parts):
        return self.catalog.catalog_report(*self.inputs(**parts))

    def declared(self, records, release=None):
        release = copy.deepcopy(self.release if release is None else release)
        release["entryReview"]["declarations"] = copy.deepcopy(records)
        return release

    def assert_evidence(self, code, **parts):
        with self.assertRaises(self.catalog.CatalogEvidenceError) as caught:
            self.report(**parts)
        self.assertEqual(caught.exception.code, code)
        self.assertIn(code, self.catalog.EVIDENCE_CODES)

    def assert_reconciled(self, row, english_keys):
        self.assertEqual(list(row["counts"]), list(REPORT_CATEGORIES))
        self.assertEqual(list(row["keys"]), list(REPORT_CATEGORIES))
        for category in REPORT_CATEGORIES:
            self.assertEqual(row["counts"][category], len(row["keys"][category]), category)
            self.assertEqual(row["keys"][category], sorted(row["keys"][category]), category)
        listed = [key for category in REPORT_IN_DENOMINATOR for key in row["keys"][category]]
        self.assertEqual(len(listed), len(set(listed)))
        self.assertEqual(sorted(listed), sorted(english_keys))
        self.assertEqual(row["denominator"], len(english_keys))
        self.assertEqual(row["reconciliation"], {"denominator": len(english_keys),
                                                 "inDenominatorTotal": len(english_keys)})
        self.assertEqual((row["counts"]["invalid"], row["counts"]["obsolete"]), (0, 0))

    def test_current_release_records_the_qualified_declarations_and_states_the_limit(self):
        actual = load_document("RELEASE_LANGUAGES.json")
        contract = actual["entryReview"]
        self.assertEqual(contract["contract"], "nexus.l10n.entry_review_declaration")
        self.assertEqual(contract["contractVersion"], 1)
        declarations = contract["declarations"]
        self.assertEqual(len(declarations), sum(CURRENT_DECLARED_COUNTS.values()))
        self.assertEqual(pack_value_map_sha256(declarations), CURRENT_DECLARATIONS_SHA256)
        self.assertEqual({pack_id: len(current_declaration_keys(actual, pack_id))
                          for pack_id in PACK_IDS}, CURRENT_DECLARED_COUNTS)
        for row in declarations:
            self.assertEqual(list(row), ["productId", "key", "translatedTextSha256", "reviewer",
                                         "decision", "evidenceReference", "status"])
        # Three distinct evidence cohorts, each bound to its own reviewer and
        # reference: the 529 original records stay first and byte-for-value
        # unchanged; exactly the six neutral-template records follow; then
        # exactly the four frFR Echo quality records. No cohort's reviewer
        # or reference may stand in for another's.
        original = declarations[:ORIGINAL_DECLARATION_COUNT]
        neutral_end = ORIGINAL_DECLARATION_COUNT + len(NEUTRAL_TEMPLATE_DECLARATIONS)
        neutral = declarations[ORIGINAL_DECLARATION_COUNT:neutral_end]
        echo = declarations[neutral_end:]
        self.assertEqual(len(original), ORIGINAL_DECLARATION_COUNT)
        self.assertEqual(pack_value_map_sha256(original), ORIGINAL_DECLARATIONS_SHA256)
        for row in original:
            self.assertEqual((row["reviewer"], row["decision"], row["evidenceReference"],
                              row["status"]),
                             (CURRENT_DECLARATION_REVIEWER, "legitimately_identical",
                              CURRENT_DECLARATION_REFERENCE, "declared"))
        self.assertEqual(neutral, NEUTRAL_TEMPLATE_DECLARATIONS)
        self.assertNotIn(NEUTRAL_TEMPLATE_KEY, {row["key"] for row in original})
        # The neutral records bind the literal wrapper text, not a value read
        # from the packs under test.
        self.assertEqual({row["translatedTextSha256"] for row in neutral},
                         {report_sha(NEUTRAL_TEMPLATE_TEXT)})
        self.assertNotEqual((NEUTRAL_TEMPLATE_REVIEWER, NEUTRAL_TEMPLATE_REFERENCE),
                            (CURRENT_DECLARATION_REVIEWER, CURRENT_DECLARATION_REFERENCE))
        # Cohort 3 binds each record to the literal English text its frFR entry
        # keeps, by its own reviewer and reference; no frFR key is declared twice.
        self.assertEqual(echo, ECHO_QUALITY_DECLARATIONS)
        self.assertEqual([row["translatedTextSha256"] for row in echo],
                         [report_sha(text) for _, text, _ in ECHO_QUALITY_TEXTS])
        self.assertNotIn((ECHO_QUALITY_REVIEWER, ECHO_QUALITY_REFERENCE),
                         {(CURRENT_DECLARATION_REVIEWER, CURRENT_DECLARATION_REFERENCE),
                          (NEUTRAL_TEMPLATE_REVIEWER, NEUTRAL_TEMPLATE_REFERENCE)})
        self.assertTrue({row["key"] for row in echo}.isdisjoint(
            {row["key"] for row in original + neutral if row["productId"] == "frFR"}))
        # The historical fixture view stays declaration-free.
        self.assertEqual(self.release["entryReview"]["declarations"], [])
        self.assertEqual({k: v for k, v in actual.items() if k != "entryReview"},
                         {k: v for k, v in self.release.items() if k != "entryReview"})
        self.assertIn(REPORT_NOT_EVIDENCE, contract["notEvidenceOf"])
        self.assertEqual(self.release["terminology"], {
            "status": "pending",
            "reference": "docs/localization/KEYS_AND_GLOSSARY.md (historical proposal, unchanged)",
            "gameTermWording": "UNKNOWN until a verified client reference exists",
        })
        self.assertIn(REPORT_NOT_EVIDENCE, self.catalog.EVIDENCE_NOTICE)
        self.assertEqual(self.catalog.NOTICE["fullValidation"], "IMPLEMENTED_DRAFT")
        self.assertEqual(self.catalog.NOTICE["validationScope"], CATALOG_NOTICE["validationScope"])
        self.assertEqual(self.report()["validationScope"], CATALOG_NOTICE["validationScope"])
        plan = " ".join(read_text("docs/localization/FULL_COVERAGE.md").split())
        for required in ("catalog_report", "CatalogEvidenceError", REPORT_NOT_EVIDENCE, "B3b",
                         "IMPLEMENTED_DRAFT", "Author execution of the new tests: NOT_RUN"):
            self.assertIn(required, plan)

    def test_supplied_partial_data_derives_draft_and_missing_per_optional_pack(self):
        report = self.report()
        english_keys = sorted(CATALOG_CURRENT_ENGLISH)
        self.assertEqual((report["schema"], report["schemaVersion"], report["tool"]),
                         ("nexus.l10n.coverage_report", 1, "tools/l10n_catalog.py"))
        self.assertEqual((report["status"], report["fullValidation"]),
                         (SCHEMA_STATUS, "IMPLEMENTED_DRAFT"))
        self.assertEqual(report["categories"], list(REPORT_CATEGORIES))
        self.assertEqual(tuple(self.catalog.ENTRY_CATEGORIES), REPORT_CATEGORIES)
        baseline = report["englishBaseline"]
        self.assertEqual((baseline["productId"], baseline["kind"], baseline["keyCount"]),
                         ("enUS", "english_baseline", len(english_keys)))
        self.assertEqual(baseline["keys"], english_keys)
        self.assertEqual([row["productId"] for row in report["products"]], PACK_IDS)
        autonyms = {row[0]: row[3] for row in EXPECTED_PRODUCTS}
        for row in report["products"]:
            pack_id = row["productId"]
            with self.subTest(pack_id):
                self.assert_reconciled(row, english_keys)
                self.assertEqual((row["kind"], row["autonym"]),
                                 ("optional_ui_pack", autonyms[pack_id]))
                self.assertEqual(row["keys"]["draft_unreviewed"], sorted(STATIC_AT_BASE))
                self.assertEqual(row["keys"]["missing"], sorted(MISSING_AT_BASE))
                for category in REPORT_CATEGORIES:
                    if category not in ("draft_unreviewed", "missing"):
                        self.assertEqual(row["keys"][category], [], category)
                self.assertEqual(row["entriesPresent"],
                                 len(CATALOG_CURRENT_PACKS[pack_id]["entries"]))
                self.assertEqual(row["declarationsApplied"], 0)
                self.assertEqual(report_reasons(report, "entries-missing", pack_id)[0]["keys"],
                                 sorted(MISSING_AT_BASE))
                self.assertEqual(
                    report_reasons(report, "entries-draft-unreviewed", pack_id)[0]["keys"],
                    sorted(STATIC_AT_BASE))
        self.assertEqual((report["evidence"]["declarationCount"],
                          report["evidence"]["qualifiedDeclarations"]), (0, 0))
        self.assertEqual(report["pseudoAndTestData"]["shippedProductIds"], [])
        self.assertEqual(report["reviewGates"],
                         [{"productId": row[0], "gates": REPORT_PENDING_GATES}
                          for row in EXPECTED_PRODUCTS])
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")
        self.assertEqual(report["completeness"]["reasonCount"],
                         len(report["completeness"]["reasons"]))
        self.assertLessEqual(REPORT_REMAINING_REASONS, report_codes(report))

    def test_every_family_shared_unassigned_keys_and_no_family_denominator(self):
        report = self.report()
        families = report["families"]
        self.assertEqual([(f["name"], f["proposedKeyFamily"], f["issue"], f["paths"])
                          for f in families], EXPECTED_FAMILIES)
        declared = {f["name"]: f["adoptedKeys"] for f in self.context["windowFamilies"]}
        self.assertEqual(declared["Main panel (HUD)"], [SCHEMA_CHARGE])
        for family in families:
            with self.subTest(family["name"]):
                adopted = declared[family["name"]]
                self.assertEqual(family["adoptedKeys"], adopted)
                self.assertEqual(family["adoptedKeyCount"], len(adopted))
                self.assertEqual((family["semanticStatus"], family["coverageStatus"]),
                                 ("PENDING", "PENDING"))
                self.assertEqual(family["state"], "INCOMPLETE")
                codes = [reason["code"] for reason in family["reasons"]]
                self.assertEqual(codes[:2], ["family-semantic-status", "family-coverage-status"])
                self.assertEqual("family-no-adopted-key" in codes, not adopted)
                self.assertEqual([row["productId"] for row in family["products"]], PACK_IDS)
                for row in family["products"]:
                    self.assertEqual(sum(row["counts"].values()), len(adopted))
                    self.assertEqual(row["keys"]["missing"],
                                     [key for key in sorted(adopted) if key in MISSING_AT_BASE])
        self.assertEqual([(r["subject"], r["value"], r["keys"])
                          for r in report_reasons(report, "family-entries-not-reviewed")],
                         [("Main panel (HUD)", pack_id, [SCHEMA_CHARGE]) for pack_id in PACK_IDS])
        unassigned = sorted(set(CATALOG_CURRENT_ENGLISH) - {SCHEMA_CHARGE})
        self.assertEqual([row["key"] for row in report["unassignedKeys"]], unassigned)
        for row in report["unassignedKeys"]:
            expected = "missing" if row["key"] in MISSING_AT_BASE else "draft_unreviewed"
            self.assertEqual(row["products"], [{"productId": pack_id, "category": expected}
                                               for pack_id in PACK_IDS])
        self.assertEqual(report_reasons(report, "keys-without-family")[0]["keys"], unassigned)
        references = [key for keys in declared.values() for key in keys]
        denominator = report["denominator"]
        self.assertEqual(denominator["englishKeys"], len(CATALOG_CURRENT_ENGLISH))
        self.assertEqual(denominator["familyAdoptedKeyReferences"], len(references))
        self.assertEqual(denominator["distinctFamilyAdoptedKeys"], len(set(references)))
        self.assertEqual(denominator["keysOnMultipleFamilies"], [])
        self.assertEqual(denominator["keysWithoutFamily"], unassigned)
        surfaces = report["surfaces"]
        self.assertEqual(surfaces["currentAdoptionKeys"], self.context["currentAdoption"]["keys"])
        self.assertEqual(surfaces["allWindowSemanticCoverage"], "PENDING")
        self.assertEqual(surfaces["visibleTextDenominator"], "NOT_ESTABLISHED")
        other = self.context["otherVisibleCopy"]
        self.assertEqual([item["status"] for item in surfaces["otherVisibleCopy"]],
                         ["PENDING_CLASSIFICATION"] * len(other))
        self.assertEqual(len(report_reasons(report, "other-visible-copy")), len(other))
        self.assertEqual(report_reasons(report, "visible-text-denominator")[0]["value"],
                         "NOT_ESTABLISHED")
        native = report["nativeFacts"]
        self.assertEqual(native["establishedByThisReport"], "NOT_RUN")
        self.assertEqual((native["declared"]["fontFace"], native["declared"]["glyphCoverage"],
                          native["declared"]["nativeLayout"]), ("UNKNOWN", "UNKNOWN", "NOT_RUN"))
        self.assertEqual(report_reasons(report, "native-fact-not-established",
                                        "release.clientEvidence.fontFace")[0]["value"], "UNKNOWN")

    def test_shared_key_on_two_families_counts_once_in_the_denominator(self):
        english, packs, context, release = self.fixture()
        shared = "reason.synthetic_shared"
        report_add_static(english, context, shared, "Synthetic shared fixture text")
        families = {family["name"]: family for family in context["windowFamilies"]}
        families["Main panel (HUD)"]["adoptedKeys"].append(shared)
        families["Help"]["adoptedKeys"].append(shared)
        report = self.report(english=english, packs=packs, context=context, release=release)
        english_keys = sorted(english)
        self.assertEqual(len(english_keys), len(CATALOG_CURRENT_ENGLISH) + 1)
        references = [key for family in context["windowFamilies"] for key in family["adoptedKeys"]]
        denominator = report["denominator"]
        self.assertEqual(denominator["englishKeys"], len(english_keys))
        self.assertEqual(denominator["keysOnMultipleFamilies"], [shared])
        self.assertEqual(denominator["familyAdoptedKeyReferences"], len(references))
        self.assertEqual(denominator["distinctFamilyAdoptedKeys"], len(set(references)))
        self.assertLess(len(set(references)), len(references))
        self.assertEqual(denominator["keysWithoutFamily"],
                         sorted(set(CATALOG_CURRENT_ENGLISH) - {SCHEMA_CHARGE}))
        self.assertEqual(len(report["families"]), len(EXPECTED_FAMILIES))
        rows = {family["name"]: family for family in report["families"]}
        self.assertEqual(rows["Help"]["adoptedKeys"], [shared])
        self.assertEqual(rows["Main panel (HUD)"]["adoptedKeys"], [SCHEMA_CHARGE, shared])
        for product in rows["Help"]["products"]:
            self.assertEqual(product["keys"]["missing"], [shared])
        for row in report["products"]:
            self.assert_reconciled(row, english_keys)
            self.assertEqual(row["keys"]["missing"], sorted(MISSING_AT_BASE + [shared]))

    def test_coherent_added_static_key_updates_every_denominator(self):
        english, packs, context, release = self.fixture()
        extra = "reason.synthetic_extra"
        report_add_static(english, context, extra, "Synthetic extra fixture text")
        packs["frFR"]["entries"][extra] = "Texte de fixture synthetique"
        report = self.report(english=english, packs=packs, context=context, release=release)
        english_keys = sorted(english)
        self.assertEqual(report["englishBaseline"]["keyCount"], len(CATALOG_CURRENT_ENGLISH) + 1)
        self.assertEqual(report["denominator"]["englishKeys"], len(english_keys))
        for row in report["products"]:
            with self.subTest(row["productId"]):
                self.assert_reconciled(row, english_keys)
                if row["productId"] == "frFR":
                    draft, missing = STATIC_AT_BASE + [extra], MISSING_AT_BASE
                else:
                    draft, missing = STATIC_AT_BASE, MISSING_AT_BASE + [extra]
                self.assertEqual(row["keys"]["draft_unreviewed"], sorted(draft))
                self.assertEqual(row["keys"]["missing"], sorted(missing))
        self.assertIn(extra, report["denominator"]["keysWithoutFamily"])
        self.assertIn(extra, [row["key"] for row in report["unassignedKeys"]])

    def test_no_declared_family_leaves_every_key_without_family(self):
        context = copy.deepcopy(self.context)
        context["windowFamilies"] = []
        report = self.report(context=context)
        self.assertEqual(report["families"], [])
        self.assertEqual(report["denominator"]["englishKeys"], len(CATALOG_CURRENT_ENGLISH))
        self.assertEqual(report["denominator"]["keysWithoutFamily"],
                         sorted(CATALOG_CURRENT_ENGLISH))
        self.assertEqual(len(report_reasons(report, "no-window-family")), 1)
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")

    def test_filling_missing_known_entries_still_leaves_concrete_reasons(self):
        english, packs, context, release = self.fixture()
        for pack in packs.values():
            pack["entries"].update(REPORT_FILL)
        report = self.report(packs=packs)
        english_keys = sorted(CATALOG_CURRENT_ENGLISH)
        for row in report["products"]:
            self.assert_reconciled(row, english_keys)
            self.assertEqual(row["keys"]["draft_unreviewed"], english_keys)
            self.assertEqual(row["counts"]["missing"], 0)
            self.assertEqual(row["entriesPresent"], len(english_keys))
        codes = report_codes(report)
        self.assertNotIn("entries-missing", codes)
        self.assertEqual([r["subject"] for r in report_reasons(report, "entries-draft-unreviewed")],
                         PACK_IDS)
        self.assertLessEqual(REPORT_REMAINING_REASONS, codes)
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")
        records = [report_declaration(pack_id, key, text) for pack_id, pack in packs.items()
                   for key, text in sorted(pack["entries"].items())]
        reviewed = self.report(packs=packs, release=self.declared(records))
        for row in reviewed["products"]:
            self.assert_reconciled(row, english_keys)
            self.assertEqual(row["keys"]["translated_and_reviewed"], english_keys)
            self.assertEqual(row["declarationsApplied"], len(english_keys))
        codes = report_codes(reviewed)
        self.assertEqual([code for code in codes if code.startswith("entries-")], [])
        self.assertNotIn("family-entries-not-reviewed", codes)
        self.assertLessEqual(REPORT_REMAINING_REASONS, codes)
        self.assertEqual(reviewed["completeness"]["state"], "INCOMPLETE")
        self.assertEqual(len(report_reasons(reviewed, "review-gate-not-established")),
                         len(EXPECTED_PRODUCTS) * len(REPORT_PENDING_GATES))
        self.assertEqual(reviewed["reviewGates"], report["reviewGates"])
        self.assertEqual(reviewed["evidence"]["qualifiedDeclarations"], len(records))

    def test_english_identical_entry_is_a_placeholder_not_a_translation(self):
        english, packs, context, release = self.fixture()
        packs["frFR"]["entries"][REPORT_LIST] = CATALOG_CURRENT_ENGLISH[REPORT_LIST]
        packs["deDE"]["entries"][SCHEMA_CHARGE] = CATALOG_CURRENT_ENGLISH[SCHEMA_CHARGE]
        report = self.report(packs=packs)
        french, german = report_product(report, "frFR"), report_product(report, "deDE")
        self.assertEqual(french["keys"]["deliberate_english_placeholder"], [REPORT_LIST])
        self.assertEqual(french["keys"]["draft_unreviewed"],
                         sorted(set(STATIC_AT_BASE) - {REPORT_LIST}))
        self.assertEqual(german["keys"]["deliberate_english_placeholder"], [SCHEMA_CHARGE])
        self.assertEqual(german["keys"]["missing"], sorted(set(MISSING_AT_BASE) - {SCHEMA_CHARGE}))
        for row in (french, german):
            self.assert_reconciled(row, sorted(CATALOG_CURRENT_ENGLISH))
            self.assertEqual(row["keys"]["translated_and_reviewed"]
                             + row["keys"]["reviewed_legitimately_identical"], [])
        self.assertEqual(report_reasons(report, "entries-deliberate-english-placeholder",
                                        "frFR")[0]["keys"], [REPORT_LIST])

    def test_qualified_synthetic_declarations_classify_without_acceptance(self):
        english, packs, context, release = self.fixture()
        same = CATALOG_CURRENT_ENGLISH[REPORT_LIST]
        packs["frFR"]["entries"][REPORT_LIST] = same
        save = packs["frFR"]["entries"][REPORT_SAVE]
        release = self.declared([report_declaration("frFR", REPORT_SAVE, save),
                                 report_declaration("frFR", REPORT_LIST, same,
                                                    "legitimately_identical")])
        report = self.report(packs=packs, release=release)
        french = report_product(report, "frFR")
        self.assert_reconciled(french, sorted(CATALOG_CURRENT_ENGLISH))
        self.assertEqual(french["keys"]["translated_and_reviewed"], [REPORT_SAVE])
        self.assertEqual(french["keys"]["reviewed_legitimately_identical"], [REPORT_LIST])
        self.assertEqual(french["keys"]["draft_unreviewed"], ["reason.saved_data_reading"])
        self.assertEqual(french["keys"]["missing"], sorted(MISSING_AT_BASE))
        self.assertEqual(french["declarationsApplied"], 2)
        for row in report["products"]:
            if row["productId"] != "frFR":
                self.assertEqual(row["keys"]["draft_unreviewed"], sorted(STATIC_AT_BASE))
        evidence = report["evidence"]
        self.assertEqual((evidence["declarationCount"], evidence["qualifiedDeclarations"]), (2, 2))
        self.assertIn(REPORT_NOT_EVIDENCE, evidence["notEvidenceOf"])
        self.assertEqual(report["reviewGates"][1], {"productId": "frFR",
                                                    "gates": REPORT_PENDING_GATES})
        self.assertEqual(len(report_reasons(report, "review-gate-not-established",
                                            "frFR.fluentHumanAcceptance")), 1)
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")
        self.assertEqual(self.release["entryReview"]["declarations"], [])

    def test_invalid_declarations_are_rejected(self):
        fr_save = CATALOG_CURRENT_PACKS["frFR"]["entries"][REPORT_SAVE]
        de_save = CATALOG_CURRENT_PACKS["deDE"]["entries"][REPORT_SAVE]
        good = lambda **changes: dict(report_declaration("frFR", REPORT_SAVE, fr_save), **changes)
        cases = (
            ("hash of other text", [good(translatedTextSha256=report_sha("other text"))],
             "evidence-stale"),
            ("hash of the German entry", [good(translatedTextSha256=report_sha(de_save))],
             "evidence-stale"),
            ("hash of the English text", [good(translatedTextSha256=report_sha(
                CATALOG_CURRENT_ENGLISH[REPORT_SAVE]))], "evidence-stale"),
            ("French text declared for German", [good(productId="deDE")], "evidence-stale"),
            ("hash bound to another key", [good(key=REPORT_LIST)], "evidence-stale"),
            ("upper-case hash", [good(translatedTextSha256=report_sha(fr_save).upper())],
             "evidence-hash-format"),
            ("short hash", [good(translatedTextSha256=report_sha(fr_save)[:63])],
             "evidence-hash-format"),
            ("hash null", [good(translatedTextSha256=None)], "evidence-type"),
            ("unknown product", [good(productId="itIT")], "evidence-unknown-product"),
            ("English baseline product", [good(productId="enUS")], "evidence-unknown-product"),
            ("unknown key", [good(key="reason.not_in_english")], "evidence-unknown-key"),
            ("declaration for a missing entry", [report_declaration(
                "frFR", "reason.wait_three_choices", "Synthetic fixture wait text")],
             "evidence-no-entry"),
            ("duplicate declaration", [good(), good()], "evidence-duplicate"),
            ("conflicting reviewer", [good(), good(reviewer=REPORT_OTHER_REVIEWER)],
             "evidence-conflict"),
            ("conflicting reference",
             [good(), good(evidenceReference=REPORT_FIXTURE_REFERENCE + "/second")],
             "evidence-conflict"),
            ("identical decision on differing text", [good(decision="legitimately_identical")],
             "evidence-decision-mismatch"),
            ("unknown decision", [good(decision="approved")], "evidence-decision"),
            ("decision boolean", [good(decision=True)], "evidence-type"),
            ("reviewed boolean field added", [dict(good(), reviewed=True)], "evidence-field"),
            ("boolean shortcut only", [{"productId": "frFR", "key": REPORT_SAVE, "reviewed": True}],
             "evidence-field"),
            ("generic accepted status", [good(status="accepted")], "evidence-status"),
            ("generic pending status", [good(status="pending")], "evidence-status"),
            ("status boolean", [good(status=True)], "evidence-type"),
            ("missing reviewer", [report_without(good(), "reviewer")], "evidence-field"),
            ("unassigned reviewer", [good(reviewer="UNASSIGNED")], "evidence-reviewer"),
            ("pending reviewer", [good(reviewer="pending")], "evidence-reviewer"),
            ("empty reviewer", [good(reviewer="")], "evidence-reviewer"),
            ("blank reviewer", [good(reviewer="   ")], "evidence-reviewer"),
            ("reviewer null", [good(reviewer=None)], "evidence-type"),
            ("missing reference", [report_without(good(), "evidenceReference")], "evidence-field"),
            ("http reference", [good(evidenceReference="http://example.invalid/review")],
             "evidence-reference"),
            ("file reference", [good(evidenceReference="file:///C:/review.txt")],
             "evidence-reference"),
            ("chat reference", [good(evidenceReference="reviewed in chat")], "evidence-reference"),
            ("reference with a space", [good(evidenceReference="https://example.invalid/a b")],
             "evidence-reference"),
            ("empty reference", [good(evidenceReference="")], "evidence-reference"),
            ("declaration not an object", ["frFR " + REPORT_SAVE], "evidence-structure"),
        )
        for label, records, code in cases:
            with self.subTest(label):
                self.assert_evidence(code, release=self.declared(records))
        packs = copy.deepcopy(CATALOG_CURRENT_PACKS)
        same = CATALOG_CURRENT_ENGLISH[REPORT_LIST]
        packs["frFR"]["entries"][REPORT_LIST] = same
        self.assert_evidence("evidence-decision-mismatch", packs=packs, release=self.declared(
            [report_declaration("frFR", REPORT_LIST, same)]))
        packs = copy.deepcopy(CATALOG_CURRENT_PACKS)
        packs["frFR"]["entries"][REPORT_SAVE] = "Texte de fixture modifie apres la declaration"
        self.assert_evidence("evidence-stale", packs=packs, release=self.declared([good()]))
        contract_cases = (
            ("no contract", lambda r: r.pop("entryReview")),
            ("contract not an object", lambda r: r.update({"entryReview": []})),
            ("other contract name",
             lambda r: r["entryReview"].update({"contract": "nexus.l10n.other"})),
            ("boolean contract version",
             lambda r: r["entryReview"].update({"contractVersion": True})),
            ("contract version 2", lambda r: r["entryReview"].update({"contractVersion": 2})),
            ("declarations object", lambda r: r["entryReview"].update({"declarations": {}})),
            ("declarations missing", lambda r: r["entryReview"].pop("declarations")),
        )
        for label, change in contract_cases:
            with self.subTest(label):
                release = copy.deepcopy(self.release)
                change(release)
                self.assert_evidence("evidence-contract", release=release)

    def test_product_review_states_and_booleans_grant_no_entry_review(self):
        release = copy.deepcopy(self.release)
        product = schema_product(release, "frFR")
        product["review"]["technicalAuthorReview"] = {
            "status": "accepted",
            "records": [{"reviewer": REPORT_FIXTURE_REVIEWER, "reviewed": True}]}
        product["review"]["fluentHumanAcceptance"] = {
            "responsibility": REPORT_FIXTURE_REVIEWER, "status": "accepted", "records": []}
        product["wordingState"] = "reviewed"
        release["reviewed"] = True
        report = self.report(release=release)
        french = report_product(report, "frFR")
        self.assertEqual(french["keys"]["draft_unreviewed"], sorted(STATIC_AT_BASE))
        self.assertEqual(french["keys"]["translated_and_reviewed"], [])
        self.assertEqual(french["keys"]["reviewed_legitimately_identical"], [])
        technical = report_reasons(report, "review-gate-not-established",
                                   "frFR.technicalAuthorReview")
        self.assertEqual(len(technical), 1)
        self.assertIn("status=accepted", technical[0]["value"])
        self.assertEqual(len(report_reasons(report, "review-gate-not-established",
                                            "frFR.fluentHumanAcceptance")), 1)
        self.assertEqual(report_reasons(report, "entries-draft-unreviewed", "frFR")[0]["keys"],
                         sorted(STATIC_AT_BASE))
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")

    def test_invalid_family_surface_and_gate_metadata_is_rejected(self):
        context_cases = (
            ("unknown adopted key", lambda c: c["windowFamilies"][1]["adoptedKeys"].append(
                "reason.not_in_english"), "family-unknown-key"),
            ("adopted key repeated in a family",
             lambda c: c["windowFamilies"][0]["adoptedKeys"].append(SCHEMA_CHARGE),
             "family-duplicate-key"),
            ("issue as boolean", lambda c: c["windowFamilies"][2].update({"issue": True}),
             "family-structure"),
            ("issue as text", lambda c: c["windowFamilies"][2].update({"issue": "145"}),
             "family-structure"),
            ("family name missing", lambda c: c["windowFamilies"][3].pop("name"),
             "family-structure"),
            ("blank family name", lambda c: c["windowFamilies"][3].update({"name": "  "}),
             "family-structure"),
            ("semantic status missing", lambda c: c["windowFamilies"][5].pop("semanticStatus"),
             "family-structure"),
            ("coverage status boolean",
             lambda c: c["windowFamilies"][6].update({"coverageStatus": False}),
             "family-structure"),
            ("paths as text", lambda c: c["windowFamilies"][7].update({"paths": "ui/Help.lua"}),
             "family-structure"),
            ("repeated family", lambda c: c["windowFamilies"].append(
                copy.deepcopy(c["windowFamilies"][4])), "family-duplicate"),
            ("unknown current adoption key", lambda c: c["currentAdoption"]["keys"].append(
                "reason.not_in_english"), "adoption-key"),
            ("repeated current adoption key",
             lambda c: c["currentAdoption"]["keys"].append(SCHEMA_CHARGE), "adoption-key"),
            ("semantic coverage boolean", lambda c: c["currentAdoption"].update(
                {"allWindowSemanticCoverage": True}), "metadata-structure"),
            ("denominator as a number", lambda c: c.update({"visibleTextDenominator": 6}),
             "metadata-structure"),
            ("other copy without status", lambda c: c["otherVisibleCopy"][0].pop("status"),
             "metadata-structure"),
        )
        for label, change, code in context_cases:
            with self.subTest(label):
                context = copy.deepcopy(self.context)
                change(context)
                self.assert_evidence(code, context=context)
        release_cases = (
            ("pseudo data listed as shipped", lambda r: r["pseudoAndTestData"].update(
                {"shippedProductIds": ["xxPS"]}), "evidence-pseudo-product"),
            ("pseudo list missing", lambda r: r["pseudoAndTestData"].pop("shippedProductIds"),
             "metadata-structure"),
            ("font face boolean", lambda r: r["clientEvidence"].update({"fontFace": False}),
             "metadata-structure"),
            ("terminology status missing", lambda r: r["terminology"].pop("status"),
             "metadata-structure"),
            ("native gate not an object", lambda r: schema_product(r, "ruRU")["review"].update(
                {"nativeAcceptance": "NOT_RUN"}), "evidence-gate-structure"),
            ("gate records not a list", lambda r: schema_product(r, "enUS")["review"][
                "technicalAuthorReview"].update({"records": {}}), "evidence-gate-structure"),
            ("responsibility missing", lambda r: schema_product(r, "plPL")["review"][
                "fluentHumanAcceptance"].pop("responsibility"), "evidence-gate-structure"),
        )
        for label, change, code in release_cases:
            with self.subTest(label):
                release = copy.deepcopy(self.release)
                change(release)
                self.assert_evidence(code, release=release)
        context = copy.deepcopy(self.context)
        context["windowFamilies"][0]["adoptedKeys"] = SCHEMA_CHARGE
        with self.assertRaises(self.catalog.CatalogValidationError) as caught:
            self.report(context=context)
        self.assertEqual(caught.exception.code, "context-structure")

    def test_invalid_catalog_inputs_raise_existing_errors_and_get_no_report(self):
        twice = b'frFR = { name = "F", entries = {} }'
        syntax = (({"english": b""}, "bad-bootstrap"),
                  ({"packs": CATALOG_HEADS["packs"] + b"{ " + twice + b", " + twice + b" }"},
                   "duplicate-pack"))
        for parts, code in syntax:
            with self.subTest(code):
                with self.assertRaises(self.catalog.CatalogSyntaxError) as caught:
                    self.report(**parts)
                self.assertEqual(caught.exception.code, code)
        cases = (
            ("orphan entry", lambda e, p, c, r: p["frFR"]["entries"].update(
                {"reason.not_in_english": "Orphan"}), "orphan-entry"),
            ("pseudo pack", lambda e, p, c, r: p.update(
                {"xxPS": {"name": "Pseudo", "entries": {}}}), "pack-unknown"),
            ("previous validator status",
             lambda e, p, c, r: r["validator"].update({"status": SCHEMA_OLD_STATUS}),
             "release-validator"),
            ("context English drift", lambda e, p, c, r: schema_row(c, REPORT_LIST).update(
                {"english": "Drifted"}), "context-english-mismatch"),
            ("entry with pipe", lambda e, p, c, r: p["deDE"]["entries"].update(
                {REPORT_LIST: "a|b"}), "invalid-text"),
        )
        for label, change, code in cases:
            with self.subTest(label):
                english, packs, context, release = self.fixture()
                change(english, packs, context, release)
                with self.assertRaises(self.catalog.CatalogValidationError) as caught:
                    self.report(english=english, packs=packs, context=context, release=release)
                self.assertEqual(caught.exception.code, code)
                self.assertNotIsInstance(caught.exception, self.catalog.CatalogEvidenceError)
        for value in (self.raw["english"].decode("utf-8"), ROOT / "data/LocalizationEnglish.lua",
                      None):
            with self.subTest(value=type(value).__name__):
                with self.assertRaises(TypeError):
                    self.catalog.catalog_report(value, self.raw["packs"], self.raw["context"],
                                                self.raw["release"])

    def test_report_is_deterministic_and_binds_the_exact_input_bytes(self):
        arguments = self.inputs()
        first = self.catalog.catalog_report(*arguments)
        second = self.catalog.catalog_report(*[bytearray(item) for item in arguments])
        self.assertEqual(first, second)
        dumps = {json.dumps(self.catalog.catalog_report(*arguments), sort_keys=True)
                 for _ in range(3)}
        dumps.add(json.dumps(second, sort_keys=True))
        self.assertEqual(len(dumps), 1)
        text = dumps.pop()
        self.assertTrue(text.isascii())
        self.assertEqual(json.loads(text), first)
        self.assertEqual([row["name"] for row in first["inputs"]],
                         ["english", "packs", "keyContext", "release"])
        self.assertEqual([row["source"] for row in first["inputs"]],
                         ["data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
                          "docs/localization/KEY_CONTEXT.json",
                          "docs/localization/RELEASE_LANGUAGES.json"])
        for row, data in zip(first["inputs"], arguments):
            self.assertEqual(row["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(row["byteLength"], len(data))
        changed = list(arguments)
        changed[2] = arguments[2] + b"\n"
        third = self.catalog.catalog_report(*changed)
        self.assertEqual(third["inputs"][2]["sha256"], hashlib.sha256(changed[2]).hexdigest())
        self.assertNotEqual(third["inputs"][2]["sha256"], first["inputs"][2]["sha256"])
        self.assertEqual(third["inputs"][:2] + third["inputs"][3:],
                         first["inputs"][:2] + first["inputs"][3:])
        self.assertEqual({k: v for k, v in third.items() if k != "inputs"},
                         {k: v for k, v in first.items() if k != "inputs"})
        for path, value in walk(first):
            self.assertNotIsInstance(value, (bool, float), path)
        lowered = text.lower()
        for claim in ("release_ready", "releaseready", "release-ready", "percent", "100%"):
            self.assertNotIn(claim, lowered)
        self.assertNotIn("complete", first)
        self.assertEqual({family["state"] for family in first["families"]}, {"INCOMPLETE"})
        self.assertEqual(first["completeness"]["state"], "INCOMPLETE")


# B3b command line (Refs #147): public subprocess tests of
#     python tools/l10n_catalog.py [--root DIR] [--require-complete]
# Temporary roots hold rebuilt historical six-key English, pack and context
# fixtures plus actual release bytes, changed only where a case says so, and
# a minimal Nexus.toc. Real-repository-root cases use actual current inputs.
# Root files are input data:
# nothing in a root is imported or run. The command-line children of cli_run
# run the tool as a script with bytecode writing enabled, and no parser or API
# is mocked there. The isolated -I -B children of cli_fault_run, used only by
# test_unreadable_input_is_a_stable_error, write no bytecode. They load the
# tool from its file and call its real main(). Only pathlib.Path.read_bytes is
# replaced, and the replacement raises OSError(EACCES) only for a path whose
# final component is the given file name; every other path is read by the
# real method (see CLI_FAULT_DRIVER). Expected reports come from the public
# catalog_report on the same bytes, and changed counts derive from the
# fixture tables above. Fill texts and synthetic declarations are
# fixture-only data, not fluent, human or native evidence.

CLI_INPUTS = ("data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
              "docs/localization/KEY_CONTEXT.json",
              "docs/localization/RELEASE_LANGUAGES.json", "Nexus.toc")
CLI_TOC_ORDER = ("data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
                 "core/Localization.lua")
CLI_TOC_HEAD = ("## Interface: 30300", "## Title: Fixture", "# fixture comment", "")
CLI_ERROR_CODES = {"CatalogCliError": "CLI_CODES", "CatalogSyntaxError": "CODES",
                   "CatalogValidationError": "VALIDATION_CODES",
                   "CatalogEvidenceError": "EVIDENCE_CODES"}


def cli_backslash(path):
    return path.replace("/", chr(92))


def cli_toc(*entries, newline="\n"):
    """A minimal Nexus.toc: two metadata lines, a comment, a blank line, then
    the entries, each followed by newline."""
    return "".join(line + newline for line in CLI_TOC_HEAD + entries).encode("utf-8")


# The three required lines use Windows separators, as in Nexus.toc, between
# unrelated modules that no fixture root contains.
CLI_TOC = cli_toc("data/Release.lua", *[cli_backslash(path) for path in CLI_TOC_ORDER],
                  "core/UserText.lua")


def cli_run(*args, cwd):
    """Run the public command line in a new process with bytecode writing
    enabled and return the completed process."""
    env = dict(os.environ)
    env.pop("PYTHONDONTWRITEBYTECODE", None)
    return subprocess.run([sys.executable, str(CATALOG_TOOL), *[str(arg) for arg in args]],
                          capture_output=True, cwd=str(cwd), env=env)


def cli_tree(root):
    """Every directory and file under root, sorted by path, with file bytes."""
    entries = []
    for directory, names, files in os.walk(str(root)):
        base = Path(directory)
        entries.extend((str(base.joinpath(name).relative_to(root)), None) for name in names)
        entries.extend((str(base.joinpath(name).relative_to(root)),
                        base.joinpath(name).read_bytes()) for name in files)
    return sorted(entries, key=lambda entry: entry[0])


# The portable read-fault pair of test_unreadable_input_is_a_stable_error
# runs this in a separate isolated Python (-I -B), as the OS-error cases of
# tools/tests/test_l10n_inventory.py do. It loads the tool from its file,
# makes pathlib.Path.<operation> raise OSError(EACCES) for every path whose
# final component is <name> and calls the tool's real public main() with the
# remaining arguments. When main() returns, it writes each path given to that
# operation, each injected fault and the returned value to the record file,
# outside the input root. Nothing else is replaced. No file permission is
# changed, nothing in the input root is imported or run and, unlike the
# command-line children of cli_run, this child writes no bytecode.
CLI_FAULT_DRIVER = '''\
import errno, importlib.util, json, pathlib, sys
tool, operation, name, record = sys.argv[1:5]
argv = sys.argv[5:]
spec = importlib.util.spec_from_file_location('l10n_catalog_under_fault', tool)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
real = getattr(pathlib.Path, operation)
calls, injected = [], []
def failing(self, *args, **kwargs):
    calls.append(str(self))
    if self.name == name:
        injected.append(str(self))
        raise OSError(errno.EACCES, 'injected filesystem fault', str(self))
    return real(self, *args, **kwargs)
setattr(pathlib.Path, operation, failing)
code = module.main(argv)
with open(record, 'w', encoding='ascii') as handle:
    json.dump({'operation': operation, 'name': name, 'calls': calls,
               'injected': injected, 'returned': code}, handle)
raise SystemExit(code)
'''


def cli_fault_run(test, root, operation, name):
    """Run CLI_FAULT_DRIVER in a new isolated process on main(["--root", root]),
    with root as the working directory and pathlib.Path.<operation> failing
    for name. Return the completed process and the driver's record, read from
    a new temporary directory outside root. If the driver wrote no record,
    the test fails; the control is never skipped or passed."""
    holder = tempfile.TemporaryDirectory()
    test.addCleanup(holder.cleanup)
    record = Path(holder.name) / "fault-record.json"
    command = [sys.executable, "-I", "-B", "-c", CLI_FAULT_DRIVER, str(CATALOG_TOOL),
               operation, name, str(record), "--root", str(root)]
    run = subprocess.run(command, capture_output=True, cwd=str(root))
    if not record.is_file():
        test.fail("the fault driver wrote no record (exit %r): %r"
                  % (run.returncode, run.stderr[-500:]))
    return run, json.loads(record.read_bytes().decode("ascii"))


def cli_link_directory(test, link, target):
    """Create link as a directory symlink to target. Where Windows refuses an
    unprivileged symlink, create a junction instead. If both fail, the test
    fails; the control is never skipped or passed."""
    try:
        os.symlink(str(target), str(link), target_is_directory=True)
        return "symlink"
    except OSError as error:
        if os.name != "nt":
            test.fail("cannot create the directory symlink for this control: %s" % error)
    import _winapi
    try:
        _winapi.CreateJunction(str(target), str(link))
    except OSError as error:
        test.fail("cannot create a symlink or junction for this control: %s" % error)
    return "junction"


def cli_remove_link(link, root, kind):
    """Remove only the directory link created directly inside the temporary
    root, never its target and never recursively."""
    import stat
    link = Path(os.path.abspath(str(link)))
    if link.parent != Path(os.path.abspath(str(root))):
        raise AssertionError("refusing to remove a link outside the temporary root")
    if kind == "symlink":
        verified = os.path.islink(str(link))
    else:
        verified = bool(os.lstat(str(link)).st_file_attributes
                        & stat.FILE_ATTRIBUTE_REPARSE_POINT)
    if not verified:
        raise AssertionError("refusing to remove a path that is not the created link")
    if os.name == "nt":
        os.rmdir(str(link))
    else:
        os.unlink(str(link))


class CatalogCommandLine(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = load_catalog_parser()
        cls.release = historical_release()
        # Temporary roots copy the coherent historical six-key fixture and the
        # actual release metadata without its entry-review declarations; the
        # real repository root is the actual source.
        context = historical_context()
        historical = historical_raw(context)
        assert_historical_fixture(cls.catalog, historical, context)
        cls.raw = {name: historical[part] for name, part
                   in zip(CLI_INPUTS[:4], ("english", "packs", "context", "release"))}
        cls.current_raw = {name: (ROOT / name).read_bytes() for name in CLI_INPUTS[:4]}

    def temp_dir(self):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        return Path(holder.name)

    def make_root(self, overrides=None):
        """A temporary public-only root holding the four catalog inputs and
        CLI_TOC, with overrides applied; None removes a file."""
        root = self.temp_dir()
        files = dict(self.raw)
        files["Nexus.toc"] = CLI_TOC
        files.update(overrides or {})
        for name, data in files.items():
            if data is not None:
                path = root.joinpath(*name.split("/"))
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
        return root

    def run_cli(self, root, *args, cwd=None):
        """Run the command line; nothing under root and no tools/__pycache__
        entry may change."""
        tree, cache = cli_tree(root), catalog_pycache_names()
        run = cli_run(*args, cwd=root if cwd is None else cwd)
        self.assertEqual(cli_tree(root), tree)
        self.assertEqual(catalog_pycache_names(), cache)
        return run

    def expected(self, root):
        return self.catalog.catalog_report(*[root.joinpath(*name.split("/")).read_bytes()
                                             for name in CLI_INPUTS[:4]])

    def record(self, run, exit_code):
        """The single report record on stdout, in canonical ASCII JSON."""
        self.assertEqual(run.returncode, exit_code, run.stderr[:500])
        self.assertEqual(run.stderr, b"")
        self.assertTrue(run.stdout.isascii(), run.stdout[:200])
        record = json.loads(run.stdout.decode("ascii"))
        self.assertEqual(run.stdout, (json.dumps(record, sort_keys=True) + "\n").encode("ascii"))
        self.assertEqual((record["record"], record["exitCode"], record["tool"]),
                         ("report", exit_code, "tools/l10n_catalog.py"))
        return record

    def assert_error(self, run, error_class, code, **fields):
        """The single error record on stderr: stable class and code, exit 2,
        nothing on stdout and no traceback."""
        self.assertEqual(run.returncode, 2, run.stderr[:500])
        self.assertEqual(run.stdout, b"")
        self.assertTrue(run.stderr.isascii(), run.stderr[:500])
        record = json.loads(run.stderr.decode("ascii"))
        self.assertEqual(run.stderr, (json.dumps(record, sort_keys=True) + "\n").encode("ascii"))
        self.assertEqual((record["record"], record["errorClass"], record["code"],
                          record["exitCode"]), ("error", error_class, code, 2))
        self.assertIn(code, getattr(self.catalog, CLI_ERROR_CODES[error_class]))
        for name, value in fields.items():
            self.assertEqual(record[name], value, name)
        return record

    def test_public_root_reports_partial_data_and_strict_mode_stays_nonzero(self):
        root = self.make_root()
        expected = self.expected(root)
        default = self.record(self.run_cli(root, "--root", root), 0)
        strict = self.record(self.run_cli(root, "--root", root, "--require-complete"), 1)
        toc = (root / "Nexus.toc").read_bytes()
        for record in (default, strict):
            self.assertEqual(record["report"], expected)
            self.assertEqual(record["notice"], CATALOG_NOTICE)
            self.assertEqual((record["status"], record["fullValidation"]),
                             (SCHEMA_STATUS, "IMPLEMENTED_DRAFT"))
            self.assertEqual(record["validationScope"], CATALOG_NOTICE["validationScope"])
            self.assertEqual((record["toc"]["source"], record["toc"]["sha256"],
                              record["toc"]["byteLength"]),
                             ("Nexus.toc", hashlib.sha256(toc).hexdigest(), len(toc)))
            self.assertEqual([row["path"] for row in record["toc"]["requiredOrder"]],
                             list(CLI_TOC_ORDER))
            for row, name in zip(record["report"]["inputs"], CLI_INPUTS):
                data = self.raw[name]
                self.assertEqual((row["source"], row["sha256"], row["byteLength"]),
                                 (name, hashlib.sha256(data).hexdigest(), len(data)))
            for path, value in walk(record):
                self.assertNotIsInstance(value, (bool, float), path)
        self.assertEqual((default["requireComplete"], strict["requireComplete"]),
                         ("not_requested", "requested"))
        technical = default["technicalCatalog"]
        missing = sum(row["counts"]["missing"] for row in expected["products"])
        self.assertEqual((technical["validity"], technical["englishKeys"],
                          technical["missingEntries"]),
                         ("VALID", expected["denominator"]["englishKeys"], missing))
        self.assertEqual(technical["entryPresence"],
                         "PARTIAL" if missing else "EVERY_CURRENT_ENGLISH_KEY_PRESENT")
        self.assertEqual([(row["productId"], row["counts"]) for row in technical["products"]],
                         [(row["productId"], row["counts"]) for row in expected["products"]])
        readiness = strict["externalReadiness"]
        self.assertEqual(readiness, default["externalReadiness"])
        self.assertEqual((readiness["state"], readiness["externalAcceptance"]),
                         ("NOT_ESTABLISHED", "NOT_ATTESTED"))
        self.assertEqual((readiness["reportCompletenessState"], readiness["reportReasonCount"]),
                         (expected["completeness"]["state"],
                          expected["completeness"]["reasonCount"]))
        self.assertEqual(set(readiness["blockingReasonCodes"]),
                         report_codes(expected) | {"external-acceptance-not-attested"})
        self.assertEqual(readiness["blockingReasonCount"],
                         expected["completeness"]["reasonCount"] + 1)
        text = json.dumps(strict, sort_keys=True).lower()
        for claim in ("release_ready", "releaseready", "release-ready", "100%"):
            self.assertNotIn(claim, text)

    def test_filled_known_entries_change_derived_counts_but_not_readiness(self):
        packs = copy.deepcopy(CATALOG_CURRENT_PACKS)
        for pack in packs.values():
            pack["entries"].update(REPORT_FILL)
        filled_packs = schema_packs_source(packs)
        declarations = [report_declaration(pack_id, key, text)
                        for pack_id, pack in packs.items()
                        for key, text in sorted(pack["entries"].items())]
        release = copy.deepcopy(self.release)
        release["entryReview"]["declarations"] = declarations
        roots = {
            "current": self.make_root(),
            "filled": self.make_root({"data/LocalizationPacks.lua": filled_packs}),
            "declared": self.make_root({"data/LocalizationPacks.lua": filled_packs,
                                        "docs/localization/RELEASE_LANGUAGES.json":
                                            schema_json(release)}),
        }
        records = {}
        for name, root in roots.items():
            with self.subTest(name):
                default = self.record(self.run_cli(root, "--root", root), 0)
                strict = self.record(self.run_cli(root, "--root", root, "--require-complete"), 1)
                expected = self.expected(root)
                self.assertEqual((default["report"], strict["report"]), (expected, expected))
                readiness = strict["externalReadiness"]
                self.assertEqual(readiness, default["externalReadiness"])
                self.assertEqual((readiness["state"], readiness["reportCompletenessState"]),
                                 ("NOT_ESTABLISHED", "INCOMPLETE"))
                self.assertLessEqual(REPORT_REMAINING_REASONS
                                     | {"external-acceptance-not-attested"},
                                     set(readiness["blockingReasonCodes"]))
                records[name] = default
        english_keys = sorted(CATALOG_CURRENT_ENGLISH)
        current = {row["productId"]: row["counts"]
                   for row in records["current"]["technicalCatalog"]["products"]}
        filled = records["filled"]["technicalCatalog"]
        self.assertEqual((filled["entryPresence"], filled["missingEntries"]),
                         ("EVERY_CURRENT_ENGLISH_KEY_PRESENT", 0))
        for row in filled["products"]:
            before = current[row["productId"]]
            self.assertEqual(row["entriesPresent"], len(english_keys))
            self.assertEqual(row["counts"]["missing"], 0)
            self.assertEqual(row["counts"]["draft_unreviewed"],
                             before["draft_unreviewed"] + before["missing"])
        for row in records["declared"]["technicalCatalog"]["products"]:
            self.assertEqual(row["counts"]["translated_and_reviewed"], len(english_keys))
        filled_codes = set(records["filled"]["externalReadiness"]["blockingReasonCodes"])
        self.assertNotIn("entries-missing", filled_codes)
        self.assertIn("entries-draft-unreviewed", filled_codes)
        declared_codes = records["declared"]["externalReadiness"]["blockingReasonCodes"]
        self.assertEqual([code for code in declared_codes if code.startswith("entries-")], [])
        self.assertIn("review-gate-not-established", declared_codes)
        self.assertEqual(records["declared"]["report"]["evidence"]["qualifiedDeclarations"],
                         len(declarations))

    def test_toc_order_duplicates_and_separator_aliases(self):
        english, packs, localization = CLI_TOC_ORDER
        back = cli_backslash
        accepted = (
            ("forward slashes", cli_toc(english, packs, localization)),
            ("mixed separators, whitespace and absent unrelated modules",
             cli_toc("core/UserText.lua", "  " + back(english), packs + " \t",
                     back(localization), "ui/Missing.lua")),
            ("CRLF line ends", cli_toc(*[back(path) for path in CLI_TOC_ORDER], newline="\r\n")),
            ("byte order mark", b"\xef\xbb\xbf" + cli_toc(english, packs, localization)),
        )
        for label, toc in accepted:
            with self.subTest(label):
                root = self.make_root({"Nexus.toc": toc})
                record = self.record(self.run_cli(root, "--root", root), 0)
                self.assertEqual(record["toc"]["sha256"], hashlib.sha256(toc).hexdigest())
                self.assertEqual(record["report"], self.expected(root))
        rejected = (
            ("packs before English", (packs, english, localization), "toc-order", packs),
            ("Localization before packs", (english, localization, packs), "toc-order",
             localization),
            ("Localization first", (localization, english, packs), "toc-order", localization),
            ("English missing", (packs, localization), "toc-missing-entry", english),
            ("English only in a comment", ("# " + english, packs, localization),
             "toc-missing-entry", english),
            ("English only in metadata", ("## X-Load: " + english, packs, localization),
             "toc-missing-entry", english),
            ("Localization missing", (english, packs), "toc-missing-entry", localization),
            ("English twice", (english, english, packs, localization), "toc-duplicate-entry",
             english),
            ("slash and backslash aliases", (back(english), packs, localization, english),
             "toc-duplicate-entry", english),
            ("doubled separator alias",
             (english, packs, localization, "data//LocalizationEnglish.lua"),
             "toc-duplicate-entry", english),
            ("mixed separator alias",
             (english, back(packs), localization, "data" + chr(92) + "/LocalizationPacks.lua"),
             "toc-duplicate-entry", packs),
            ("Localization twice", (english, packs, localization, back(localization)),
             "toc-duplicate-entry", localization),
        )
        for label, entries, code, subject in rejected:
            with self.subTest(label):
                root = self.make_root({"Nexus.toc": cli_toc(*entries)})
                self.assert_error(self.run_cli(root, "--root", root), "CatalogCliError", code,
                                  subject=subject)
        root = self.make_root({"Nexus.toc": b"\xff" + CLI_TOC})
        self.assert_error(self.run_cli(root, "--root", root), "CatalogCliError", "toc-not-utf8",
                          subject="Nexus.toc")

    def test_missing_malformed_and_wrong_kind_inputs_get_stable_codes(self):
        for name in CLI_INPUTS:
            with self.subTest(missing=name):
                root = self.make_root({name: None})
                self.assert_error(self.run_cli(root, "--root", root), "CatalogCliError",
                                  "input-missing", subject=name)
            with self.subTest(directory=name):
                root = self.make_root({name: None})
                root.joinpath(*name.split("/")).mkdir(parents=True)
                self.assert_error(self.run_cli(root, "--root", root), "CatalogCliError",
                                  "input-not-file", subject=name)
        release = copy.deepcopy(self.release)
        release["entryReview"]["declarations"] = [report_declaration(
            "frFR", REPORT_SAVE, "Synthetic fixture text that is not the entry")]
        packs = copy.deepcopy(CATALOG_CURRENT_PACKS)
        packs["deDE"]["entries"][REPORT_LIST] = "a|b"
        cases = (
            ("data/LocalizationEnglish.lua", b"", "CatalogSyntaxError", "bad-bootstrap"),
            ("data/LocalizationPacks.lua", self.raw["data/LocalizationPacks.lua"]
             + b"return Nexus\n", "CatalogSyntaxError", "trailing-content"),
            ("data/LocalizationPacks.lua", schema_packs_source(packs), "CatalogValidationError",
             "invalid-text"),
            ("docs/localization/KEY_CONTEXT.json",
             self.raw["docs/localization/KEY_CONTEXT.json"].rstrip()[:-1],
             "CatalogValidationError", "json-invalid"),
            ("docs/localization/RELEASE_LANGUAGES.json", b"[]", "CatalogValidationError",
             "json-top-level"),
            ("docs/localization/RELEASE_LANGUAGES.json", schema_json(release),
             "CatalogEvidenceError", "evidence-stale"),
        )
        for name, data, error_class, code in cases:
            with self.subTest(name=name, code=code):
                root = self.make_root({name: data})
                self.assert_error(self.run_cli(root, "--root", root), error_class, code)

    def test_unreadable_input_is_a_stable_error(self):
        name = "docs/localization/RELEASE_LANGUAGES.json"
        root = self.make_root()
        target = root.joinpath(*name.split("/"))
        data = target.read_bytes()
        tree, cache = cli_tree(root), catalog_pycache_names()
        resolved = [root.resolve(strict=True).joinpath(*source.split("/"))
                    for source in CLI_INPUTS]
        stop, unused = CLI_INPUTS.index(name), "UNUSED.json"
        self.assertNotIn(unused, [path.name for path in resolved])
        # The permanent matched pair runs the real main() on this root through
        # CLI_FAULT_DRIVER on every platform. With read_bytes failing only for a
        # name that no input has, its output must equal that of the normal
        # command line on the same root, input hashes included. With read_bytes
        # failing for the release file, it must take the real input-unreadable
        # path and stop there. Each driver record lists the paths given to
        # read_bytes and those it faulted, so a missing injection fails here.
        plain = self.run_cli(root, "--root", root)
        control, control_record = cli_fault_run(self, root, "read_bytes", unused)
        fault, fault_record = cli_fault_run(self, root, "read_bytes", target.name)
        self.assertEqual(cli_tree(root), tree)
        self.assertEqual(catalog_pycache_names(), cache)
        self.record(plain, 0)
        report = self.record(control, 0)
        self.assertEqual(control.stdout, plain.stdout)
        self.assertEqual(report["report"], self.expected(root))
        self.assertEqual([row["sha256"] for row in report["report"]["inputs"]]
                         + [report["toc"]["sha256"]],
                         [hashlib.sha256(path.read_bytes()).hexdigest() for path in resolved])
        self.assert_error(fault, "CatalogCliError", "input-unreadable", subject=name)
        for driver, failing, paths, injected, returned in (
                (control_record, unused, resolved, [], 0),
                (fault_record, target.name, resolved[:stop + 1], [resolved[stop]], 2)):
            self.assertEqual((driver["operation"], driver["name"], driver["returned"]),
                             ("read_bytes", failing, returned))
            self.assertEqual([Path(path) for path in driver["calls"]], paths)
            self.assertEqual([Path(path) for path in driver["injected"]], injected)
        # The real OS control, in addition to the pair: a Windows byte-range
        # lock, or mode 000 where this account is actually refused the file.
        if os.name == "nt":
            import msvcrt
            with open(str(target), "rb") as handle:
                msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, len(data))
                try:
                    run = cli_run("--root", root, cwd=root)
                finally:
                    handle.seek(0)
                    msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, len(data))
        else:
            mode = target.stat().st_mode & 0o7777
            target.chmod(0)
            try:
                try:
                    with open(str(target), "rb"):
                        denied = False
                except PermissionError:
                    denied = True
                if denied:
                    run = cli_run("--root", root, cwd=root)
            finally:
                target.chmod(mode)
            self.assertEqual(target.stat().st_mode & 0o7777, mode)
            if not denied:
                # Limitation: this account still reads a mode-000 file (root
                # or a privileged container), so no real OS permission denial
                # is established here. The injected fault result above is
                # reused instead; it proves the read-error handling of the
                # command line, not that the OS enforces file permissions.
                run = fault
                print("LIMITATION: mode-000 file readable by this account; real OS denial not established; injected-fault error handling reused", file=sys.stderr)
        self.assertEqual(catalog_pycache_names(), cache)
        self.assert_error(run, "CatalogCliError", "input-unreadable", subject=name)
        self.assertEqual(target.read_bytes(), data)
        self.assertEqual(cli_tree(root), tree)

    def test_symlink_or_junction_escape_is_refused(self):
        data = {name: self.raw[name] for name in CLI_INPUTS[:2]}
        root = self.make_root({name: None for name in data})
        outside, inside = self.temp_dir(), root / "inside-data"
        inside.mkdir()
        for directory in (outside, inside):
            for name, content in data.items():
                directory.joinpath(Path(name).name).write_bytes(content)
        link, cache = root / "data", catalog_pycache_names()
        expected = self.catalog.catalog_report(*[self.raw[name] for name in CLI_INPUTS[:4]])
        for target, escapes in ((outside, True), (inside, False)):
            with self.subTest(escapes=escapes):
                kind = cli_link_directory(self, link, target)
                try:
                    run = cli_run("--root", root, cwd=root)
                finally:
                    cli_remove_link(link, root, kind)
                if escapes:
                    self.assert_error(run, "CatalogCliError", "input-escape",
                                      subject=CLI_INPUTS[0])
                else:
                    self.assertEqual(self.record(run, 0)["report"], expected)
        self.assertFalse(os.path.lexists(str(link)))
        self.assertEqual(catalog_pycache_names(), cache)
        for directory in (outside, inside):
            for name, content in data.items():
                self.assertEqual(directory.joinpath(Path(name).name).read_bytes(), content)

    def test_root_python_and_lua_code_stay_data_and_never_run(self):
        markers = self.temp_dir()
        marker = markers / "executed.marker"
        python = ("open(%r, 'w').close()\n" % str(marker)).encode("utf-8")
        lua = ('io.open("%s", "w"):close() os.execute("exit")' % marker.as_posix()).encode("utf-8")
        english = b"-- " + lua + b"\n" + self.raw["data/LocalizationEnglish.lua"]
        overrides = {"data/LocalizationEnglish.lua": english, "core/Localization.lua": lua + b"\n"}
        for name in ("json.py", "pathlib.py", "types.py", "hashlib.py", "re.py",
                     "sitecustomize.py", "usercustomize.py", "l10n_inventory.py",
                     "tools/l10n_inventory.py", "tools/l10n_catalog.py", "tools/__init__.py",
                     "__main__.py"):
            overrides[name] = python
        root = self.make_root(overrides)
        record = self.record(self.run_cli(root, "--root", root), 0)
        self.assertEqual(record["report"], self.expected(root))
        self.assertEqual(record["report"]["inputs"][0]["sha256"],
                         hashlib.sha256(english).hexdigest())
        self.assertFalse(marker.exists())
        self.assertEqual(list(markers.iterdir()), [])

    def test_repeated_runs_are_identical_ascii_and_bind_no_root_path(self):
        first, second = self.make_root(), self.make_root()
        runs = [self.run_cli(root, "--root", root) for root in (first, second, first)]
        runs.append(self.run_cli(first, "--root=" + str(first / "docs" / ".."), cwd=second))
        self.assertEqual({run.stdout for run in runs}, {runs[0].stdout})
        record = self.record(runs[0], 0)
        text = runs[0].stdout.decode("ascii")
        for root in (first, second):
            self.assertNotIn(root.name, text)
        self.assertEqual(record["report"], self.expected(first))
        toc = (first / "Nexus.toc").read_bytes()
        self.assertEqual(record["toc"]["sha256"], hashlib.sha256(toc).hexdigest())
        self.assertEqual([row["sha256"] for row in record["report"]["inputs"]],
                         [hashlib.sha256(self.raw[name]).hexdigest() for name in CLI_INPUTS[:4]])

    def test_default_root_is_the_tool_repository_not_the_working_directory(self):
        packs = copy.deepcopy(CATALOG_CURRENT_PACKS)
        for pack in packs.values():
            pack["entries"].update(REPORT_FILL)
        elsewhere = self.make_root({"data/LocalizationPacks.lua": schema_packs_source(packs)})
        before = [(ROOT / name).read_bytes() for name in CLI_INPUTS]
        self.assertEqual(before[:4], [self.current_raw[name] for name in CLI_INPUTS[:4]])
        default = self.run_cli(elsewhere, cwd=elsewhere)
        explicit = self.run_cli(elsewhere, "--root", ROOT, cwd=elsewhere)
        relative = self.run_cli(elsewhere, "--root", ".", cwd=ROOT)
        own = self.run_cli(elsewhere, "--root", ".", cwd=elsewhere)
        self.assertEqual([(ROOT / name).read_bytes() for name in CLI_INPUTS], before)
        record = self.record(default, 0)
        self.assertEqual(default.stdout, explicit.stdout)
        self.assertEqual(default.stdout, relative.stdout)
        self.assertEqual(record["report"], self.catalog.catalog_report(*before[:4]))
        self.assertEqual(record["toc"]["sha256"], hashlib.sha256(before[4]).hexdigest())
        self.assertEqual([(row["source"], row["sha256"], row["byteLength"])
                          for row in record["report"]["inputs"]],
                         [(name, hashlib.sha256(data).hexdigest(), len(data))
                          for name, data in zip(CLI_INPUTS[:4], before[:4])])
        self.assertEqual(record["report"]["englishBaseline"]["keys"],
                         sorted(full_english_oracle()))
        own_record = self.record(own, 0)
        self.assertEqual(own_record["report"], self.expected(elsewhere))
        self.assertEqual(own_record["report"]["englishBaseline"]["keys"],
                         sorted(CATALOG_CURRENT_ENGLISH))
        self.assertEqual([row["sha256"] for row in own_record["report"]["inputs"]],
                         [hashlib.sha256(elsewhere.joinpath(*name.split("/")).read_bytes())
                          .hexdigest() for name in CLI_INPUTS[:4]])
        self.assertNotEqual(own_record["report"], record["report"])

    def test_argument_and_root_errors_are_stable_records(self):
        root = self.make_root()
        cases = (
            (("--verbose",), "argument-unknown", "argument[0]"),
            (("-h",), "argument-unknown", "argument[0]"),
            (("--root", root, "extra"), "argument-unknown", "argument[2]"),
            (("--root",), "argument-missing-value", "--root"),
            (("--root=",), "argument-missing-value", "--root"),
            (("--root", root, "--root", root), "argument-duplicate", "--root"),
            (("--root", root, "--root=" + str(root)), "argument-duplicate", "--root"),
            (("--require-complete", "--require-complete"), "argument-duplicate",
             "--require-complete"),
            (("--root", root / "absent"), "root-missing", "root"),
            (("--root", root / "Nexus.toc"), "root-not-directory", "root"),
        )
        for args, code, subject in cases:
            with self.subTest(args=[str(arg) for arg in args]):
                self.assert_error(self.run_cli(root, *args), "CatalogCliError", code,
                                  subject=subject)


# Actual current source (Refs #139, #143, #147, #148): public schema, report
# and command-line tests on the unmodified physical bytes of the actual
# 28-key catalog inputs, kept apart from the historical six-key fixture
# above. Keys, English meanings, autonyms and the 18 inherited translations
# are the independent literals near the top of this file; the remaining 144
# draft pack entries (18 earlier missing-key entries plus 126 panel entries)
# are bound by the canonical reference hash only, are not restated and claim
# no fluent, human or native acceptance. The issue #165 Options label has no
# pack entry: it is missing from every pack, and its English fallback is not
# a translation. Every count comes
# from the real APIs. No Lua, Git or network is used, and nothing is written
# outside a temporary directory.

class CatalogCurrentSource(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = load_catalog_parser()
        cls.raw = current_raw()
        cls.context = load_document("KEY_CONTEXT.json")
        cls.release = load_document("RELEASE_LANGUAGES.json")

    def arguments(self, english=None, packs=None, context=None):
        """The actual physical bytes, with any given part replaced by the
        bytes of a synthetic in-memory table or document."""
        parts = {"english": english, "packs": packs, "context": context}
        renders = {"english": schema_english_source, "packs": schema_packs_source,
                   "context": schema_json}
        return [self.raw[name] if parts.get(name) is None else renders[name](parts[name])
                for name in ("english", "packs", "context", "release")]

    def test_actual_source_validates_and_every_pack_reports_every_english_key(self):
        oracle = full_english_oracle()
        keys = sorted(oracle)
        result = self.catalog.validate_catalog_data(*self.arguments())
        self.assertEqual(sorted(result), ["english", "keyContext", "packs", "release"])
        self.assertEqual(result["english"], oracle)
        self.assertEqual(list(result["english"]), list(oracle))
        self.assertEqual(list(result["english"])[:len(CURRENT_KEYS)], list(current_english_oracle()))
        self.assertEqual(result["keyContext"], self.context)
        self.assertEqual(list(result["packs"]), PACK_IDS)
        # Independent of the report: declared and placeholder entries are
        # byte-identical to their English, every draft entry differs from it.
        # v33 slice A and B/C: each pack is the protected cohort (every
        # English key but the 38 of PACK_MISSING_KEYS: the 18 measured ones
        # and the 20 new ones); the 38 are reported as missing, every English
        # key is still reported (denominator), and none of the 38 is counted
        # as translated.
        # ruRU alone holds every key and reports none missing
        # (PACK_COMPLETE_IDS); its 55 added entries are draft_unreviewed.
        for pack_id, pack in result["packs"].items():
            cohort = pack_cohort(list(oracle), pack_id)
            present = sorted(cohort)
            draft, declared, placeholder = current_categories(self.release, pack_id, present)
            with self.subTest(pack_id, part="values"):
                self.assertEqual(list(pack["entries"]), cohort)
                self.assertEqual([key for key in present if pack["entries"][key] == oracle[key]],
                                 sorted(declared + placeholder))
        report = self.catalog.catalog_report(*self.arguments())
        self.assertEqual((report["englishBaseline"]["keyCount"], report["englishBaseline"]["keys"]),
                         (CURRENT_FULL_UI_KEYS, keys))
        self.assertEqual(report["denominator"]["englishKeys"], CURRENT_FULL_UI_KEYS)
        self.assertEqual([row["productId"] for row in report["products"]], PACK_IDS)
        for row in report["products"]:
            with self.subTest(row["productId"]):
                self.assertEqual(list(row["counts"]), list(REPORT_CATEGORIES))
                for category in REPORT_CATEGORIES:
                    self.assertEqual(row["counts"][category], len(row["keys"][category]), category)
                present = sorted(pack_cohort(list(oracle), row["productId"]))
                missing = pack_missing_keys(row["productId"])
                draft, declared, placeholder = current_categories(self.release, row["productId"], present)
                self.assertEqual((row["denominator"], row["entriesPresent"]),
                                 (len(keys), pack_entry_count(row["productId"])))
                self.assertEqual(len(present), pack_entry_count(row["productId"]))
                self.assertEqual(row["reconciliation"],
                                 {"denominator": len(keys), "inDenominatorTotal": len(keys)})
                self.assertEqual(row["keys"]["draft_unreviewed"], draft)
                self.assertEqual(row["keys"]["reviewed_legitimately_identical"], declared)
                self.assertEqual(row["keys"]["deliberate_english_placeholder"], placeholder)
                self.assertEqual(row["keys"]["missing"], missing)
                self.assertEqual(len(declared), CURRENT_DECLARED_COUNTS[row["productId"]])
                for category in REPORT_CATEGORIES:
                    if category not in ("draft_unreviewed", "reviewed_legitimately_identical",
                                        "deliberate_english_placeholder", "missing"):
                        self.assertEqual(row["keys"][category], [], category)
                self.assertEqual(row["declarationsApplied"], len(declared))
        self.assertEqual([(r["subject"], r["keys"]) for r in report_reasons(report, "entries-missing")],
                         [(pack_id, pack_missing_keys(pack_id)) for pack_id in PACK_IDS
                          if pack_missing_keys(pack_id)])
        self.assertEqual([r["subject"] for r in report_reasons(report, "entries-draft-unreviewed")],
                         PACK_IDS)
        # The report states a category reason only for a pack whose list is
        # not empty (as for every other entries- reason); with the four frFR
        # Echo quality names declared in cohort 3, no pack has one.
        self.assertEqual([(r["subject"], r["keys"])
                          for r in report_reasons(report, "entries-deliberate-english-placeholder")],
                         [(pack_id, CURRENT_ENGLISH_PLACEHOLDER_KEYS[pack_id]) for pack_id in PACK_IDS
                          if CURRENT_ENGLISH_PLACEHOLDER_KEYS[pack_id]])
        self.assertEqual((report["evidence"]["declarationCount"],
                          report["evidence"]["qualifiedDeclarations"]),
                         (sum(CURRENT_DECLARED_COUNTS.values()), sum(CURRENT_DECLARED_COUNTS.values())))
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")

    def test_actual_hud_adopts_23_keys_and_every_other_gate_stays_pending(self):
        report = self.catalog.catalog_report(*self.arguments())
        families = report["families"]
        self.assertEqual([(f["name"], f["proposedKeyFamily"], f["issue"], f["paths"])
                          for f in families], EXPECTED_FAMILIES)
        hud = families[0]
        # Full visible-UI scope: the dated 23 HUD keys stay first; every
        # family's keys are those of the independently loaded context.
        declared = {family["name"]: family["adoptedKeys"] for family in self.context["windowFamilies"]}
        reviewed_by_pack = {pack_id: set(current_declaration_keys(self.release, pack_id))
                            for pack_id in PACK_IDS}
        self.assertEqual({pack_id: len(keys) for pack_id, keys in reviewed_by_pack.items()},
                         CURRENT_DECLARED_COUNTS)
        self.assertEqual(hud["adoptedKeys"][:len(CURRENT_HUD_ADOPTED_KEYS)], CURRENT_HUD_ADOPTED_KEYS)
        # v43 (review S2): the report's HUD row is the independent literal
        # oracle (the earlier 569 keys plus the 4 opacity keys), not only what
        # the context declares.
        self.assertEqual((hud["name"], hud["adoptedKeys"], hud["adoptedKeyCount"]),
                         ("Main panel (HUD)", current_hud_adoption_oracle(), HUD_ADOPTED_KEYS_NOW))
        self.assertEqual((hud["adoptedKeys"], hud["adoptedKeyCount"]),
                         (declared[hud["name"]], len(declared[hud["name"]])))
        missing_hud = sorted([*SLICE_BC_NEW_KEYS[:4], HUD_TOME_KEY])
        for family in families:
            with self.subTest(family["name"]):
                self.assertEqual((family["semanticStatus"], family["coverageStatus"],
                                  family["state"]), ("PENDING", "PENDING", "INCOMPLETE"))
                codes = [reason["code"] for reason in family["reasons"]]
                self.assertEqual(codes[:2], ["family-semantic-status", "family-coverage-status"])
                self.assertEqual(family["adoptedKeys"], declared[family["name"]])
                self.assertEqual("family-no-adopted-key" in codes, not family["adoptedKeys"])
                # Each pack's family row splits the adopted keys by the actual
                # entry-review declarations: a declared key is reviewed and
                # legitimately identical, a held identical key stays a
                # placeholder, an adopted key no pack holds (PACK_MISSING_KEYS)
                # is missing, and every other adopted key stays draft.
                # The four opacity keys and Tome checkbox are adopted by the
                # HUD and held by no pack, so they are that family's missing keys
                # for every pack but ruRU, which holds them as draft
                # (PACK_COMPLETE_IDS); no other family adopts a missing key.
                # A missing key is never counted as draft, reviewed or
                # translated.
                self.assertEqual([row["productId"] for row in family["products"]], PACK_IDS)
                adopted_set = set(family["adoptedKeys"])
                missing = sorted(adopted_set & set(PACK_MISSING_KEYS))
                self.assertEqual(missing, missing_hud if family is hud else [])
                family_missing = missing
                for row in family["products"]:
                    missing = sorted(set(family_missing) & set(pack_missing_keys(row["productId"])))
                    reviewed = sorted(adopted_set & reviewed_by_pack[row["productId"]])
                    placeholder = sorted(adopted_set
                                         & set(CURRENT_ENGLISH_PLACEHOLDER_KEYS[row["productId"]]))
                    self.assertEqual(set(family_missing) & (set(reviewed) | set(placeholder)), set())
                    self.assertEqual(row["keys"]["reviewed_legitimately_identical"], reviewed)
                    self.assertEqual(row["keys"]["deliberate_english_placeholder"], placeholder)
                    self.assertEqual(row["keys"]["missing"], missing)
                    self.assertEqual(row["keys"]["draft_unreviewed"],
                                     sorted(adopted_set - set(reviewed) - set(placeholder)
                                            - set(missing)))
                    for category in ("translated_and_reviewed", "invalid", "obsolete"):
                        self.assertEqual(row["keys"][category], [], category)
        # Full visible-UI scope: a key with a qualified entry-review declaration
        # is reviewed, so a family's pending set for a pack is its adopted keys
        # minus that pack's declared keys, and a family whose adopted keys are
        # all declared for a pack has no reason for it.
        pending = [(family["name"], pack_id,
                    sorted(set(family["adoptedKeys"]) - reviewed_by_pack[pack_id]))
                   for family in families if family["adoptedKeys"] for pack_id in PACK_IDS]
        self.assertEqual([(r["subject"], r["value"], r["keys"])
                          for r in report_reasons(report, "family-entries-not-reviewed")],
                         [row for row in pending if row[2]])
        # Not vacuous: the declarations do remove adopted keys from some
        # pending sets, and pending keys remain in every adopted family.
        self.assertTrue(any(len(row[2]) < len(declared[row[0]]) for row in pending))
        self.assertTrue(all(row[2] for row in pending))
        adopted = [key for family in families for key in family["adoptedKeys"]]
        shared = sorted(set(full_english_oracle()) - set(adopted))
        self.assertLessEqual({row[0] for row in EXPECTED_KEYS if row[1] == "text"}, set(shared))
        self.assertEqual([row["key"] for row in report["unassignedKeys"]], shared)
        denominator = report["denominator"]
        self.assertEqual((denominator["familyAdoptedKeyReferences"],
                          denominator["distinctFamilyAdoptedKeys"],
                          denominator["keysOnMultipleFamilies"], denominator["keysWithoutFamily"]),
                         (len(adopted), len(set(adopted)), [], shared))
        self.assertEqual(report_reasons(report, "keys-without-family")[0]["keys"], shared)
        surfaces = report["surfaces"]
        self.assertEqual(surfaces["currentAdoptionKeys"], [row[0] for row in CURRENT_KEYS])
        self.assertEqual((surfaces["allWindowSemanticCoverage"], surfaces["visibleTextDenominator"]),
                         ("PENDING", "NOT_ESTABLISHED"))
        self.assertEqual({item["status"] for item in surfaces["otherVisibleCopy"]},
                         {"PENDING_CLASSIFICATION"})
        self.assertEqual(report["reviewGates"],
                         [{"productId": row[0], "gates": REPORT_PENDING_GATES}
                          for row in EXPECTED_PRODUCTS])
        self.assertEqual(report["nativeFacts"]["establishedByThisReport"], "NOT_RUN")
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")
        self.assertLessEqual(REPORT_REMAINING_REASONS, report_codes(report))
        assert_no_true(self, self.context)
        assert_no_true(self, self.release)

    def test_actual_report_binds_the_exact_physical_input_bytes(self):
        arguments = self.arguments()
        first = self.catalog.catalog_report(*arguments)
        self.assertEqual(self.catalog.catalog_report(*[bytearray(item) for item in arguments]),
                         first)
        names = ("data/LocalizationEnglish.lua", "data/LocalizationPacks.lua",
                 "docs/localization/KEY_CONTEXT.json", "docs/localization/RELEASE_LANGUAGES.json")
        self.assertEqual([row["source"] for row in first["inputs"]], list(names))
        for row, name, data in zip(first["inputs"], names, arguments):
            with self.subTest(name):
                self.assertEqual(data, (ROOT / name).read_bytes())
                self.assertEqual((row["sha256"], row["byteLength"]),
                                 (hashlib.sha256(data).hexdigest(), len(data)))
                if name in CURRENT_REFERENCE_INPUTS:
                    canonical = assert_current_reference_bytes(self, name, data)
                    reference = CURRENT_REFERENCE_INPUTS[name][0]
                    self.assertEqual(row["sha256"] == reference, canonical == data)
                    self.assertNotEqual((row["sha256"], row["byteLength"]),
                                        REFERENCE_ENGLISH_INPUT)
                if name in CHECKOUT_PHYSICAL_INPUTS and name not in REFERENCE_SUCCESSORS:
                    self.assertEqual((row["sha256"], row["byteLength"]),
                                     CHECKOUT_PHYSICAL_INPUTS[name])
                assert_current_successor_identity(self, name, data)
                if "physical" in CURRENT_SUCCESSOR_INPUTS.get(name, {}):
                    self.assertEqual((row["sha256"], row["byteLength"]),
                                     CURRENT_SUCCESSOR_INPUTS[name]["physical"])
        self.assertNotIn("complete", first)
        self.assertEqual({family["state"] for family in first["families"]}, {"INCOMPLETE"})
        self.assertEqual(first["completeness"]["state"], "INCOMPLETE")
        self.assertEqual(first["nativeFacts"]["establishedByThisReport"], "NOT_RUN")
        lowered = json.dumps(first, sort_keys=True).lower()
        for claim in ("release_ready", "releaseready", "release-ready", "100%"):
            self.assertNotIn(claim, lowered)

    def test_actual_data_and_28_key_context_drift_is_rejected(self):
        english = self.catalog.parse_english(self.raw["english"])
        packs = self.catalog.parse_packs(self.raw["packs"])

        def context_with(change):
            context = copy.deepcopy(self.context)
            change(context)
            return context
        drifted = dict(english)
        drifted["panel.heading.progress"] = "Progress"
        removed = dict(english)
        removed.pop("panel.heading.extra_copies")
        marked = dict(english)
        marked["panel.button.options"] = "! Options"
        orphan = copy.deepcopy(packs)
        orphan["frFR"]["entries"]["panel.tooltip.not_in_english"] = "Orphelin"
        cases = (
            ("context English drift", {"context": context_with(
                lambda c: schema_row(c, "panel.heading.progress").update({"english": "PROGRESS "}))},
             "context-english-mismatch"),
            ("source English drift", {"english": drifted}, "context-english-mismatch"),
            ("context row omitted", {"context": context_with(
                lambda c: c["keys"].remove(schema_row(c, "panel.heading.extra_copies")))},
             "context-key-mismatch"),
            ("English key removed", {"english": removed}, "context-key-mismatch"),
            ("Options context row omitted", {"context": context_with(
                lambda c: c["keys"].remove(schema_row(c, "panel.button.options")))},
             "context-key-mismatch"),
            ("Options English with the notice mark", {"english": marked},
             "context-english-mismatch"),
            ("panel key declared as format", {"context": context_with(
                lambda c: schema_row(c, "panel.button.my_builds").update({"kind": "format"}))},
             "context-kind"),
            ("orphan pack entry", {"packs": orphan}, "orphan-entry"),
            ("historical six-key context on the actual data", {"context": historical_context()},
             "context-key-mismatch"),
            ("actual context on the historical six-key data",
             {"english": CATALOG_CURRENT_ENGLISH, "packs": CATALOG_CURRENT_PACKS},
             "context-key-mismatch"),
        )
        for label, parts, code in cases:
            with self.subTest(label):
                with self.assertRaises(self.catalog.CatalogValidationError) as caught:
                    self.catalog.validate_catalog_data(*self.arguments(**parts))
                self.assertEqual(caught.exception.code, code)
        evidence = (
            ("unknown HUD adopted key", lambda c: c["windowFamilies"][0]["adoptedKeys"].append(
                "panel.tooltip.not_in_english"), "family-unknown-key"),
            ("repeated adoption key", lambda c: c["currentAdoption"]["keys"].append(
                "panel.heading.progress"), "adoption-key"),
        )
        for label, change, code in evidence:
            with self.subTest(label):
                with self.assertRaises(self.catalog.CatalogEvidenceError) as caught:
                    self.catalog.catalog_report(*self.arguments(context=context_with(change)))
                self.assertEqual(caught.exception.code, code)

    def test_actual_full_ui_kind_drift_is_rejected(self):
        # Full visible-UI kinds on the actual data: a block or template row
        # must hold complete typed placeholders, a limit inside the runtime
        # schema and an exact lines flag, and each value its kind's contract.
        english = self.catalog.parse_english(self.raw["english"])
        anchor, guide, block_key = ("command.chat.anchor_set", "guide.body.target_c_select",
                                    "command.chat.wishlist_design_hint")
        self.assertEqual([schema_row(self.context, key)["kind"] for key in (anchor, guide, block_key)],
                         ["template", "template", "block"])
        self.assertIs(schema_row(self.context, guide).get("lines"), True)
        self.assertIn("\n", english[block_key])

        def context_with(key, change):
            context = copy.deepcopy(self.context)
            change(schema_row(context, key))
            return context

        def english_with(key, text):
            table = dict(english)
            table[key] = text
            return table
        cases = (
            ("placeholder without meaning", {"context": context_with(
                anchor, lambda row: row["placeholders"][0].pop("meaning"))}, "context-placeholders"),
            ("blank placeholder meaning", {"context": context_with(
                anchor, lambda row: row["placeholders"][0].update({"meaning": " "}))},
             "context-placeholders"),
            ("unknown slot type", {"context": context_with(
                anchor, lambda row: row["placeholders"][0].update({"type": "number"}))},
             "context-placeholders"),
            ("no placeholder", {"context": context_with(
                anchor, lambda row: row.update({"placeholders": []}))}, "context-placeholders"),
            ("limit above the schema", {"context": context_with(
                anchor, lambda row: row.update({"resultLimitBytes": 2049}))}, "context-result-limit"),
            ("limit zero", {"context": context_with(
                anchor, lambda row: row.update({"resultLimitBytes": 0}))}, "context-result-limit"),
            ("lines false", {"context": context_with(guide, lambda row: row.update({"lines": False}))},
             "context-kind"),
            ("lines on a block", {"context": context_with(
                block_key, lambda row: row.update({"lines": True}))}, "context-kind"),
            ("block declared as text", {"context": context_with(
                block_key, lambda row: row.update({"kind": "text"}))}, "invalid-text"),
            ("block with a carriage return", {"english": english_with(
                block_key, english[block_key].replace("\n", "\r\n"))}, "invalid-text"),
            ("block over 1024 bytes", {"english": english_with(block_key, "x" * 1025)},
             "invalid-text"),
            ("static text with a line feed", {"english": english_with(
                "panel.button.options", "Opt\nions")}, "invalid-text"),
            ("template without lines given a line feed", {"english": english_with(
                anchor, "Adaptive Power\npreference set to {spell}")}, "invalid-template"),
            ("template missing its field", {"english": english_with(
                anchor, "Adaptive Power preference set")}, "invalid-template"),
        )
        for label, parts, code in cases:
            with self.subTest(label):
                with self.assertRaises(self.catalog.CatalogValidationError) as caught:
                    self.catalog.validate_catalog_data(*self.arguments(**parts))
                self.assertEqual(caught.exception.code, code)

    def test_coherent_synthetic_key_on_actual_source_derives_every_count(self):
        english = self.catalog.parse_english(self.raw["english"])
        packs = self.catalog.parse_packs(self.raw["packs"])
        context = copy.deepcopy(self.context)
        extra = "panel.synthetic_extra"
        report_add_static(english, context, extra, "Synthetic extra fixture text")
        context["currentAdoption"]["keys"].append(extra)
        context["windowFamilies"][0]["adoptedKeys"].append(extra)
        packs["frFR"]["entries"][extra] = "Texte de fixture synthetique"
        report = self.catalog.catalog_report(*self.arguments(english, packs, context))
        actual = sorted(full_english_oracle())
        keys = sorted(actual + [extra])
        hud = self.context["windowFamilies"][0]["adoptedKeys"]
        distinct = {key for family in self.context["windowFamilies"] for key in family["adoptedKeys"]}
        self.assertEqual(report["englishBaseline"]["keyCount"], len(actual) + 1)
        self.assertEqual(report["denominator"]["englishKeys"], len(keys))
        for row in report["products"]:
            with self.subTest(row["productId"]):
                self.assertEqual((row["denominator"], row["reconciliation"]["inDenominatorTotal"]),
                                 (len(keys), len(keys)))
                # The actual packs are the protected cohort; the 38 English
                # keys of PACK_MISSING_KEYS (18 of v33 slice A, 20 of B/C)
                # stay missing in every pack but ruRU (PACK_COMPLETE_IDS).
                present = sorted(pack_cohort(list(full_english_oracle()), row["productId"]))
                draft, declared, placeholder = current_categories(self.release, row["productId"], present)
                if row["productId"] == "frFR":
                    draft, missing = sorted(draft + [extra]), pack_missing_keys("frFR")
                else:
                    missing = sorted(pack_missing_keys(row["productId"]) + [extra])
                self.assertEqual(row["keys"]["draft_unreviewed"], draft)
                self.assertEqual(row["keys"]["missing"], missing)
                self.assertEqual(row["keys"]["reviewed_legitimately_identical"], declared)
                self.assertEqual(row["keys"]["deliberate_english_placeholder"], placeholder)
                self.assertEqual(row["entriesPresent"],
                                 len(present) + (1 if row["productId"] == "frFR" else 0))
        self.assertEqual(report["families"][0]["adoptedKeys"], hud + [extra])
        self.assertEqual(report["families"][0]["adoptedKeys"][:len(CURRENT_HUD_ADOPTED_KEYS)],
                         CURRENT_HUD_ADOPTED_KEYS)
        self.assertEqual(report["denominator"]["distinctFamilyAdoptedKeys"], len(distinct) + 1)
        self.assertNotIn(extra, report["denominator"]["keysWithoutFamily"])
        self.assertEqual(report["surfaces"]["currentAdoptionKeys"][-1], extra)
        self.assertEqual(report["completeness"]["state"], "INCOMPLETE")

    def test_actual_root_command_line_reports_every_entry_without_readiness(self):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        elsewhere = Path(holder.name)
        before = [(ROOT / name).read_bytes() for name in CLI_INPUTS]
        cache = catalog_pycache_names()
        runs = [cli_run(cwd=elsewhere), cli_run("--root", ROOT, cwd=elsewhere),
                cli_run("--root", ROOT, "--require-complete", cwd=elsewhere)]
        self.assertEqual(catalog_pycache_names(), cache)
        self.assertEqual([(ROOT / name).read_bytes() for name in CLI_INPUTS], before)
        self.assertEqual(list(elsewhere.iterdir()), [])
        self.assertEqual(runs[0].stdout, runs[1].stdout)
        expected = self.catalog.catalog_report(*before[:4])
        count = len(full_english_oracle())
        self.assertEqual(count, CURRENT_FULL_UI_KEYS)
        for index, (run, code) in enumerate(zip(runs, (0, 0, 1))):
            with self.subTest(run=index):
                self.assertEqual(run.returncode, code, run.stderr[:500])
                self.assertEqual(run.stderr, b"")
                self.assertTrue(run.stdout.isascii(), run.stdout[:200])
                record = json.loads(run.stdout.decode("ascii"))
                self.assertEqual(run.stdout,
                                 (json.dumps(record, sort_keys=True) + "\n").encode("ascii"))
                self.assertEqual((record["record"], record["exitCode"]), ("report", code))
                self.assertEqual(record["notice"], CATALOG_NOTICE)
                self.assertEqual(record["report"], expected)
                self.assertEqual([row["sha256"] for row in record["report"]["inputs"]],
                                 [hashlib.sha256(data).hexdigest() for data in before[:4]])
                technical = record["technicalCatalog"]
                # Valid partial packs. Each lacks exactly the 38 keys of
                # PACK_MISSING_KEYS (18 of v33 slice A, 20 of B/C); no
                # translation is claimed for them. ruRU alone lacks none
                # (PACK_COMPLETE_IDS), so 5 packs x 55 = 275 entries are missing.
                # 2026-11-28: every pack is complete (PACK_COMPLETE_IDS holds all
                # six), so no entry is missing and the catalog is no longer partial.
                missing = sum(len(pack_missing_keys(pack_id)) for pack_id in PACK_IDS)
                self.assertEqual(missing, 0)
                self.assertEqual((technical["validity"], technical["englishKeys"],
                                  technical["missingEntries"], technical["entryPresence"]),
                                 ("VALID", count, missing, "EVERY_CURRENT_ENGLISH_KEY_PRESENT"))
                self.assertEqual([(row["productId"], row["denominator"], row["entriesPresent"])
                                  for row in technical["products"]],
                                 [(pack_id, count, pack_entry_count(pack_id)) for pack_id in PACK_IDS])
                readiness = record["externalReadiness"]
                self.assertEqual((readiness["state"], readiness["externalAcceptance"],
                                  readiness["reportCompletenessState"]),
                                 ("NOT_ESTABLISHED", "NOT_ATTESTED", "INCOMPLETE"))


# Full visible-UI scope (Refs #143-#148): the input memo of the tool
# (_memoized) keeps a successful parse or strict verdict of exact input bytes,
# because every seam re-parses the 4116-key catalog. These controls are
# causal: any changed byte is a new key (changed file), a kept result is never
# served for other bytes nor changed by a caller (stale cache), a failure is
# never kept, the memo stays bounded (least recently used first out), a kept
# result equals a fresh computation, and every seam leaves the cyclic
# collector as the caller had it. Each test loads its own tool, so its memo
# starts empty.

import inspect

MEMO_LOCALIZATION = ROOT / "core" / "Localization.lua"
MEMO_OPTIONS_LINE = b'["panel.button.options"] = "Options",'


class CatalogInputMemo(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raw = current_raw()
        cls.four = [cls.raw[name] for name in ("english", "packs", "context", "release")]
        cls.five = cls.four + [MEMO_LOCALIZATION.read_bytes()]

    def fresh(self):
        catalog = load_catalog_parser()
        self.assertEqual(catalog._INPUT_MEMO, {})
        return catalog

    def kinds(self, catalog):
        return sorted(key[0] for key in catalog._INPUT_MEMO)

    def test_a_kept_result_is_served_only_for_the_same_exact_bytes(self):
        catalog = self.fresh()
        english = self.raw["english"]
        self.assertEqual(english.count(MEMO_OPTIONS_LINE), 1)
        self.assertEqual(catalog.parse_english(english)["panel.button.options"], "Options")
        self.assertEqual(self.kinds(catalog), ["LocalizationEnglish"])
        changed = english.replace(MEMO_OPTIONS_LINE, MEMO_OPTIONS_LINE.replace(b"Options", b"Optionz"))
        self.assertEqual(catalog.parse_english(changed)["panel.button.options"], "Optionz")
        self.assertEqual(catalog.parse_english(english)["panel.button.options"], "Options")
        self.assertEqual(self.kinds(catalog), ["LocalizationEnglish", "LocalizationEnglish"])
        # The other line-break representation is other bytes: kept apart, equal values.
        lf = english.replace(b"\r\n", b"\n")
        self.assertNotEqual(lf, english)
        self.assertEqual(catalog.parse_english(lf), catalog.parse_english(english))
        self.assertEqual(len(catalog._INPUT_MEMO), 3)
        # A strict verdict: valid, then the one edited byte string refused, then valid again.
        catalog.validate_catalog_data(*self.four)
        bad = english.replace(MEMO_OPTIONS_LINE, MEMO_OPTIONS_LINE.replace(b"Options", b"Opt|ions"))
        for _ in range(2):
            with self.assertRaises(catalog.CatalogValidationError) as raised:
                catalog.validate_catalog_data(bad, *self.four[1:])
            self.assertEqual((raised.exception.code, raised.exception.key),
                             ("invalid-text", "panel.button.options"))
        self.assertEqual(catalog.validate_catalog_data(*self.four)["english"]["panel.button.options"],
                         "Options")
        registry = catalog.validate_registry_catalog_data(*self.five)
        with self.assertRaises(catalog.CatalogRegistryError) as raised:
            catalog.validate_registry_catalog_data(*self.five[:4], self.five[4].replace(
                b'kind = "format", slot = "count", resultLimit = 254',
                b'kind = "format", slot = "count", resultLimit = 253'))
        self.assertEqual((raised.exception.code, raised.exception.key),
                         ("registry-limit", "readout.charge_counts"))
        self.assertEqual(catalog.validate_registry_catalog_data(*self.five), registry)

    def test_a_returned_value_never_changes_a_later_result(self):
        catalog = self.fresh()
        first = catalog.validate_registry_catalog_data(*self.five)
        snapshot = json.dumps(first, sort_keys=True, default=list)
        for result in (first, catalog.validate_registry_catalog_data(*self.five)):
            result["english"]["panel.button.options"] = "poisoned"
            result["keyContext"]["keys"][0]["english"] = "poisoned"
            result["keyContext"]["keys"].pop()
            result["packs"]["frFR"]["entries"].clear()
            result["release"]["products"].clear()
            del result["declarations"]["readout.charge_counts"]
        again = catalog.validate_registry_catalog_data(*self.five)
        self.assertEqual(json.dumps(again, sort_keys=True, default=list), snapshot)
        parsed = catalog.parse_english(self.raw["english"])
        parsed.clear()
        self.assertEqual(len(catalog.parse_english(self.raw["english"])), CURRENT_FULL_UI_KEYS)
        declarations = catalog.parse_registry_declarations(self.five[4])
        declarations["readout.charge_counts"]["kind"] = "text"
        self.assertEqual(catalog.parse_registry_declarations(self.five[4])["readout.charge_counts"]
                         ["kind"], "format")

    def test_an_input_is_frozen_once_before_it_is_hashed_and_parsed(self):
        # V14 review P2: an accepted bytearray subclass whose conversions show
        # other bytes than its buffer. Each seam takes the buffer once and
        # both hashes and parses that copy, so no conversion is consulted and
        # a kept result always belongs to the bytes it is kept for.
        class Shifting(bytearray):
            def __init__(self, data, shown):
                super().__init__(data)
                self.shown = shown

            def __bytes__(self):
                return self.shown

            def decode(self, *arguments, **options):
                return self.shown.decode(*arguments, **options)

        english = self.raw["english"]
        optionz = english.replace(MEMO_OPTIONS_LINE, MEMO_OPTIONS_LINE.replace(b"Options", b"Optionz"))
        catalog = self.fresh()
        self.assertEqual(catalog.parse_english(Shifting(english, optionz))["panel.button.options"],
                         "Options")
        self.assertEqual(catalog.parse_english(english)["panel.button.options"], "Options")
        self.assertEqual(catalog.parse_english(optionz)["panel.button.options"], "Optionz")
        limit = (b'kind = "format", slot = "count", resultLimit = 254',
                 b'kind = "format", slot = "count", resultLimit = 253')
        refused = self.five[4].replace(*limit)
        self.assertNotEqual(refused, self.five[4])
        seams = (("validate_catalog_data", self.four), ("catalog_report", self.four),
                 ("validate_registry_catalog_data", self.five),
                 ("registry_catalog_report", self.five),
                 ("registry_catalog_diagnostics", self.five),
                 ("pack_provenance_diagnostics", self.five))
        shown = {0: optionz, 4: refused}
        for name, ordinary in seams:
            with self.subTest(seam=name):
                catalog = self.fresh()
                seam = getattr(catalog, name)
                shifting = [Shifting(data, shown.get(index, data[:-1]))
                            for index, data in enumerate(ordinary)]
                first = seam(*shifting)
                self.assertEqual(seam(*ordinary), first)
                self.assertEqual(getattr(self.fresh(), name)(*ordinary), first)
                if name.startswith("validate"):
                    self.assertEqual(first["english"]["panel.button.options"], "Options")
                # The bytes it showed are still judged as themselves.
                with self.assertRaises(catalog.CatalogRegistryError) as raised:
                    catalog.validate_registry_catalog_data(*self.five[:4], refused)
                self.assertEqual(raised.exception.code, "registry-limit")

    def test_a_failure_is_never_kept(self):
        catalog = self.fresh()
        syntax = b'Nexus = Nexus or {}\nNexus.LocalizationEnglish = { ["a.b"] = 1 }'
        for _ in range(2):
            with self.assertRaises(catalog.CatalogSyntaxError) as raised:
                catalog.parse_english(syntax)
            self.assertEqual(raised.exception.code, "unexpected-token")
        self.assertEqual(catalog._INPUT_MEMO, {})
        for _ in range(2):
            with self.assertRaises(catalog.CatalogValidationError) as raised:
                catalog.validate_catalog_data(self.four[0], self.four[1], b'{"a": NaN}', self.four[3])
            self.assertEqual(raised.exception.code, "json-nonstandard-constant")
        self.assertNotIn("catalog", self.kinds(catalog))
        # The refused document is not kept, and the release after it is never reached.
        self.assertNotIn("json", self.kinds(catalog))
        for _ in range(2):
            with self.assertRaises(catalog.CatalogRegistryError) as raised:
                catalog.parse_registry_declarations(b"-- no markers\n")
            self.assertEqual(raised.exception.code, "registry-marker")
        self.assertNotIn("declarations", self.kinds(catalog))

    def test_the_memo_is_bounded_least_recently_used_first(self):
        catalog = self.fresh()
        limit = catalog._INPUT_MEMO_LIMIT
        self.assertTrue(type(limit) is int and 1 < limit <= 64)
        source = b'Nexus = Nexus or {}\nNexus.LocalizationEnglish = { ["a.b"] = "Text %d" }'

        def key(index):
            return ("LocalizationEnglish", hashlib.sha256(source % index).digest())
        for index in range(limit):
            catalog.parse_english(source % index)
        self.assertEqual(len(catalog._INPUT_MEMO), limit)
        self.assertEqual(catalog.parse_english(source % 0), {"a.b": "Text 0"})  # refreshed
        catalog.parse_english(source % limit)
        self.assertEqual(len(catalog._INPUT_MEMO), limit)
        self.assertIn(key(0), catalog._INPUT_MEMO)
        self.assertNotIn(key(1), catalog._INPUT_MEMO)
        self.assertIn(key(limit), catalog._INPUT_MEMO)
        self.assertEqual(catalog.parse_english(source % 1), {"a.b": "Text 1"})  # parsed afresh

    def test_a_kept_result_equals_a_fresh_computation(self):
        warm = self.fresh()
        warm.validate_registry_catalog_data(*self.five)
        warm.catalog_report(*self.four)
        hit = warm.validate_registry_catalog_data(*self.five)
        cold = self.fresh().validate_registry_catalog_data(*self.five)
        self.assertEqual(hit, cold)
        for name in ("english", "packs", "declarations"):
            self.assertEqual(list(hit[name]), list(cold[name]), name)
        self.assertIs(type(hit["declarations"]["readout.charge_counts"]["fields"]), tuple)
        self.assertEqual(warm.catalog_report(*self.four), self.fresh().catalog_report(*self.four))

    def test_every_seam_leaves_the_collector_as_it_was(self):
        import gc
        catalog = self.fresh()
        bad = self.four[0].replace(MEMO_OPTIONS_LINE, MEMO_OPTIONS_LINE.replace(b"Options", b"|"))
        calls = ((catalog.validate_catalog_data, self.four), (catalog.catalog_report, self.four),
                 (catalog.validate_registry_catalog_data, self.five),
                 (catalog.registry_catalog_report, self.five),
                 (catalog.registry_catalog_diagnostics, self.five),
                 (catalog.pack_provenance_diagnostics, self.five),
                 (catalog.validate_catalog_data, [bad] + self.four[1:]))
        for enabled in (True, False):
            for seam, arguments in calls:
                with self.subTest(enabled=enabled, seam=seam.__name__):
                    (gc.enable if enabled else gc.disable)()
                    try:
                        try:
                            seam(*arguments)
                        except catalog.CatalogValidationError:
                            pass
                        self.assertIs(gc.isenabled(), enabled)
                    finally:
                        gc.enable()
        self.assertEqual([seam.__name__ for seam, _ in calls[:6]],
                         ["validate_catalog_data", "catalog_report",
                          "validate_registry_catalog_data", "registry_catalog_report",
                          "registry_catalog_diagnostics", "pack_provenance_diagnostics"])
        self.assertEqual(list(inspect.signature(catalog.validate_catalog_data).parameters),
                         ["english_source", "packs_source", "key_context_json", "release_json"])


if __name__ == "__main__":
    unittest.main()
