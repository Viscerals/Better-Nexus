## Summary

Describe the problem and the smallest coherent change.

## Scope

List the behavior and exact paths in scope. Note anything intentionally excluded.

## Validation

List focused checks and their exact outcomes. Do not count skipped, unavailable, or failing checks as passing.

## Risk

Describe compatibility, migration, SavedVariables, performance, security, provenance, and rollback risk as applicable.

## Native testing

State whether the exact proposed head was tested in WoW 3.3.5a / Project Ebonhold. If not, state the remaining live-unproven boundary.

## Confirmation

- [ ] I, and any AI assistant I used, read the current `AGENTS.md`, `CONTRIBUTING.md`, `AI_POLICY.md`, `LICENSE.md` and `UPSTREAM.md`.
- [ ] This work was made on a branch from the current `main`, not from an installed release, and the required tests were run; their results are under Validation.
- [ ] The PR contains no unrelated changes.
- [ ] Lua changes remain compatible with Lua 5.1.
- [ ] `NexusDB` and `WishlistRealizerDB` compatibility is preserved or the migration is explained and tested.
- [ ] No packages, SavedVariables, private logs, AI transcripts, or transient artifacts are included.
- [ ] Published or exact-SHA-reviewed history was not rewritten.
