# Effort — New Music Weekly with the DJ

Status: Ready
Summary: The DJ becomes a per-playlist choice on the phone. The shelf's DJ toggle stays as the default, and each playlist, Catchup, and New Music Weekly can override it to DJ on or DJ off. The Weekly's choice carries from week to week. The chat's instructions send every request for the week's New Music to `stage_new_music_weekly`, so Friday's Weekly is one Music playlist: Apple's 25 New Music songs, then the chat's extras. Jon plays it with the DJ.

Related: [M27 The DJ](../../milestones/M27-the-dj.md) (S1) ·
[M25 Weekly triage](../../milestones/archive/M25-weekly-triage.md) (S5, S6) ·
[New Music Weekly setup](../../setup/new-music-weekly.md) · [Efforts index](../README.md)

Branch `effort/weekly-with-the-dj`, from a fresh `main`. One PR. Phone and `vf-mcp` instructions
only. No change to iCloud formats or the Mac app.

## Why

Jon, 2026-12-07: "It would be nice if I could control whether a playlist has a DJ within Vinyl
Fever, the mobile app. I would also like … a combined playlist [of] the Apple New Music playlist
and the five extra selections … with DJ functionality so that every Friday I could just use that
as my new music playlist."

**What's true today (architect, read-only, 2026-12-07, `40c135d`).**

- **The DJ is one global switch.** `@AppStorage("djEnabled")` is the toggle on the shelf's
  toolbar (`VinylFeverMobileApp.swift`, both columns). The live `PlaylistMusicClient` reads
  `UserDefaults` `djEnabled` inside `playPlaylist`, `startSong`, `playSongs`, and `insertSong`.
  `PlaylistPlaybackModel` and `PlayCatchupIntent` call `djIsEnabled()`. Up Next is hidden on
  `djEnabled`, not on the active route. Every playlist plays through the same route.
- **The combined playlist already exists, but it has never run.** M25 S5 built
  `stage_new_music_weekly`. It stages **New Music Weekly — YYYY-MM-DD**: the week's 25 in Apple's
  order, then the extras. The mini creates it in Music, and S6 pins it first on the shelf. The
  installed `vf-mcp` (2 Dec) has the tool. No Codex automation exists on the mini: the M25 S5
  device pass is still owed. Both Fridays since then went down the old manual path in ChatGPT:
  `record_new_music_picks`, then `stage_playlist` for the extras as their own playlist ("New Music
  — Five Apple Missed (Nov 27)" and "(Dec 04)"). Nov 27 came before S5 merged. Dec 4's request,
  "Run our weekly Vinyl Fever vs. Apple Music discovery exercise", repeated that path even though
  the tool was there. The instructions describe the New Music week but don't say that this kind of
  request is one.

So the playlist Jon wants needs no new code. It needs the Friday run turned on, and the chat sent
down the right path. The DJ part is new.

## Changes

### 1. The DJ per playlist (phone)

- **`DJPreference`**: `.asDefault`, `.on`, `.off`. A playlist resolves to the DJ or to Music:
  `.on` and `.off` decide, and `.asDefault` follows the shelf's toggle. Keep the resolution a
  pure function, so tests don't need the UI.
- **What it's keyed to** (`DJPreferenceKey`, an enum, not a string the callers build):
  - `.catchup`: Catchup, and the Play Catchup intent;
  - `.newMusicWeekly`: **every** Weekly, whatever the week (`batch.kind == "new-music-weekly"`),
    so Jon sets it once (Decision 3);
  - `.playlist(id)`: any other shelf playlist, by `PlaylistShelfPlaylist.id`.
- **Stored on the phone**, in `MobileDatabase`, as a new migration (`v4 dj preferences`):
  `djPreference(key TEXT PRIMARY KEY, preference TEXT NOT NULL)`. A missing row is `.asDefault`;
  setting `.asDefault` deletes the row. It is local only, with no CloudKit and no iCloud-folder
  file (Decision 2). The global toggle stays `@AppStorage("djEnabled")`.
- **The control** (jon-platform `docs/ios/ui-and-platforms.md` § Controls):
  - The playlist detail, Catchup, and the Weekly each get a **DJ** menu in the detail toolbar,
    with three items: **Use default (On)** or **(Off)** showing what the default is now,
    **DJ on**, and **DJ off**. A checkmark marks the current choice. The icon is `waveform` when
    the playlist resolves to the DJ and `waveform.slash` when it doesn't.
  - The shelf row's context menu has the same three items in a **DJ** submenu.
  - When a playlist overrides the default, its shelf row shows a trailing status glyph:
    `waveform` for on, `waveform.slash` for off. Rows on the default show none.
  - The shelf's toolbar toggle keeps its place and label. Its help text, or its accessibility
    hint, says it is the default.
- **One route, chosen by the caller.** `PlaylistMusicClient`'s `playPlaylist`, `startSong`, and
  `playSongs` take a `PlaybackRoute` argument. The live client stops reading `djEnabled`, and
  `djIsEnabled` goes away. `PlaylistPlaybackModel` resolves the route from the preference of the
  playlist being played. `PlayCatchupIntent` resolves `.catchup`'s.
- **Play Next follows what's playing, not the preference.** `insertSong` goes into `DJQueue` when
  the active route is `.vinylFever`, and into Music otherwise. A song added from a DJ-off playlist
  while the DJ plays Catchup still goes next in the DJ's queue.
- **Up Next and the player panel** hide or show on the active route (`playbackRoute()`), not on
  `djEnabled`.

### 2. The Weekly runs itself (`vf-mcp` instructions and setup)

- **Instructions** (`LibraryMCPServer` instruction text): a request for this week's New Music in
  any wording is a New Music week. That covers picks, predictions, "which will I keep", the
  extras, "the weekly exercise", and "Vinyl Fever vs. Apple". Read `new_music_weekly_context` and
  call `stage_new_music_weekly`. Never stage the week's extras by themselves with `stage_playlist`.
  If the week is already staged (`recorded: false`), say so and stop. Update the pinned
  instruction test.
- **`docs/setup/new-music-weekly.md`**: add a **Play it with the DJ** step: on the iPhone, open
  New Music Weekly, choose DJ → DJ on once, and every week after plays with the DJ.

## DoD

- `DJPreference` resolution tests: each of the three preferences, with the default on and off.
- Key tests: two Weeklies from different weeks resolve to `.newMusicWeekly`; a staged playlist
  to `.playlist(id)`; Catchup to `.catchup`.
- Store tests on an in-memory `MobileDatabase`: a set, a read, `.asDefault` deleting the row, and
  the v4 migration on top of a v3 database.
- Route tests, stubbed: a DJ-on playlist calls the client with `.vinylFever` while the global
  toggle is off; a DJ-off playlist calls it with `.music` while the toggle is on; the Play
  Catchup intent follows `.catchup`'s preference; Play Next follows the active route.
- The `vf-mcp` instruction test updated; `mcp-smoke` passes.
- Green per [../verification.md](../../verification.md).
- **Gate (Jon, iPhone), recorded by closeout:**
  1. Default off. Set New Music Weekly to DJ on, play it, and hear the first song announced.
     Play another playlist: it plays through Music with no announcement.
  2. Default on. Set Catchup to DJ off, then Play Catchup by voice: it plays through Music.
  3. The next Friday the automation runs (M25 S5's pass), the shelf shows **New Music Weekly —
     YYYY-MM-DD** with the 25 and the extras labeled Chat's pick, and Play starts it with the
     DJ, with no change made that week.

## Decisions

Merging this plan PR approves them.

1. **The toolbar toggle stays as the default (architect, 2026-12-07).** Most playlists will
   follow one setting, and Jon already uses the toggle. A per-playlist choice overrides it. It
   doesn't replace it.
2. **The choice is per device (architect, 2026-12-07).** It's a playback preference, and only
   the phone plays. The iPad sets its own. It's not shared state, so it's not synced (jon-platform
   `persistence-and-sync.md`). Per M24, the phone never writes a file the Mac owns.
3. **The Weekly's choice belongs to the Weekly, not the week (architect, 2026-12-07).** Each
   Friday makes a new playlist with a new ID. Keying the choice to the kind is what makes "every
   Friday I could just use that" true.
4. **No new playlist logic (architect, 2026-12-07).** M25's `stage_new_music_weekly` already makes
   the combined playlist. This effort fixes why it never ran, and doesn't build a second path.
