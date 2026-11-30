# Effort — The phone updates from TestFlight

Status: Ready
Summary: Updates to the iPhone companion today need Xcode and the phone close by. The house `testflight` script gets a mode for apps without CloudKit, and Vinyl Fever gets what that script needs (CI, version keys, a `testflight.conf`), so Jon can ship `main` to the phone from anywhere with one tap.

Related: M20 *Before S1's gate* (TestFlight) · jon-platform `docs/ios/testflight.md`,
`docs/ios/drift-control.md`, ADR-0012 (release on request) · [Efforts index](../README.md)

Two PRs, in this order (jon-platform `docs/agent-collaboration.md` § *Dispatches whose code lands in
jon-platform*):

1. **jon-platform**, branch `effort/testflight-without-cloudkit`, titled
   `Vinyl Fever · testflight-for-the-phone — releases without CloudKit`. Its body links this brief.
2. **vinyl-fever**, branch `effort/testflight-for-the-phone`, from a fresh `main`, opened after PR 1
   merges. It keeps the records (DONE-LOG, closeout).

## Why

Jon, 2026-11-29: "we should [move to TestFlight] in the medium term, so I can update while not
proximate to the device." A Shortcuts SSH action can't sign a build, because SSH sees the login
Keychain as locked (jon-platform `always-on-mac.md` § *The Keychain trap*). TestFlight through the
mini's release agent is the house's way around that (ADR-0012).

**Not a move to production.** Vinyl Fever has no CloudKit container, no push, and no synced
schema. The phone reads the iCloud Drive folder through a security-scoped bookmark and keeps a local
cache. A TestFlight build is a Release build with distribution signing, for internal testers only.
Nothing about its data changes.

**What blocks `testflight` for Vinyl Fever today (architect reading, 2026-11-29):**

- **The script assumes CloudKit.** `CLOUDKIT_CONTAINER` and `SCHEMA_GATE=1` are required
  (`scripts/testflight` lines 76 and 106), the schema gate exports a container, and the export
  verifier fails without the container and `aps-environment=production` (about line 401).
- **No CI.** Preflight requires a green CI run on `main`'s commit (about line 193), and
  `vinyl-fever` has no `.github/workflows`.
- **The phone's version keys are fixed.** `VinylFeverMobile/Info.plist` has
  `CFBundleShortVersionString` `1.0` and `CFBundleVersion` `1`. The target's `info.properties` in
  `project.yml` doesn't map them to `$(MARKETING_VERSION)` and `$(CURRENT_PROJECT_VERSION)`, so the
  script's git-derived build number never reaches the app. `ITSAppUsesNonExemptEncryption` is
  missing too.
- **No `/build/` ignore.** `testflight` writes about 200 MB a build under `build/testflight/`.

## Changes

### PR 1 — jon-platform: `testflight` without CloudKit

- **Explicit empty config values** (added in review, 2026-11-29). The parser also accepts
  `EXTENSION_BUNDLE_IDS=` and `CLOUDKIT_CONTAINER=`, so a no-CloudKit app states both choices
  explicitly. Shipped in jon-platform #204.
- **A config with no CloudKit container.** `CLOUDKIT_CONTAINER` becomes optional. When it's empty,
  `SCHEMA_GATE` must be `0`. When it's set, `SCHEMA_GATE` must be `1`, as today. Any other
  combination dies with exit 10 and says which rule it broke. This isn't a bypass: the gate checks a
  schema, and an app without a container has none.
- **No container means no schema work.** Skip the schema exports, the parity check,
  `EXPECTED_SCHEMA_FIELDS` (setting it without a container is a config error), and the
  `cktool`-token setup check.
- **The export verifier requires absence instead.** With no container, the app and every extension
  must carry no `com.apple.developer.icloud-container-identifiers` and no
  `com.apple.developer.icloud-container-environment`. `aps-environment` must be absent or
  `production`. Everything else it checks (identity, version, build, app groups, the encryption
  key) is unchanged.
- **Tests.** Add `scripts/tests/testflight.sh` covering:
  - the config rules: both valid combinations, plus each invalid one with its message;
  - the verifier: plist fixtures for a container-free app passing, and for an app that carries a
    container while the config has none failing.

  Factor the config and verifier functions out behind a source guard if that's what it takes to
  call them without a release. Run it under `/bin/bash` and `bash`.
- **Docs.**
  - `docs/ios/testflight.md`: in the config table, `CLOUDKIT_CONTAINER` is now "only for apps with
    CloudKit", and `SCHEMA_GATE` is "`1` with a container, `0` without". One-time setup step 1
    applies only to apps with a container.
  - `docs/ios/drift-control.md`: Vinyl Fever's row in the `.gitignore` table loses "the `.claude/`
    lines", which shipped in vinyl-fever #222. It keeps `/build/` until PR 2 merges.
- **Verification:** `scripts/tests/testflight.sh` under both shells, plus `testflight --dry-run` in a
  clean Galavant `main` checkout, to show the CloudKit path is unchanged.

### PR 2 — vinyl-fever: ready for TestFlight

- **`testflight.conf`** at the root, with Galavant's file as the model:
  - `SCHEME=VinylFeverMobile`, `PROJECT=VinylFever.xcodeproj`, `XCODEGEN=1`, `TEAM_ID=7MQEE539G9`
  - `APP_BUNDLE_ID=com.jonphillips.vinylfever`, with `EXTENSION_BUNDLE_IDS` and `APP_GROUP` empty
  - `CLOUDKIT_CONTAINER=` (empty) and `SCHEMA_GATE=0`
  - `ASC_VERSION=7.6.1`, `TEST_NOTES_LOCALE=en-US`
  - `DONE_LOG=docs/DONE-LOG.md`, `DEVICE_PASSES=docs/device-passes.md`
- **`project.yml`, the `VinylFeverMobile` target's `info.properties`:**
  - `CFBundleShortVersionString: $(MARKETING_VERSION)` and `CFBundleVersion: $(CURRENT_PROJECT_VERSION)`,
    as the Mac target already has;
  - `ITSAppUsesNonExemptEncryption: false`, with the house comment from `testflight.md`.

  Commit the regenerated `VinylFeverMobile/Info.plist`, so preflight's `xcodegen generate` leaves the
  tree clean. Also put `# Floor value; testflight overrides it from git at archive time.` on
  `CURRENT_PROJECT_VERSION`.
- **`.gitignore`:** add `/build/` from `templates/app.gitignore`.
- **CI**, the house caller from `drift-control.md` § *Starting a new app: CI*:
  - `.github/workflows/ci.yml` with `package-path: VinylFeverCore` (it pulls in the other three
    packages and the jon-platform kits) and `platform-relative-root: "../.."` (flat clone, as
    Galavant). Leave `test-runner` at its default. The manifests need Swift 6.4, so the test job
    skips green until hosted runners have it. That's the house behavior, and the PR says so.
  - A `.swiftlint.yml` that's green on today's code under the pinned SwiftLint (`0.63.3`,
    `swiftlint lint --strict`). Follow drift-control's shape: size thresholds, plus excludes for
    generated code, `.build`, and migrations. Set thresholds just above today's largest file and
    function. Don't change Swift sources to satisfy lint. Run it locally in the pinned container,
    or with the same version, and say which in the PR.
  - The PR needs the `JON_PLATFORM_PAT` secret to go green. That's Jon's step 1 below. If it isn't
    set when the PR is ready, ask in the PR with `question-for-architect`.
- **Docs:** add a *TestFlight* section to `docs/setup/` (new `testflight.md`) covering Jon's steps
  below, the one-tap Shortcut, and the renewal. Tick M20's *Before S1's gate: TestFlight* item only
  after Jon's first build installs (the closeout leaves it owed).
- **Verification:**
  - the usual suites from `verification.md`;
  - `testflight --dry-run` from a clean `main`-equivalent checkout. It stops at the green-CI check
    or at App Store Connect if Jon's steps aren't done yet; name where it stopped;
  - CI green on the PR.

## Decisions

1. **TestFlight isn't production** (architect and Jon, 2026-11-29). There's no CloudKit, so nothing
   needs a schema deploy. The data on the phone stays where it is.
2. **No-CloudKit is a config mode, not a bypass.** Apps with a container keep a gate with no bypass.
   The verifier still checks that an app without one really carries none.
3. **The house CI, even while it skips.** Lint runs for real today. The tests run on their own once
   hosted runners ship Swift 6.4. Vinyl Fever's local `verification.md` suites stay the real test
   gate, as they are for every app on a new toolchain.
4. **The iPhone only.** The Mac app runs from Xcode on the Mac it lives on. It shares the bundle ID
   `com.jonphillips.vinylfever`, which App Store Connect allows across platforms. The record gets
   the iOS platform only.

## Done when

- PR 1: `scripts/tests/testflight.sh` passes under both shells, and Galavant's dry run is unchanged.
- PR 2:
  - CI is green on the PR;
  - the `verification.md` suites pass;
  - `testflight --dry-run` gets as far as Jon's steps allow, and the PR names the stop;
  - closeout adds the gate below to `device-passes.md`.

**Jon's steps.** Step 1 is needed before PR 2 can go green; steps 2–5 come after it merges:

1. **CI secret:** `~/code/jon-platform/scripts/platform-pat set vinyl-fever`, pasting the jon-platform PAT
   (or a fresh one: the script checks that it can read jon-platform).
2. **App Store Connect:**
   - Create a new app for **iOS** with bundle ID `com.jonphillips.vinylfever`. App names are unique
     across the App Store. If "Vinyl Fever" is taken, use something like "Vinyl Fever Companion";
     the home-screen name stays *Vinyl Fever*.
   - Add yourself to an internal TestFlight group.
3. **First release**, on the mini in a Remote Control session, or in `tmux` after the Keychain
   unlock: `cd ~/code/vinyl-fever && testflight --dry-run && testflight`.
4. **Renewal:** reinstall the agents with Vinyl Fever added:
   `testflight-renew install --to HANDLE ~/code/fit-happens ~/code/galavant ~/code/yes-chef ~/code/vinyl-fever`.
5. **The button:** a Shortcuts *Run Script Over SSH* action running
   `~/code/jon-platform/scripts/testflight-renew request vinyl-fever`.

**The gate:**

1. Install the TestFlight build over the Xcode build. Vinyl Fever opens with its shelf and Catchup,
   with no new folder prompt. If Setup asks for the folder again, grant it once and note that here.
2. Siri's "Vinyl Fever Catchup" still plays.
3. Merge any PR, tap the button away from home, and the new build arrives in TestFlight. The
   iMessage reports it.

## Out of scope

- **The Mac app on TestFlight,** and an iPad build. Add them when there's a reason to.
- **The rest of the house `.gitignore`** (the XcodeGen block, ignoring generated plists): that's
  M16 S3's migration.
- **External testers.**
