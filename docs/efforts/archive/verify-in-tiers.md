# Effort — Verify in tiers: `check-drift.sh` and `scripts/verify`

**Status:** Ready · **Summary:** Vinyl Fever's verification is a list of nine commands in a doc. A new
`scripts/check-drift.sh` compiles every target, and a new `scripts/verify` adds only the tests the diff touched, so
the architect's review can read the run record. `scripts/verify --full` runs all of it, perf suites included, for
jon-platform's nightly run on the mini. No app code changes.

**Implements:** jon-platform [`docs/efforts/archive/verify-in-tiers.md`](https://github.com/jonphillips/jon-platform/blob/main/docs/efforts/archive/verify-in-tiers.md)
D1, and jon-platform `docs/ios/drift-control.md` § The verification gate and § An app's `scripts/verify`. Branch
`effort/verify-in-tiers`. One PR.
**Model:** Bright Lights' `scripts/check-drift.sh`, `scripts/verify` and `scripts/tests/verify.sh`, which already
follow the contract. Copy their shape; the targets and packages below are Vinyl Fever's.

## Why

- **Every slice runs everything, by hand.** verification.md's block runs all four package suites and both app test
  targets whatever the diff, and the perf suites depend on someone noticing which files changed.
- **The review can't read a record without a list.** The architect's review now reads `ran --required` instead of
  rerunning (jon-platform #369), but only for an app whose `scripts/verify` says what's required.
- **Not everything is covered today.** `VinylFeverAppleMusic` has tests that the block never runs, and the
  `VF Listening Poller` scheme isn't built by it.

## Decisions pinned in this plan

1. **`scripts/check-drift.sh` is the compile-everything tier.** It runs `xcodegen generate`, then through `quiet-run`:
   `build-for-testing` for `VinylFever` on macOS and for `VinylFeverMobile` on `generic/platform=iOS Simulator`
   (compiling both apps and both test targets), a build of the `VF Listening Poller` scheme, then `check-handoff`
   (warn-only). Each with `-skipMacroValidation`, as today. It adds no linter.
2. **Perf suites get their own command.** `scripts/perf-tests` runs `VF_PERF_TESTS=1 swift test` for `VinylFeverCore`
   and `VinylFeverListening`, so the record can tell a perf run from a plain one.
3. **`scripts/verify` follows the drift-control contract.** `--list [<base>]` prints one command per line, exactly
   as `quiet-run` records it; the default base is the merge base with `origin/main`, counting tracked and untracked
   changes. Without `--list`, it runs the list through `quiet-run` in order and stops at the first failure. The list:
   - always `scripts/check-drift.sh`;
   - `swift test --package-path <P>` for each local package whose directory changed, and for each package that
     depends on it, in this order: `VinylFeverNotes`, `VinylFeverListening`, `VinylFeverAppleMusic`,
     `VinylFeverCore`. (Notes is under all three; Listening and AppleMusic are under Core.)
   - the macOS app tests (`xcodebuild -scheme VinylFever -destination 'platform=macOS' -skipMacroValidation test`)
     when anything under `VinylFever/`, `VinylFeverTests/`, a package's `Sources/`, or `project.yml` changed;
   - the iOS app tests (`VinylFeverMobile` on `platform=iOS Simulator,name=iPhone 18 Pro`) when anything under
     `VinylFeverMobile/`, `VinylFeverMobileTests/`, a package's `Sources/`, or `project.yml` changed;
   - `scripts/perf-tests` when a file that defines `LibraryIndex`, `ArtistIdentity` or the listening log reader
     changed. The script names those files as paths; it doesn't search for type names at run time.

   `scripts/verify --full [--list]` ignores the diff and prints or runs every line above.
4. **`docs/verification.md` describes the tiers.** The command block becomes: run `scripts/verify` before ready;
   `ran --required` checks the record (closeout runs it); while iterating, run the narrowest test. Name
   `scripts/verify --full`, which the nightly run uses. Keep the paragraphs on `xcodegen`, the Mac app and device
   risks, and `scripts/mcp-smoke`.

## Tests

`scripts/tests/verify.sh`, bash 3.2-safe. In a fixture git repo with an `origin/main`, `scripts/verify --list` prints:

- only `scripts/check-drift.sh` for a docs-only change;
- the four package lines, both app-test lines, and no perf line, for a change in `VinylFeverNotes/Sources/`;
- the `VinylFeverAppleMusic` and `VinylFeverCore` package lines and both app-test lines for a change in
  `VinylFeverAppleMusic/Sources/`, one file untracked;
- only `check-drift.sh` and the iOS app-test line for a change in `VinylFeverMobile/`;
- `scripts/perf-tests` for a change to one of the named perf files;
- every line for `--full --list`, whatever the diff.

## Done when

`scripts/tests/verify.sh` passes under both bashes. `scripts/verify --full` passes on the branch. `scripts/verify`
passes, and `ran --required` lists each command as passed. No device gate.

**After merge (architect):** add `vinyl-fever` to jon-platform's `machine/nightly-verify.conf`.
