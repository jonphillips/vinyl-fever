# Next Up — New Music Weekly with the DJ

**Slices:** effort
**Briefs:** docs/efforts/weekly-with-the-dj.md
**Done when:** per the brief's DoD. The phone stores a `DJPreference` per key (Catchup, every New Music Weekly, each other playlist) in `MobileDatabase` v4. Each playlist, Catchup, and the Weekly has a DJ menu (Use default, DJ on, DJ off), and the shelf row has the same items in its context menu plus a status glyph for an override. `PlaylistMusicClient`'s play calls take the route from the caller, Play Next follows the active route, and `djIsEnabled` is gone. The `vf-mcp` instructions send any request for the week's New Music to `stage_new_music_weekly`, and the setup doc adds the DJ step. Green per `docs/verification.md`. Closeout records the brief's three-step gate as owed.
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** The combined Weekly playlist is M25 S5's and already works. Don't add a second path for it. M27 S1's gate is still owed; this builds on S1's `PlaybackRoute` and `DJQueue` as they are.
