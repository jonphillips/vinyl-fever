# Effort — A playlist gets its own songs, and its roles survive

Status: Ready
Summary: Songs with titles in other alphabets stop matching the wrong song. Opening a second staged playlist drops the
first one's search, two playlists staged in the same second are both created, and Playlist Roles can't be saved until the
saved roles have been read.

Takes `docs/bugs.md` **non-latin-titles**, **staged-playlists-mixed**, **same-second-playlists**,
**roles-save-after-failed-read**. Branch `effort/playlists-right-songs`. One PR, no migration. Each has a failing test in
[the hunt](../../reviews/2026-12-24-bug-hunt.md): copy it in, see it fail, then fix it. (The hunt's `HuntBox` comes with
them.) All fixtures are invented: the repo is public.

**1. Titles keep their letters in every alphabet.** `ListeningTextNormalizer.text`
(`VinylFeverNotes/…/ListeningLog.swift`) drops everything but `a-z0-9`, so `夜に駆ける` and `アイドル` both become empty,
and empty equals empty.

- Replace its pattern with `(?:[^\p{L}\p{M}\p{Nd}]|[ʰ-˿])+`. Letters, their marks, and digits stay. The second
  part keeps the ʻokina and similar marks as separators, so `Kealiʻi` still equals `Keali'i`. Nothing else in `text`
  changes.
- The architect ran this on Jon's library: 16 of about 74,000 distinct names change key, no saved artist alias is
  affected, and it takes about the same time. Keys are computed when needed, so nothing stored needs converting.
- A title made only of symbols (`!!!`, `???`) still normalizes to nothing. Add one comparison beside the normalizer: when
  both keys are empty, the original texts must match, ignoring case and surrounding spaces. Use it wherever two titles,
  artists or albums are tested for equality in `CatalogMatchScorer` (`similarity`, the best-different-song check, and the
  album boost) and in `LibraryUploadMatcher`.

Tests: `aDifferentSongInAnotherScriptIsNeverAutoMatched`; the same song in that script matches; the same pair with
`(Live)` after each title doesn't match; `!!!` doesn't match `???` as a title or an artist; the ʻokina pair; and two
different non-Latin songs by one artist get different `trackKey`s and both appear in `topTracks`.

**2. Only the newest search fills the builder.** `PlaylistBuilderModel.resolve` writes its rows after several awaits
without checking that its playlist is still the one open.

- Give each `resolve()` an ID, as `rowResolutionTokens` does for a row. `startOver()` changes it too. After every `await`
  (the Apple Music check, the library index, the catalog search, each library lookup), a search that isn't current returns
  without changing anything, `isResolving` and `gate` included. `passGates` sets `gate` itself, so have it return the
  outcome to its callers.
- A new search empties `rows` once its text decodes, and `canCreate` is false while `isResolving`. Otherwise the second
  playlist's name sits over the first one's songs until the search ends.
- `openStagedPlaylist` empties the rows even when the text doesn't decode, since it has already changed which staged
  playlist a Create would be recorded against.

Tests: `openingASecondStagedPlaylistWhileTheFirstResolves`; Create is refused while the second is still searching; Start
Over during a search leaves the builder empty; a staged playlist that can't be decoded leaves nothing to create.

**3. Each staged playlist gets its own second.** `PlaylistCreationsCodec.batchKey` is host and whole second. The synced
creation events, the phone's shelf cache and the alerts all use it, so **don't change the key**: an older build on another
device would stop recognizing playlists that were already created. Stop making duplicates instead.

- In `LibraryMCPContext`, add one helper that takes the time and returns it moved on by whole seconds until no Inbox item
  and no recommendation batch from this host has that second. If the ledger can't be read, check only the Inbox: staging
  must still work.
- Use the result for both the Inbox item and the batch in `stage` and `stageNewMusicWeekly`, and for the batch in
  `recordNewMusicPicks`. In the last two, call it after the "already recorded" return.
- An existing test that writes twice on a fixed clock may now see the second one a second later. That's intended: update
  the expectation and say so in the PR.

Test, in place of the hunt's (which stages through `HandoffInbox` and so can't pass): two `stage_playlist` calls on a
fixed clock leave two Inbox items and two batches with two different keys, each item's key equal to its own batch's, and
`StagedPlaylistAutoCreator.processInbox()` records a creation for both. Also: a weekly staged in the same second as a
playlist gets its own key, and staging works with an unreadable ledger.

**4. Roles are saved only over roles that were read.** `PlaylistRolesModel.save` builds the whole file from what loaded, so
after a failed read it writes only the new edits.

- Hold loading, loaded or failed as one enum. A missing file is loaded and empty, so a first save still works.
- `save()` does nothing unless loaded, and **Save** and **Use Suggestions** are disabled until then.
- `load()` assigns the snapshot and the roles together, after both reads succeed. After a failure the sheet shows the
  error and no playlists, so there is nothing to edit that can't be kept. Reopening the sheet tries again.

Tests: `saveAfterFailedReadKeepsExistingLabels`; Save is disabled while loading and after a failure; a first save with no
file writes one.

## Done when

- Every test named above passes, and each was seen failing first for the reason given.
- `scripts/verify` passes, performance tests included (it selects them for `ListeningLog.swift`), and `ran --required`
  passes (closeout runs it).
- Closeout (ADR-0005 D16). No device gate. The PR says that the iPhone gets the title fix with its next TestFlight build.
