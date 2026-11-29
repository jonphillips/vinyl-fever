# Effort — Catchup starts from one song and fills Up Next behind it

Status: Dispatched
Summary: Playing Catchup from near the top fails with "MPMusicPlayerControllerErrorDomain error 6", while songs near the end, whose queues are short, play. Catchup starts Music on the tapped song alone, then adds the rest to Up Next in small batches, skipping any batch or song that Music refuses. The Siri intent uses the same path.

Related: [catchup-plays-and-remembers](archive/catchup-plays-and-remembers.md) (#221) · [Efforts
index](README.md)

Branch `effort/catchup-starts-from-one-song`, from a fresh `main`. One PR. Phone only.

## Why

Jon, 2026-11-29, on a build of `main` after #221. Play and Play All show "The operation couldn't
be completed. (MPMusicPlayerControllerErrorDomain error 6)". Songs at the end of the list play.
Going back to the top fails again.

**What that tells us.** #221 queues up to 100 songs from the tapped one (`catchupQueueLimit`), so a
song near the end gets a queue of a few songs and one near the top gets 100. The error comes from
Music's prepare step, after `play()`. Apple doesn't document it. Developer-forum reports tie it to
a queue Music can't prepare: one with an item it can't prepare, or a mix of catalog songs and the
user's own library copies, which Music swaps in for catalog IDs the user owns. We can't tell from
here whether size or one bad song is the cause, and the fix below handles both:

- the start always succeeds or moves on;
- what follows is added in pieces, so one bad song costs only itself.

## Changes

- **Two client calls** on `PlaylistMusicClient`, replacing `queueSongs`:
  - `startSong: (Song) async throws -> Void`: sets
    `SystemMusicPlayer.shared.queue = MusicPlayer.Queue(for: [song], startingAt: song)`, then
    `try await play()`.
  - `appendSongs: ([Song]) async throws -> Void`: calls
    `try await SystemMusicPlayer.shared.queue.insert(songs, position: .tail)`.

  `playSongs` stays for the batch-playlist path, which isn't changed.
- **One sequencing helper, shared by the app and the intent.** `CatchupPlayer` lives in
  `VinylFeverMobile/CatchupPlayer.swift`, a struct over `PlaylistMusicClient` and the clock. Its
  `play(_ songs: [Song]) async -> CatchupPlayResult` runs in two parts.
  - **Start.** Try `startSong` on `songs[0]`. If it throws, try the next song, up to **3 starts**.
    Song *k* is not playable → song *k+1* starts, and the result names the skipped songs. If all 3
    fail, return `.failed(error)` with the last error.
  - **Fill.** After a start succeeds, append the songs after the started one in batches of
    **10**. If a batch throws, append its songs one at a time and skip each one that throws.
    Cap the fill at the 100-song window, as today.
  - The fill runs after `play` has returned `.started(song, skipped:)`, so music begins at once.
    It's a `Task` the caller owns and cancels when a new play starts. It stops at the next batch
    boundary.
  - **Log** each skipped song's catalog ID, title, and error, with `privacy: .public`, plus the
    fill's total appended and skipped. That tells the next reader whether one bad song or size
    was the cause.
- **`PlaylistPlaybackModel.play` on the Catchup route** resolves the window as today (`queueIDs`,
  playable filter), then calls `CatchupPlayer`.
  - `.started` clears `errorMessage`. If start songs were skipped, it sets a gentle note:
    "Skipped *Title*: Music couldn't play it." for one song, or "Skipped *n* songs Music couldn't
    play." for more.
  - `.failed` sets `errorMessage` to the error, as today.
  - A new play, Play All included, cancels the previous fill task.
  - The 15 s timeout now wraps `startSong`.
  - Play All still starts at the first playable song.
- **`PlayCatchupIntent`** uses `CatchupPlayer` too.
  - Its dialog counts what was started, not what was appended later: "Playing Catchup, starting
    with *Title*."
  - The intent awaits the fill before it returns. At most 10 batch calls means a few seconds, and
    a background run that returned first could end before Up Next is full.
- **No change** to the cache, the 100-song window, Siri phrases, or the batch-playlist path.

## Decisions

1. **Start small, then add.** A one-song start is the case Jon has seen work. Appending at `.tail`
   is the same call `playLike` already uses (`insertSong`), so it's a proven path in this app.
2. **Batches of 10, falling back to one at a time.** That's a few calls for the usual window, and
   a bad song costs only itself. 10 is a guess, like the 100 in #221. If the gate shows batches
   failing often, the log shows which songs failed and the follow-up changes the size.
3. **Up to 3 starts.** That's enough to step past a bad song or two. If Music refuses three songs
   in a row, something bigger is wrong, and the error should say so.

## Done when

- **`VinylFeverMobileTests`**, with `PlaylistMusicClient` stubbed:
  - **Start then fill.** For 25 songs, `startSong` gets song 0. Then `appendSongs` gets songs 1–10,
    11–20, and 21–24, in order.
  - **A bad start.** `startSong` throws for song 0, so song 1 starts and the result skips song 0.
    When all three starts throw, the result is `.failed`.
  - **A bad batch.** `appendSongs` throws for the batch that holds song 13. Those songs are then
    appended one at a time, and only 13 is skipped.
  - **Superseded.** A second play cancels the first fill: no appends from the first after the
    second starts.
  - **Model.**
    - A skipped start sets the one-song note, and a successful start clears the error.
    - The timeout message fires when `startSong` never returns, on a test clock.
  - **Intent.** The success dialog names the starting song, and `.failed` returns the error.
- `xcodebuild -scheme VinylFeverMobile … test` passes (per `verification.md`), and the Mac app
  builds.
- Closeout replaces the catchup-plays-and-remembers gate in `device-passes.md` with the gate
  below. That gate's other steps (relaunch, Siri, Shortcut, Action button) are folded in.

**The gate** (after install on the iPhone):

1. Relaunch, open Catchup: the list appears at once.
2. Tap Play on the **top** song. It plays within a few seconds. Open Music's Up Next: the next
   Catchup songs follow, filling in over a few seconds.
3. Tap Play on a song in the middle, then Play All. Each starts at once.
4. With Vinyl Fever force-quit, say "Hey Siri, Vinyl Fever Catchup". It plays and names the first
   song.
5. A Shortcut named "Catchup" works by voice and from the Action button.
6. If any note says songs were skipped, tell the architect which. The phone's log has their IDs.

## Out of scope

- **Finding the bad song's cause** (a library copy, a region lock). The log will show it if it
  matters.
- **A larger window than 100.** It's the fill cap, not a queue size, from now on. Raise it later
  if Jon wants longer runs.
