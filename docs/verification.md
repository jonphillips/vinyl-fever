# Verification

Before marking a PR ready, run `scripts/verify`. It compiles every target and runs the tests
selected by the changed paths through `~/code/jon-platform/scripts/quiet-run`. `ran --required`
checks the recorded commands; closeout runs it. While iterating, run the narrowest relevant test
through `quiet-run`. `scripts/verify --full` runs all checks, including performance tests, and is
used by the nightly run.

After cloning, run `xcodegen generate`; the generated project is not committed. Git hooks
regenerate it after checkout, pull, and rebase. `scripts/check-drift.sh` also regenerates it.
The Mac app has no simulator; name any Music.app or on-device risk in the PR as unverified.
The iPhone companion builds and runs in the iOS Simulator, but Siri, MusicKit playback and
Up Next, and ShazamKit need a device: name those as owed device gates.

Run `scripts/mcp-smoke` outside Codex's sandbox: `NSFileCoordinator` fails inside it, so
`recent_listening` reports it can't open a log.
