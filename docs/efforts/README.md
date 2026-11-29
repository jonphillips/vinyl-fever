# Efforts

Scoped briefs for off-arc work (defects, spin-offs, standalone fixes) that isn't a milestone slice
(jon-platform ADR-0005 D4). Dispatched only via `docs/NEXT_UP.md`; branch `effort/<slug>`.

This index lists live briefs only. Finished, retired, and parked briefs are in
[archive/](archive/) (ADR-0005 D10); `DONE-LOG.md` records what shipped.

- [catchup-starts-from-one-song.md](catchup-starts-from-one-song.md) — **Dispatched** · Catchup starts Music on the tapped song alone and fills Up Next behind it in small batches, so a long queue or one bad song no longer fails with error 6.
- [testflight-for-the-phone.md](testflight-for-the-phone.md) — **Ready**, after the Catchup fix · `testflight` learns apps without CloudKit, and Vinyl Fever gets CI, version keys, and a `testflight.conf`, so `main` reaches the phone from anywhere with one tap.
