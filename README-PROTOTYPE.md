# Nexus — player guide (experimental)

Nexus helps you work toward an Echo build: plan a Wishlist, follow roll
recommendations or let Auto act for you, refine with Orbs, share builds and
compare recorded DPS. This is an experimental build, not a stable release.
The in-game Help reference (`/nexus reference`) covers the same topics, but the two are not
identical; where they differ, the game's own windows are current. In the game,
**Setup checklist and status** (in the **Options** menu under **More help and
windows**) shows which setup steps are true now; it only reads and opens windows.
The Build Library, Leaderboard, Wishlist Editor, Orb window and the Journal's
Build Progress page have a **Help** button that opens the setup guide at your
current step, and a **Reference** button that opens the matching Reference
page (the Build Library and Leaderboard close themselves first). Neither
assigns, saves or sends anything.

The panel footer holds **Auto** on its own, then three hubs: **Plan** (Wishlist
Editor, Assign Wishlist..., the game's My Builds page), **Explore** (Build
Library, Leaderboard) and **Orbs** (the Orb window). A hub only opens windows;
it assigns, saves, shares and spends nothing. The **Options** button on the
panel header opens a menu grouped into help and setup, settings, notices, the
session pause and panel actions. Its **More help and windows** list opens
**Reference (full manual)**, the setup information and checklist, the support
report, Orbs and the Wishlist Editor.

## Install and roll back

Close WoW. Back up `Interface/AddOns/Nexus` and your matching `WTF` folder
outside the game folder. Replace only the addon folders; do not merge packages,
reset SavedVariables or delete Wishlists.

The ZIP contains TWO folders. Both go into `Interface/AddOns`:

| Folder | Installed path | What it is |
| --- | --- | --- |
| `Nexus` | `Interface/AddOns/Nexus/Nexus.toc` | the addon (not a nested Nexus/Nexus folder) |
| `NexusSupport` | `Interface/AddOns/NexusSupport/NexusSupport.toc` | storage only, so a support report can be written to its own file |

`NexusSupport` has no gameplay logic. Nexus runs without it; only the report
file needs it. Check the build label and checksum published beside the ZIP.

Turn off any other Echo-picking addon; while Nexus detects one, it pauses Auto
and Orb mode.

To roll back: close WoW and restore the old addon and the matching old saved
data together. A backup cannot undo spent Orbs, changed Echoes or builds already
sent to other players. Do not roll back while an Orb result is unresolved.

## Get started

Before you create or assign a Wishlist with Auto ON, read **Automatic save and
your Saved Build** below. Auto starts OFF each session.

1. Open the Wishlist Editor: click **Options** on the Nexus panel, then
   **More help and windows** and **Wishlist Editor**, or type `/nexus editor`.
   To use a Wishlist code, click **Import** and paste it. Import opens a draft.
2. Check exact qualities, copy counts and the planned locked Echo targets.
3. For a new or imported plan, click **Create & assign**. It saves the plan and
   makes it the target of the loadout shown in the editor. **Create
   unassigned** saves the plan without a target; when the editor has no
   loadout it can assign to, it is the only create button. For an existing
   Wishlist, click **Save changes**. It keeps the Wishlist's current target.
   If you opened the Wishlist for a Saved Build that does not hold it,
   **Save & assign** saves it and makes it that loadout's target, and
   **Save changes** stands beside it.
4. To target another Saved Build: in **My Builds**, select the intended Saved
   Build and choose the Wishlist with the Wishlist selector. Assigning only
   chooses the target; by itself it does not change the Saved Build.
5. Read **Automatic save and your Saved Build** below before you turn Auto ON.

What Nexus is for: you choose the Echoes you want (a Wishlist). Nexus counts
the exact copies still missing and recommends, or with Auto ON performs, Take,
Banish, Reroll and Freeze on each Echo choice to work toward them.

**Saving and loading Saved Builds.** In the game's own build window, loading a
Saved Build makes it your current loadout. Saving writes your current Echoes
into the slot you selected and **replaces what that slot held**. Check the
selected slot before you save; Nexus cannot undo a save or bring back the old
contents. Nexus never loads a Saved Build for you. Its only save is the
automatic save with Auto ON (below). Creating or importing a Wishlist saves
only a plan. Assigning a Wishlist by itself changes no Saved Build.

A Wishlist is a desired plan; you do not have to own it already. **Saved Builds**
are server slots. **Active Loadout** is the selected server loadout. **Build
Library** shows shared records known to this client. They are different things.

### Automatic save and your Saved Build

Wishlist assignment and automatic save are separate steps:

- **Wishlist assignment** chooses the target a Saved Build/loadout works toward.
  By itself, it does not change the Saved Build. Unassign keeps the Wishlist
  and does not change or restore the Saved Build.
- **Automatic save** is a separate action, distinct from
  Take/Banish/Reroll/Freeze. With Auto ON, after a completed run Nexus compares
  that run with the Wishlist assigned to the active loadout and may replace the
  **active Saved Build** with it, giving it the Wishlist's name. The slot is
  treated as an evolving working copy, not a protected archive.

Not every run is saved. A run replaces an existing Saved Build only when its
overall Wishlist progress is higher than the Saved Build's, or equal with
cleanup (some extra copies removed, or an even swap of requested copies).
“Better” means overall Wishlist progress. It does not mean keeping every
individual Echo, and Orb investment is not part of the comparison.

The check does not wait for a new run. At level 80 after a finished run,
turning Auto ON or changing the assigned Wishlist makes Nexus check again right
away, so a replacement can follow within seconds. Saving edits to the assigned
Wishlist can also lead to a replacement without a new run.

Example: your Saved Build holds an Echo you value. The next completed run loses
one requested copy but gains three other requested copies. That is +2 overall
Wishlist progress, so Nexus may save the new run over the old build. The save
itself spends no Orbs, but Orbs already spent on the replaced Echo are not
recovered, and Nexus cannot bring that Echo back. The save does not mean the
lost Echo was judged worthless.

Nexus cannot undo a completed server save. There is no separate automatic-save
switch: Auto OFF stops it. Auto starts OFF each session; keep it OFF if you want
Nexus to leave the current Saved Build untouched.

## Auto and rolling

1. Review recommendations with Auto OFF first.
2. Click **Auto OFF** on the Nexus panel to turn Auto ON only after reading the
   automatic-save section above. Auto is a permission for your enabled
   automatic actions. Auto OFF does not turn Nexus off, stop sharing or hide the
   panel.
3. Set actions: `/nexus reroll on|off` and `/nexus freeze on|off`. They do not
   turn Auto on. Each one only allows or forbids that action; it does not
   choose another strategy. When an action is off, Nexus skips that step and
   uses the next rule below.

### Experimental strategy (the default in this build)

This build runs an **experimental** rolling strategy by default. The released
strategy below stays available: `/nexus policy released` selects it and
`/nexus policy adaptive` returns to the experiment. A change applies at the next
safe action boundary and never clears or repeats an action that waits for
confirmation. `/nexus status` shows the strategy in force.

On an ordinary Echo choice the experiment keeps every permission, charge,
pending-action and Orb rule of the released strategy and changes these steps:

- Two needed offers shown and none held: it can **Freeze** one so the second is
  kept. It does not Freeze the extra copy of an Echo when one more copy is all
  that is needed.
- Several needed offers: it takes the one with the most missing copies; a tie
  goes to the first offer shown.
- No offer needed: when a Reroll is also available, it **Banishes before it
  Rerolls**, if Banish is allowed and charged. It Banishes only an offer that is not needed, not frozen, not
  guaranteed, and whose quality group holds no needed Echo. If none qualifies,
  it Rerolls as before.
- Only held offers are needed: it takes the held offer instead of searching.

It comes from an offline simulation with an equal-draw-odds assumption that is
not measured in the game (private study, 57,600 held-out synthetic runs, 14,400
per strategy, averaged over 12 model profiles, several of which the live version
does not model: 19.3% complete Wishlists against 16.8% for the released
strategy; its lead over a simpler
protected-Banish strategy was not significant). No gain in your game is
promised. The live version has no draw-pool data, so among equally safe offers
it Banishes the first one shown. When it cannot use its own rules for one
choice (for example an Echo's quality group is unknown) it uses the released
rules for that choice and `/nexus status` says why.

### Local roll record

Nexus records its rolling decisions automatically, on this computer only. It
keeps Echo ids, the offers, charges, the action chosen and sent, and the result
seen. Owned and locked counts are kept for the Wishlist targets only, not for all
Echoes. It keeps no account, character, realm or Wishlist name, no chat and no
credential, and it sends nothing anywhere. At most 256 records are kept in your
saved data and the oldest are replaced first; a record says when a part is
incomplete or cut short. To send it, use `/nexus report` and **Prepare report
file** (the prepared file then also carries the record), or `/nexus trace`, which
opens the **Roll trace** tab: copy each page in order. Send either privately,
never in public. `/nexus trace off`
and `/nexus trace on` switch recording; `/nexus trace clear` deletes the record.
The record is observation only and is not proof of the game's draw odds.

### How the released strategy chooses

On an ordinary Echo choice, in this order (released strategy). **Needed** means
an offer of the exact Echo and quality that still has missing copies: the
Wishlist's copies minus the copies you have, rolled and locked (with locked
targets, locked copies count only up to those targets). Picks are **very few**
when 6 or fewer remain, or no more than the missing copies. Picks are **few**
when 18 or fewer remain, or the missing copies are at least a third of them.

- All targets complete: Nexus takes an available offer. It can be outside the
  Wishlist.
- No offer is still needed: **Reroll** comes first, when Reroll is allowed, you
  have one and fewer than two offers are frozen.
- A needed offer is shown: Nexus takes it. **Freeze** is used only in some
  cases: picks are very few, at least two copies are still missing, Freeze is
  allowed and charged, and a Banish is available to search further. After a
  Freeze, Nexus takes another needed offer if one is shown. While picks stay
  very few and a Banish is left, it banishes an offer that is not needed.
  Otherwise it takes the frozen offer.
- No offer is needed and Reroll is not possible: when picks are few, Nexus
  **banishes** an offer that is not needed and not frozen. Otherwise, or with no Banish left, it takes an
  available offer, which can be outside the Wishlist.

Nexus does not keep rerolls back for later in a run. These rules are not a
guarantee of any future offer or of a complete build.

Reading the panel: **Needed**, **Target already met**, **Not on Wishlist** and
**Different quality from target** describe the current choice. **Frozen offer**
is a card kept by Freeze; **[Guaranteed offer]** is a server-guaranteed offer.
**EXTRA COPIES**
are rolled copies above exact targets: target 2, current 5 means 3 extras. The
display deletes nothing.

When it is blocked:

- “Waiting for the game to confirm the last Echo action.” — an action was sent
  and has no confirmed result yet. Do not choose again or reload; wait.
- “Auto waiting” — Auto stays ON and holds its actions for such a result, or for
  an action the game still shows pending. “Auto rechecking” — it also asks the
  game again for your granted Echoes, at a slow pace and only while that could
  settle the wait; a request is not an answer and nothing is resent. Point at
  the Auto button to see what Auto is doing now and why.
- If the game never answers an Echo selection, or another selection of the same
  Echo makes it impossible to tell which one was granted, Nexus keeps waiting
  until a new run. Turning Auto off and on does not end that wait. A reload ends
  Nexus's tracking of it without learning or cancelling the result. A selection
  the game refused is not sent again until the game offers a choice anew.
- “No Echo choice is showing.” — no choice is on screen now. It does not mean the
  run is finished, and it is not a reason to retry.
- “Auto ON — paused” — Auto stays ON but is not acting; point at the
  **Options** button to see the reason in its Status line.
- “Waiting for current Echo data” — waiting for ownership data, not Sync status.
- Ordinary rolling stays paused during active or unknown Orb offers.

## Wishlists and locked targets

A plan holds up to **79 rolled copies + 6 locked Echo copies** (85 total).
Counts are copies. Each quality is a different target; a lower-quality copy does
not count for a higher-quality target.

- Currently locked Echoes are what you have. Locked Echo targets are what the
  plan wants.
- **Create & assign** saves a new plan and makes it the loadout's target;
  **Create unassigned** saves it without a target. **Save changes** saves an
  existing one and keeps its target; **Save & assign** also makes it the
  target of the Saved Build it was opened for. **Unassign Wishlist** keeps the
  Wishlist.
- If the editor asks, choose the locked targets and click
  **Confirm locked targets & edit** (or **& assign**). Confirming locks nothing.
- A Frozen offer is kept temporarily by the game's Freeze action; it is not a
  locked slot.
- Automatic locked-slot changes need Auto, their separate option, ownership and
  safety checks. Orbs never change locked slots.
- `/nexus currentlocks on|off`: whether future imports without locked markers
  use your matching currently locked Echoes by default.

## Orbs / Lost Memories

Orbs refine rolled Echoes toward the assigned Wishlist, one Orb per replacement.
They cannot create or replace locked slots. Opening the window, **Open Orbs...**
and Help spend nothing.

1. Open `/nexus orbs`, **Orbs** on the panel footer, **Orbs / Lost Memories**
   in the **Options** menu under **More help and windows**, or **Open Orbs...** on the panel (shown with Orb guidance). Check the assigned Wishlist, missing copies and
   the confirmed Orb balance. Loading is never a zero balance.
2. There is no maximum to set. A maximum saved by an earlier version is kept but
   not used.
3. Click **Start**. Nexus uses one Orb at a time on eligible surplus copies and
   also takes a needed Echo from a free draw. Starting leaves ordinary Auto as it
   is. Locked and required copies stay protected.
4. The run continues after each answer the game publishes. It ends when the
   Wishlist goal is met, when no Orb or safe source copy is left, when the game
   does not take a chosen Echo, when the active loadout changes, or when you
   press **Stop**. A spend or pick whose answer Nexus has not seen is not sent
   again. Only a redraw still unanswered after 20 seconds, on the same offer
   with the same cards and Orb count, may be sent once more, and that can
   spend another Orb.

Login, reconnect, new resources or reload never restart spending. If the game
has no Orb service, only Orb mode is unavailable and ordinary rolling still
works. If the Orb service exists but Nexus cannot read its state, ordinary
rolling waits too. The Orb window's **Reference** button
opens this Orb section in `/nexus reference`; its **Help** button opens the
setup guide.

Closing the window does not stop a run. Use Stop in the Orb window, on the main Nexus panel or in the mini panel.

After a run ends, click **Start** to begin a new one.

When it is blocked:

- Stop prevents new submissions; it cannot undo one already sent, and its
  result may still arrive.
- An Orb record left from before a reload is kept as history with its spending
  exposure. It does not hold a new Start; ordinary picks wait only while an Orb
  offer is open or the Orb state is unknown. Relogging, reloading, changing
  builds or pressing controls again does not clear it. Nexus never retries,
  refunds or deletes it. Do not clear saved data.
- The one manual case: after a reload, if that action's offer is still open in
  the game's offer window and matches the saved record, choose in that window.
  Nexus confirms it only from the exact matching result, and only for the Echo
  it proposed (the Orb window names it). An action that ended unobserved cannot
  be confirmed.

## Shared builds, DPS and Sync

1. Click **Explore** on the panel footer, then **Build Library**. The scope
   buttons switch between **All Shared** and **Mine** (your Saved Builds and
   shared listings; not the game's My Builds page).
2. **Require both DPS records** — checked: only builds with both a Training Dummy
   and a Lich King record this client holds. Unchecked: no such requirement;
   other filters still apply. A record is availability, not build quality,
   outside verification or finished Sync. While a change applies, the list says
   **Updating results...**
3. **Copy into Editor** creates a draft; it does not activate or spend.
   **Share Build...** on your own Saved Build asks you to confirm first. It then
   saves its title, description and Echo list as your shared listing on this
   client and queues a short summary for other Nexus users only if your saved
   Sync mode (**Build Library > Actions > Sync mode...**) and the summary's size
   allow; with Sync Off nothing is queued. The summary has no Echo list or
   description. The full listing, with its description and Echo list, can be
   sent in answers to other Nexus users' requests. An answer can go on the
   shared Sync channel, where any Nexus user who receives it may keep a valid
   copy. In Automatic, if your character's best DPS on the Training Dummy
   (a fight of at least 30 seconds) or the Lich King (at least 20 seconds) is
   newly eligible and linked to this listing, Nexus may also send each such
   DPS record with its Echoes, any locked Echoes and your player info (such as
   character name, realm, class and level) without an additional request,
   even if the summary is not queued. A personal best for these exact Echoes
   that is lower than your character's best for that encounter stays on this
   client. Receiving such a DPS record alone can give a player a Record
   Loadout page with its Echoes that they can view and copy. On a loadout you
   have not shared before, a first Training Dummy or Lich King character best
   also stays on this client until both character bests are on the exact same
   loadout or you share that loadout yourself. A loadout is shared only with
   at least 31 ordinary Echo copies; locked copies do not count. Your Sync mode
   and the existing checks still apply. Records and pages already sent are
   not affected. The Manual and
   Off Sync modes refuse these automatic DPS sends. Queued is not sent, and
   receipt by other players is not confirmed. A shared build cannot be
   recalled. Sharing is separate from saving a Wishlist or a Saved Build.

- **Stop Sharing** removes the listing on this client; removal on other clients
  is not confirmed. Stop Sharing, administrator removal and deleting one of
  your builds under **Mine** are different actions; read each confirmation. Removing a shared
  listing does not delete your server build or Wishlist.
- Names show the player and realm a record states; they are not proof of
  identity. A record whose owner is not established says
  “Owner identity not established.” in its details. Two records can show the
  same name.
- Locked targets on shared builds: players on this version receive them when
  both sides support them. Older versions receive the ordinary targets only; your
  Share status counts those answers. For a build from an older version, Nexus
  treats its locked targets as unknown, not as none; no locked row is shown. A received build is not always ready to
  copy. Sent does not prove that another player stored it.
- Leaderboard tabs: **Training Dummy**, **Lich King**, **Both records** (ranked
  by the highest single result). DPS capture needs Details!.
- **Sync Now** asks for shared data; preparing, sent, receiving and finished are
  different states. Do not flood the sharing network.

## Report a problem

No report/logs or requested details = your support request will be ignored
until provided.

If something goes wrong, do not reload, relog, spend Orbs, reroll or change
builds to recreate it. Do not clear logs or reset saved data.

1. Type `/nexus report` when the problem happens, before any reload. Its
   incidents are kept for this session only.
2. Click **Copy Discord summary**. The text is selected: press Ctrl+C and paste
   it. If it is not selected, click in the text and press Ctrl+A first.
3. Add your exact build (`/nexus update` shows it), what happened versus what you
   expected, and Auto ON or OFF. Send any additional logs requested privately.

Report file (private): click **Prepare private report file** and wait until it says the
report is prepared. WoW writes the file only when you reload, log out or exit.
`/reload` only when no action is active or pending. Then send this file
privately; never post it publicly:

`WTF/Account/<ACCOUNT>/SavedVariables/NexusSupport.lua`

To find it, click **Copy folder path**, press Win+R, Ctrl+V and Enter, and search
for `NexusSupport.lua`. That path, `%LOCALAPPDATA%\ebonhold\WTF\Account`, is the
launcher's; for a manual install open `WTF\Account` in the game folder.

It is not the `NexusSupport.lua` inside the addon folder. Both Nexus and
NexusSupport must be installed and enabled.

If reporting fails: if the window says “Not prepared”, or logs are unavailable,
say so and send what you have. Copy Discord summary works without NexusSupport. You are
not asked for logs that a broken reporting feature cannot create. Do not post
full SavedVariables or account details publicly.

## Commands

- `/nexus help` (also `/nexus guide`, `/nexus tutorial`, **Setup / Welcome**
  in the Options menu, **Help: Guided setup** in the setup window and
  **Help** in the setup checklist): Guided setup at your current step, also
  during loading. Opening it changes nothing. While an Auto warning waits for
  its answer, Guided setup does not open and says why. Nothing else opens and
  nothing is queued: answering the warning does not open it. Open it again
  yourself afterwards. The Reference stays a separate choice
  (`/nexus reference`).
- `/nexus reference` (also **Reference (full manual)** in the Options menu
  under **More help and windows**, and
  **Reference** in the setup window and the setup checklist): the in-game
  Help reference pages, also during loading.
- `/nexus report`: start here for support. Its **View diagnostic logs** button
  opens the advanced log viewer after start-up.
- `/nexus editor`: Wishlist Editor.
- `/nexus orbs`: Orb window; does not spend.
- `/nexus panel`: show or hide the panel. Hiding does not turn Nexus off. To
  turn Nexus off, only when no action is active or pending: log out to
  character selection, click **AddOns**, untick Nexus, and log in again.
- `/nexus loading`: startup progress (a percentage is for the current step only).
- `/nexus status`, `/nexus update`, `/nexus sync`, `/nexus log errors`,
  `/nexus perf` (timing, not DPS), `/nexus prototype` (build details).

**Prepare paged log export** (in the advanced log viewer: **View diagnostic
logs** on the `/nexus report` page, or `/nexus log`) builds pages: **Select this
page**, then copy pages in order. Send them privately, never in public. Advanced commands (flags,
undemote, anchor, restore, err) are troubleshooting tools, not generic fixes.

Update notices come from release information shipped in this package (the
**Options** button then shows **!**). Another player's client can report a newer test
build; Nexus shows that only as an UNVERIFIED hint. No notice does not mean your
build is the latest. Nexus never downloads or installs anything.

## Change or contribute to Nexus

Do not edit the installed files or share a modified ZIP, by hand or with an AI
assistant; an update replaces those files. Changes are made in the official
repository, https://github.com/Viscerals/Better-Nexus, and proposed there as a
pull request. Start with its current
[CONTRIBUTING.md](https://github.com/Viscerals/Better-Nexus/blob/main/CONTRIBUTING.md).
If you use an AI assistant, have it read
[AGENTS.md](https://github.com/Viscerals/Better-Nexus/blob/main/AGENTS.md)
first. The license terms are in
[LICENSE.md](https://github.com/Viscerals/Better-Nexus/blob/main/LICENSE.md).

## Status and limits

This is an experimental prerelease. Offline tests use synthetic game services;
they are not native WoW verification. Native Orb behavior, native timing,
full peer convergence and older data recovery are not established. Stop for
unexpected actions, persistent uncertainty, errors or severe stalls, and
report them as above. Detailed history is in the source archive under `docs`.
