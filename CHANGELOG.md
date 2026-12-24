# Nexus 1.20.2

- **Startup fix:** Nexus now preserves older, oversized saved lock designs instead of refusing to start. Existing saved data is retained; no reset is required.

# Nexus 1.20.1

The first stable release of the 1.20 line. A client on test.99094 shows no notice for it: download it from the Releases page.

## Since test.99094

Changes after the published test.99094. **What was tested in the game** below says which of them were tried there.

- **Auto no longer waits after a refused pick.** When the game refuses Auto's pick, Auto stops waiting for that Echo and decides again when the game next offers a choice. It does not send the refused pick again on the same offer.
- **Auto keeps going when the same Echoes are offered again.** Once the game has answered a pick, a new offer with the same cards counts as a new choice instead of stopping Auto.
- **Other "Auto rechecking" waits end.** The wait now also ends when your character dies before level 80 and starts a new run. If the game accepts a pick but your Echo list still does not show it 10 seconds later, Auto continues and counts that Echo as still missing, so it can be picked again. If the game never answers at all, Auto still waits until a new run.
- **No Orbs for an Echo the game already accepted.** If an Orb run picks a needed Echo from a free draw and the game accepts it, but your Echo list still does not show it 10 seconds later, that run no longer spends Orbs to find that copy again. It still searches for your other missing Echoes, and says so if it ends for this reason. A new Start can search for that Echo again. This does not cover Echoes chosen from an Orb offer, or picked by Auto or by you.
- **Accept a better rarity for an Echo.** In the Wishlist editor, a Common or Uncommon Echo has an **Exact** / **Or better** button. **Or better** also accepts higher rarities of that Echo, up to Rare. Every Echo stays on **Exact** until you change it, and locked Echoes always match exactly. The choice stays on your character: exported codes and shared builds use exact rarities.
- **One place to get support.** `/nexus report` has **Copy Discord summary**, **Prepare private report file**, **Copy folder path** and **View diagnostic logs**. The summary now also says when Auto is waiting for a pick, and a prepared report can be inspected after a reload. Reports from a stable release name its version, such as **1.20.1 stable**.
- **Less leftover saved data.** When the optional limit on stored community builds is on, removing builds or DPS records now also removes the Echo data only they used. The limit is off by default.
- **Clearer Help.** Help and Reference say more plainly when Nexus shares DPS records, and that the **Automatic** Sync setting is separate from Auto.
- **Changing Nexus yourself.** The package now includes `AGENTS.md`, which points to the official repository, and `LICENSE.md` states more clearly what is allowed.
- **Stable wording.** Help, `/nexus prototype` and the guides no longer call the whole addon experimental. The default rolling strategy is still experimental, and Help says so.

### What was tested in the game

Checked in the live game with a private test package built from commit `1d342e71`. Since then, the Orb rule for accepted free picks was added, and wording and how reports name a stable version have changed.

- **Support report:** the copied Discord summary was 782 bytes. The private report file was 19,066 bytes in 3 parts, and **Inspect** showed the same checksum after a reload.
- **Or better:** a Wishlist with **Or better** on Uncommon Double Strike was saved, and the choice was still there after a second reload. Picking an Echo by this rule was not tried.

**Not tested in the game:** no choice came up that Auto could pick, so the Auto changes above have offline tests only. No Orbs were spent, and the Orb rule for accepted free picks has offline tests only. The cleanup of leftover data was tested offline only. No outside tester has tried this version yet.

## Published in test.99094

Changes since test.9116.

- **Easier first setup.** A shorter first-launch warning makes clear that Auto stays OFF until you turn it on. The setup guide now starts with one **Set up Nexus** choice, lists all your Wishlists, and no longer asks for the same Saved Build twice.
- **Auto is always easy to turn off.** The **Auto** button stays on the main panel whenever Auto is ON.
- **Clearer Orb window.** The Orb window, hovers and Help now describe the Start/Stop run actually in progress.
- **One possible extra redraw.** If a redraw gets no answer, Nexus may send it once more, and that can spend another Orb. Help > Orbs gives the exact details. Orb behaviour itself is unchanged.
- **Layout fixes.** The line under the Orb balance is shorter, to fit larger interface fonts such as ElvUI's. A fix also targets the **Options** and **My Builds** buttons being cut off when the panel first appears.
- **Wishlist and Build Library fixes.** The Wishlist editor shows **Saved** once a new Wishlist is accepted, and **Suggest matching locked targets** no longer clears your picks when nothing matches. **Sync Now** no longer gets stuck on **Listening...**, and **Mine** always lists your own builds.
- **Lighter windows.** Scrolling the Leaderboard, Build Library and Wishlist editor, and opening **Reference**, repeat less work. This is meant to reduce brief stutters.
- **Russian and Polish letters.** Nexus's own windows and menus use a bundled font (PT Sans), so Cyrillic and Polish letters such as ą, ę and ł no longer show as question marks.
- **More translated text.** English leftovers, such as Random Roll, auto-pick by rarity, the Echo Tome dialog and Orb status, now follow your language in all six translations.
- **Optional lighter start.** The Build Library has a new choice, **Load Community Builds only when I ask**: in its **Actions** menu, and in the window shown while Community Builds are not loaded. **Options** has the same choice. It is off unless you turn it on, and applies from your next login or reload. With it on, Nexus leaves the other players' builds unread at login: the Build Library and Leaderboard show one **Load Community Builds** button instead, and nothing else loads them. Your Wishlists, Auto, Orbs, build import and **Share Build** for your own build work without loading them. Saved builds are kept, your own DPS records are still saved, and Sync Off still sends nothing.
- **Shorter Build Library list.** The Build Library now opens on your own builds, builds shared or updated in the last 30 days, and the ten best ranked older builds of each class. **Show older builds** in the filter row lists the rest, and a search always includes them. No build is deleted; Sync, sharing and the Leaderboard are unchanged.
- **Actions button.** In the Build Library, the arrow on the **ACTIONS** button no longer covers its label.
- **Record pages are shared once both DPS records exist.** A new automatic Record Loadout page, and the DPS record on it, now stay on your client until your Training Dummy and Lich King bests are both recorded on that same build, or until you share that build yourself with **Share Build**. Your record is still saved and shown to you at once. Until then it does not appear on other players' Leaderboard. Builds and records already shared are not changed.
- **Small builds are not shared.** A build needs at least 31 Echoes to be shared: by **Share Build**, from a Saved Build, by an update or an edit, or automatically with a DPS record. Locked Echoes are not counted. Smaller builds can still be saved, edited and used, and your DPS on them is still recorded for you. Small builds that were already shared stay as they are.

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
