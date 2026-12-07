# Next Up — Install Vinyl Fever over SSH

**Slices:** effort
**Briefs:** docs/efforts/install-over-ssh.md
**Done when:** per the brief's DoD. `scripts/install-vinyl-fever` finds the GUI app with `ps` (ignoring the `--poll-listening` run), quits it with `kill -TERM`, which the Mac app routes through `NSApplication.terminate`, and confirms on the terminal or with `--yes`. It refuses without either when there's no terminal. It uses no System Events or `display dialog`, and prints the keychain-unlock line on `errSecInternalComponent`. The setup and scripts docs say how to install over SSH. Green per `docs/verification.md`. Closeout records the SSH install as the owed gate.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Keep the rollback, smoke, tunnel restart, and reopen steps as they are. Only the detect, confirm, and quit steps change.
