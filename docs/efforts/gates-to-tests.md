# Effort — Owed device passes become tests where no device is needed

**Status:** Ready · **Summary:** Eight of the 14 owed device gates include steps that pass or fail on one device
with local data. Each such step gets a test that asserts it, or cites one that already does. As each line's steps
are covered, that line shrinks to what only a device in Jon's hand proves, or moves to the architect's file reads.
No app code changes. Expected result: 14 gates become 13, and 7 of the 13 are shorter.

**Implements:** jon-platform `docs/agent-collaboration.md` § Device gates, Keeping the list short ("A step a test
can prove leaves the gate", jon-platform #381). Branch `effort/gates-to-tests`. One PR.
**Origin:** Jon, 2026-12-22: "plan device pruning efforts for Galavant and Vinyl Fever", after Yes Chef's
`gates-to-tests` (Yes Chef #605). Jon, 2026-12-21: "I don't want us to artificially prune device passes that need
doing … let's see how many passes we can eliminate with tests."

## Why

Every slice adds a gate, and before jon-platform #251 a slice's pass/fail check on the running app went to Jon's
gate instead of a test. Those checks stay owed until Jon has a sitting with both Macs and the phone, and they prove
nothing afterwards. A test proves the same claim tonight and every night after, because `scripts/verify --full`
runs on the mini. Steps that need two Macs, iCloud between devices, Music.app, MusicKit on the phone, CarPlay, a
locked phone, a real chat, unattended timing, or a look stay Jon's.

This plan's own edits to `device-passes.md`, made before the dispatch: every gate now carries `(risk)` or
`(feel)`, and **Install Vinyl Fever over SSH** is gone. **Install Mac App Dispatch 2** is the same check (the same
`scripts/install-vinyl-fever --yes` over SSH, no screen prompt, MCP smoke, reopen) and replaced it when it landed.
Run sheet 1.1 now names the later line.

## Decisions pinned in this plan

1. **Model and package tests, no UI-test target.** Every claim below is model or logic behavior. Put each test
   where jon-platform `docs/verification.md` § Where a test goes says: the package that owns the logic
   (`VinylFeverCore`, `VinylFeverListening`, `VinylFeverNotes`, `VinylFeverAppleMusic`) by default,
   `VinylFeverTests/` or `VinylFeverMobileTests/` when the claim lives in a Mac or iPhone model and its bindings.
   Music.app, MusicKit, the network path itself and Safari stay behind their existing clients: a test drives the
   model with a fake client, as the existing suites do.
2. **Cite or write, claim by claim.** For each lettered claim in the table, either cite an existing test whose
   assertion is that claim (file and line), or write one. A test that covers the area but doesn't assert the claim
   doesn't count. Start with the existing suites: `LiveShowModelTests`, `LiveShowCommandsTests`,
   `LiveShowPipelineTests`, `AppModelCleanupTests`, the offline tests under `VinylFeverMobileTests/`, and the
   `ArtistPlaysExport` tests. Use the gate's own names (*Pop with Bite*, *Brooklyn After Dark*, the Kenny Loggins
   1982-12-12 Austin show), but **every fixture is invented: the repo is public.** Make up file names, URLs and
   notes; don't copy anything from Jon's library, chats or folders.
3. **A claim the code fails is a finding, not a fix.** If a new test fails against `main`, the behavior the gate
   checks is broken. Don't change app code. Leave that test out of the diff, keep the whole gate line unchanged,
   and list the claim under **Findings** in the PR body with the failure. The architect briefs the fix.
4. **A line changes only when all of its claims are covered.** Then replace it with the **Remaining** text below,
   exactly, or move it where the table says so. A line with any uncovered claim stays exactly as it is. Add one
   `DONE-LOG.md` entry that lists each shortened or moved line and the tests that cover it.
5. **Seeding stays small.** If reaching a claim's state needs more than test-local seeding (a temporary folder, a
   fake client, an in-memory store), treat that claim as uncovered: a new launch argument, real audio files with
   tags, or a change to app code all count. Keep its line and say why in the PR. For **Live Shows on the Mac**, if
   the rows' titles come only from audio-file tags that a test can't write without real audio, claim (a) is
   uncovered.
6. **The run sheet is the architect's.** Don't edit `device-passes.md` § Run sheet. The architect rewrites it
   against the new lines after merge.

## The lines

Numbers are positions in **Device gates owed** on `main` at this plan's merge. Match lines by their bold name, not
their number.

| # | Line | Claims a test must assert | Result |
| --- | --- | --- | --- |
| 1 | Listening settings: the two-Mac check | — (two Macs, iCloud) | unchanged |
| 2 | M20 S1, M20 S2 | — (a locked phone, CarPlay) | unchanged |
| 3 | M27 S2 | — (CarPlay, AirPods, a locked phone) | unchanged |
| 4 | phone-says-offline | With the network client reporting offline and a saved list: (a) Catchup shows one Offline state and no error. (b) Play All gives the connection message and plays nothing. (c) A note saved offline is kept. (d) When the path returns, Offline clears and the list reloads without a pull, and Play All plays. | Remaining A |
| 5 | testflight-for-the-phone | — (away from home, the Shortcut) | unchanged |
| 6 | copy-collections-from-another-mac | With temporary backup folders for a second Mac: (a) a backup with nothing new previews as nothing new, with its Mac name and date, and Copy is disabled. (b) A backup with one new collection previews 1 new collection, and Copy adds it to Collections. (c) Delete Collection removes the collection and asks the Music client for nothing. | Remaining B |
| 7 | review-keeps-from-phone | (a) A keep the phone records with Done listening counts in the review built from the shared files, with no Mac-side step between. (b) Not done, then Done listening, rebuilds the review, which counts the keeps. (c) A reaction saved for *Pop with Bite* is returned by `taste_notes` for that playlist. | Remaining C |
| 8 | finish-new-music-week | — (a real chat, unattended timing, the library syncing) | unchanged |
| 9 | M24 S5 | (a) A playlist whose creation record says the iPhone made it reads as created on the iPhone in the Playlists view's model. (b) A tracked playlist missing from the Music client's library on a refresh moves to Archived. | Remaining D |
| 10 | Live Shows on the Mac | In a temporary folder shaped like the Kenny Loggins show, 25 songs with row 25 untitled: (a) opening it lists 25 rows with their titles, with no click. (b) A title typed into row 25 clears its problem and enables Import to Music…. (c) Remove Song… on row 25 names its file and title, sends the file to the Trash through the file client, and leaves 24 rows with no problem. (d) Closing and reopening the show restores the titles. (e) Clean Up & Close removes `Working/` and `Output/` and keeps the originals. | Remaining E |
| 11 | phone-rereads-kept-playlists | (a) Pull to refresh on a finished weekly re-reads its year's Selections playlist from the library client, so one more kept song raises the green segment and the "you kept" count by one. | Remaining F |
| 12 | chat-source-links | (a) An extra whose chat text cites a URL shows that site's name under its why, linked to the URL. (b) The DJ's script for that extra speaks the why without the URL. | Remaining G |
| 13 | Install Mac App Dispatch 2 | — (SSH to the mini, its screen) | unchanged |
| 14 | artist-plays-export | (a) The builder sorts artists by plays and lists each one's Selections years. (b) A library snapshot refresh writes `Exports/artist-plays.json` under the iCloud root with that refresh's `generatedAt`. | move: delete the line here and add Remaining H to the end of **Read from the files** |

## Remaining text

Each replaces its whole line.

- **A:** `- **phone-says-offline:** (risk) TestFlight, iPhone. Airplane Mode, Wi-Fi off → Catchup shows one grey Offline line. Reconnect without pulling → Offline clears and the artwork fills. ([brief](efforts/archive/phone-says-offline.md))`
- **B:** `- **copy-collections-from-another-mac:** (risk) The laptop and the mini, over two days. On the laptop, add a test collection and quit Vinyl Fever. The next day, open Vinyl Fever on the laptop so its daily backup runs. On the mini, Settings → Backups → Copy Collections from Another Mac… → Jon_MBP shows the new date and 1 new collection → Copy → it appears in Collections. Delete the test collection on both Macs. ([brief](efforts/archive/copy-collections-from-another-mac.md))`
- **C:** `- **review-keeps-from-phone:** (risk) TestFlight, iPhone, with nobody at the Mac. In a staged playlist, keep a song and tap Done listening → the Work-chat monitor's review counts that keep (if the monitor no longer runs, ask the chat for the review, and tell the architect). Under it, Your reaction → save a sentence → in a new chat, taste_notes for that playlist finds it. ([brief](efforts/archive/review-keeps-from-phone.md))`
- **D:** `- **M24 S5:** (risk) The laptop, in Music. Delete Brooklyn After Dark → Vinyl Fever's Playlists shows it under Archived. ([M24](milestones/archive/M24-phone-finishes-playlists.md))`
- **E:** `- **Live Shows on the Mac:** (risk) The Mac with the Kenny Loggins 1982-12-12 Austin folder. Live Shows → open the show → Import to Music… → the steps run to In Music, and the songs are in Music. ([brief](efforts/archive/live-shows-fix-a-row.md), [M28](milestones/archive/M28-live-show-window.md))`
- **F:** `- **phone-rereads-kept-playlists:** (risk) TestFlight, the Mac then the iPhone. Without quitting Vinyl Fever on the iPhone, add a not-yet-kept song from a finished New Music Weekly to its year's Selections playlist on the Mac → once the song is in Music on the iPhone, pull to refresh that weekly → “you kept” goes up by one. ([brief](efforts/archive/phone-rereads-kept-playlists.md))`
- **G:** `- **chat-source-links:** (feel) TestFlight, iPhone. Open a New Music Weekly whose chat extras cite a source → the site name reads well, tinted under the extra's why → tap it → the article opens in Safari. ([brief](efforts/archive/chat-source-links.md))`
- **H** (in **Read from the files**): `- **artist-plays-export:** iCloud Drive / jon-platform / Vinyl Fever / Exports / artist-plays.json on Phillips-Mini has a generatedAt after this line landed, and a frequently played artist near the top lists their Selections years. Jon's part, only if the file is older: Refresh the library in Vinyl Fever on the mini once. ([brief](efforts/archive/artist-plays-export.md))`

## Done when

- The PR body has a table with one row per lettered claim: the line, the claim, the test (`file:line`), and
  **existing** or **new**. Uncovered claims and **Findings** (D3) follow it.
- `device-passes.md` reflects D4 exactly, the run sheet is untouched (D6), and `DONE-LOG.md` has the entry.
- `scripts/verify` passed, and `ran --required` passes (closeout runs it).
- No file under `VinylFever/`, `VinylFeverMobile/`, `VinylFeverListeningPoller/` or any package's `Sources/`
  changed.

## Out of scope

- Fixing anything a finding exposes. That gets its own brief.
- Lapsing feel lines by age. Jon wants passes that need doing kept, so this effort removes only steps a test now
  proves.
- **Read from the files**' existing eight lines. They're the architect's to read on the mini, not the executor's.
- A UI-test target (D1).
