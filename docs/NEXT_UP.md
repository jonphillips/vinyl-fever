# Next Up — The phone says it's offline, once

**Slices:** effort `phone-says-offline`
**Briefs:** [docs/efforts/phone-says-offline.md](efforts/phone-says-offline.md)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Phone only; no iCloud format, schema or Mac change. Offline comes from `NWPathMonitor`, never from the error's type (Decision 1): the same MusicKit token error also means broken signing.
