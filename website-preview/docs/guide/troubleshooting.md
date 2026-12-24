# Troubleshooting

Check the simple things first. Preserve the state that explains the problem before changing or deleting it.

## The addon does not appear

- Check that `Interface\AddOns\Nexus\Nexus.toc` exists in the client you actually launch.
- Remove accidental folder nesting; the path should not be `Nexus\Nexus\Nexus.toc`.
- Keep the folder named **Nexus**, not Better-Nexus.
- Confirm both **Nexus** and **NexusSupport** are enabled in the AddOns list.
- Confirm you extracted the player release package instead of GitHub’s source ZIP.

See the [complete install guide](install.md) before reinstalling.

## Nexus refuses to start after updating

Stable 1.20.2 fixes a startup failure caused by older oversized lock-design records. Update using the [latest release package](../releases/index.md) and preserve your WTF data; do not reset SavedVariables to resolve this failure.

## Saved plans look missing

Keep your WTF data and backups. Verify the character, realm, active loadout, and exact installed build. Do not reset SavedVariables or delete unresolved Wishlists as a generic fix.

Capture a report and describe when the data last appeared. A server-list omission alone does not prove a Wishlist was deleted.

## Automation is on but nothing happens

Check the Wishlist assignment, individual permissions, and the reason shown by Nexus. A loading condition, unavailable capability, pending action, or active/unknown Orb offer can block ordinary rolling.

Disable competing Echo pickers. Do not repeatedly reload or force recovery state to hide a missing response.

## Sharing is incomplete

Confirm both players are on the same realm, then record their exact build labels and the displayed Sync states. Distinguish “sent” from confirmed completion. Include the small sequence that reproduces the problem, not an assumption about the peer’s state.

## Stutters or Lua errors

Record what you were doing, when the stall happened, and whether it repeats. Use `/nexus report` for diagnostics, `/nexus log errors` for recorded errors, and `/nexus perf` for runtime observations. Performance observations are different from combat DPS.

Public test.9092 reduces work in some offline-measured paths. That is **not a verified claim that in-game hitching is fixed**.

## Prepare a useful report

1. Update to the [latest release](../releases/index.md). Ensure both Nexus and NexusSupport are installed and enabled.
2. Run **`/nexus report`** while the issue is happening, before reloading. Click **Copy Discord summary**, press Ctrl+C and paste it with what happened. Include the exact version/build and describe what you observed versus what you expected.
3. For **every bug report**, click **Prepare private report file**. Wait until prepared, then reload only when no action is active or pending.
4. Click **Copy folder path**, paste it into Win+R, and locate `NexusSupport.lua`. Send that file **privately** through your established support conversation.
5. If useful, include the smallest repeatable sequence, relevant errors, and a screenshot. Do not spend Orbs or clear logs just to reproduce a bug.

This website does not receive, store, or upload reports. There is no web report form. Do not paste report files, player backups, or account/character data into a public GitHub issue.

!!! info "If the reporting tool fails"
    Say that `/nexus report` failed. Provide your exact version, what you were doing, and any error messages or screenshots you can capture. Preserve the saved data for a possible follow-up.

## Before asking for help

Search the [existing issues](https://github.com/Viscerals/Better-Nexus/issues) for a matching symptom. A sanitized public summary may use the appropriate [bug](https://github.com/Viscerals/Better-Nexus/issues/new?template=01-bug-report.yml), [performance](https://github.com/Viscerals/Better-Nexus/issues/new?template=02-performance-stutter-report.yml), or [Sync](https://github.com/Viscerals/Better-Nexus/issues/new?template=03-sync-multiplayer-report.yml) form. Keep full reports private.

Requests without the requested report and diagnostics will remain unanswered until provided. Even a complete report does not guarantee an investigation or a fix. Read the [limited-support note](../support.md).

For a security issue, use [GitHub’s private vulnerability route](https://github.com/Viscerals/Better-Nexus/security/advisories/new).

---

Sources: [1.20.1 reporting guidance](https://github.com/Viscerals/Better-Nexus/releases/tag/v1.20.1) and [published reporting and support note](https://github.com/Viscerals/Better-Nexus/releases/tag/v1.20.0-beta.1-test.9092) and [public support routes](https://github.com/Viscerals/Better-Nexus/blob/v1.20.0-beta.1-test.9092/SUPPORT.md).
