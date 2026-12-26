# Done log

## 2026-12-25 — A playlist gets its own songs, and its roles survive (`effort/playlists-right-songs`)

- **Result:** Preserved Unicode song identity, isolated overlapping searches, assigned distinct staging seconds, and guarded role saves after failed reads. The iPhone gets the title fix with its next TestFlight build.
- **Verification:** Ran against f3bb536 (pushed to origin/effort/playlists-right-songs). Passed: scripts/perf-tests; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; swift test --package-path VinylFeverAppleMusic; scripts/check-drift.sh; xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing. Failed: none.
- **Waits:** 8 polls (0 short), 0.9M of 8.7M input

## 2026-12-25 — Reopened shows and busy appends keep what Jon did (`effort/shows-and-appends`)

- **Result:** Reopened shows retain their original files and selected source, and stale normalization cannot replace another review. Collection appends retain their preview while drops wait in the Inbox, supply missing titles, and match distinct Music tracks by duration.
- **Verification:** Ran against 48de04b (pushed to origin/effort/shows-and-appends). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; swift test --package-path VinylFeverCore; scripts/check-drift.sh; xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing. Failed: none. 397 core, 169 Mac and 214 mobile tests passed; drift checks passed.
- **Waits:** 8 polls (0 short), 0.8M of 8.0M input

## 2026-12-24 — Imports lose nothing (`effort/imports-lose-nothing`)

- **Result:** A finished Inbox append removes only the files it imported, so a song dropped during the run stays queued. Appends with no title recipe are matched in Music on the file title, and a different artist or album artist is no longer treated as already in Music. Try Again after a failed Music check no longer imports a live show twice. Discs that share filenames get separate copies. Files whose tags cannot be read are left out of an append and named in the preview.
- **Verification:** Ran against dbab682 (pushed to origin/effort/imports-lose-nothing). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; swift test --package-path VinylFeverCore; scripts/check-drift.sh; xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing. Failed: none.
- **Waits:** no Codex transcript for this branch
- **Owed:** This slice's device gate, in [device-passes.md](device-passes.md).

## 2026-12-22 — Local device-gate claims become tests (`effort/gates-to-tests`)

- **Result:** Shortened copy-collections-from-another-mac (CollectionsCopyTests, CollectionsCopyModelTests, AppModelDeleteCollectionTests), review-keeps-from-phone (LibraryMCPServerTests), M24 S5 (PlaylistBuilderModelTests, PlaylistShelfModelTests), and chat-source-links (RecommendationTextTests, DJCommentaryTests). The offline, Live Shows, weekly refresh, and artist export gates remain intact where their full claims lack coverage.
- **Verification:** Ran against 693bd00 (NOT pushed: origin/effort/gates-to-tests is at 95c21ef). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; swift test --package-path VinylFeverCore; scripts/check-drift.sh; xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing. Failed: none.

## 2026-12-22 — Device gates marked, and one duplicate removed (plan PR `plan/gates-to-tests`)

- **Result:** Every owed gate now carries `(risk)` or `(feel)`. **Install Vinyl Fever over SSH** is removed: **Install
  Mac App Dispatch 2** runs the same check and replaced it when it landed, and run sheet 1.1 now names it.
  `gates-to-tests` is queued to move the testable steps into tests.

## 2026-12-21 — Verify in tiers (`effort/verify-in-tiers`)

- **Result:** Added compile-everything and change-selected verification, with a full nightly tier and Bash fixtures; companion to jon-platform #369.
- **Verification:** Ran against 293bf96. Passed: scripts/perf-tests; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test; swift test --package-path VinylFeverAppleMusic; swift test --package-path VinylFeverNotes; scripts/check-drift.sh; xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing. Failed: none. Full verification passed; selection fixtures passed under system and Homebrew Bash.

## 2026-12-19 — The artists Jon plays, as a file for Bright Lights (`effort/artist-plays-export`)

- **Result:** Library refresh now writes grouped artist plays and Selections and Replay years to the Bright Lights export. A failed export leaves the snapshot refresh intact.
- **Verification:** Ran against 806b219 (pushed to origin/effort/artist-plays-export). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: none. Swift package suites passed with 57 listening, 112 notes, and 377 core tests. macOS passed 162 tests, iOS simulator passed 212 tests and built successfully. Both opt-in performance suites passed.
- **Owed:** artist-plays-export's device gate, in [device-passes.md](device-passes.md).

## 2026-12-18 — Shared Mac installer for Vinyl Fever (`effort/effort-install-mac-app-dispatch`)

- **Result:** Adopted the shared Mac installer with Vinyl Fever configuration and a tunnel and MCP verification hook. Removed the local process helpers and updated setup instructions.
- **Verification:** Ran against a35922d (pushed to origin/effort/effort-install-mac-app-dispatch). Passed: xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; scripts/test-mac-app-hook. Failed: none. Mac tests passed: 160. The shared installer plan and simulated hook checks passed.
- **Owed:** This slice's device gate, in [device-passes.md](device-passes.md).

## 2026-12-13 — The chat's sources are links (`effort/chat-source-links`)

- **Result:** Inline HTTP(S) sources in recommendation text now show as tappable site names on iPhone and are omitted from spoken commentary. New Music Weekly counts prose toward the cap and preserves URLs when truncating.
- **Verification:** Ran against b09ee33 (pushed to origin/effort/chat-source-links). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverNotes; swift test --package-path VinylFeverListening. Failed: none. Green: 57 Listening, 112 Notes, 373 Core, 160 Mac, and 212 iPhone simulator tests; iPhone simulator build; installed MCP smoke.
- **Owed:** chat-source-links's device gate, in [device-passes.md](device-passes.md).

## 2026-12-13 — The phone re-reads the playlists that count as kept (`effort/the-phone-re-reads-the-playlists`)

- **Result:** Kept playlists now support caller-selected fresh reads, and the phone refresh gestures re-read tracks that Apple Music modification dates miss.
- **Verification:** Ran against a21f0c1 (pushed to origin/effort/the-phone-re-reads-the-playlists). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -only-testing:VinylFeverMobileTests/KeepLibraryTrackCacheTests -only-testing:VinylFeverMobileTests/PlaylistProgressModelTests -only-testing:VinylFeverMobileTests/PlaylistCatchupModelTests -skipMacroValidation . Failed: none. Passed package and app tests: Listening 57, Notes 104, Core 372, macOS 160, iOS 212, focused mobile 24; both opt-in performance suites passed.
- **Owed:** The iPhone and Mac gate, in [device-passes.md](device-passes.md).

## 2026-12-12 — Device-pass triage (`plan/device-pass-triage`)

- **Result:** `device-passes.md` applies jon-platform's 2026-12-12 triage. Gates owed went from 47 to 11, and the run
  sheet went from nine sittings to five (the Macs, the iPhone and the chat, a walk, a drive, away from home).
  - **Kept:** the two-Mac listening check, M20 S1/S2 (trimmed to the locked-phone and CarPlay writes), M27 S2
    (trimmed to steps 7–8, CarPlay and AirPods; S3 is planned from it), phone-says-offline, testflight-for-the-phone,
    copy-collections-from-another-mac, Install Vinyl Fever over SSH, review-keeps-from-phone (the phone keep),
    finish-new-music-week, M24 S5's Mac half, and one *Live Shows on the Mac* pass.
  - **Replaced:**
    - M21 S1–S4, M22 S1–S3, and M24 S1/S2: the shelf and player as they were.
    - catchup-starts-from-one-song, catchup-remembers-where-you-left-off, phone-remembers-shelf,
      kept-in-any-playlist, and M26 S1–S3: the same screens have run since.
    - M28 S1, M28 S2, M28 S3/S4, album-title-fills-show-fields, and live-shows-fix-a-row's own line: folded into
      *Live Shows on the Mac*.
  - **Lapsed into daily use (feel):** M22 S4, chat-writeups-on-phone, bad-tracks-and-slow-music, the
    weekly-with-the-dj "effort" line, M25 S4, and M25 S6.
  - **Moved to *Read from the files* (the architect):** M17 S2, M18 S2, M25 S5, evicted-icloud-writes,
    shared-icloud-folder Dispatch 1, M24 S3/S4, review-keeps-from-phone's unprompted-notes half, and Listening
    settings' Poll now.
  - **Moved to held:** M25 S2 (it waits on the Messages Apple ID), and M17 S3 and M18 S8 (they wait on the chat).
    Deleted the held "Stop Music Feedback writing empty lines": no line since 2026-10-29.
  - **Kept beyond the triage's list:** the two-Mac listening check and finish-new-music-week. Each needs two devices
    or a background run, and the triage didn't name them.
- **Verification:** read against `main` at b2c3ed4; the gate count under *Device gates owed* is 11.

## 2026-12-11 — Live Shows: fix a row and keep going (`effort/live-shows-fix-a-row`)

- **Result:** Missing file titles are editable, and Remove Song moves one selected show file to the Trash while keeping the setlist aligned.
- **Verification:** Ran against a1d0b25 (pushed to origin/effort/live-shows-fix-a-row). Passed: xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test -only-testing:VinylFeverTests/LiveShowModelTests. Failed: none.
- **Owed:** live-shows-fix-a-row's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Copy collections from another Mac (`effort/copy-collections-from-another-mac`)

- **Result:** Settings and Collections can preview and copy configuration from another Mac’s newest iCloud backup while preserving local rows. Collections can also be deleted after confirmation, draining only that collection’s staged Inbox files.
- **Verification:** Ran against c30b66e (pushed to origin/effort/copy-collections-from-another-mac). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test. Failed: none. Core 368 tests, Listening 57, Notes 104, macOS 145, iOS simulator 211; iOS build and Core/Listening performance suites passed. MCP smoke passed.
- **Owed:** copy-collections-from-another-mac's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Live Shows: one run state, menus, drops, and Run History (`effort/live-shows-one-run-state-menus-d`)

- **Result:** Live Shows now stores import progress in one plan-bound run, adds File and Show commands, recent folders, URL drops, Finder and Dock opening, and a Run History window. Title changes invalidate ready files.
- **Verification:** Ran against 8bf7375 (NOT pushed: no upstream branch). Passed: xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation build. Failed: xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test -only-testing:VinylFeverTests/LiveShowPipelineTests -only-testing:VinylFeverTests/LiveShowCommandsTests (exit 65). The Mac app build passed. The current-head focused test command failed because the Xcode test runner hung before establishing connection. Earlier focused suites passed 17 tests, and the complete verification list passed before final scene wiring; current-head tests remain unverified.
- **Owed:** M28 S3, S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — M28 S2 — Live Shows window and import run (`effort/live-shows-as-a-mac-window-the-t`)

- **Result:** Replaced the Live Shows tab page with a Mac table and inspector, and added a resumable Import to Music run with confirmations and run details.
- **Verification:** Ran against 5a67d54 (pushed to origin/effort/live-shows-as-a-mac-window-the-t). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test. Failed: none. 120 Mac app tests and 211 mobile tests passed; Listening (57), Notes (104), and Core (364) passed; opt-in Core (364) and Listening (57) performance suites passed. Music.app import and table drag reorder remain unverified.
- **Owed:** M28 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Live Shows own model and automatic setlist reading (`effort/live-shows-as-a-mac-window-its-o`)

- **Result:** Moved Live Shows state and functions into LiveShowModel; added deterministic setlist detection, source selection, filename titles, read-on-open behavior, Working draft autosave, and phase and primary-action state.
- **Verification:** Ran against 7e7cad8 (pushed to origin/effort/live-shows-as-a-mac-window-its-o). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test -only-testing:VinylFeverTests/LiveShowModelTests. Failed: none. Passed all package, macOS, iOS simulator, and opt-in performance suites; check-handoff passed.
- **Owed:** M28 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-09 — Device passes as a run sheet (`plan/device-pass-run-sheet`)

- **Result:** `device-passes.md` gains a run sheet: the gates as nine sittings (the installs, the shelf, playing
  and Catchup, Siri and the DJ, a walk, a drive, ChatGPT, the iPad, and dated steps), each step naming the gates
  it serves. Nine lines left the gates, from 51 to 42. M27 S0 to S0e: superseded by S0's results (2026-12-04)
  and S1's pass. S2 removed the probe they tested. M23 S1: the same check as review-keeps-from-phone's
  unprompted-saves gate, which now says it replaces it. M25 S3: the tracked log has a line for each of the five
  lists on 2026-11-29, which also clears the held "follow and label them `tracked`" step. M25 S1: the mini created
  *Between Stations* and *Brooklyn Before They Break* 6 and 10 seconds after staging, and *Brooklyn After Dark* went
  Needs you on 2026-12-07 and was finished on the iPhone that afternoon. M18 S7: all 25 `vinyl-fever` roles carry
  a Music ID and none is pending, including the five the mini made on 2026-12-06 and 07. Trimmed to their
  unpassed parts: M17 S2 and S3, M24 S3/S4 (the alias mirror exists, and the mini writes created lines), M24 S5
  (created on the iPhone three times), bad-tracks-and-slow-music (the mini's snapshot refreshes itself),
  shared-icloud-folder Dispatch 1 (all but the phone's folder prompt), and the two-Mac check (step 4's poller app
  is retired). evicted-icloud-writes now evicts the mini's file in the jon-platform container.
- **Verification:** read-only, on the mini: the iCloud `Vinyl Fever` folder's tracked, playlist-creations,
  recommendations, playlist-roles, notes, backups, and fetches files; the mini's library snapshot (15:10 that day);
  and the TestFlight log (`main` at 634ec62 is build 273). `jon-todo`'s count reads 42.

## 2026-12-07 — The DJ: the probe goes, Up Next shows the list, and the voice reaches the car (`effort/the-dj-the-probe-goes-up-next-sh`)

- **Result:** Removed the DJ probe and moved the reusable player and speech runtime to DJClients.swift, with Setup using DJVoiceModel. Added a voice output choice with a shared session configured once per DJ run, and a DJ queue-backed Up Next list with Shuffle and play now.
- **Verification:** Ran against 7408d74 (NOT pushed: no upstream branch). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: none. All package, macOS, iOS simulator, and opt-in performance verification passed; check-handoff passed. CarPlay and AirPods checks remain Jon’s device gate.
- **Owed:** M27 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — Device passes: M27 S1 and dj-long

- **Result:** Jon passed both gates on the iPhone with AirPods: S1's walk (announcements, batch handoff, the player, Play Next, Music Feedback, Why This Song, DJ off through Music), and dj-long's Long, Short, and Play-skips-the-talk checks. The DJ's 18 plays that afternoon all reached the listening log; Dec 3's missing plays were Apple's feed (M27 § S1's results).
- **Owed:** none for these two.

## 2026-12-07 — The DJ, Short or Long, per playlist (`effort/dj-long`)

- **Result:** Added per-playlist Off, Short, and Long settings; migrated saved On values to Short; and made Long speak staged commentary.
- **Verification:** Ran against c182c4b (pushed to origin/effort/dj-long). Passed: swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none. VinylFeverNotes: 104 tests; VinylFeverListening: 57 tests; VinylFeverCore: 355 tests; macOS: 106 tests; iPhone simulator: 213 tests; iOS simulator build passed.
- **Owed:** dj-long's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — Any playlist Jon made counts as a keep (`effort/kept-in-any-playlist`)

- **Result:** A shared rule now counts every playlist Jon made except Vinyl Fever’s own and playlists labeled ignore or discovery-inbox. Phone progress and Catchup, Mac reviews, New Music outcomes, and the Weekly Catchup pool use it; the phone caches playlist tracks by modification date.
- **Verification:** Ran against 4af4bc1 (pushed to origin/effort/kept-in-any-playlist). Passed: swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; swift test --package-path VinylFeverCore. Failed: none. 97 Notes, 355 Core, 205 iOS simulator, and 106 macOS tests passed; git diff --check passed.
- **Owed:** kept-in-any-playlist's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — Install Vinyl Fever over SSH (`effort/install-vinyl-fever-over-ssh`)

- **Result:** The installer detects the GUI app with ps, confirms on the terminal or with --yes, then sends SIGTERM for a normal app quit. The GUI launch routes SIGTERM through NSApplication.terminate; SSH setup docs include the login-keychain recovery command.
- **Verification:** Ran against b8de48f (pushed to origin/effort/install-vinyl-fever-over-ssh). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: none. Process fixture checks and the installer dry-run passed. The device install remains Jon’s gate.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — New Music Weekly with the DJ (`effort/new-music-weekly-with-the-dj`)

- **Result:** Added device-local DJ preferences for Catchup, every New Music Weekly, and each playlist. Playback callers now choose the route, the chat instructions stage the combined weekly playlist, and the setup guide explains its DJ setting.
- **Verification:** Ran against 55766bf (pushed to origin/effort/new-music-weekly-with-the-dj). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test -onlyUsePackageVersionsFromResolvedFile; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build -onlyUsePackageVersionsFromResolvedFile; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test -onlyUsePackageVersionsFromResolvedFile; swift test --package-path VinylFeverNotes. Failed: none. The vf-mcp smoke check passed. Both opt-in performance suites passed. The phone database now refuses older builds and makes a retained backup before a live migration.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-04 — The DJ, for real (`effort/the-dj-for-real-dispatch-6`)

- **Result:** Added the phone DJ setting, a ten song ApplicationMusicPlayer queue with a single playback route, spoken announcements, and intent support. DJ off keeps playback routed through Music.
- **Verification:** Ran against b31f9d9 (pushed to origin/effort/the-dj-for-real-dispatch-6). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none. Notes 95, Listening 57, Core 354, macOS 105, and iPhone Simulator 185 tests passed; both opt-in performance suites, the generic iOS build, and MCP smoke passed.
- **Owed:** M27 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — The DJ probe: arm A hands over to the next 10 (`effort/the-dj-probe-arm-a-hands-over-to`)

- **Result:** Arm A now disables repeat and shuffle whenever it sets a queue, records both modes in queue logs, and treats a wrap from the batch’s last song to an earlier song as an end that replaces the queue with the next 10.
- **Verification:** Ran against 329e460 (NOT pushed: no upstream branch). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; swift test --package-path VinylFeverNotes; swiftlint lint --strict; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none.
- **Owed:** M27 S0e's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — S0d — Arm A never inserts into the queue (`effort/the-dj-probe-arm-a-never-inserts`)

- **Result:** Arm A starts queues of up to 10 songs and replaces each completed queue without inserting; arm M keeps its CatchupPlayer flow. Arm A speech uses its own audio session and logs pause, seek, speech, resume, and queue replacement steps.
- **Verification:** Ran against baef62c (NOT pushed: no upstream branch). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; swiftlint lint --strict; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none. All required package and app test suites, simulator build, strict lint, and opt-in performance suites passed.
- **Owed:** M27 S0d's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — The DJ probe: arm A keeps playing after the voice · Dispatch 3 (`effort/the-dj-probe-arm-a-keeps-playing`)

- **Result:** Arm A speech now leaves the application audio session untouched, its keep-awake control is disabled, and audio-session mutations run on a dedicated actor. Session calls slower than one second are logged as session errors.
- **Verification:** Ran against f4188e1 (pushed to origin/effort/the-dj-probe-arm-a-keeps-playing). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; swiftlint lint --strict; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none. 168 mobile tests, 105 macOS tests, 94 Notes tests, 57 Listening tests, and 354 Core tests passed; strict SwiftLint passed; generic iOS simulator build passed.
- **Owed:** M27 S0c's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — The DJ probe fixed after its first walk (`effort/the-dj-probe-fixed-after-its-fir`)

- **Result:** Arm A now starts and fills through CatchupPlayer; keep-awake recovers after audio events and unduck failure; voice selection, rate, preview, and probe logging are available.
- **Verification:** Ran against 4f92b51 (pushed to origin/effort/the-dj-probe-fixed-after-its-fir). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -parallel-testing-enabled NO -skipMacroValidation test. Failed: none.
- **Owed:** M27 S0b's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — M27 · S0 — The DJ probe (`effort/the-dj-vinyl-fever-says-what-s-n`)

- **Result:** Added the Setup DJ probe with Music and Vinyl Fever player arms, silent keep-awake audio, two speech styles, and per-event JSONL logging. Play Catchup and the probe share the same catalog resolution and the Music arm reuses CatchupPlayer start-and-fill behavior.
- **Verification:** Ran against bf529d5 (pushed to origin/effort/the-dj-vinyl-fever-says-what-s-n). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build. Failed: none.
- **Owed:** M27 S0's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — The phone says it is offline, once (`effort/phone-says-offline`)

- **Result:** The iPhone reads NWPathMonitor state, retains cached Catchup data offline, avoids Apple Music calls without a connection, and refreshes visible Catchup when connectivity returns.
- **Verification:** Ran against 349a386 (pushed to origin/effort/phone-says-offline). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -only-testing:VinylFeverMobileTests/NetworkPathClientTests -only-testing:VinylFeverMobileTests/PlaylistCatchupModelTests -skipMacroValidation test. Failed: none.
- **Owed:** phone-says-offline's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — M26 · S3 — Up Next (`effort/the-phone-s-full-screen-player-w`)

- **Result:** Added the queue-unavailable Up Next panel with Music-backed shuffle and repeat controls.
- **Verification:** Ran against b9eaf6a (pushed to origin/effort/the-phone-s-full-screen-player-w). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverNotes; swift test --package-path VinylFeverListening. Failed: none. 146 iPhone simulator tests, 90 VinylFeverNotes tests, 57 VinylFeverListening tests, 354 VinylFeverCore tests, and 105 Mac app tests passed; iOS simulator build and Mac app build passed.
- **Owed:** M26 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — The phone’s full-screen player, with lyrics (`effort/the-phone-s-full-screen-player-w`)

- **Result:** Added the full-screen SystemMusicPlayer remote with seeking, volume, AirPlay, Note, and Why This Song, plus on-demand LRCLIB lyrics with synced scrolling and Music fallback.
- **Verification:** Ran against 3d621c0 (pushed to origin/effort/the-phone-s-full-screen-player-w). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverNotes; swift test --package-path VinylFeverListening. Failed: none. 139 iPhone simulator tests, 90 VinylFeverNotes tests, 57 VinylFeverListening tests, 354 VinylFeverCore tests, and 105 Mac app tests passed; iOS simulator build and Mac app build passed.
- **Owed:** M26 S1 + S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — Vinyl Fever iCloud Drive folder moves under jon-platform (`effort/vinyl-fever-s-icloud-drive-folde`)

- **Result:** Centralized the Mac iCloud root under jon-platform/Vinyl Fever, updated every Mac writer, setup-mac, the iPhone folder prompt, and live setup guidance. Added the ordered mini deployment runbook to PR #230.
- **Verification:** Ran against 0954c14 (pushed to origin/effort/vinyl-fever-s-icloud-drive-folde). Passed: xcodebuild -scheme VF Listening Poller -destination generic/platform=macOS -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: xcodebuild -scheme VF Listening Poller -destination platform=macOS -skipMacroValidation build (exit 65); xcodebuild -scheme VinylFeverListeningPoller -destination platform=macOS -skipMacroValidation build (exit 65). The poller also built for generic macOS with code signing disabled. Its signed build cannot run on this Mac because the local development profile omits this Mac certificate and device UDID.
- **Owed:** shared-icloud-folder Dispatch 1's device gate, in [device-passes.md](device-passes.md).

## 2026-11-30 — Catchup remembers where you left off (`effort/catchup-remembers-where-you-left-off`)

- **Result:** The iPhone now stores Catchup playback runs and device-local played marks, moves played songs to a separate section, and excludes them from Play All and Siri playback.
- **Verification:** Ran against 4bdf723 (pushed to origin/effort/catchup-remembers-where-you-left-off). Passed: swift test --package-path VinylFeverListening; swift test --package-path VinylFeverCore; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -parallel-testing-enabled NO -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: none. All required suites passed: 86 Notes, 57 Listening, 354 Core, 105 Mac, and 131 Mobile tests; both opt-in performance suites and the generic iOS simulator build passed.
- **Owed:** catchup-remembers-where-you-left-off's device gate, in [device-passes.md](device-passes.md).

## 2026-11-29 — The phone updates from TestFlight (`effort/testflight-for-the-phone`)

- **Result:** Adds a no-CloudKit iPhone TestFlight configuration, versioned build metadata, CI, focused lint, and setup instructions. The shared release-script change is on jon-platform `effort/testflight-without-cloudkit` (#204).
- **Verification:** Ran against bcd935b (pushed to origin/effort/testflight-for-the-phone). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverNotes. Failed: none. Package, macOS, iOS, and performance suites passed. CI lint passed on SwiftLint 0.63.3; the hosted package-test job skips because it requires Swift 6.4, and all local suites passed. The TestFlight dry run using jon-platform main's script stopped at preflight because it requires the current branch to be `main`; this checkout is `effort/testflight-for-the-phone`.
- **Owed:** testflight-for-the-phone's device gate, in [device-passes.md](device-passes.md).

## 2026-11-29 — Catchup starts from one song (`effort/catchup-starts-from-one-song`)

- **Result:** Catchup starts Music with the selected song alone, then fills Up Next in cancellable batches with single-song fallback and a visible note for skipped starts. The Siri intent uses the same playback path.
- **Verification:** Ran against 74690e7 (pushed to origin/effort/catchup-starts-from-one-song). Passed: xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation build; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test. Failed: none. 123 iPhone simulator tests passed; the Mac app build passed. Siri and real Music playback still need Jon’s device gate.
- **Owed:** catchup-starts-from-one-song's device gate, in [device-passes.md](device-passes.md).

## 2026-11-29 — Catchup plays, remembers its list, and answers to Siri (`effort/catchup-plays-and-remembers`)

- **Result:** The phone now shows a cached Catchup list immediately, resolves and queues a bounded playable run with visible timing and errors, and exposes Play Catchup through Siri and Shortcuts. Added a versioned local cache migration and updated the setup and architecture docs.
- **Verification:** Ran against aa10a9d (pushed to origin/effort/catchup-plays-and-remembers). Passed: xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverNotes. Failed: none. 112 iPhone tests passed. Siri recognition, physical Apple Music playback, and the background intent's device behavior remain for Jon's device gate.
- **Owed:** catchup-plays-and-remembers's device gate, in [device-passes.md](device-passes.md).

## 2026-11-28 — New Music Weekly: the Friday run and the phone (`m25/s5-new-music-weekly-the-friday-run`)

- **Result:** Added the weekly MCP workflow, missed-Friday alert, and automation guide, plus the pinned iPhone Weekly with hidden picks and scored outcomes. Retry staging is idempotent, and Catchup excludes the current week.
- **Verification:** Ran against 4caf4c1 (pushed to origin/m25/s5-new-music-weekly-the-friday-run). Passed: swift test --package-path VinylFeverCore; swift test --package-path VinylFeverNotes; swift test --package-path VinylFeverListening; xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test. Failed: none. The MCP self-test passed. The live smoke passed the Weekly instruction and tool-list checks and library overview; the existing recent_listening probe stalled on iCloud directory enumeration and the architect will retry it on the mini at re-review.
- **Owed:** M25 S5, M25 S6's device gate, in [device-passes.md](device-passes.md).

## 2026-11-28 — Tracked Playlist Catchup (`m25/s3-playlist-catchup-tracked-playlis`)

- **Result:** The helper records changed snapshots for playlists labeled tracked, and the phone lists unheard tracks with their sources in Playlist Catchup.
- **Verification:** Ran against 64b61a8 (pushed to origin/m25/s3-playlist-catchup-tracked-playlis). Passed: xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation test; xcodebuild -scheme VinylFeverMobile -destination generic/platform=iOS Simulator -skipMacroValidation build; xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation test; swift test --package-path VinylFeverCore; swift test --package-path VinylFeverListening; swift test --package-path VinylFeverNotes. Failed: none. Current head passed 57 Listening, 82 Notes, 348 Core, 105 macOS, and 98 iOS tests; the iOS simulator build passed.
- **Owed:** M25 S3, M25 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-11-27 — Staged playlists create themselves, with an alert when one can't (`m25/s1-staged-playlists`, #214)

- **Result:** Vinyl Fever's windowless --poll-listening run on the mini now creates each staged playlist whose songs all match, and writes a needs-review line when a song is ambiguous or not found, when Apple Music fails, or when a playlist with that name is already in Music. created and dismissed lines outrank needs-review, and a needs-review playlist archives after the usual 14 days. The phone and the Mac inbox show Needs you, with the count or the reason. The run sends one iMessage per needs-review line to the number set in Settings → Listening History, which also has Send test message. The daily backup still runs from the same path, and WatchPaths on the inbox starts a run within a minute of staging.
- **Verification:** VinylFeverCore 348 tests (339 on main after the test fix in #216, plus 9 for auto-create and alerts); VinylFeverNotes 76; VinylFeverListening 51; VinylFever macOS 105; VinylFeverMobile on the iPhone 18 Pro simulator 96; VinylFeverAppleMusicLive build.
- **Owed:** M25 S1, M25 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-21 — Album titles fill show date, venue, and location (`effort/album-title-fills-show-fields`)

- **Result:** Setlist parsing and the Live Shows Album editor now fill unknown show fields from well-formed live-show album titles while preserving explicit fields. The plan continues to compose its album from the resulting date, venue, location, and source.
- **Verification:** VinylFeverCore 339 tests; VinylFeverListening 51 tests; VinylFeverNotes 74 tests; macOS app 104 tests; iOS simulator build and 93 tests. The performance suites weren't required (no indexed paths changed); a core run missed its timing thresholds on Codex's machine.
- **Owed:** album-title-fills-show-fields's device gate, in [device-passes.md](device-passes.md).

## 2026-11-11 — The phone shows what the chat wrote (`effort/chat-writeups-on-phone`)

- **Result:** Staging now stores the chat’s optional labels, facts, paragraphs, and headings; playlist reviews include each song’s tag. The iPhone shelf displays those fields and preserves them in its cache.
- **Verification:** VinylFeverNotes (71 tests), VinylFeverCore (331 tests), VinylFeverMobile (93 tests), Mac app build, and iOS simulator build passed.
- **Owed:** chat-writeups-on-phone's device gate, in [device-passes.md](device-passes.md).

## 2026-11-11 — Bad tracks and slow Music handled (`effort/bad-tracks-and-slow-music`)

- **Result:** Apple Music page decoding skips malformed items, progress reports refresh failures, backup warnings show dates and resolve after clean copies, and stale library snapshots retry hourly with step-specific timeouts and logs.
- **Verification:** VinylFeverCore: 328 tests; VinylFeverListening: 51; VinylFeverNotes: 70; VinylFever macOS: 104; VinylFeverMobile on iPhone 18 Pro simulator: 89; generic iOS simulator build passed.
- **Owed:** bad-tracks-and-slow-music's device gate, in [device-passes.md](device-passes.md).

## 2026-11-08 — Effort — The phone remembers its shelf (`effort/phone-remembers-shelf`)

- **Result:** The iPhone now paints its shelf and song progress from a device-local SQLiteData cache before continuing its usual Music and iCloud refresh. Clean reads replace their cache; partial reads merge; failed reads preserve the last known state.
- **Verification:** VinylFeverMobileTests: 85 passed (81 with NowPlaying excluded, then its 4 tests in isolation); VinylFeverNotes: 70 passed; VinylFeverListening: 51 passed; VinylFeverCore: 327 passed; generic iOS Simulator build and macOS Vinyl Fever app build passed.
- **Owed:** This slice's device gate, in [device-passes.md](device-passes.md).

## 2026-11-08 — M24 · S5 — Create staged playlists on iPhone (`m24/s5-create-in-music`)

- **Result:** Vinyl Fever on iPhone now matches staged songs with the shared catalog and upload resolvers, handles choices and duplicates, creates the Music playlist, and appends the shared creation record. The shelf reflects creation state and the existing archive policy files deleted playlists.
- **Verification:** VinylFeverNotes 70 tests; VinylFeverAppleMusic 1; VinylFeverListening 51; VinylFeverCore 327; Mac app 102 tests; iOS app tests 77 (simulator); iOS app and test targets build-for-testing.
- **Owed:** M24 S5's device gate, in [device-passes.md](device-passes.md).

## 2026-11-08 — M24 Dispatch 2 — Shared matching and creation record (`m24/s3-shared-matching`)

- **Result:** Moved the Mac matching client into the shared Apple Music package, recorded upload routing and iCloud alias mirrors, and added cross-device creation records with Mac inbox reconciliation and phone archive rules.
- **Verification:** Listening (51), Notes (69), Core (327), Apple Music (1), Mac app (100), and iOS app (66) tests passed; generic iOS simulator build passed; mcp-smoke passed outside the sandbox.
- **Owed:** M24 S3, M24 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-11-08 — A player strip and visible song notes (`m24/s1-player-strip`)

- **Result:** Added a persistent Music transport strip for what is playing and made song note actions show their saved-note state.
- **Verification:** iOS Simulator build passed; 66 iOS tests across 10 suites passed.
- **Owed:** M24 S1, M24 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-06 — Finished New Music weeks from chat (`effort/finish-new-music-week`)

- **Result:** The chat can record or undo a New Music week finish. Unkept songs count as passed once a later library snapshot exists; on-request refresh reaches the Mac app and retries after five minutes.
- **Verification:** 63 VinylFeverNotes, 51 VinylFeverListening, 326 VinylFeverCore, 96 Mac app, and 61 iOS companion tests passed; iOS build, vf-mcp build, and mcp-smoke passed.
- **Owed:** finish-new-music-week's device gate, in [device-passes.md](device-passes.md).

## 2026-11-06 — Writes survive iCloud eviction (`effort/evicted-icloud-writes`)

- **Result:** Added a shared JSONL append that downloads existing iCloud files before coordinated writes and reports concise file-specific errors. New Music keeps its first picks for each saved week, and chat guidance now reports unsaved picks and staged playlist records.
- **Verification:** VinylFeverNotes: 61 tests passed; VinylFeverListening: 51; VinylFeverCore: 317; macOS app: 94; iOS simulator: 60; iOS simulator build passed. `mcp-smoke --self-test`, full `mcp-smoke` outside Codex's sandbox, and `check-handoff --strict` passed.
- **Owed:** evicted-icloud-writes's device gate, in [device-passes.md](device-passes.md).

## 2026-11-02 — Reviews count the keeps Jon saw (`effort/review-keeps-from-phone`)

- **Result:** The phone records finish-time outcomes and playlist reactions, and the MCP helper merges phone and Mac evidence for reviews. It foregrounds the taste-note trigger and learns from recent outcomes before playlist selection.
- **Verification:** VinylFeverNotes: 57 tests; VinylFeverCore: 313 tests; macOS app: 94 tests; iPhone Simulator: 60 tests; generic iOS Simulator build; vf-mcp build and mcp-smoke.
- **Owed:** review-keeps-from-phone's device gate, in [device-passes.md](device-passes.md).

## 2026-11-02 — M23 · S2 and S3 gates

- **Result:**
  - **S2 passed:** Jon finished *Pop with Bite* on the phone, the chat reviewed it, and the review
    showed on the phone. It missed his keeps, because it read a stale Mac snapshot. The fix is
    effort `review-keeps-from-phone`.
  - **S3 answered:** ChatGPT's Work chat made its own 15-minute monitor rather than using MCP
    Events, and it reaches `vf-mcp` through Codex, not the tunnel. No push milestone is
    needed. The full run is in the M23 brief's S3 section.
- **Verification:** the architect read `probe.log` (never written), the tunnel log (no requests),
  and the `playlist-reviews` log (the phone's `finished` at 15:57:51, the chat's `review` at
  16:09:19).

## 2026-11-02 — M23 · S3 — MCP Events probe (`m23/s3-mcp-events-probe`)

- **Result:** Added an opt-in MCP Events probe to vf-mcp with event discovery, validated signed subscriptions, persisted subscription state, and a command to fire the latest finished playlist.
- **Verification:** Passed: VinylFeverCore (308 tests), VinylFeverNotes (57), VinylFeverListening (51), macOS app (94), iOS Simulator app (58); mobile build passed. MCP Events probe tests: 5 passed.
- **Owed:** M23 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-11-02 — M23 · S2 — Done listening, and the chat's review (`m23/s2-done-listening`)

- **Branch:** `m23/s2-done-listening`
- **Result:** Added the append-only playlist review log, phone actions to mark a playlist done or reopen it, and MCP tools for the chat to read finished playlists and record reviews with their listening outcomes. The phone shows playlist status and the latest chat review beside the progress summary.
- **Verification:** VinylFeverNotes 57, VinylFeverListening 51, VinylFeverCore 303, macOS app 94, and iOS Simulator 58 tests passed; `scripts/mcp-smoke` and `check-handoff --strict` passed.
- **Owed gate:** After installation, Jon finishes a real playlist on the phone, asks the chat in a new conversation to review finished playlists, and sees the review on the phone. See [device-passes.md](device-passes.md).

## 2026-11-02 — M23 · S1: Jon's words, saved when he says them (`m23/s1-save-taste-words`)

- **Branch:** `m23/s1-save-taste-words`
- **Result:** the `vf-mcp` instructions and `record_taste_note` description direct the chat to save Jon's taste statements verbatim, confirm each save, and skip chat-authored text or paraphrases, playlist requests, unrelated small talk, and duplicate wording. Added regression assertions and smoke coverage for the served instructions.
- **Verification:** VinylFeverCore (302 tests), `vf-mcp` build, `scripts/mcp-smoke` against the built helper, smoke self-test, and `check-handoff --strict` passed.
- Jon's new-chat check remains owed: after install, Jon makes two unprompted taste statements in a new chat and confirms both land word for word in `notes-chat-<host>.jsonl`.

## 2026-10-31 — M22 · S4 — Jon's words and the chat's, told apart

- **Branch:** `m22/s4-chat-description`
- **Result:** `stage_playlist` records Jon's request and the chat's description verbatim; the playlist view distinguishes newly attributed requests from older unattributed ones. The M22 brief is archived at `docs/milestones/archive/M22-playlist-progress.md`.
- **Verification:** Notes (55), Core (302), Listening (51), Mac app (94), iPhone Simulator (55), generic iOS device build, and `check-handoff` passed.

Jon's M22 S4 gate remains owed with the prior device gates.

## 2026-10-31 — M22 · S3 — The archive

- Branch: `m22/s3-archive`
- Result: derived archive status from the authorized Music library read and the 24-hour grace period. Added Active/Archived segments with counts, selection clearing, archived detail copy, and the empty Archived message. Reused the successful library read for playlist progress.
- Verification: VinylFeverNotes (53 tests), VinylFeverListening (51), VinylFeverCore (302), iPhone Simulator (55), Mac app (94), generic iOS Simulator build, generic iOS device build, and `check-handoff` passed.
- Jon's S3 delete-and-refresh and newly staged playlist device gates remain owed with the prior device gates.

## 2026-10-31 — M22 · S2 — Heard, kept, and passed

- Branch: `m22/s2-heard-kept-passed`
- Result: moved the Foundation-only listening log models, codec, reader, and artist identity into `VinylFeverNotes`; added a shared Mac/mobile song key and indexed playlist progress; builds the evidence index off the main actor and updates it incrementally after keeps and notes. Missing listening-log folders now hide statuses until the data is available.
- Verification: VinylFeverNotes (46 tests, including the 50 ms progress-index performance gate), VinylFeverListening (51 tests and its performance suite), VinylFeverCore (302 tests), Mac app (94 tests), iOS Simulator (51 tests), generic iOS device build, and `check-handoff` passed.
- Jon's M22 S2 iPhone and iPad gate remains owed with the prior device gates.

## 2026-10-31 — M22 · S1 — Room for the actions, and Jon's words in his own type

- Branch: `m22/s1-room-actions`
- Result: gave playlist songs a dedicated row of labeled capsule actions and styled Jon's request and notes in serif italic with a leading rule.
- Verification: Listening, Notes, Core, Mac app, iOS Simulator, and generic iOS device builds passed.

## 2026-10-30 — M21 · S4: Notes from the playlist

- Branch: `m21/s4-playlist-notes`.
- Added a playlist note sheet available for every song row, saving `source: playlist` v1 notes through coordinated folder access. Playlist detail now reads notes from all `notes*.jsonl` files, matches title and artist with the shared song matcher, sorts newest first, and shows saved notes immediately. Added package, app, and `vf-mcp` coverage. Made the existing playlist append request encoder use sorted JSON keys so its byte-level golden test is deterministic.
- VinylFeverNotes (31 tests), Listening (55), Core (300), Mac app (94), and iOS Simulator (46) passed. Generic iOS Simulator and device builds passed. Jon's four-step M21 S4 device gate remains owed, along with the prior device gates.

## 2026-10-30 — M21 · S3: Keep a song in Jon's playlists

- Branch: `m21/s3-keep-file-song`.
- Moved playlist roles, the roles codec, playlist song references, and the Apple Music request encoder into Foundation-only `VinylFeverNotes`. Added pure keep-target selection, including the roles-file fallback and date-year handling. The iPhone app now lists editable keeper playlists, marks songs already present, and adds the resolved catalog or library song to selected playlists through paged Apple Music API calls. Each successful row shows where it was kept; failed playlists remain visible with the API reason.
- VinylFeverNotes (29 tests), Listening (55), Core (299), Mac app (94), and iOS Simulator (40) passed. Generic iOS device build and `check-handoff` passed. The opt-in Core performance run still exceeds the one-second threshold for `recommendationOutcomesAtJonsScale`; this slice does not touch that code. Jon's M21 S3 real-keep gate remains owed with the M21 device checks.

## 2026-10-30 — M21 · S2: Artwork and playback

- Branch: `m21/s2-artwork-playback`.
- Added injectable MusicKit library, catalog, and system-player clients. Playlist rows resolve on demand as they become visible, preferring the uniquely named staged playlist before library and catalog matches; results stay cached for the app session. Resolved songs and the staged playlist show artwork, song rows show current playback, and Play, Play All, “Sounds like”, and Play Next drive `SystemMusicPlayer`. Music access remains optional, with reasons visible when access is unavailable.
- VinylFeverNotes (24 tests), Listening (55), Core (299), Mac app (94), and iOS Simulator (18) passed. Generic iOS Simulator and device builds passed; `check-handoff` passed. Jon's six-step M21 S2 device gate remains owed.

## 2026-10-30 — M21 · S1: The playlists and their reasons

- Branch: `m21/s1-playlists-view`.
- Replaced the mobile setup landing screen with a Playlists `NavigationSplitView`; moved the M20 setup form and its tests into a Setup sheet. Added Foundation-only shelf projections for staged playlist batches, song familiarity and reasons, counts, and the shared staged-date formatter. Added injected ledger-folder and date dependencies, partial-download and folder-access states, pull-to-refresh, and shelf model coverage.
- VinylFeverNotes (24 tests), Listening (55), Core (299), Mac app (94), and iOS Simulator (18) passed. Generic iOS Simulator and device builds passed; `check-handoff` passed. Jon's iPad and iPhone S1 gate remains to run with the M21 device checks.

## 2026-10-30 — M20 · S2: Why This Song

- Branch: `m20/s2-why-this-song`.
- Moved recommendation ledger records and codec into `VinylFeverNotes`, added Foundation-only answer selection and spoken text, and exposed the “Why This Song” App Intent and setup preview. The intent shares S1 song identification, reads coordinated recommendation files including iCloud placeholders with an eight-second deadline, and appends per-device evidence under `Probes/why-<device>.jsonl`. Music Feedback now rejects notes made only of repeated “cancel” words.
- VinylFeverNotes (23 tests), Core (299), Listening (55), Mac app (94), and iOS Simulator (14) passed; iOS Simulator and generic iOS device builds passed. `check-handoff` passes. Jon's seven-step post-install iPhone/iPad gate remains owed. The next dispatch awaits the architect's plan PR.

## 2026-10-29 — M20 · S1: Music Feedback intent

- Branch: `m20/s1-music-feedback-intent`.
- Added the `VinylFeverNotes` Foundation package, moved the shared taste-note codec into it, and extended v1 notes with optional `catalogID`. Added Music Feedback identification with the S0 staleness rule, a Siri/App Shortcut intent with a short pick list and dictated note, coordinated per-device note and probe writes, and setup-screen last-note and identification-test surfaces.
- Added package/MCP/mobile coverage and the package verification command. Package, Listening, Core (including `vf-mcp`), Mac app, iOS Simulator, and generic iOS device checks pass. Jon's six-step iPhone and iPad gate remains owed.

## 2026-10-29 — M20 · S0: The app target and the device probes

- Branch: `m20/s0-mobile-probe`.
- Added the iOS 27 `VinylFeverMobile` app (bundle ID `com.jonphillips.vinylfever`): a setup screen for folder access and MusicKit authorization, and the "Vinyl Fever Probe" App Intent. Each run appends one line to `Vinyl Fever/Probes/m20-s0-<device>.jsonl` through the folder bookmark, with file coordination. The line holds the player snapshot, the newest 5 recently played songs, any recently played error, and the previous failed write's time and error.
- `VinylFeverCore` is unchanged and stays macOS-only; the app doesn't link it. S1 adds a small cross-platform package for the note format.
- The iOS Simulator build and 4 mobile tests, Core, Listening, and macOS app tests passed. A signed device build passed. Jon's device runs on the iPad and iPhone remain owed, along with the gates listed in `NEXT_UP.md`. `NEXT_UP.md` stays on S0 until the architect records the probe results.
- Fix (`m20/s0-bookmark-scope`): the first iPad device run lost folder access on the second probe. The stale-bookmark refresh saved a copy outside the folder's access, which carries no access. The refresh now happens inside the access, and the setup screen opens access before saving the bookmark it picked. Device check: three probes in a row on the iPad, with no re-grant.

## 2026-10-29 — M18 · S8: The tools enforce the year and carry the questions

- Branch: `m18/s8-enforce-year-questions`.
- `stage_playlist` requires a `year` key on every track and rejects missing years before writing. `check_tracks` returns the same unresolved `openQuestions` projection as `list_playlists`.
- Core and Listening package tests, macOS app tests, and `check-handoff` passed. The opt-in Core performance suite exceeded timing thresholds in full-suite runs; its isolated Taste Intelligence suite passed.
- The laptop check used temporary copies of the live snapshot and note files. Jon had answered the soft-vocal pair on 2026-10-29; the copies contained no unresolved questions (4 questions, 4 answers), so `check_tracks` omitted `openQuestions`. S8's Jon gate carries the open-question interaction check forward.


## 2026-10-29 — M18 · Dispatch 7 S7 (`m18/s7-label-at-create`)

Playlists created from the inbox receive a pending `vinyl-fever` role immediately, keyed by name
until a unique name appears in a library snapshot. Snapshot adoption silently replaces the
temporary catalog ID with Music.app's ID. Playlist Roles shows pending entries as waiting for sync,
and a failed roles write leaves the created playlist intact with the fallback message.

Core (300 tests), Listening (55 tests), and macOS app (93 tests) passed; Core and Listening also
passed with `VF_PERF_TESTS=1`; `check-handoff` passed. Jon's S7 sync-and-adoption gate remains owed,
along with the listening-settings two-Mac check, M17 S2, M17 S3, M18 S2, and M18 S6 gates. Advanced
`NEXT_UP.md` to M18 · S8.

## 2026-10-29 — M18 · Dispatch 6 S6 (`m18/s6-open-questions`)

`list_playlists` now returns up to three unresolved taste questions from the existing notes, using
the `taste_notes` projection. It reads notes once and omits `openQuestions` when none remain or
the notes cannot be read. Updated the connector instructions to use those questions, show each
staged song's year and rationale, call out missing years or unverified references, and avoid
restaging a batch to fix a year.

Core (297 tests) and the `vf-mcp` build passed from a clean checkout. The read-only laptop check
against a copy of the live taste notes and snapshot returned no `openQuestions`. `check-handoff`
passed. Jon's S6 gate remains owed, as do the listening-settings two-Mac check, M17 S2, M17 S3,
M18 S2, and M18 S5 step 2 gates. Advanced `NEXT_UP.md` to M18 · S7.

## 2026-10-27 — M18 · Dispatch 4 S5 (`m18/s5-playlist-roles`)

The app now checks every loaded or refreshed library snapshot for unlabeled user, smart, and
subscription playlists. It shows a dismissible main-window banner, opens Playlist Roles filtered
to Unlabeled from Settings, and remembers dismissed playlist IDs per Mac. On the same check, it
labels playlists named by processed inbox requests or recommendation ledger batches as
`vinyl-fever`, without overwriting existing roles, and reports each automatic label once. Banner
names prioritize playlists not yet dismissed, then use snapshot order; "newest" isn't available
because the snapshot has no playlist creation dates.

Core (295 tests), Listening (55 tests), and the macOS app (90 tests) suites passed. `check-handoff` passed.
Jon's playlist-role gate remains owed, as do the two-Mac listening-settings check and M17 S2, M17
S3, M18 S2, and M18 S4 gates. Advanced `NEXT_UP.md` to M18 · S6.

## 2026-10-27 — M18 · Dispatch 3 S4 (`m18/s4-taste-questions`)

Added question and answer kinds to the existing taste-note format, UUID handles, cross-host
answer links, evidence context, and derived open-question state with expiry and a three-question
limit. `record_taste_note` validates known question IDs and records skipped answers; `taste_notes`
returns open questions before notes and attaches the newest answer to each answered question.
Question and answer lines stay out of song-note evidence. Legacy Music Feedback lines keep their
existing decoding and deduplication. Updated the MCP instructions and renamed the setup check to
Music Feedback.

Core (293 tests) passed and `vf-mcp` built. The read-only copy audit decoded 10 nonempty notes
from the two live note files, skipped the two intentionally blank shortcut records, and found no
open questions. The MCP smoke self-test passed; live smoke reached `library_overview` but
`recent_listening` could not open the local `2026-10.jsonl` listening log. Jon's post-install
question, answer, and skip gate remains owed. Advanced `NEXT_UP.md` to M18 · S5.

## 2026-10-26 — M18 · Dispatch 2 S2 (`m18/s2-recommendation-outcomes`)

Added shared outcome classification for New Music weeks and recommendation batches, release-age
bands, per-source baselines, the New Music blind-pick ledger, late Selections-add exclusions, and
request/reason/reference capture for staged discoveries. `recommendation_outcomes` reports each
batch with coverage and reasoning; `check_tracks` includes the latest recommendation outcome.
Reference checks use actual playlist membership, including unlabeled playlists. The five
architect fixes were preserved: reordered `RecommendationBatch` arguments, a single notes read in
staging, explicit closure intermediates, corrected playlist membership verification, and the
write-tool annotation for `record_new_music_picks`.

Review follow-up keeps New Music pick batches out of staged recommendation evidence and latest
outcomes, chooses the first covered picks per week (so an uncovered attempt can be retried), rejects
empty picks, and memoizes latest outcomes until ledger, snapshot, listening, or role inputs reload.
The classifier builds its play-window index once; `check_tracks` and `playlist_tracks` skip outcome
work when no recommendation evidence is present. Added MCP goldens, uncovered/familiar and retry
tests, missing-year and latest-why checks, and cache-refresh coverage for ledger and snapshot changes.

Core (289 tests; full `VF_PERF_TESTS=1` suite passed), Listening (55), and macOS app (82) suites
passed; `scripts/mcp-smoke` passed with 16 tools and `check-handoff` passed.
The read-only laptop check found the S1 batch "2024 Selections: 15 New Discoveries" with 15 songs,
all pending, all in the unknown release band, and no reasoning recorded. Jon's two-week New Music
pick gate and discovery staging check remain owed. Advanced `NEXT_UP.md` to M18 · S4.

## 2026-10-26 — M16 · Dispatch 5 S4 (`m16/s4-connector-build`)

The app bundle now carries the commit, dirty state, and build time. `library_overview` returns that
stamp, Settings → Chat Access shows it, and the install smoke check verifies the helper reports
the installed commit. After smoke, the installer names pre-swap helpers by their owning app and
reminds ChatGPT and Codex sessions to refresh their tools. Updated the install guide.

Core (277 tests), Listening (55), and macOS app (82) suites passed; `vf-mcp` builds; both script
self-checks, shellcheck, code-signature verification, and `check-handoff` passed. The built helper
reported the same commit as its bundle and read recent listening coverage. Jon's post-install
connector and refresh gate remains owed. Advanced `NEXT_UP.md` to M18 · S2.

## 2026-10-25 — M19 · S1 daily backup set (`m19/s1-daily-backup`)

Added one daily backup set from both live app launch and listening-poller runs. The local set contains an online SQLite copy, coordinated iCloud files, processed inbox files, and a SHA-256 manifest; unchanged files use hard links. Shrink, missing, and unreadable logs are recorded, with unreadable files falling back to the prior copy. Local and iCloud retention, Settings status, setup warnings, and restore instructions are included.

Core (272 tests), Listening (55 tests), and macOS app (80 tests) suites passed; `shellcheck scripts/setup-mac` passed. The isolated setup check showed the expected Time Machine and daily-set warnings. Jon’s laptop backup gate remains owed. Advanced `NEXT_UP.md` to M18 · S2.

History, newest first. The PR that completes a dispatch adds an entry naming its branch
(jon-platform ADR-0005 D5). No dispatch reads this file.

## 2026-10-25 — M18 · Dispatch 1 S1 (`m18/s1-recommendation-ledger`)

Added the coordinated per-host recommendation JSONL ledger, pure familiarity evidence, and
`recommended` evidence in `check_tracks` and `playlist_tracks`. `stage_playlist` now logs
surviving songs and reports ledger write failures without failing staging. Updated chat
instructions. Listening (55), Core (259), and macOS app (78) tests pass. The read-only laptop
check against the 2026-10-23 snapshot and the archived 15-song batch found all 15 unfamiliar;
five artists already had library tracks, and none had a listening start before staging. Jon's
stage/check gate remains owed.

## 2026-10-25 — M17 · Dispatch 3 S3 (`m17/s3-taste-notes`)

Added the Core reader for shortcut and chat taste notes, conflict-copy deduplication, coverage,
time-only listening candidates, and the `taste_notes` / `record_taste_note` MCP tools. Song
checks and playlist tracks now include note evidence. `setup-mac` creates the empty VF Note file
and links the shortcut recipe. The shared live-client guard now has a direct test used by both
the app and poller. Core (254), Listening (55), and macOS app (78) tests pass; the mutation check
fails when the guard returns true; the Listening Poller build and shellcheck pass. An isolated
setup-mac apply twice left the notes file unchanged on the second run. Jon's CarPlay and chat gate
remains owed.

## 2026-10-24 — M17 · Dispatch 2 S2 (`m17/s2-exposure-curation`)

Fixed Apple Music playlist paging and catalog requests, cached-ID recovery, and a persisted
six-hour local attempt throttle. Exposure reading now skips and counts malformed or newer lines,
deduplicates weeks across host files, and never blocks a listening poll. Snapshot curation writes
only non-empty changes, uses the injected date and listening host, and cannot prevent snapshot
refresh. `kept_and_passed` now precomputes play keys; baselines exclude pending weeks and share
artist identity normalization. Listening (54), Core (251), and macOS app (77) tests pass; Listening
and Core pass with `VF_PERF_TESTS=1`; the universal macOS 15 poller build passes. A scratch-only
live probe fetched the 2026-10-23 New Music week (25 tracks); `kept_and_passed` returned all 25 as
pending. The JSONL line and full tool response are in PR #126. No live taste exposure file or
lease was changed. Jon's mini-save gate remains owed until two weeks are saved there.

## 2026-10-23 — M17 · Dispatch 1 S1 (`m17/s1-playlists-snapshot`)

Snapshot v2 carries every user and subscription playlist with ordered members, outside-library
track text, and `disliked`. `playlist-roles.json` in iCloud Drive's Taste Intelligence folder holds
Jon's roles: the Settings → Taste editor writes it, with suggestions and the 2018 rule. `vf-mcp`
adds `list_playlists` and `playlist_tracks`, and `check_tracks` gains evidence by role, `heard`
days, and `unlabeledPlaylistCount`. Core (245) and Listening (44) pass with and without
`VF_PERF_TESTS=1`, and the macOS app's 73 tests pass. The read-only read of Jon's library took
15.2 s: 148 playlists and 8,220 outside-library tracks. Jon's gate (labeling roles, then the
15-song ask in ChatGPT) passed 2026-10-24. The architect added this bookkeeping at Jon's direction.

## 2026-10-22 — Effort: Listening settings refresh, and full poll errors (`effort/listening-settings-refresh`)

Both Settings windows refresh listening state when activated, and Vinyl Fever's Re-probe refreshes
the lease too. Poll failures now retain the Foundation domain, code, file path, and underlying
errors in saved error text and public logs. Listening (44) and Core (233) tests pass with and
without `VF_PERF_TESTS=1`; macOS app tests (71) and the `VF Listening Poller` build pass. Jon's
two-Mac device check remains owed in #123.

## 2026-10-22 — M13 · Dispatch 6 S5 (`m13/s5-handover-chain`)

Resolved the newest known listening list through up to four handover links, added strict
same-poller overlap collapse, and added **Poll now** to both Settings surfaces. Listening (41),
Core (233), and macOS app (70) tests pass; both performance suites and the macOS 15 poller build
pass. Read-only replay of Jon's streams counted the 33 Discover Station plays once with 4 synthetic
songs at the 7:27 pm cut, and once with 2 synthetic songs against the current streams. The S5
laptop ↔ mini handover and Poll now device gate remains owed to Jon.

## 2026-10-22 — M13 · Dispatch 5 S4 (`m13/s4-handover-recovery`)

Recover recent plays across poller handovers from the previous holder's stream, record handover
windows as v2, and show a coverage gap when the old stream cannot be recovered. Both takeover
surfaces now ask launchd to start the agent after registration, avoiding concurrent in-process
polls. Listening (35), Core (233), and macOS app (68) tests pass; both performance suites and the
macOS 15 poller build pass. A read-only replay of the saved 2026-10-22 streams resolves 19 plays
mini → laptop, then 0 laptop → mini. Jon's S4 device gate remains owed.

## 2026-10-22 — M16 · Dispatch 4 S3 (`m16/s3-hardening`)

Hardened install process detection and rollback/reopen behavior, moved fresh-Mac setup checks
after prerequisite installation, and made stale-build relaunch await the installed app launch.
Added focused stale-build bundle-date tests and kept timing checks opt-in. ShellCheck, Core and
Listening suites (normal and perf), macOS app tests, the full install/MCP smoke run, and
`build-listening-poller` passed. The generated-project checks passed with XcodeGen available;
the stripped-PATH run reached its final report and correctly reported missing prerequisites.
The stale-copy alert interactions (including with the installed copy already running) remain owed
to Jon on the laptop; LaunchServices would not open the temporary copied bundle (`-10827`). The
temporary test copy and process were removed. Existing M13 S2, M13 S3, and M16 S2 device gates also
remain owed. `NEXT_UP.md` has no queued dispatch. Jon passed the stale-copy alert check on the laptop
on 2026-10-22, on the merged #117 build, in all three cases.

## 2026-10-21 — M16 · Dispatch 3 S2 (`m16/s2-setup-mac`)

Added the role-based `scripts/setup-mac` checker and idempotent repairs, centralized machine
constants, and extracted the `~/music-chat` files. ShellCheck passed. On the laptop, Build and Chat
reports had no failures; removing `xcodegen` and unloading the tunnel agent were detected and
repaired. Repeating Build and Chat `--apply` with the installed app and setup intact made no
changes. The music-chat scratch-home check preserved customized files and added only the missing
`CLAUDE.md`. Jon's Intel mini Poll-role gate remains owed after merge; its exact steps are in M16
S2. `NEXT_UP.md` has no queued dispatch. Jon passed the Intel mini Poll-role gate on 2026-10-22.
FileVault is on there, which blocks automatic login, so the mini needs a manual login after a restart.

## 2026-10-21 — M16 · Dispatch 2 S1 (`m16/s1-install-vinyl-fever`)

Added `scripts/install-vinyl-fever` to generate, build, verify signing and this Mac's
provisioning profile, install with rollback protection, restart the tunnel agent, and run the
MCP smoke probe. Added `scripts/mcp-smoke` for `initialize`, `tools/list`, `library_overview`, and
`recent_listening`. ShellCheck and the dry run passed, and the initial laptop install and forced
profile failure passed. Architect review found issues in app-process detection, fresh-Mac
listening coverage, rollback tunnel restart, and platform checkout lookup; all were fixed. The
self-test passed. The rerun passed with the app open, the forced profile failure stopped before
installation, and the forced smoke failure restored the prior app and restarted the tunnel.
`lsof` confirmed the running helper used the restored bundle's inode. `NEXT_UP.md` points to M16 S2.

## 2026-10-21 — M16 · Dispatch 1 S0 (`m16/s0-safe-database-home`)

Moved the live database to `~/Library/Application Support/VinylFever/VinylFever.sqlite`, safely
adopted and preserved a verified Vinyl Fever database from SQLiteData's shared default path, and
replaced Debug schema erasure with typed refusal of newer data plus pre-migration backups. Added
the database path to Settings and updated the replacement-Mac guide. Listening and Core suites and
the macOS app tests pass. Plan #107 approved the database migration policy. After two fix rounds
(the adoption's staging WAL and a duplicate-copy guard, then limiting that guard to live launches),
it merged as #108. Jon passed the laptop device gate on 2026-10-21: the running pre-S0 copy was
refused, then adoption carried all 83 aliases, the recipe, the policy, and 75 run records, and a
pre-S0 build started on an empty `SQLiteData.db` without touching the new file.

## 2026-10-21 — M13 · Dispatch 4 S3 (`m13/s3-in-app-poller`)

Added Vinyl Fever's headless listening poller and hourly agent, with confirmed takeover in both
settings surfaces. A takeover clears the new holder's saved diff baseline so its first fetch is
`baseline`. Listening, Core, and macOS app tests pass; the poller app builds; `check-handoff`
passes. The M13 S1 Intel mini, S2 iPad, and S3 laptop↔mini device gates remain owed. Jon passed
the laptop↔mini gate on 2026-10-22: both handovers were clean, but the mini → laptop baseline
silently absorbed 19 plays from its 40-minute hole (see M13 S3 and `open-questions.md`).

## 2026-10-20 — M15 · Dispatch 2 S1 (`m15/s1-artist-aliases`)

Added a pure alias candidate finder, local `artistAliases` decisions in SQLiteData, the Settings
review sheet, atomic `artist-aliases.json` export, and alias-aware app and `vf-mcp` indexes.
Alias chains collapse to one canonical key and decisions can be undone. Listening, Core, and
macOS app tests pass; `check-handoff` passes. The schema change is escalated to Jon. After one
fix round (the finder's rules and a two-column primary key; Jon approved the schema), it merged
as #101. Jon passed the Settings/device gate on 2026-10-21, so M15 is complete.

## 2026-10-20 — M14 · Dispatch 2 S1 (`m14/s1-vf-mcp-uploaded-albums`)

`check_tracks` now returns `uploadedAlbums`: up to 5 named albums of Jon's uploads, most played
first, matched with `ArtistIdentity`. The shared upload-candidate clamp is lifted, and the picker
keeps 3. The `vf-mcp` instruction head, `PlaylistContract.trackRules`, `PLAYLIST-CONTRACT.md`,
and the `~/music-chat` template tell the model to use an upload's exact album as the hint. Core
and macOS app tests pass. Jon passed the iPad device gate the same day, so M14 is complete.
(#97 merged without this entry; the M15 S1 plan PR added it.)

## 2026-10-20 — M15 · Dispatch 1 S0 (`m15/s0-artist-identity`)

Added `ArtistIdentity` to `VinylFeverListening` and adopted it across library ownership and
grouping, upload routing, catalog scoring, and listening history. `vf-mcp` now builds its log
with the library identity when a snapshot is available. Listening and Core tests and the macOS
app tests pass; `check-handoff` passes. On an 87,000-track, 8,000-artist fixture with one third
suffix variants, the index build measured 3.46 s before and 3.64 s with `ArtistIdentity`.
Advanced `NEXT_UP.md` to M14 S1.

## 2026-10-20 — M13 · Dispatch 3 S2 (`m13/s2-listening-tools`)

Added the `recent_listening` MCP tool, period-based `top_artists` and `top_tracks` from the
listening log, coverage in log-backed results, coordinated lazy reads with modification-time
cache invalidation, and a Listening History status section in Settings. Updated MCP setup guidance
and the `~/music-chat` template. Core and macOS app tests pass; `check-handoff` passes. The ChatGPT
iPad device gate remains owed, as does M13 S1's Intel mini gate.

## 2026-10-20 — M14 · Dispatch 1 S0 (`m14/s0-library-route`)

Added the Apple Music library album and song search routes, exact upload matching with the
catalog resolver's retry/backoff, and mixed catalog/upload playlist create and append payloads.
Snapshot routing offers uploaded copies when catalog matching fails, and preview rows identify
uploads by album. Core, Listening, and macOS app tests pass; `check-handoff` passes. Live Apple
Music API calls and the iPhone playback gate remain unverified/owed.

## 2026-10-18 — M13 · Dispatch 2 S1 (`m13/s1-listening-poller`)

Added the `ListeningPoller` model and coordinated listening store, plus the universal VF Listening
Poller app with authorization, hourly `SMAppService` agent setup, and status window. Added the
poller setup guide and tests for baseline, subsequent fetches, lease skipping, authorization and
fetch failures, and UTC month naming. Core tests and the macOS app tests pass. The build script
verified arm64 and x86_64 slices and the app signature. The live MusicKit call and agent
registration remain unverified; Jon's Intel mini device gate is owed. The gate closed on
2026-10-21 from the log: 26 hourly fetches with no gaps after the baseline (171 items, 6 pages),
every later fetch reading 1 page. The plays half had passed on 2026-10-20.

## 2026-10-18 — M13 · Dispatch 1 S0 (`m13/s0-listening-engine`)

Added the pure `VinylFeverListening` package target with the versioned JSONL codec, paged
recently-played diff, log merge and period queries, coverage reporting, and lease rules. Core
tests and the macOS app test suite pass. The live MusicKit request remains unverified; S1 stays
gated on Jon's developer-portal profile and mini prerequisites.

## 2026-10-18 — M12 close-out (`m12/close-out`, architect)

Jon passed the S2 device gate (ChatGPT on the iPad through the `vinyl-fever` tunnel, Claude Code
in `~/music-chat`, an 8.9 s first call), and M12 is closed. The architect folded in the gate's
fixes: the inbox's icon-only Discard is now a labelled **Dismiss** (it files the item under
`Processed/`, never deletes it), `stage_playlist`'s `description` carries schema guidance so
process notes stay out of Apple Music, the index-arrival observation test now tests arrival, and
the app shell skips its launch snapshot refresh in the test host. Decision 1 is no: Last.fm (S3)
is dropped.

## 2026-10-17 — M12 · Dispatch 3 S2 (`m12/s2-vf-mcp`)

Added the `vf-mcp` executable on jon-platform's `MCPServerKit`, the library read tools and
playlist staging tool, and the app's reviewable playlist inbox. Settings now shows the helper and
snapshot paths and copyable Claude Code, Codex, and tunnel setup. Core and macOS app tests pass.
The ChatGPT iPad-through-tunnel and Claude Code device checks remain owed.

## 2026-10-17 — M12 · Dispatch 2 effort mcp-server-kit (jon-platform `effort/mcp-server-kit`)

jon-platform#74 merged (squash `b6f48d6`): `MCPServerKit` (the stdio JSON-RPC loop and tool registry, plus the `mcp-hello` sample), `LLMHandoffKit.HandoffInbox`, and `scripts/mcp-tunnel`. The architect's review fixed three gate blockers in the script (the real `tunnel-client` flag is `--health-listen-addr`, `init --force` replaces an existing profile, and the LaunchAgent gets a PATH that finds `tunnel-client`), plus line splitting on LF only, a non-trapping instructions check, and ISO 8601 dates in `.json(_:)`. Jon passed the `mcp-hello` iPad gate the same day.

## 2026-10-16 — M12 · Dispatch 1 (S0 + S1)

Branch: `m12/s0-library-snapshot`

Added the versioned library snapshot codec and pure index, wired Music.app bulk reads and atomic snapshot storage, and added library annotations and heavily played removal to playlist review. Core and macOS test suites passed. The live ScriptingBridge read and the Mac device checks remain unverified.

#72 merged 2026-10-17 (squash `6b96ae5`) with the architect's gate fixes: manual refresh requests Automation permission; bulk reads use raw Apple Events, because ScriptingBridge drops `missing value` items; dates use a `Date.ISO8601FormatStyle` codec. Jon passed the device gate the same day.

## 2026-10-15 — M11 catalog search retry (`fix/catalog-search-retry`)

Jon's first device run of M11 surfaced two failures. "Failed to request developer token" came from
the wildcard signing profile and is fixed in #69. HTTP 429 "API capacity exceeded" came during a
30-track resolve. Catalog searches now retry rate-limited and 5xx responses (3 attempts, 1 s then
2 s plus jitter, on the injected clock), search concurrency drops from 4 to 2, and the unreadable
429 body maps to a readable "try again" error. The Playlists area gains **Retry Failed Searches**.
Create and append never retry. The device gate is still owed.

## 2026-10-15 — M11 · Dispatch 2 playlist creation (`m11/s1-apple-music-playlists`)

Added the MusicKit catalog resolver and playlist create/append flow, the Playlists area, and
ChatGPT Project setup instructions. The S1 and S2 device gate remains owed on Jon's Mac. Core
tests pass and the app test bundle compiles. The architect's macOS 27 review run identified
model-test and duplicate-handling fixes, addressed in PR #67; a separate pre-existing
`CollectionInboxAppendTests` failure remains outside this dispatch. `check-handoff` passes.

## 2026-10-14 — M11 · S0 playlist contract and scorer (`m11/s0-playlist-contract`)

Added the `VF-PLAYLIST: v1` instructions and strict decoder, including marker warnings, formatting
recovery, and visible reporting for dropped tracks. Added the catalog match scorer with title-aware
feature cleanup, same-song album matching, version penalties, and hint/date tie-breaks; pinned the
Project instructions byte-for-byte in a test. Advanced `NEXT_UP.md` to M11 · Dispatch 2 (S1 + S2).
Core tests and the app build pass; the app test target
requires macOS 27 and could not run on this Mac's macOS 26.6.2. `check-handoff` passes.

## 2026-10-14 — One true import folder (`effort/one-true-import-folder`)

Passthrough MP3/M4A tracks are copied from `Working/` into `Output/`, and all import and verification
paths now use `Output/`. Reconciled M6 · S2 tracking: its Plan action bar and terminal Output
disclosure landed in #35; track-row condensation landed in #50. The next dispatch is M11 · Dispatch 1
(S0), set by #63.

History before 2026-09-29 lives in the milestone ledgers (`docs/milestones/`) and merged PRs:
M5 setlist normalizer (#30/#31), M7 collection recipes (#40–#44), M8 policy binding (#46/#48),
M9 manual append metadata (#51–#53), M10 collection inbox (#55/#56 and follow-ups #58–#60).

## 2026-09-29 — Adopt the ADR-0005 document shape (`chore/token-discipline`)

Retired `CURRENT_HANDOFF.md` (last touched 2026-07-10; its M10 front had since shipped). Split it into
`docs/NEXT_UP.md` (M6 · S2 remainder), `docs/efforts/archive/one-true-import-folder.md`, and the
parked/pending items in `docs/open-questions.md`; added `docs/verification.md`.
