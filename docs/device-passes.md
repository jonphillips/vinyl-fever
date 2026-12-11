# Device passes

**Status:** Jon's list of owed real-device gates and held setup steps (jon-platform ADR-0005 D1).
**Summary:** Everything Jon owes before a slice counts as verified, in one place. `NEXT_UP.md`'s
**Owed** line points here, and `jon-platform/scripts/outstanding` lists the sections.

The executor never reads this file. A gate's full steps live in its milestone's slice section,
and this list names it and says where. When a gate passes, its line is deleted here and the pass
goes in `DONE-LOG.md`.

## Device gates owed

- **Listening settings: the two-Mac check.** Steps 1–3 of the device check: with Settings open on
  the laptop, a takeover on the other Mac shows there at once, and Poll now goes. Step 4's poller
  app is retired ([listening-settings-refresh](efforts/archive/listening-settings-refresh.md)).
- **M17 S2:** the mini saved two weeks (2026-10-30). Jon checks a finished week in `kept_and_passed`
  ([M17](milestones/archive/M17-taste-intelligence.md)).
- **M17 S3:** a Music Feedback note in the car, read back word for word. The playlist note is
  done (the chat saved several, 2026-12-07).
  M18's prerequisites carry it too ([M18](milestones/M18-taste-outcomes.md)).
- **M18 S2:** for two New Music weeks, chat picks before listening (the Friday run picked for
  2026-11-27 and 2026-12-04), then read `taste_baselines`
  after 14 days, or once Jon finishes the week in chat
  ([finish-new-music-week](efforts/archive/finish-new-music-week.md)). Staging passed 2026-10-28
  ([M18](milestones/M18-taste-outcomes.md)).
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
- **review-keeps-from-phone:** Phone outcomes: on iPhone, keep a staged song, tap Done listening without opening Mac Vinyl Fever, and confirm the monitor review counts the keep. On Pop with Bite, tap Not done then Done listening, confirm the new review counts keeps, save Your reaction, and find it via taste_notes. ([brief](efforts/archive/review-keeps-from-phone.md))
- **review-keeps-from-phone:** Unprompted taste notes, replacing M23 S1's failed gate: after install, quit and reopen ChatGPT, then make two unprompted taste statements in a new Work chat. Verify both strings arrive word for word in notes-chat-<host>.jsonl and each reply confirms it is saved. ([brief](efforts/archive/review-keeps-from-phone.md))
- **evicted-icloud-writes:** On the mini, before a Friday run, evict `recommendations/Phillips_Mini.jsonl` (now in the jon-platform iCloud container); the run records its picks and `recommendation_outcomes` lists the batch. ([brief](efforts/archive/evicted-icloud-writes.md))
- **finish-new-music-week:** After installing on the Mac, finish a live New Music week in a new chat; confirm the snapshot updates without touching the Mac, then confirm a keep synced from the phone appears in the review outcomes. ([brief](efforts/archive/finish-new-music-week.md))
- **M24 S1, M24 S2:** On iPhone and iPad, start 2023 Selections and confirm artwork, previous/play-pause/next, Lock Screen pause tracking, playback started in Music, queue-clear hiding, and no overlap with the last song. On iPhone, confirm a Siri note reads Noted, a newly saved note updates immediately, and an unnoted song still reads Note. Jon takes one screenshot on each device. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **M24 S3, M24 S4:** In a new chat, stage a playlist with one live upload and confirm only that track has upload: true; stage a second that lands as Needs you, dismiss it on the Mac, and confirm its dismissed line. (The alias mirror exists, and the mini writes created lines, 2026-12-09.) ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **M24 S5:** Steps 1–4 ran on the iPhone (*Brooklyn After Dark*, finished there 2026-12-07 after Needs you; two more on 2026-11-11). Owed: the Mac's Playlists view says it was created on the iPhone, and deleting it in Music moves it to Archived. ([M24](milestones/archive/M24-phone-finishes-playlists.md))
- **phone-remembers-shelf:** After install, force-quit and relaunch to confirm the shelf, Active/Archived counts, and progress appear immediately; keep a song and relaunch to confirm it remains kept; delete a finished playlist in Music and confirm it moves from Active to Archived after refresh. ([brief](efforts/archive/phone-remembers-shelf.md))
- **bad-tracks-and-slow-music:** Install on Mac and iPhone. On iPhone, Keep on a staged song lists Undeniable; refresh the shelf and confirm progress updates. On each Mac, Settings shows no resolved 2026-11-03 warning. (The snapshot refresh passed from the files: the mini's was 15 minutes old on 2026-12-09.) ([brief](efforts/archive/bad-tracks-and-slow-music.md))
- **chat-writeups-on-phone:** In a new ChatGPT conversation, stage a playlist and verify on iPhone that each label, fact, paragraph, and heading matches the chat; check an older playlist and review tags. ([brief](efforts/archive/chat-writeups-on-phone.md))
- **album-title-fills-show-fields:** After the Mac install, parse Dave Hause - Live from Chicago 2026 and confirm Date, Venue, Location, and Plan Album. Clear Venue, edit Album to a different venue, press Return, and confirm Venue fills while Date and Location stay unchanged. ([brief](efforts/archive/album-title-fills-show-fields.md))
- **M25 S2:** Held until the mini's Messages Apple ID exists: set the phone number in Settings → Listening History, send the test message and confirm it alerts the phone, then repeat the unfound-song staging and confirm the iMessage arrives. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S4:** On iPhone, Catchup lists songs from the five tracked lists with their sources; play one and confirm it disappears after the next poll; keep one and confirm it disappears after refresh. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S5:** Set up (Jon, 2026-12-07): the ChatGPT scheduled task *Predict New Music Keepers* is in place per [setup/new-music-weekly.md](setup/new-music-weekly.md), and the mini runs `cdac1f9`, whose `vf-mcp` serves the new Weekly instructions. Owed: on Friday 2026-12-11, with nobody at the mini, confirm the unattended run puts **New Music Weekly — YYYY-MM-DD** (Apple's 25, then the extras) in Music and on the phone by noon, with no separate "Five Apple Missed" playlist. ([M25](milestones/archive/M25-weekly-triage.md))
- **M25 S6:** On the iPhone, confirm Friday's Weekly shows the 25 Apple tracks, the notes, and the extras labeled Chat's pick; play an extra, tap Done listening, then confirm the reveal matches recommendation_outcomes in a new chat. ([M25](milestones/archive/M25-weekly-triage.md))
- **catchup-starts-from-one-song:** After installing on iPhone: relaunch and confirm Catchup appears at once; play the top song and verify playback starts within a few seconds and Up Next fills; play a middle song, then Play All; with Vinyl Fever force-quit, say Hey Siri, Vinyl Fever Catchup and verify playback and the spoken starting song; verify a Shortcut named Catchup works by voice and from the Action button; report any skipped songs by title. ([brief](efforts/archive/catchup-starts-from-one-song.md))
- **testflight-for-the-phone:** Install the TestFlight build over Xcode; confirm the shelf and Catchup open without a folder prompt and Siri Catchup still plays. Away from home, tap the Shortcut and confirm a new build arrives in TestFlight with its iMessage report. ([brief](efforts/archive/testflight-for-the-phone.md))
- **catchup-remembers-where-you-left-off:** On iPhone, verify automatic play-through marking while leaving the current song unmarked, marking on return after suspension, manual mark-through and unmark, persistence after relaunch with unplayed-only Play All, and next-day refresh pruning. ([brief](efforts/archive/catchup-remembers-where-you-left-off.md))
- **shared-icloud-folder Dispatch 1:** On iPhone, report whether the app asks for folder access. The rest passed from the files on 2026-12-09: no top-level Vinyl Fever folder, the four folders, daily backups and hourly fetches landing, chat and Music Feedback notes arriving, and `notes.jsonl` untouched since 2026-10-29. ([brief](efforts/archive/shared-icloud-folder.md))
- **M26 S1:** On iPhone, open the player from the now-playing bar and swipe it down; seek, pause and resume to check the artwork animation; route Music audio to an AirPlay speaker and back; save a Note and confirm source now-playing and catalog ID; open Why This Song. On iPad, confirm artwork and controls sit side by side. ([M26](milestones/archive/M26-full-screen-player.md))
- **M26 S2:** On iPhone, check synced lyrics keep time, manual scrolling pauses and resumes, tapping a lyric seeks, and changing songs replaces lyrics. Check plain and instrumental results, a no-match Open in Music fallback, and an offline failure followed by a successful retry. Record how many New Music Weekly songs have synced lyrics, plain lyrics, or none. ([M26](milestones/archive/M26-full-screen-player.md))
- **M26 S3:** On iPhone, open Up Next from a Vinyl Fever playlist: confirm the explanation and Open in Music action, verify shuffle and repeat in Music, then enable shuffle in Music and reopen Up Next to confirm its toggle reflects Music's state. ([M26](milestones/archive/M26-full-screen-player.md))
- **phone-says-offline:** On iPhone, in Airplane Mode with Wi-Fi off, open Catchup and confirm the saved list shows one grey Offline line and no red error; tap Play All and confirm the connection message appears without playback; save a note; reconnect without pulling and confirm Offline clears, artwork fills, and Play All starts. ([brief](efforts/archive/phone-says-offline.md))
- **effort:** On iPhone: with the default off, set New Music Weekly to DJ on, play it, and verify the first announcement and another playlist playing through Music. With the default on, set Catchup to DJ off and invoke Play Catchup by voice; verify Music plays it. Next Friday, verify the shelf shows the combined 25 New Music songs and extras playlist and that Play starts it with the DJ. ([brief](efforts/archive/weekly-with-the-dj.md))
- **Install Vinyl Fever over SSH:** With Vinyl Fever open on the mini, run scripts/install-vinyl-fever --yes over SSH with nobody at the mini; confirm no on-screen prompt, normal quit, install, MCP smoke, and reopen. ([brief](efforts/archive/install-over-ssh.md))
- **kept-in-any-playlist:** On the phone, file a song from a staged playlist into a playlist Jon made that is not Keepers or Selections (for example Power Pop); pull to refresh and confirm it shows as kept with that playlist name, then pull again and confirm the refresh is quick. ([brief](efforts/archive/kept-in-any-playlist.md))
- **M27 S2:** Run the M27 S2 eight-step iPhone gate with AirPods and CarPlay, following the checklist in the linked milestone section. ([M27](milestones/M27-the-dj.md))
- **M28 S1:** On the Mac, launch the Vinyl Fever build from PR #264. Open the Kenny Loggins 1982-12-12 folder → 25 files and setlist titles appear without a click; edit a title, close and reopen the show → the edited title returns from `Working/setlist.txt`. ([M28](milestones/archive/M28-live-show-window.md))
- **M28 S2:** On the Mac, in Kenny Loggins 1982-12-12: Open the folder → within a minute, see all 25 file/title rows and inspector Source FM, Read with AI; rename row 25 → see its warning clear; move a title down and up from the context menu, then press ⌘Z → see the original order return; close and reopen the folder → see the saved titles return without another AI read; Import to Music and confirm → watch the five steps and inspect one step detail; Clean Up & Close and confirm → Working/ and Output/ disappear while originals remain. ([M28](milestones/archive/M28-live-show-window.md))
- **M28 S3, S4:** On the Mac, in Kenny Loggins 1982-12-12: edit a title after Files ready → status returns to Ready; start Import → Build runs first; press ⌘O → folder opens; quit and relaunch → Open Recent lists it; drag the show folder to the window and Dock → the show opens; drop a `.txt` → the setlist loads; drop an image → the cover changes; open Show → menu enablement matches the toolbar; open Window → Run History → the Loggins runs and file outcomes appear. ([M28](milestones/archive/M28-live-show-window.md))
- **copy-collections-from-another-mac:** On Settings → Backups, choose Copy Collections from Another Mac… → Jon_MBP appears with its date, the preview says nothing is new, and Copy is disabled. On the laptop, add a test collection and quit Vinyl Fever; next day, open it so its daily backup runs. On the mini, the new date and 1 new collection appear → Copy → the collection appears. Delete the test collection on both Macs: right-click its tile → Delete Collection… → Delete removes the tile; on the laptop select it and press ⌫ → the tile disappears. Songs already in Music remain. ([brief](efforts/archive/copy-collections-from-another-mac.md))
- **live-shows-fix-a-row:** Vinyl Fever Mac app, either Mac. Open the Kenny Loggins Austin 1982 show → row 25 is visible. Enter “Outro” and Return → the problem clears and Import to Music… enables. Right-click row 25 → Remove Song… names 25 unknown.flac and “Outro”. Move to Trash → 24 rows remain with no problem and the file is in Trash. Import to Music… → reaches In Music. ([brief](efforts/archive/live-shows-fix-a-row.md))

## Setup steps held for Jon

- **M25 S2, when you make it:** the mini's Messages Apple ID (jon-platform `docs/always-on-mac.md`
  Phase 2 step 8). The same sender serves the TestFlight renewal and Vinyl Fever's alerts.
- **Before M20 S1's gate:** the one-action "VF Music Feedback" shortcut, picked in Control
  Center on both devices (M20 *Prerequisites*). TestFlight is done: `main` is build 273.
- **After M20 S1's gate:** point Siri's "Music Feedback" at the intent, and Control Center at
  "Music Feedback" (M20 *Prerequisites*).
- **Stop Music Feedback writing empty lines** (M18 Decision 16): in the shortcut, stop without
  writing when the dictation is empty or "Cancel" (M18 *Prerequisites*). Likely moot: the
  shortcut's `notes.jsonl` has had no line since 2026-10-29. Delete this once Siri's "Music
  Feedback" runs the intent.
- **Fix the laptop's Time Machine:** the SMB share on `PhillipsWest` doesn't mount
  ([M19](milestones/archive/M19-backups.md), its one unticked box). Delete this line if it's
  already fixed.

## Run sheet

The gates above, as nine sittings, written 2026-12-09 against `main` at 634ec62. Each step ends with the gates it
serves, and a gate clears once every step that names it passes. Report a sitting as "all pass", or give the step
numbers that didn't, with a screenshot. The architect then deletes the cleared lines in a plan PR, with a DONE-LOG
note. Steps are written as paragraphs, not a list, so `jon-todo` counts only the gates.

**Already done, so skip it in any gate above.** TestFlight: `main` (634ec62) is on TestFlight as 0.1.0 (273), so no
build is needed. The mini refreshes the library snapshot itself, so wherever a gate says "refresh the snapshot on
the laptop", skip it. If a keep is missing from a chat answer, wait an hour and ask again. The iCloud logs, read on
2026-12-09, cleared nine lines: M25 S1, M25 S3, and M18 S7 passed in normal use, M23 S1 is the same check as
review-keeps-from-phone's, and S0's results and S1 superseded M27 S0 to S0e.

**Before you start:** turn the DJ toolbar toggle off and leave every playlist's DJ menu on *Use default*, so sittings
2 and 3 play through Music. Sitting 4 turns the DJ on.

### 1 · The installs (laptop and mini, about 25 minutes)

**1.1** From the laptop, SSH to the mini, with Vinyl Fever open there and nobody at its screen. In
`~/code/vinyl-fever` on `main`: `scripts/install-vinyl-fever --yes` → no prompt on the mini's screen; the app quits
normally, installs, passes the MCP smoke check, and reopens. The mini's build is from 2026-12-07 10:23, before
kept-in-any-playlist, so sitting 7 needs this install too. *(Install Vinyl Fever over SSH)*

**1.2** On the laptop, install from `main` the same way. On each Mac, Settings → Backups → "No warnings in the
last 30 days". *(bad-tracks-and-slow-music)*

**1.3** The laptop's Settings → Listening → take over. On the mini (Screen Sharing), take it back. Click back
into the laptop's Settings → within a moment, without relaunching, it shows the mini holding the lease, and Poll
now is gone. Re-probe → the same. **Leave the mini holding it**: it's the Mac that polls. *(Listening settings)*

**1.4** On the Mac with the Dave Hause files: Live Shows → *Dave Hause - Live from Chicago 2026* → parse its
setlist → Date `2026-02-27`, Venue `Sleeping Village`, Location `Chicago, IL`, and the Plan's Album reads
`2026-02-27: Chicago, IL - Sleeping Village (SBD)`. Clear Venue, type a different venue into Album, press Return →
Venue fills from it, and Date and Location don't change. *(album-title-fills-show-fields)*

**1.5** On the iPhone, and the iPad if it'll run sitting 8: TestFlight → install 0.1.0 (273) or later. Open Vinyl
Fever → the shelf and Catchup open. Tell the architect whether it asked for folder access; if it does, grant it
once. *(testflight-for-the-phone, shared-icloud-folder Dispatch 1)*

### 2 · The iPhone at home: the shelf (about 35 minutes)

**2.1** Open Vinyl Fever and let the shelf finish loading. Force-quit and relaunch → the shelf, the Active and
Archived counts, and progress appear at once, with no "Loading playlists…". Active is selected, and both counts
are right. The staged playlists are newest first, with no New Music picks batch among them. Setup opens from the
toolbar, and Test Why This Song answers. *(phone-remembers-shelf, M22 S3, M21 S1)*

**2.2** *2023 Selections: 15 New Discoveries* → the title has the full width, with Play, Keep, and Note as labeled
capsules on their own row. Every song has artwork, a `why`, two "Sounds like" songs, and "New to you", and "You
asked" shows the request. "You asked" and a note are serif italic beside a rule; the `why` isn't. The bar matches
what you've heard and kept: a song you kept in Music reads Kept with all its keeper playlists, a played unkept song
reads Passed, and an unheard one reads Not heard yet. *(M21 S1, M21 S2, M22 S1, M22 S2)*

**2.3** *Rolling Stone's 200 Best Rock Songs…* → familiarity lines such as "In your library", and "No reasons were
recorded for this playlist." It scrolls without stalling. Note any "Not in Apple Music" rows. *Sam Fender —
Manchester 2027 Catch-Up* shows its request under "Request" in plain type. Any older playlist looks as it did.
*(M21 S1, M21 S2, M22 S4, chat-writeups-on-phone)*

**2.4** Use songs you actually want: these are real keeps. In a staged playlist, Keep a song from 2020 or later →
the sheet lists the keepers playlists, *Undeniable* included, with no error. Vinyl Fever Keepers and that year's
Selections are checked, and no subscription or Apple playlist appears. Save → Kept, in green. Keep a pre-2020
song → only Vinyl Fever Keepers is checked. Open Keep on the first song again → both say "Already there".
Force-quit and relaunch → the song shows Kept at once. *(M21 S3, M22 S1, bad-tracks-and-slow-music,
phone-remembers-shelf)*

**2.5** File a song from a staged playlist into a playlist you made that isn't Keepers or a Selections (Power Pop,
say). Pull to refresh → Kept, with that playlist's name. Pull again → it's quick. The two 2026-11-11 playlists
show progress, and songs played since the last hourly poll read Passed or Kept. *(kept-in-any-playlist,
bad-tracks-and-slow-music)*

**2.6** In *2023 Selections*, leave a typed note on one song and a dictated note on another → both show under
their songs, and each button switches to Noted at once. Open Note on a third song and Cancel → nothing saved, and
it still reads Note. A song you noted earlier by Siri reads Noted and shows that note. *(M21 S4, M24 S2)*

**2.7** In Music, rename *Soft Vocals: Where's the Edge?*, then reopen it in Vinyl Fever → its songs still play.
Rename it back. Then in Music, delete *Brooklyn After Dark* (created on this iPhone on 2026-12-07) or another
staged playlist you're done with. Relaunch Vinyl Fever → it may show under Active for a moment, then moves to
Archived without a pull, reading "No longer in your Music library.", and its songs still play. *(M21 S2,
phone-remembers-shelf, M22 S3, M24 S5)*

### 3 · The iPhone at home: playing, Catchup, offline (about 35 minutes)

**3.1** *2023 Selections* → tap the fifth song → Music plays the playlist from it, and the row shows it's
playing. The bar shows the song and its artwork. Previous restarts after 3 seconds and steps back before, and
play/pause and next work. Tap a "Sounds like" song → it plays now, then the playlist carries on. Let one song play
to the end (sitting 7 checks it). Play something from the Music app itself → the bar shows it. *(M21 S2, M24 S1,
M22 S2)*

**3.2** Open the player from the bar, then swipe it down. Seek, pause, and resume → the artwork animates. Route to
an AirPlay speaker and back. Save a Note from the player (the architect checks its source and catalog ID). Open
Why This Song. Synced lyrics keep time; a manual scroll pauses them and they resume; tapping a line seeks; a new
song replaces them. Find a plain-lyrics song, an instrumental, and a no-match song with its Open in Music. In
Airplane Mode the lyrics fail, and Retry works once you're back online. *(M26 S1, M26 S2)*

**3.3** Up Next, DJ off → the explanation and Open in Music. In Music, check shuffle and repeat, then turn shuffle
on and reopen Up Next → its toggle shows it. Stop and clear the queue in Music → the bar hides. In a long playlist,
the bar doesn't cover the last song. Take a screenshot. *(M26 S3, M27 S2 step 6, M24 S1)*

**3.4** Relaunch and open Catchup → the list appears at once, with songs from the five tracked lists and their
sources. Tap Play on the **top** song → it plays within a few seconds, and Music's Up Next fills with the next
Catchup songs. Tap Play on a middle song, then Play All → each starts at once. Let three songs play, or skip
through them in Music, then come back → they're under "Played on this iPhone", and the current song is still in
the main list. *(catchup-starts-from-one-song, catchup-remembers-where-you-left-off, M25 S4)*

**3.5** Long-press a song about ten rows down → Mark Played Through Here → it and everything above it move down.
Unmark one → it comes back. Force-quit and relaunch → the played section is still there, and Play All starts at
the first unplayed song. Keep a Catchup song, then pull to refresh → it's gone. *(catchup-remembers-where-you-left-off,
M25 S4)*

**3.6** Airplane Mode, Wi-Fi off → Catchup shows the saved list with one grey Offline line and no red error. Play
All → the connection message, and nothing plays. Save a note. Reconnect without pulling → Offline clears, the
artwork fills, and Play All starts. *(phone-says-offline)*

### 4 · Siri, the Action button, and the DJ (AirPods, at home, about 30 minutes)

**4.1** If Control Center doesn't have the one-action "VF Music Feedback" shortcut yet, add it (Setup steps,
below). With a known song playing, say "Music Feedback" → the note is on the right song. On a New Music song you
haven't heard, leave a note three ways: by voice, from the Action button, and from Control Center → each is on the
right song, or a pick list offers it. Leave a note, skip to the next song, and leave another → the second is on
the new song, or the pick list offers it, and Music doesn't restart. Say "Cancel", then "Cancel cancel" → nothing
is saved. *(M20 S1 steps 1–4, M20 S2 step 6)*

**4.2** Ask Why This Song by voice on: a *2023 Selections* song → the playlist, the date, the `why`, and both
`like` songs; a *Soft Vocals* song → the `why` and no "compared it with"; a *Rolling Stone's 200…* song →
"without a reason"; a library song the chat never staged → "Vinyl Fever didn't recommend…"; a New Music song the
chat didn't pick → "The chat saw … and didn't pick it." *(M20 S2)*

**4.3** Force-quit Vinyl Fever and say "Hey Siri, Vinyl Fever Catchup" → it plays and names the first song. A
Shortcut named "Catchup" works by voice and from the Action button. Tell the architect about any note saying
songs were skipped. Put the Action button back the way you want it. *(catchup-starts-from-one-song,
testflight-for-the-phone)*

**4.4** Turn the DJ toggle on. Catchup → DJ → *DJ off*. Play Catchup by voice → it plays through Music, with no
announcement. Set Catchup back to *Use default*. *(effort: weekly-with-the-dj step 2)*

**4.5** DJ on. Play a playlist, open the player, and tap Up Next → the next songs, in order. Shuffle → the list
reorders, and the next song announced is its first. Tap the third song → it's announced and plays, and the list now
starts after it. From the playlist, Play Next a song, then reopen Up Next → that song is first. Setup has no DJ
probe, and the voice picker, Personal Voice, Rate, and Preview work. Then set Setup → DJ voice → Voice output to
*With the music* for the walk. *(M27 S2 steps 1–5)*

### 5 · A walk (AirPods, phone locked, about 25 minutes)

**5.1** DJ on, *With the music*. Play a playlist, lock the phone, and pocket it → for three songs, each one is
announced and then resumes, with no stall or freeze. *(M27 S2 step 8)*

**5.2** Still locked: leave a Music Feedback note → it's saved. Ask Why This Song → it answers. *(M20 S1 step 5,
M20 S2 step 5)*

**5.3** DJ off. Play Catchup, lock the phone, and let a few songs play. Pause and resume from the Lock Screen → it
shows the song, and the next one follows. Unlock → the bar followed, and in Catchup the played songs have moved
down. *(catchup-remembers-where-you-left-off, M21 S2, M24 S1)*

**5.4** Away from home, once this plan PR has merged (so `main` has something new): tap the TestFlight Shortcut →
a new build arrives in TestFlight. Its iMessage report waits on the mini's Messages Apple ID (9.8).
*(testflight-for-the-phone)*

### 6 · A drive (CarPlay; change settings while parked)

**6.1** DJ on, Voice output *Its own*. Note where the voice plays. Then switch to *With the music* → the voice and
the songs both play through the car, and each song resumes after its announcement. *(M27 S2 step 7)*

**6.2** On a New Music song, ask Siri for Music Feedback through CarPlay and say a sentence you'll recognize → it's
saved. *(M20 S1 step 5, M17 S3)*

### 7 · ChatGPT on the iPhone (about 40 minutes, after 1.1 and an hour after sitting 3)

Quit and reopen ChatGPT, start a new Work chat, and check it lists the Vinyl Fever tools.

**7.1** Make two taste statements without asking it to save them → each reply says it's saved. (The architect
checks they're word for word in `notes-chat-Phillips_Mini.jsonl`.) *(review-keeps-from-phone, unprompted)*

**7.2** Ask "what have I said about songs this week?" → 6.2's car note comes back word for word. `taste_notes`
shows 2.6's typed and dictated notes and 4.1's Music Feedback notes word for word, each on the right song.
*(M17 S3, M21 S4, M20 S1 step 6)*

**7.3** `kept_and_passed` → 2.4's two keeps are kept; a recent week's kept songs agree with the app's Kept; and a
finished week (2026-11-20's, say) matches what you did. `recent_listening` → the songs you played in sitting 3. On
the phone, pull to refresh *2023 Selections* → 3.1's played-through song reads Passed, and the bar grew. Catchup's
played songs are gone. *(M21 S3, M22 S2, M17 S2, M21 S2, M25 S4)*

**7.4** Ask for a playlist the way you usually do, including one of your own live uploads, and let the chat label
and group the songs however it likes. Ask it to stage → within seconds the mini creates it, and on the phone it's
under Active. Each song's label, facts, and paragraph match the chat's, the headings sit over the same songs, and
"You asked" reads exactly what you typed, with the chat's sentence above it in plain type. The upload plays your
own copy. (The architect checks the ledger: `upload: true` on that song only, and every song has a year or the
chat named it.) *(chat-writeups-on-phone, M22 S3, M22 S4, M24 S3, M18 S8 step 3)*

**7.5** Have it stage a short second playlist that includes a song that doesn't exist → the phone shows Needs you.
On the laptop, Vinyl Fever → Playlists → dismiss it (the architect checks the `dismissed` line). While you're
there, *Brooklyn After Dark* says it was created on the iPhone. *(M24 S4, M24 S5)*

**7.6** On the phone, keep a song from this week's New Music. Then tell the chat "I finished this week's New
Music." → it records that without asking you to confirm. Without anyone touching a Mac, the snapshot is newer
within about two minutes, and the chat's review matches your keeps, counting the phone keep within five minutes.
If it doesn't, say how long the library took to sync. *(finish-new-music-week)*

**7.7** In a staged playlist, keep a song on the phone and tap Done listening → the Work-chat monitor's review
counts that keep. (If the monitor no longer runs, ask the chat for the review, and tell the architect.) On *Pop
with Bite*, tap Not done, then Done listening → the new review counts your keeps. Under it, Your reaction → save a
sentence → it shows on the phone, and `taste_notes` for *Pop with Bite* in a new chat finds it.
*(review-keeps-from-phone, keeps)*

### 8 · The iPad (about 20 minutes, after 1.5)

**8.1** Repeat 2.1 and 2.2 → the same layout, and progress matches the iPhone. Delete nothing; the Archived count
already shows 2.7's playlist. *(M21 S1, M22 S1, M22 S2, M22 S3)*

**8.2** Repeat 3.1 and 3.3's bar checks: start *2023 Selections*, use the three buttons, pause from the Lock
Screen, play from Music, clear the queue → the bar hides; it doesn't cover the last song. Take a screenshot. Open
the full-screen player → artwork and controls side by side. *(M24 S1, M26 S1)*

**8.3** Repeat 4.1's first two parts (a known song by voice; a New Music note by voice and from Control Center).
*(M20 S1)*

### 9 · Dated, and waiting on something

**9.1** Thursday 2026-12-10, after the listening log catches up: pull to refresh Catchup → the played songs are
gone, and the played section has shrunk or gone. *(catchup-remembers-where-you-left-off)*

**9.2** Thursday night, before the Friday run, on the mini (SSH is fine):

```bash
f="$HOME/Library/Mobile Documents/iCloud~com~jonphillips~platform/Documents/Vinyl Fever/Taste Intelligence/recommendations/Phillips_Mini.jsonl"
brctl evict "$f" && stat -f '%Sf' "$f"
```

The output includes `dataless`. Nothing is lost: the file stays in iCloud. *(evicted-icloud-writes)*

**9.3** Friday 2026-12-11, with nobody at the mini → by noon, **New Music Weekly — 2026-12-11** is in Music and
pinned first on the shelf, with Apple's 25 unlabeled, the notes, and the extras labeled Chat's pick. There's no
separate "Five Apple Missed" playlist. (The architect checks that the evicted file took the week's line and
`recommendation_outcomes` lists the batch.) *(M25 S5, M25 S6, evicted-icloud-writes)*

**9.4** That weekend: with the DJ toggle off, set the Weekly's DJ to Short and play it → the first song is
announced. Play another playlist → it plays through Music, with no announcement. While you listen, count how many
of the Weekly's songs have synced lyrics, plain lyrics, or none. Play an extra, then tap Done listening → the
picks are revealed, and in a new chat `recommendation_outcomes` agrees. *(effort: weekly-with-the-dj step 1, M26
S2, M25 S6)*

**9.5** Once you've listened to 7.4's playlist, tap Done listening and ask the chat for a review → it speaks to
the labels (a pass on a song labeled a challenge, say). *(chat-writeups-on-phone)*

**9.6** On 2026-12-11 and 2026-12-18 (14 days after the 2026-11-27 and 2026-12-04 picks): in a chat, read
`taste_baselines` → say whether the picked-versus-rest result matches what happened. *(M18 S2)*

**9.7** Friday 2026-12-18 → the new Weekly plays with the DJ without your changing anything.
*(effort: weekly-with-the-dj step 3)*

**9.8** Once the mini's Messages Apple ID exists: set the phone number in Settings → Listening History, send the
test message → it alerts the phone. Repeat 7.5's unfindable-song staging → the iMessage arrives. The next TestFlight
build's iMessage report arrives too. *(M25 S2, testflight-for-the-phone)*

**9.9** When the chat has open questions again (`check_tracks` shows them): run M18 S8's steps 1 and 2. *(M18 S8)*
