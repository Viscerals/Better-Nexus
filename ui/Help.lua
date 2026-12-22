-- Reopenable read-only reference pages: the optional full manual (/nexus
-- reference, the coach's Reference topics and each window's Reference
-- button). /nexus help, /nexus tutorial and each window's Help button open
-- the guided setup coach instead (design/current "Nexus Setup Alternative";
-- H.OpenHelp). Available before saved data or shared data is ready.
Nexus=Nexus or {}
local H={};Nexus.Help=H
local frame,index= nil,1
-- Called once when Help closes (Close, Escape or a hide), for a window that
-- stepped aside for Help (H.Show's onReturn). A route that opens another
-- window drops it (Leave), so nothing is brought back over that window.
local returnTo=nil
-- Keep the complete Help window above the Orb dialog's 30-33 layer band.
local HELP_LEVEL=40
-- Full visible-UI localization (guide family, help.* keys). Every visible
-- English text of this window is a reviewed catalog meaning looked up through
-- Nexus.Localization when it is shown (never cached here). Without the seam,
-- or for a key it cannot show, the exact English kept beside it is shown:
-- the page's own text (H.Pages[i].text stays the complete English reference)
-- or the English argument. Page ids, topic ids and routes are identities.
local function T(key, english)
    local seam = Nexus.Localization
    if type(seam) ~= "table" or type(seam.Text) ~= "function" then return english end
    local text, source = seam.Text(key)
    if source == "unavailable" then return english end
    return text
end
-- args(seam) builds the template's arguments (seam.Count for counts).
local function TF(key, args, english)
    local seam = Nexus.Localization
    if type(seam) ~= "table" or type(seam.Format) ~= "function" or type(seam.Count) ~= "function" then
        return english
    end
    local text, source = seam.Format(key, args(seam))
    if source == "unavailable" then return english end
    return text
end
local pages={
 {id="start",title="Getting started",titleKey="help.title.page_start",text=[[Start here: Setup / Welcome opens Guided setup at the step you left. Click it in this window to begin; that is the first task, and opening it never turns Auto ON. It is also in the Options menu on the Nexus panel (Options > Setup / Welcome), and Help in each Nexus window, /nexus guide, /nexus help and /nexus tutorial open it too. You do not need the rest of this page to start.

Guided setup goes one step at a time: choose or create a Wishlist, choose the Saved Build that should follow it, assign it in the Echo Journal chooser, try a SIMULATED recommendation and decide about Auto. A step is done only after Nexus reads the result back; a skipped, pending or unknown step is not done. Opening, navigating or closing the guide assigns, shares, spends and turns on nothing. It saves only its own place for this character and, when you first close the first-launch guide (Close or Escape), that it was seen, and only when saved data can be written; its steps stay as they are.

Other setup routes, when you want them:
Assign Wishlist... opens the Echo Journal with its Wishlist chooser for the Saved Build the Journal shows; nothing is assigned until you choose a Wishlist there. It is also under Plan on the Nexus panel.
Setup information (read only), in the Options menu, under More help and windows, is the older information-only overview of these routes; it saves nothing and never turns Auto ON.
Setup checklist (also in the Options menu) is listed there as Setup checklist and status, under More help and windows. It shows what Nexus can read now: start-up, the Saved Build Nexus would act on, its assigned Wishlist, Auto, Sync and any Orb run. A step is done only when that is true now; unknown or still loading is never shown as done, and closing the Welcome is not a setup step. Its buttons only open the same windows as here.

Reference for later: the topic list opens any page directly; Reference in a Nexus window opens its own page here.

This is an experimental build. Back up your Nexus folder and WTF with WoW closed before testing. Reading this guide never spends, assigns, activates, or sends a Sync request.

Before you turn Auto ON: With Auto ON, Nexus may replace that active Saved Build with a better finished run; at level 80 after a finished run, that can happen right after you turn Auto ON or change the assignment. Saving edits to the assigned Wishlist can also lead to a replacement without a new run. It treats the slot as a working copy, not a protected archive. Keep Auto OFF if you want it left unchanged. Auto starts OFF each session.

1. Open the Wishlist Editor: click Plan on the Nexus panel, then Wishlist Editor (also in the Options menu under More help and windows), or type /nexus editor. To use a Wishlist code, click Import and paste it. Import opens a draft.
2. Check exact qualities, copy counts and the planned locked Echo targets.
3. Click Create & assign for a new or imported plan. It saves the plan and makes it the target of the loadout shown in the editor. Create unassigned saves the plan without a target. For an existing Wishlist, click Save changes. It keeps the Wishlist's current target.
4. To target another Saved Build: in My Builds, select the intended Saved Build and assign the Wishlist to it (click the Wishlist selector and choose the Wishlist). Assigning only chooses the target; by itself it does not change the Saved Build.
5. Review the recommendations with Auto OFF first. Click Auto OFF only when you accept the warning above; it then shows Auto ON.

What Nexus is for: you choose the Echoes you want (a Wishlist). Nexus counts the exact copies still missing and recommends, or with Auto ON performs, Take, Banish, Reroll and Freeze on each Echo choice to work toward them.

More detail, when you need it:

Saving and loading Saved Builds: in the game's own build window, loading a Saved Build makes it your current loadout. Saving writes your current Echoes into the slot you selected and REPLACES what that slot held. Check the selected slot before you save; Nexus cannot undo a save or bring back the old contents. Nexus never loads a Saved Build for you. Its only save is the automatic save with Auto ON, described above. Creating or importing a Wishlist saves only a plan. Assigning a Wishlist by itself changes no Saved Build.

Words: A Wishlist is a desired plan, not proof that you own its Echoes. Saved Builds are server slots. Active Loadout is the selected server loadout. Nexus treats no future random Echo roll as guaranteed.

Counts: planned copies (the plan), rolled copies this run, the Wishlist's copies in a Saved Build and locked targets are different counts, and Echo families represented counts a family once. Unavailable is not 0, and a plan is not a finished build. Best known: the best shared DPS record this client holds for the exact same Echoes; it is not a complete or server-wide ranking. My Builds is the game's page of your Saved Builds; in Build Library, the Mine scope lists your Saved Builds and shared listings. Options: the Options button on the Nexus panel header opens a short menu: Questions (FAQ), Setup / Welcome, Auto explained, Appearance, settings, notices, the session pause and panel actions. Its More help and windows list opens Reference (the full manual), the setup information and checklist, the support report, Orbs and the Wishlist Editor. Point at Options for the current status.]]},
 {id="wishlists",title="Wishlists and locked targets",titleKey="help.title.page_wishlists",text=[[Before you edit: a plan holds up to 79 rolled copies and 6 locked Echo copies (85 total). Counts are copies, not names or rows. Each quality is a different target; a lower-quality copy does not count for a higher-quality target.

1. Open the Wishlist Editor (/nexus editor). Import opens a draft; nothing is kept until you click Create & assign or Create unassigned (new plan) or Save changes (existing Wishlist).
2. If the editor asks for locked targets, choose them, then click Confirm locked targets & edit (or & assign). You do not need to own the plan already.
3. Create & assign saves a new plan and makes it the target of the loadout shown in the editor; Create unassigned saves it without a target; Save changes saves an existing one and keeps its target. A Wishlist opened for a Saved Build that does not use it also offers Save & assign, which saves it and makes it that Saved Build's Wishlist. In My Builds, the Wishlist selector chooses which Wishlist a Saved Build uses; Unassign Wishlist keeps the Wishlist.

Locked Echoes and targets: Currently locked Echoes are what you actually have. Locked Echo targets are what the plan wants. A Frozen offer is a temporary offered card kept by the game's Freeze action; it is not a locked Echo slot. Opening or confirming targets does not lock/unlock anything. Automatic locked-Echo slot changes require both Automation and their separate option, plus ownership and safety checks.

Imports without locked markers use your matching currently locked Echoes by default if that makes a valid 79+6 split. Existing confirmed plans are unchanged.
/nexus currentlocks off: choose future untagged plans manually.
/nexus currentlocks on: use matching locked targets by default.
Nexus-only locked-role markers should be imported in Nexus, not assumed compatible with every native importer.]]},
 {id="rolling",title="Auto, rolling and saving",titleKey="help.title.page_rolling",text=[[Before you turn Auto ON, read this. Automatic save is separate from Take, Banish, Reroll and Freeze. After a completed run, Auto may replace your active Saved Build with that run and give it the Wishlist's name. Nexus compares the run with the Wishlist assigned to that loadout. It replaces an existing Saved Build only when overall Wishlist progress is higher than the Saved Build's, or equal with cleanup (some extra copies removed, or an even swap of requested copies). Not every run is saved. Assigning by itself changes nothing, but at level 80 after a finished run, turning Auto ON or changing the assigned Wishlist makes Nexus check a finished run it has not saved yet against that Wishlist, so a replacement can follow without a new run; how soon is not promised. Saving edits to the assigned Wishlist can also lead to a replacement without a new run. There is no separate automatic-save switch: Auto OFF stops it.

Better means Wishlist progress, not Orb investment or keeping every individual Echo. Example: a run that loses 1 requested copy but gains 3 other requested copies is +2 overall. It can replace the Saved Build even when the lost Echo is one you value or obtained with Orbs. The save itself spends no Orbs, and it does not mean that Echo was judged worthless. Nexus cannot undo a completed save or bring back that Echo or the Orbs spent on it; Unassign does not restore a Saved Build. Keep Auto OFF if you want the current Saved Build left untouched. Auto starts OFF each session.

What Auto may do: with Auto ON, Nexus acts only within these permissions. Take needed Echoes (autoPick), Banish (autoBanish), Reroll (autoReroll), Freeze (autoFreeze), turning tomes off and on (autoDisable) and the automatic save over the active Saved Build (autoSave) are on by default. Locking Wishlist Echoes into locked slots (autoLockEchoes) is off by default; it is its own option in the Wishlist Editor. Nexus never activates or loads a Saved Build (the saved autoActivate value is not used by any action), and Auto never starts an Orb run. To see each current value, click Options on the Nexus panel, then Automation settings; Reroll and Freeze can be changed there or with the commands below. Turning off Auto-manage Tome Echoes there leaves current Tome settings as they are. The Auto warning lists the same permissions.

Tomes: with Auto ON and the tome permission (autoDisable) on, once the game's tome data is ready Nexus turns off Echo tomes your Wishlist does not use and turns back on tomes it needs, one change about every half second. It never turns off a tome you opted out of. Nexus does not turn tomes back on when you turn Auto OFF, log out or change the Wishlist: it turns back on only tomes a Wishlist needs (or that you opted out of), and only while Auto is ON. The tome list in the Echo Journal shows their state.

1. Click Auto OFF on the Nexus panel to turn Auto ON. Auto is a permission for your enabled automatic actions. Auto OFF does not turn Nexus off, stop build sharing, or hide the panel.
2. Choose actions: Options > Automation settings, or /nexus reroll on|off and /nexus freeze on|off. They change those permissions, not the Auto button. Each one only allows or forbids that action; it does not choose another strategy. When an action is off, Nexus skips that step and uses the next rule below.
3. Watch the panel. It shows what Nexus recommends now; with Auto ON, Nexus performs it.

EXPERIMENTAL STRATEGY (the default in this build). The released strategy stays available as a rollback. On an ordinary Echo choice the experimental strategy keeps every permission, charge, pending-action and Orb rule and changes these steps:
- Two needed offers shown, none held: it can Freeze one so the second is kept. It does not Freeze the extra copy of an Echo when one more copy is all you need.
- Several needed offers: it takes the offer with the most missing copies. A tie goes to the first offer shown.
- No offer needed: when a Reroll is also available, it Banishes before it Rerolls, if Banish is allowed and charged. It Banishes only an offer that is not needed, not frozen, not guaranteed, and whose quality group holds no needed Echo. If none qualifies, it Rerolls as before.
- Only held offers are needed: it takes the held offer instead of searching.
It comes from an offline simulation that assumes equal draw odds for every Echo you can still roll. That assumption is not measured in the game. In the study's 57,600 held-out runs (14,400 per strategy, averaged over 12 model profiles, several of which the live version does not model) it completed 19.3% of Wishlists, against 16.8% for the released strategy; its lead over a simpler protected-Banish strategy was not significant. No gain in your game is promised: it can be better, equal or worse. The live version has no draw-pool data, so among equally safe offers it Banishes the first one shown.
/nexus policy adaptive or /nexus policy released chooses. A change applies at the next safe action boundary and never clears or repeats an action that waits for confirmation. /nexus status shows the strategy in force. When Nexus cannot use the experimental rules for one choice (for example an Echo's quality group is unknown), it uses the released rules for that choice and /nexus status says why.

How the released strategy chooses on an ordinary Echo choice (in this order). Needed means an offer of the exact Echo and quality that still has missing copies: the Wishlist's copies minus the copies you have, rolled and locked (with locked targets, locked copies count only up to those targets). Picks are very few when 6 or fewer remain, or no more than the missing copies. Picks are few when 18 or fewer remain, or the missing copies are at least a third of them.
- All targets complete: Nexus takes an available offer. It can be outside the Wishlist.
- No offer is still needed: Reroll comes first, when Reroll is allowed, you have one and fewer than two offers are frozen.
- A needed offer is shown: Nexus takes it. Freeze is used only in some cases: picks are very few, at least two copies are still missing, Freeze is allowed and charged, and a Banish is available to search further. After a Freeze, Nexus takes another needed offer if one is shown. While picks stay very few and a Banish is left, it banishes an offer that is not needed. Otherwise it takes the frozen offer.
- No offer is needed and Reroll is not possible: when picks are few, Nexus banishes an offer that is not needed and not frozen. Otherwise, or with no Banish left, it takes an available offer, which can be outside the Wishlist.
Nexus does not keep rerolls back for later in a run. These rules are not a guarantee of any future offer or of a complete build.

Reading the panel: Needed, Target already met, Not on Wishlist and Different quality from target describe the current choice. Frozen offer is a card kept by Freeze. Priority numbers in advanced diagnostics are not DPS or percentages. EXTRA COPIES are rolled copies above exact Wishlist targets. Target 2/current 5 means 3 extras. This display deletes nothing. [Guaranteed offer] means the server marks this offer guaranteed. Overlay: [X] meets the requested copy count; [~] some; [ ] none. These symbols are not network or loading states.

When it is blocked: "Waiting for the game to confirm the last Echo action." means an action was sent and has no confirmed result yet. Do not choose again or reload; wait. "Auto waiting" means Auto stays ON and holds its actions for such a result, or for an action the game still shows pending. "Auto rechecking" means it also asks the game again for your granted Echoes, at a slow pace and only while that could settle the wait; a request is not an answer and nothing is resent. The game gives Nexus no receipt for an Echo selection. If the matching grant never appears, or another selection of the same Echo makes it impossible to tell which one was granted, Nexus keeps waiting until a new run. Turning Auto off and on does not end that wait. A reload ends Nexus's tracking of it without learning or cancelling the result. Point at the Auto button to see what Auto is doing now and why. "No Echo choice is showing." means only that no choice is on screen now. It does not mean the run is finished, and it is not a reason to retry. "Auto ON — paused" means Auto stays ON but is not acting; the line below it says why and what helps (the Status line of the Options button's hover has it too). When an Auto click leaves Auto OFF, the same place says why. Waiting for current Echo data means automatic choices wait for ownership confirmation; it is not Sync status. Ordinary rolling stays paused during active or unknown Orb offers.]]},
 {id="sharing",title="Shared builds and DPS",titleKey="help.title.page_sharing",text=[[1. Click Explore on the Nexus panel, then Build Library. Use the + menu to add the Mine filter (your Saved Builds and shared listings; not the game's My Builds page); click that filter to take it off and return to All Shared. If the Build Library is taller than your screen (for example with large text), its content scrolls: use the bar at its right edge, or the mouse wheel over the window outside the build list and the build details, which scroll on their own.
2. Require both DPS records: while this filter is on, only builds with both a Training Dummy and a Lich King record that this client holds are listed. Click it to take it off (the + menu puts it back); that requirement is then off, and other filters still apply. A record shows what this client holds. It is not build quality, outside verification, or finished Sync. While a filter change is applied, the list says Updating results...
3. Copy into Editor creates a draft; it does not activate, spend or share. Your own Share actions need your click: on your own Saved Build, Share Build... at the right asks you to confirm first, and the Share Build form shares when you press its Share Build button. With Sync set to Automatic, an eligible new character best for Training Dummy or Lich King may send without a click: a DPS record with your ordinary and any locked Echoes and player info, plus a separate automatic "Record Loadout" summary without the Echo list. That DPS record carries its Echo list. The DPS record does not need a request or that summary: receivers may create a viewable, copyable page from the record alone. A first best on a loadout you have not shared before waits until both bests are on that loadout or you share it. An oversized summary is refused separately; it does not stop an otherwise admitted DPS record. Manual and Off refuse both automatic sends. Sending is not delivery: Nexus cannot confirm that anyone receives or keeps what it sent. A shared build cannot be recalled: players who receive it keep their copy. Sharing is separate from saving a Wishlist or a server Saved Build.

Removing: Stop Sharing, an administrator removing a shared record, and deleting one of your builds under Mine are different actions. Read each confirmation. Stop Sharing removes the listing here; removal on other clients is not confirmed. Removing a shared listing does not delete your server build or Wishlist.

Names: a name shows the player and realm the record states. It is not proof of identity. When a record's owner is not established, its details say "Owner identity not established." Two different records can show the same name.

Locked targets on shared builds: players on this version receive a build's locked targets when both sides support them. Older versions receive the ordinary targets only; your Share status counts those answers. For a build from an older version, Nexus treats its locked targets as unknown, not as none; no locked row is shown. A received build is not always ready to copy. Sent does not prove that another player stored it.

Leaderboard: Training Dummy, Lich King and Both records tabs. Both records ranks by the highest single result; an average is display-only. DPS capture needs Details! and its supported events.

Sync Now asks for shared builds and records. Preparing, request sent, receiving updates, and finished are distinct. Do not flood the sharing network or send test traffic.

What Sync sends: your saved Sync mode decides. To choose it, click ACTIONS beside Sync Now in the Build Library, then Sync mode..., pick Automatic, Manual or Off, and click Apply. Opening it, Cancel, X, Escape and closing the Build Library change nothing. Apply saves only your choice for this account and sends nothing by itself. After Apply Automatic, normal background Sync can start later, including a pending login request. Without a choice of yours, Sync is Automatic, except where accepted saved settings from another Nexus version (formats 3 to 5) chose Off or Manual; your own choice replaces that. A saved file this version keeps read-only cannot take a choice. The Build Library status and the Sync Now tooltips show your current mode.
- Sync is Automatic: Nexus may send without a click. After login it asks other Nexus users for shared builds and DPS records, and it answers their requests with the shared builds and records this client holds. A Training Dummy result lasting at least 30 seconds, or a Lich King result lasting at least 20 seconds, may send a DPS record when it becomes this character's best for that encounter and passes the existing checks. On a loadout you have not shared before, a first best waits until both encounter bests are on the exact same loadout or you share that loadout. A loadout is sent only with at least 31 ordinary Echo copies; locked copies do not count. Records and pages already sent are not affected. A personal best for another Echo set below that encounter best stays local. The record includes your character name, realm, class, level, ordinary Echoes, any locked Echoes, encounter, DPS, duration and time and, when verified, the linked build ID. It can leave without a request, independently of its separate Record Loadout summary, and receivers may create a viewable, copyable page from the record alone. Each of these leaves only if this client admits it: a record or summary that is too large, fails its checks or finds the send queue full stays here. Refusing the summary does not refuse the separate DPS record. What leaves may still reach no one.
- Sync is Manual: Nexus sends only what you start (Sync Now or Share).
- Sync is Off: Nexus sends nothing. Local records are kept.
In every mode Nexus joins its hidden Sync chat channel and can receive what others send. One exception, described below: Load Community Builds only when I ask. Changing the mode cannot recall anything already sent; work that was waiting follows the new mode when it would be sent.
When a newer best replaces an automatic Record Loadout page, Nexus removes the old page on this client only. It sends no removal, so players who already received the page keep it.

With Load Community Builds only when I ask on, logging in joins no channel and sends nothing. Loading Community Builds turns on the requests that discover other players' builds. Confirming a Share can join the channel and send your listing even while Community Builds are not loaded.

Sync words: queued means waiting to send. Sent means it left this client; receipt is not confirmed. Received means it arrived here. Stored means this client kept it after its checks. A listed build or record is one this client stored; it does not show which other players have it.]]},
 {id="orbs",title="Orbs / Lost Memories",titleKey="help.title.page_orbs",text=[[Before you start: Orb mode refines existing rolled Echoes toward the assigned Wishlist. It uses one Orb per replacement, then waits for the actual offer and the confirmed result. It cannot create, reorder, or replace locked Echo slots, and it stops when rolled targets are complete. Opening the window, Open Orbs... and Help spend nothing.

1. Open /nexus orbs, Orbs on the Nexus panel, Orbs / Lost Memories in the Options menu under More help and windows, or Open Orbs... (shown with Orb guidance). Check the assigned Wishlist, missing rolled copies and the confirmed Orb balance. Loading or unavailable data is not a zero balance.
2. There is no maximum to set. A maximum saved by an earlier version is kept but not used.
3. Click Start. Nexus uses one Orb at a time on eligible surplus copies and also takes a needed Echo from a free draw. Starting leaves ordinary Automation as it is. Locked and required copies stay protected. An Orb record left from before a reload is kept as history; it does not hold a new Start.
4. Watch the run. It continues after each answer the game publishes; actual owned Echoes decide completion. A spend or pick whose answer Nexus has not seen is not sent again. Only a redraw still unanswered after 20 seconds, on the same offer with the same cards and Orb count, may be sent once more, and that can spend another Orb. During a loading screen the run sends nothing. Stop always applies. The run also ends when no Orb is left, when no safe source copy is left, or when the game does not take a chosen Echo. Pending means an Orb was requested and its answer has not been seen yet.

The game's auto-accept and other addons' pickers must be off. If the game has no Orb service, only Orb mode is unavailable and ordinary rolling still works. If the Orb service exists but Nexus cannot read its state, ordinary rolling waits too. Login, reconnect, new resources or reload never restart spending.

Closing the window does not stop a run. Use Stop in the Orb window, on the main Nexus panel or in the mini panel.

After a run ends, click Start to begin a new one.

When it is blocked: Stop prevents new submissions, not one already sent; its result may still arrive. Changing the active loadout ends the run. A run has no Pause or Resume: Stop ends it, and Start begins a new one on the current Wishlist. A Wishlist or assignment changed during a run is used from the run's next step; no review is needed, and nothing is spent for the change itself. During a loading screen, until the world is ready again and briefly after you enter, Nexus submits no new Orb spend or choice to the game. After a loading screen, a run that is still ON waits briefly before its next action. Stop still applies. A run has no Advanced exclusions or Recheck. Locked and required copies stay protected.

Unresolved result: an Orb action from before a reload without a confirmed result is kept as history with its spending exposure. It does not hold a new Start; ordinary picks wait only while an Orb offer is open or the Orb state is unknown. Relogging, reloading, changing builds or pressing controls again do not clear it. Nexus never retries or refunds it, and never deletes the record. Do not clear saved data.

Only one manual case can confirm it: after a reload, if that action's offer is still open in the game's offer window and matches the saved record, choose in that window. Nexus confirms the action only from the exact matching result. If Nexus had proposed an Echo, only that same Echo can be confirmed; the Orb window names it. If the action ended while Nexus could not observe it, it cannot be confirmed.

Reloading: a reload never clears the record, refunds or repeats an Orb, or settles the action by itself. For Orbs, Nexus suggests a reload only in these cases, and its message says which: the game still holds an earlier Orb choice (the Orb window names the Echo to choose after the reload); a game packet Nexus could not accept; or local saved data that could not be read. Otherwise do not reload; follow the Orb window. To report a problem, type /nexus report before any reload. Run history clears on reload or logout, and the saved record is kept.

Continue is no longer offered. A record left from an earlier version is kept unchanged as history and does not hold a new Start. Nexus never deletes that record and sends nothing for it. Its observed spend stays counted once; unknown charge exposure stays unknown without a refund. Two uncorrelated answers do not prove that the server is finished or that no older answer is still on its way. Nexus never continues an earlier run by itself.]]},
 {id="troubleshooting",title="Problems and bug reports",titleKey="help.title.page_troubleshooting",text=[[If something goes wrong: do not reload, relog, spend Orbs, reroll or change builds to recreate it. Do not clear logs or reset saved data.

Report a problem. No report/logs or requested details = your support request will be ignored until provided.
1. Type /nexus report when the problem happens, before any reload. Its incidents are kept for this session only.
2. Click Copy Discord summary. The text is selected: press Ctrl+C and paste it into your report. If it is not selected, click in the text and press Ctrl+A first.
3. Add your exact build (/nexus update shows it), what happened versus what you expected, and Auto ON or OFF. Provide any additional logs requested.

Report file (private): click Prepare private report file and wait until it says the report is prepared. WoW writes the file only when you reload, log out or exit. /reload only when no action is active or pending. Then send this file privately; never post it publicly:
WTF/Account/<ACCOUNT>/SavedVariables/NexusSupport.lua
To find it: click Copy folder path, press Win+R, Ctrl+V and Enter, and search for NexusSupport.lua.
It is not the NexusSupport.lua inside your AddOns folder. Both Nexus and NexusSupport must be installed and enabled.

If reporting fails: if the window says "Not prepared", or logs are unavailable, say so and send what you have. Copy Discord summary works without NexusSupport. You are not asked for logs that a broken reporting feature cannot create.

Loading: the loading panel shows the current step and elapsed time; a percentage is for that step only. /nexus loading reopens it. A gray Explore control means shared views are loading or unavailable; check its tooltip or /nexus loading for the current status.

Turning things off: Hide Nexus Panel (Options) or /nexus panel only hides the panel. Auto OFF only stops automatic actions. Pause Nexus for this session (Options) holds Auto, Orb actions, sharing and DPS recording until Resume Nexus, a reload or a logout; it is kept in memory only, windows, status and the checks on an action already sent stay available, an action already sent may still finish, and it cancels nothing that was sent. None of these turns Nexus off: it stays loaded. To turn Nexus off, only when no action is active or pending: log out to character selection, click AddOns, untick Nexus, and log in again.

Commands:
/nexus help or /nexus tutorial - Guided setup at your current step, also during loading
/nexus guide - Guided setup, one step at a time; opening it changes nothing
/nexus reference - these reference pages, also during loading
/nexus report - start here for support; also opens the diagnostic logs
/nexus editor - edit Wishlists
/nexus orbs - open Orb mode without spending
/nexus panel - show/hide the main panel
/nexus status - concise status
/nexus update - installed build and Releases page
/nexus sync - request shared-build Sync
/nexus log errors - recorded errors
/nexus perf - timing diagnostics (not DPS)
/nexus policy adaptive|released - rolling strategy
/nexus trace - local roll record (copy and send privately)

Local roll record: Nexus records its rolling decisions automatically, on this computer only. It keeps Echo ids, the offers, charges, the action chosen and sent, and the result seen. Owned and locked counts are kept for your Wishlist targets only, not for all your Echoes. It keeps no account, character, realm or Wishlist name, no chat and no credential, and it sends nothing anywhere. At most 256 records are kept in your saved data and the oldest are replaced first; a record says when a part is incomplete or cut short. Recording changes no action; offline it added about 0.1 ms per board. It is not proof of the game's draw odds. To send it, use /nexus report and Prepare private report file (the file then also carries the record), or /nexus trace, which opens the Roll trace tab: copy each page in order. Send either privately, never in public. /nexus trace off or on switches recording; /nexus trace clear deletes the record.

More diagnostics: View diagnostic logs on the /nexus report page opens the advanced log viewer (also /nexus log) after start-up. Prepare paged log export there builds pages: use Select this page and copy pages in order; it does not put every page on the clipboard. Send logs privately, never in public.

Updates: update notices come from release information shipped inside this package; the Options button then reads ! Options. Another player's client can report a newer test build; Nexus shows that only as an UNVERIFIED hint. No notice does not mean your build is the latest. Nexus never downloads or installs.]]},
 {id="faq",title="Questions (FAQ)",titleKey="help.title.page_faq",text=[[What do I do next?
Follow the step the panel shows, or Setup / Welcome (button in this window): it opens the guide at the step you left. Opening it changes nothing.

Which Wishlist is Nexus using?
The Wishlist line on the panel is the assigned Wishlist of your active Saved Build. A Wishlist you only selected, an example, or a Community build marked Preview is not used for rolling until you assign it in the Echo Journal chooser (Assign Wishlist... under Plan on the Nexus panel).

What does Auto do?
Auto OFF: Nexus only recommends and you choose. Auto ON: your enabled actions may Take, Banish, Reroll and Freeze for you, and may save a better finished run over your Saved Build. Every permission and its current value: Options > Auto explained, or the Auto topic.

Does Auto OFF stop Sync?
No. Sync has its own mode (Automatic, Manual or Off) in Sync settings; see the Sharing topic.

Pause, hide or Auto OFF?
Auto OFF stops automatic actions only. Hide Nexus Panel only hides the panel. Pause Nexus for this session (Options) holds Auto, Orb actions, sharing and DPS recording until you choose Resume Nexus, reload or log out. It is kept in memory only. Your windows, status and the checks on an action already sent stay available. An action already sent may still finish: pausing cancels nothing that was sent, Nexus stays loaded, and it does not stop all of its work on your computer. A reload does not decide a result that is still unknown. After Resume Nexus, Auto can continue if it was already on; an Orb run that is still ON continues, and Stop ends it.

Can I make the panel smaller or move it?
Options > Main panel size makes the main panel 50% to 150%; Reset to 100% puts it back. A screen too small for that size shows it smaller until it fits. Other Nexus windows, the Wishlist overlay, the game's own difficulty HUD and your UI scale keep their own size. Hold Shift and drag any part of the panel that is not a button to move it. Release Shift to stop. Options > Reset Panel Position puts it back.

How do I get back to what I was doing?
Close this window (Close or Escape). Reading these pages changed no setting, assignment or Auto.

Why doesn't an Echo I can see count for my Wishlist?
A target is one exact Echo at one exact quality. A lower-quality copy does not count for a higher-quality target; on the panel, an offer at another quality can show Wrong quality. An Echo your Wishlist does not ask for never counts. Only copies you have count, up to the copies the plan asks for; locked copies count only up to its locked targets. Copies above a target are extras. See the Wishlists topic.

Does Auto ON start an Orb run, and is there a maximum?
No. Auto never starts an Orb run. A run starts only when you open Orbs and click Start; starting it leaves ordinary Automation as it is. There is no maximum: Nexus uses one Orb per replacement and stops when your rolled targets are complete, when you press Stop, or when no Orb can be used safely.

Why can't I start an Orb run, or why did it stop early?
Open the Orb window: it shows what is blocked, then what you can do now. An Orb action from before a reload without a confirmed result is kept as history; it does not hold a new Start. A run ends when your rolled targets are complete, when no Orb or safe source is left, when you press Stop, or when the active loadout changes. Orb mode never changes locked Echo slots. A reload does not settle an unknown result. Do not clear saved data. See the Orbs topic.

Can Auto replace a Saved Build that has Echoes I value?
Yes, while Auto is ON. After a finished run, Nexus may save it over your active Saved Build when overall Wishlist progress is higher, or equal with cleanup. It counts Wishlist progress, not Orbs spent, so an Echo you got with Orbs can be lost. At level 80 after a finished run, turning Auto ON or changing the assigned Wishlist can lead to a replacement without a new run. Saving edits to the assigned Wishlist can also lead to a replacement without a new run. Nexus cannot undo a save, and Unassign does not restore a Saved Build. There is no separate automatic-save switch: keep Auto OFF to leave it unchanged.

Does a hidden panel stay hidden after a reload?
Yes. Hide Nexus Panel is saved as your choice, so the panel stays hidden after a reload or login. Type /nexus panel to show it again. If Nexus's saved data is read-only, the choice lasts this session only. Hiding changes no Auto setting.

Why is the Build Library empty?
Check the scope: All Shared, or Mine (your Saved Builds and shared listings). The Current Class Only filter can limit the list to your current class; click it to show all classes. Require both DPS records lists only builds with both a Training Dummy and a Lich King record this client holds; click it to drop that requirement. The + menu puts a filter back. Updating results... means a filter change is still applying, and a gray Explore control means shared views are loading or unavailable (/nexus loading). The list shows only what this client has stored. See the Sharing topic.

Something went wrong. What do I do before a reload?
Do not reload, relog or change builds first. Type /nexus report and click Copy Discord summary. The text is selected: press Ctrl+C (if it is not, click in it and press Ctrl+A first) and paste it into your report; it starts with Nexus support summary. Add your exact build (/nexus update shows it), what happened versus what you expected, and Auto ON or OFF. If reporting fails or says Not prepared, say so and send what you have. Never post the report file in public. See the Problems topic.

Can Nexus pick Echoes while I level without a Wishlist?
Yes, with Auto-pick by rarity, an optional mode. Type /nexus leveling on or /nexus leveling off; /nexus leveling alone shows whether it is ON or OFF. It picks only when no Wishlist is assigned, at levels 2 to 79, with Auto ON and its Take permission allowed. Turning it on does not turn Auto ON. It takes the highest-rarity Echo offered (the first offer on a tie), not a random one. If an offer's rarity is unknown, it waits: pick by hand. It never rerolls, banishes, freezes, spends, saves or uses Orbs, and it makes no new pick at level 80. An assigned Wishlist always uses the normal rules instead.]]},
 {id="about",title="About and advanced details",titleKey="help.title.page_about",text=[[Ordinary rolling and Orb decisions come from EchoWeaver, the rolling engine that Nexus maintains itself. Orb decisions use EchoWeaver's source, target and fallback rules with Nexus's exact-quality, locked-role and confirmation safeguards.

EchoWeaver has no runtime dependency on another addon. Source and reuse notices are in THIRD_PARTY.md. Neither algorithm is claimed mathematically optimal or universally safe without matching client evidence.

This prototype uses a compatible global ChatThrottleLib where available, otherwise its disclosed private compatibility scheduler. That is not complete official-library/native acceptance.

Advanced commands are troubleshooting tools, not generic fixes. Do not experiment with them to clear a loading message. flags reads active safety assumptions; undemote clears recorded temporary assumption disablements; anchor changes the existing Adaptive Power preference; restore restores the prior host auto-accept setting; err displays the latest recorded error. Advanced diagnostics keep raw reason codes and identifiers so support can tell failures apart.

/nexus prototype prints build/reference details. The installed README contains the current player guide.

Known legacy compatibility and incomplete native validation remain disclosed. Offline tests are not native verification. Back up saved data and test voluntarily.]]},
}
H.Pages=pages
-- Each page's text as catalog blocks, in order: {key, separator after it
-- (code-owned line breaks or the space between two parts of one long
-- paragraph), text-slot arguments}. Joined with the English base these
-- blocks give exactly the page's text above (tests/prototype/l10n_ui_guide.lua
-- checks every page). A block holding a "|" command is a template whose
-- slot inserts that command unchanged. Questions (FAQ) keeps its question
-- and answer apart, so the code-owned gold colour stays on the question.
local PAGE_BLOCKS = {
 start = {
  {"help.body.start_first_task", "\n\n"},
  {"help.body.start_guided_steps_1", " "},
  {"help.body.start_guided_steps_2", "\n\n"},
  {"help.body.start_other_routes_1", "\n"},
  {"help.body.start_other_routes_2", "\n\n"},
  {"help.body.start_reference_later", "\n\n"},
  {"help.body.start_experimental_backup", "\n\n"},
  {"help.body.start_before_auto_on", "\n\n"},
  {"help.body.start_setup_steps_1", "\n"},
  {"help.body.start_setup_steps_2", "\n"},
  {"help.body.start_setup_steps_3", "\n\n"},
  {"help.body.start_purpose", "\n\n"},
  {"help.body.start_more_detail", "\n\n"},
  {"help.body.start_saved_builds_1", " "},
  {"help.body.start_saved_builds_2", "\n\n"},
  {"help.body.start_words", "\n\n"},
  {"help.body.start_counts_1", " "},
  {"help.body.start_counts_2", " "},
  {"help.body.start_counts_3", nil},
 },
 wishlists = {
  {"help.body.wishlists_limits", "\n\n"},
  {"help.body.wishlists_editor_steps_1", "\n"},
  {"help.body.wishlists_editor_steps_2", " "},
  {"help.body.wishlists_editor_steps_3", "\n\n"},
  {"help.body.wishlists_locked_targets", "\n\n"},
  {"help.body.wishlists_import_locked", nil},
 },
 rolling = {
  {"help.body.rolling_auto_save_1", " "},
  {"help.body.rolling_auto_save_2", " "},
  {"help.body.rolling_auto_save_3", "\n\n"},
  {"help.body.rolling_better_means_1", " "},
  {"help.body.rolling_better_means_2", "\n\n"},
  {"help.body.rolling_permissions_1", " "},
  {"help.body.rolling_permissions_2", "\n\n"},
  {"help.body.rolling_tomes_1", " "},
  {"help.body.rolling_tomes_2", "\n\n"},
  {"help.body.rolling_turn_on_steps_1", "\n"},
  {"help.body.rolling_turn_on_steps_2", "\n\n", {reroll_command = "/nexus reroll on|off", freeze_command = "/nexus freeze on|off"}},
  {"help.body.rolling_experimental_strategy_1", "\n"},
  {"help.body.rolling_experimental_strategy_2", "\n"},
  {"help.body.rolling_experimental_strategy_3", "\n"},
  {"help.body.rolling_experimental_strategy_4", " "},
  {"help.body.rolling_experimental_strategy_5", "\n"},
  {"help.body.rolling_experimental_strategy_6", "\n\n"},
  {"help.body.rolling_released_strategy_1", " "},
  {"help.body.rolling_released_strategy_2", "\n"},
  {"help.body.rolling_released_strategy_3", "\n"},
  {"help.body.rolling_released_strategy_4", "\n\n"},
  {"help.body.rolling_reading_panel_1", " "},
  {"help.body.rolling_reading_panel_2", "\n\n"},
  {"help.body.rolling_blocked_1", " "},
  {"help.body.rolling_blocked_2", " "},
  {"help.body.rolling_blocked_3", " "},
  {"help.body.rolling_blocked_4", nil},
 },
 sharing = {
  {"help.body.sharing_library_steps_1", "\n"},
  {"help.body.sharing_library_steps_2", "\n"},
  {"help.body.sharing_library_steps_3", " "},
  {"help.body.sharing_library_steps_4", " "},
  {"help.body.sharing_library_steps_5", "\n\n"},
  {"help.body.sharing_removing", "\n\n"},
  {"help.body.sharing_names", "\n\n"},
  {"help.body.sharing_locked_targets", "\n\n"},
  {"help.body.sharing_leaderboard", "\n\n"},
  {"help.body.sharing_sync_now", "\n\n"},
  {"help.body.sharing_sync_sends_1", " "},
  {"help.body.sharing_sync_sends_2", "\n"},
  {"help.body.sharing_sync_sends_3", " "},
  {"help.body.sharing_sync_sends_4", " "},
  {"help.body.sharing_sync_sends_5", "\n"},
  {"help.body.sharing_sync_sends_6", "\n\n"},
  {"help.body.sharing_sync_on_request", "\n\n"},
  {"help.body.sharing_sync_words", nil},
 },
 orbs = {
  {"help.body.orbs_before_start", "\n\n"},
  {"help.body.orbs_run_steps_1", "\n"},
  {"help.body.orbs_run_steps_2", "\n"},
  {"help.body.orbs_run_steps_3", " "},
  {"help.body.orbs_run_steps_4", "\n"},
  {"help.body.orbs_run_steps_5", " "},
  {"help.body.orbs_run_steps_6", "\n\n"},
  {"help.body.orbs_requirements", "\n\n"},
  {"help.body.orbs_closing", "\n\n"},
  {"help.body.orbs_after_run", "\n\n"},
  {"help.body.orbs_blocked_1", " "},
  {"help.body.orbs_blocked_2", " "},
  {"help.body.orbs_blocked_3", " "},
  {"help.body.orbs_blocked_4", " "},
  {"help.body.orbs_blocked_5", " "},
  {"help.body.orbs_blocked_6", "\n\n"},
  {"help.body.orbs_unresolved_1", " "},
  {"help.body.orbs_unresolved_2", "\n\n"},
  {"help.body.orbs_manual_confirm", "\n\n"},
  {"help.body.orbs_reloading_1", " "},
  {"help.body.orbs_reloading_2", "\n\n"},
  {"help.body.orbs_continue_exit_1", " "},
  {"help.body.orbs_continue_exit_2", " "},
  {"help.body.orbs_continue_exit_3", " "},
  {"help.body.orbs_continue_exit_4", nil},
 },
 troubleshooting = {
  {"help.body.troubleshooting_first", "\n\n"},
  {"help.body.troubleshooting_report_steps_1", "\n"},
  {"help.body.troubleshooting_report_steps_2", "\n\n"},
  {"help.body.troubleshooting_report_file", "\n\n"},
  {"help.body.troubleshooting_reporting_fails", "\n\n"},
  {"help.body.troubleshooting_loading", "\n\n"},
  {"help.body.troubleshooting_turning_off_1", " "},
  {"help.body.troubleshooting_turning_off_2", "\n\n"},
  {"help.body.troubleshooting_commands_1", "\n"},
  {"help.body.troubleshooting_commands_2", "\n\n", {policy_command = "/nexus policy adaptive|released"}},
  {"help.body.troubleshooting_roll_record_1", " "},
  {"help.body.troubleshooting_roll_record_2", " "},
  {"help.body.troubleshooting_roll_record_3", "\n\n"},
  {"help.body.troubleshooting_diagnostics", "\n\n"},
  {"help.body.troubleshooting_updates", nil},
 },
 about = {
  {"help.body.about_engine", "\n\n"},
  {"help.body.about_dependency", "\n\n"},
  {"help.body.about_throttle", "\n\n"},
  {"help.body.about_advanced_commands_1", " "},
  {"help.body.about_advanced_commands_2", "\n\n"},
  {"help.body.about_prototype_command", "\n\n"},
  {"help.body.about_compatibility", nil},
 },
 faq = {
  {"help.label.faq_next_question", "\n"},
  {"help.body.faq_next_answer", "\n\n"},
  {"help.label.faq_which_wishlist_question", "\n"},
  {"help.body.faq_which_wishlist_answer", "\n\n"},
  {"help.label.faq_auto_question", "\n"},
  {"help.body.faq_auto_answer", "\n\n"},
  {"help.label.faq_auto_off_sync_question", "\n"},
  {"help.body.faq_auto_off_sync_answer", "\n\n"},
  {"help.label.faq_pause_hide_question", "\n"},
  {"help.body.faq_pause_hide_answer_1", " "},
  {"help.body.faq_pause_hide_answer_2", "\n\n"},
  {"help.label.faq_panel_size_question", "\n"},
  {"help.body.faq_panel_size_answer", "\n\n"},
  {"help.label.faq_get_back_question", "\n"},
  {"help.body.faq_get_back_answer", "\n\n"},
  -- v33 C: the eight accepted FAQ groups (FAQ_DRAFT r3), after the original
  -- seven; the last answer ends the page.
  {"help.label.faq_echo_not_counted_question", "\n"},
  {"help.body.faq_echo_not_counted_answer", "\n\n"},
  {"help.label.faq_orb_start_maximum_question", "\n"},
  {"help.body.faq_orb_start_maximum_answer", "\n\n"},
  {"help.label.faq_orb_blocked_question", "\n"},
  {"help.body.faq_orb_blocked_answer", "\n\n"},
  {"help.label.faq_auto_replace_build_question", "\n"},
  {"help.body.faq_auto_replace_build_answer", "\n\n"},
  {"help.label.faq_hidden_panel_reload_question", "\n"},
  {"help.body.faq_hidden_panel_reload_answer", "\n\n"},
  {"help.label.faq_library_empty_question", "\n"},
  {"help.body.faq_library_empty_answer", "\n\n"},
  {"help.label.faq_before_reload_question", "\n"},
  {"help.body.faq_before_reload_answer", "\n\n"},
  {"help.label.faq_random_roll_leveling_question", "\n"},
  {"help.body.faq_random_roll_leveling_answer", nil},
 },
}
H.PageBlocks=PAGE_BLOCKS
-- The shown text of a page: its blocks in the active language, or its whole
-- English text when the seam is absent or a block cannot be shown.
local function PageText(p)
    local blocks=PAGE_BLOCKS[p.id]
    local seam=Nexus.Localization
    if not blocks or type(seam)~="table" or type(seam.Text)~="function" or type(seam.Format)~="function" then
        return p.text
    end
    local out={}
    for _,b in ipairs(blocks) do
        local text,source
        if b[3] then text,source=seam.Format(b[1],b[3]) else text,source=seam.Text(b[1]) end
        if source=="unavailable" then return p.text end
        out[#out+1]=text
        if b[2] then out[#out+1]=b[2] end
    end
    return table.concat(out)
end
H.PageText=PageText
local function PageTitle(p) return T(p.titleKey,p.title) end
-- A question/answer page's text (groups apart by a blank line, the first
-- line of each the question) with every question in the heading gold
-- (|cffffd100, the panel's heading colour) and one more blank line between
-- groups. Answers keep the body's own colour. Display only.
function H.FormatQuestions(text)
    local out={}
    for block in (tostring(text or "").."\n\n"):gmatch("(.-)\n\n") do
        if block~="" then
            local q,a=block:match("^([^\n]*)\n(.*)$")
            if q then out[#out+1]="|cffffd100"..q.."|r\n"..a
            else out[#out+1]="|cffffd100"..block.."|r" end
        end
    end
    return table.concat(out,"\n\n\n")
end
-- A reference page's text as shown (v23, owner-approved readability like
-- Questions): the page's own localized title as a heading in the heading gold
-- (|cffffd100), a blank line, then the page's complete text in the body's own
-- white font. A catalog block can hold no "|", so every "|" in a page comes
-- from a code-owned command argument (as "/nexus policy adaptive|released");
-- it is written "||" here so the client shows it as typed instead of reading
-- "|r" as a colour reset. Display only: H.PageText stays the raw text.
function H.FormatReference(title, text)
    local body=(tostring(text or ""):gsub("|","||"))
    local head=(tostring(title or ""):gsub("|","||"))
    if head=="" then return body end
    return "|cffffd100"..head.."|r\n\n"..body
end
-- A page's shown text without the Auto page's live lines: its blocks, as
-- H.FormatQuestions or H.FormatReference shows them. The Localization seam
-- answers the same text for a key for as long as its active language stands
-- (core/Localization.lua: the base and the packs are copied at load, the
-- active language is set once a session), so a page is resolved and formatted
-- once and kept while the seam and its active language are the ones it was
-- resolved with. Opening a page again then resolves none of its blocks again
-- (a translated block is checked byte by byte on every lookup). A language
-- set after the window was first shown resolves every page anew. H.PageText
-- is unchanged: it reads the seam on every call.
local shownPages={pages={}}
local function PageDocument(p)
    local seam=Nexus.Localization
    local language=type(seam)=="table" and type(seam.ActiveLanguage)=="function" and (seam.ActiveLanguage()) or nil
    if shownPages.seam~=seam or shownPages.language~=language then
        shownPages={seam=seam,language=language,pages={}}
    end
    local text=shownPages.pages[p.id]
    if not text then
        text=PageText(p)
        -- Questions (FAQ), owner-approved readability (issue #169): each
        -- group's first line is its question, drawn in the Nexus heading gold;
        -- the answer keeps the white body font, and the groups are one more
        -- blank line apart. The wording is unchanged. Every other page opens
        -- with its own title in the same gold (v23, H.FormatReference); its
        -- complete text and every command are unchanged.
        if p.id=="faq" then text=H.FormatQuestions(text)
        else text=H.FormatReference(PageTitle(p),text) end
        shownPages.pages[p.id]=text
    end
    return text
end
-- Each topic as it opens (menu design A, the approved short Reference): a few
-- lines and, for a topic with a screen, one Open action to that screen
-- (H.OpenTopic). Questions opens as five short answers: its lines are a
-- question, its answer, the next question and so on. The page's complete text
-- (pages above: every permission, command and recovery step) stays on the
-- same page under Show details. Opening a screen assigns, spends, sends and
-- turns on nothing.
local topics={
 start={title="Getting started",titleKey="help.heading.topic_start",open="Open Setup guide",openKey="help.button.topic_start",route=function() return H.OpenGuide() end,
  lineKeys={"help.body.topic_start_1","help.body.topic_start_2"},lines={
  "Choose a Wishlist, assign it to a Saved Build, then read your first recommendation.",
  "Opening the setup guide changes nothing."}},
 wishlists={title="Wishlists",titleKey="help.heading.topic_wishlists",open="Open Wishlist Editor",openKey="help.button.topic_wishlists",route=function() return H.OpenEditor() end,
  lineKeys={"help.body.topic_wishlists_1","help.body.topic_wishlists_2"},lines={
  "A Wishlist holds up to 79 rolled Echoes and 6 locked Echoes. Use Create & assign to link it to a Saved Build.",
  "If the Saved Build is empty, save the Wishlist unassigned and link it later."}},
 rolling={title="Auto",titleKey="help.heading.topic_rolling",open="Open Automation settings",openKey="help.button.topic_rolling",route=function() return H.OpenSettings("automation") end,
  lineKeys={"help.body.topic_rolling_1","help.body.topic_rolling_2"},lines={
  "Auto starts off each session. Turn it on from the Nexus panel.",
  "Auto can overwrite your active Saved Build. That can't be undone. Auto never starts an Orb run."}},
 sharing={title="Sync",titleKey="help.heading.topic_sharing",open="Open Sync settings",openKey="help.button.topic_sharing",route=function() return H.OpenSettings("sync") end,
  lineKeys={"help.body.topic_sharing_1","help.body.topic_sharing_2"},lines={
  "Automatic can send requests, replies, and eligible DPS records with their Echoes. Manual sends only what you start. Off sends nothing.",
  "Sharing can't be undone on another player's copy."}},
 orbs={title="Orbs",titleKey="help.heading.topic_orbs",open="Open Orbs / Lost Memories",openKey="help.button.topic_orbs",route=function() return H.OpenOrbs() end,
  lineKeys={"help.body.topic_orbs_stop","help.body.topic_orbs_2"},lines={
  "Press Stop to end a run. Closing the window doesn't stop it.",
  "Start spends Orbs until the Wishlist is complete, the run can't continue, or you press Stop. Redraws can cost extra Orbs."}},
 troubleshooting={title="Support",titleKey="help.heading.topic_troubleshooting",open="Open Support report",openKey="help.button.topic_troubleshooting",route=function() return H.OpenSupport() end,
  lineKeys={"help.body.topic_troubleshooting_1","help.body.topic_troubleshooting_2"},lines={
  "Type /nexus report before reloading, then choose Copy Discord summary.",
  "Send report files privately."}},
 faq={title="Questions",titleKey="help.heading.topic_faq",questions=true,
  lineKeys={"help.label.short_faq_next_question","help.body.short_faq_next_answer",
   "help.label.short_faq_assign_question","help.body.short_faq_assign_answer",
   "help.label.short_faq_auto_off_question","help.body.short_faq_auto_off_answer",
   "help.label.short_faq_sends_question","help.body.short_faq_sends_answer",
   "help.label.short_faq_orb_start_question","help.body.short_faq_orb_start_answer"},lines={
  "What do I do next?",
  "Set up Nexus if you haven't yet: the guide takes you through choosing a Wishlist and the Saved Build that follows it. Otherwise, follow the step the Nexus panel shows.",
  "How do I assign a Wishlist to a Saved Build?",
  "Save the Wishlist, then choose the Saved Build it should follow. A Saved Build that holds no Echoes cannot be assigned yet.",
  "Why is Auto OFF?",
  "Auto starts OFF each session. Turn it on from the Nexus panel.",
  "What does Nexus send to other players?",
  "Sync on Automatic (not Auto): login requests, replies, and best DPS with its Echoes. A first best on a previously unshared loadout stays local until both bests are on it or you share it. Off sends nothing. With Load Community Builds only when I ask on, no requests before loading.",
  "Why can't I start an Orb run?",
  "Assign a Wishlist to the active Saved Build. You'll also need an Orb and a spare Echo that can be replaced."}},
 about={installed=true,title="About",titleKey="help.heading.topic_about",open="Open Support report",openKey="help.button.topic_troubleshooting",route=function() return H.OpenSupport() end,
  lineKeys={"help.body.topic_about_1","help.body.topic_about_2"},lines={
  "Your installed Nexus version and build:",
  "For a problem, start with /nexus report. View diagnostic logs there shows what Nexus recorded; opening it changes nothing."}},
}
H.Topics=topics
-- Short labels of the topic list's entries, by page id.
local TAB_LABELS={start="Start",wishlists="Wishlists",rolling="Auto",sharing="Sharing & Sync",orbs="Orbs",
 troubleshooting="Problems & reports",faq="FAQ",about="About"}
local TAB_KEYS={start="help.tab.start",wishlists="help.tab.wishlists",rolling="help.tab.rolling",
 sharing="help.tab.sharing",orbs="help.tab.orbs",troubleshooting="help.tab.troubleshooting",
 about="help.tab.about",faq="help.tab.faq"}
-- About's own line: the exact installed build, channel and label, as /nexus
-- update words it (Updates.Status reads only). Without it, the version.
local function InstalledLine()
    local updates=Nexus.Updates
    if updates and type(updates.Status)=="function" then
        local ok,status=pcall(updates.Status)
        if ok and type(status)=="table" and type(status.installedLine)=="string" then return status.installedLine end
    end
    return "Nexus "..tostring(Nexus.VERSION)
end
-- A topic as it opens: its lines as paragraphs, or its questions in the
-- heading gold (H.FormatQuestions). A "|" is written "||" as in
-- H.FormatReference.
local function ShortArticle(p)
    local t=topics[p.id]
    local shown={}
    for i,line in ipairs(t.lines) do shown[i]=(T(t.lineKeys[i],line):gsub("|","||")) end
    if t.questions then
        local groups={}
        for i=1,#shown,2 do groups[#groups+1]=shown[i].."\n"..shown[i+1] end
        return H.FormatQuestions(table.concat(groups,"\n\n"))
    end
    if t.installed then shown[1]=shown[1].."\n"..(InstalledLine():gsub("|","||")) end
    return table.concat(shown,"\n\n")
end
-- v28 r3 (native test.163033, one English session: H.PageText gave the Orbs
-- page as 8452 bytes and its formatted text as 8486 before SetText, but the
-- one body FontString stored 8189, so the tail and its final sentence were
-- lost at or after FontString:SetText; no general client byte limit is
-- claimed). The shown document is placed, unchanged, in a fixed pool of
-- FontStrings under the one scroll child (frame.parts; frame.body is part 1),
-- stacked in reading order. A page is split at its own line breaks (r4: a
-- line longer than PART_BUDGET also after a space or a whole token), so no
-- UTF-8 sequence, escaped pipe or colour code is cut (a colour still open at
-- a split is closed and reopened, display only), and
-- the parts joined with line breaks are the document. Nothing is shortened,
-- dropped or reworded, and no catalog or validation bound changes.
-- PART_BUDGET: the most bytes a part takes, 2 x the Localization template
-- result limit (MAX_TEMPLATE_RESULT_BYTES 2048), so the largest single block
-- result fits one part even with every '|' escaped; below the storage observed
-- natively (no general limit is claimed). r4: a single line longer than the
-- budget is cut into pieces within it (SplitLine), never stored whole.
local PART_BUDGET=4096
-- r4: the Auto page's "Auto right now" addition (refresh below): Help's heading
-- (one Localization text, at most MAX_TEXT_BYTES) and Panel.AutoDetailLines,
-- which returns at most 21 lines: its own 5 (ui/Panel.lua 9794-9800), the 14
-- of Readout.AutomationScopeLines at most (ui/Readout.lua 663-722: Auto,
-- paused-because, intro, ten permissions, read-only), then at most 2 (session
-- pause, unknown pause, or AutoNowLine, 9817-9833). Each line is one
-- Localization text or template result (at most MAX_TEMPLATE_RESULT_BYTES)
-- with at most a two-byte "- " prefix. Without the seam the addition fails
-- inside its pcall and is not shown.
local AUTO_NOW_MAX_LINES=21
local function AutoNowBound()
    local L=Nexus.Localization
    local resultMax=type(L)=="table" and tonumber(L.MAX_TEMPLATE_RESULT_BYTES) or nil
    local textMax=type(L)=="table" and tonumber(L.MAX_TEXT_BYTES) or nil
    if not (resultMax and textMax) then return 0 end
    return textMax+3+AUTO_NOW_MAX_LINES*(resultMax+3)
end
-- An upper bound of a page's shown bytes from the existing contracts
-- (core/Localization.lua): a plain block at most MAX_BLOCK_BYTES, a template
-- block at most MAX_TEMPLATE_RESULT_BYTES (x2 for escaped pipes), 16 bytes a
-- block for separators and FAQ/heading markup, and the title (at most
-- MAX_TEXT_BYTES, escaped) with its heading markup; or the English page text
-- with every '|' escaped, whichever is larger; plus the Auto page's addition.
local function DocumentBound(p)
    local L=Nexus.Localization
    local blockMax=type(L)=="table" and tonumber(L.MAX_BLOCK_BYTES) or nil
    local resultMax=type(L)=="table" and tonumber(L.MAX_TEMPLATE_RESULT_BYTES) or nil
    local textMax=type(L)=="table" and tonumber(L.MAX_TEXT_BYTES) or 0
    local bound=2*#p.text
    local blocks=PAGE_BLOCKS[p.id]
    if blocks and blockMax and resultMax then
        local sum=0
        for _,b in ipairs(blocks) do sum=sum+(b[3] and 2*resultMax or blockMax)+16 end
        if sum>bound then bound=sum end
    end
    bound=bound+2*math.max(#p.title,textMax)+14
    -- The short article before it: a block a line, and About's installed line.
    bound=bound+#topics[p.id].lines*(2*(blockMax or 1024)+16)+2*(resultMax or 0)
    if p.id=="rolling" then bound=bound+AutoNowBound() end
    return bound
end
-- Parts the pool needs for the largest page: packing keeps any two
-- neighbouring parts above PART_BUDGET together, so at most
-- 2 x ceil(bound / PART_BUDGET) + 1, and one more for the short article's own
-- last part. Made once, when the window is made.
local function DocumentPoolSize()
    local most=0
    for _,p in ipairs(pages) do most=math.max(most,DocumentBound(p)) end
    return 2*math.ceil(most/PART_BUDGET)+2
end
-- The colour code still open at the end of a part's text, or nil ('||' is a
-- shown pipe, never a code).
local function OpenColour(s)
    local open,i=nil,1
    while true do
        local a=s:find("|",i,true)
        if not a then return open end
        local c=s:sub(a+1,a+1)
        if c=="|" then i=a+2
        elseif c=="c" and s:sub(a+2,a+9):match("^%x%x%x%x%x%x%x%x$") then open=s:sub(a,a+9);i=a+10
        elseif c=="r" then open=nil;i=a+2
        else i=a+1 end
    end
end
-- r4: a line longer than the budget as pieces of at most budget bytes, cut
-- after the last space within it, else after the last whole token: never
-- inside a UTF-8 sequence, an escaped '||', a '|r' or a '|c' colour code.
-- The pieces concatenated are the line. (No current contract line comes
-- near: the longest paragraph bound is six blocks, 6149 bytes, and the
-- current English paragraphs are about 2,000 bytes or less.)
local function SplitLine(line,budget)
    local pieces={}
    while #line>budget do
        local i,lastSafe,lastSpace=1,0,0
        while i<=#line do
            local c=line:byte(i)
            local step=1
            if c==124 then
                local n=line:sub(i+1,i+1)
                if n=="|" or n=="r" then step=2
                elseif n=="c" and line:sub(i+2,i+9):match("^%x%x%x%x%x%x%x%x$") then step=10 end
            elseif c>=240 then step=4
            elseif c>=224 then step=3
            elseif c>=192 then step=2 end
            if i+step-1>budget then break end
            i=i+step;lastSafe=i-1
            if c==32 then lastSpace=lastSafe end
        end
        local cut=lastSpace>0 and lastSpace or lastSafe
        if cut<1 then cut=budget end
        pieces[#pieces+1]=line:sub(1,cut);line=line:sub(cut+1)
    end
    pieces[#pieces+1]=line
    return pieces
end
-- The document as parts, in order, each at most budget bytes (plus a colour
-- close/reopen at a split). Whole lines are packed; an over-budget line's
-- pieces each start a part. table.concat(parts,"\n") is the text, except that
-- a line cut into pieces has a part boundary instead of no break. r4: there is
-- no part limit here, so nothing is ever merged into an over-long last part.
local function SplitDocument(text,budget)
    local parts,cur,len={},{},0
    local function flush() parts[#parts+1]=table.concat(cur,"\n");cur,len={},0 end
    local function add(line)
        local more=(#cur>0 and 1 or 0)+#line
        if #cur>0 and len+more>budget then flush();more=#line end
        cur[#cur+1]=line;len=len+more
    end
    for line in (tostring(text or "").."\n"):gmatch("(.-)\n") do
        if #line<=budget then add(line)
        else
            for k,piece in ipairs(SplitLine(line,budget)) do
                if k>1 then flush() end
                add(piece)
            end
        end
    end
    flush()
    for i=1,#parts-1 do
        local open=OpenColour(parts[i])
        if open then parts[i]=parts[i].."|r";parts[i+1]=open..parts[i+1] end
    end
    return parts
end
-- Part i stands under the part before it, `gap` lower (the Show details row
-- between the short article and the details). The pool may end before part i.
local function PlacePart(i,gap)
    local fs=frame.parts[i]
    if not fs then return end
    fs:ClearAllPoints();fs:SetPoint("TOPLEFT",frame.parts[i-1],"BOTTOMLEFT",0,gap)
end
-- One document part: like the body, under the content frame, standing under
-- the part before it, hidden until used.
local function NewPart(i)
    local fs=frame.content:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    frame.parts[i]=fs;PlacePart(i,0)
    fs:SetWidth(585);fs:SetJustifyH("LEFT");fs:SetJustifyV("TOP");fs:SetWordWrap(true)
    fs:Hide()
    -- A Russian session's face (LayoutMetrics.ApplySessionFace).
    if Nexus.LayoutMetrics and Nexus.LayoutMetrics.ApplySessionFace then Nexus.LayoutMetrics.ApplySessionFace(fs) end
    return fs
end
-- v29 document height (native test.163034-8b3a5409: HG allocated/native
-- 1480/727, 1600/775, 640/290; blank views inside the page and at its
-- bottom). A part keeps the conservative text model only until the client's
-- own wrapped height is known: refresh() sets each shown part to the larger
-- of its first reading and the model (nothing is clipped while that first
-- reading may not be wrapped yet), then one bounded settle pass on the
-- window's next frames re-reads each part. A reading that is valid and the
-- same on two consecutive frames becomes the part's height, plus PART_PAD. A
-- part without one keeps the model (no method, an error, no number, NaN, not
-- above 0, infinite, or fewer rows than its own line breaks). The pass ends
-- after SETTLE_FRAMES frames at most, then lays the document out once and
-- removes itself; a page change or hiding the window cancels it. The
-- document is the parts, the Show details row (DETAILS_ROW) and DOCUMENT_PAD,
-- and at least the viewport; the scroll offset is kept within the new range.
-- The text is never changed.
local PART_PAD,DOCUMENT_PAD,SETTLE_FRAMES,DETAILS_ROW=2,24,10,40
local function TextModel()
    local metrics=Nexus.LayoutMetrics
    if metrics and metrics.TextRows and metrics.ConservativeText then
        local scale=metrics.RuntimeMetrics and metrics.RuntimeMetrics() or 1
        local _,line=metrics.ConservativeText(scale)
        return metrics,scale,line
    end
end
-- A part's wrapped height as a finite number above 0, else nil.
local function ReadHeight(fs)
    local ok,v=pcall(fs.GetStringHeight,fs)
    v=ok and tonumber(v) or nil
    if not v or v~=v or v<=0 or v==math.huge then return nil end
    return v
end
-- The reading is a wrapped height: at least one short row per stored line.
local function Wrapped(v,breaks,line)
    return v and v>=(breaks+1)*math.max(1,(line or 17)*0.4) and v or nil
end
-- The scroll child for parts of that total height: the parts plus
-- DOCUMENT_PAD, at least the viewport, the scroll offset within the range.
local function FitContent(total)
    local view=tonumber(frame.scroll:GetHeight()) or 0
    local height=math.max(view,total+DOCUMENT_PAD)
    frame.content:SetHeight(height)
    local at=tonumber(frame.scroll:GetVerticalScroll()) or 0
    local range=math.max(0,height-view)
    if at>range then frame.scroll:SetVerticalScroll(range) end
end
local function PlaceDocument(heights,count)
    local total=DETAILS_ROW
    for i=1,count do frame.parts[i]:SetHeight(heights[i]);total=total+heights[i] end
    FitContent(total)
    return total
end
local SettleStep
local function StopSettle()
    local s=frame and frame.settle
    if not s then return end
    frame.settle=nil
    if frame:GetScript("OnUpdate")==SettleStep then frame:SetScript("OnUpdate",s.prior) end
end
SettleStep=function(self,elapsed)
    local s=frame.settle
    if s and s.prior then s.prior(self,elapsed) end
    if not s or frame.settle~=s then return end
    s.frames=s.frames+1
    local pending=0
    for i=1,s.count do
        if not s.done[i] then
            local v=Wrapped(ReadHeight(frame.parts[i]),s.breaks[i],s.line)
            if v and s.last[i] and math.abs(v-s.last[i])<0.5 then
                s.done[i]=true;s.heights[i]=math.ceil(v)+PART_PAD
            else
                s.last[i]=v;pending=pending+1
            end
        end
    end
    if pending==0 or s.frames>=SETTLE_FRAMES then
        local total=PlaceDocument(s.heights,s.count)
        -- Every part settled: the document keeps this layout, with what it
        -- was measured under (KeepLayout). A pass that ran out of frames
        -- keeps none.
        if pending==0 then
            s.drawing.total=total
            s.document.settled=s.drawing
        end
        StopSettle()
    end
end
-- What the shown parts' wrapped heights follow besides their text and their
-- fixed width (NewPart), as the client reports it now: each part's font
-- (file, size, flags), the scale they are drawn at, and the display size
-- changes so far (ensure: another pixel size, which no part reports).
local function Drawing(count)
    local drawing={scale=frame.content:GetEffectiveScale(),display=frame.displaySizes}
    for i=1,count do drawing[i]={frame.parts[i]:GetFont()} end
    return drawing
end
-- Lays out the shown parts of `document` now (each at least its text model)
-- and starts the settle pass for them.
local function LayoutDocument(document)
    StopSettle()
    document.settled=nil
    local shownParts=document.count
    local metrics,scale,line=TextModel()
    local s={count=shownParts,heights={},last={},done={},breaks={},line=line,frames=0,
        document=document,drawing=Drawing(shownParts)}
    for i=1,shownParts do
        local fs=frame.parts[i]
        fs:SetHeight(0)
        local text=fs:GetText() or ""
        local _,breaks=text:gsub("\n","")
        s.breaks[i]=breaks
        -- This first reading only raises the provisional height; agreement
        -- is taken from two later frames, after the client has drawn the text.
        local v=ReadHeight(fs)
        local model=metrics and metrics.TextRows(text,tonumber(fs:GetWidth()) or 585,scale)*line or (breaks+1)*17
        s.heights[i]=math.ceil(math.max(v or 0,model))
    end
    PlaceDocument(s.heights,shownParts)
    if shownParts>0 then
        s.prior=frame:GetScript("OnUpdate")
        frame.settle=s
        frame:SetScript("OnUpdate",SettleStep)
    end
end
-- A document the parts still hold (refresh) keeps the heights it settled at
-- while what it was measured under still stands (Drawing, taken when its
-- measuring began): the same text at the same width, each part's font, the
-- scale and the display size. No part is then given a height or measured
-- again and no settle pass starts. These are compared, not a height read: a
-- part's reading inside the height it has cannot show that its text has come
-- to need more room (LayoutMetrics.WrapHeight and Overflows measure at height
-- 0 for that reason). A document that has not settled, or any difference, is
-- laid out again exactly as a new one.
local function KeepLayout(document)
    local settled=document.settled
    if not settled or frame.content:GetEffectiveScale()~=settled.scale
        or frame.displaySizes~=settled.display then return false end
    for i=1,document.count do
        local file,size,flags=frame.parts[i]:GetFont()
        local face=settled[i]
        if file~=face[1] or size~=face[2] or flags~=face[3] then return false end
    end
    FitContent(settled.total)
    return true
end
-- Menu design A ("Topic list"): the topic list is the one way to change page.
-- It stands at the left for the whole height (frame.tabs; the open page's
-- entry carries the Theme's selected mark and stays the disabled one), under
-- the one guide entry, Setup / Welcome, and the Reference label. The reading
-- column at its right holds the route note, the topic's heading, its one Open
-- action on the row under it, and the scrolling text down to the window's
-- bottom edge: the short article, Show details under it, and after that click
-- the page's complete text in the same place. Deep links (H.Show(id)) are
-- unchanged.
-- The list is as wide as its widest label needs when the window is made
-- (LIST_WIDTH at least, LIST_WIDTH_MAX at most), so a longer language keeps
-- each label inside its entry; the reading column (frame.readLeft) and the
-- window's right edge follow that width.
local WINDOW_HEIGHT=540
local LIST_LEFT,LIST_WIDTH,LIST_WIDTH_MAX,LIST_GAP=20,150,210,15
local GUIDE_TOP,LIST_RULE,GROUP_TOP,LIST_TOP,LIST_STEP=-62,-91,-98,-115,24
local READ_WIDTH,READ_MARGIN,NOTE_TOP=615,25,-44
local TOPIC_TOP,ACTION_TOP,REFERENCE_BOTTOM=-62,-90,-520
local function layoutTopic(p)
    local t=topics[p.id]
    frame.topicTitle:SetText(T(t.titleKey,t.title))
    -- A topic with a screen shows its one action; a topic without one shows
    -- no action row, and the text starts under the heading.
    local bottom=TOPIC_TOP-30
    if t.route then
        frame.topicOpen:SetText(T(t.openKey,t.open))
        local metrics=Nexus.LayoutMetrics
        if metrics and metrics.FitButtonWidth then metrics.FitButtonWidth(frame.topicOpen,150,300)
        else frame.topicOpen:SetWidth(200) end
        -- The action stands after its label, which is as wide as its words
        -- in the language of this render.
        frame.inGame:SetText(T("help.label.in_game","In the game"))
        local label=math.min(240,math.ceil(tonumber(frame.inGame:GetStringWidth()) or 0)+2)
        frame.inGame:SetSize(label,13)
        frame.topicOpen:ClearAllPoints()
        frame.topicOpen:SetPoint("TOPLEFT",frame,"TOPLEFT",frame.readLeft+8+label+8,ACTION_TOP)
        frame.inGame:Show();frame.topicOpen:Show()
        bottom=ACTION_TOP-30
    else
        frame.inGame:Hide();frame.topicOpen:Hide()
    end
    frame.topicFill:SetSize(READ_WIDTH,TOPIC_TOP-bottom)
    local top=bottom-8
    frame.scroll:ClearAllPoints();frame.scroll:SetPoint("TOPLEFT",frame,"TOPLEFT",frame.readLeft,top)
    frame.scroll:SetSize(595,top-REFERENCE_BOTTOM)
end
-- The window can be built, and opened, before the session's language is
-- set (an early /nexus reference during start-up; native QA of test.9131 and
-- test.9132, Russian, without ElvUI: every later open showed the Orbs page in
-- the client's Latin face). It takes the session face (LayoutMetrics
-- .ApplySessionFace) once per face: when it is built, and on each page
-- render (an open or a topic list entry) before the parts are filled and
-- measured; a render after the face was given only compares. Nothing is read
-- or changed in any other language. Parts made later take it where they are
-- made (NewPart).
local function FaceOnce()
    local metrics=Nexus.LayoutMetrics
    local face=metrics and metrics.SessionFace and metrics.SessionFace() or nil
    if frame and face and frame._nexusFaced~=face and metrics.ApplySessionFace then
        frame._nexusFaced=face
        metrics.ApplySessionFace(frame)
    end
end
-- The page's complete text as Show details gives it (PageDocument: resolved
-- and formatted once a session language). Issue #169: the Auto page ends with
-- what Auto may do now (Panel.AutoDetailLines, from the last committed model
-- and saved settings); those lines are read on every render. Reading it
-- changes nothing.
local function Details(p)
    local text=PageDocument(p)
    local panel=Nexus.Panel
    if p.id=="rolling" and panel and type(panel.AutoDetailLines)=="function" then
        local ok,lines=pcall(panel.AutoDetailLines)
        if ok and type(lines)=="table" and #lines>0 then
            text=text.."\n\n"..T("help.heading.auto_now","Auto right now (read when this page opened):").."\n"
                ..table.concat(lines,"\n")
        end
    end
    return text
end
local function refresh()
    FaceOnce()
    -- The manual is named Reference everywhere (Help is the guided coach).
    local p=pages[index]
    frame.title:SetText(TF("help.title.window",function() return {page=PageTitle(p)} end,"Nexus Reference - "..p.title))
    local short=ShortArticle(p)
    local details=frame.detailsOpen and Details(p) or nil
    -- v28 r3: the document goes into the part pool (see SplitDocument): the
    -- short article's parts, then the details' parts when they are shown, with
    -- the Show details row between them. Unused parts are emptied and hidden,
    -- so a shorter page leaves no text.
    -- r4: a document within the contracts never needs more parts than the
    -- pool made in ensure(). One that does (outside the known contracts)
    -- still reaches whole FontStrings: the pool grows to what it needs, once,
    -- and is reused (bounded by that document; recorded in
    -- frame.documentBeyondContract), instead of anything being cut or merged.
    -- The document the parts already hold (the window opened again on the
    -- page it still shows, with the same "Auto right now" lines) is not split
    -- and given to them again. For any other document, the parts it uses get
    -- its text, and of the rest only those the earlier document used are
    -- emptied and hidden: no other part has held text since it was made.
    local document=frame.document
    if not (document and document.short==short and document.details==details) then
        local docParts=SplitDocument(short,PART_BUDGET)
        local shortCount=#docParts
        if details then
            for _,s in ipairs(SplitDocument(details,PART_BUDGET)) do docParts[#docParts+1]=s end
        end
        if #docParts>#frame.parts then
            frame.documentBeyondContract=#docParts
            for i=#frame.parts+1,#docParts do NewPart(i) end
        end
        for i,s in ipairs(docParts) do
            local fs=frame.parts[i]
            fs:SetText(s);fs:Show()
        end
        for i=#docParts+1,document and document.count or 0 do
            local fs=frame.parts[i]
            fs:SetText("");fs:Hide()
        end
        -- The row stands under the short article's last part, and the part
        -- after it starts under the row.
        local after=shortCount+1
        if document and document.shortCount+1~=after then PlacePart(document.shortCount+1,0) end
        PlacePart(after,-DETAILS_ROW)
        frame.details:ClearAllPoints();frame.details:SetPoint("TOPLEFT",frame.parts[shortCount],"BOTTOMLEFT",0,-10)
        document={short=short,details=details,count=#docParts,shortCount=shortCount}
        frame.document=document
    end
    frame.page:SetText(TF("help.label.page_position",function(seam)
        return {page=seam.Count(index),total=seam.Count(#pages)} end,"Page "..index.." / "..#pages))
    frame.details:SetText(frame.detailsOpen and T("help.button.details_hide","Hide details")
        or T("help.button.details_show","Show details"))
    local metrics=Nexus.LayoutMetrics
    if metrics and metrics.FitButtonWidth then metrics.FitButtonWidth(frame.details,120,300) end
    layoutTopic(p)
    -- The open page's list entry is the disabled one and carries the selected
    -- mark (item 11; Theme repaints it with the palette); a page change
    -- clears an earlier route note.
    local theme=Nexus.Theme
    for i,t in ipairs(frame.tabs or {}) do
        if i==index then t:Disable() else t:Enable() end
        if theme and theme.SetSelected then theme.SetSelected(t,i==index) end
    end
    if frame.note and frame.noteIndex~=index then frame.note:SetText("");frame.noteIndex=nil end
    -- v29: the shown parts' heights (LayoutDocument above): the text model
    -- until the client's wrapped heights settle, then those heights. The
    -- document the parts already held keeps its settled heights (KeepLayout).
    if frame.content and not KeepLayout(document) then LayoutDocument(document) end
    -- v26 (native X1): while the game's "Select an Echo" control is shown in
    -- this strata above the Reference, its own frames are laid out over it
    -- (LayoutMetrics.LiftOwned; levels only, read again on each page).
    if frame:IsShown() and metrics and type(metrics.LiftOwned)=="function" then pcall(metrics.LiftOwned,frame) end
end
-- Another topic opens as its short article; the open one keeps its details.
local function turnTo(i)
    if i~=index then index=i;frame.detailsOpen=false end
end
-- The columns, placed once when the window is made, after it took the session
-- face (so a Russian session's labels are measured in the face they are drawn
-- in): the list as wide as its widest label, then the reading column and the
-- window's right edge.
local function layoutColumns()
    local metrics=Nexus.LayoutMetrics
    local function fit(b,minimum,maximum)
        if metrics and metrics.FitButtonWidth then return metrics.FitButtonWidth(b,minimum,maximum) end
        b:SetWidth(minimum);return minimum
    end
    local listWidth=fit(frame.guide,LIST_WIDTH,LIST_WIDTH_MAX)
    for _,t in ipairs(frame.tabs) do listWidth=math.max(listWidth,fit(t,LIST_WIDTH,LIST_WIDTH_MAX)) end
    frame.guide:SetWidth(listWidth)
    for _,t in ipairs(frame.tabs) do t:SetWidth(listWidth) end
    frame.listRule:SetSize(listWidth,1)
    frame.group:SetSize(listWidth-2,13)
    frame.page:SetSize(listWidth,13)
    local readLeft=LIST_LEFT+listWidth+LIST_GAP
    local windowWidth=readLeft+READ_WIDTH+READ_MARGIN
    frame.readLeft=readLeft
    frame:SetSize(windowWidth,WINDOW_HEIGHT)
    frame.columnRule:SetPoint("TOPLEFT",frame,"TOPLEFT",readLeft-8,GUIDE_TOP)
    frame.note:SetPoint("TOPLEFT",frame,"TOPLEFT",readLeft,NOTE_TOP)
    frame.topicFill:SetPoint("TOPLEFT",frame,"TOPLEFT",readLeft,TOPIC_TOP)
    frame.topicTitle:SetPoint("TOPLEFT",frame,"TOPLEFT",readLeft+8,TOPIC_TOP-8)
    frame.topicTitle:SetSize(READ_WIDTH-15,16)
    frame.inGame:SetPoint("TOPLEFT",frame,"TOPLEFT",readLeft+8,ACTION_TOP-5)
    frame.title:SetSize(windowWidth-LIST_LEFT-READ_MARGIN-fit(frame.close,80,160)-12,18)
end
local function ensure()
    if frame then return end
    frame=CreateFrame("Frame","NexusHelpWindow",UIParent);frame:SetPoint("CENTER",UIParent,"CENTER",0,0)
    -- The earlier high-level Help layout rendered its parent at 129 above
    -- children at 128. Keep this band low and every child above its backdrop.
    frame:SetFrameStrata("DIALOG");frame:SetFrameLevel(HELP_LEVEL);frame:EnableMouse(true);frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton");frame:SetScript("OnDragStart",function(self)self:StartMoving()end)
    frame:SetScript("OnDragStop",function(self)self:StopMovingOrSizing()end)
    frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=14,insets={left=4,right=4,top=4,bottom=4}})
    frame:SetBackdropColor(.035,.04,.05,1)
    local function button(label,width,fn)
        local f=CreateFrame("Button",nil,frame,"UIPanelButtonTemplate");f:SetSize(width,22);f:SetText(label)
        f:SetFrameLevel(HELP_LEVEL+2);f:SetScript("OnClick",fn);return f
    end
    -- The guide entry: Setup / Welcome opens or resumes Guided setup
    -- (H.OpenGuide). It only navigates, and when it cannot open it says why in
    -- the note of the reading column.
    frame.guide=button(T("help.button.setup_welcome","Setup / Welcome"),LIST_WIDTH,function()H.OpenGuide()end)
    frame.guide:SetPoint("TOPLEFT",LIST_LEFT,GUIDE_TOP)
    -- The topic list: any page in one click (deep links use H.Show(id)).
    frame.tabs={}
    for i,p in ipairs(pages) do
        local t=button(T(TAB_KEYS[p.id],TAB_LABELS[p.id]),LIST_WIDTH,
            function()turnTo(i);refresh();frame.scroll:SetVerticalScroll(0)end)
        t:SetPoint("TOPLEFT",LIST_LEFT,LIST_TOP-(i-1)*LIST_STEP)
        frame.tabs[i]=t
    end
    -- A line sets the guide entry apart from the pages below it, and another
    -- sets the list apart from the reading column (layoutColumns sizes the
    -- first and places the second).
    local function rule(y,width,height)
        local t=frame:CreateTexture(nil,"ARTWORK");t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetVertexColor(.82,.62,.24,.7);t:SetPoint("TOPLEFT",frame,"TOPLEFT",LIST_LEFT,y);t:SetSize(width,height);return t
    end
    frame.listRule=rule(LIST_RULE,LIST_WIDTH,1)
    -- The open page's position. With the pager gone the list itself marks
    -- the open topic, so "Page 4 / 8" under it counted pages nobody turns:
    -- the readout is kept in step (its text is still read by code and by
    -- the catalog's consumer check) and is not shown.
    frame.page=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    frame.page:SetPoint("TOPLEFT",frame,"TOPLEFT",LIST_LEFT,LIST_TOP-#pages*LIST_STEP-4)
    frame.page:Hide()
    -- The list's own label, between the guide entry's line and the topics.
    frame.group=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    frame.group:SetPoint("TOPLEFT",frame,"TOPLEFT",LIST_LEFT+2,GROUP_TOP);frame.group:SetJustifyH("LEFT")
    frame.group:SetText(T("help.label.reference_group","Reference"))
    frame.columnRule=rule(GUIDE_TOP,1,GUIDE_TOP-REFERENCE_BOTTOM)
    -- Close stands in the title row and leaves the page at its top, as it
    -- did; Escape closes too (UISpecialFrames below).
    frame.close=button(T("help.button.close","Close"),100,function()frame:Hide();frame.scroll:SetVerticalScroll(0)end)
    frame.close:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-READ_MARGIN,-16)
    frame.title=frame:CreateFontString(nil,"OVERLAY","GameFontNormalLarge");frame.title:SetPoint("TOPLEFT",LIST_LEFT,-20)
    frame.title:SetJustifyH("LEFT")
    local scroll=CreateFrame("ScrollFrame","NexusHelpScroll",frame,"UIPanelScrollFrameTemplate")
    -- In the reading column, under the route note, the topic's heading and
    -- its action row (layoutTopic places and sizes it under them).
    scroll:SetFrameLevel(HELP_LEVEL+1);frame.scroll=scroll
    local child=CreateFrame("Frame",nil,scroll);child:SetSize(590,650);scroll:SetScrollChild(child);frame.content=child
    child:SetPoint("TOPLEFT",scroll,"TOPLEFT",0,0);child:SetFrameLevel(HELP_LEVEL+2)
    frame.body=child:CreateFontString(nil,"OVERLAY","GameFontHighlight");frame.body:SetPoint("TOPLEFT",0,0)
    frame.body:SetWidth(585);frame.body:SetJustifyH("LEFT");frame.body:SetJustifyV("TOP");frame.body:SetWordWrap(true)
    -- v28 r3: the document part pool, made once (frame.body is part 1); each
    -- further part is like the body and stands under the one before it.
    frame.parts={frame.body}
    for i=2,DocumentPoolSize() do NewPart(i) end
    frame.note=frame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    frame.note:SetSize(READ_WIDTH,13);frame.note:SetJustifyH("LEFT");frame.note:SetText("")
    -- The open topic's heading and, on the row under it, its one Open action
    -- (H.OpenTopic) after the In the game label, made once; layoutColumns
    -- places them and layoutTopic fills them.
    frame.topicFill=frame:CreateTexture(nil,"BORDER");frame.topicFill:SetTexture("Interface\\Buttons\\WHITE8X8")
    frame.topicFill:SetVertexColor(.09,.1,.14,.85)
    frame.topicTitle=frame:CreateFontString(nil,"OVERLAY","GameFontNormal");frame.topicTitle:SetJustifyH("LEFT")
    frame.inGame=frame:CreateFontString(nil,"OVERLAY","GameFontDisableSmall");frame.inGame:SetJustifyH("LEFT")
    frame.topicOpen=button("",200,function() H.OpenTopic(pages[index].id) end)
    -- Show details / Hide details, in the text under the short article
    -- (refresh places it): the page's complete text opens and closes in
    -- place, and the view stays where it is.
    frame.details=CreateFrame("Button",nil,child,"UIPanelButtonTemplate");frame.details:SetSize(140,20)
    frame.details:SetFrameLevel(HELP_LEVEL+2)
    frame.details:SetScript("OnClick",function() frame.detailsOpen=not frame.detailsOpen;refresh() end)
    -- Register the completed window once, including its owned navigation
    -- controls. Palette changes then repaint the same frame through Theme.
    if Nexus.Theme and Nexus.Theme.StyleWindow then Nexus.Theme.StyleWindow(frame,0.94) end
    if Nexus.Theme and Nexus.Theme.StyleTree then Nexus.Theme.StyleTree(frame) end
    -- This window, its topic list (the open page's entry is the disabled one)
    -- and its buttons are drawn in the client's own font objects: a Russian
    -- session draws them in the bundled face instead (FaceOnce).
    FaceOnce()
    layoutColumns()
    frame:HookScript("OnHide",function()
        -- v29: a hidden Reference does no pending height work.
        StopSettle()
        -- v26: a lifted Reference takes its own default levels back first.
        local metrics=Nexus.LayoutMetrics
        if metrics and type(metrics.RestoreOwned)=="function" then pcall(metrics.RestoreOwned,frame) end
        local back=returnTo;returnTo=nil
        if back then pcall(back) end
    end)
    -- A display size change (another resolution or window mode) draws the text
    -- at another pixel size: a layout measured before it is not kept
    -- (Drawing, KeepLayout); the next open or page measures again.
    frame.displaySizes=0
    frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    frame:SetScript("OnEvent",function() frame.displaySizes=frame.displaySizes+1 end)
    frame:Hide();UISpecialFrames=UISpecialFrames or {};UISpecialFrames[#UISpecialFrames+1]="NexusHelpWindow"
end
-- onReturn (optional): see returnTo above. Without it a pending return stays.
function H.Show(id,onReturn)
    ensure();if id then for i,p in ipairs(pages) do if p.id==id then turnTo(i) end end end
    if type(onReturn)=="function" then returnTo=onReturn end
    frame:Show();refresh();return frame
end
-- A row that promises a topic's full details (the panel's "Auto explained
-- (full details)" and "What Auto may do (Reference)...") opens the topic with
-- them shown; Hide details closes them as usual.
function H.ShowDetails(id)
    ensure();for i,p in ipairs(pages) do if p.id==id then turnTo(i) end end
    frame.detailsOpen=true
    frame:Show();refresh();return frame
end
function H.Hide()if frame then frame:Hide()end end

-- Setup routes of the Help window. While local start-up is not ready, the
-- routes that need it say so and open nothing; Help itself stays available
-- during loading. No route assigns, spends, sends or turns Auto ON.
local function LocalToolsReady()
    if type(Nexus.StartupStatus)~="function" then return false end
    local ok,s=pcall(Nexus.StartupStatus)
    return ok and type(s)=="table" and s.coreReady==true
end
-- The reason is also returned, so a caller window can show it itself.
local function Refuse(text)
    if frame and frame.note then frame.note:SetText("|cffffd200"..text.."|r");frame.noteIndex=index end
    print("|cffffd200Nexus:|r "..text)
    return false, text
end
-- A route that opened its window takes Help's place (see returnTo).
local function Leave()
    returnTo=nil
    if frame then frame:Hide() end
end
-- The informational replay (QuickStart.ShowSetup): a secondary route kept for
-- its existing callers. The Reference window's own Setup / Welcome button
-- opens Guided setup (H.OpenGuide).
function H.OpenSetup()
    local quick=Nexus.QuickStart
    if not (quick and type(quick.ShowSetup)=="function") then
        return Refuse(T("help.error.setup_unavailable_yet","Setup / Welcome is not available yet."))
    end
    local shown,why=quick.ShowSetup()
    if not shown then
        return Refuse(why=="warning-open"
            and T("help.error.setup_warning_open","Setup / Welcome did not open. Answer the open warning (Yes or No), then open it again.")
            or T("help.error.setup_unavailable_now","Setup / Welcome is not available right now."))
    end
    Leave()
    return true
end
-- Assign Wishlist...: the Echo Journal with its Wishlist chooser
-- (JournalTab.OpenBuilds(true)). Help closes first; the Wishlist editor too,
-- since the Journal is kept hidden while it is shown.
function H.OpenAssignment()
    if not LocalToolsReady() then
        return Refuse(T("help.error.assign_after_startup","Assign Wishlist opens after start-up finishes (see the loading panel). Nothing was opened or assigned."))
    end
    local journal=Nexus.JournalTab
    if not (journal and type(journal.OpenBuilds)=="function") then
        return Refuse(T("help.error.journal_route_unavailable","The Echo Journal route is not available. Nothing was assigned."))
    end
    if type(journal.CanOpenBuilds)=="function" and not journal.CanOpenBuilds() then
        return Refuse(T("help.error.progression_button_missing","The game's Character Progression button was not found. Nothing was opened or assigned."))
    end
    -- Use the same guarded route as the panel. A visible Plan may hold an
    -- unsaved draft or an open Save confirmation; Help must not hide it and
    -- bypass the workspace suspension check before opening the game page.
    local panel=Nexus.Panel
    if not (panel and type(panel.OpenAssignment)=="function") then
        return Refuse(T("help.error.assignment_route_unavailable","The guarded assignment route is not available. Nothing was opened or assigned."))
    end
    if panel.OpenAssignment()==false then return false end
    Leave()
    return true
end
-- Setup checklist: the read-only checklist and status (QuickStart). It reads
-- current facts only and is available during loading, where it says what is
-- not known yet.
function H.OpenChecklist()
    local quick=Nexus.QuickStart
    if not (quick and type(quick.ShowChecklist)=="function") then
        return Refuse(T("help.error.checklist_unavailable","The setup checklist is not available."))
    end
    Leave()
    quick.ShowChecklist()
    return true
end
-- Guided setup: the step-by-step coach (ui/GuidedSetup.lua), Help's primary
-- Setup / Welcome. It does not open over a warning that waits for its answer
-- and says so; nothing is queued, so it opens only when asked again. Opening
-- it changes nothing.
function H.OpenGuide()
    local ui=Nexus.GuidedSetupUI
    if not (ui and type(ui.Show)=="function") then
        return Refuse(T("help.error.guide_unavailable","Guided setup is not available."))
    end
    local shown,why=ui.Show()
    if not shown then
        return Refuse(why=="warning-open"
            and T("help.error.guide_warning_open","Guided setup did not open. Answer the open warning, then open Guided setup again.")
            or T("help.error.guide_unavailable_now","Guided setup is not available right now."))
    end
    Leave()
    return true
end
-- A Nexus window's own Help button (native QA test.163008; design/current
-- "Nexus Setup Alternative": Help opens the coach, the manual is Reference on
-- request). Help is the guided setup coach at its current step (H.OpenGuide).
-- When the coach cannot open (an Auto warning waits for its answer) it has
-- said why in chat, and nothing else opens: the manual is Reference, the
-- player's own separate choice, never a substitute for Help. The calling
-- window then stays as it is (its draft, popup or confirmation included), so
-- the player can answer the warning and press Help again. `leave` (optional)
-- hides the calling window, for a window whose layer is above the coach; it
-- runs only once the coach opened (and is told so). Opening the coach
-- assigns, saves, sends, spends and changes Auto nothing. Returns true when
-- the coach opened, else false and the reason.
function H.OpenHelp(page,leave)
    local opened,why=H.OpenGuide()
    if opened~=true then return false,why end
    if type(leave)=="function" then leave(true) end
    return true
end
-- A window's Reference button: the manual at that window's own page. `leave`
-- as for H.OpenHelp, run first, as the earlier contextual Help did.
function H.OpenReference(page,leave)
    if type(leave)=="function" then leave() end
    return H.Show(page)
end
-- Wishlist Editor: the editor as /nexus editor opens it.
function H.OpenEditor()
    if not LocalToolsReady() then
        return Refuse(T("help.error.editor_after_startup","The Wishlist Editor opens after start-up finishes (see the loading panel). Nothing was opened."))
    end
    local editor=Nexus.WishlistEditor
    if not (editor and type(editor.Show)=="function") then
        return Refuse(T("help.error.editor_unavailable","The Wishlist Editor is not available."))
    end
    -- Help can sit on top of an already-open Plan. Re-running Show() there
    -- starts a fresh editor session and discards unsaved Echo edits; simply
    -- reveal the existing frame instead.
    local plan=_G.NexusEditorFrame
    if plan and plan.IsShown and plan:IsShown() then
        Leave()
        return true
    end
    local opened=editor.Show()
    local editorFrame=_G.NexusEditorFrame
    if opened==false or not (editorFrame and editorFrame.IsShown and editorFrame:IsShown()) then
        return Refuse(T("help.error.editor_did_not_open","The Wishlist Editor did not open. Help remains here; try again after start-up finishes."))
    end
    Leave()
    return true
end
-- A topic's one Open action (topics above): the real screen for that topic,
-- through the same guarded route as elsewhere.
function H.OpenTopic(id)
    local t=topics[id]
    if not (t and type(t.route)=="function") then
        return Refuse(T("help.error.topic_no_screen","This topic has no screen to open. Nothing was opened."))
    end
    return t.route()
end
-- Automation or Sync settings (ui/SettingsWindow.lua): opening it changes no
-- preference; each change there is its own existing, guarded control.
function H.OpenSettings(section)
    -- One whole sentence per section and outcome (the section name is part
    -- of each translated sentence, never joined to it here).
    local sync=section=="sync"
    local label=sync and "Sync settings" or "Automation settings"
    if not LocalToolsReady() then
        return Refuse(T(sync and "help.error.sync_settings_after_startup" or "help.error.automation_settings_after_startup",
            label.." open after start-up finishes (see the loading panel). Nothing was opened or changed."))
    end
    local settings=Nexus.SettingsWindow
    if not (settings and type(settings.Show)=="function") then
        return Refuse(T(sync and "help.error.sync_settings_unavailable" or "help.error.automation_settings_unavailable",
            label.." are not available. Nothing was opened or changed."))
    end
    if settings.Show(section)==false then
        return Refuse(T(sync and "help.error.sync_settings_did_not_open" or "help.error.automation_settings_did_not_open",
            label.." did not open. Nothing was changed."))
    end
    Leave()
    return true
end
-- The Orb window, as /nexus orbs opens it (also during loading). Opening it
-- spends nothing and starts no run.
function H.OpenOrbs()
    local orb=Nexus.OrbPanel
    if not (orb and type(orb.Show)=="function") then
        return Refuse(T("help.error.orbs_unavailable","The Orb window is not available. Nothing was spent."))
    end
    if orb.Show()==false then return Refuse(T("help.error.orbs_did_not_open","The Orb window did not open. Nothing was spent.")) end
    Leave()
    return true
end
-- The support page, as /nexus report opens it (also during loading). It only
-- reads until you choose Copy Discord summary or Prepare private report file there.
function H.OpenSupport()
    local ui=Nexus.SupportReportUI
    if not (ui and type(ui.Show)=="function") then
        return Refuse(T("help.error.support_unavailable","The support report is not available. Type /nexus report."))
    end
    if ui.Show()==false then return Refuse(T("help.error.support_did_not_open","The support report did not open. Type /nexus report.")) end
    Leave()
    return true
end
-- The Log viewer, as /nexus log opens it after start-up: the Support report
-- page's View diagnostic logs button uses this route and its refusals.
function H.OpenLogs()
    if not LocalToolsReady() then
        return Refuse(T("help.error.logs_after_startup","The Log viewer opens after start-up finishes (see the loading panel). Nothing was opened."))
    end
    local logs=Nexus.LogViewer
    if not (logs and type(logs.Show)=="function") then return Refuse(T("help.error.logs_unavailable","The Log viewer is not available.")) end
    if logs.Show()==false then return Refuse(T("help.error.logs_did_not_open","The Log viewer did not open.")) end
    Leave()
    return true
end
