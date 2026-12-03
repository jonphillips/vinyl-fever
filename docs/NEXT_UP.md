# Next Up — The DJ: Vinyl Fever says what's next · Dispatch 1

**Slices:** M27 S0
**Briefs:** docs/milestones/M27-the-dj.md §S0 (and its Shared rules)
**Done when:** per S0's DoD. Setup's DJ probe plays Catchup through Music (arm M) or through `ApplicationMusicPlayer` (arm A), speaks each new song's title, artist, and album in either style, and logs every event to `Probes/m27-s0-<device>.jsonl`. No existing playback changes. Green per `docs/verification.md`. Closeout (ADR-0005 D16) ticks S0 and records Jon's walk as the owed gate.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** iPhone gate; no Mac change and no iCloud format change beyond the probe file. Adds `UIBackgroundModes: audio`. Jon is traveling: the architect ships the merged build to TestFlight from the mini.
