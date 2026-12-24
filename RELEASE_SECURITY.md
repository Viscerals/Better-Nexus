# Release Security

## Core principles

Release authority remains a human and repository control function; AI assistance does not replace review, merge, or branch protections.

## Required local controls

Checked-in policy files should be validated together with GitHub branch protections and review controls:

- `.github/CODEOWNERS` for policy/release-critical ownership;
- `tools/build_package.py --check` for archive content and TOC checks, and `tools/release_check.py` for release identity consistency (label, version, tag, asset, announced identity, checksums). The earlier `tools/Test-ReleasePolicy.ps1` belonged to the archived PowerShell quality gate and is not in this repository;
- `tools/check_release_notes.py` for a read-only branding check of one release-notes file (`tools/release_notes_selftest.py` exercises it offline). The file must start with the complete canonical prefix of `docs/RELEASE_NOTES_TEMPLATE.md`, must not repeat that prefix, and must carry nonempty release-specific notes in place of the body placeholder. The checker also refuses a template prefix that differs from its pinned hash. It compares bytes, so the file must be UTF-8 without a byte-order mark; LF and CRLF line endings are both accepted. It exits 0 with `PASS`, 1 with `FAIL` lines, or 2 when the file or the template cannot be read. It writes, fetches and publishes nothing. It does not compare a recorded commit or SHA-256 with an asset, and it does not by itself verify a published release;
- branch and PR review rules configured in GitHub settings.

## Required release archive contents

Release archives must include, in the top-level `Nexus` folder:

- `Nexus.toc`
- `LICENSE.md`
- `AI_POLICY.md`
- `UPSTREAM.md`
- `AGENTS.md`

`RELEASE_SECURITY.md`, `SECURITY.md`, and `README.md` are required in source but are not substitutes for these mandatory archive files.

## Offline checks

Before release:

1. verify the source commit is reviewed and clean;
2. build with `python tools/build_package.py --label test.<N>-<commit> --public` and run `python tools/release_check.py --label ... --zip ... --tag ... --sums ... --require-newer` (see `docs/UPDATE_NOTICES.md`);
   For a stable release (a plain `X.Y.Z` version, no test number) follow "Stable release flow" below instead;
3. record commit, artifact SHA-256, and validation outcome in the release-specific notes. Write them after the build in a notes file outside the checkout, and check that file with `tools/check_release_notes.py` (public release checklist, step 2);
4. publish only as an explicit human-authorized step. No workflow reacts to a tag, a release, a branch push or an archive tag. After publication verify that it is a published release, not a draft or prerelease, the tag target, the asset name and the downloaded checksum, and check the persisted release body (public release checklist, step 2).

Only a package built with `--public` announces its test number to other clients. Internal and review packages must never be built with `--public`. Only a package built with `--stable` runs as a stable release; it announces the plain version and no test number.

## Stable release flow

A stable release has no label and no test number. Its names all come from the `data/Release.lua` version: tag `v<version>`, asset `Better-Nexus-<version>.zip`, announced and displayed version `<version>`. It replaces offline check 2 and checklist steps 1 and 2.1; every other step of the public release checklist applies unchanged.

1. **Select and pin.** `git fetch --tags` first. The version must be a plain `X.Y.Z` above every existing stable tag, and `v<version>` must not exist. Pin the reviewed clean commit.
2. **Native smoke before publication.** Do it with an internal-labelled package of the pinned commit (`python tools/build_package.py --label test.<N>-<commit>`, never `--public`), or in an isolated environment that no other player's client shares. Do not use the stable package for it on the live realm. An internal-labelled package states `<version>+internal`, but a Sync request above 255 bytes falls back to the plain version, so prefer the isolated environment when that cannot be excluded. Record what was and was not tested natively.
3. **Keep plain-version builds off the live realm until publication.** A build that states the plain stable version makes the oldest prerelease clients save and show a release notice (`docs/UPDATE_NOTICES.md`, "A plain stable version and the oldest prerelease clients"; synthetic result, native behaviour unknown). Before the release is published that notice would be false. The staged stable package is not installed on a live-realm client, and is not handed to testers, until step 6 is complete.
4. **Build.** From the clean checkout of the pinned commit: `python tools/build_package.py --stable`. It writes `dist/Better-Nexus-<version>.zip` and prints its SHA-256.
5. **Check.** Write `SHA256SUMS.txt` with that digest and asset name, then run `python tools/release_check.py --stable --zip dist/Better-Nexus-<version>.zip --tag v<version> --sums SHA256SUMS.txt --require-newer`. It must exit 0. It verifies the tag and asset names, the packaged version, channel `stable` and label `source`, the checksum line, and that every packaged file is the file of the checked-out commit apart from the one channel substitution. Compare checksums only between builds from the same environment.
6. **Publish** only as the explicit human-authorized step of the public release checklist (steps 2.2 to 2.6): release notes outside the checkout, `tools/check_release_notes.py`, the tag `v<version>` on the pinned commit, a regular release (not a draft or prerelease), then verification of the tag target, asset name and downloaded checksum.
7. **After publication** the stable package may be used on the live realm. Announcements follow checklist steps 3 to 5. Users of earlier builds are not notified in game by current clients; tell them through the Releases page and Discord.

The `published = false` field in `data/Release.lua` is read by nothing and is not part of this flow. Do not change it to mark a release.

## Public release checklist

Use this checklist for each explicitly authorized public release. It records a manual workflow; it does not authorize later releases or create a scheduled task. One named release owner coordinates publication and announcements, checks existing receipts first, and prevents duplicate posts.

1. Verify the newest published public test and same-series tags, then select a strictly newer number (for a stable release: "Stable release flow", step 1). Pin the reviewed clean source commit, preserve historical packages, and follow the repository's normal PR and required CI controls. Record the actual tested commit/tree and separate offline validation from native client/server evidence.
2. Build, check and publish the GitHub release in this order. Keep the release notes in a file outside the checkout, so that the package is built from a clean tree and no release-specific notes file enters source. These are manual steps: no workflow or tool in this repository fetches or checks a published release body on its own.
   1. From the clean checkout of the pinned reviewed commit, build the public package with `--public` (for a stable release: `--stable`, after steps 2 and 3 of "Stable release flow"). Then verify tag, label, announced identity, ZIP content and SHA-256 with `tools/release_check.py`, as in Offline checks above.
   2. Write the release notes as one UTF-8 file without a byte-order mark (LF or CRLF line endings), outside the checkout. Begin it with the complete branded prefix, copied unchanged: all of `docs/RELEASE_NOTES_TEMPLATE.md` before `{{release_specific_body}}`. This keeps the banner, the two centered taglines, the four small badges, the four project buttons, the immutable asset/license links and the live-badge disclaimer. Below the prefix, in place of the placeholder, write the release-specific notes. State any material limitations, and record the exact artifact commit, the asset name, its SHA-256 from the previous step and the validation outcome.
   3. Immediately before the authorized publication, run `python tools/check_release_notes.py NOTES_FILE` from the pinned checkout. Replace `NOTES_FILE` with the full path of the final notes file, and quote the path if it contains spaces. The checker compares the file with that checkout's template. Publish only after it exits 0 and prints `PASS`; a `FAIL` (exit 1) or an unreadable file (exit 2) blocks publication. Any edit of the file after a run needs a new run, so that the last run covers the exact bytes that are published. The checker checks only the branding and the presence of release-specific notes. Compare the recorded commit, asset name and SHA-256 with the outputs of the previous steps by reading them.
   4. Publish the GitHub release only within the user's explicit authorization, as a regular release (not a prerelease), using the content of the checked file unchanged as its body. Verify the remote release status, tag target, asset name, and checksum of the downloaded asset.
   5. Read the persisted body back. Retrieve the release body as GitHub stored it (its Markdown source, not the rendered page), save it outside the checkout as a UTF-8 file without a byte-order mark, and run the same command on that saved file. Its line endings may differ from those of the published file; LF and CRLF are both accepted. Repeat this readback after any later edit of the release body. A `FAIL` or an unreadable body leaves the GitHub receipt incomplete: report it as pending, and change the body only within the user's explicit authorization.
   6. With the GitHub receipt and the retained CI receipts, record the exact tag and release URL, the time each persisted body was observed, and the checker result of each readback.
3. Update the existing GitHub Pages website's version, package download, and release information through its established deployment workflow. Preserve unrelated content. Verify the completed deployment and actual public page content, and record the canonical URL and deployed commit.
4. Prepare the **Discord announcement and a separate actual Ko-fi post** together, using the established destinations and style. Include the verified release and documentation links, a concise change list, and appropriate caveats. Present the exact drafts and destinations for user review. A Ko-fi link in another announcement does not satisfy the Ko-fi post step.
5. Publish each announcement only after the required explicit approval, using one assigned operator. Check for a prior matching post first. Record separate verified receipts for **GitHub**, **GitHub Pages**, **Discord**, and **Ko-fi**, including destination, message/post URL, version, timestamp, and outcome. An unsent draft or requested action is not a completed publication receipt. Report any remaining destination as pending.

Do not introduce an automation, new integration, credential change, or broader standing permission as part of this checklist. Keep private support evidence and personal recovery data out of public source, packages, notes, and model inputs.

## Incident response

On suspected takeover, unauthorized release, or credential compromise:

- stop publish actions;
- preserve evidence and logs;
- rotate affected credentials;
- remove compromised collaborators/apps;
- notify the maintainer via the private security path and recover safely.
