# Effort — Catchup remembers where you left off

Status: Dispatched
Summary: Catchup's list barely changes during a listening session, because Apple's play history reaches the listening log hours late and in bursts. The phone marks the Catchup songs it played, automatically from what Music is playing and by hand from a row's menu, and sinks them to a "Played on this iPhone" section at the bottom until the log catches up and they leave the list.

Related: [catchup-starts-from-one-song](archive/catchup-starts-from-one-song.md) (#224) ·
[catchup-plays-and-remembers](archive/catchup-plays-and-remembers.md) (#221, the phone's Catchup
cache) · M25 S4 (Playlist Catchup) · [Efforts index](README.md)

Branch `effort/catchup-remembers-where-you-left-off`, from a fresh `main`. One PR. Phone only: no
iCloud format change, no Mac change.

## Why

Jon, 2026-11-30: "I'm having a challenge remembering where I left off because the list doesn't seem
to change … can we mark things locally as listened to … or have listened to songs float to the
bottom so I can return to a large list later and remember where I left off." Then: **sink them**.

**What's true today (architect reading of `17305a9` and the iCloud listening log, 2026-11-30).**

- **No song is held on purpose.** `PlaylistCatchup.make` drops a song as soon as it's in the
  listening log (any play since 2018), in a Keepers playlist, in this week's New Music Weekly, or
  gone from every tracked playlist.
- **The log lags by hours.** The mini polls Apple Music's recently played songs every hour, but
  Apple releases them in bursts. On 2026-11-30 the poll found nothing for nine hours, then got 148
  plays at once (a `gap` fetch at 10:08 UTC). 2026-11-27 had the same shape, with 188 at once.
  That's Apple's history, not our poll rate, so polling faster won't help.
- **The phone re-reads only at launch and on pull to refresh**, and the Siri intent plays the
  cached list, so it can replay songs Jon heard an hour ago.
- **The list is newest first**, so its top never empties, and newly added songs land where Jon
  starts.
- **The list is large.** About 364 of the 405 tracked songs are unheard. Since 2026-11-29, 185 plays
  were logged and 12 were tracked songs, so the list shrinks too slowly to see.

## Changes

### 1. Two local tables

**Migration `"v3 catchup marks"`** in `MobileDatabase.migrate`, after `"v2 catchup cache"` (merged
migrations are immutable). Both tables are defined in `ShelfCache.swift`.

- **`catchupRunSong`**: the last Catchup run the phone started, in queue order.

  | Column | Type | Notes |
  |---|---|---|
  | `position` | INTEGER PK | 0 is the song that started |
  | `id` | TEXT NOT NULL | catalog ID |
  | `title`, `artist` | TEXT NOT NULL | for matching Music's current entry |

- **`catchupPlayedMark`**: songs played on this iPhone.

  | Column | Type | Notes |
  |---|---|---|
  | `id` | TEXT PK | catalog ID (`PlaylistCatchupSong.id`) |
  | `markedAt` | REAL NOT NULL | |

Map these in `ShelfCache`, as the Catchup cache does. Phone-remembers-shelf's Decision 4 still
holds: a broken file is deleted and rebuilt, so marks can be lost. That's acceptable (Decision 2).

### 2. Write the run when Catchup starts

- After `CatchupPlayer.start` returns `.started(song, skipped, remaining)`, replace
  `catchupRunSong` with `[song] + remaining`, in order. Skipped start songs aren't in the run.
- Both callers do this: `PlaylistPlaybackModel.play` on the Catchup route (Play and Play All),
  and `PlayCatchupIntent`. Use one `ShelfCache` function for both, so a Siri-started run is marked
  the next time the app is opened.
- A failed start leaves the previous run as it was.
- A write error is logged with the `"playback"` logger and doesn't stop playback.

### 3. Mark played songs automatically

- **The rule** goes in `VinylFeverNotes`:
  `PlaylistCatchup.playedBefore(_ entry: FeedbackSong, in run: [CatchupRunSong]) -> [String]`.
  It returns the IDs of the run songs before the first one that matches `entry`. It returns `[]`
  when nothing in the run matches. Match on `ListeningTextNormalizer.trackKey(artist:title:)`, the
  key Catchup already uses against the listening log. It drops guest credits from titles, which
  `MusicFeedback.matches` (case and accents only) doesn't. That matters when Music swaps in a
  library copy whose title differs. The song that's playing isn't marked, so stopping mid-song leaves it unheard.
  Add the `CatchupRunSong` value type alongside it.
- **The check.** `PlaylistCatchupModel` gets `notePlaying(_ entry: FeedbackSong?)`. It loads the
  run and inserts a mark for each returned ID that isn't marked yet. Marks are only added, never
  removed, so a song Jon goes back to keeps its mark.
- **When it runs:**
  - on every value from `client.currentEntry()`, through a second consumer of the stream in
    `PlaylistHomeView`, next to `playbackModel.observeCurrentEntry()`. Each call makes a new
    stream, so the two don't share one;
  - when `scenePhase` becomes `.active`, from a one-shot read of the current entry.

  It runs whichever playlist is on screen, because it matches the stored run rather than the
  playback model's `songs`.
- **No background work.** If Music plays a whole run while the app is suspended, the check on
  return marks everything before the song playing then. Anything Music played after the run ended
  is left to the menu (change 5) or to the listening log.

### 4. Played songs sink

- **`PlaylistCatchupModel`** gets the marked IDs (loaded with the cache in `loadCache`, then kept
  current), plus:
  - `unplayedSongs`: the filtered songs without a mark, in today's order;
  - `playedSongs`: the filtered marked songs, in today's order.

  `displayedSongs` becomes `unplayedSongs + playedSongs`. That way the row indexes, `resolveSongs`
  and `prepareCatchup` still see one list, and the played songs are at its end.
- **`PlaylistCatchupDetailView`:**
  - The header count becomes "*N* unheard songs from your tracked playlists", where *N* is
    `unplayedSongs.count`.
  - Unplayed rows show as today.
  - Then comes a section headed **"Played on this iPhone (*n*)"**, with one secondary line under
    it: "These leave Catchup once your listening history catches up, usually within a day." Its
    rows use the secondary style.
  - The section shows only when it has rows.
  - If every song is played, "You're caught up" shows above the section.
- **Play All and Siri start from unplayed songs.**
  - `playAllCatchup` builds its window from `unplayedSongs`. With none, Play All is disabled.
  - `PlayCatchupIntent` drops marked IDs from the cached list before `queueIDs`. With none left,
    the dialog is "You're caught up on Catchup."
  - Tapping Play on a played row still plays from that row, as today.
- **Refresh prunes.** A successful `refresh` deletes marks whose ID isn't in the new list, since
  those songs have left Catchup.

### 5. Mark by hand

Add a context menu on Catchup rows. The app's other rows already use `.contextMenu`; see jon-platform
`docs/ios/ui-and-platforms.md` § Controls. The menu has:

- **Mark as Played** (unplayed rows): marks this song.
- **Mark Played Through Here** (unplayed rows): marks this song and every unplayed song above it in
  the current filter. This is the "I got this far" action.
- **Mark as Unplayed** (played rows): deletes the mark.

It doesn't touch the run or the listening log.

### 6. Docs

- In `technical-architecture.md` → Persistence, add the two tables to the phone database's list.
  Say they are device-local and that their marks expire.
- In `docs/setup/new-music-weekly.md`, under Catchup, add two sentences: played songs sink to
  "Played on this iPhone", and a long-press marks them by hand.

## Decisions

1. **Sink, don't hide** (Jon, 2026-11-30). The order stays put and played songs are still visible,
   so Jon can see where he stopped.
2. **The marks stay on the phone and don't sync.** Each one lasts only until the listening log
   records the play, usually within a day. Then the song leaves Catchup and refresh prunes the
   mark. The Mac has no Catchup list to keep in step. That makes these tables a short-lived bridge
   rather than lasting user data, so they live in the rebuildable cache database instead of
   SQLiteData with CloudKit.
3. **Played through counts as played.** A song Music moved past counts, even one Jon skipped. The
   goal is where he left off, and a skip is still a pass.
4. **Read the current entry while the app is active.** Background observation of
   `SystemMusicPlayer` isn't reliable, and the check on return covers a run played while the app
   was suspended. The song playing isn't marked.
5. **Marks use catalog IDs.** Refresh can swap the catalog ID of a song that's listed twice (the
   `byText` dedup). Then a mark falls off and the song shows as unplayed again. That's rare and
   harmless, so it isn't keyed by track text.

## Done when

- **`VinylFeverNotes` tests** for `PlaylistCatchup.playedBefore`:
  - an entry at position *k* returns the first *k* IDs;
  - position 0 returns `[]`;
  - no match returns `[]`;
  - an entry titled "Song (feat. X)" matches a run song titled "Song".
- **`VinylFeverMobileTests`**, each with its own test database:
  - **Migration.** A v2 database migrates to v3 with its shelf and Catchup tables intact.
  - **Run written.** A Catchup play that starts on the second song (the first is skipped) writes
    the run from the started song on, in order. A failed start leaves the old run.
  - **Automatic marks.**
    - `notePlaying` with the run's fourth song marks the first three.
    - A later `notePlaying` with the second song removes nothing.
    - An entry outside the run marks nothing.
  - **Sinking.**
    - With marks, `displayedSongs` is the unplayed songs, then the played songs, each in the
      original order.
    - The source filter applies to both groups.
    - The header count is the unplayed count.
  - **Play All** starts at the first playable unplayed song, and is unavailable when every song is
    played.
  - **Intent.** Marked songs aren't queued, and with every song marked it returns "You're caught
    up on Catchup." An intent `.started` writes the run.
  - **Manual.** "Mark Played Through Here" on row *k* of a filtered list marks only that filter's
    unplayed rows up to *k*. Unmark removes the mark.
  - **Prune.** A refresh whose list has dropped a marked song deletes that mark and keeps the
    others.
  - **Survives relaunch.** A new `PlaylistCatchupModel` on the same database shows the same
    played section.
- `xcodebuild -scheme VinylFeverMobile … test` passes (per `verification.md`), and the Mac app
  builds.
- Closeout (ADR-0005 D16) adds the gate below to `device-passes.md`.

**What tests can't show:** whether Music's current entry matches the run songs on a device,
including when Music swaps in a library copy, and whether the check on return fires after a long
suspension.

**The gate** (after install on the iPhone):

1. Open Catchup and tap Play on the top song. Let three songs play, or skip through them in Music.
   Come back to Vinyl Fever: those songs are under "Played on this iPhone", and the song playing
   now is still in the main list.
2. Lock the phone and let a few more songs play. Unlock and open Catchup: they've moved down too.
3. Long-press a song about ten rows down and choose Mark Played Through Here. It and everything
   above it move down.
4. Force-quit, relaunch, and open Catchup: the played section is still there. Play All starts at
   the first unplayed song.
5. The next day, after the listening log catches up, pull to refresh. The played songs are gone
   from Catchup, and the section has shrunk or disappeared.

## Out of scope

- **Making the listening log faster.** The lag is Apple's history, not the hourly poll.
- **Marks on the Mac or in `vf-mcp`.** Their Catchup is unchanged.
- **Sending marks into the listening log or taste notes.** A mark only says where Jon is in the
  list, not what he thought of the song. The log stays the record of plays.
- **Changing the newest-first order.**
