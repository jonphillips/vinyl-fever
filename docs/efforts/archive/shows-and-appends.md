# Effort — Reopened shows and busy appends keep what Jon did

Status: Ready
Summary: A show can be reopened after its files are built, keeps the source Jon picked, and never gets another show's
AI notes. A song dropped on a collection while an append is running waits for its own preview, a song with no title tag
gets its filename as its title, and two songs with the same name in one append are told apart.

Takes `docs/bugs.md` **built-show-reopen**, **source-lost-on-reopen**, **notes-wrong-show**, **drop-resets-running-append**,
**untagged-append-unrecognized**, **identical-songs-in-one-append**. Branch `effort/shows-and-appends`. One PR, no
migration. The first three have failing tests in [the hunt](../../reviews/2026-12-24-bug-hunt.md): copy each one in, see it
fail, then fix it. Write the others the same way, test first. All fixtures are invented: the repo is public.

## Live Shows

**1. A reopened show lists only the originals.** `LiveShowFolderScanner.scanShowFolder`
(`VinylFeverCore/…/Clients/FileSystemClient.swift`) walks every file, `Working/` and `Output/` included, while
`scanAudioFolder` skips them. Build its audio list with the same `audioFiles(in:)`. Setlist and cover candidates are
top-level files already and don't change.
Test: `reopeningAShowAfterBuildingFilesStillSeesOnlyTheOriginals`.

**2. The saved review carries the source on its own line.** `SetlistText.render` keeps the album line it parsed, so
`(SBD)` comes back after Jon picks FM.

- `render(_, numbered: true)`, the `Working/setlist.txt` form, writes `SOURCE: <token>` after `LOCATION:`, using
  `sourceToken` (so `unknown` when there is none). The plain form doesn't change:
  `rendersCanonicalSetlistFile` passes untouched.
- `SetlistParser` reads `SOURCE:`. It beats the album line's suffix wherever it appears, including when it says
  `unknown`. Add the key to `SetlistText.tagKeys`. A review saved before this has no `SOURCE:` line and still reads its
  source from the album line.
- Don't rewrite the album text: it can hold Jon's own wording, such as `(1st Set)`.
- The words the renderer writes for a missing value read back as `.unknown`, not as a value: `Unknown Location` and
  `Unknown City`, `Unknown Venue`, and source `unknown`, compared without case. Today `Unknown Location` comes back as a
  place and changes the album title.

Tests: `correctedSourceSurvivesTheSavedReview`, `unknownLocationKeepsTheSameAlbumTitleAfterReopening`, a source cleared
in the picker stays unknown after reopening, and an old review with no `SOURCE:` line keeps its album-line source.

**3. An AI answer lands only on the show it was asked for.** `LiveShowModel.normalizeSetlistInput` applies its result to
whatever show is open. `normalizeOrFallback` compares folders, which misses opening A, then B, then A again. Give both one
request ID: a new one when either starts, and when a show is scanned or cleared. After the `await`, on success, failure
and cancellation alike, a request that is no longer current changes nothing.
Tests: `pastedNotesForOneShowDoNotOverwriteTheNextShowsSavedReview`, and the same with show A reopened.

## Collection appends

**4. A running append owns the preview until it ends.** Today a drop during a run calls `buildCompilationAppendPlan`,
which resets the run's states. The end of the run then clears the preview the drop built.

- Add one `isCompilationAppendRunning` to `AppModel`, true from the start of `applyCompilationPlan` until it returns by
  any path. The three run states have gaps between them, so don't derive it from them. The view's `isRunning` and
  `isCollectionDeleteEnabled` use it too.
- **A drop during a run** is still copied into its album's Inbox at once. Its preview isn't built. The model remembers
  the latest such drop, and the section says `Added to the Inbox. Its preview opens when this append finishes.`
- **When the run succeeds**, it clears its own preview as now, then builds the remembered one. **When it fails or
  stops**, its failure stays on screen and the remembered drop is forgotten. The song is still in the Inbox list, where
  Resume opens it.
- **Selecting another collection** forgets the remembered drop. Move the view's `onChange(of: selectedAlbumID)` body into
  a model method so a test can reach it. A drop on another collection's row selects that collection first, so it must
  still be remembered: order the two as `resumeInbox` does, with a `Task.yield()`.
- **Everything else that rebuilds or empties a queue is refused during a run**, in the model and as a disabled control:
  choosing a folder, Resume (it deletes `Working/`, which the run is using), Clear in the Inbox list, Clear Queue, Remove,
  the policy picker, Save as Default, and the Grouping and Comments fields.

Tests: a drop during a run leaves the run's states alone and Append disabled; after success the preview holds only the
dropped song; after a failure the failure still shows and the song is in the Inbox; Resume during a run removes nothing.
Extend `songDroppedDuringARunningAppendStaysInTheInbox` rather than repeating its setup.

**5. A song with no title is given one.** When neither a recipe nor the file supplies a title (missing or only spaces),
`CompilationApplyPlan` proposes the source file's name without its extension. That's the name Music would show. Use the
original filename, not the `(2)` working copy. The preview lists it as a **Title** change, only for these files.
`MusicLibraryMatcher` then needs no filename rule.
Tests: the untagged file's plan writes that title and is recognized in Music; a title from a recipe or the file is kept.

**6. One song in Music answers for one song in the append.** `MusicWatchFolderImporter` resolves each track alone, so
two Intros both claim the same library track. Resolve the whole append together (`MusicLibraryMatcher.resolve(plan:…)`),
and never give a library track to two plan tracks. File location still wins first.

- **Before importing**, when several songs in the append match the same library tracks, pair each library track with the
  song whose length is within 2 seconds of it, closest first. A song left over, or one with no length to compare, is
  imported. A second copy in Music is easy to delete; a skipped song is lost silently.
- **After importing**, look only at library tracks that weren't in the read taken before the import. As soon as there is a
  new one for each song still waiting, they're all confirmed, paired by closest length. The run doesn't wait for its
  time limit.
- A single song with one match works as today, whatever its length. A single song with two matches stays ambiguous before
  the import (`leavesAmbiguousFallbackMatchesUnresolved`).

Tests: two same-named Intros, one already in Music by length, imports only the other; with no lengths, both are imported;
two new ones are both confirmed on the read that first shows both, and not on a read that shows one.

## Done when

- Every test named above passes, and each was seen failing first for the reason given.
- `scripts/verify` passes, and `ran --required` passes (closeout runs it).
- Closeout (ADR-0005 D16). No device gate: the owed **Imports lose nothing** gate already covers an append into Music.
