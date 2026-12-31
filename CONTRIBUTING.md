# Contributing to District Core for Swift

Thanks for helping. The [README](README.md) covers what the package is, its modules and
how to build it. This file is the rules a change has to meet.

New here? Issues labelled [good first issue](https://github.com/distronode-corporation/district-core-swift/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22good%20first%20issue%22) are small, well scoped and need no access beyond this repository.

## Upstream first

This package is the shared core of District AI for iOS and for macOS. A change to the
core lands **here first**, in its own pull request with its tests. Once it is released
(a version tag), each app adopts it by bumping its exact pin in a pull request of its
own. Do not patch a copy of the core inside an app: neither app carries one.

If a change needs both sides (a new model here and a screen that uses it in an app),
open the core pull request first and link it from the app's.

## The inner loop

```sh
swift test
```

No simulator, no network and no account, on macOS or Linux. `swift test --filter
<TestClass>` runs one class.

## The whole local gate

This is what CI's `verify` and `hygiene` jobs run, in order:

```sh
swiftformat --lint .                          # SwiftFormat 0.63.0
swiftlint --strict                            # SwiftLint 0.65.1
swift test --enable-code-coverage
ci/coverage-gate.sh
python3 scripts/check-public-hygiene.py
python3 tools/l10n/l10n.py vendor --check --dest tools/l10n
python3 scripts/gen-l10n.py --check
python3 tools/l10n/frcheck.py all . --termbase '' --tm '' --allow-screen api_error
python3 scripts/check-fr-signoff.py --self-test
```

CI also greps the sources for Darwin-only imports, checks `Package.resolved` and counts
the tests that ran; all three are described below. It runs `gitleaks git .` (gitleaks
8.30.1) over the full history too, with `.gitleaks.toml`, and `zizmor` over the
workflows; run them locally if you have them.

## Rules CI enforces

**Style.** SwiftFormat and SwiftLint, at the versions above, from the repository root,
configured in `.swiftformat` and `.swiftlint.yml`, which are this repository's style
guide; a pull request that fails either does not merge.
Use exactly those versions: the two tools disagree by default about some constructs and
are configured to agree, and another version can put them back at odds. SwiftLint runs
with `--strict`, so a warning is a failure, and there is no baseline file.

**Tests and coverage.** A change in behaviour comes with a test that fails without it:
new functionality adds tests for it to the automated suite (`swift test`), and a bug fix
adds a test that fails without the fix. CI runs the suite on every pull request and every
push to `main`, and `verify (Linux)` and `darwin (macOS)` are required checks.
Line coverage is 100%, and `ci/coverage-gate.sh` holds every module and the total there:
a line a test can reach gets a test, and a line nothing can reach is deleted, with a
comment at the site saying why. Floors never go down.

**Foundation only.** No `import` of UIKit, AppKit, SwiftUI, Security,
AuthenticationServices, CallKit, PushKit or LiveKit anywhere under `Sources` or `Tests`,
including inside `#if canImport(...)`. Declare a protocol here and implement it in the
apps (see `HTTPTransport`, `TokenStore` and `CallEngine`). This is what keeps every line
of the core tested on Linux.

**`Package.resolved` pins only swift-crypto and swift-asn1.** Resolving an app's packages
in Xcode with this package checked out locally can write the app's pins into this file.
Restore it with `git checkout -- Package.resolved` and never commit that write.

**Contract fixtures are not edited here.** `contracts/mobile/` and `contracts/desktop/`
mirror the District AI service's own fixture sets and are updated by pull request when
the service changes them; a pull request that edits one by hand will not be merged. If a
fixture looks wrong, or a model and the service disagree about a response, open an
issue. A model change that needs a new or different fixture waits for the fixture to
arrive from the service.

**Display text lives in the catalogs.** Any text a screen can show (a label, a sentence,
a refusal this client writes) is an entry in `l10n/core.toml`, with `ctx`, `screen`,
`tier` and a `note` a translator can work from, and is reached through its generated
accessor; `python3 scripts/gen-l10n.py` regenerates the Swift after an edit. Never build
a sentence by joining pieces: one entry holds the whole sentence with its placeholders.
Wire values, identifiers, log text and accessibility identifiers are not display text.
Numbers, money, dates and lists go through `L10nFormat`, never a platform formatter.
`contracts/i18n/` is a copy of the service's, like the other contract sets.

**Test bundles must discover their tests.** CI counts the tests that ran and fails below
the floor set in `.github/workflows/ci.yml` (2050). It sits a little below the current
count and is a ratchet: a change that adds many tests may raise it, and a change that
deletes tests on purpose lowers it in the same commit and says why.

**Public hygiene.** No em or en dashes (use commas, periods or parentheses), no internal
host names and no GitLab URL but this repository's own mirror, anywhere outside
`contracts/`. A string that must hold a dash at run time spells it as an escape
(`"\u{2014}"`).

## Dependencies

`Package.swift` pins each dependency to an exact version and `Package.resolved` is
committed; CI fails when `Package.resolved` holds anything but the package's own
dependencies. Dependabot proposes Swift package and GitHub Actions updates weekly, once a
release is 7 days old (a security update skips that wait once a fixed version exists). `ci.yml`
submits the pins to GitHub's dependency graph and runs GitHub's dependency review on pull
requests. A pull request from a fork cannot submit that snapshot, so its review covers
only what GitHub finds by itself, not the Swift pins. Choosing, pinning and tracking a
dependency follows the organization's
[dependency policy](https://github.com/distronode-corporation/.github/blob/main/GOVERNANCE.md#dependencies).

## Pull requests

Pull requests run [`.github/workflows/ci.yml`](.github/workflows/ci.yml), and all of it
must be green. The workflow reads no secrets, so a pull request from a fork runs the same
checks, apart from the `dependency graph` snapshot of the Swift pins (it needs a token that
can write) and, with it, the review of those pins (see Dependencies); GitHub asks a
maintainer to approve the first run for a first-time contributor.

Conventional Commits are not required. What is required is that the message says **why**:
the diff already says what. Name what was wrong and how you know.

Changes to public API are noted in [CHANGELOG.md](CHANGELOG.md) under `Unreleased`.

Documentation moves with the code: a change in behaviour updates the README,
ARCHITECTURE.md, SECURITY.md or SECURITY-MODEL.md in the same pull request when it changes
what they say. How changes are reviewed and accepted is in the organization's
[GOVERNANCE.md](https://github.com/distronode-corporation/.github/blob/main/GOVERNANCE.md).

## Releases

Contributors do not cut releases. A release is a version tag (`1.0.0`, no `v`), following
Semantic Versioning: a source-breaking change to a public type is a major version. A
maintainer first merges the release's CHANGELOG.md section and the README's new pins, then
runs the Release workflow (`.github/workflows/release.yml`) from `main` with the version
and a one-line summary. It checks the version against CHANGELOG.md and the README and the
French sign-off, creates the annotated tag on `main`'s head signed with gitsign under the
workflow's own identity (no key to hold), verifies it and pushes it. The README's "Verify a
release" says how anyone checks the signature. A tag pushed with the workflow's token
starts no other workflow, which is why the release workflow runs the sign-off check itself;
`release-guard.yml` still runs it on a tag pushed by hand, which is unsigned.

The run waits until the maintainer approves it on its page under Actions; nothing is tagged before that.

The French is signed off per release. `i18n/fr-CA/signoff.json` names who signed it off,
the release and commit the catalogs were read at, and the SHA-256 of every catalog in
`l10n/`; `python3 scripts/check-fr-signoff.py` fails, naming each catalog, when one
differs, is missing or is not listed. It runs on the tag build
(`.github/workflows/release-guard.yml`), never on pull requests, because catalogs change
between releases. A release whose catalogs changed (French, or English the French
follows) needs the manager's review of the French and a new `signoff.json` before it is
tagged.

### Fixes for reported vulnerabilities

A fix for a vulnerability reported through [SECURITY.md](SECURITY.md) and rated low or medium
lands as a normal public pull request shortly before the release that ships it, with a neutral
title and no advisory id, and goes through the usual checks, review and merge queue. The
advisory is published with that release. For a high or critical one, the maintainer decides
how the fix lands at the time.

## Reporting bugs and asking questions

Use the bug report form for a bug. For anything security-relevant, do not open an issue;
see [SECURITY.md](SECURITY.md).

## Licence of contributions

By contributing you agree that your contribution is licensed under the Apache License 2.0,
as section 5 of [the licence](LICENSE) provides. There is no CLA.

Every commit carries a [Developer Certificate of Origin](https://developercertificate.org/)
sign-off: a `Signed-off-by:` line that matches the commit author's name and email exactly,
apart from letter case. A plain `git commit -s` writes one from your git `user.name` and
`user.email`, so it matches when those are the author's; when they differ, the `dco` check
fails. A commit someone else wrote needs their sign-off, not yours. It certifies that you wrote
the change, or otherwise have the right to submit it under the project's licence. The `dco`
check fails a pull request with a commit that lacks one; to fix your own commits, set
`user.name` and `user.email` to yours and run
`git commit --amend --no-edit --allow-empty -s --reset-author` for the last commit, when it is
the only one without a sign-off, or, when every commit on the branch is yours and none is a
merge, fix them all, where `<base>` is the base commit the failed check prints: run
`git fetch https://github.com/distronode-corporation/district-core-swift.git <base>` (with
`--unshallow` after `fetch` if your clone is shallow), then
`git rebase --reapply-cherry-picks --empty=keep --exec 'git commit --amend --no-edit --allow-empty -s --reset-author' <base>`
(it keeps a commit even when its patch is already upstream, resets the author of every commit
it replays, and drops merge commits with any change made inside one), then
`git push --force-with-lease`. Dependabot's commits in its own
pull requests are exempt, and so is a merge commit that only joins its parents, as GitHub's
"Update branch" makes. The organization's
[CONTRIBUTING.md](https://github.com/distronode-corporation/.github/blob/main/CONTRIBUTING.md#sign-off-developer-certificate-of-origin)
has the details.
