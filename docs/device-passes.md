# Device passes

**Status:** Jon's list of owed real-device gates and held setup steps (jon-platform ADR-0005 D1).
**Summary:** Everything Jon owes before a slice counts as verified, in one place. `NEXT_UP.md`'s
**Owed** line points here, and `jon-platform/scripts/outstanding` lists the sections.

The executor never reads this file. A gate's full steps live in its milestone's slice section,
and this list names it and says where. When a gate passes, its line is deleted here and the pass
goes in `DONE-LOG.md`.

## Device gates owed

- **Listening settings: the two-Mac check.**
- **M17 S2:** two mini-saved weeks, then Jon checks a finished week
  ([M17](milestones/archive/M17-taste-intelligence.md)).
- **M17 S3:** a Music Feedback note in the car, read back word for word, then a playlist note.
  M18's prerequisites carry it too ([M18](milestones/M18-taste-outcomes.md)).
- **M18 S2:** for two New Music weeks, chat picks before listening, then read `taste_baselines`
  after 14 days, or once Jon finishes the week in chat
  ([finish-new-music-week](efforts/archive/finish-new-music-week.md)). Staging passed 2026-10-28
  ([M18](milestones/M18-taste-outcomes.md)).
- **M18 S7:** create an inbox playlist, confirm it's pending immediately, then confirm its Music
  ID is adopted after sync and refresh.
- **M18 S8:** replaces S6's steps 2–4. It needs two open questions. The soft-vocal pair was
  answered 2026-10-29, so it waits for the chat to record new ones.
- **M20 S1:** six steps, after install on the iPad and iPhone. Step 5 covers S0's unprobed
  CarPlay write ([M20](milestones/M20-music-feedback-intent.md)).
- **M20 S2:** seven steps, after install on iPhone or iPad: the two why-with-reason songs, the
  without-reason song, the unrecommended song, one locked/CarPlay run, the repeated-Cancel
  check, and an unpicked New Music song.

- **M21 S1:** four steps on the iPad and the iPhone: the list, *2023 Selections*, *Rolling Stone's 200…*, and Setup still working. It can run with S2 and S3's gates ([M21](milestones/archive/M21-playlists-view.md)).
- **M21 S2:** six steps on the iPad or iPhone: artwork, starting playback from a tapped song, and switching between two playlists on iPad; playing a “Sounds like” song then resuming the playlist; Lock Screen continuation; scroll performance and unavailable songs; renamed staged playlist fallback; and confirming plays appear in `recent_listening` after the next hourly poll ([M21](milestones/archive/M21-playlists-view.md)).
- **M21 S3:** five steps on the iPad or iPhone: Keep a 2020+ song and confirm Vinyl Fever Keepers and its year's Selections in Music; Keep a pre-2020 song and confirm only Vinyl Fever Keepers; open Keep again and confirm “Already there”; confirm subscription and Apple playlists never appear; refresh the laptop snapshot and confirm `kept_and_passed` lists both songs as kept in a new chat ([M21](milestones/archive/M21-playlists-view.md)).
- **M21 S4:** four steps on the iPad or iPhone: leave typed and dictated notes on two songs in *2023 Selections* and confirm both appear under their songs; confirm `taste_notes` returns both word for word on the right songs in a new chat; confirm an earlier Music Feedback note appears under its song; confirm “Cancel” saves nothing ([M21](milestones/archive/M21-playlists-view.md)).
- **M22 S1:** on iPhone and iPad in *2023 Selections*, confirm the title has full width and Play, Keep, and Note fit as labeled capsules on their own row; keep a song and confirm Keep reads Kept in green; confirm a song note is serif italic beside a rule while `why` stays in the body font. “You asked” in serif italic is checked by S4 step 1 on a newly staged playlist ([M22](milestones/archive/M22-playlist-progress.md)).
- **M22 S2:** on iPhone and iPad, confirm *2023 Selections*' bar matches what you've heard and kept; verify a song kept directly in Music shows Kept with all keeper playlist names, a played unkept song shows Passed, and an unheard song shows Not heard yet; after the hourly poll, pull to refresh and confirm a newly played song is Passed and the bar grows; check recent kept songs against `kept_and_passed` in a new chat ([M22](milestones/archive/M22-playlist-progress.md)).
- **M22 S3:** on iPhone and iPad, delete a staged playlist you're done with in Music, pull to refresh, and confirm it's under Archived with “No longer in your Music library.” and its songs still play; have the chat stage a new playlist and confirm it's under Active straight away; confirm Active opens by default and both segment counts are right ([M22](milestones/archive/M22-playlist-progress.md)).
- **M22 S4:** install the Mac build, start a new chat so it refreshes the tool list, stage a playlist, and confirm the app shows the exact request under “You asked” with the chat description in plain type above it; confirm *Sam Fender — Manchester 2027 Catch-Up* shows its older request under “Request” in plain type ([M22](milestones/archive/M22-playlist-progress.md)).
- **M23 S1:** failed 2026-11-02: the Work chat saved Jon's two statements only after he asked about the rule. Re-run as part of [review-keeps-from-phone](efforts/archive/review-keeps-from-phone.md)'s gate.
- **review-keeps-from-phone:** Phone outcomes: on iPhone, keep a staged song, tap Done listening without opening Mac Vinyl Fever, and confirm the monitor review counts the keep. On Pop with Bite, tap Not done then Done listening, confirm the new review counts keeps, save Your reaction, and find it via taste_notes. ([brief](efforts/archive/review-keeps-from-phone.md))
- **review-keeps-from-phone:** Unprompted taste notes: after install, quit and reopen ChatGPT, then make two unprompted taste statements in a new Work chat. Verify both strings arrive word for word in notes-chat-<host>.jsonl and each reply confirms it is saved. ([brief](efforts/archive/review-keeps-from-phone.md))
- **evicted-icloud-writes:** After installation, evict the recommendations JSONL file; ask chat to record New Music picks and confirm recorded: true plus the batch in recommendation_outcomes. ([brief](efforts/archive/evicted-icloud-writes.md))
- **finish-new-music-week:** After installing on the Mac, finish a live New Music week in a new chat; confirm the snapshot updates without touching the Mac, then confirm a keep synced from the phone appears in the review outcomes. ([brief](efforts/archive/finish-new-music-week.md))
- **M24 S1, M24 S2:** On iPhone and iPad, start 2023 Selections and confirm artwork, previous/play-pause/next, Lock Screen pause tracking, playback started in Music, queue-clear hiding, and no overlap with the last song. On iPhone, confirm a Siri note reads Noted, a newly saved note updates immediately, and an unnoted song still reads Note. Jon takes one screenshot on each device. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **M24 S3, M24 S4:** Install and start a new chat; stage a playlist with one live upload; confirm only that track has upload: true and the artist-alias mirror exists in iCloud; create it on the Mac and confirm the created line; stage and dismiss a second playlist and confirm its dismissed line. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **M24 S5:** Away from the Mac, with the laptop awake: ask ChatGPT on iPhone to stage a short playlist with one live upload; refresh and create it in Music, choose or skip ambiguous songs, confirm the upload match and playback/player strip; back at Mac confirm the inbox is filed and the playlist role appears; the next day delete the playlist in Music and confirm it moves to Archived. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **phone-remembers-shelf:** After install, force-quit and relaunch to confirm the shelf, Active/Archived counts, and progress appear immediately; keep a song and relaunch to confirm it remains kept; delete a finished playlist in Music and confirm it moves from Active to Archived after refresh. ([brief](efforts/archive/phone-remembers-shelf.md))
- **bad-tracks-and-slow-music:** Install on Mac and iPhone. On iPhone, Keep on a staged song lists Undeniable; refresh the shelf and confirm progress updates. On Mac, Settings shows no resolved 2026-11-03 warning, then leave the app open for over an hour and confirm the library snapshot refreshes (inspect library-snapshot logs if it does not). ([brief](efforts/archive/bad-tracks-and-slow-music.md))
- **chat-writeups-on-phone:** In a new ChatGPT conversation, stage a playlist and verify on iPhone that each label, fact, paragraph, and heading matches the chat; check an older playlist and review tags. ([brief](efforts/archive/chat-writeups-on-phone.md))
- **album-title-fills-show-fields:** After the Mac install, parse Dave Hause - Live from Chicago 2026 and confirm Date, Venue, Location, and Plan Album. Clear Venue, edit Album to a different venue, press Return, and confirm Venue fills while Date and Location stay unchanged. ([brief](efforts/archive/album-title-fills-show-fields.md))
- **M25 S1:** Install on the mini. From the phone's ChatGPT, stage a short playlist that's easy to match: within two minutes it's in Music without touching a device, and the phone shows it Active. Stage one with a song that can't be found: the phone shows Needs you, then finish it there. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S2:** Held until the mini's Messages Apple ID exists: set the phone number in Settings → Listening History, send the test message and confirm it alerts the phone, then repeat the unfound-song staging and confirm the iMessage arrives. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S4:** On iPhone, Catchup lists songs from the five tracked lists with their sources; play one and confirm it disappears after the next poll; keep one and confirm it disappears after refresh. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S3:** Follow Antidote, ALT-CTRL, Breaking Alternative, Pop Deluxe, and AltPop in Music and label each `tracked`; the following day, the tracked log has one snapshot line for each. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S5:** Set up (Jon, 2026-12-07): the ChatGPT scheduled task *Predict New Music Keepers* is in place per [setup/new-music-weekly.md](setup/new-music-weekly.md), and the mini runs `cdac1f9`, whose `vf-mcp` serves the new Weekly instructions. Owed: on Friday 2026-12-11, with nobody at the mini, confirm the unattended run puts **New Music Weekly — YYYY-MM-DD** (Apple's 25, then the extras) in Music and on the phone by noon, with no separate "Five Apple Missed" playlist. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S6:** On the iPhone, confirm Friday's Weekly shows the 25 Apple tracks, the notes, and the extras labeled Chat's pick; play an extra, tap Done listening, then confirm the reveal matches recommendation_outcomes in a new chat. ([M25](milestones/archive/M25-weekly-triage.md))
- **catchup-starts-from-one-song:** After installing on iPhone: relaunch and confirm Catchup appears at once; play the top song and verify playback starts within a few seconds and Up Next fills; play a middle song, then Play All; with Vinyl Fever force-quit, say Hey Siri, Vinyl Fever Catchup and verify playback and the spoken starting song; verify a Shortcut named Catchup works by voice and from the Action button; report any skipped songs by title. ([brief](efforts/archive/catchup-starts-from-one-song.md))
- **testflight-for-the-phone:** Install the TestFlight build over Xcode; confirm the shelf and Catchup open without a folder prompt and Siri Catchup still plays. Away from home, tap the Shortcut and confirm a new build arrives in TestFlight with its iMessage report. ([brief](efforts/archive/testflight-for-the-phone.md))
- **catchup-remembers-where-you-left-off:** On iPhone, verify automatic play-through marking while leaving the current song unmarked, marking on return after suspension, manual mark-through and unmark, persistence after relaunch with unplayed-only Play All, and next-day refresh pruning. ([brief](efforts/archive/catchup-remembers-where-you-left-off.md))
- **shared-icloud-folder Dispatch 1:** On the Mac, confirm iCloud Drive has no top-level Vinyl Fever folder and jon-platform/Vinyl Fever contains Backups, Listening, Probes, and Taste Intelligence; the next daily backup and hourly fetch land there. Record a chat taste note and confirm Taste Intelligence receives it. On iPhone, confirm Shelf and Catchup load and Music Feedback writes under the new folder with no old folder recreated; report whether folder access is requested. Update the old Music Feedback shortcut path if it still appends directly to notes.jsonl. ([brief](efforts/archive/shared-icloud-folder.md))
- **M26 S1:** On iPhone, open the player from the now-playing bar and swipe it down; seek, pause and resume to check the artwork animation; route Music audio to an AirPlay speaker and back; save a Note and confirm source now-playing and catalog ID; open Why This Song. On iPad, confirm artwork and controls sit side by side. ([M26](milestones/archive/M26-full-screen-player.md))
- **M26 S2:** On iPhone, check synced lyrics keep time, manual scrolling pauses and resumes, tapping a lyric seeks, and changing songs replaces lyrics. Check plain and instrumental results, a no-match Open in Music fallback, and an offline failure followed by a successful retry. Record how many New Music Weekly songs have synced lyrics, plain lyrics, or none. ([M26](milestones/archive/M26-full-screen-player.md))
- **M26 S3:** On iPhone, open Up Next from a Vinyl Fever playlist: confirm the explanation and Open in Music action, verify shuffle and repeat in Music, then enable shuffle in Music and reopen Up Next to confirm its toggle reflects Music's state. ([M26](milestones/archive/M26-full-screen-player.md))
- **phone-says-offline:** On iPhone, in Airplane Mode with Wi-Fi off, open Catchup and confirm the saved list shows one grey Offline line and no red error; tap Play All and confirm the connection message appears without playback; save a note; reconnect without pulling and confirm Offline clears, artwork fills, and Play All starts. ([brief](efforts/archive/phone-says-offline.md))
- **M27 S0:** On iPhone with AirPods outdoors, run the arm M and arm A walks in M27 S0, including both speech styles, keep-awake comparison, AirPods skip, pause and resume, and Siri interruption. Report announcement accuracy, voice quality, battery use, ducking behavior, and which player and style to keep. ([M27](milestones/M27-the-dj.md))
- **M27 S0b:** Jon reruns S0 walks 1–4 with an interruption during walk 1; the architect checks arm A playback and post-interruption heartbeats in the probe file. ([M27](milestones/M27-the-dj.md))
- **M27 S0c:** On iPhone with AirPods, in arm A both styles keep music playing (or resume it after Pause, then play) after each announcement while the app stays responsive; arm M retains its S0 behavior. ([M27](milestones/M27-the-dj.md))
- **M27 S0d:** On iPhone with AirPods and the phone locked, run arm A in both styles through at least one queue replacement. Confirm music continues after each announcement, the app stays responsive, and Analytics Data has no RemotePlayerService crash. ([M27](milestones/M27-the-dj.md))
- **M27 S0e:** Arm A, pass the 10th song twice: once letting it end and once skipping it; confirm each time that song 11 is from the next batch. ([M27](milestones/M27-the-dj.md))
- **M27 S1:** With DJ on, play Catchup locked for 30 minutes past song 10; verify announcements and batch handoff, bar and full screen playback with lyrics and transport, Play Next, Music Feedback and Why This Song, then DJ off and confirm playlists play through Music. ([M27](milestones/M27-the-dj.md))
- **effort:** On iPhone: with the default off, set New Music Weekly to DJ on, play it, and verify the first announcement and another playlist playing through Music. With the default on, set Catchup to DJ off and invoke Play Catchup by voice; verify Music plays it. Next Friday, verify the shelf shows the combined 25 New Music songs and extras playlist and that Play starts it with the DJ. ([brief](efforts/archive/weekly-with-the-dj.md))
- **Install Vinyl Fever over SSH:** With Vinyl Fever open on the mini, run scripts/install-vinyl-fever --yes over SSH with nobody at the mini; confirm no on-screen prompt, normal quit, install, MCP smoke, and reopen. ([brief](efforts/archive/install-over-ssh.md))
- **kept-in-any-playlist:** On the phone, file a song from a staged playlist into a playlist Jon made that is not Keepers or Selections (for example Power Pop); pull to refresh and confirm it shows as kept with that playlist name, then pull again and confirm the refresh is quick. ([brief](efforts/archive/kept-in-any-playlist.md))
## Setup steps held for Jon

- **M25, any time:** follow Antidote, ALT-CTRL, Breaking Alternative, Pop Deluxe, and AltPop in
  Music if you don't already. Once S3 ships, label them `tracked` in Settings → Taste → Playlist
  Roles ([M25](milestones/archive/M25-weekly-triage.md)).
- **M25 S2, when you make it:** the mini's Messages Apple ID (jon-platform `docs/always-on-mac.md`
  Phase 2 step 8). The same sender serves the TestFlight renewal and Vinyl Fever's alerts.
- **Before M20 S1's gate:** the one-action "VF Music Feedback" shortcut, picked in Control
  Center on both devices; and TestFlight for the iPhone companion (M20 *Prerequisites*).
- **After M20 S1's gate:** point Siri's "Music Feedback" at the intent, and Control Center at
  "Music Feedback" (M20 *Prerequisites*).
- **Stop Music Feedback writing empty lines** (M18 Decision 16): in the shortcut, stop without
  writing when the dictation is empty or "Cancel" (M18 *Prerequisites*).
- **Fix the laptop's Time Machine:** the SMB share on `PhillipsWest` doesn't mount
  ([M19](milestones/archive/M19-backups.md), its one unticked box). Delete this line if it's
  already fixed.
