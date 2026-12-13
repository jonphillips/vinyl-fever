# Next Up — The phone re-reads the playlists that count as kept

**Effort:** phone-rereads-kept-playlists, branch `effort/phone-rereads-kept-playlists`
**Brief:** docs/efforts/phone-rereads-kept-playlists.md (all of it)
**Done when:** Per the brief's *Done when*. `keptTrackKeys` takes a `KeptTrackRead` mode. The cache re-reads on `.fresh`, on a changed or missing `lastModifiedDate`, or when a saved read is over 10 minutes old. Pull-to-refresh on the shelf list and the playlist screen passes `.fresh`. Cache tests use a controlled clock and include the stale-Selections case, and the progress and Catchup model tests check the mode passed. Green per `docs/verification.md`. Closeout appends the brief's gate to `device-passes.md`, archives the brief, and empties `NEXT_UP.md`.
**Owed:** see [device-passes.md](device-passes.md)
