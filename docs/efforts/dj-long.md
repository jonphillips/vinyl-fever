# Effort — The DJ, Short or Long, per playlist

Status: Ready
Summary: Each playlist's DJ setting becomes Off, Short, or Long, in place of On and Off. Short says what the DJ says today: title, artist, and album. Long says that, then reads the song's commentary as staged, the same words the playlist row shows. It reads them as they are, with no "the chat says". The DJ stays off by default, and the default toggle, when on, means Short. Play during a Long announcement stops the talk and starts the song.

Related: [M27 — The DJ](../milestones/M27-the-dj.md) (S1's player, Decision 3 as amended) ·
[The Weekly with the DJ](archive/weekly-with-the-dj.md) (the per-playlist setting this extends) ·
[Efforts index](README.md)

Branch `effort/dj-long`, from a fresh `main`. One PR, phone only. No change to synced data or file
formats: the setting lives in the phone's local cache database, and the commentary is already in
the recommendation ledger.

## Why

Jon, 2026-12-07, on the chat's write-ups of Brooklyn bands: "I would like the default DJ to be
off. I would like a per playlist DJ setting, and basically on short or on long, and when it's on
long, it will read the song commentary and on short will just be the song title, artist, and the
album." On attribution: "I know exactly where the information came from." So Long reads the words
plainly.

`stage_playlist` already keeps each song's `why`, `story` (up to 1,500 characters), and the Weekly's
`note` in the ledger, and the shelf shows them (`PlaylistShelfSong.paragraph`). Only
`DJPlaybackController.announce` ignores them.

## Changes

- **The setting** (`VinylFeverMobile/DJPreference.swift`).
  - `DJPreference` becomes `asDefault`, `off`, `short`, `long` (raw values `as-default`, `off`,
    `short`, `long`). `route(defaultEnabled:)` gives `.vinylFever` for `short` and `long`.
  - Add `length(defaultEnabled:) -> DJLength?`, where `enum DJLength { case short, long }`.
    `asDefault` gives `.short` when the default is on, otherwise `nil`.
  - Migration `v5 dj lengths` in `MobileDatabase`: `UPDATE djPreference SET preference = 'short'
    WHERE preference = 'on'`. An unknown raw value still reads as `asDefault`.
  - `DJPreferenceMenu`: "Use default (Off/Short)", "DJ off", "Short", "Long". For
    `DJPreferenceKey.catchup` it leaves out Long, since Catchup's songs come from tracked
    playlists and have no commentary. The icon stays `waveform` / `waveform.slash`.
    `DJPreferenceStatus` names the length.
  - The toolbar's **DJ** toggle (`djEnabled`, off by default) is unchanged and stays the default.
    Its label in Setup says that on means Short.
- **What Long reads** (pure, in `VinylFeverNotes`).
  - Add `DJCommentary.text(for song: PlaylistShelfSong, isWeekly: Bool) -> String?`. It returns
    what the row shows, in the row's order: the `note` (on the Weekly only, as the row does), then
    `paragraph` (`story`, else `why`). Each is trimmed, and the two are joined with a space. It
    returns `nil` when both are empty. It never reads anything the row hides, so it can't give
    away a Weekly pick.
  - `DJAnnouncement.text` gains `commentary: String? = nil`, added after the sentence it builds
    today, separated by a space. The current calls and tests are unchanged.
- **Carrying it to the DJ.**
  - Add `struct DJScript: Equatable, Sendable { var length: DJLength; var lines: [DJScriptLine] }`.
    `DJScriptLine` holds `title`, `artist`, and `commentary`.
  - `PlaylistMusicClient.playSongs` and `playPlaylist` take a `DJScript?` after the route; the
    `.music` route ignores it. `PlaylistPlaybackModel` builds it from `songs` and the active
    key's preference. `PlayCatchupIntent` passes Short or nothing.
  - `DJPlaybackController.start` keeps the script for the run, and a new start replaces it. In
    `announce`, with `.long`, it finds the track's line by `MusicFeedback.matches` on title and
    artist. That works for both the `playPlaylist` path (Apple's entries) and `playSongs`. A
    song with no line (Play Next, a Sounds-like song, a song without commentary) gets the Short
    sentence.
- **Play skips the talk.** With the DJ speaking, Play or the play/pause remote command stops the
  speech and plays the song. The announcement task ends without calling `play` again. Next and
  Previous behave as today, since a song change already stops the speech.
- **Docs.** In `docs/feedback-guide.md`, add one line where the DJ is mentioned, or a short DJ
  paragraph if there's none: Long reads the song's story or why and the Weekly's notes, so what
  the chat stages is what you hear.

## Decisions

1. **Long reads the staged words as they are (Jon, 2026-12-07).** No attribution and no
   rewriting. Jon knows the source and accepts that a chat's fact can be wrong. This amends M27
   Decision 3 for the chat's own words. Decision 3 still governs anything Vinyl Fever writes itself
   (M27 S3).
2. **The setting is per playlist, and the default stays Off (Jon, 2026-12-07).** The default
   toggle doesn't offer Long: commentary belongs to a playlist, so Jon chooses Long where the
   playlist has it.
3. **Length isn't capped.** A full story is about a minute and a half of Zoe. Jon chose Long for
   that. Play skips the talk when he's heard enough.

## Done when

- **`VinylFeverNotes` tests:**
  - `DJCommentary.text`: a story wins over a why; a why alone; the Weekly's note and then the
    paragraph; a note on a non-Weekly playlist isn't read; nothing gives `nil`.
  - `DJAnnouncement.text` with commentary, without it, and with blank commentary (no trailing
    space).
- **Phone tests:**
  - `DJPreference`: `on` stored by an older build reads as `short` after the migration; `route`
    and `length` for every case, with the default on and off.
  - `PlaylistPlaybackModel` passes a Long script with the songs' commentary, a Short script for
    a Short playlist, and none through Music (injected client).
  - `DJPlaybackController`, with a stubbed speech client: Long speaks the matched line's
    commentary; an unmatched song speaks the Short sentence; Play during speech stops it and plays
    once.
  - The existing DJ and preference tests pass, renamed from On to Short where they assert it.
- Green per `docs/verification.md`.
- Closeout (ADR-0005 D16) records one gate. **Jon, on the phone with AirPods:** set a playlist
  staged with stories to Long and play it, locked. Each song's story is read after its title.
  Tap Play partway through one: the talk stops and the song starts. Set another playlist to
  Short: title, artist, and album only. With the default off, a third playlist plays through
  Music.

## Out of scope

- **Writing new lines from Apple's catalog notes.** That's M27 S3, still planned after S2.
- **Long as the default.** Jon can ask for it.
- **Commentary for Catchup.** Its songs come from tracked playlists, which have none.
