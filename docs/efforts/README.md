# Efforts

Scoped briefs for off-arc work (defects, spin-offs, standalone fixes) that isn't a milestone slice
(jon-platform ADR-0005 D4). Dispatched only via `docs/NEXT_UP.md`; branch `effort/<slug>`.

This index lists live briefs only. Finished, retired, and parked briefs are in
[archive/](archive/) (ADR-0005 D10); `DONE-LOG.md` records what shipped.

- [shared-icloud-folder.md](shared-icloud-folder.md) — **Ready** · Everything Vinyl Fever writes to iCloud Drive moves from the top-level *Vinyl Fever* folder to `jon-platform/Vinyl Fever/`, with the path named once instead of seven times; the architect moves the folder on the mini at deploy.
