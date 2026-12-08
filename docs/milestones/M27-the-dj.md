# Milestone 27 — The DJ: Vinyl Fever says what's next

*Before each song, Vinyl Fever speaks its title and artist, and later a fact or two about the
band or album, so Jon can walk with the phone in his pocket and still know what he's hearing.
S0 is a device probe that tests both ways of getting there; the slices after it are planned from
its results. Rules in [../technical-architecture.md](../technical-architecture.md), jon-platform
`AGENTS.md`, and jon-platform `docs/ios/ui-and-platforms.md` apply. Where this doc and those
conflict, stop and flag it.*

Status: Dispatched
Summary: S2 removes the probe, moving the voice picker to a DJ voice model, adds a Voice output setting so the DJ's voice can follow the music into CarPlay, and gives Up Next a real list in DJ mode: the songs `DJQueue` will play, with Shuffle, and a tap plays a song now. Plays reach the listening log (S1's results, 2026-12-07), so the phone's own plays log (Decision 7) isn't built. S1 makes the DJ real: a DJ setting plays Catchup and the playlists through Vinyl Fever's own player in batches of 10, announces each song with Pause, then play in Zoe, and routes the bar, the full-screen player, Catchup marks, and the intents to whichever player is active. S2 adds the phone's own plays log and removes the probe; S3 adds facts. S0e makes arm A hand over to the next 10 songs when the last one ends or is skipped, instead of wrapping to the first (S0d's walk: arm A works, no crashes). S0d stops arm A from inserting into ApplicationMusicPlayer's queue, which crashed Apple's player service and hung the app (crash logs, 2026-12-03); it plays 10 songs at a time and replaces the queue instead. S0c stops the speech code from reconfiguring and deactivating the audio session that arm A's own player uses (which stopped the music and froze the app), and moves session calls off the main actor. S0b fixes the probe after its first walk: arm A starts from one song (the long-queue error 6), and keep-awake restarts after an interruption; it also adds a voice picker with rate and preview. S0 probes on Jon's iPhone whether Vinyl Fever can stay awake with the phone locked and speak each song before it plays: once with Music as the player and the app kept awake by a silent audio session, and once with the app playing the songs itself through ApplicationMusicPlayer. Each run logs every song change, announcement, and heartbeat to the Probes folder. S1 (the DJ for real) and S2 (facts from real sources) are planned from those results.

Jon asked for this on 2026-12-03, walking around New York City listening to Playlist Catchup: "I'm
having to look at my watch every three minutes to figure out the song and the artist. Could we do
something where Siri will automatically tell me the song and the artist that's about to play? Can
we create a virtual DJ … could it even include a few facts about the band or what album this is
off of?" And then: "we do seem to keep running into this music player limitation. So I would be
curious to see how far we get by taking it head on."

## The milestone in one sentence

Jon starts Catchup, puts the phone in his pocket, and before each song a voice in his AirPods
tells him what it is, and eventually something worth knowing about it, without his touching the
phone or the watch.

## What's true today (architect, read-only, 2026-12-03, `77bd65b`)

- **Music plays; Vinyl Fever is a remote.** Every playback call goes through `SystemMusicPlayer`
  (`PlaylistMusicClient.swift`). M26 kept it that way on purpose (M26 Decision 2), and then hit
  its limit: Music doesn't share its queue, so Up Next has no list (M26 Decision 7). This is the
  second feature in a row to run into the player.
- **The app can't hear a song change with the phone locked.** It has no background audio mode
  and no `AVAudioSession`, so iOS suspends it soon after Jon locks the phone. The intents (Music
  Feedback, Why This Song, Play Catchup) work only because the system launches the app for each
  one. While the app runs, `nowPlaying()` and `currentEntry()` yield on every change to Music's
  queue, and M20 S0 found Music's current entry names the right song.
- **Catchup's "heard" comes from Apple Music's recently played.** Play Catchup
  (`PlayCatchupRunner`) starts the first playable song of up to 3 and then appends the rest in
  batches of 10, through `CatchupPlayer`. A song leaves Catchup once it's in the listening log,
  which the mini's hourly poll builds from recently played (M25 S4).
- **Three things only a device can settle:**
  1. **Staying awake.** iOS keeps an app running in the background while it plays audio. Does a
     silent, mixable audio session count, beside Music's playback, for an hour with the phone
     locked? And when the app plays through `ApplicationMusicPlayer`, does that keep the app's
     own process running, or only the playback?
  2. **Speaking over music.** Can the app's speech lower the music while it talks (ducking), both
     Music's audio (another app) and its own `ApplicationMusicPlayer`'s? Or must it pause, speak,
     and play?
  3. **History.** Do songs played through `ApplicationMusicPlayer` show up in recently played, so
     the listening log and Catchup see them? If they don't, Vinyl Fever logs its own plays
     (Decision 7).
- **What others show (architect, 2026-12-03).**
  - **Marvis** needs the Music app installed and by default drives Music's player, as Vinyl Fever
    does. A Marvis play reached recently played at M13's gate (2026-10-20). A user review and a
    developer reply mention a setting that makes Marvis the player itself, which is likely an
    app-owned player like arm A's. Marvis's own notes on that setting (screenshots from Jon,
    2026-12-03) say:
    - "Regardless of which player type you choose, the last played date, play/skip counts shall
      be updated as expected." That's a good sign for history, though not proof that the plays
      reach recently played.
    - The application player "is originally designed to work only if the app is in foreground".
      Marvis enables background playback anyway and calls the mode experimental. Its known
      issues: after some time in the background, or many skips from the Lock Screen, playback
      stops until a restart. If iOS kills the app, playback stops and the queue resets. Marvis
      recommends its system player for reliability. The notes mention iOS 12, so they may predate
      MusicKit's `ApplicationMusicPlayer` (iOS 15). Arm A's keep-awake runs test that risk.
    - Neither player gives an app the raw audio. That doesn't matter here, because the DJ speaks
      through its own audio session, as workout and navigation apps do over Music.
  - **A developer forum answer** (Apr 2023, not from Apple) says `ApplicationMusicPlayer` keeps a
    song out of the Music app's history. It doesn't say whether the plays reach the recently
    played that the poll reads, so assume they might not (Decision 7).
- **No App Review applies.** Vinyl Fever ships to internal TestFlight testers only and never to
  the App Store, so a silent keep-alive, which App Review would reject, is fine here.

## Shared rules (every slice)

- **iPhone first.** The code builds for iPad as today, but the gates run on the iPhone with
  AirPods. The Mac doesn't change. Nothing in iCloud changes except S0's new probe file.
- **S0 changes no playback the app already has.** Play Catchup, the playlists, the bar, the
  full-screen player, and the intents keep `SystemMusicPlayer` exactly as they are. The probe has
  its own screen and its own start button.
- **Audio, speech, and the second player are dependency clients** (`@DependencyClient`, like
  `PlaylistMusicClient`), so models are testable and tests never touch Music, the audio session,
  or the speech synthesizer.
- **Pure logic in `VinylFeverNotes`,** tested on macOS: the announcement's wording.
- **House stack as in M21–M26:** `@Observable` models, `@Dependency` clients, the injected
  `continuousClock`, and one `Destination` enum per model.

## Slices

**Dispatch 1: S0** (the probe). Its completing PR empties `NEXT_UP.md`. The architect records S0's
results here from Jon's walks and the probe file, then plans S1 and S2 in a plan PR.

- [x] **S0 — The DJ probe: two players, two ways to speak.**
  - **Background audio.** Add `UIBackgroundModes: [audio]` to the phone's `info` in
    `project.yml`.
  - **Where.** A "DJ probe" section in Setup (`MobileSetupView`) with one button that opens
    `DJProbeView`. Its model is `DJProbeModel`.
  - **The screen:**
    - **Player:** *Music plays* (arm M) or *Vinyl Fever plays* (arm A).
    - **Style:** *Over the intro* or *Pause, then play*.
    - **Keep awake with silence:** a toggle. It defaults to on for arm M and off for arm A, and
      Jon can change it.
    - **Start** and **Stop.**
    - While it runs: the arm, style, and keep-awake setting; the last event and its time; the
      count of songs and announcements; the last error, if any.
  - **Start** loads the same songs Play Catchup would: the cached Catchup list minus played
    songs, resolved and filtered for playability. Split that part out of `PlayCatchupRunner`
    into a function both use; don't copy it.
    - **Arm M** plays them through `CatchupPlayer` and `SystemMusicPlayer`, as Play Catchup does,
      and watches `nowPlaying()` for song changes.
    - **Arm A** plays them through `ApplicationMusicPlayer.shared` (its queue set to the songs,
      starting at the first) and watches that player's queue for song changes. Add the calls
      arm A needs to a new client; don't change `PlaylistMusicClient`'s live value.
    - **Keep awake**, when on, activates an `AVAudioSession` (`.playback`, `.mixWithOthers`) and
      loops a silent buffer (`AVAudioEngine` or `AVAudioPlayer`) until Stop. It must not take Now
      Playing or the Lock Screen controls from the player.
  - **On each song change** (a song different from the last one announced):
    - **Over the intro:** lower the music, speak, then bring it back to full volume. Ducking
      usually ends only when the session deactivates, which would also stop the keep-awake loop.
      Find a way that keeps both working. If there isn't one, say so in the PR and log it.
    - **Pause, then play:** pause, seek to the song's start, speak, then play.
    - **What it says** comes from `DJAnnouncement.text(title:artist:album:releaseYear:)` in
      `VinylFeverNotes`: "‹Title›, by ‹Artist›, from the ‹year› album ‹Album›." It
      leaves out the album when it's missing, or when the title matches it once a trailing
      " - Single" or " - EP" is removed. It leaves out the year when there isn't one. Catalog
      metadata only, no facts (Decision 3).
    - **The voice** is `AVSpeechSynthesizer` with the best installed English voice (premium, then
      enhanced, then the default). Log which voice.
    - **A change while speaking** stops the speech and announces the newer song.
  - **The probe file.** One JSON line per event, appended to
    `jon-platform/Vinyl Fever/Probes/m27-s0-<device>.jsonl` through `ProbeBookmarkStore.withFolder`,
    following `ProbeLogWriter`'s pattern (the previous write failure travels in the next line).
    Every line has `time`, `event`, `arm`, `style`, `keepAwake`, and the app state (active,
    inactive, or background). By event:
    - `start`: the song count, the voice, the battery level, and the audio route's outputs;
    - `songChange`: catalog ID, title, artist, album, the player's status and playback time;
    - `announced`: the text, milliseconds from the change to the start of speech, how long the
      speech took, and whether it was cut off;
    - `heartbeat` every 30 seconds while running: the player's status, playback time, and current
      catalog ID. A gap of more than 75 seconds between heartbeats while the player was playing
      means iOS suspended the app;
    - `interruption` (began or ended, with the reason) and `routeChange` (the new outputs);
    - `error`: where and what;
    - `stop`: the battery level, and the counts of songs, announcements, and heartbeats.
  - **DoD:**
    - `DJAnnouncement` tests in `VinylFeverNotes`: the full sentence; no album; a single whose
      title matches the album after " - Single" is removed; an EP the same way; no year; an album
      that only looks like the title is kept; whitespace trimmed.
    - `DJProbeModel` tests, with the clients stubbed and a test clock: a song change announces
      once; the same song yielded twice doesn't announce again; a change mid-speech stops the
      speech and announces the newer song; *Pause, then play* calls pause, seek, speak, and play
      in that order; heartbeats every 30 seconds; Stop cancels the heartbeat, the watch, and the
      keep-awake loop; the keep-awake default follows the arm.
    - The probe line's encoding as golden JSON, one fixture per event. The file name doesn't start
      with `notes`.
    - Play Catchup's tests still pass after the split, and nothing else changes behavior.
    - Green per [../verification.md](../verification.md).
    - **Handoff:** the gate below is owed. The simulator has no Music queue and no AirPods, so its
      probe lines don't count.
  - **Gate (Jon, iPhone with AirPods, outdoors).** Install the TestFlight build, grant the folder
    if asked, then Setup → DJ probe.
    0. **Before the build, no build needed:** in Marvis, switch Settings → Player to Marvis's
       own player and play two songs through to the end. Tell the architect the time, and the
       architect checks the next hourly poll. If they're there, arm A's history question
       probably answers itself.
    1. *Music plays*, *Over the intro*, keep-awake on. Start, lock the phone, pocket it, and walk
       for 20 minutes. Was every song announced? Was it the right song?
    2. Same player, *Pause, then play*, 10 minutes.
    3. *Vinyl Fever plays*, *Pause, then play*, keep-awake **off**, 15 minutes. If any song went
       unannounced, run 10 more minutes with keep-awake on.
    4. In either arm, once each: skip with the AirPods, pause for two minutes and resume, and ask
       Siri something.
    5. Tell the architect which player and style you'd keep, and how the voice sounded.
  - **Architect after Jon's walks:** read the probe file. Check the next morning that arm A's
    songs are in recently played and the listening log, and that they left Catchup. Record what
    stayed awake, what ducking did, the delay before speech, battery use, and history here as
    "S0 results". Choose the player (Decision 6) and plan S1 and S2.

## S0's first walk (architect, 2026-12-03, from `Probes/m27-s0-iPhone.jsonl`, 12:39–13:06 ET)

- **Music plays works.** With the phone locked, heartbeats kept coming every 32 seconds, and
  songs that changed in the background were announced about half a second later (*Pause, then
  play*). *Over the intro* announced its first song 0.4 seconds after the change.
- **Vinyl Fever plays never started.** All 8 starts failed with "MPMusicPlayerControllerErrorDomain
  error 6". That's the same error as
  [catchup-starts-from-one-song](../efforts/archive/catchup-starts-from-one-song.md): S0 gives
  `ApplicationMusicPlayer` all 100 songs at once, and a long queue fails. Arm M doesn't hit it
  because it goes through `CatchupPlayer`.
- **Keep-awake doesn't survive an interruption.** An interruption began at 12:41:57 ET and ended
  at 12:42:34. After that, with the phone locked again, there were no heartbeats for 5 minutes,
  so iOS had suspended the app. An interruption stops `AVAudioEngine`, and nothing restarts it.
- **The voice was "Samantha" and sounded mechanical** (Jon: "Siri from five years ago"). That's the
  compact voice iOS ships with. S0 takes the first premium or enhanced English voice, but none was
  installed. Third-party apps can't use Siri's own voices. The better voices (Premium and
  Enhanced, such as Ava, Zoe, and Evan) are free downloads in Settings → Accessibility → Read &
  Speak → Voices → English, and every app gets them once they're installed.
- **The Marvis check (step 0) passed** (Jon, 10:14–10:30 ET). Marvis's own player played three
  Dave Hause library songs, and all three reached the listening log (the 10:18 and 11:18 ET
  polls). So an app-owned player's plays probably do reach recently played (Decision 7).
- **A crash** Jon reported through TestFlight hadn't reached App Store Connect by 13:20 ET. Read it
  with `testflight --feedback` before reviewing S0b.

- [x] **S0b — Fix the probe so arm A can start and keep-awake survives interruptions.**
  - **Arm A starts like Catchup.** Build a `PlaylistMusicClient` value whose `startSong` sets
    `ApplicationMusicPlayer.shared.queue` to the one song and plays it, and whose `appendSongs`
    inserts at the queue's tail. Pass it to `CatchupPlayer`, so arm A gets the same start from
    one song, batches of 10, and skips that arm M has. Don't change `PlaylistMusicClient`'s live
    value. Log each skipped song as an `error` line (`where: "start"` or `"fill"`).
  - **Keep-awake restarts itself.** `DJAudioRuntime` watches for the end of an interruption
    (whatever its `shouldResume` option says), for `AVAudioEngineConfigurationChange`, and for a
    media services reset. On each one, if keep-awake is on, it reactivates the session
    (`.mixWithOthers`), restarts the engine, and calls `play()` on the node. Each restart, or its
    failure, comes out of the client's `signals()` stream as a new case, which the model logs as
    a `keepAwake` event with the trigger and the error, if any.
  - **The unduck fallback.** In `restoreAudioSession`, when deactivation fails twice, restart the
    silent playback (if keep-awake is on) before returning the error. Today it returns with the
    engine paused, and keep-awake is lost.
  - **A voice picker** (Jon, 2026-12-03: "give me some voice setting capabilities and I'll try out
    a few"). The probe screen gets a **Voice** section:
    - a picker of every installed English voice (`AVSpeechSynthesisVoice.speechVoices()` where the
      language starts with `en`), grouped Premium, Enhanced, then Default, each labeled with its
      name and region ("Ava · US"). Personal Voice is included when
      `requestPersonalVoiceAuthorization` grants it; ask only when Jon taps "Use my Personal
      Voice";
    - **Rate**, a slider from 0.4 to 0.6 (`AVSpeechUtterance.rate`; the default is 0.5), and
      **Preview**, which speaks a sample announcement with the current choice;
    - a line under the picker: "More voices: Settings → Accessibility → Read & Speak → Voices →
      English", and the list refreshes when the app returns to the foreground
      (`AVSpeechSynthesizer.availableVoicesDidChangeNotification`);
    - the choice and rate are saved in `@AppStorage` by voice identifier. With no choice saved,
      or if the saved voice is gone, use S0's rule (premium, then enhanced, then default).
    - Every `start` and `announced` line logs the voice's identifier, quality, and the rate.
  - **DoD:**
    - model tests: the saved voice is used; a missing saved voice falls back to S0's rule;
    - model tests: arm A starts through the injected client's `startSong` with one song and then
      appends; a song arm A skips is logged; a `keepAwake` signal is logged with its trigger;
    - green per [../verification.md](../verification.md);
    - **Gate:** Jon reruns S0's walks 1–4, with an interruption (Siri or a call) during step 1.
      The architect checks the file for heartbeats continuing after the interruption, and for
      arm A starting and announcing.

## S0b's walk (architect, 2026-12-03, build 0.1.0 (253), 14:11–14:13 ET)

- **Arm A starts and plays now,** with Zoe (Premium) as the voice.
- **Speech stops arm A's music, and the app freezes.** With *Over the intro*, Roses was announced
  at 14:12:09, and the next heartbeat (14:12:36) shows the player `stopped` with no current song.
  With *Pause, then play*, the song changed at 14:11:06 and no `announced` line was ever written.
  Jon saw the music stop, the app freeze, and then (he believes) a crash.
- **Why:** `ApplicationMusicPlayer` plays through the app's own audio session, the same
  `AVAudioSession.sharedInstance()` that the speech code reconfigures and then deactivates after
  each announcement. Deactivating it stops Vinyl Fever's own player. `.duckOthers` can't lower the
  app's own audio either. And `setActive` blocks the calling thread, which is the main actor here,
  so a slow or stuck deactivation freezes the UI until the watchdog kills the app.

- [x] **S0c — Arm A leaves the audio session alone; session calls leave the main actor.**
  - **In arm A, speech doesn't touch the session.** No `setCategory`, no `setActive`, and no
    restore afterward: the player already holds an active `.playback` session, and the
    synthesizer speaks through it. *Over the intro* in arm A speaks over the music at full
    volume, since MusicKit's players have no volume control and the app can't duck its own
    audio. Show that under the Style picker when arm A is chosen ("Vinyl Fever plays can't lower
    its own music; the voice plays over it").
  - **In arm A, keep-awake is off and disabled.** The player holds the session, and the silent
    loop's category would change the player's. Disable the toggle while arm A is chosen.
  - **Arm M is unchanged,** except for the next point.
  - **Session calls run off the main actor.** Every `setCategory` and `setActive` (keep-awake,
    speech, restore, and restart) runs on one serial queue, or in an actor, that the main actor
    awaits. A slow call then can't freeze the UI or trip the watchdog. Log any call that takes
    longer than 1 second as an `error` with `where: "session"` and how long it took.
  - **DoD:**
    - model tests: in arm A, speak is called without session work, the restore is skipped, and no
      `unduck` error is possible; the keep-awake toggle is forced off for arm A;
    - green per [../verification.md](../verification.md);
    - **Gate:** in arm A, both styles: the music keeps playing (or resumes, for *Pause, then
      play*) after each announcement, and the app stays responsive. Arm M still behaves as in
      S0's first walk.

## S0c's walk (architect, 2026-12-03, build 0.1.0 (255), 15:36–15:37 ET)

- **Arm A, *Pause, then play*, still crashes.** It failed twice the same way: `start`, then
  `songChange`, and then nothing. Jon: the music stops when the voice finishes, the app freezes,
  then it crashes.
- **The crash logs (from Jon's phone) show it isn't the voice.**
  - `RemotePlayerService`, the system process behind `ApplicationMusicPlayer`, launched at
    15:37:14.7 when arm A started. It aborted at 15:37:19 on an assertion in
    `-[_MPCQueueControllerBehaviorMusic _componentsForContentItemID:]`, called from
    `performInsertCommand` → `_qfa_performInsertPlaybackContext:atPosition:afterContentItemID:`.
    That's our `queue.insert(_, position: .tail)` from `CatchupPlayer.fill`, which appends
    batches of 10 right after the first song starts. An insert names the content item it goes
    after, and the service didn't recognize that item.
  - Vinyl Fever was killed at 15:37:35 by the watchdog (`0x8BADF00D`, scene-update, in the
    background). Its main thread was stuck in
    `-[MPMusicPlayerApplicationController _establishConnectionIfNeeded]`, a synchronous call to
    the crashed service. The next call to the player on the main actor, the heartbeat's snapshot,
    waited on it for more than 10 seconds.
  - The voice finishing was only the timing: the fill and the first announcement both run in the
    first few seconds. S0b's "the music stopped after the announcement" (14:12) was very likely
    the same service crash.
- **What this says about arm A.** Apple's own player service crashes when an app adds to its
  queue in batches right after starting, and the app then hangs on it. Together with Marvis's
  warnings, arm A is fragile. One more try is cheap because the trigger is clear: don't insert.

- [x] **S0d — Arm A never inserts into the queue.**
  - **Start arm A with one queue of up to 10 songs** (`ApplicationMusicPlayer.Queue(for:
    startingAt:)` with the first 10 playable songs, trying the next song if the first won't
    start, as `CatchupPlayer.start` does). Ten songs is the batch size known to start (the
    catchup-starts-from-one-song effort). Arm A calls no `insert` at all, and doesn't use
    `CatchupPlayer.fill`.
  - **When the last of the 10 finishes,** set a new queue with the next 10 and play. Treat a
    change from the last entry to no entry, or the player stopping on the last entry, as
    finished. Replacing the queue never names an existing content item. Log `queueReplaced` with
    the batch number.
  - **Arm M is unchanged.** It still starts and fills through `CatchupPlayer` and Music, which
    work.
  - **The voice gets its own session in arm A.** Set `synthesizer.usesApplicationAudioSession =
    false` for arm A, so the synthesizer doesn't activate and deactivate the session the player
    uses. Make the delegate methods `nonisolated` and hop to the main actor inside them. This
    isn't the crash, but S0c left the synthesizer's own session handling in place.
  - **Log each step,** as it happens: `paused`, `seeked`, `speechStarted`, `speechFinished`,
    `resumed`, and `queueReplaced`.
  - **DoD:**
    - model tests: arm A's start sets one queue of at most 10 and never calls an insert; when the
      last entry ends, the next 10 are set as a new queue; arm M still fills through
      `CatchupPlayer`; the step lines are written in order;
    - green per [../verification.md](../verification.md);
    - **Gate:** arm A, both styles, with the phone locked, through at least one queue replacement
      (about 40 minutes, or skip ahead to the 10th song). Music continues after each
      announcement, and there's no `RemotePlayerService` crash in Analytics Data. If the service
      still crashes, arm A is dropped and S1 builds on arm M.

## S0d's walk (architect, 2026-12-03, build 0.1.0 (257), 17:07–17:27 ET)

- **Arm A works.** There was no crash and no freeze across 13 announcements, in *Pause, then
  play* with Zoe (Premium). Speech started 0.17–0.19 seconds after each pause. With the phone
  locked, heartbeats kept coming every 31–32 seconds and songs that changed in the background
  were announced. Jon: "this is working!"
- **The batch didn't hand over; it wrapped.** At 17:26:16 the 10th song (Lies) started, and Jon
  skipped it with his AirPods 13 seconds later. The player went back to the first song of the
  same batch (Roses), still playing, so none of S0d's end conditions held (no current entry,
  stopped, or paused at the end). `ApplicationMusicPlayer` wraps on a skip from the last entry,
  and S0d never set its repeat mode, so the natural end of the 10th song may wrap the same way.
- **Long announcements** ("Black Stars, by The Hunger Games & The Smashing Pumpkins, from the
  2026 album The Hunger Games: Sunrise on the Reaping - The Album") took up to 9 seconds. S1
  should shorten long album titles.
- **One unexplained pause:** at 17:15:30 the player sat paused 7 seconds into "Did They Get The
  Best Of You" for 3 minutes, with no interruption logged. It was probably Jon. The S1 gate
  watches for it.

- [x] **S0e — Arm A hands over to the next 10 instead of wrapping.**
  - **No repeat.** When arm A sets a queue (start and every replacement), set
    `ApplicationMusicPlayer.shared.state.repeatMode = MusicPlayer.RepeatMode.none` and shuffle
    off, and log both in the `start` and `queueReplaced` lines.
  - **A wrap is an end.** If the current song moves from the batch's last song to an earlier song
    of the same batch, the batch has ended: log `queueEnded` with `reason: "wrapped"` and replace
    the queue with the next 10, as S0d does for the other end conditions. Moving backward from
    any other song (Jon's own Previous) is not an end.
  - **DoD:**
    - model tests: a change from the last song to the first song of the batch replaces the queue;
      a change from the 5th song to the 3rd doesn't; arm A's start and replacement set no repeat
      and no shuffle;
    - green per [../verification.md](../verification.md);
    - **Gate:** arm A, past the 10th song twice: once letting it end, once skipping it. Each time
      the 11th song is from the next batch.

## S0's results (architect, 2026-12-04)

- **Arm A, Vinyl Fever plays, is the DJ's player** (Jon, 2026-12-04: "the basic functionality
  works"). With S0d and S0e it played past song 10 and kept going, with the phone locked,
  announcing every song. It never inserts into the queue: it plays 10 songs at a time, sets
  repeat and shuffle off, and replaces the queue when a batch ends, or when a skip past the last
  song wraps back to the first. Inserting crashed Apple's `RemotePlayerService` and hung the app
  (S0c's walk).
- **Arm M, Music plays, also works** (S0's first walk), kept awake by a silent loop. It stays as
  the fallback if arm A regresses, but S1 doesn't build on it.
- **Pause, then play** starts speech about 0.2 seconds after the pause. *Over the intro* can't
  duck arm A's own audio.
- **History is lossy for both players.** Of arm A's 10 plays on 2026-12-03 between 17:07 and
  17:27 ET, only KOYSAR and kiss me goodbye reached the listening log (the 22:55Z poll). Of arm
  M's three plays between 12:39 and 12:56 ET, only Look At All The Happy People did. The Marvis
  test that morning got all three, so the loss is intermittent. Either the recently-played feed
  drops plays or the poller's diff stops early at an overlap. S2 checks the poller and adds the
  phone's own plays log (Decision 7), whichever player S1 uses.

- [x] **S1 — The DJ, for real: Vinyl Fever plays Catchup and playlists and says what's next.**
  - **The setting.** "DJ" on the shelf's toolbar (a toggle, `@AppStorage`, off by default),
    with Voice and Rate under Setup, moved from the probe's picker (Decision 9). When it's on,
    every Play in Catchup and the playlists, and the Play Catchup intent, plays through Vinyl
    Fever's own player and announces each song. When it's off, everything is as today, through
    Music.
  - **One playback route.** Add `PlaybackRoute` (`.music` or `.vinylFever`) behind
    `PlaylistMusicClient`. Every field of the live client (`nowPlaying`, `currentEntry`,
    `playbackTime`, `seek`, `play`, `pause`, `skipToNext`, `skipToPrevious`, `seekToStart`,
    shuffle and repeat) acts on the active player, so the bar, the full-screen player, lyrics,
    and Catchup's played marks follow it with no change of their own. The route is `.vinylFever`
    from a DJ start until playback starts through Music, or until `ApplicationMusicPlayer` has no
    current entry. If Jon starts something in the Music app, Vinyl Fever's player is interrupted
    and the route falls back to Music.
  - **The DJ queue** (`DJQueue`, lifted from the probe's S0d and S0e logic, not copied): Vinyl
    Fever's own ordered list of the songs to play. It hands `ApplicationMusicPlayer` 10 at a time
    and never inserts. A start at a tapped song uses that song and the songs after it, as Music
    does today. Library playlists go by their songs, not `Queue(playlist:)`.
    - **Play Next** in DJ mode adds the song to the front of `DJQueue`'s pending list. At the next
      song change, the DJ pauses, replaces the queue so it starts with that song (then the rest of
      the batch), announces it, and plays. Nothing is ever inserted.
    - Shuffle in DJ mode shuffles `DJQueue`'s list. Repeat stays off.
  - **The DJ** (`DJAnnouncer`, from the probe's speech code): *Pause, then play* only
    (Decision 8), in the chosen voice (Zoe (Premium) by default when installed, otherwise S0's
    rule). The synthesizer uses its own session (`usesApplicationAudioSession = false`), the
    delegate is `nonisolated`, and nothing touches the app's audio session. With the screen
    locked it announces as the probe did.
  - **Shorter announcements.** `DJAnnouncement.text` drops a trailing `[…]` or `(feat. …)` from
    the title, and " - Single", " - EP", and " - The Album" from the album. It leaves out the album
    when it's longer than 40 characters after that, or when it matches the title.
  - **The intents follow the route.** When the route is `.vinylFever`, Music Feedback and Why This
    Song read `ApplicationMusicPlayer`'s current entry. It's the app's own player, so it's trusted
    and skips the staleness rule. Play Catchup honors the DJ setting.
  - **What doesn't change:** M26's Up Next panel (S1 hides it in DJ mode, since its toggles talk
    to Music), CarPlay (Music only; Vinyl Fever's player may not appear there), and the Mac.
  - **The probe stays** until S1's gate passes, then S2 removes it.
  - **DoD:**
    - `DJQueue` tests (pure, in the phone target): batches of 10; the start at a tapped song; Play
      Next ahead of the rest; a wrap or end hands over the next batch; shuffle reorders the
      pending list; the end of the list stops.
    - route tests: DJ on starts through Vinyl Fever's player and off through Music; the
      `nowPlaying` stream switches with the route; the fallback to Music when the app player has
      no entry.
    - `DJAnnouncement` tests for the new trimming, with the long-album example from S0d's walk
      ("…The Hunger Games: Sunrise on the Reaping - The Album" drops the album).
    - the intents read the active route's player (both cases, stubbed).
    - green per [../verification.md](../verification.md).
    - **Gate (Jon, iPhone, AirPods, outdoors):**
      1. DJ on. Play Catchup, lock the phone, and walk for 30 minutes past song 10. Every song is
         announced and the next batch follows.
      2. Open the bar and the full-screen player: the right song, with lyrics and transport
         working.
      3. Play Next a song from a playlist. It's the next song announced.
      4. Leave a Music Feedback note and ask Why This Song by voice while DJ playback is on. Both
         name the right song.
      5. DJ off. Play a playlist: it plays through Music as before.

## S1's results (architect, 2026-12-07)

- **S1's gate passed** (Jon, 2026-12-07: "S1 totally passed"), and so did the dj-long effort's
  gate ("Long DJ and short DJ work great").
- **The DJ's plays reach the listening log.** On 2026-12-07 Jon played Brooklyn After Dark through
  the DJ, and the mini's polls at 21:34Z, 22:34Z, and 22:55Z logged all 18 plays (Rebounder, Meg
  Smith, Endearments, and the rest). Jon: "This afternoon's listening looks right."
- **Dec 3's loss was Apple's feed, not the poller.** Two pollers ran that day: the mini's, and a
  stray older install on the laptop writing to the pre-migration folder (`iCloud Drive/Vinyl
  Fever/Listening`, poller `715ABFCE…`). Each diffs the feed on its own, and both logged exactly
  the same plays: KOYSAR and kiss me goodbye from arm A's ten, Look At All The Happy People from
  arm M's three. So the feed never had the rest. That was the day arm A's inserts crashed Apple's
  `RemotePlayerService` (S0c), which likely kept those plays from counting.
- **So S2 drops the plays log and the poller check.** Decision 7 stays the plan if plays go missing
  again with the DJ working; it isn't built now (Decision 11).
- **Housekeeping found on the way** (Jon, 2026-12-07): the laptop's stray poller is being turned
  off, and every polling Mac keeps the jon-platform iCloud folder downloaded
  ([setup](../setup/README.md#every-mac)). With Optimize Mac Storage off, the mini still held 37
  files that other devices wrote as iCloud-only placeholders.

**Dispatch 7: S2.** Its completing PR empties `NEXT_UP.md`. S3 is planned after S2's gate.

- [x] **S2 — The probe goes, and Up Next shows the DJ's list.**
  - **Remove the probe.** Its job ended at S1's gate.
    - Delete `DJProbeModel`, `DJProbeLogWriter`, `DJProbeRecord`, the probe screen and Setup's
      "DJ probe" section, the `DJProbeClient` dependency (`djProbeClient`), arm M's silent
      keep-awake, and the probe-only fields (battery, outputs, signals), with
      `DJProbeModelTests` and `DJProbeRecordTests`. Arm M, Decision 6's fallback, stays in git
      history (last on `main` at `b78ccc6`).
    - What the DJ uses moves to `DJClients.swift`: `DJTrack`, `DJVoice`, `DJVoiceQuality`,
      `DJVoiceSelection`, `DJSpeechResult`, `DJPlayerClient`, `DJSpeechClient`, and the live
      runtime behind them. Rename `DJProbeSnapshot` to `DJPlayerSnapshot`, and replace
      `DJProbeArm` with `PlaybackRoute`, which has the same two cases. Drop `DJProbeStyle` and
      `speak`'s over-the-intro flag: the DJ only pauses, then plays (Decision 8).
    - **Repeat and shuffle off, again.** S0e set `ApplicationMusicPlayer`'s repeat to none and
      shuffle off on every queue it set, but only the probe still does: the DJ's live
      `startQueue` and `replaceQueue` don't. Fold that into both, so a wrap stays an end. The DJ's
      own Shuffle reorders `DJQueue`, never the player.
    - **The voice picker stays.** Setup's "DJ voice" section reads from a new `DJVoiceModel`
      (`@Observable`, on `djSpeechClient`) with `voiceOptions`, `refreshVoices()`,
      `usePersonalVoice()`, and `previewVoice(identifier:rate:)`, moved from `DJProbeModel`. Add
      `requestPersonalVoice` to `DJSpeechClient`. The stored `djVoiceIdentifier` and `djVoiceRate`
      don't change.
    - **Keep one session helper.** S2's CarPlay item below reuses the probe's session setup
      (`.playback`, `.spokenAudio`, `.mixWithOthers`), so lift that into `DJClients.swift` rather
      than deleting it.
    - **What stays:** `UIBackgroundModes: [audio]` (arm A needs it), and the Probes folder access
      in Setup with `ProbeBookmarkStore`, `ProbeIntent`, and `ProbeRecord`, which Music Feedback
      and Why This Song still use.
  - **Up Next in DJ mode** (Decision 12). When the route is `.vinylFever`, the full-screen player
    shows the Up Next button again, and its panel is a list instead of M26's "Open Music" message:
    - **The list.** `DJQueue.upcoming`: the songs after the current one, in play order (the rest
      of the batch, then the songs after it). Each row shows the artwork (40 pt), the title, and
      the artist. The whole list scrolls; Catchup can run past 100 songs. An empty list says
      "Nothing after this song."
    - **The header** keeps the DJ's Shuffle toggle (the same `toggleShuffle()` the bar's button
      uses) and has no Repeat, since the DJ's repeat stays off (S1).
    - **Tap a row to play it now.** `DJPlaybackController.playNow(songID:)` starts a batch at that
      song (`DJQueue.startBatch(at:)`), replaces the player's queue with it as a batch end does,
      and the song is announced as usual. The songs it skipped stay behind it, as in Music.
    - **Wiring.** `PlaylistMusicClient` gains `upNext: () -> [UpNextSong]` (`id`, `title`,
      `artist`, `artwork`; empty on the Music route) and `playUpNext: (String) async throws ->
      Void`. `NowPlayingModel` reads the list when the panel opens, on each now-playing change,
      and after Shuffle. Nothing is streamed.
    - **The Music route is unchanged:** Shuffle, Repeat, the message, and Open in Music.
    - **Out of scope:** reordering or removing songs from the list.
  - **The voice in the car** (Jon, 2026-12-07: with CarPlay, "songs played through the car
    speaker, but DJ voice only came through my phone"). The synthesizer speaks on its own session
    (`usesApplicationAudioSession = false`, S1), which CarPlay doesn't route to the car, while
    `ApplicationMusicPlayer`'s songs do go there. What routes it can only be settled in the car, so
    S2 ships both ways behind a setting and Jon picks (Decision 13):
    - **Setup → DJ voice → Voice output:** *Its own* (today's, the default) or *With the music*.
      Stored as `djVoiceOutput` (`own`, `withMusic`); an unknown value reads as `own`.
    - **With the music** speaks on the app's session (`usesApplicationAudioSession = true`), the
      way arm M did: `.playback`, mode `.spokenAudio`, `.mixWithOthers`. The session is set and
      activated once, when the DJ starts, and deactivated only when the DJ stops. Never per
      announcement: changing or deactivating the session mid-run stopped the music and froze the
      app (S0c). Session calls stay off the main actor (S0c).
    - **Each announcement logs** (`Logger`, category `DJPlayback`): the voice output setting, and
      the current route's output port types and names, before it speaks.
  - **DoD:**
    - `DJQueue` tests: `upcoming` starts after the current song and runs across the batch boundary;
      a Play Next song comes first; it follows a shuffle and a restored order; it's empty at the
      last song.
    - a test that the live client's queue setup sets repeat none and shuffle off, through a
      small seam if `ApplicationMusicPlayer` can't be read in tests, or a note in the PR if not.
    - `DJPlaybackController` test (stubbed player): `playNow` replaces the queue starting at the
      tapped song, and `upcoming` then starts after it.
    - `NowPlayingModel` tests: on the DJ route, opening Up Next reads the list, Shuffle re-reads
      it, and a tapped row calls `playUpNext` with its ID; on the Music route the list is empty
      and the existing Up Next tests pass unchanged.
    - `DJVoiceModel` tests: voice options come from the speech client, and preview speaks with the
      chosen voice and rate (stubbed).
    - `djVoiceOutput` tests: the default and an unknown value read as `own`; with `withMusic`, the
      DJ's start sets the session once and two announcements don't set it again, and stop
      deactivates it (stubbed session calls).
    - No `DJProbe` symbol is left in the app or its tests (`git grep DJProbe -- VinylFeverMobile
      VinylFeverMobileTests` is empty).
    - green per [../verification.md](../verification.md).
    - **Gate (Jon, iPhone, AirPods):**
      1. DJ on. Play a playlist, open the player, and tap Up Next: the next songs, in order.
      2. Tap Shuffle: the list reorders, and the next song announced is the list's first.
      3. Tap the third song in the list: it's announced and plays, and the list now starts after
         it.
      4. From the playlist, Play Next a song, then reopen Up Next: that song is first.
      5. Setup has no DJ probe. The voice picker, Personal Voice, Rate, and Preview still work.
      6. DJ off. Up Next shows Music's message, as before.
      7. **In the car, with CarPlay.** DJ on, Voice output *Its own*: note where the voice plays.
         Then *With the music*: the voice and the songs both play through the car, and the song
         resumes after each announcement.
      8. **On AirPods, with the music**, phone locked, for three songs: every song is announced and
         resumes, with no stall or freeze (S0c's failure).

- [ ] **S3 — A few facts, from real sources.** *Planned after S2.* Before Jon leaves, while he's on
  Wi-Fi, Vinyl Fever writes the DJ's lines for the songs ahead and keeps them, so they work
  offline. The sources are:
  - Apple Music's catalog: album, release date, genre, label, and Apple's editorial notes on the
    album and the artist;
  - Jon's own evidence: which tracked playlist a song came from, his notes and keeps for the
    artist, and the chat's reason when it picked the song.

  Reading the chat's staged words as they are comes first, as the DJ's Long setting
  ([effort](../efforts/archive/dj-long.md)). S3 adds what the chat didn't write.

  The writing goes through `ModelClient`. A fact is spoken only if it traces to one of those
  sources (Decision 3). There will be a setting for how much it says. A cloud voice through Jon's
  own key is an option here if Zoe wears thin. Before planning S3, the architect reads
  jon-platform `docs/ios/ai-model-access.md` and `docs/ios/semantic-fidelity.md`.

## Out of scope — with destinations

- **A watch app.** → Not planned (Jon and the architect, 2026-12-03). If the DJ works, it answers
  the glance at the wrist. Siri on the watch can be tried first, at no cost, for Music Feedback.
- **Announcing outside Vinyl Fever** (radio, or songs Jon starts in Music). → S0's arm M announces
  whatever Music plays, so S1 can decide whether to.
- **CarPlay.** → S1's gate, if the DJ survives S0.
- **The Mac.** → Not planned. The Mac app has no player.

## Decisions

Added 2026-12-03 with M27. Merging this plan PR approves them.

1. **Probe both players before choosing (Jon, 2026-12-03: "taking it head on").** M26 Decision 2
   kept Music as the player because the features that read Music's current entry would move.
   S0 tests that decision on the device instead of assuming it. S0 changes no existing playback,
   so if neither arm works, nothing is lost.
2. **A silent keep-alive is acceptable (architect, 2026-12-03).** Vinyl Fever never goes to App
   Review. It costs some battery, which S0 measures.
3. **Nothing spoken is made up (architect, 2026-12-03).** Jon can't check a fact while he's
   crossing the street, and a wrong fact is worse than none. S0 speaks catalog metadata only.
   S2's facts each trace to a source.
   *Amended (Jon, 2026-12-07):* the chat's own staged words (a song's story, why, or Weekly note)
   are read as they are, without attribution, when a playlist's DJ is set to Long
   ([effort](../efforts/archive/dj-long.md)). This decision still governs lines Vinyl Fever writes itself (S3).
4. **The voice is on the device (architect, 2026-12-03).** S0 sends nothing off the phone. S2
   writes the lines ahead of time on Wi-Fi so the walk needs no network.
5. **The probe logs, so Jon only gives impressions (architect, 2026-12-03).** Every event goes to
   the Probes folder, which the architect reads from the mini. Jon reports which way felt right.
6. **Vinyl Fever plays (arm A) is the DJ's player (Jon, 2026-12-04).** It works with the phone
   locked once it never inserts into the queue (S0's results). Arm M stays the fallback.
7. **Missing history isn't fatal (Jon, 2026-12-03).** If arm A's plays don't reach recently
   played, the phone writes its own append-only plays log (`plays-<device>.jsonl` in the shared
   folder; per M24 the phone never writes a file the Mac owns), and the mini's hourly poll merges
   it into the listening log. The merge drops a play Apple also recorded (same catalog ID, close
   in time), so nothing counts twice. Catchup, taste, and the chat lose nothing. What it can't
   restore is Apple's side: Apple Music's recommendations, Replay, and library play counts never
   see those plays. A logged play must mean what the listening log already means (whether a
   quick skip counts, for example); the architect checks that before planning S1. S0's
   `songChange` lines are the data for the comparison.
   *Not built (architect, 2026-12-07):* the DJ's plays reach recently played once it works (S1's
   results), so S2 doesn't add the plays log. It's still the plan if plays go missing again.

8. **Pause, then play (Jon, 2026-12-04).** It's clean and quiet, and *Over the intro* can't lower
   Vinyl Fever's own music.
9. **Zoe (Premium) by default, with a picker (Jon, 2026-12-04).** It's free and on the device. A
   cloud voice is an S3 option.
10. **The DJ covers Catchup and the playlists, behind a setting (Jon, 2026-12-04).** With it off,
    Music plays as today. Vinyl Fever doesn't become the player everywhere: CarPlay and Siri's
    "play…" stay with Music.
11. **No plays log for now (architect, 2026-12-07).** Two pollers that diff on their own logged the
    same plays on Dec 3, so the loss was Apple's feed on a day arm A was crashing Apple's player.
    On Dec 7, with the DJ working, all 18 plays arrived. Building Decision 7's log would add a
    phone-written file, a merge, and a dedupe rule for no loss seen since.
12. **Up Next lists the DJ's queue (architect, 2026-12-07).** M26 Decision 7 refused to mirror
    Music's queue because a mirror goes wrong when Music shuffles or Jon edits the queue in Music.
    In DJ mode the list isn't a mirror: `DJQueue` is what feeds the player, Shuffle reorders it
    there, and starting anything in Music ends the DJ route. So the list is right by construction.
13. **The car decides the voice's session (architect, 2026-12-07).** S1 gave speech its own
    session so it couldn't disturb the player's (S0c), and that session stays on the phone under
    CarPlay. Sharing the app's session, set once, is how arm M spoke, and it should follow the
    car. Only a drive can show which works without S0c's freeze, so S2 ships both and Jon's gate
    picks. S3's plan makes the winner the only way and drops the setting.

## Constants

| Name | Value | Why |
| --- | --- | --- |
| Heartbeat interval | 30 s | Shows a suspension within a minute without filling the file |
| Suspension threshold | 75 s | More than two missed heartbeats |
| Gate walks | 20, 10, and 15 (+10) minutes | About 15 songs across the arms, under an hour |
