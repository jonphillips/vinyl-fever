# Next Up — The DJ probe: arm A never inserts into the queue · Dispatch 4

**Slices:** M27 S0d
**Briefs:** docs/milestones/M27-the-dj.md §S0d (and §S0c's walk, and the Shared rules)
**Done when:** per S0d's DoD. Arm A plays one `ApplicationMusicPlayer` queue of up to 10 songs and replaces it with the next 10 when the last ends, never calling `insert`. The synthesizer uses its own session in arm A, the delegate methods are `nonisolated`, and each step (`paused`, `seeked`, `speechStarted`, `speechFinished`, `resumed`, `queueReplaced`) is logged as it happens. Arm M is unchanged. Green per `docs/verification.md`. Closeout ticks S0d and records the arm A walk as the owed gate.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Jon is traveling and waiting on this; keep it to S0d. If the gate still shows a RemotePlayerService crash, arm A is dropped.
