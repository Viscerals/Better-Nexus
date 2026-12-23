# Better-Nexus agent instructions

## First: is this a repository checkout or an installed release?

Check Git first; the folder path does not decide. If this file belongs to a Git checkout of `Viscerals/Better-Nexus` or of a fork of it, you are in a repository checkout, even inside `Interface/AddOns`. Otherwise treat it as an installed release, for example files from a release ZIP in `Interface/AddOns/Nexus`.

**An installed release is not a contribution workspace.**

In an installed release, do not edit, patch or repackage the addon files. Reading them to explain or diagnose something is fine. To change anything:

1. Work in a checkout of the official repository, https://github.com/Viscerals/Better-Nexus, on a branch from the current `main`.
2. Read the current versions there, because the installed copies can be old: [AGENTS.md](https://github.com/Viscerals/Better-Nexus/blob/main/AGENTS.md), [CONTRIBUTING.md](https://github.com/Viscerals/Better-Nexus/blob/main/CONTRIBUTING.md), [AI_POLICY.md](https://github.com/Viscerals/Better-Nexus/blob/main/AI_POLICY.md), [LICENSE.md](https://github.com/Viscerals/Better-Nexus/blob/main/LICENSE.md) and [UPSTREAM.md](https://github.com/Viscerals/Better-Nexus/blob/main/UPSTREAM.md).
3. Run the tests that `CONTRIBUTING.md` requires and report their real results.
4. Open a pull request against `main`. Do not hand out a modified ZIP instead.

If you cannot reach the repository, stop and tell the user; do not fall back to editing the installed files.

In either place, preserve player data. Do not delete, edit, upload or share the game's `WTF` folder or its SavedVariables. One exception is a private support report: when the user authorizes it, send only the specific file or log pages the maintainer needs, through the private route agreed with the maintainer. See [SUPPORT.md](https://github.com/Viscerals/Better-Nexus/blob/main/SUPPORT.md). Never send the whole `WTF` folder, and never post private data publicly.

The rest of this file is for a repository checkout. The other files it names are not all in an installed release.

## Working in the repository

Before implementation or review, read `CONTRIBUTING.md` and `AI_POLICY.md`. For package or release work, also read `RELEASE_SECURITY.md`; for vulnerability handling, read `SECURITY.md`.

Preserve Lua 5.1, WoW 3.3.5a / Project Ebonhold compatibility, the `Nexus` runtime identity, and SavedVariables compatibility. For native API or UI changes, consult the exact versioned client/export reference when authorized; see the native-contract rules in `docs/agents/domain.md`.

Use an isolated checkout for overlapping work. Coordinate candidate ownership and preserve commits already under review or native testing. Record validation against the final source pin, keep unavailable checks explicit, and distinguish offline results from native evidence. Existing review, tester-delivery and release gates remain in force.

## Agent skills

### Engineering workflow

Use the installed Matt `implement`, `tdd` and `code-review` flows when relevant; their availability does not prove that a worker read or followed them. Start from the current issue or spec and keep one small vertical slice in scope. For behavioral changes, establish a meaningful failing test before the repair where practical, then run focused checks and the required full suite against the final source pin. Do not invent a behavioral red test for documentation-only work or weaken an assertion to obtain green.

Review from a pinned base along independent **Spec** and **Standards** axes before acceptance. Cite the originating requirements and documented repository rules separately; keep heuristic design advice distinct from hard violations. Preserve failed checks and report unavailable validation honestly. Existing merge, native and release authority still governs the next action.

### Issue tracker

Durable public work is tracked in GitHub Issues for `Viscerals/Better-Nexus`. Read `docs/agents/issue-tracker.md` before tracker work.

### Triage labels

Reuse the existing five-state mapping, including `needs-info` → `needs-diagnostics`. Read `docs/agents/triage-labels.md` before triage.

### Domain docs

Single-context: root `CONTEXT.md` for the glossary and `docs/adr/` for decisions, created when needed. Read `docs/agents/domain.md` before domain or design work.

## Working updates

Read `docs/agents/reporting.md` for the shared Claude/Codex progress, important-context, impact and learning practices.
