# Next Up — The DJ: the probe goes, Up Next shows the list, and the voice reaches the car · Dispatch 7

**Slices:** M27 S2
**Briefs:** docs/milestones/M27-the-dj.md §S2 (and §S1's results, the Shared rules, and Decisions 8, 11, 12, and 13)
**Done when:** per S2's DoD. The DJ probe is gone, and what the DJ uses lives in `DJClients.swift` with `PlaybackRoute` in place of the probe's arm; Setup's voice picker runs on `DJVoiceModel`; the DJ's queue sets repeat none and shuffle off again; Setup's Voice output offers *Its own* and *With the music* (the app's session, set once per DJ run). In DJ mode the full-screen player's Up Next lists `DJQueue.upcoming` with Shuffle, and a tap plays that song now. The Music route's Up Next is unchanged. Green per `docs/verification.md`. Closeout ticks S2 and records the eight-step gate as owed.
**Owed:** see [device-passes.md](device-passes.md)
