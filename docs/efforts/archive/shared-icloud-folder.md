# Effort — Vinyl Fever's iCloud Drive folder moves under `jon-platform`

Status: Ready
Summary: Everything Vinyl Fever writes to iCloud Drive (Backups, Listening, Probes, Taste Intelligence) moves from the top-level *Vinyl Fever* folder to `jon-platform/Vinyl Fever/`, with the path named once instead of seven times. The architect moves the folder on the mini at deploy. No schema, sync, or sharing change.

**Implements:** jon-platform [ADR-0013](../../../../jon-platform/docs/adr/0013-one-jon-platform-folder-in-icloud-drive.md)
Rollout step 3, per D5 and D6. Read the ADR first. Fit Happens and Yes Chef went first. They are iOS apps with
migration code; Vinyl Fever is the simpler case. Its Mac writers change one path, and the existing folder moves
by hand, once.

## Where the folder goes

Today: `~/Library/Mobile Documents/com~apple~CloudDocs/Vinyl Fever/`
After: `~/Library/Mobile Documents/iCloud~com~jonphillips~platform/Documents/Vinyl Fever/`

Everything under it keeps its current relative path. Only the root moves. The Mac app needs no new
entitlement, because it writes the container's Mac path directly (ADR-0013 D2).

## The work

1. **One constant for the root** (ADR-0013 D6). Define the new root once, in `VinylFeverListening`, which
   every Mac writer already imports (a lower module is fine if the package graph has one). Replace each
   hard-coded copy with it:
   - `VinylFever/VinylFeverApp.swift` (`runDailyBackup`'s `iCloudRoot`)
   - `VinylFever/Clients/LibrarySnapshotStore+Live.swift` (`artist-aliases.json`)
   - `VinylFeverCore/…/Clients/PlaylistCreationClient.swift`
   - `VinylFeverCore/…/Clients/PlaylistRolesStore.swift`
   - `VinylFeverCore/…/Playlists/LibraryMCPServer.swift` (two: `Listening`, `Taste Intelligence`)
   - `VinylFeverCore/…/Playlists/StagedPlaylistAutoCreator.swift`
   - `VinylFeverListening/…/ListeningStore+Live.swift`
   - `VinylFeverListeningPoller/ListeningPollerSettingsView.swift`'s `folderPath` label

   When you're done, `git grep 'com~apple~CloudDocs/Vinyl Fever'` finds nothing in Swift.
2. **`scripts/setup-mac`:** one variable for the new root. `taste_root` and `listening_root` derive from it.
   The `icloud_root` check, which tests whether iCloud Drive is on, stays as it is.
3. **iPhone and iPad app:** no path change. It reaches the folder through the bookmark Jon picked in Setup,
   and every path inside it is relative. Change `ProbeBookmarkStore`'s "Choose the Vinyl Fever folder
   first." to "Choose jon-platform → Vinyl Fever first.", so a new pick lands on the right folder.
4. **Live docs** name the new location: `docs/setup/README.md`, `docs/setup/music-feedback.md`,
   `docs/chatgpt/MCP-SETUP.md`, `docs/taste-intelligence.md`, and
   `docs/milestones/M20-music-feedback-intent.md`. Leave archived briefs, archived milestones, and
   `DONE-LOG.md` as history.
5. **The deploy runbook, in the PR body.** List the exact commands, in order, for the mini:
   - stop every writer: the app (the daily backup), the listening agent, and the `vinyl-fever` tunnel's
     `vf-mcp`, so no hourly run holds `Listening/lease.json`;
   - the move: `mkdir -p` the container's `Documents/`, then one `mv` of the whole `Vinyl Fever` folder into
     it, refusing if `Documents/Vinyl Fever` already exists;
   - install the new build with `scripts/install-vinyl-fever`;
   - start each writer again.

   Use the commands that `install-vinyl-fever` and the app's Login Items registration already use. Don't
   write a migration script. The architect runs the runbook on the mini after merge (D5).

**Verification:** build once and run the app's checks, per `docs/verification.md`. The move, the bookmark, and what Finder and Files show are device-only. Name them in the PR as unverified.

## After merge (architect, on the mini)

Run the PR's runbook before the new build runs anywhere. **Every Mac that runs Vinyl Fever gets the new build,
or an old one recreates the top-level folder** (D5). The mini runs everything. If Vinyl Fever runs on the
laptop, Jon quits it there before the move and doesn't open it until it has the new build.

## Device gate (Jon)

1. **Finder on the Mac:** iCloud Drive's top level has no *Vinyl Fever* folder. `jon-platform/Vinyl Fever` holds
   Backups, Listening, Probes, and Taste Intelligence. A day later it holds a new daily backup, and a new hourly
   fetch under `Listening/fetches/`.
2. **Chat:** record a taste note in a new chat. It lands in `jon-platform/Vinyl Fever/Taste Intelligence/`.
3. **iPhone:** open Vinyl Fever. The shelf and Catchup load. Leave a Music Feedback note: it saves, and Files
   shows it under `jon-platform/Vinyl Fever/Taste Intelligence/` with no top-level *Vinyl Fever* back. If the
   app asks for folder access, choose **jon-platform → Vinyl Fever** in Setup, then repeat. Either way, tell
   the architect whether it asked: that answers whether a bookmark follows the move.
4. **The old Music Feedback shortcut**, if it still appends to `notes.jsonl` itself: point its
   **Append to Text File** at `jon-platform/Vinyl Fever/Taste Intelligence/notes.jsonl`. Otherwise it
   recreates the old folder.

## Done when

The PR is green per `docs/verification.md`, no Swift file names the old path, the PR body carries the runbook,
and closeout runs (ADR-0005 D16) and adds the gate above to `device-passes.md`.
