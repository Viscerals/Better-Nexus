# Nexus 1.20.0-beta.1 (next public test)

## Since test.9116

Changes after the published test.9116. None of these are in test.9116.

### Echoes and Orb rolling

- The setup guide's first step offers one **Set up Nexus** choice instead of **New to Nexus** and **I already have a Saved Build**, which led through the same steps. **Just look around** is unchanged, and a guide you left part-way resumes where it was. In all seven languages.
- Fixed: Help > Orbs and the Orb window said an unanswered Orb request is never repeated. Nexus may send one more redraw when the same offer, cards and Orb count are still unanswered after 20 seconds and nothing else is waiting, and that can spend another Orb; spends and picks are not sent again. All seven languages now say so. Orb behaviour is unchanged.
- Fixed: four Orb texts that still described the earlier maximum now match **Start** and **Stop**, in all seven languages. The mini panel's no-run line and the Orb window's status before Start no longer ask you to choose or review a maximum. The mini panel's usage hover says a Start/Stop run has no maximum. The setup guide's Orbs topic says that Start rolls until your Wishlist goal is met, you press Stop, or no Orb can be used safely, and that closing the window does not stop a run. Orb behaviour is unchanged.

### DPS, leaderboard, and startup

- Fixed: the Build Library's **Sync Now** button no longer keeps saying **Listening...** after a Sync that got no answer has ended.
- Scrolling the Leaderboard repeats less work per mouse-wheel step: each listed record's identity is checked once while the list stands, not twice for every visible row on every step. What is shown and how far a step scrolls are unchanged; the in-game effect has not been measured yet.
- Scrolling the Build Library copies less data: a shared build's card reads its record once while the list stands, instead of copying the whole record, with all its Echoes, on every scroll step. Saved Build cards still read their live destination on every step. What is shown is unchanged; the in-game effect has not been measured yet.
- The Wishlist editor no longer redraws its catalog or **Selected Echoes** list when the mouse wheel is turned past the bottom of the list, where the list does not move. Scrolling that moves the list is unchanged; the in-game effect has not been measured yet.
- The HUD no longer reads a leaderboard rank for its best-DPS summary, which shows no rank. What the HUD and its hover show is unchanged, and the unit tooltip still shows a rank; the in-game effect has not been measured yet.
- The repair of older saved DPS records copies a pair of records only when it reads their Echo evidence, instead of copying every pair before checking it. What the repair decides and saves is unchanged; the in-game effect has not been measured yet.

### Reference window

- The **Reference** window repeats less work when it opens. Each page's text is prepared once per session instead of on every open, and a page opened again unchanged keeps its text and layout instead of being rebuilt. The Auto page's **Auto right now** lines are still read on every open. This addresses a reported brief stutter when opening **Reference → Auto**; the in-game effect has not been measured yet.

### Languages

- Russian: the HUD's **Options** button and the Wishlist editor's labels and buttons are drawn in a bundled Cyrillic-capable font (PT Sans, SIL Open Font License), so they no longer depend on the client's own interface font for Cyrillic letters. Other languages and the client's own fonts are unchanged.
- Russian: the 40 texts that still showed English now have draft Russian wording: Random Roll, the compact **Builds** and **Wishlist** buttons, the offers heading, auto-pick by rarity, background opacity, the newer FAQ answers, the Orb Start line and the Tome checkbox. Other languages are unchanged.
- Russian: the Wishlist editor's instruction line is shorter, so it no longer runs into the **Selected Echoes** heading.
- Russian: the first-launch Saved Build warning, the Welcome and setup windows, the Options window and Nexus hover texts (including the minimap button's) also use the bundled font, so they no longer depend on the client's own interface font for Cyrillic letters. Hover texts of the game and of other addons keep their own font.
- The **Русский** row of the Language settings is drawn in the bundled font in every language.
- Russian: the Wishlist editor's **+ New Wishlist** button has a shorter label that fits it.
- Russian: the **Options** menu and its submenus, the loading window, the release note and the shared-data loading window use the bundled font too. The **Русский** row of the Language submenu uses it in every language. Menus of the game and of other addons keep their own font.
- Russian: the main panel's drag grip now says to hold Shift and drag with the left mouse button, as the English text does.
- Russian: **Assign Wishlist** and **Change Wishlist** have shorter names («Назначить вишлист», «Сменить вишлист»).
- Fixed: a Language settings row keeps its colour and alignment after it has shown the **Русский** row.
- Russian: the **Explore** (Build Library), **Records** and **Help** windows, including their tabs in every state, use the bundled font.
- Fixed: the Orb window's sentence under the Orb balance (what **Start** does, and the one redraw that may be sent again) was cut off with a larger interface font such as ElvUI's. The line now takes the room it needs before a run; the text is unchanged. Checked in game in Russian, with and without ElvUI; other languages were checked only in an offline layout model, not in game.
- Fixed: in Russian, **Reference** opened during start-up, before the saved language took effect, kept the game's own font on every later open and page change, so its text showed question marks without another interface addon. It now takes the bundled font when it next shows a page. An **Orb** window left open during start-up does the same on its next refresh.
- Russian: the interface now says «вишлист» everywhere it said «список желаний».
- Russian: the hover of Plan's **Auto-pick by rarity** button and chooser row is now in Russian (it was in English).
- French, German, Spanish, Polish and Portuguese: the 55 texts that still showed English (Random Roll, the compact footer names, auto-pick by rarity and its hover, background opacity, the newer FAQ answers, the Orb Start line and the Tome checkbox) are now translated.
- Polish: Nexus uses the bundled font, so that Polish letters such as ą, ę and ł are drawn on clients whose own font lacks them.
- Russian and Polish: the Orb window (run controls, history and the copy view) and the Journal's Wishlist strip and Wishlist picker use the bundled font too. On a client without another interface addon they showed question marks or wrong Polish letters.
- Polish: after **Create unassigned** or **Save changes** without an assignment, the Wishlist editor's result line beside **Assign now** is shorter ("'Plan' (twój wybór)" after its heading). A plan name can still be cut there, with the whole line on hover.
- Polish: the Wishlist editor's top line for an empty Saved Build with a remembered, refused assignment has shorter state words.
- All six translations: the Orb Help pages, the Orb hovers and the panel-drag hint now match the current rules (no Orb maximum, no Pause or Resume, hold Shift to drag). They still described the earlier ones.
- All six translations: choosing **Auto-pick by rarity** now speaks the session's language. Its chat lines, its confirmation question and buttons, the short state after the mode's name (for example Auto OFF, paused, waiting) and the `/nexus leveling` lines were in English in every language. The main panel's hover of that line now gives the reason and the rule in the session's language too. English is unchanged.
- All six translations: more texts that were still in English now follow the session's language: the level-1 Echo Tome dialog (question, progress and buttons), the Orb window's run status and the reasons Start gives, Random Roll and Auto status and wait reasons on the main panel and in `/nexus status`, and several Echo Journal and Wishlist editor refusals. English is unchanged.

## Published in test.9116

Changes since test.9101.

### Echoes and Orb rolling

- The Orb panel now uses **Start** and **Stop**. There is no roll limit to enter. Start rolls toward your active Wishlist until the goal is met, you stop it, or no usable Orb remains.
- Orb rolling can pick a needed Echo already on screen while waiting for a redraw. If a redraw still has no observed result after 20 seconds, Nexus can retry that request once when the choices and Orb count are still unchanged.
- Support reports now distinguish a redraw that produced new choices from one that cleared the choices.
- Added **Auto-manage Tome Echoes** under **Options → Automation settings**. Turning it off leaves the current Tome Echo settings alone without turning off Auto. The separate Wishlist option for locking Echo slots is unchanged.
- Flexible Plan no longer reports a save or clear as successful when the change couldn't be verified.

### DPS, leaderboard, and startup

- The HUD's **Yours** and **Best Known** rows abbreviate large DPS numbers, for example **9.08M DPS** instead of **9,077,790 DPS**. Recorded values and rankings are unchanged; the **Best Known** tooltip still shows the exact number.
- The Leaderboard displays up to 100 results **after** applying your filters and ranking the eligible results. Searches can still find entries outside the overall top 100.
- On login or reload, default maintenance no longer republishes the whole catalog when only its maintenance timestamp would change.

# Nexus 1.19.5

- Fixed the Wishlist button for active Saved Builds without an association; it now opens a persistent Create New Wishlist editor instead of hiding the Nexus menu.
- Reset all draft selections and locked-slot designs when opening an unassociated build, preventing stale editor state from carrying into the new wishlist.
- Made queued Sync traffic follow the named channel across reconnects and channel renumbering, with explicit queue limits and retained retries under backpressure.
- Hardened build, loadout, deletion, and DPS synchronization against malformed or spoofed traffic while preserving supported legacy/current peers.
- Prevented incomplete loadout, bucket, DPS, and deletion responses from being claimed or discarded before their payloads are safely queued.

# Nexus 1.19.4

- Forward-ported the proven queue-aware Echo policy, exact-quality targets, final-search handling, refusal recovery, equal-progress wishlist rotation, and truthful horizon/final diagnostics while preserving the current UI architecture.
- Added pre-click Tome of Echo bag detection and a 20-second mutation pause while leaving the stock bind confirmation fully owned by the client.
- Hardened build and DPS sync against oversized/conflicting transfers, sender/author spoofing, unsigned deletion relays, evidence-free legacy DPS records, partial build edits, and stale derived identities.
- Fixed sync response claiming so non-owner peers cannot suppress owner-only DPS records or tombstones, and prevented colliding build IDs from attaching records to unrelated loadouts.
- Made locked-Echo migration and current-run owned-state synchronization generation-aware and idempotent across reloads and new runs.
- Wishlist progress is now counted per exact Echo/quality everywhere, matching the rule the save gate already used. A forced Uncommon copy no longer counts as one of the Rare copies your wishlist asked for.
- Fixes STILL NEEDED and the save message contradicting the save decision: a run that shed forced Uncommon copies while gaining a real Rare one reported "loadout cleaned up — shed Quick Hands" and showed Quick Hands going backwards, even though the run was genuinely closer to the wishlist.
- Clearing a wrong-quality copy now counts as cleanup in the save gate instead of scoring nothing, so a run whose only achievement is removing them can still save.
- Save messages now say how many wrong-quality copies were cleared, so a family's owned count dropping is explained rather than looking like lost progress.

# Nexus 1.19.2

- "Automate locked Echo slots" now handles both locking and unlocking automatically as your wishlist's locked-slot designs change.
- The Wishlist Editor shows which currently-locked Echo each locked-slot design will replace.
- Native in-game wishlist imports now correctly recognize locked Echoes.
- Fixed save results being reported as unconfirmed when locked Echoes were involved.
- Runs that make genuine progress toward your wishlist now save even when one target's coverage shifted, instead of being blocked outright.
- Reduced forced low-quality picks late in a run by spending an available reroll instead, when doing so protects save quality.

## 1.19.2 Dev Test 15

- Wishlist progress is now counted per exact Echo/quality everywhere, matching the rule the save gate already used. A forced Uncommon copy no longer counts as one of the Rare copies your wishlist asked for.
- Fixes STILL NEEDED and the save message contradicting the save decision: a run that shed forced Uncommon copies while gaining a real Rare one reported "loadout cleaned up — shed Quick Hands" and showed Quick Hands going backwards, even though the run was genuinely closer to the wishlist.
- Clearing a wrong-quality copy now counts as cleanup in the save gate instead of scoring nothing, so a run whose only achievement is removing them can still save.
- Save messages now say how many wrong-quality copies were cleared, so a family's owned count dropping is explained rather than looking like lost progress.

## 1.19.2 Dev Test 14

- Reworked first-run onboarding so the primary button is now **Assign Wishlist**.
- **Assign Wishlist** opens the same server-backed assignment flow as **Swap** instead of opening the Community Builds browser.
- Updated the onboarding title, helper text, and tooltip to clearly explain how to associate a wishlist with the current loadout.
- Kept **Create Wishlist** as the secondary path for players who do not already have one.

## 1.19.2 Dev Test 13

- Budgeted bracket fishing: maximum 3 consecutive rerolls against the same unwanted guaranteed Echo and 4 rerolls per level bracket.
- Preserves 5 rerolls for later brackets until level 78, then allows the remaining charges to be spent.
- When bracket-fishing budget is exhausted, falls through to the existing wanted/banish/EV/least-harmful decision cascade instead of forcing filler.
- Save gate now rejects increased exact-target excess and newly added lower-quality siblings of wished families.
- Cleanup-only saves must reduce an existing exact excess instead of hiding it behind unrelated filler removal.

## 1.19.2 Dev Test 12

- Fixed freeze eligibility to require a real wishlist shortfall beyond the remaining exact Saved Build guarantees.
- Baseline-only side offers such as Lightning Charged or Reaper’s Verdict are no longer frozen when their exact copy is already guaranteed later.
- True extras such as Swift Step 3 with only 2 copies saved remain eligible to freeze.
- Existing protection remains: wished families are never banished, and a held wanted Echo is selected over unwanted guaranteed filler.

## 1.19.2 Dev Test 10

- Block level-80 startup/reload save evaluation until the current session has observed an actual run offering.
- Report every remaining wishlist deficit in save/no-save chat summaries instead of only the first missing Echo.

## 1.19.2 Dev Test 9

- Frozen wanted Echoes now always beat an unwanted guaranteed filler card.
- Taking the held Echo immediately frees the frozen slot instead of wasting a reroll, banish, or selection on filler.
- Wanted guarantees still retain priority; this rule only applies when slot 3 is not a valid wanted pick.

# Nexus 1.19.1

## 1.19.2 Dev Test 7

- Prefer exact wishlist duplicates over lower-quality same-family filler on forced boards.
- Treat save progress and filler at exact spell/quality granularity.
- Show wrong-quality saved variants in TO SHED with their quality.


- Fixed HUD overlaps and spacing across all HUD variants.
- Fixed Performance menu elements sticking on the HUD after being disabled.

# Nexus 1.19

- Major wishlist editor upgrades.
- Cleaner wishlist creation, selection, editing, and loadout association.
- New wishlists automatically associate with the active Saved Build.
- Added direct navigation between Builds, Leaderboard, and Wishlists.
- Added My Builds with easier community uploading and updating.
- Incomplete synced builds now remain at the bottom of build results.
- Improved Training Dummy and Lich King DPS capture, storage, and HUD display.
- Added Best Average rankings for builds with both DPS records.
- Fixed DPS records not appearing on matching saved loadouts and build sheets.
- Fixed saved loadouts displaying the wrong class when matched with leaderboard records.
- Improved HUD layout, navigation, Soul Ash display, performance records, and menu readability.
- Added Nexus-user recognition to player tooltips.
- General UI, spacing, tooltip, navigation, and dark-mode cleanup.
