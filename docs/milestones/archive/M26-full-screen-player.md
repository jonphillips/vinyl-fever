# Milestone 26 — The phone's full-screen player, with lyrics

*Tapping the now-playing bar opens a full-screen player modelled on Apple Music's: big artwork, a
scrubber, transport, volume, AirPlay, time-synced lyrics from LRCLIB, and Up Next. It also carries
the two buttons Music can't have, Note and Why This Song. Rules in
[../technical-architecture.md](../../technical-architecture.md), jon-platform `AGENTS.md`, and
jon-platform `docs/ios/ui-and-platforms.md` (§ Controls) apply. Where this doc and those
conflict, stop and flag it.*

Status: Dispatched
Summary: S1 turns the now-playing bar into the door to a full-screen player with artwork, a scrubber, transport, volume, AirPlay, and Note and Why This Song buttons; S2 adds lyrics from LRCLIB, time-synced when LRCLIB has timings, with an "Open in Music" fallback; S3 adds an Up Next panel with shuffle and repeat, and points to Music for the queue itself.

Jon asked for this on 2026-12-02: "How close can we get to Apple Music, the fullscreen player. Can
I Airplay from it? Can I see lyrics?" He chose LRCLIB for lyrics the same day. This supersedes the
open question of 2026-11-29 (he switches to Music just to read the lyrics).

## The milestone in one sentence

Jon taps the bar at the bottom of Vinyl Fever and gets a player he doesn't have to leave for
Music: he can scrub, send it to the living-room speaker, read along with the lyrics, see what's
next, and leave a note on the song, all without switching apps.

## What's true today (architect, read-only, 2026-12-02, `ae0c6f7`)

- **Music plays; Vinyl Fever is a remote.** Every playback call goes through `SystemMusicPlayer`
  (`PlaylistMusicClient.swift`), so the queue and the audio belong to the Music app. That stays:
  Music Feedback, Why This Song, the Catchup marks, and CarPlay all read Music's current entry.
- **The bar** is `NowPlayingBar` (`VinylFeverMobileApp.swift`, about line 740), inset at the bottom
  of `PlaylistHomeView`. It shows 40-point artwork, title, artist, and Previous/Play/Next.
  `NowPlayingModel` drives it from `client.nowPlaying()`, a stream that yields a `NowPlayingItem`
  (song, artwork, isPlaying) when Music's queue or state changes. Nothing polls playback time.
- **Notes from the app** already exist for playlist songs: `PlaylistTasteNotesModel.noteButtonTapped`
  plus `PlaylistNoteSheet`, saved with `source: "playlist"`. Music Feedback (the intent) saves with
  `source: "now-playing"`.
- **Why This Song** runs in the intent (`WhyThisSongRunner`) and as a preview in Setup
  (`previewWhyThisSong`), from `WhyThisSong.answer` and `.spokenText` in `VinylFeverNotes`.
- **MusicKit has no lyrics.** Third-party apps get no lyrics text from MusicKit or the Apple Music
  API, and the iOS 27 SDK additions don't change that (architect's check, 2026-12-02).
- **LRCLIB** (`https://lrclib.net`, docs at `https://lrclib.net/docs.md`) is a free, open lyrics
  database with no API key:
  - `GET /api/get?track_name=&artist_name=&album_name=&duration=` returns one record, matching
    `duration` (whole seconds) within ±2 seconds. No match is HTTP 404 with
    `{"name": "TrackNotFound", …}`.
  - `GET /api/search?track_name=&artist_name=` returns up to 20 records, with no duration filter.
  - A record has `id`, `trackName`, `artistName`, `albumName`, `duration`, `instrumental`,
    `plainLyrics` (string or null), and `syncedLyrics` (string or null, LRC lines like
    `[00:17.12] I feel your breath upon my neck`).
  - It asks every client to identify itself in `User-Agent` and to honor `Retry-After` on 429 and
    503. Identified clients get about 90 requests a minute per IP. One request per song is far
    below that.
- **AirPlay with `SystemMusicPlayer` is unproven.** `AVRoutePickerView` is Apple's AirPlay button.
  Developer-forum reports say that, with MusicKit players, it can show "Not Playing" or not move
  playback. The clearest report is macOS 14 with `ApplicationMusicPlayer`. Nobody from Apple has
  answered. Only a device can settle it, so S1's gate does.

## Shared rules (every slice)

- **Phone and iPad only.** The Mac app has no player and gets none. Nothing in iCloud changes, and
  nothing syncs.
- **Music stays the player.** Keep `SystemMusicPlayer`. Don't add `ApplicationMusicPlayer`, an
  `AVAudioSession`, or background audio. Every new playback call is a field on
  `PlaylistMusicClient`, so tests stub it.
- **Pure logic in `VinylFeverNotes`,** tested on macOS: LRC parsing, finding the current line,
  and choosing among LRCLIB's search results. The phone target keeps the views, the models, and
  the live clients.
- **House stack as in M21–M25:** `@Observable` models, `@Dependency` clients, the injected
  `continuousClock`, one `Destination` enum per model. Tests never touch Music or the network.
- **Look like Music, not like a copy of it.** Use system controls and SF Symbols, and follow
  Music's layout where people expect it (the controls under the artwork, the lyrics button
  bottom-left, AirPlay bottom-center, Up Next bottom-right). Don't copy Apple's artwork or assets.

## Slices

**Dispatch 1: S1 + S2** (the player and lyrics, what Jon asked for). **Dispatch 2: S3** (Up Next).
Each completing PR advances `NEXT_UP.md`. Neither waits on Jon's gates.

- [x] **S1 — The full-screen player.**
  - **Opening it.** Tapping the bar's artwork or text opens the player. Its transport buttons stay
    buttons. `NowPlayingModel` gets `enum Destination { case player }` and
    `var destination: Destination?`. Present it with `.fullScreenCover` and a zoom transition from
    the bar's artwork (`matchedTransitionSource` plus `.navigationTransition(.zoom(…))`), so it
    grows out of the bar and swiping down closes it, as in Music. A `chevron.down` button at the
    top closes it too. If nothing is playing (the bar is hidden), there's no player, and if the
    current entry goes away while it's open, it closes.
  - **What `NowPlayingItem` carries** (extend it; don't add a second stream):
    - the song as today, plus `album`, `catalogID`, and `duration` (seconds) from the entry's
      `Song` when there is one;
    - `artwork` as today.
  - **Playback time** isn't observable, so the model polls `client.playbackTime()` every half
    second while the player is on screen (a task on `continuousClock`, cancelled when it closes).
    The bar doesn't poll.
  - **The layout**, top to bottom, in compact width:
    1. the close chevron;
    2. the artwork, as large as fits with margins and rounded corners. While paused it eases to
       about 85% of that size and back when playing, as Music does;
    3. title (semibold) and artist, one line each, truncating, with **Note** (`square.and.pencil`)
       and **Why This Song** (`questionmark.bubble`) as two icon buttons on the trailing side;
    4. the scrubber: a slider over 0…duration, elapsed time on the left and remaining time (with a
       minus sign) on the right. Dragging updates the labels; releasing seeks. Without a duration
       (a radio station, say), hide the scrubber;
    5. Previous / Play-Pause / Next, large, calling the model's existing `previous`,
       `togglePlayback`, and `next`;
    6. the volume slider: `MPVolumeView` in a `UIViewRepresentable`, the system volume;
    7. the bottom row: **Lyrics** (`quote.bubble`, S2; leave its spot empty in S1), **AirPlay**,
       and **Up Next** (`list.bullet`, S3; leave its spot empty in S1).

    In regular width (iPad), put the artwork on the left and the title, controls, and bottom row
    on the right.
  - **The background** is a gradient from the artwork's `backgroundColor` to a darker shade of it,
    with system black when the artwork has no color. Text and controls are white with the usual
    secondary opacity, so the player reads the same in light and dark mode. No blur of the
    artwork image: it adds a second image load for little gain.
  - **AirPlay** is `AVRoutePickerView` in a `UIViewRepresentable`, with
    `prioritizesVideoDevices = false` and tinted to match. The gate checks that it moves Music's
    playback. If it doesn't, say so in the gate's result, and the architect will plan its removal
    (Decision 3).
  - **Seeking** adds `seek: @MainActor @Sendable (TimeInterval) -> Void` to `PlaylistMusicClient`,
    live as `SystemMusicPlayer.shared.playbackTime = time`. Clamp to 0…duration.
  - **Note** opens the existing note sheet for the playing song.
    - Add `nowPlayingNoteButtonTapped(_ song: FeedbackSong)` to `PlaylistTasteNotesModel`. It sets
      `currentSong` to the song and records that the note's `source` is `"now-playing"`.
      `noteButtonTapped(for:resolvedSong:)` keeps `"playlist"`.
    - Present `PlaylistNoteSheet` from inside the player, since a sheet can't present over a full-screen
      cover from the home view. Use the same `notesModel` instance.
  - **Why This Song** shows `WhyThisSong.spokenText` for the playing song in an alert titled "Why
    this song?". Move the Setup preview's reading code (`previewWhyThisSong`) into a function
    both callers use, rather than copying it. It saves nothing, as the Setup preview doesn't. The
    folder-access message is the same as today.
  - **Errors** use the model's existing `errorMessage`, shown under the transport while set.
  - **DoD:**
    - `NowPlayingModelTests`:
      - opening sets `destination = .player`; a stream value of `nil` while it's open clears it;
      - the poll updates elapsed time from a stubbed `playbackTime` with a test clock, and stops
        when the player closes;
      - a seek calls `client.seek` with the clamped value (−5 becomes 0; past the duration becomes
        the duration);
      - an item without a duration reports no scrubber.
    - `PlaylistTasteNotesModel` test: a note started from the player saves with
      `source: "now-playing"` and the song's catalog ID; one from a playlist row still saves
      `"playlist"`.
    - The iOS build and `VinylFeverMobileTests` pass (`docs/verification.md`), and the Mac app
      builds.
  - **Gate** (iPhone, after install; steps 4 and 5 need an AirPlay speaker or Apple TV):
    1. Play a playlist from Vinyl Fever. Tap the bar: the player grows out of the artwork. Swipe
       down: it shrinks back.
    2. Drag the scrubber to the middle and let go: Music jumps there, and the times agree with
       Music's own player.
    3. Pause: the artwork shrinks. Play: it grows back.
    4. Tap AirPlay and pick a speaker. Music's audio moves to it, and Control Center shows the
       speaker. Then pick the iPhone again.
    5. If step 4 failed, write down what the picker showed ("Not Playing", no change, an error).
    6. Tap Note, say or type a few words, save. A new chat's `taste_notes` (or the iCloud
       notes file) shows the note on that song with `source: now-playing`.
    7. Tap Why This Song on a song from a Vinyl Fever playlist: the reason shows.
    8. On the iPad, the player shows artwork and controls side by side.

- [x] **S2 — Lyrics from LRCLIB.**
  - **The rules, in `VinylFeverNotes` (`Lyrics.swift`):**
    - `SyncedLyrics.parse(_ lrc: String) -> [LyricLine]?`, where `LyricLine` is `time` (seconds)
      and `text`.
      - Accept `[mm:ss]`, `[mm:ss.xx]`, and `[mm:ss.xxx]`, with minutes of any length.
      - A line with several stamps (`[00:12.00][01:30.00]Chorus`) becomes one line per stamp.
      - Skip metadata tags (`[ar:…]`, `[ti:…]`, `[offset:…]`, any `[letters:…]`) and blank lines
        that have no stamp.
      - Keep a stamped line with no text: it's an instrumental gap.
      - Sort by time. Return `nil` if no line has a stamp, so the caller falls back to plain
        lyrics.
    - `SyncedLyrics.currentIndex(at time: TimeInterval, in lines: [LyricLine]) -> Int?`: the last
      line whose time is at or before `time`, or `nil` before the first.
    - `LRCLIBRecord`: `Decodable`, with the fields above. Extra fields are ignored.
    - `LyricsMatch.best(_ records: [LRCLIBRecord], title: String, artist: String, duration:
      TimeInterval?) -> LRCLIBRecord?`. A record qualifies when its artist and title match by
      `ListeningTextNormalizer.trackKey(artist:title:)` and, when a duration is known, its
      duration is within 2 seconds. Among those, prefer synced over plain over instrumental, then
      the closest duration. Records with neither lyrics nor `instrumental` don't qualify.
  - **The client, in the phone target** (`LyricsClient.swift`, a `@DependencyClient`):
    - `lookup: @Sendable (LyricsQuery) async throws -> LRCLIBRecord?`. `LyricsQuery` has title,
      artist, album, and duration.
    - Live:
      1. `GET https://lrclib.net/api/get` with `track_name`, `artist_name`, `album_name` (when
         known), and `duration` (rounded to whole seconds, when known and 1…3600).
      2. On 404, `GET /api/search` with `track_name` and `artist_name`, then `LyricsMatch.best`.
      3. A record with no lyrics and not instrumental, or no match, returns `nil`.
    - On 429 or 503, wait for `Retry-After` (at most 5 seconds) and retry once. Any other failure
      throws.
    - Set `User-Agent: VinylFever/<CFBundleShortVersionString> (personal iOS app)`. It sends
      nothing else about Jon or the device (Decision 5).
    - A 10-second timeout.
  - **`LyricsModel`** (phone target, `@Observable`), owned by the player:
    - `state`: `enum State { case idle, loading, synced([LyricLine]), plain(String),
      instrumental, notFound, failed(String) }`.
    - `load(for item: NowPlayingItem)` is keyed by `catalogID`, or by title and artist when there's
      none. It doesn't refetch a song it already has. Results, including `notFound`, are kept in
      memory for the app's life, so skipping back and forth costs nothing. `failed` isn't kept, so
      a retry refetches.
    - When the song changes while lyrics are on screen, it loads the new one. A response for a
      song that's no longer playing is dropped.
    - `currentIndex` follows the player's elapsed time through `SyncedLyrics.currentIndex`.
  - **The view.** The bottom-left Lyrics button toggles lyrics in place of the artwork, as Music
    does, and the title row shrinks to a small artwork thumbnail beside the title and artist. The
    button shows filled while lyrics are on.
    - **Synced:** a scrolling list of lines in large bold type. The current line is full white,
      and the others are dimmed. It auto-scrolls to keep the current line about a third of the way
      down. If Jon scrolls by hand, auto-scroll pauses for 3 seconds. Tapping a line seeks there
      (`client.seek`). An empty line shows as `♪`.
    - **Plain:** the text, scrollable, in the same type, all lines full white. No highlighting.
      Below it, small and secondary: "These lyrics aren't time-synced."
    - **Instrumental:** "Instrumental", centered.
    - **Not found:** "No lyrics found for this song." and a button, **Open in Music**.
    - **Failed:** "Lyrics couldn't load." with **Try Again** and **Open in Music**.
    - **Loading:** a `ProgressView`, after a 0.3-second delay so a fast answer doesn't flash.
    - Under synced or plain lyrics, in small secondary type: "Lyrics from LRCLIB".
    - **Open in Music** opens the song's catalog URL (`Song.url`) when there is one, and otherwise
      `music://`. Both open the Music app, where Jon can turn on Music's own lyrics.
    - On iPad, in regular width, lyrics take the right side and the artwork stays on the left.
  - **Lyrics stay off until asked.** Opening the player fetches nothing. The first fetch is the
    first tap on Lyrics. Once lyrics are on, they stay on for the next player opened in that
    launch.
  - **DoD:**
    - `VinylFeverNotes` tests:
      - parse: two- and three-digit fractions, no fraction, minutes past 99, a line with two
        stamps, metadata tags skipped, an empty stamped line kept, out-of-order lines sorted, and
        plain text returning `nil`;
      - `currentIndex`: before the first line, exactly on a stamp, between stamps, after the
        last;
      - `LyricsMatch.best`: a duration 3 seconds off is rejected, synced beats plain at the same
        duration, the closer duration wins among synced, "Song (feat. X)" matches "Song", and an
        empty record is rejected;
      - decoding a captured `/api/get` body and a 404 body (as fixtures).
    - `LyricsModel` tests with a stubbed client and test clock:
      - synced, plain, instrumental, and not-found states from stubbed records;
      - a second `load` for the same song doesn't call the client; `notFound` is cached too;
      - a failure becomes `failed`, and Try Again calls the client again;
      - a stale response (the song changed mid-load) is dropped;
      - `currentIndex` follows the elapsed time.
    - The iOS build and tests pass, and the Mac app builds.
  - **Gate** (iPhone, after install):
    1. Play a well-known song (Jon's choice). Open the player and tap Lyrics. Synced lyrics
       appear, and the highlighted line keeps time with the singing within about half a second.
    2. Scroll away: auto-scroll waits, then comes back. Tap a line two verses ahead: Music jumps
       there and the highlight follows.
    3. Skip to the next song with lyrics still on: the new lyrics replace the old within a couple
       of seconds.
    4. Play something obscure or a live recording: "No lyrics found", and Open in Music opens
       Music.
    5. Turn on Airplane Mode and skip to a new song: "Lyrics couldn't load." Turn it off and tap
       Try Again: they load.
    6. Note, for the record, how many of a New Music Weekly's songs had synced lyrics, plain
       lyrics, or none. That tells us whether LRCLIB covers new releases well enough.

- [x] **S3 — Up Next.** (Amended 2026-12-02, Decision 7: `SystemMusicPlayer` can't read Music's
  queue, so there's no list.)
  - **What it shows.** The bottom-right Up Next button (`list.bullet`) swaps the artwork area for
    the Up Next panel, as Lyrics does, and the two are exclusive. The button shows filled while
    the panel is on.
    - A header with **Shuffle** (`shuffle`) and **Repeat** (`repeat`, and `repeat.1` for one)
      toggles, reading and setting `SystemMusicPlayer.shared.state.shuffleMode` and
      `.repeatMode`. Shuffle on is `.songs`. Repeat cycles off → all → one → off, as in Music.
      Each toggle shows filled when on.
    - Under it, centered and secondary: "Music doesn't share its queue with other apps. Open
      Music to see Up Next." and an **Open in Music** button, the same one Lyrics uses.
  - **Why there's no list.** In the iOS 27.2 SDK, `SystemMusicPlayer.Queue` has `currentEntry`
    and `insert`, but no `entries`. Only `ApplicationMusicPlayer` has one, and Decision 2 keeps
    Music as the player. MediaPlayer's `systemMusicPlayer` can't read the queue either (Decision 7).
  - **Client fields:** getters and setters for shuffle and repeat, as two small enums of our own
    (`MusicShuffleMode`, `MusicRepeatMode`), so tests don't need MusicKit types. No `upNext`,
    `playEntry`, or `QueueEntry`.
  - **Refreshing.** The model reads shuffle and repeat when the panel opens and again after each
    tap, so it shows what Music holds even if the set didn't take. Keep the `nowPlaying` stream's
    duplicate check: the panel doesn't need the stream.
  - **DoD:**
    - model tests: opening Up Next reads shuffle and repeat from the client; shuffle toggles and
      calls the setter; repeat cycles off → all → one → off through the setter; the panel shows
      what the getter returns after a tap (a stub that ignores the set leaves it unchanged);
      Lyrics and Up Next are exclusive.
    - The iOS build and tests pass, and the Mac app builds.
  - **Gate** (iPhone, after install):
    1. Play a Vinyl Fever playlist. Open the player and tap Up Next: the header and the
       explanation show. Open in Music opens Music.
    2. Turn shuffle on: Music's own player shows shuffle on. Turn it off.
    3. Cycle repeat to one: Music shows repeat-one. Cycle back to off.
    4. Turn shuffle on in Music, come back, and reopen Up Next: the toggle shows it on.

## Out of scope — with destinations

- **A player on the Mac.** → Not planned. The Mac app has no playback, and Music is beside it.
- **Word-by-word lyrics, a lyrics timing offset, or translations.** → If S2's gate shows
  line-level timing is often off. LRCLIB has word timings for few songs (`hasWordSync`).
- **Keeping lyrics between launches.** → If the in-memory cache isn't enough in practice. It
  would go in the phone's rebuildable cache database.
- **Love or dislike in the player.** → Possible later through the Apple Music API's ratings, but
  Vinyl Fever's verdicts are notes and Keep, so not now.
- **A "Show in playlist" button** (the M24 candidate "tap the player strip to jump to the song").
  → Tapping the bar now opens the player, so that candidate becomes a button in the player.
  It stays in `open-questions.md`.
- **Motion artwork, Dolby Atmos and lossless badges, and Music's animated backgrounds.** → Not
  planned. They're Apple's assets, or not in MusicKit.
- **A list in Up Next.** → If Apple adds `entries` to `SystemMusicPlayer.Queue`. Until then the
  only way is a mirror of what Vinyl Fever queued, and that goes wrong as soon as Music shuffles
  or Jon edits the queue in Music (Decision 7).
- **Lyrics in Music Feedback or the chat** ("what's this line about?"). → A separate idea, if Jon
  wants it once lyrics are in the player.

## Decisions

Added 2026-12-02 with M26. Merging this plan PR approves them.

1. **Lyrics come from LRCLIB (Jon, 2026-12-02).** MusicKit offers none. LRCLIB is free, needs no
   key or account, and has time-synced lyrics for much of the catalog. Coverage of new releases
   and live recordings will have gaps, so every miss offers Open in Music.
2. **Music stays the player (architect, 2026-12-02).** Switching to `ApplicationMusicPlayer` would
   make AirPlay certain, but the queue would leave Music, and Music Feedback, Why This Song, the
   Catchup marks, and CarPlay all read Music's current entry. That's too much to give up for one
   button that Control Center already provides.
3. **AirPlay ships behind a device check (architect, 2026-12-02).** Apple's AirPlay button may not
   move playback that Music owns. S1 ships it, and its gate decides. If it fails, the architect
   plans its removal. Control Center's AirPlay always works.
4. **Lyrics are fetched only when Jon asks (architect, 2026-12-02).** No request until he taps
   Lyrics, and then one per song he plays with lyrics on. That keeps LRCLIB's load and the
   phone's network use small, and sends nothing for songs he never looks at.
5. **Only the song leaves the phone (architect, 2026-12-02).** A request carries title, artist,
   album, and duration, plus a `User-Agent` naming Vinyl Fever and its version. LRCLIB asks for a
   homepage or email in `User-Agent` too. We leave that out unless Jon wants to add one, since
   the repository is private. If LRCLIB starts refusing requests without it, the fix is a free
   `Lrclib-App-Id` registered by Jon.
6. **Lyrics replace the artwork, as in Music (architect, 2026-12-02).** It's where Jon already
   looks, and it keeps the transport under his thumb while he reads.
7. **Up Next has no list (architect, 2026-12-02, from the executor's question on #233).**
   `SystemMusicPlayer` can't read Music's queue: in the iOS 27.2 SDK its `Queue` has no `entries`,
   and MediaPlayer's `systemMusicPlayer` has no item list either. Two ways round it were
   rejected. `ApplicationMusicPlayer` breaks Decision 2. Mirroring what Vinyl Fever queued would
   mean tracking four ways playback starts (a playlist, Catchup with its background appends, the
   intents, and Play Next). It would also show a wrong list once Music shuffles or Jon edits the
   queue in Music. A wrong list is worse than none. So S3 ships shuffle, repeat, and the
   explanation with Open in Music.
