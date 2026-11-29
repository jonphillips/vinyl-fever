# Effort — Catchup plays, remembers its list, and answers to Siri

Status: Dispatched
Summary: Playlist Catchup on the phone rebuilds its whole list on every launch (about a minute) and its Play buttons spin and never start music. The list moves into the phone's cache database and shows at once, playback queues a bounded run and shows its errors, and a new Play Catchup App Intent starts the list from Siri or the Action button without opening the app.

Related: M25 (Playlist Catchup, #218) · [phone-remembers-shelf](archive/phone-remembers-shelf.md) (the
phone's cache database) · M20 (the phone's App Intents) · [Efforts index](README.md)

Branch `effort/catchup-plays-and-remembers`, from a fresh `main`. One PR. Phone only: no iCloud
format change, no Mac change.

## Why

Jon, 2026-11-29: "there's no local storage of the songs … it has to fetch them fresh when I go back to
the app, and that can take a minute. Also, none of the play buttons seem to work. Play all spins for a
minute and does nothing … no song ever plays." Then: keep Catchup inside Vinyl Fever (not an Apple
Music playlist), because Keep and Note live there, and offer a "Play Catchup" action that Siri
answers to under a few phrasings.

**What's true today (architect reading of `c1be4c0`, 2026-11-29).**

- **Nothing is cached.** `PlaylistCatchupModel.refresh` runs after the shelf refresh in
  `PlaylistHomeView`'s `.task`, then reads the tracked-playlist folder, MusicKit's library playlist
  list, the roles file, **every Keepers playlist's tracks, one call each**, and the listening log
  back to 2018 (`earliestListeningDate`). Until all of that returns, `songs` is `[]` and the view
  shows "Loading Playlist Catchup…". Only then does `PlaylistPlaybackModel.prepareCatchup` start
  `catalogSongsByIDs`, and a row's Play button appears only once its song has resolved. All of it
  is thrown away on quit; the shelf and progress were cached by phone-remembers-shelf, Catchup
  wasn't.
- **Playback errors are invisible on Catchup.** `PlaylistPlaybackModel.play` writes
  `errorMessage`, but only `PlaylistDetailView` shows `playbackModel.errorMessage`
  (`VinylFeverMobileApp.swift` ~632). `PlaylistCatchupDetailView` shows only the Catchup model's
  own error. A thrown `playSongs` reads to Jon as a spinner that stops.
- **Play All can stop silently.** It calls `play(displayedSongs.first.id)`. If that song is in
  `notFoundSongIDs`, `resolveSong` returns `nil` and `play` returns with no message and nothing
  played.
- **Every Catchup play queues the whole list.** On the Catchup route `play` passes every resolved
  song (`songs.compactMap { resolvedSongs[$0.id] }`, possibly hundreds of catalog songs) to
  `MusicPlayer.Queue(for:startingAt:)` on `SystemMusicPlayer`. Batch playlists mostly play through
  `playPlaylist` (a library playlist), which works for Jon. **Architect's leading suspect for
  "nothing plays", not confirmed:** nobody has reproduced it on a device, and a catalog song with no
  `playParameters` (not playable in the storefront) in the queue is the other candidate. This
  effort fixes both and makes the failure visible, so the gate settles it.

## Changes

### 1. Catchup remembers its list

- **Migration `"v2 catchup cache"`** in `MobileDatabase.migrate`, after `"v1 shelf cache"` (merged
  migrations are immutable). One table, `cachedCatchupSong`, in `ShelfCache.swift`:

  | Column | Type | Notes |
  |---|---|---|
  | `id` | TEXT PK | the catalog ID (`PlaylistCatchupSong.id`) |
  | `position` | INTEGER NOT NULL | order in `PlaylistCatchup.make`'s output |
  | `title`, `artist` | TEXT NOT NULL | |
  | `album`, `releaseDate` | TEXT | nullable |
  | `dateAdded` | REAL | nullable |
  | `sources` | TEXT NOT NULL | JSON `[String]` |

  Map to and from `PlaylistCatchupSong` in `ShelfCache` (as `CachedSongProgress` does); don't add
  `Codable` to `VinylFeverNotes`. The table is a rebuildable cache, so
  phone-remembers-shelf's Decision 4 (a broken file is deleted and rebuilt) still holds.
- **`PlaylistCatchupModel` shows what it last knew.** Before its first refresh of the launch, it
  loads the cached rows into `songs` and `sources` (sorted by `position`) and sets `isAvailable`,
  but only when `keepClient.isAuthorized()`. Zero rows means no cache, so a caught-up list still
  shows "Loading…" until the first refresh; that's acceptable.
- **Refresh writes the cache.** A successful refresh replaces `cachedCatchupSong` wholesale. A
  folder-access error behaves as today (setup message, empty list) and leaves the rows. Any other
  error keeps the cached list on screen and shows the error, instead of today's clear.
- **Load the cache in `PlaylistHomeView`'s `.task`** next to `model.loadCache()` and
  `progressModel.loadCache()`, before any refresh. Song resolution
  (`playbackModel.prepareCatchup`) then starts from the cached list, without waiting for the
  refresh. The existing `onChange(of: catchupModel.displayedSongs.map(\.id))` re-prepares when the
  refresh changes the list.

### 2. Catchup plays

- **One queue rule, shared by the app and the intent.** Add
  `PlaylistCatchup.queueIDs(_ songs: [PlaylistCatchupSong], startingAt id: String?, limit: Int) -> [String]`
  in `VinylFeverNotes`. It returns the IDs from `id` onward (from the top when `nil`), at most
  `limit`. Use `limit` **100** (Decision 2).
- **`PlaylistPlaybackModel.play` on the Catchup route:**
  - Queue the resolved, playable songs among `queueIDs(displayedSongs, startingAt: songID, limit: 100)`.
    Resolve only those IDs, not the whole list. Playable means resolved **and `playParameters != nil`**;
    a resolved song without play parameters joins `notFoundSongIDs`, so its row shows "Not in Apple
    Music" as today.
  - **Play All** starts at the first playable song in `displayedSongs`, not at `first`. If none in
    the window is playable, set `errorMessage = "None of these songs are playable in Apple Music."`
  - Every early return that plays nothing sets `errorMessage`. No silent returns.
- **Show playback errors on Catchup.** `PlaylistCatchupDetailView` shows
  `playbackModel.errorMessage` under the header, as `PlaylistDetailView` does.
- **Know where it hung.** Log with `os.Logger` (subsystem the app's bundle ID, category
  `"playback"`) the queue size and the time taken by resolve, `queue =`, and `play()`, plus any
  error. If `play()` hasn't returned after **15 s**, set
  `errorMessage = "Music didn't start. Try again, or open Music."` and clear `isPreparingPlayback`,
  even though the call may still finish.

### 3. Play Catchup from Siri and the Action button

- **`PlayCatchupIntent`** (`VinylFeverMobile/PlayCatchupIntent.swift`). Title "Play Catchup",
  description "Play the unheard songs from your tracked playlists." It runs without opening the
  app: declare it with `supportedModes` (`.background`), not the deprecated `openAppWhenRun`
  (see the `app-intents-whats-new-27` skill).
  - It reads `cachedCatchupSong`. It doesn't run the full Catchup refresh, which takes far longer
    than Siri waits.
  - It reads through the same `defaultDatabase` that `VinylFeverMobileApp.init` prepares. Confirm
    that `init` runs before a background intent's `perform`. If it doesn't, move the preparation
    into one function that both call.
  - It takes `queueIDs(cached, startingAt: nil, limit: 100)`, fetches them in one
    `catalogSongsByIDs` call, keeps the playable ones, and plays them with `playSongs`. Do the
    playback last, since `perform` can be retried.
  - Dialogs:
    - Success: "Playing Catchup: *N* songs."
    - Empty cache: "Open Vinyl Fever once to build Catchup."
    - MusicKit not authorized: "Allow Apple Music in Vinyl Fever first."
    - Nothing playable: the app's message from change 2.
    - Any thrown error: its description.
- **Phrases**, added to `VinylFeverShortcuts` (an App Shortcut phrase must contain the app name):
  - `"Play Catchup in \(.applicationName)"`
  - `"\(.applicationName) Catchup"`
  - `"Play \(.applicationName) Catchup"`
  - `"Start Catchup in \(.applicationName)"`

  `shortTitle` "Play Catchup", `systemImageName` `"arrow.uturn.forward"` (the shelf's icon).
- **Docs.** In `technical-architecture.md` → Persistence, add the Catchup table to the phone
  database's list of caches. Add a short *Play Catchup by voice* section to
  `docs/setup/new-music-weekly.md` covering the four phrases and Jon's own two-word option: a
  Shortcut he names "Catchup" in the Shortcuts app that runs Play Catchup, so "Hey Siri, Catchup"
  works, and the Action button can run it with no words at all. Tell him not to start its name
  with "Play", which Siri hands to Music as a song search.

## Decisions

1. **Catchup stays in Vinyl Fever** (Jon, 2026-11-29). An Apple Music playlist kept in sync would
   get Siri, CarPlay, and the Watch for free, but Keep and Note only work in the app. So Siri gets
   an App Intent instead.
2. **Queue at most 100 songs from where Jon starts.** A whole-list queue is the leading suspect,
   and an afternoon of listening is under 100 songs. 100 is a guess, not a measured limit: if
   the gate shows 100 still fails while a short run plays, the follow-up lowers it.
3. **The intent plays the cached list.** It may include a song heard since the last refresh; the
   next refresh in the app drops it. That's the price of answering inside Siri's timeout.
4. **No "Ketchup" phrase up front.** App Shortcut phrases train Siri on our own word, and a
   misspelt phrase would show in the Shortcuts app. Add one only if the gate shows Siri mishears
   "Catchup".
5. **Resolved MusicKit `Song`s aren't cached.** Resolution starts from the cached list straight
   away and covers at most one batch of 100 per play, so Play buttons should appear in seconds.
   Caching `Song` JSON is a later step, and only if they don't.

## Done when

- **`VinylFeverMobileTests`**, each with its own test database:
  - **Shown before the read.** With cached Catchup rows and a folder read that suspends until the
    test releases it, `songs` and `sources` match the cache in `position` order. Releasing the read
    shows the fresh result and rewrites the table.
  - **Round trip.** A new `PlaylistCatchupModel` on the same database shows the list a refresh
    wrote.
  - **Errors.** A generic error keeps the cached list. A folder-access error shows the setup
    message.
  - **Not authorized.** Cached rows aren't shown.
  - **Migration.** A database from a v1-only build migrates to v2 with its shelf tables intact.
  - **Play.**
    - Tapping song *k* queues `queueIDs` from *k*, capped at 100, minus unplayable songs, and
      starts at *k*.
    - Play All with an unplayable first song starts at the first playable one.
    - Nothing playable sets the message.
    - A thrown `playSongs` sets `errorMessage`.
    - A `play()` that never returns sets the timeout message after 15 s, on a test clock: add a
      `@Dependency(\.continuousClock)`.
  - **Intent.** With the dependencies overridden, `PlayCatchupIntent.perform` returns each of
    the five dialogs above, and on success calls `playSongs` with the first 100 playable cached
    songs.
- **`VinylFeverNotes` tests** for `PlaylistCatchup.queueIDs`: from the top, from the middle, an
  unknown ID, and the limit.
- `xcodebuild -scheme VinylFeverMobile … test` passes (per `verification.md`), and the Mac app
  builds.
- Closeout (ADR-0005 D16) adds the gate below to `device-passes.md`.

**What tests can't show:** whether `SystemMusicPlayer` really plays the queue, whether Siri hears
the phrases, and whether a background `perform` sees the prepared database.

**The gate** (after install on the iPhone):

1. Open Catchup and let it load. Force-quit, relaunch, and open Catchup again. The list appears at
   once, and its Play buttons appear within a few seconds.
2. Tap Play on a song partway down. It plays within a few seconds, and the next song in Music's
   Up Next is the next Catchup song. If it doesn't play, the screen says why. Note the message
   for the architect.
3. Tap Play All. The top playable song plays.
4. With Vinyl Fever force-quit, say "Hey Siri, Vinyl Fever Catchup" and "Hey Siri, play Catchup
   in Vinyl Fever". Each one plays Catchup and Siri says how many songs.
5. Make a Shortcut named "Catchup" that runs Play Catchup. "Hey Siri, Catchup" plays it. Put it
   on the Action button and press it.

## Out of scope

- **Lyrics in Vinyl Fever** (Jon, 2026-11-29: a separate problem). It's in `open-questions.md`.
- **A source filter on the intent** ("play Catchup from Pitchfork"). Later, if Jon asks for it.
- **Re-reading only what changed** for the Catchup refresh. Its Keepers tracks and listening-log
  reads are the slow part, as the shelf's are. It falls under the same open question.
- **The Mac and `vf-mcp`.** Their Catchup is unchanged.
