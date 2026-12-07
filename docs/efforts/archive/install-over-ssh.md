# Effort — Install Vinyl Fever over SSH

Status: Ready
Summary: `scripts/install-vinyl-fever` needs the mini's screen three times: a `display dialog` to confirm the quit, an Apple Event to System Events to see whether the app is running, and an Apple Event to quit it. Over SSH, the dialog waits on a screen nobody is watching, and each Apple Event can stop on a permission prompt. The script now finds the app with `ps`, quits it with SIGTERM, which the app turns into a normal quit, and asks on the terminal or takes `--yes`. A whole install runs from an SSH session.

Related: [Setting up a Mac](../../setup/README.md) · jon-platform `docs/always-on-mac.md` ·
[Efforts index](../README.md)

Branch `effort/install-over-ssh`, from a fresh `main`. One PR: the script, one small app change,
and the setup doc. No change to data formats.

## Why

Jon, 2026-12-07: "The install script triggers a UI prompt to quit existing Vinyl Fever, which means
I have to run them on the Mini over screen sharing rather than SSH."

**What the script does today (architect, read-only, `scripts/install-vinyl-fever` at `cdac1f9`):**

- **Is it running?** `osascript` asks System Events to count the
  `com.jonphillips.vinylfever` processes that aren't background-only. This skips the windowless
  `--poll-listening` run. From SSH, that Apple Event needs an Automation grant for the SSH
  session, and the first try prompts on the mini's screen.
- **Confirm:** `display dialog "Vinyl Fever is running. Quit it…"` appears on the mini's screen
  and blocks until someone clicks.
- **Quit:** `tell application id "com.jonphillips.vinylfever" to quit` is another Apple Event,
  with the same grant problem.
- **Reopen:** `open /Applications/VinylFever.app`. From SSH, while `jon` is logged in at the
  console (always, on the mini), it launches into that session. Keep it.

## Changes

- **Find the app with `ps`, not Apple Events.** The GUI app is a
  `/Applications/VinylFever.app/Contents/MacOS/VinylFever` process whose arguments don't include
  `--poll-listening`. The windowless poll run has the same executable and that argument. Put this
  in one shell function that returns the PIDs, and keep the `VF_INSTALL_RUNNING_COUNT` test hook
  working through it. Delete `automation_message` and the System Events call.
- **Quit with SIGTERM, and the app quits as it normally would.** The Mac app installs a
  `DispatchSourceSignal` for `SIGTERM` at launch (`signal(SIGTERM, SIG_IGN)` first, then the
  source on the main queue). It calls `NSApplication.shared.terminate(nil)`, so termination takes
  the same path as ⌘Q. Install it only in the GUI launch, not in the `--poll-listening` path. The
  script sends `kill -TERM` to the GUI PIDs and waits up to 30 seconds, as today. If the app is
  still running after that, it fails with the same message as today. It never sends `SIGKILL`.
- **Confirm on the terminal, not the screen.**
  - `--yes` skips confirmation.
  - Without it, when stdin is a terminal: `Vinyl Fever is running on <host>. Quit it to install
    <build>? [y/N]`. Anything but `y` cancels, and nothing is staged.
  - Without it, when stdin isn't a terminal (an agent, a pipe): fail with
    `Vinyl Fever is running; rerun with --yes to quit it`, before anything is staged.
  - Delete the `display dialog`.
- **Signing over SSH.** If `xcodebuild`'s log shows `errSecInternalComponent` (the login keychain
  is locked in an SSH session), stop and print
  `Unlock the login keychain for this SSH session: security unlock-keychain ~/Library/Keychains/login.keychain-db`,
  then exit non-zero. Don't unlock it from the script.
- **`-n` (the dry-run plan)** describes the new steps.
- **Docs:** `docs/setup/README.md` (the Build Mac section) says the install runs over SSH as
  `scripts/install-vinyl-fever --yes`, with the keychain line. `scripts/README.md`'s entry
  mentions `--yes`.

## DoD

- Script tests, through the existing test hooks or a new `VF_INSTALL_PS_OUTPUT` fixture:
  - a `ps` listing with only the poll run counts as not running;
  - the GUI app plus the poll run counts as one;
  - with no terminal and no `--yes`, the script refuses before staging;
  - with `--yes`, it doesn't prompt.
- An app test, or a test of a pure helper: the SIGTERM handler is installed for a GUI launch and
  not for `--poll-listening`.
- `scripts/install-vinyl-fever -n` prints the new plan.
- Green per [../verification.md](../../verification.md).
- **Gate (Jon, from the iPad or laptop over SSH, with nobody at the mini):** with Vinyl Fever
  open on the mini, run `scripts/install-vinyl-fever --yes`. No prompt appears on the mini (check
  afterwards over screen sharing). The app quits, the new build installs, MCP smoke passes, and
  Vinyl Fever is open again on the mini.

## Decisions

Merging this plan PR approves them.

1. **SIGTERM, routed through ⌘Q's path (architect, 2026-12-07).** A plain `kill` would end the app
   mid-write. SQLite survives that, but a file operation in flight might not. Routing the signal
   through `terminate(nil)` gives the same shutdown as quitting by hand, with no Apple Events and
   no permission grant.
2. **Consent stays, and moves to where Jon is (architect, 2026-12-07).** Quitting the app is still
   something Jon agrees to, at the terminal or with `--yes`. It's never inferred from the absence of
   a screen.
3. **The script doesn't unlock the keychain (architect, 2026-12-07).** It would need Jon's password.
   It says what to run and stops.
