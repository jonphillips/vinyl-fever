# TestFlight

Vinyl Fever's iPhone companion can be updated through internal TestFlight without having the
phone beside the Mac. This is an iPhone-only release; the Mac app still runs from Xcode. The app
has no CloudKit container, so its data and iCloud Drive folder do not change.

## One-time setup

1. **Allow CI to clone jon-platform.** Run `~/code/jon-platform/scripts/platform-pat set vinyl-fever`
   and paste the jon-platform PAT. The script checks that it can read jon-platform.
2. **Create the iOS app record in App Store Connect.** Use bundle ID
   `com.jonphillips.vinylfever` and add Jon to an internal TestFlight group. If the name
   *Vinyl Fever* is taken, use *Vinyl Fever Companion*; the home-screen name stays *Vinyl Fever*.
3. **Make the first release** on the mini, in a Remote Control session or in `tmux` after
   unlocking the login Keychain:

   ```sh
   cd ~/code/vinyl-fever
   testflight --dry-run
   testflight
   ```

4. **Install the renewal agent** on the mini, adding Vinyl Fever to the existing app list:

   ```sh
   ~/code/jon-platform/scripts/testflight-renew install --to HANDLE \
     ~/code/fit-happens ~/code/galavant ~/code/yes-chef ~/code/vinyl-fever
   ```

   Replace `HANDLE` with Jon's phone number in `+1…` form. The mini sends its own iMessage
   report when a renewal runs.
5. **Add the one-tap Shortcut.** On the iPad, create a *Run Script Over SSH* action using its SSH
   key and run `~/code/jon-platform/scripts/testflight-renew request vinyl-fever`. The action
   queues the release; the mini's agent builds and reports the result.

## Renewal

TestFlight builds stop launching 90 days after upload. The mini checks daily and renews 14 days
before expiry. A release from any Mac resets the deadline. The Shortcut can request a renewal
when Jon wants an update sooner.
