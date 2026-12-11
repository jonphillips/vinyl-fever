# Effort — Copy collections from another Mac

**Status:** Done 2026-12-11 as #268.
**Summary:** When Jon moved his Vinyl Fever work to the Mac mini, its Collections, Policies,
and Recipes were empty: they live in the Mac's own database, and nothing syncs it. Each Mac's
daily backup already puts a copy of its database in iCloud Drive. Settings → Backups gains
**Copy Collections from Another Mac…**: pick a Mac's newest backup, see what's new, and copy its
collections, policies, recipes, and artist aliases into this Mac's database, keeping everything
already here. Collections' empty state points to it. Collections also gains **Delete
Collection…**, which nothing offers today.
**Related:** [M19 Backups](../../milestones/archive/M19-backups.md) · [Efforts index](../README.md)

Branch `effort/copy-collections-from-another-mac`, from a fresh `main`. One PR. Mac only: no
schema change, no iCloud format change, no iPhone change. Jon added the delete on 2026-12-11,
before dispatch: "Can we include in this next effort the ability to delete a collection in the
UI? Not the actual songs or anything, just the drop zone."

## Why

Jon, 2026-12-11: "I moved my Vinyl Fever work to the Mac Mini, so some of the configuration I had
on my laptop: Collections I want to be able to drag songs to, etc., Policies, are all gone."

**What the architect found and did (2026-12-11).**
- The database is `~/Library/Application Support/VinylFever/VinylFever.sqlite` on each Mac, with
  no CloudKit. The laptop's last iCloud copy was
  `iCloud~com~jonphillips~platform/Documents/Vinyl Fever/Backups/Jon_MBP/VinylFever-2026-12-02.sqlite`.
  The app makes the backup (`VinylFeverApp.swift:102`), so the copies stopped when the laptop
  stopped running the app.
- That copy held 5 compilation albums, 1 collection policy, 1 recipe, 83 artist aliases, and 88
  runs. The mini held 1 album, made that morning. Both databases had the same migrations.
- With the app quit, the architect merged the laptop's rows into the mini's database by hand
  (`ATTACH` and `INSERT … SELECT` in one transaction, after a `.backup` to
  `Backups/VinylFever-before-laptop-merge-2026-12-11.sqlite`). Foreign-key and integrity checks
  passed and all 6 albums show. This effort makes that a feature, so the next move doesn't take an
  architect.

**Why not CloudKit (Jon agreed, 2026-12-11).** This data configures file work that happens on the
Mac with the music library drive, and moving that work to another Mac is rare and one-way. Half
the database (tool paths, the watch folder, run history) describes one Mac and shouldn't sync.
And turning on sync for tables that already have rows is a project under the house sync laws:
existing rows never upload without a data migration. `open-questions.md` records when to revisit.

## Changes

- **Core, pure, tested (`VinylFeverCore/Backup/`):**
  - `OtherMacBackups.list(iCloudBackupRoot:thisHost:)` returns one entry per other Mac: its folder
    name, its newest `VinylFever-<yyyy-MM-dd>.sqlite`, and that date. It skips this Mac's folder,
    using the same safe-name rule `DailyBackup` writes with (share it, don't copy it).
  - `CollectionsCopy.preview(from:into:)` opens the backup **read-only**, counts its rows in the
    tables copied (below), and counts how many of them are new here: an `id` not already present,
    and for an accepted alias, a `variant` not already accepted here.
  - `CollectionsCopy.copy(from:into:)` inserts only the new rows, keeping their ids, in **one write
    transaction** on the app's own database, in this order: `collectionPolicies`,
    `collectionRecipes`, `compilationAlbums`, `artistAliases`, then `sourceLabels` where
    `isBuiltIn = 0`. A row already here is left alone, never overwritten. It returns the counts
    copied.
  - **Schema check, before preview or copy:** copy the backup to a temporary file and run
    `Schema.registerMigrations` on the copy, so an older backup is brought up to this build's
    schema without touching the original. A backup with a migration this build doesn't know is
    refused: "That Mac's backup is from a newer Vinyl Fever. Update this Mac first."
- **Not copied:** `appSettings` (tool paths and the watch folder belong to each Mac), `runRecords`
  and `runFileOutcomes` (another Mac's history), and built-in source labels (every Mac seeds them).
- **Settings → Backups:** a **Copy Collections from Another Mac…** button, enabled when
  `OtherMacBackups.list` isn't empty. It opens a sheet:
  - A picker of the other Macs, each with its newest backup's date, e.g. *Jon_MBP — Dec 2*.
  - The preview: "5 collections, 1 policy, 1 recipe, 83 artist aliases. New here: 4
    collections, …". Copy is disabled when nothing is new.
  - A note when the backup is more than 7 days old: "This is that Mac's newest backup. If you've
    changed collections there since, open Vinyl Fever on that Mac first. It backs up once a day,
    when it launches or polls."
  - Cancel, and **Copy** as the default button. Copy first makes a backup of this Mac's database
    in `VinylFever/Backups/`, named like the pre-migration backups (reuse that function), then
    copies. The sheet then shows the counts copied, and Done.
- **Collections' empty state:** when this Mac has no compilation albums and another Mac's backup
  exists, the empty state adds a **Copy from Another Mac…** button that opens the same sheet.
- **Delete a collection.** A collection (a `compilationAlbums` row: the drop zone, its settings,
  and its cover) can't be removed today; the tile's context menu has only Edit….
  - **Where:** **Delete Collection…** in the tile's context menu and at the bottom of the Edit
    sheet (destructive role), and Edit ▸ Delete (⌫) on the selected tile through
    `.onDeleteCommand`. All three call one `AppModel` method, and its enablement comes from the
    model: disabled while that collection's append is building, converting, or importing.
  - **Confirm first:** "Delete “<name>”?", with "Removes this collection from Vinyl Fever. Songs
    already in Music and your original files aren't touched." When its Inbox holds staged files,
    add "Its <n> staged files in the Inbox are removed too." Delete (destructive) and Cancel.
  - **What it does:** drain that collection's Inbox through `collectionInboxClient.drain` (the
    app's own staged copies only), then delete the row. If the drain fails, show the error and
    keep the collection, so no orphaned Inbox is left behind. Nothing references
    `compilationAlbums` by foreign key, so the row goes alone: its policy and recipes stay, and
    run history is untouched. If the collection was selected or open in the Append section, the
    selection clears and the section closes.
  - **With the copy:** a collection deleted here comes back if another Mac's backup still has it,
    since Copy treats its id as new. That's expected; the preview shows it in "New here".
- **The copy is a logged run** (`runRecords`, a new kind `collectionsCopy`): the source Mac, the
  backup's date, and the counts, like other runs.

## Done when

- `OtherMacBackups` tests: this Mac skipped; the newest file per Mac chosen; a folder with no
  backups skipped; files that don't match the name pattern ignored.
- `CollectionsCopy` tests, on temporary databases built with `Schema`:
  - Into an empty database, it copies every configuration row and keeps the ids.
  - Into a database that already has some of the same ids, it copies only the new rows and leaves
    the existing rows unchanged.
  - An accepted alias whose `variant` is already accepted here is skipped, not a failure.
  - A recipe or album whose policy comes along is linked to it after the copy (foreign keys on,
    `foreign_key_check` empty).
  - `appSettings`, `runRecords`, and built-in source labels are untouched.
  - A backup missing the newest migration is migrated on a temporary copy, and the original file's
    bytes don't change. A backup with an unknown migration is refused.
  - A failure partway leaves the database unchanged (one transaction).
- The sheet's model: preview counts, Copy disabled with nothing new, the stale-backup note after 7
  days, a pre-copy backup made before the write, and the result counts shown.
- Delete tests on the model: it removes the row and drains only that collection's Inbox; its
  policy, recipes, and run records stay; a selected or open collection clears; it's disabled
  while that collection's append runs; and a drain failure keeps the row and reports the error.
- Green per [../verification.md](../../verification.md). Append the gate below to `device-passes.md`.

**Gate (Jon, the Mac mini).** Settings → Backups → Copy Collections from Another Mac… → *Jon_MBP*
appears with its date, and the preview says nothing is new (the architect's merge already copied
it). Copy is disabled. Then on the laptop, open Vinyl Fever, add a test collection, and quit. The
next day, open Vinyl Fever on the laptop so that day's backup runs. On the mini, the sheet now shows
*Jon_MBP* with the new date and 1 new collection. Copy → it appears in Collections. Delete the test
collection on both Macs: right-click its tile → Delete Collection… names it, Delete removes the
tile, and on the laptop ⌫ on the selected tile does the same. Any songs you dropped on it are
still in Music.
