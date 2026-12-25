# Device passes

**Status:** Jon's list of owed real-device gates and held setup steps (jon-platform ADR-0005 D1).
**Summary:** Everything Jon owes before a slice counts as verified, in one place. `NEXT_UP.md`'s
**Owed** line points here, and `jon-platform/scripts/outstanding` lists the sections.

The executor never reads this file. A gate's full steps live in its milestone's slice section,
and this list names it and says where. When a gate passes, its line is deleted here and the pass
goes in `DONE-LOG.md`.

## Device gates owed

Triaged on 2026-12-12 (jon-platform `docs/reviews/2026-12-12-device-pass-triage.md`): only gates that need
two devices, a locked phone, the car, an unattended Mac, or time stay here. Layout and feel checks lapsed into
daily use, and checks a file can answer moved to *Read from the files*, below.

- **Listening settings: the two-Mac check.** (risk) With Settings open on the laptop, a takeover on the other Mac
  shows there at once ([listening-settings-refresh](efforts/archive/listening-settings-refresh.md)). Run sheet 1.3.
- **M20 S1, M20 S2:** (risk) the locked-phone and CarPlay writes only: a Music Feedback note and Why This Song with
  the phone locked (step 5 of each), and a Music Feedback note through CarPlay, S0's unprobed write
  ([M20](milestones/M20-music-feedback-intent.md)). Run sheet 3.2 and 4.2.
- **M27 S2:** (risk) steps 7 and 8 only, CarPlay and AirPods: the DJ's voice through the car with *Its own* and
  *With the music*, and three songs announced with the phone locked, with no stall. S3 is planned from this
  gate ([M27](milestones/M27-the-dj.md)). Run sheet 3.1 and 4.1.
- **phone-says-offline:** (risk) Catchup in Airplane Mode shows one grey Offline line, Play All explains, and
  reconnecting clears it ([brief](efforts/archive/phone-says-offline.md)). Run sheet 2.1.
- **testflight-for-the-phone:** (risk) away from home, the Shortcut puts a new build in TestFlight
  ([brief](efforts/archive/testflight-for-the-phone.md)). Run sheet 5.1.
- **copy-collections-from-another-mac:** (risk) The laptop and the mini, over two days. On the laptop, add a test collection and quit Vinyl Fever. The next day, open Vinyl Fever on the laptop so its daily backup runs. On the mini, Settings → Backups → Copy Collections from Another Mac… → Jon_MBP shows the new date and 1 new collection → Copy → it appears in Collections. Delete the test collection on both Macs. ([brief](efforts/archive/copy-collections-from-another-mac.md))
- **review-keeps-from-phone:** (risk) TestFlight, iPhone, with nobody at the Mac. In a staged playlist, keep a song and tap Done listening → the Work-chat monitor's review counts that keep (if the monitor no longer runs, ask the chat for the review, and tell the architect). Under it, Your reaction → save a sentence → in a new chat, taste_notes for that playlist finds it. ([brief](efforts/archive/review-keeps-from-phone.md))
- **finish-new-music-week:** (risk) finishing a week in chat updates the snapshot with nobody at the Mac, and a phone
  keep counts in the review ([brief](efforts/archive/finish-new-music-week.md)). Run sheet 2.2.
- **M24 S5:** (risk) TestFlight, the laptop then the iPhone. In Music on the laptop, delete Brooklyn After Dark → once it's gone from Music on the iPhone, pull to refresh Vinyl Fever's playlists there → it's under Archived. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **Live Shows on the Mac:** (risk) one pass for M28 and live-shows-fix-a-row: the Kenny Loggins show opens with its
  titles, row 25 takes a title, Remove Song… trashes it, Import runs to In Music, and Clean Up & Close removes
  `Working/` and `Output/` ([brief](efforts/archive/live-shows-fix-a-row.md),
  [M28](milestones/archive/M28-live-show-window.md)). Run sheet 1.4.
- **phone-rereads-kept-playlists:** (risk) TestFlight, Mac then iPhone. Do not quit Vinyl Fever on the iPhone. Open a finished New Music Weekly and note its “you kept” line → note the current count; add one not-yet-kept song from that weekly to its year’s Selections playlist on the Mac → the song appears in Music on iPhone; pull to refresh the weekly playlist on iPhone → the green segment and “you kept” count each increase by one. ([brief](efforts/archive/phone-rereads-kept-playlists.md))
- **chat-source-links:** (feel) TestFlight, iPhone. Open a New Music Weekly whose chat extras cite a source → the site name reads well, tinted under the extra's why → tap it → the article opens in Safari. ([brief](efforts/archive/chat-source-links.md))
- **Install Mac App Dispatch 2:** (risk) From the laptop, SSH to the mini with Vinyl Fever open and nobody at its screen. In `~/code/vinyl-fever` on `main`, run `scripts/install-vinyl-fever --yes` → no screen prompt; Vinyl Fever quits, installs, passes MCP smoke, and reopens. ([brief](../../jon-platform/docs/efforts/archive/install-mac-app.md#dispatch-2--vinyl-fever-adopts-it))
- **artist-plays-export:** (risk) Phillips-Mini, after installing this build. Refresh the library in Vinyl Fever → Finder shows iCloud Drive / jon-platform / Vinyl Fever / Exports / artist-plays.json with today’s generatedAt and a frequently played artist near the top with their Selections years. ([brief](efforts/archive/artist-plays-export.md))
- **Imports lose nothing:** (risk) On the Mac, with this PR merged and the app rebuilt, open Collections and pick an album with a song already in Music and no title recipe. Drop a copy of that song and one new song on it → both are listed in the Append Preview. Choose Append to Music → the old song reads Already present, the new one Imported (not Dropped), and Music gains only the new one. Then drop a text file renamed to `.mp3` → it's listed under Left out, and its minus button removes it.

## Read from the files (the architect)

No sitting: the architect reads these on the mini and deletes each line with a DONE-LOG note. Jon's part, if
any, is named.

- **M17 S2:** a finished week (2026-11-20's) in `kept_and_passed` matches the ledger and the snapshot
  ([M17](milestones/archive/M17-taste-intelligence.md)).
- **M18 S2:** `taste_baselines` for the 2026-11-27 picks (readable from 2026-12-11) and the 2026-12-04 picks
  (from 2026-12-18). Jon says only whether the result matches what happened. Its result decides M18 S3
  ([M18](milestones/M18-taste-outcomes.md)).
- **M25 S5:** the 2026-12-11 Friday run made **New Music Weekly — 2026-12-11** unattended by noon, with no
  separate "Five Apple Missed" playlist (`playlist-creations`, the recommendations ledger)
  ([M25](milestones/archive/M25-weekly-triage.md)).
- **evicted-icloud-writes:** the week's run wrote its picks to an evicted recommendations file, and
  `recommendation_outcomes` lists the batch ([brief](efforts/archive/evicted-icloud-writes.md)).
- **shared-icloud-folder Dispatch 1:** the folder layout and backups. Whether the phone asks for folder access
  lapsed into daily use ([brief](efforts/archive/shared-icloud-folder.md)).
- **M24 S3, M24 S4:** the next staged playlist with a live upload has `upload: true` on that song only, and the
  next dismissed Needs you playlist writes its `dismissed` line ([M24](milestones/archive/M24-phone-finishes-playlists.md)).
- **review-keeps-from-phone, unprompted taste notes:** two unprompted statements in a new Work chat arrive
  word for word in `notes-chat-<host>.jsonl`. Jon makes the statements whenever he next talks taste
  ([brief](efforts/archive/review-keeps-from-phone.md)).
- **Listening settings, Poll now:** the poller's run log shows the polling Mac's hourly runs and no gap.

## Setup steps held for Jon

- **M25 S2, when you make it:** the mini's Messages Apple ID (jon-platform `docs/always-on-mac.md`
  Phase 2 step 8). The same sender serves the TestFlight renewal and Vinyl Fever's alerts. Then set the phone
  number in Settings → Listening History, send the test message, and stage an unfindable song: the iMessage
  arrives ([M25](milestones/archive/M25-weekly-triage.md)).
- **Before M20 S1's gate:** the one-action "VF Music Feedback" shortcut, picked in Control
  Center on both devices (M20 *Prerequisites*). TestFlight is done: `main` is build 273.
- **After M20 S1's gate:** point Siri's "Music Feedback" at the intent, and Control Center at
  "Music Feedback" (M20 *Prerequisites*).
- **Fix the laptop's Time Machine:** the SMB share on `PhillipsWest` doesn't mount
  ([M19](milestones/archive/M19-backups.md), its one unticked box). Delete this line if it's
  already fixed.
- **Waiting on the chat, not on a device:** M17 S3 (a car note read back word for word, once M20's CarPlay
  write passes) and M18 S8 (steps 1 and 2 when `check_tracks` shows open questions again)
  ([M18](milestones/M18-taste-outcomes.md)).

## Run sheet

The gates above, as five sittings, rewritten 2026-12-12 after the triage. Each step ends with the gates it
serves, and a gate clears once every step that names it passes. Report a sitting as "all pass", or give the step
numbers that didn't, with a screenshot. The architect then deletes the cleared lines in a plan PR, with a DONE-LOG
note. Steps are written as paragraphs, not a list, so `jon-todo` counts only the gates.

### 1 · The Macs (laptop and mini, about 30 minutes, plus a next-day step)

**1.1** From the laptop, SSH to the mini, with Vinyl Fever open there and nobody at its screen. In
`~/code/vinyl-fever` on `main`: `scripts/install-vinyl-fever --yes` → no prompt on the mini's screen; the app quits
normally, installs, passes the MCP smoke check, and reopens. *(Install Mac App Dispatch 2)*

**1.2** On the laptop, install from `main` the same way. *(needed by 1.3–1.5)*

**1.3** The laptop's Settings → Listening → take over. On the mini (Screen Sharing), take it back. Click back
into the laptop's Settings → within a moment, without relaunching, it shows the mini holding the lease. **Leave
the mini holding it**: it's the Mac that polls. *(Listening settings)*

**1.4** Live Shows → open the Kenny Loggins 1982-12-12 Austin folder → 25 rows with their titles, without a click.
Type "Outro" into row 25's title and press Return → the problem clears and Import to Music… enables. Right-click
row 25 → Remove Song… names `25 unknown.flac` and "Outro" → Move to Trash → 24 rows, no problem, and the file is in
the Trash. Close and reopen the show → the titles return. Import to Music… → the steps run to In Music. Clean Up &
Close → `Working/` and `Output/` are gone and the originals remain. *(Live Shows on the Mac)*

**1.5** On the mini: Settings → Backups → Copy Collections from Another Mac… → Jon_MBP appears with its date, the
preview says nothing is new, and Copy is disabled. On the laptop, add a test collection and quit Vinyl Fever. The
next day, open Vinyl Fever on the laptop so its daily backup runs. On the mini, the sheet shows the new date and 1
new collection → Copy → it appears in Collections. Delete the test collection on both Macs: on the mini,
right-click its tile → Delete Collection… → Delete; on the laptop, select it and press ⌫ → Delete. Songs you
dropped on it stay in Music. *(copy-collections-from-another-mac)*

### 2 · The iPhone and the chat (about 30 minutes, after 1.1)

**2.1** Airplane Mode, Wi-Fi off → Catchup shows the saved list with one grey Offline line and no red error. Play
All → the connection message, and nothing plays. Save a note. Reconnect without pulling → Offline clears, the
artwork fills, and Play All starts. *(phone-says-offline)*

**2.2** On the phone, keep a song from this week's New Music. Then, in a new Work chat, tell the chat "I finished
this week's New Music." → it records that without asking you to confirm. Without anyone touching a Mac, the
snapshot is newer within about two minutes, and the chat's review counts the phone keep within five minutes. If
it doesn't, say how long the library took to sync. *(finish-new-music-week)*

**2.3** In a staged playlist, keep a song on the phone and tap Done listening → the Work-chat monitor's review
counts that keep. (If the monitor no longer runs, ask the chat for the review, and tell the architect.) On *Pop
with Bite*, tap Not done, then Done listening → the new review counts your keeps. Under it, Your reaction → save a
sentence → it shows on the phone, and `taste_notes` for *Pop with Bite* in a new chat finds it.
*(review-keeps-from-phone)*

**2.4** On the laptop, Vinyl Fever → Playlists → *Brooklyn After Dark* says it was created on the iPhone. In
Music, delete it → it moves to Archived. *(M24 S5)*

### 3 · A walk (AirPods, phone locked, about 20 minutes)

**3.1** DJ on, Setup → DJ voice → Voice output *With the music*. Play a playlist, lock the phone, and pocket it →
for three songs, each one is announced and then resumes, with no stall or freeze. *(M27 S2 step 8)*

**3.2** Still locked: with a known song playing, leave a Music Feedback note → it's saved on that song. Ask Why
This Song → it answers. *(M20 S1 step 5, M20 S2 step 5)*

### 4 · A drive (CarPlay; change settings while parked)

**4.1** DJ on, Voice output *Its own*. Note where the voice plays. Then switch to *With the music* → the voice and
the songs both play through the car, and each song resumes after its announcement. *(M27 S2 step 7)*

**4.2** On a New Music song, ask Siri for Music Feedback through CarPlay and say a sentence you'll recognize → it's
saved. (The architect reads it back from `taste_notes`, which also clears M17 S3.) *(M20 S1 step 5)*

### 5 · Away from home

**5.1** Tap the TestFlight Shortcut → a new build arrives in TestFlight. Its iMessage report waits on the mini's
Messages Apple ID (held, above). *(testflight-for-the-phone)*
