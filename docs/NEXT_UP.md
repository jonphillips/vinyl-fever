# Next Up — The DJ probe: the voice gets its own audio session · Dispatch 4

**Slices:** M27 S0d
**Briefs:** docs/milestones/M27-the-dj.md §S0d (and §S0c's walk, and the Shared rules)
**Done when:** per S0d's DoD. In arm A the synthesizer uses its own session (`usesApplicationAudioSession = false`), the delegate methods are `nonisolated` and hop to the main actor, and each speech step (`paused`, `seeked`, `speechStarted`, `speechFinished`, `resumed`) is logged as it happens. Green per `docs/verification.md`. Closeout ticks S0d and records the arm A walk as the owed gate.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Jon is traveling and waiting on this; keep it to S0d.
