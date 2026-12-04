# Next Up — The DJ, for real · Dispatch 6

**Slices:** M27 S1
**Briefs:** docs/milestones/M27-the-dj.md §S1 (and §S0's results, the Shared rules, and Decisions 6–10)
**Done when:** per S1's DoD. A DJ setting plays Catchup and the playlists (and Play Catchup) through `ApplicationMusicPlayer` via `DJQueue`, 10 at a time and never inserting, Play Next by queue replacement, and announces each song with Pause, then play in the chosen voice on its own speech session. `PlaylistMusicClient` follows one `PlaybackRoute`, so the bar, the full-screen player, lyrics, and Catchup marks follow the active player, and the intents read it too. Announcements trim long titles and albums. With the DJ off, nothing changes. Green per `docs/verification.md`. Closeout ticks S1 and records the five-step walk as the owed gate.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Lift the probe's queue and speech code into `DJQueue` and `DJAnnouncer`; don't copy it, and leave the probe screen in place until the gate passes.
