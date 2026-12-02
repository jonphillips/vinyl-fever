# Effort — The phone says it's offline, once

**Status:** Dispatched
**Summary:** On the subway, Playlist Catchup showed its saved list under "Failed to request
developer token" twice, once in red. That's MusicKit's raw message for "no network". The phone
learns whether it's online. While it's offline it stops calling Apple Music and shows one quiet
"Offline" line in place of the raw errors. When the connection comes back, it catches up on its
own.
**Related:** [Catchup remembers where you left off](archive/catchup-remembers-where-you-left-off.md) ·
[The phone remembers its shelf](archive/phone-remembers-shelf.md) · [Efforts index](README.md)

Branch `effort/phone-says-offline`, from a fresh `main`. One PR. Phone only: no iCloud format
change, no schema change, no Mac change.

## Why

Jon, 2026-12-02, offline on the subway, with a screenshot of Playlist Catchup: "How often will
Vinyl Fever need to be online?"

**What the screenshot shows (architect reading, 2026-12-02).**
- The list (334 songs) loaded from the phone's cache database
  (`PlaylistCatchupModel.loadCache`), which is correct.
- The **grey** line is `PlaylistCatchupModel.errorMessage`. `refresh` reads the Keepers
  playlists through `KeepLibraryClient`, which calls `api.music.apple.com` with
  `MusicDataRequest`. That fails offline, and the `catch` puts `error.localizedDescription` on
  screen and sets `hasUnreadableFiles = true`, which is also wrong.
- The **red** line is `PlaylistPlaybackModel.errorMessage`. Catchup rows are catalog IDs, and
  each row's `.task` calls `resolveSongs(through:)`, which calls
  `MusicCatalogResourceRequest` (`PlaylistMusicClient.catalogSongsByIDs`). Each failure sets
  the same message again. Artwork stays grey for the same reason.
- "Failed to request developer token" is MusicKit's `MusicTokenRequestError` text. It is
  also what the bad signing profile produced on 2026-10-15 (#69). **So the error alone can't
  tell offline apart from a real fault** (Decision 1).

**What the rest of the phone already does.** `PlaylistShelfModel.refresh` keeps its last
library snapshot without a word when `keepClient.libraryPlaylists()` fails. Catchup is the
screen that shouts. The answer to Jon's question: Vinyl Fever's own data (shelf, Catchup
list, played marks, notes) works offline. Anything that talks to Apple Music needs the network,
and so does streaming itself.

## Changes

- **The phone knows whether it's online.** New `VinylFeverMobile/NetworkPathClient.swift`, a
  `@DependencyClient` over `NWPathMonitor`:
  - `isOnline: @Sendable () -> Bool`: the latest path is `.satisfied`.
  - `updates: @Sendable () -> AsyncStream<Bool>`: the current value first, then each change,
    with no repeats.
  - Live: one shared monitor on a private queue. Test: unimplemented. Preview: always online.
- **One observable for the views.** New `@MainActor @Observable final class ConnectivityModel`
  with `private(set) var isOnline = true` and `func observe() async` over `updates()`. The app
  root owns it as `@State`, runs `.task { await connectivity.observe() }`, and passes it to the
  views that show the line below, the same way it passes `playbackModel`.
- **Catchup doesn't call Apple Music offline** (`PlaylistCatchupModel`, `PlaylistPlaybackModel`).
  - `refresh` checks `network.isOnline()` after the authorization guard. Offline, it returns
    without touching `songs`, `sources`, `hasUnreadableFiles` or `errorMessage`, and sets
    `needsRefreshWhenOnline = true`.
  - A refresh that fails while `isOnline()` is now false is treated the same way: keep
    everything, set no error, set `needsRefreshWhenOnline`. A failure while online still shows
    its error, as today. Only a folder-read failure sets `hasUnreadableFiles`.
  - `resolveCatchupSongs` returns before its task when offline. A failure while offline sets no
    `errorMessage` and leaves `notFoundSongIDs` alone, so nothing is marked unplayable.
  - `playAllCatchup` and playing a single Catchup row, when offline: don't try. Set
    `errorMessage` to "You're offline. These songs play once you're back online." That is the
    only line that answers a tap.
- **Back online, it catches up by itself.** The app root watches `connectivity.isOnline`. On a
  change from `false` to `true`:
  - if `catchupModel.needsRefreshWhenOnline`, refresh Catchup and clear the flag;
  - if Catchup is the selection, call `playbackModel.prepareCatchup` so visible rows resolve and
    artwork fills, and clear an offline `errorMessage`.
  No pull-to-refresh needed.
- **One line on screen.** `PlaylistCatchupDetailView`: when `!connectivity.isOnline`, show
  `Label("Offline · showing what this iPhone saved", systemImage: "wifi.slash")` in `.callout`,
  `.secondary`, in place of both error lines. The play-tap message above shows under it, also
  secondary, not red. Online, the two error lines behave as today, except that they collapse to
  one when both say the same thing.
- **The same rule elsewhere on the phone.** Where a phone model turns an Apple Music or web
  failure into `errorMessage`, check `isOnline()` first and show the offline wording instead of
  `localizedDescription`:
  - `PlaylistKeepModel` (adding to Keepers): "Keeping needs a connection. Try again when you're
    back online." Don't queue the keep (Decision 3).
  - `PlaylistCreateModel` / `PlaylistCreateSheet`: "Creating a playlist needs a connection."
  - `LyricsModel`: "Lyrics need a connection." in place of its failure state.
  - `PlayCatchupRunner` (behind `PlayCatchupIntent`'s dialog): "You're offline, so Catchup can't
    play right now."
  - `PlaylistPlaybackModel` on a staged playlist's page: the same play-tap wording as Catchup.

  `PlaylistShelfModel`, `PlaylistProgressModel`, `NowPlayingModel` and note saving need no
  change: they already fall back silently or don't use the network.

## Decisions

1. **Offline comes from the path monitor, not the error.** MusicKit's developer-token error
   means "offline" on the subway and "signing is broken" after a bad build (#69). Hiding it on
   the error's type would hide the second one. Online, every error still shows as today.
2. **No app-wide banner.** The line goes where the raw errors went, on the screens that would
   have shown one. The shelf already shows its cache without comment, and an offline banner over
   a list that works would be noise.
3. **Nothing is queued for later.** A keep, a playlist creation or a play tapped offline is
   refused with a clear line, not saved to replay. Replaying writes to Music hours later, after
   Jon has moved on, which is worse than asking him to tap again.
4. **No polling.** The monitor's change is the only trigger, plus the existing scene-phase and
   pull-to-refresh paths.

## Done when

- **Model tests** (injected `NetworkPathClient`, clock, and Music clients):
  - Catchup `refresh` offline: the Music clients are never called, cached `songs` stay,
    `errorMessage` stays nil, `hasUnreadableFiles` stays false, `needsRefreshWhenOnline` is true;
  - `refresh` whose library call throws while `isOnline()` returns false: same result;
  - `refresh` whose library call throws while online: `errorMessage` is set, as today;
  - `resolveCatchupSongs` offline: `catalogSongsByIDs` is never called, `notFoundSongIDs` is
    unchanged, no `errorMessage`;
  - `playAllCatchup` offline: nothing plays, and `errorMessage` is the offline wording;
  - going from offline to online with `needsRefreshWhenOnline` refreshes Catchup once and
    clears the flag;
  - `PlaylistKeepModel` offline: the keep isn't attempted and the offline wording shows;
  - `PlayCatchupRunner` offline returns the offline wording.
- `ConnectivityModel` test: `updates()` yielding `true, false, true` sets `isOnline` to match.
- Green per `docs/verification.md`.
- Closeout (ADR-0005 D16) records the device gate. On the phone, Jon:
  - turns on Airplane Mode (Wi-Fi off too) and opens Playlist Catchup: the saved list shows,
    with one grey **Offline** line and no red;
  - taps **Play All**: the "back online" line shows, and nothing else;
  - saves a note on a song: it saves;
  - turns Airplane Mode off and waits, without pulling: within a few seconds the Offline line
    goes, artwork fills in, and **Play All** plays.

## Out of scope

- **Playing downloaded songs offline.** Catchup queues catalog songs, which need the network.
  Playing Jon's downloaded copy instead needs a catalog-to-library match that works offline,
  and it isn't known whether MusicKit's library request can match a catalog ID without the
  network. Plan it as its own effort with a device spike first, if Jon wants it after this ships.
- **The Mac app.** It runs at home on a connection. This effort is the phone's.
