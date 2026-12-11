# Effort — Live Shows: fix a row and keep going

**Status:** Ready to dispatch.
**Summary:** In the Live Shows window, a file with no title shows "Missing title", and nothing in
the window can give it one or drop the file. The show is stuck at "1 problem" and Import stays
disabled. This effort makes the missing title editable like every other title, and adds **Remove
Song…**, which moves a row's audio file to the Trash and drops its title, so the show lines up and
Import continues.
**Related:** [M28 Live Show window](../../milestones/archive/M28-live-show-window.md) · [Efforts index](../README.md)

Branch `effort/live-shows-fix-a-row`, from a fresh `main`. One PR. Mac only: no schema change, no
iCloud change, no iPhone change.

## Why

Jon, 2026-12-11, with a screenshot of *Kenny Loggins - 1982-12-12 Frank Erwin Center, Austin, TX
(FM) [TTD]*: "I need to be able to edit a song title (like the missing one) or delete a song from
the list and continue on." The folder has 25 FLAC files and the setlist has 24 titles. Row 25 is
`25 unknown.flac` (0:31), with "Missing title". The toolbar says "1 problem" (`fileCountMismatch`).

**What the code does today (architect, 2026-12-11).**
- `ShowTableRow.rows` pairs sorted files with `setlistDraft.tracks` by position. A row with a file
  and no track has the ID `.file(id)` and draws a static `Label("Missing title")`, not a field.
- Every row that has a track already has an editable `TextField` (`setTrackTitle`).
- The context menu and ⌫ act on `selectedTrackIDs`, which holds only `.track` rows. So on row 25,
  Insert, Delete, and Move are all disabled.
- Nothing removes a file. `ShowPlan` zips files with titles, and any count difference is a
  blocking `fileCountMismatch`.

## Changes

- **A missing title can be typed.** A row with a file and no track draws the same plain
  `TextField` as the other rows, with the placeholder "Add title" and the orange warning icon while
  it's empty. The first character typed calls a new model method,
  `LiveShowModel.setTitle(_:forFileAt:)`. It appends tracks to `setlistDraft` until there's one at
  that row's position: any padding tracks between are empty, and stay flagged as `missingTitle`.
  Then it sets the title. Like the other title edits, this goes through the draft, so autosave
  writes `Working/setlist.txt` and the run is invalidated.
- **Remove Song… on a row with a file.** It's in the table's context menu, after Delete Title.
  It's enabled when exactly one selected row has a file, and the run isn't active.
  - **Confirm:** "Remove “<filename>”?", with "Moves this file to the Trash and removes its row
    from the show. You can put it back from the Trash in Finder." Buttons: Move to Trash
    (destructive) and Cancel. If the row has a title, add "Its title, “<title>”, is removed too."
  - **What it does:** one model method, `removeSong(fileID:)`. It moves the file to the Trash with
    a new `FileOperationClient.trashItem` (`FileManager.trashItem`). It refuses any URL outside the
    show folder, as `CollectionInboxClient` does for its root. Then it removes the file from
    `scannedShowFolder.audioFiles` and `currentMetadataByFileID` in place, with no rescan, so the
    draft and the selection survive. If the row had a track, that track is removed from the
    draft, keeping the rows below aligned. If the trash fails, show the error and change nothing.
  - **No in-app undo.** The Trash is the way back, and the confirm says so. ⌫ stays Delete Title.
    Remove Song has no key equivalent.
- **The rows update.** After either action the plan is rebuilt from the current folder and draft,
  as it is today, so the "1 problem" count and the Import button's reason clear when the counts
  match.

## Done when

- Model tests in `LiveShowModelTests`, with a stubbed `fileOperationClient` and a scanned folder
  of three files:
  - Two titles plus `setTitle("Encore", forFileAt: 2)` gives three tracks, the last titled
    "Encore". The plan has no blocking issues, and the run is invalidated.
  - One title plus `setTitle(_:forFileAt: 2)` pads one empty track, and the plan reports
    `missingTitle(trackIndex: 2)`.
  - Two titles plus `removeSong` of the third file (no title) trashes exactly that URL and leaves
    two files and two titles. The plan has no blocking issues.
  - Three titles plus `removeSong` of the second file removes that file and the second title, and
    the third file keeps the third title.
  - A trash failure leaves the files, the draft, and the metadata unchanged, and sets the error.
  - A URL outside the show folder is refused without a trash call.
  - Remove Song is disabled while the run is active.
- Green per [../verification.md](../../verification.md). Append the gate below to `device-passes.md`.

**Gate (Jon, either Mac).** Open the Kenny Loggins Austin 1982 show.
1. Click row 25's title, type "Outro", and Return. The orange "1 problem" clears and Import to
   Music… is enabled.
2. Right-click row 25 → Remove Song…. The dialog names `25 unknown.flac` and its title "Outro".
   Move to Trash leaves 24 rows with no problem, and the file is in the Trash.
3. Import to Music… runs to In Music.
