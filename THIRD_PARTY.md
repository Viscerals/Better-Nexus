# Prototype provenance

## Nexus / Better-Nexus

Runtime foundation: user-supplied `Better-Nexus-internal-test-eb190c5-exact.zip`,
SHA-256 `35b92525eb589c7c26a9a44c25d86363f818ad7b1f2915b67cc995d6dcb9924c`.
Published reference: Viscerals/Better-Nexus commit
`eb190c5afbccf73e1aff73f91d07769c81b74ade`.

The local source repository imports that archive with CRLF normalized to LF.
Its import commit is therefore not falsely identified as the original upstream
Git commit. Original LICENSE.md, UPSTREAM.md and AI_POLICY.md are preserved.
The prototype is produced for the project's authorized user; it grants no new
rights over the project's upstream material.

## EchoWeaver (Nexus rolling and Orb engine)

EchoWeaver is the name of the rolling and Orb engine maintained in this
repository: `logic/EchoWeaver.lua` (ordinary rolling), and `logic/OrbPolicy.lua`,
`core/OrbAdapter.lua`, `core/OrbRuntime.lua` and `ui/OrbPanel.lua` (Orb mode).
Its base strategy was reimplemented independently from the observed behavior
of a separately distributed Echo-picker addon that the user supplied, archive
SHA-256 `d471335ce243a7c0a42b1c2b22434bc757dca1ba40b852e8ded2545d7902190e`:
for ordinary rolling the action order, tie breakers and reason codes, and for
Orb mode the source, target and fallback rules. Nexus's own rules on top of it
are documented in `CONTRACTS.md` and `docs/ROLLING_ORB_REVIEW_EADFF8A.md`.
During the prototype phase the behavior was also compared offline with that
addon; that comparison is retired (2026-09-24). No source, UI, assets or database of that
addon are in this repository or in the installable package. The supplied
archive contains no license or notice file; no notice obligation from it
applies here. No claim of mathematical optimality or native validation is made.

Passive observation (035): `core/OrbAdapter.lua` listens to the client's
`CHAT_MSG_ADDON` event in a frame of its own and reads the game's own addon-message
prefix for four opcodes (the Orb charge reply, the offer, ownership and pick-result
packets) plus two slot opcodes. It registers no opcode handler, replaces no game
handler, patches no client file, sends nothing, and keeps only parsed numbers and
enumerated codes. No source, UI, asset or database of the game's own addon is
copied. The authorized inert perks-service reference is ProjectEbonhold metadata
version 37, identified below with its SHA-256 and relevant cache/request symbols.
That hash does not identify the separate network dispatcher, prefix or charge/slot
handlers. Earlier owner-supplied snapshot observations informed those compatibility
assumptions, but no exact dispatcher artifact hash/version was retained here. None
of these references establishes the installed tester/client version or actual
server sender/channel conventions. See `docs/ORB_RECOVERY_CONTINUE.md`.

Compatibility exception: `A.RivalDetected()` in `core/GameAdapter.lua` detects
that separately distributed addon by its exact addon name and slash-command key,
so Nexus pauses automation while another picker may own the same server
actions. These two identifiers are detection keys, not Nexus names;
`tests/prototype/rival_picker_detection.lua` keeps the protection tested.

## ChatThrottleLib

Mikk's ChatThrottleLib is published as public-domain software by its project.
Classic-client reference inspected: WoWUIDev/Ace3 commit
`5f34ac009746e4cc16cc867ea743efa01997c0a7`,
`AceComm-3.0/ChatThrottleLib.lua`, version 21 (2009-08-07).

The included file is explicitly a compact private compatibility adaptation of
that scheduling/API design, NOT an exact official upstream release. It keeps
priority rings, byte pacing, post-zone/low-frame-rate clamping, global traffic
accounting and callback shape, while handling local call failure and remaining
private if no compatible global library exists. It does not overwrite a global
library. The prototype uses a compatible existing global CTL where available.

Reference source:
https://github.com/WoWUIDev/Ace3/blob/5f34ac009746e4cc16cc867ea743efa01997c0a7/AceComm-3.0/ChatThrottleLib.lua

No new license restriction is asserted on the public-domain-derived portion.
Full official-library/native transport acceptance remains unproven.

## PT Sans (bundled font for Russian sessions)

`third_party/PTSans/PT_Sans-Web-Regular.ttf` is PT Sans Regular, version
2.003W OFL, copyright (c) 2010 ParaType Ltd., with Reserved Font Names
"PT Sans" and "ParaType". It is licensed under the SIL Open Font License,
Version 1.1; the licence text as distributed with the font is
`third_party/PTSans/OFL.md` (the upstream `OFL.txt`, with its byte-order mark
removed and LF line endings) and is packaged beside the font.

Source: google/fonts, `ofl/ptsans/PT_Sans-Web-Regular.ttf`, last changed there
by commit `90abd17b4f97671435798b6147b698aa9087612f`. The file is the upstream
file unmodified: 442960 bytes, SHA-256
`9cc831490532009bae2b3ce0d39c62adfc889060beb421593bfd9d2396d0f10a`. The
packager and the release check admit only these exact bytes. It is a static
TrueType font (`glyf` outlines, no variation tables).

Use: `ui/LayoutMetrics.lua` names it as the face of the Nexus-owned font
objects, and of the Wishlist editor's labels and buttons, in a session whose
Nexus language is Russian. No other language uses it, and no client font
object or client global is changed. Its character map was read offline: it
covers printable ASCII, the Russian alphabet and every character of the
English base and of the Russian pack except U+2192 (a right arrow that the
Russian pack uses only in three chat lines, which the chat frame draws in the
client's own chat font). How the 3.3.5a client renders the file is native
evidence that is not established here.

## EchoWeaver Orb mode: game calls and Nexus adaptations

The Orb mode files named above are Nexus code. No Lua implementation, UI,
assets or database of the separately distributed addon is included, and its
archive is no longer used by any test.

Game API calls used: `OrbService.IsStateKnown/GetCharges/IsOfferPending/
ConfirmSpend/RequestCharges` and the PerkService choice, granted, locked,
selection, and refresh calls, including `PerkService.RequestChoice` for the
bounded live recovery path. The setting `autoAcceptLoadoutEchoes` is read through
`ProjectEbonholdOptionsService:GetSetting` to guard that request.
`SendAddonMessage` is observed with a secure
`hooksecurefunc` post-hook to distinguish own bare versus framed-empty sends.
The hook may change the global function identity; the original transport
implementation is still invoked. No action probe or speculative
spending API is used. Presence/shape checks do not establish native compatibility.

Nexus adaptations are intentional: exact quality and role-aware targets; a
separately confirmed per-run source pool and cap; explicit opt-in recycling;
conservative same-ID permanent-copy exclusion; usable partial runs rather than
requiring enough source capacity for every remaining target; fresh response plus
charge/diff reconciliation; persistence of passive unresolved-operation evidence;
stricter no-replay behavior for ambiguous spending/selection; and no ordinary
Automation restart. These adaptations are not a claim of byte-for-byte or
unconditional behavioral equivalence.

Bounded recovery reference (authorized inert inspection only): ProjectEbonhold
metadata version 37, `modules/perks/perks_service.lua`, SHA-256
`52043425c2b32e693e50796ed7ccc6e772b9e93e7b4f0471a698878be6b91f34`.
Relevant symbols: `GetCurrentChoice` (706-708), `RequestChoice` (591; exported
at 700), choice handler opcode16 (112-210), `GetGrantedPerks` (735), pick-result
handler1000 (213-245), and the local `sendToServer` transport. In that reference
an empty outbound request is bare `16`; an incoming exact empty body is
`16\t`. The cache getter can return nil after empty or unparseable responses,
so nil alone is not absence. A nonempty choice response may trigger the game's
own automatic acceptance. These are scalar compatibility facts, not copied
implementation. No local export or player report is in this repository.
The installed tester/client version, actual server delivery and sender/channel
convention are unverified. See `docs/ORB_BOUNDED_RECOVERY.md` for fail-closed
behavior when own request observation or qualifying replies are unavailable.
