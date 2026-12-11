# Milestone 28 — Live Shows as a Mac window: review, import, finish

*Live Shows becomes a Mac window that knows what comes next. Opening a show folder reads its
setlist without being asked. A table pairs each file with its title, an inspector holds the show's
details, and the toolbar shows where the show stands, with one button for the next step. The four
tabs, the status cards, the four run buttons, and the Normalize sheet go. Rules in
[../technical-architecture.md](../../technical-architecture.md), jon-platform `AGENTS.md`, and
jon-platform `docs/ios/ui-and-platforms.md` (§ Mac-primary apps, added with this milestone) apply.
Where this doc and those conflict, stop and flag it.*

Status: Dispatched
Summary: Live Shows becomes a Mac window that knows what comes next. S1 moves Live Shows into its own model and makes opening a folder read the setlist without being asked: a formatted file is parsed, raw notes go to the AI when there's one text file and a Claude key, and otherwise the filenames become the titles. The review autosaves to `Working/setlist.txt`, and the model works out the show's phase in one place. S2 replaces the page with a table of files and titles, an inspector, a toolbar status, and one primary button: Import to Music runs build, convert, verify, import, and confirm as one run that stops on the first failure. S3 makes that run one state enum. S4 adds the menus, Open Recent, drops, and a Run History window.

Jon asked for this on 2026-12-11, walking the Kenny Loggins 1982-12-12 show through the screen:
"we have separate work flow indicators and workflow buttons, not clear when you move from one step
to the next." And: "the Mac app feels much more weblike with giant scrolling pages than a Mac app
would." He pointed at the *Mac-arsed Mac app* skill
(<https://github.com/bartreardon/skills/blob/main/mac-arsed-mac-app/SKILL.md>) as the bar.

## The milestone in one sentence

Jon opens a show folder, checks a table of files and titles that the app has already filled in,
presses Import to Music once, and then Clean Up & Close, and at every moment the toolbar tells him
where the show stands and what the next step is.

## What's true today (architect, read-only, 2026-12-11, `61b33b2`)

- **Two navigation bars for one flow.** `PipelineStrip` (Files · Setlist · Plan · Music) and
  `ActivityTabBar` (Setlist · Plan · Output · History) both select the same `ActivityTab`. Files and
  Setlist both select `.setlist`, so both highlight together. The Plan card turns green only at
  `.verified` (`LiveShowsView.swift:1708`), after the files are built.
- **The setlist indicator lies.** Clicking a detected `.txt` calls `loadSetlistText`, which runs
  the deterministic `SetlistParser` on it (`AppModel.swift:227`). On raw trading notes that makes a
  junk draft, and any draft sets `pipelineStage` to `.planned` (`AppModel.swift:173`), so the card
  goes green.
- **Jon picks the tool.** Parse Setlist (deterministic) and Normalize Raw Notes (AI) sit side by
  side with a caption explaining which to use. The app can tell a formatted setlist from raw notes
  itself.
- **The Normalize sheet is upside down.** Its Normalize button scrolls away above the notes, Save
  is below the fold, and Close is the only fixed control. Save opens an `NSSavePanel` with no
  `directoryURL` (`SetlistNormalizerSheet.swift:104`), so Jon can't tell where it writes or whether
  it overwrites. The toolbar's wand button is a standalone AI button, which the house AI-entry rule
  forbids (`ui-and-platforms.md` § The AI entry point).
- **Four run buttons, one decision.** Apply, Convert, Import, and Read Music carry equal weight.
  The import already waits for Music to ingest (`MusicWatchFolderImporter.swift:4`) and reads the
  album first to skip duplicates (`LibraryImportExecutor.swift:27`), so Read Music after an import
  only confirms.
- **A web page, not a window.** Every tab is a `ScrollView` capped at `.frame(maxWidth: 980)` and
  centered. The lists (`ScannedAudioFileRow`, `SetlistTrackEditRow`, `TrackPlanRow`) are hand-built
  stacks with no selection, columns, copy, or context menu, and the same files appear in three of
  them. The only menu command removes New (`VinylFeverApp.swift:190`), which empties the File menu,
  so there's no ⌘O or Open Recent.
- **Live Shows lives in `AppModel`,** beside Collections, Recipes, and Settings state: about 25
  properties and 20 functions, with five independent run states plus `lastSuccessfulApplyPlan`, and
  about a dozen `can*`/`*DisabledReason` checks in the view work out what's allowed.
- **Facts the slices lean on.** The app isn't sandboxed, so a recent folder can be stored as a
  path. The scan skips top-level `Working/` and `Output/`, and `setlistCandidates` sorts
  `setlist.txt` first. `AudioTags.durationSeconds` is already read for every file. `SetlistText.render`
  turns a draft back into the formatted text the parser reads. `ApplyExecutor` refuses with
  conflicts when a Working destination already exists.

## Decisions (Jon, 2026-12-11)

1. **Three steps: Review, Import, Finish.** The app does everything between Jon's two decisions:
   whether the setlist is right, and whether to put the show in Music.
2. **One import run.** Import to Music runs build, convert, verify, import, and confirm in Music,
   and stops at the first failure. Try Again resumes from the step that failed. *Build Files Only*
   is a secondary menu item for inspecting `Working/` first.
3. **The AI reads raw notes without being asked** when the folder has exactly one text file and a
   Claude key is saved. Review stays mandatory: nothing imports without Jon pressing Import.
4. **The review autosaves to `Working/setlist.txt`.** No save panel and no write beside the
   originals. Reopening the folder before finishing picks it up without another AI call. Clean Up
   & Close deletes it with the rest of `Working/`.
5. **A Mac window, not a page.** A `Table` of files and titles fills the window, the show's details
   sit in an `.inspector`, the toolbar holds the status and the primary button, and every action is
   in the menu bar. This follows the new jon-platform § Mac-primary apps.
6. **This reverses M6's locked decisions 1 and 2** (the four-tab layout, chosen 2026-07-05 over
   stage cards) **and M5's save step** (Approve → write `setlist.txt` through a save panel). M6's
   Settings move (decision 4) stands. M5's sandwich (pre-segment → model → validate → human review)
   stands; the review is now the table.
7. **Not in scope:** the library view of imported shows by artist (product requirements, the second
   face of Live Shows), per-file progress inside a step, cancelling a run, and the same treatment
   for Collections, Playlists, and Policies. Those wait until this pattern proves itself here.

## The window

```
 Toolbar:  ⟨proxy⟩ Kenny Loggins - 1982-12-12 …     [ Ready · 25 tracks ]   [Import to Music]  [⊞]
┌────────────────────────────────────────────────────────────────────┬───────────────────────────┐
│  #  File                           Title                     Time  │ Show                      │
│  1  01 Interview and Intro….flac   Interview and Introduction 4:12 │ Artist   Kenny Loggins    │
│  2  02 Love Has Come of Age.flac   Love Has Come of Age       3:58 │ Album    1982-12-12: …    │
│  …                                                                 │ Date · Venue · Location   │
│ 25  25 unknown.flac                ??? ⚠                      0:31 │ Source   [FM ▾]           │
│                                                                    │ → 1982-12-12: Austin, TX… │
│                                                                    │ Cover    ▣ front.jpg ▾    │
│                                                                    │ Setlist  [info.txt ▾]     │
│                                                                    │ Read with AI · high conf. │
│                                                                    │ ▸ Dropped lines 32        │
└────────────────────────────────────────────────────────────────────┴───────────────────────────┘
```

**The phase and its primary action.** The model works out one phase; the toolbar status, the
primary button, and the menu items all read it. Nothing in the view decides what's allowed.

| Phase | Toolbar status | Primary button |
|---|---|---|
| No show | (none) | Open… (in the empty state) |
| Reading | Reading setlist with AI… | Import to Music, disabled |
| Review, with blockers | `2 problems · 25 files` (orange) | Import to Music, disabled; its help names the first blocker |
| Review, ready | `Ready · 25 tracks` | **Import to Music…** |
| Importing | the step's name, e.g. `Converting…` (spinner) | Import to Music, disabled |
| Stopped | `Stopped at Convert` (red) | **Try Again** |
| In Music, some missing | `In Music · 23 of 25` (orange) | **Check Music Again** |
| In Music | `In Music · 25 of 25` (green) | **Clean Up & Close…** |

Blockers are `ShowPlan.issues` (no audio files, empty setlist, file count mismatch, missing title),
plus missing audio tools. AI validation issues (`ValidationIssue`) are warnings: the inspector lists
them and the Import confirmation repeats them, but they don't block.

## Shared rules (every slice)

- **Mac only.** The iPhone companion, the listening log, and iCloud don't change. No schema change.
- **Deterministic first.** Choosing what to read, detecting a formatted setlist, and titles from
  filenames are pure functions in `VinylFeverCore`, tested offline. The model is called only for raw
  notes, and its output goes through the existing validator and into Jon's review.
- **Preserve originals.** Nothing writes beside the show's own files. Everything the app writes is
  in `Working/` or `Output/`, and the only deletes are of those two folders, each behind a
  confirmation that says so.
- **Reuse, don't rewrite, the engines.** `ApplyExecutor`, `ConversionExecutor`,
  `VerificationExecutor`, `LibraryImportExecutor`, `MusicLibraryMatcher`, and `SetlistNormalizer`
  don't change behavior. The `*RunStatus` views move into the status popover as they are.
- **House stack.** `@Observable` models, `@Dependency` clients, the injected `continuousClock`, one
  `Destination` enum per model, `@Shared(.appStorage)` for remembered UI state. System controls:
  `Table`, `.inspector`, `.toolbar`, `.commands`, `.popover`, `.confirmationDialog`. No
  `maxWidth`-centered page.

## Slices

Dispatch 1 is S1. Dispatch 2 is S2. Dispatch 3 is S3 and S4. Each completing PR sets the next
dispatch in `NEXT_UP.md`, and Dispatch 3's empties it.

- [x] **S1 — Live Shows' own model, and the setlist reads itself.**
  - **Move first, as its own commit:** Live Shows' state and functions leave `AppModel` for a new
    `@Observable LiveShowModel` (`VinylFever/Features/LiveShows/`), unchanged in behavior. `AppModel`
    keeps `liveShow: LiveShowModel`, and the sidebar spinner reads `liveShow.isRunActive`. Source
    labels and the frontier key stay in `AppModel` (Settings owns them). `LiveShowModel` reads
    `apiKeyStore` itself to know whether a Claude key is saved.
  - **Core, pure:**
    - `SetlistText.isFormatted(_:)`: true when the first non-blank line is an `ARTIST:` tag and an
      `ALBUM:` tag comes before the first track line. That's the shape `SetlistText.render`
      writes.
    - `FilenameTitles.titles(for:)`: a title per audio file from its name, with the extension and a
      leading track number removed (`01 `, `01 - `, `01. `, `1-03 `, `d1t03 `). A name that's only a
      number (`Track03`, `03`) gives an empty title, which the plan flags as missing.
    - `SetlistSourceChoice.choose(workingSetlist:candidates:hasFrontierKey:)` returns one of:
      parse this file, read this file with AI, or use filenames. The order:
      1. `Working/setlist.txt`, when it exists: parse it.
      2. Exactly one root `.txt`: parse it if it's formatted; otherwise read it with AI if there's
         a key, or use filenames if there isn't.
      3. More than one root `.txt`, or none: use filenames.
  - **On open,** `LiveShowModel` applies the choice. Reading with AI sets the phase to Reading and
    calls `setlistNormalizer.normalize` once. Its result's draft becomes the setlist, and the
    result itself (confidence, issues, dropped lines) is kept for the inspector.
  - **Choosing a setlist by hand** (a candidate, a file from Choose File…, or pasted text) uses the
    same rule: formatted text is parsed, raw text goes to the AI. With no key, raw text leaves the
    titles as they are and the inspector says a Claude key is needed. Raw text never reaches
    `SetlistParser`; that's what makes the junk draft today.
  - **Autosave.** Whenever the draft or the Source changes, `LiveShowModel` writes
    `SetlistText.render` of it to `Working/setlist.txt` (creating `Working/`), debounced 1 second on
    the injected clock. The Source picker's choice is written into the draft, so it round-trips.
  - **The phase.** `LiveShowModel.phase` and `primaryAction` (title, enabled, and the reason when
    disabled) per the table above. S1 fills Reading and Review from today's states; the run phases
    map from the five run states until S3 replaces them.
  - **The old screen keeps working** on the new model. The draft arrives without a click, and
    loading a raw `.txt` no longer parses junk. S2 replaces the screen.
  - **DoD:**
    - `isFormatted`: false for every raw fixture in `Fixtures/RawSetlists/`; true for
      `SetlistText.render` of three drafts (with and without a source, with one track); false when
      `ALBUM:` is missing or comes after a track line.
    - `FilenameTitles` for each pattern above, plus a name with no number and one that's only a
      number.
    - `SetlistSourceChoice` for each branch of the order.
    - `LiveShowModel`, with stub clients and a test clock: one formatted candidate parses and never
      calls the normalizer; one raw candidate with a key calls it exactly once and lands its draft;
      raw with no key and several candidates use filenames without calling it; an existing
      `Working/setlist.txt` wins over a root candidate; a draft edit writes `Working/setlist.txt`
      once after a second; render then parse keeps the album title, the sort album, and the source.
    - `phase` and `primaryAction` for every row of the table above that S1 can reach.
    - Green per [../verification.md](../../verification.md).

- [x] **S2 — The window, and one import run.**
  - **Delete** `PipelineStrip`, `ActivityTabBar`, `ActivityTab`, `OutputTab`, `ShowHeader`,
    `CompletionPill`, `AlbumTitleSection`, `SetlistInputSection`, `SetlistTextInput`,
    `DetectedSetlistButtons`, the scan list rows, `SetlistNormalizerSheet`, and the toolbar wand. No
    `.frame(maxWidth:)` page remains in Live Shows.
  - **The table.** A `Table` whose rows are the draft's tracks in order. The File column shows the
    audio file at the same position, so moving a title moves it against the files. Columns: `#`,
    File, Title (an editable `TextField`), Time (`durationSeconds`, `m:ss`), Format. When the counts
    differ, extra files show an empty title and extra titles show no file; both are blockers, shown
    in the row. A title with no letters or digits (`???`) gets a ⚠ in the row, as a warning only.
    - Multiple selection. Context menu on the selection: Insert Title Above, Delete Title, Move
      Title Up, Move Title Down, Copy. Each of these registers with the window's `UndoManager`.
    - Drag to reorder rows with `.reorderable()` and `.reorderContainer` (the
      `swiftui-whats-new-27` skill, `references/reorderable.md`). If `Table` doesn't take it on
      macOS 27, ship the menu commands and say so in the PR.
    - ⌘C copies the selected rows as `NN. Title` lines.
    - Column widths and visibility persist (`TableColumnCustomization` in `@Shared(.appStorage)`).
  - **The inspector** (`.inspector`, toggled by a toolbar button and View → Show Inspector ⌥⌘I,
    remembered). It holds:
    - **Show:** Artist, Album (keeps its fill-from-album behavior on Return and focus loss), Album
      Artist, Date, Venue, Location, the Source picker (moved from the header), and the computed album
      title and sort album, read-only.
    - **Cover:** a thumbnail of the chosen cover, a popup when there's more than one candidate, and
      None.
    - **Setlist:** a popup naming where the titles came from: each `.txt` candidate, Filenames, Your
      saved review (`Working/setlist.txt`), Choose File…, and Paste Text…. Under it, how it was read
      (Formatted setlist, Read with AI with its confidence, From filenames), any AI warnings, a
      Dropped lines disclosure with its count, and Show Source Text, which opens a read-only
      popover. With no key, the Claude-key message with an Open Settings… button.
    - Paste Text… opens a small sheet: a text editor, Cancel, and Read (the default button).
  - **The toolbar.** The window title is the folder's name, and `.navigationDocument(folder)` gives
    it a proxy icon. Then the status (a button that opens the run popover), the primary button
    (prominent), and the inspector toggle. Open… and Show in Finder go in the toolbar's overflow.
  - **Import to Music…** confirms first. The dialog names the track count, says it builds the files
    in Working, converts or copies them to Output, verifies them, and adds them to Music, and lists
    any AI warnings. When `Working/` already holds audio or `Output/` exists from an earlier run, it
    says those files will be replaced. On confirm, `LiveShowModel.importToMusic()`:
    1. Removes the earlier run's files: `Output/`, and everything in `Working/` except
       `setlist.txt`.
    2. Runs apply, then convert and verify, then the import, then the Music read, through today's
       functions. It stops at the first step that doesn't succeed. A denied Music permission is a
       stop with its message.
    3. Try Again skips the steps that already succeeded for the same plan (today's
       `hasSuccessfulApply` and `hasSuccessfulFileVerify`), so it resumes where it stopped.
    4. Check Music Again reruns only the Music read.
    5. *Build Files Only* (Show menu, and a menu on the primary button) runs steps 1 and 2 up to
       verify, and the status then reads `Files ready · 25 tracks`.
  - **The run popover.** A checklist of the five steps (Build files, Convert to ALAC or Copy to
    Output, Verify, Add to Music, Confirm in Music) with each one's state. Each step has a disclosure
    holding its existing `*RunStatus` view, plus Reveal Working and Reveal Output.
  - **Clean Up & Close…** confirms, then deletes `Working/` and `Output/` and returns to the empty
    state. Close Show (Show menu) returns to the empty state without deleting anything.
  - **The empty state.** A `ContentUnavailableView` ("Open a show folder", with Open… and "or drop a
    folder here"). Run History leaves it; S4 gives it a window.
  - **DoD:**
    - `LiveShowModel` tests with the executors stubbed: a confirmed import runs the five steps in
      order; a failing convert stops with the phase at Stopped at Convert and never imports; Try
      Again after that starts at convert, not apply; the earlier run's files are removed before
      apply and `Working/setlist.txt` survives; Build Files Only stops after verify; Clean Up &
      Close deletes both folders and clears the show; Check Music Again runs only the read.
    - Title edits: Insert, Delete, and Move change the draft as expected, and undo restores it.
    - `primaryAction` for every row of the phase table.
    - The table's pairing for equal counts, more files than titles, and more titles than files.
    - Green per [../verification.md](../../verification.md). The Mac app has no simulator: name the
      Music import and the table's reorder as unverified in the PR, and append the gate below to
      `device-passes.md`.
  - **Gate (Jon, Mac, the Kenny Loggins 1982-12-12 folder).**
    1. Open it. Within a minute, without a click, the table shows 25 files with titles, and the
       inspector shows Source FM and *Read with AI*.
    2. Row 25 shows ⚠. Rename it, move a title down and back with the context menu, then ⌘Z.
    3. Close the show, open the folder again: the titles come back at once, from your saved review.
    4. Import to Music… → confirm. The status walks through the steps and ends at
       `In Music · 25 of 25`. Open the status popover and look at a step's details.
    5. Clean Up & Close… → `Working/` and `Output/` are gone and the originals are untouched.

- [x] **S3 — One run state.**
  - Replace `applyState`, `conversionState`, `verificationState`, `libraryImportState`,
    `libraryReadState`, and `lastSuccessfulApplyPlan` with one `ImportRun` enum: idle, running a
    step, stopped at a step with its message, files ready, and in Music, each carrying the results
    the popover shows. A finished step that belongs to a different plan can't be represented. The
    phase reads `ImportRun` alone, and the `can*`/`*DisabledReason` checks are gone.
  - **DoD:** S2's run tests pass unchanged against the new state. A test that editing a title after
    Files ready makes Import start again from apply. Green per
    [../verification.md](../../verification.md).

- [x] **S4 — The menu bar, drops, and Run History.**
  - **File menu** (into the `.newItem` group that's empty today): Open Show Folder… ⌘O, and Open
    Recent with the last 10 folders (paths in `@Shared(.appStorage)`, missing ones dropped, Clear
    Menu at the bottom). Opening switches the sidebar to Live Shows.
  - **Show menu** (`CommandMenu`): Import to Music ⌘↩, Build Files Only, Try Again, Check Music
    Again, Read Setlist Again, Use Filenames as Titles, Show in Finder ⇧⌘R (Music's shortcut), Clean
    Up & Close…, Close Show. Each item's enablement comes from `phase` and `primaryAction`, as the
    toolbar's does.
  - **Drops.** One `.dropDestination(for: URL.self)` on the Live Shows view (never two stacked:
    `ui-and-platforms.md` § Stacked `dropDestination` trap): a folder opens it, a `.txt` becomes the
    setlist, an image becomes the cover. Folders dropped on the Dock icon or opened with *Open With*
    in Finder open too (`public.folder` in the app's document types with rank None, and the app
    delegate's `application(_:open:)`).
  - **Run History window** (Window → Run History). A `Table` of runs (kind, started, summary, file
    count) over the selected run's file outcomes, from the existing `RunHistoryRequest`. Its window
    frame and split are remembered.
  - **DoD:** tests for the recent-folders list (order, the cap of 10, a missing folder dropped,
    Clear) and the drop routing (folder, text, image, anything else ignored). Green per
    [../verification.md](../../verification.md). Append the gate to `device-passes.md`.
  - **Gate (Jon, Mac).** ⌘O opens a folder. Quit and relaunch: File → Open Recent lists it. Drag a
    show folder onto the window, then another onto the Dock icon: each opens. Drop a `.txt` on the
    window: it becomes the setlist. The Show menu's items enable and disable with the toolbar's
    button. Window → Run History lists the Loggins runs.

## After the milestone

- The architect rewrites `device-passes.md` pass 1.4 (Dave Hause) for the new window once S2
  merges: its steps say "parse its setlist" and "the Plan's Album".
- If the pattern holds, the next candidates for the same treatment are Collections, Playlists, and
  Policies, in a plan PR of their own.
