# Effort — The artists Jon plays, as a file for Bright Lights

**Status:** Ready · **Summary:** After each library snapshot, Vinyl Fever writes `Exports/artist-plays.json` to its
iCloud folder: every artist Jon plays, with all the names Vinyl Fever groups under it, library plays, and the years
it's in Jon's Selections or Replay. Bright Lights, on the same mini, reads it to say "Jon played 214× · Big Thief" on
a show's listing. Deterministic, no model, no MCP change, nothing new on screen.
**Related:** [Efforts index](../README.md) · bright-lights ADR-0022 (the reader and why)

Branch `effort/artist-plays-export`, from a fresh `main`. Queued after install-mac-app Dispatch 2, the current `NEXT_UP.md`. One PR. No schema change, no MCP schema change, no
iPhone change. Every fixture is invented: the repo is public.

## Why

Jon, 2026-12-16: "how we could incorporate artist interest with Vinyl Fever behavior without using 1,000,000
tokens". Bright Lights is Jon's app for what's on at New York venues. On 2026-12-18 Jon chose this as its next
plan, with Phillips-Mini as Vinyl Fever's home. Bright Lights' Mac app runs its checks there too, so it reads this file directly and syncs only the artists that are on a
stage. The file is Vinyl Fever's: Bright Lights checks the version and refuses a newer one.

## Changes

1. **The document, `ArtistPlaysDocument`,** in `VinylFeverCore` (next to `ArtistAliasesCodec`), `Codable`,
   version 1:

   ```json
   {
     "version": 1,
     "generatedAt": "2026-12-18T09:00:00Z",
     "artists": [
       { "names": ["Example Band", "The Example Band"], "plays": 214,
         "selectionsYears": [2024], "replayYears": [2023, 2025] }
     ]
   }
   ```

   ISO 8601 dates, sorted keys. `artists` sorted by `plays` descending, then the first name.
2. **The builder, `ArtistPlaysExport.make(snapshot:aliases:roles:generatedAt:) -> ArtistPlaysDocument`,** pure:
   - **Groups** are `LibraryIndex`'s artist groups: tracks keyed by `ArtistIdentity` with the accepted aliases.
     `plays` is the group's summed `playCount`, as `top_artists` sums it.
   - **`names`**: the group's most-played track artist text first, then every other distinct artist text in the
     group and every accepted alias variant that maps to its key, in name order. Empty or whitespace names are
     dropped.
   - **Years**: for each playlist whose role (`PlaylistRoles`, from `playlist-roles.json`) is `keepers` or `replay`,
     its year from the name (`SelectionPlaylistName.pattern`, or "Replay YYYY" as `TasteIntelligence` reads it),
     kept only when it's `PlaylistRoleSuggestion.sharedAccountCutoffYear` or later. A group gets the year when one of
     the playlist's members is its track, or an outside member whose artist has its key. Ascending, unique.
   - **Kept** when `plays >= 5` or a year is present.
3. **The write.** `PlaylistBuilderModel`'s snapshot refresh writes it right after `ArtistAliasExporter.export`, to
   `VinylFeverListeningPaths.iCloudRoot/Exports/artist-plays.json`, atomically (write a temporary file, then
   replace), creating `Exports/`. A failure sets `librarySnapshotError` to "Library refreshed, but the artist file
   could not be written: …", as the alias export does, and doesn't stop the snapshot write.
4. **Documentation.** One row in `docs/taste-intelligence.md`'s diagram list of files under the iCloud folder:
   `Exports/artist-plays.json (derived, for Bright Lights)`.

## Tests

In `VinylFeverCoreTests`, invented artists only:
- Two spellings of one artist and an accepted alias come out as one entry with all three names, the most-played
  text first, plays summed.
- A Selections 2024 member and a Replay 2023 member give `[2024]` and `[2023]`; a Replay 2016 member gives nothing;
  an outside (non-library) Selections member counts by its artist text.
- An artist with 4 plays and no year is left out; with 4 plays and a Selections year it's kept.
- The document round-trips, its `version` is 1, and its encoding is byte-stable for the same input.
- The write lands at `Exports/artist-plays.json` under a temporary root, and a second write replaces it.

## Done when

The tests pass, the existing suites pass (`swift test` for VinylFeverCore, VinylFeverNotes, VinylFeverListening;
the macOS scheme's tests), and closeout appends the device gate.

## Device gate (Jon)

On Phillips-Mini, after installing this build: Vinyl Fever → refresh the library → Finder → iCloud Drive →
jon-platform → Vinyl Fever → Exports → `artist-plays.json` is there with today's `generatedAt`, and an artist you
play a lot is near the top with its Selections years.
