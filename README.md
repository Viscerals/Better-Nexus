<p align="center">
  <img src="docs/assets/readme-banner.webp" alt="Better Nexus - metallic gold lettering in a silver frame with an icy inset and violet crystal crest." width="100%">
</p>

<p align="center">
  <strong>Plan your Echoes. Shape your build.</strong>
</p>

<p align="center">
  <strong>Project Ebonhold · WoW 3.3.5a</strong>
</p>

<p align="center">
  <a href="https://github.com/Viscerals/Better-Nexus/releases"><img src="https://img.shields.io/github/v/release/Viscerals/Better-Nexus?sort=date&amp;label=Release&amp;color=8b5cf6&amp;labelColor=151821&amp;style=flat-square" alt="Latest public release"></a>
  <a href="https://github.com/Viscerals/Better-Nexus/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://img.shields.io/github/actions/workflow/status/Viscerals/Better-Nexus/ci.yml?branch=main&amp;label=CI&amp;labelColor=151821&amp;logo=github&amp;logoColor=c4b5fd&amp;style=flat-square" alt="CI status on main"></a>
  <a href="LICENSE.md"><img src="https://img.shields.io/badge/License-Source--Available-8b5cf6?labelColor=151821&amp;style=flat-square" alt="License: Source-Available"></a>
  <a href="https://viscerals.github.io/Better-Nexus/"><img src="https://img.shields.io/badge/WoW-3.3.5a-4f86c6?labelColor=151821&amp;style=flat-square" alt="WoW: 3.3.5a"></a>
</p>

<p align="center">
  <a href="https://github.com/Viscerals/Better-Nexus/releases"><img src="https://img.shields.io/badge/Downloads_%26_release_notes-8b5cf6?style=for-the-badge&amp;logo=github&amp;logoColor=white" alt="Downloads &amp; release notes"></a>
  <a href="https://viscerals.github.io/Better-Nexus/"><img src="https://img.shields.io/badge/Documentation-4f86c6?style=for-the-badge&amp;logo=readthedocs&amp;logoColor=white" alt="Documentation"></a>
  <a href="https://github.com/Viscerals/Better-Nexus/issues/new/choose"><img src="https://img.shields.io/badge/Report_a_problem-8b5cf6?style=for-the-badge&amp;logo=github&amp;logoColor=white" alt="Report a problem"></a>
  <a href="https://ko-fi.com/valentineb"><img src="https://img.shields.io/badge/Support_on_Ko--fi-8b5cf6?style=for-the-badge&amp;logo=kofi&amp;logoColor=white" alt="Support on Ko-fi"></a>
</p>

**Better Nexus** helps Project Ebonhold players plan Echo Wishlists, make rolling decisions, browse shared builds, and compare recorded DPS. It is a community-maintained continuation of the original Nexus addon, with upstream attribution preserved.

Set the qualities and copies you want, assign your Wishlist to a Saved Build, and review recommendations before enabling the automatic actions you choose. The installed addon keeps the name **Nexus** and its existing SavedVariables for compatibility with your setup.

## Download & status

Download the **latest release** from the **[Releases](https://github.com/Viscerals/Better-Nexus/releases)** page. A stable release has a plain version: its tag is `v<version>` and its package, under Assets, is **`Better-Nexus-<version>.zip`** (for 1.20.1: `v1.20.1` and `Better-Nexus-1.20.1.zip`). `SHA256SUMS.txt` is available beside it. Entries tagged `v<version>-test.<number>` are public test builds, not stable releases.

**Coming from a test build such as test.99094?** Nexus does not announce the stable release in the game, so download it yourself. Check the [release notes](https://github.com/Viscerals/Better-Nexus/releases) for the limitations of the version you use. The `main` branch is the maintained development line and may differ from a published package; a source checkout is not a player release. Download the packaged ZIP rather than GitHub's automatic source archives.

## Install or update

1. **Close the game.** Back up your existing `Nexus` and `NexusSupport` addon folders, if present, and the client's entire `WTF` folder somewhere outside the game directory. Keep that matching code-and-data backup before every update.
2. Download the packaged ZIP from [Releases](https://github.com/Viscerals/Better-Nexus/releases) and extract it outside the client.
3. In your **Project Ebonhold client's** `Interface\AddOns` directory, replace the old `Nexus` and `NexusSupport` folders with **both folders from the same package**. Replace the addon folders completely so old files do not remain. Keep the names exactly as shipped; do not rename `Nexus` to `Better-Nexus`.
4. **Leave `WTF` and SavedVariables in place.** Preserve `NexusDB`, `WishlistRealizerDB`, and any `NexusSupportDB` report data. Updating addon code does not require deleting or resetting your saved data.
5. Start the game, enable Nexus in the AddOns list, then use **`/nexus help`**. Keep Automation off while checking your existing Wishlists, assignments, and settings. Disable competing Echo pickers before enabling Nexus automation.

The resulting layout should be:

```text
Interface/
└── AddOns/
    ├── Nexus/
    │   └── Nexus.toc
    └── NexusSupport/
        └── NexusSupport.toc
```

Avoid an extra `Nexus\Nexus` nesting level. `NexusSupport` stores prepared support reports and loads when needed; it does not need to appear as an always-loaded gameplay addon.

To roll back, close the game and restore the matching old addon folders **and** their saved-data backup together. A local backup cannot undo server-side actions, spent resources, or builds already shared with other players. Do not roll back during an unresolved Orb offer.

## What you can do

| Area | Tools in the public release |
| --- | --- |
| **Wishlists & Saved Builds** | Create or import plans with exact qualities and copy counts, distinguish rolled copies from permanent-slot targets, and assign a plan to the intended Saved Build. |
| **Rolling** | Review Take, Freeze, Banish, and Reroll recommendations, then choose which automatic actions to permit. The experimental adaptive strategy is the default; the previous strategy remains selectable. |
| **Build Library & sharing** | Browse locally known builds and exchange build records through same-realm Sync. Pending, incomplete, refused, and unavailable results have distinct states. Copy into Editor only makes a draft; sharing your own Saved Build is a separate action that asks you to confirm first. With the default Automatic Sync mode, Nexus may also send without a click: requests for shared builds after login, answers to other users' requests, and eligible character-best DPS records for Training Dummy and Lich King. On a loadout you have not shared before, a first character best stays local until both character bests are on the exact same loadout or you explicitly share that loadout. A loadout is shared only with at least 31 ordinary Echo copies; locked copies do not count. Records and pages already sent are not affected. Those records can leave without a request and include ordinary and any locked Echoes and character info; receivers may create a viewable, copyable "Record Loadout" page from the record alone, even if its separate build summary is refused. Your Sync mode and this client's checks still apply to each send; sending is not receipt, and nothing sent can be recalled. Choose Automatic, Manual or Off under **Build Library > Actions > Sync mode...**; only Apply saves the choice, and it sends nothing by itself. The in-game Help (Sharing page) lists what each mode sends. |
| **DPS & Leaderboards** | Capture and inspect Dummy and Lich King DPS records, browse rankings, and compare the recorded build context. Recorded DPS is evidence of that capture, not a guarantee of future results. |
| **Help & troubleshooting** | Reopen the in-game guide, inspect status, or start at `/nexus report` for a support summary, a private report file and the diagnostic logs. |
| **Orbs / Lost Memories** | An experimental Wishlist refinement workspace with explicit Start and Stop controls and no roll limit to enter. Check the release notes and in-game capability/status messages before use; native resource-spending behavior is not established by offline tests. |

Wishlists, Saved Builds, and your Active Loadout serve different purposes. Start with the in-game guide to understand the workflow and action permissions.

## Documentation & commands

The **[documentation website](https://viscerals.github.io/Better-Nexus/)** covers installation, Wishlists, features, and troubleshooting. Its content may reflect updates beyond your installed build. Use the release notes for the exact package you downloaded and `/nexus reference` for the guide shipped with it.

| Command | Purpose |
| --- | --- |
| `/nexus help` | Open Guided setup at your current step (also `/nexus tutorial`, `/nexus guide`). |
| `/nexus reference` | Open the in-game reference pages (the full manual). |
| `/nexus editor` | Open the Wishlist editor. |
| `/nexus builds` | Browse Community Builds / Build Library. |
| `/nexus leaderboard` | Open the DPS Leaderboard. |
| `/nexus status` | Show the loaded build and current build/loadout state. |
| `/nexus panel` | Show or hide the HUD. |
| `/nexus auto` | Toggle the master Automation permission. |
| `/nexus orbs` | Open Orbs / Lost Memories; opening the window does not start a run. |
| `/nexus report` | Start here for support: copy a summary, prepare a private report file, or open the diagnostic logs. |

The source repository also contains the [player guide](README-PROTOTYPE.md) and [update-notice documentation](docs/UPDATE_NOTICES.md). Source documentation may describe a different development snapshot.

## Limitations & support

Same-realm sharing still needs broader native testing, and **Stop Sharing cannot withdraw copies already held by other players**: a shared build cannot be recalled. "Sent" means a message left your client, not that another player stored it. Orb capabilities, resource spending, and UI behavior depend on the actual client/server. Offline tests do not prove native safety or performance, and the project does not claim that gameplay stutter is resolved. Consult the [release notes](https://github.com/Viscerals/Better-Nexus/releases) and [tracked issues](https://github.com/Viscerals/Better-Nexus/issues) for the build you use.

Support is limited and provided as time allows. There is no guaranteed response time, fix, future update, or continued compatibility. Feature suggestions can be recorded through the issue forms; new feature work remains secondary to stability work.

### Troubleshooting

If the addon is missing, check the two folder paths above and confirm that you installed the release asset. If a feature stalls or behaves unexpectedly, stop the affected automation and preserve your saved data instead of resetting it.

1. Search [existing issues](https://github.com/Viscerals/Better-Nexus/issues) and choose the appropriate [Bug, Performance / Stutter, or Sync / Multiplayer form](https://github.com/Viscerals/Better-Nexus/issues/new/choose).
2. Include the **exact version** shown by `/nexus update`: a plain version such as `1.20.1` for a stable release, or `<version> test.<number>` for a test build. The ZIP filename also shows it. “Latest” alone is not enough.
3. Describe the smallest reproduction, **what you observed versus what you expected**, whether it recurs after a reload, and relevant addons or existing-data upgrades. Include the complete Lua error if one appeared.
4. Open **`/nexus report`** before any reload and click **Copy Discord summary**. The text is selected: press Ctrl+C and paste it into Discord or your issue. If it is not selected, click in the box and press Ctrl+A first. It starts with `Nexus support summary`; review it before posting.
5. **Every bug report also needs the private report file, sent privately.** The only exception is when reporting itself fails: then say so and send what you have. Click **Prepare private report file**, then type `/reload` or log out when no action is active or pending; WoW writes the file only then. **Copy folder path** selects `%LOCALAPPDATA%\ebonhold\WTF\Account`: press Ctrl+C, then Win+R, Ctrl+V and Enter, and search that folder for `NexusSupport.lua`. For a manual install, open `WTF\Account` in the game folder. Send that file privately. Preparing it does not prove the file is already on disk; the window shows its status. Choose **Include extra detail in private file** only if the maintainer asks for it. **View diagnostic logs** opens the advanced viewer (also `/nexus log`) after start-up; send its pages privately too.

Keep full reports, diagnostic log pages, SavedVariables, account data, and private logs **private**. Share those only through a verified private route agreed with the maintainer; do not attach them to public issues. Report vulnerabilities through [private vulnerability reporting](https://github.com/Viscerals/Better-Nexus/security/advisories/new), following [SECURITY.md](SECURITY.md). Further reporting guidance is in [SUPPORT.md](SUPPORT.md).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) before proposing changes. AI assistants must also read [AGENTS.md](AGENTS.md) and [AI_POLICY.md](AI_POLICY.md). Work from a checkout of this repository, not from an installed release or its ZIP. Preserve the `Nexus` runtime identity, Lua 5.1 / WoW 3.3.5a compatibility, and player data. Keep source changes on a focused branch and distinguish offline evidence from native testing.

<details>
<summary><strong>Development checks</strong> — Python 3.9+ and LuaJIT 2.1 on PATH</summary>

```sh
git clone https://github.com/Viscerals/Better-Nexus.git
cd Better-Nexus
python tools/ci_check.py
python tools/build_package.py --check
```

`ci_check.py` checks the test inventory and runs the offline suite. A bounded run such as `--only parse,boot` is reported as PARTIAL. Reference-dependent tests are **NOT RUN** without the authorized third-party archive described in [THIRD_PARTY.md](THIRD_PARTY.md); they are not counted as passes. The current extraction helper supplies the planner modules only, so the Orb reference also needs its required module before a complete reference-required run can pass.

Lua 5.4 runs with compatibility shims do not replace LuaJIT validation. Packaging checks never publish a release; publishing is a separate human-authorized step under [RELEASE_SECURITY.md](RELEASE_SECURITY.md). Include the exact native-testing status in every PR.

</details>

## Credits, license & optional support

Better Nexus continues Nexus, originally attributed to **Boganic**. See [UPSTREAM.md](UPSTREAM.md) and [THIRD_PARTY.md](THIRD_PARTY.md) for provenance and dependency terms, and [LICENSE.md](LICENSE.md) for the project's source-available license. Public source access does not grant unrestricted redistribution rights.

If you would like to support Valentine's work on Better Nexus, **[Ko-fi](https://ko-fi.com/valentineb)** is optional. Donations do not buy support priority or guarantee future work.

<p align="center">
  <a href="https://ko-fi.com/valentineb"><img src="docs/assets/kofi-banner.webp" alt="Support Viscerals on Ko-fi at ko-fi.com/valentineb." width="600"></a>
</p>
