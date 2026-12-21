# Efforts

Scoped briefs for off-arc work (defects, spin-offs, standalone fixes) that isn't a milestone slice
(jon-platform ADR-0005 D4). Dispatched only via `docs/NEXT_UP.md`; branch `effort/<slug>`.

This index lists live briefs only. Finished, retired, and parked briefs are in
[archive/](archive/) (ADR-0005 D10); `DONE-LOG.md` records what shipped.

## Live

- [verify-in-tiers.md](verify-in-tiers.md) — **Ready** · A new `check-drift.sh` compiles every target, `scripts/verify`
  adds only the tests the diff touched, and `--full` runs everything for jon-platform's nightly run.
