# Features & commands

Better Nexus continues the Nexus addon for **Project Ebonhold / WoW 3.3.5a**. The project name has changed; the in-game name and `/nexus` commands remain compatible.

## Wishlists and assignments

Create or import a desired plan, track exact qualities and copies, and assign it to the intended build. Nexus includes draft-preserving save refusals and safeguards against an incorrect save destination.

## Rolling and automation

Review Take, Freeze, Banish, and Reroll decisions against the remaining Wishlist needs. Individual permissions remain separate from the master Automation switch. The experimental adaptive strategy remains the default; the previous strategy remains available.

“Auto ON” is permission to act, not evidence that all prerequisites are ready. Stop and capture evidence when an action stays uncertain or the addon behaves unexpectedly.

## Build Library and recorded DPS

Browse shared builds and recorded results. DPS capture uses Details! and supported events. Dummy and Lich King pairing and the “Require both DPS records” filter distinguish eligible records from incomplete entries.

Two recorded results are evidence of those captures, not a guarantee that a build is best for every player. A session-only capture is identified as such when the saved profile is read-only.

## Sharing and Sync

Sharing operates **within the same realm**. Preparing, queued, sent, refused, and completed are different states. A sent request does not prove the other client has received a complete record.

Nexus checks owner identity and handles compatible shared records. Older clients may not represent every permanent/locked role. Local removal does not establish that a record was removed from other clients; remote withdrawal remains unavailable in the described protocol.

## Orbs / Lost Memories

Refinement works toward an assigned Wishlist. Opening the window does not spend an Orb. Use **Start** to run and **Stop** to end it. There is no roll limit to enter.

An unanswered redraw can be retried once and may spend another Orb. Closing the window does not stop a run; use **Stop**.

!!! warning "Experimental limits"
    The published player guide records unresolved native capability and real-resource verification limits. Do not treat an offline test pass as permission or proof that Orb spending is safe in your client. Read the exact build’s in-game guidance before using resource-changing actions.

## Loading, Help, and diagnostics

Startup is batched with visible progress. Local tools and shared views have their own readiness requirements. A loading percentage describes a specific step, not an overall ETA.

The read-only Help guide can be reopened. Diagnostic reports include rolling history and details for startup, Sync, Lua errors, and Orb recovery. Use `/nexus report` to copy the Discord summary and prepare the private NexusSupport.lua file required for a bug report.

## Command reference

| Command | Purpose |
| --- | --- |
| `/nexus` | Show available commands. |
| `/nexus help` | Open the read-only in-game guide. |
| `/nexus editor` | Open the Wishlist editor. |
| `/nexus builds` | Browse Community Builds. |
| `/nexus leaderboard` | Open the DPS Leaderboard. |
| `/nexus status` | Show current build/loadout state. |
| `/nexus panel` | Toggle the main panel. |
| `/nexus loading` | Reopen startup progress. |
| `/nexus sync` | Request shared data. |
| `/nexus orbs` | Open refinement controls; opening does not spend. |
| `/nexus log errors` | View recorded errors. |
| `/nexus perf` | Inspect runtime performance observations, separate from DPS. |
| `/nexus report` | Prepare diagnostics for a support report. |

---

For current Orb controls, see the [1.20.1 README](https://github.com/Viscerals/Better-Nexus/blob/v1.20.1/README.md) and [release notes](https://github.com/Viscerals/Better-Nexus/releases/tag/v1.20.1).

Earlier references: [public test.9092 release](https://github.com/Viscerals/Better-Nexus/releases/tag/v1.20.0-beta.1-test.9092), [tagged player guide](https://github.com/Viscerals/Better-Nexus/blob/v1.20.0-beta.1-test.9092/README-PROTOTYPE.md), and [tagged README](https://github.com/Viscerals/Better-Nexus/blob/v1.20.0-beta.1-test.9092/README.md).
