# Next Up — The phone's full-screen player, with lyrics · Dispatch 1

**Slices:** M26 S1 + S2
**Briefs:** docs/milestones/M26-full-screen-player.md §S1–S2 (and its Shared rules)
**Done when:** per S1's and S2's DoD. Tapping the now-playing bar opens the full-screen player (artwork, scrubber, transport, volume, AirPlay, Note, Why This Song), and its Lyrics button shows LRCLIB lyrics, time-synced when LRCLIB has timings, with Open in Music on a miss. Green per `docs/verification.md`. Closeout (ADR-0005 D16) ticks S1 and S2, adds both gates to `device-passes.md`, and sets `NEXT_UP.md` to Dispatch 2 (S3).
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Phone and iPad only; no iCloud format change, no Mac change. Keep `SystemMusicPlayer` (M26 Decision 2). LRCLIB API: `https://lrclib.net/docs.md`.
