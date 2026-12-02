# Next Up — The phone's full-screen player, with lyrics · Dispatch 2

**Slices:** M26 S3
**Briefs:** docs/milestones/M26-full-screen-player.md §S3 (and its Shared rules)
**Done when:** per S3's DoD. The player's Up Next button replaces the artwork area with the queue, excluding the current song and preserving queue order. Tapping an entry plays it; shuffle and repeat read and update Music's state. If Music doesn't share the queue, show the specified explanation and Open in Music action. Green per `docs/verification.md`. Closeout (ADR-0005 D16) ticks S3 and archives M26.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Phone and iPad only; no iCloud format change and no Mac change. Keep `SystemMusicPlayer` (M26 Decision 2).
