# Effort — The phone re-reads the playlists that count as kept

**Status:** Ready to dispatch.
**Summary:** The phone keeps each counted playlist's tracks in memory and re-reads a playlist only
when Apple Music's `lastModifiedDate` changes. Songs added on the Mac don't always change that date,
so a song filed in a Selections playlist never counts as kept until the app is quit. Pull-to-refresh
now always re-reads, and an automatic refresh reuses a saved read only while it's under 10 minutes old.
**Related:** [kept-in-any-playlist in DONE-LOG](../../DONE-LOG.md) · [Efforts index](../README.md)

Branch `effort/phone-rereads-kept-playlists`, from a fresh `main`. One PR. iPhone only: no schema
change, no iCloud change, no Mac change.

## Why

Jon, 2026-12-13, on **New Music Weekly — 2026-12-11** after finishing it: "The chat picked 6; you
kept 0 of them, and 0 it didn't pick." On Dec 11 the Mac's curation log shows *Burn Me Blue* (Remi
Wolf, a pick) and *Hold Me* (swim school, not a pick) added to **2026: Jon's Selections**, so the line
should say "kept 1 of them, and 1 it didn't pick." The bar showed 2 kept: *Everest* and *Anywhere
But This*, the chat's extras, which Jon kept later.

- Pull-to-refresh, with no error shown: still 0 and 0.
- Force-quit and reopen, then pull-to-refresh: "kept 1 … and 1." The rule from
  kept-in-any-playlist (#257) is right. The read was stale.

**What the code does today (architect, 2026-12-13).**
- `KeepLibraryTrackCache` (`KeepLibraryClient.swift`) is an in-memory actor that lives as long as the
  app process. `keptTrackKeys(_:)` re-reads a playlist only when its `lastModifiedDate` is nil or
  differs from the saved entry's.
- Pull-to-refresh fetches the library playlist list fresh (`PlaylistShelfModel.refresh`). But
  Selections came back with the same `lastModifiedDate` after Jon's Mac-side adds, so the old tracks
  were reused. iOS keeps the app suspended for days, so "until the app quits" can mean days.
- `PlaylistProgressModel.refresh` and `PlaylistCatchupModel.refresh` both go through this cache, so
  Catchup's "already kept" filtering goes stale the same way.

## Changes

- **One read mode, chosen by the caller.** Add to `KeepLibraryClient.swift`:
  `enum KeptTrackRead: Sendable { case reuseRecent, fresh }`. `keptTrackKeys` takes it as its second
  argument: `([KeepLibraryPlaylist], KeptTrackRead)`.
- **The cache stops trusting the date alone.** `KeepLibraryTrackCache` takes a `now: @Sendable () -> Date`
  in its `init` (the live value passes `{ Date() }`; tests pass a controlled clock). Each entry records
  `readAt`. A playlist is read again when any of these holds:
  - the mode is `.fresh`;
  - there's no entry, or the playlist's `lastModifiedDate` is nil or differs from the entry's;
  - the entry is older than `KeepLibraryTrackCache.maxAge`, 10 minutes.
  Otherwise its saved tracks are reused, as today.
- **Pull-to-refresh is `.fresh`.**
  - `PlaylistProgressModel.refresh` and `PlaylistCatchupModel.refresh` each gain
    `read: KeptTrackRead = .reuseRecent` and pass it to `keptTrackKeys`.
  - The shelf list's `.refreshable` passes `.fresh` to both.
  - The playlist detail view's `.refreshable` passes `.fresh` to the progress refresh. Its
    sheet-dismiss refresh shares the same closure today, so give that closure a `KeptTrackRead`
    parameter: `.fresh` from `.refreshable`, `.reuseRecent` from the sheet dismiss.
  - Launch, return to the foreground, and the shelf's sheet dismiss keep the default `.reuseRecent`.
- **No new UI.** Pull-to-refresh already shows its spinner while the reads run.

## Done when

- `KeepLibraryTrackCacheTests`, with a probe reader and a controlled clock:
  - `.reuseRecent` twice, 9 minutes apart, with the same `lastModifiedDate`: one read.
  - `.reuseRecent` again at 11 minutes: a second read.
  - `.fresh` with the same date, 1 minute after a read: a second read.
  - A changed `lastModifiedDate` still reads again, and a nil one always reads (the existing tests,
    updated for the new signature).
  - **The bug:** the reader first returns Selections with song A. It then returns A and B with the
    same `lastModifiedDate`. A `.fresh` read lists both A and B as kept in Selections.
- `PlaylistProgressModel` and `PlaylistCatchupModel` tests: a stubbed `keptTrackKeys` records the mode
  it was called with. Default `refresh` passes `.reuseRecent`, and `refresh(…, read: .fresh)` passes
  `.fresh`.
- Green per [../verification.md](../../verification.md). Append the gate below to `device-passes.md`.

**Gate (Jon, phone and Mac).** Don't quit Vinyl Fever on the phone at any point.
1. Open a finished New Music Weekly on the phone and note its "you kept" line.
2. On the Mac, add one of its songs you haven't kept to the Selections playlist for its year.
3. Once the song appears in that playlist in Music on the phone, pull to refresh on the playlist's
   screen. The bar's green segment and the "you kept" line both go up by one.
