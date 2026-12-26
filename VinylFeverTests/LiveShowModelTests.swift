import Clocks
import Dependencies
import Foundation
import LLMClientKit
import Testing
import VinylFeverCore

@testable import VinylFever

@MainActor
@Suite
struct LiveShowModelTests {
  @Test
  func openingTwentyFiveSongShowAndFillingLastTitleEnablesImport() async throws {
    let names = (1...24).map { String(format: "%02d - Song %d.flac", $0, $0) } + ["25.flac"]
    let fixture = try Fixture(text: "Trading notes\n", audioNames: names, rootName: "Kenny Loggins 1982-12-12 Austin")
    defer { fixture.remove() }
    let clock = TestClock()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, clock: clock)
    model.toolStatuses = AudioTool.allCases.map {
      ToolStatus(tool: $0, resolvedPath: "/usr/bin/\($0.rawValue)", version: "1", source: .userOverride)
    }

    await Self.scan(model, at: fixture.root)
    #expect(model.scannedShowFolder?.audioFiles.count == 25)
    #expect(model.setlistDraft?.tracks.map(\.title) == (1...24).map { "Song \($0)" } + [""])
    #expect(!model.primaryAction.enabled)
    model.setTitle("Outro", forFileAt: 24)
    #expect(model.currentShowPlan?.issues.filter(\.isBlocking).isEmpty == true)
    #expect(model.primaryAction.title == "Import to Music…")
    #expect(model.primaryAction.enabled)

    await Task.yield()
    await clock.advance(by: .seconds(1))
    await Task.yield()
    await model.perform(.closeShow)
    #expect(model.scannedShowFolder == nil)
    let reopened = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    await Self.scan(reopened, at: fixture.root)
    #expect(reopened.setlistDraft?.tracks.map(\.title) == (1...24).map { "Song \($0)" } + ["Outro"])
  }

  @Test
  func missingTitleCanBeAddedAtItsFilePositionAndInvalidatesTheRun() throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [
      SetlistTrack(id: UUID(), title: "First"),
      SetlistTrack(id: UUID(), title: "Second"),
    ])
    model.importRun = .stopped(.build, "failed", Self.applyPlan(for: fixture.folder), .none)

    model.setTitle("Encore", forFileAt: 2)

    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Second", "Encore"])
    #expect(model.currentShowPlan?.issues.filter(\.isBlocking).isEmpty == true)
    #expect(model.phase == .review)
  }

  @Test
  func missingTitlePaddingLeavesIntermediateTrackFlagged() throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "First")])

    model.setTitle("", forFileAt: 2)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First"])

    model.setTitle("Encore", forFileAt: 2)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "", "Encore"])
    #expect(model.currentShowPlan?.issues.contains(.missingTitle(trackIndex: 2)) == true)
  }

  @Test
  func removingSongInDiscSubfolderTrashesIt() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac"])
    defer { fixture.remove() }
    let nested = fixture.root.appendingPathComponent("Disc 2", isDirectory: true).appendingPathComponent("02.flac")
    let nestedFile = ScannedAudioFile(id: UUID(), url: nested, format: .flac, sortKey: "Disc 2/02.flac")
    var folder = fixture.folder
    folder.audioFiles.append(nestedFile)
    let trash = TrashCounter()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, trash: trash)
    model.scannedShowFolder = folder

    await model.removeSong(fileID: nestedFile.id)

    #expect(await trash.urls == [nested.standardizedFileURL])
    #expect(model.scannedShowFolder?.audioFiles == fixture.folder.audioFiles)
  }

  @Test
  func removingSongClearsTitleUndo() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [
      SetlistTrack(id: UUID(), title: "First"),
      SetlistTrack(id: UUID(), title: "Second"),
      SetlistTrack(id: UUID(), title: "Third"),
    ])
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    undoManager.beginUndoGrouping()
    model.insertTitle(at: 0, undoManager: undoManager)
    undoManager.endUndoGrouping()
    #expect(undoManager.canUndo)

    await model.removeSong(fileID: fixture.folder.audioFiles[2].id, undoManager: undoManager)

    #expect(!undoManager.canUndo)
  }

  @Test
  func removingUntitledFileTrashesItAndClearsTheCountBlocker() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let trash = TrashCounter()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, trash: trash)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "First"), SetlistTrack(id: UUID(), title: "Second")])

    await model.removeSong(fileID: fixture.folder.audioFiles[2].id)

    #expect(await trash.urls == [fixture.folder.audioFiles[2].url])
    #expect(model.scannedShowFolder?.audioFiles.count == 2)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Second"])
    #expect(model.currentShowPlan?.issues.filter(\.isBlocking).isEmpty == true)
  }

  @Test
  func removingTitledFileRemovesItsTitleAndKeepsFollowingRowsAligned() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [
      SetlistTrack(id: UUID(), title: "First"),
      SetlistTrack(id: UUID(), title: "Second"),
      SetlistTrack(id: UUID(), title: "Third"),
    ])

    await model.removeSong(fileID: fixture.folder.audioFiles[1].id)

    #expect(model.scannedShowFolder?.audioFiles.map(\.id) == [fixture.folder.audioFiles[0].id, fixture.folder.audioFiles[2].id])
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Third"])
    #expect(model.currentShowPlan?.issues.filter(\.isBlocking).isEmpty == true)
  }

  @Test
  func failedTrashLeavesFolderDraftAndMetadataUntouched() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac", "02.flac", "03.flac"])
    defer { fixture.remove() }
    let trash = TrashCounter()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, trash: trash, trashFails: true)
    model.scannedShowFolder = fixture.folder
    let draft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "First"), SetlistTrack(id: UUID(), title: "Second"), SetlistTrack(id: UUID(), title: "Third")])
    model.setlistDraft = draft
    let metadata: [ScannedAudioFile.ID: AudioMetadataLoadState] = [fixture.folder.audioFiles[1].id: .notLoaded]
    model.currentMetadataByFileID = metadata

    await model.removeSong(fileID: fixture.folder.audioFiles[1].id)

    #expect(await trash.urls == [fixture.folder.audioFiles[1].url])
    #expect(model.scannedShowFolder == fixture.folder)
    #expect(model.setlistDraft == draft)
    #expect(model.currentMetadataByFileID == metadata)
    #expect(model.fileOperationErrorMessage == "Trash failed")
  }

  @Test
  func removeSongRefusesURLOutsideShowFolder() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac"])
    defer { fixture.remove() }
    let external = fixture.root.deletingLastPathComponent().appendingPathComponent("outside.flac")
    let externalFile = ScannedAudioFile(id: UUID(), url: external, format: .flac, sortKey: "outside.flac")
    let folder = ScannedShowFolder(root: fixture.root, audioFiles: [externalFile], setlistCandidates: [], coverCandidates: [])
    let trash = TrashCounter()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, trash: trash)
    model.scannedShowFolder = folder
    model.setlistDraft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "Outside")])

    await model.removeSong(fileID: externalFile.id)

    #expect(await trash.urls.isEmpty)
    #expect(model.scannedShowFolder == folder)
    #expect(model.fileOperationErrorMessage?.contains("outside the show folder") == true)
  }

  @Test
  func removeSongDoesNothingWhileRunIsActive() async throws {
    let fixture = try Fixture(text: "", audioNames: ["01.flac"])
    defer { fixture.remove() }
    let trash = TrashCounter()
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, trash: trash)
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "First")])
    model.importRun = .running(.build, Self.applyPlan(for: fixture.folder), .none)

    await model.removeSong(fileID: fixture.folder.audioFiles[0].id)

    #expect(await trash.urls.isEmpty)
    #expect(model.scannedShowFolder == fixture.folder)
  }

  /// Bug hunt: notes pasted for show A are still with the AI when Jon opens show B.
  /// A's answer must not replace B's saved review.
  @Test(arguments: [false, true])
  func pastedNotesForOneShowDoNotOverwriteTheNextShowsSavedReview(reopenFirst: Bool) async throws {
    let showA = try Fixture(text: "ARTIST: A\nALBUM: Album A\n\nSong A\n", audioNames: ["01.flac"], rootName: "show-a")
    let showB = try Fixture(text: "ARTIST: B\nALBUM: Album B\n\nSong B\n", audioNames: ["01.flac"], rootName: "show-b")
    defer { showA.remove(); showB.remove() }
    let savedB = showB.root.appendingPathComponent("Working/setlist.txt")
    try FileManager.default.createDirectory(at: savedB.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("ARTIST: B\nALBUM: Album B\n\nCorrected by Jon\n".utf8).write(to: savedB)

    let clock = TestClock()
    let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let answerForA = Self.normalizationResult()
    let model = withDependencies {
      $0.fileSystemClient.isDirectory = { _ in true }
      $0.fileSystemClient.scanShowFolder = { $0 == showA.root ? showA.folder : showB.folder }
      $0.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path) }
      $0.fileOperationClient.createDirectory = {
        try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
      }
      $0.fileOperationClient.writeData = { data, url in try data.write(to: url) }
      $0.apiKeyStore = .testValue
      $0.apiKeyStore.setKey("sk-ant-test", for: .anthropic)
      $0.uuid = .incrementing
      $0.continuousClock = clock
      $0.setlistNormalizer.normalize = { _ in
        startedContinuation.yield()
        for await _ in release { break }
        return answerForA
      }
    } operation: { LiveShowModel() }

    await Self.scan(model, at: showA.root)
    model.setlistInput = "raw trading notes for show A\n01 something\n"
    let paste = Task { await model.parseSetlistInput() }
    for await _ in started { break }
    #expect(!model.isRunActive)
    await Self.scan(model, at: showB.root)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Corrected by Jon"])
    if reopenFirst { await Self.scan(model, at: showA.root) }

    releaseContinuation.yield()
    await paste.value
    #expect(model.scannedShowFolder?.root == (reopenFirst ? showA.root : showB.root))
    #expect(model.setlistDraft?.tracks.map(\.title) != answerForA.draft.tracks.map(\.title))

    for _ in 0..<20 { await Task.yield() }
    await clock.advance(by: .seconds(2))
    for _ in 0..<20 { await Task.yield() }
    let onDisk = try String(contentsOf: savedB, encoding: .utf8)
    #expect(onDisk.contains("Corrected by Jon"), "show B's saved review is now: \(onDisk)")
  }

  @Test
  func formattedCandidateParsesWithoutCallingNormalizer() async throws {
    let fixture = try Fixture(text: "ARTIST: Artist\nALBUM: Album\n\nSong\n")
    defer { fixture.remove() }
    let calls = CallCounter()
    let model = Self.makeModel(fixture: fixture, calls: calls, hasKey: true)

    await Self.scan(model, at: fixture.root)

    #expect(model.setlistDraft?.tracks.map { $0.title } == ["Song"])
    #expect(await calls.count == 0)
    #expect(model.phase == LiveShowPhase.review)
    #expect(model.primaryAction.title == "Import to Music…")
    #expect(model.primaryAction.enabled == false)
  }

  @Test
  func rawCandidateWithKeyNormalizesOnceAndUsesTheReturnedDraft() async throws {
    let fixture = try Fixture(text: "Trading note\n01 Song\n")
    defer { fixture.remove() }
    let calls = CallCounter()
    let model = Self.makeModel(fixture: fixture, calls: calls, hasKey: true)

    await Self.scan(model, at: fixture.root)

    #expect(await calls.count == 1)
    #expect(model.setlistDraft?.tracks.map { $0.title } == ["Normalized song"])
    #expect(model.phase == LiveShowPhase.review)
  }

  @Test
  func rawCandidateWithoutKeyUsesFilenameTitles() async throws {
    let fixture = try Fixture(text: "Trading note\n01 Song\n", audioNames: ["01 - Song.flac", "Track03.flac"])
    defer { fixture.remove() }
    let calls = CallCounter()
    let model = Self.makeModel(fixture: fixture, calls: calls, hasKey: false)

    await Self.scan(model, at: fixture.root)

    #expect(await calls.count == 0)
    #expect(model.setlistDraft?.tracks.map { $0.title } == ["Song", ""])
  }

  @Test
  func multipleRootCandidatesUseFilenamesWithoutCallingNormalizer() async throws {
    let fixture = try Fixture(
      text: "Trading notes\n",
      additionalTexts: ["Another raw setlist\n"],
      audioNames: ["01 Intro.flac", "Track02.flac"]
    )
    defer { fixture.remove() }
    let calls = CallCounter()
    let model = Self.makeModel(fixture: fixture, calls: calls, hasKey: true)

    await Self.scan(model, at: fixture.root)

    #expect(await calls.count == 0)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Intro", ""])
    #expect(model.setlistOrigin == .filenames)
  }

  @Test
  func existingWorkingSetlistWinsAndReadingDisablesThePrimaryAction() async throws {
    let fixture = try Fixture(text: "ARTIST: Root\nALBUM: Root Album\n\nRoot song\n")
    defer { fixture.remove() }
    let working = fixture.root.appendingPathComponent("Working/setlist.txt")
    try FileManager.default.createDirectory(at: working.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("ARTIST: Working\nALBUM: Working Album\n\nWorking song\n".utf8).write(to: working)
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)

    await Self.scan(model, at: fixture.root)
    #expect(model.setlistDraft?.tracks.map { $0.title } == ["Working song"])

    model.setlistDraft = nil
    model.setlistNormalizationState = .running
    #expect(model.phase == .reading)
    #expect(model.primaryAction.title == "Import to Music…")
    #expect(!model.primaryAction.enabled)
    #expect(model.primaryAction.reason == "Reading the setlist.")
  }

  @Test
  func draftAutosavesToWorkingAfterOneSecond() async throws {
    let fixture = try Fixture(text: "ARTIST: Artist\nALBUM: Album\n\nSong\n")
    defer { fixture.remove() }
    let clock = TestClock()
    let writes = WriteCounter()
    let model = Self.makeModel(
      fixture: fixture,
      calls: CallCounter(),
      hasKey: false,
      clock: clock,
      writes: writes
    )

    await Self.scan(model, at: fixture.root)
    var draft = model.setlistDraft!
    draft.tracks[0].title = "Edited song"
    model.setlistDraft = draft
    await Task.yield()
    await clock.advance(by: .milliseconds(900))
    await Task.yield()

    let saved = fixture.root.appendingPathComponent("Working/setlist.txt")
    #expect(!FileManager.default.fileExists(atPath: saved.path))
    #expect(await writes.count == 0)

    await clock.advance(by: .milliseconds(100))
    await Task.yield()

    #expect(FileManager.default.fileExists(atPath: saved.path))
    #expect(try String(contentsOf: saved, encoding: .utf8) == SetlistText.render(model.setlistDraft!, numbered: true))
    #expect(await writes.count == 1)
  }

  @Test
  func filenameFallbackDoesNotAutosaveUntilEdited() async throws {
    let fixture = try Fixture(text: "Raw notes\n01 Song\n", audioNames: ["01 Song.flac"])
    defer { fixture.remove() }
    let clock = TestClock()
    let writes = WriteCounter()
    let calls = CallCounter()
    let model = Self.makeModel(
      fixture: fixture,
      calls: calls,
      hasKey: false,
      clock: clock,
      writes: writes
    )

    await Self.scan(model, at: fixture.root)
    await clock.advance(by: .seconds(1))
    await Task.yield()

    let saved = fixture.root.appendingPathComponent("Working/setlist.txt")
    #expect(model.setlistOrigin == .filenames)
    #expect(!FileManager.default.fileExists(atPath: saved.path))
    #expect(await writes.count == 0)

    var draft = model.setlistDraft!
    draft.tracks[0].title = "Edited song"
    model.setlistDraft = draft
    await Task.yield()
    await clock.advance(by: .milliseconds(900))
    await Task.yield()
    #expect(await writes.count == 0)

    await clock.advance(by: .milliseconds(100))
    await Task.yield()
    #expect(await writes.count == 1)
  }

  @Test
  func failedNormalizationKeepsFilenameFallbackOutOfWorking() async throws {
    let fixture = try Fixture(text: "Raw notes\n01 Song\n", audioNames: ["01 Song.flac"])
    defer { fixture.remove() }
    let clock = TestClock()
    let writes = WriteCounter()
    let calls = CallCounter()
    let model = Self.makeModel(
      fixture: fixture,
      calls: calls,
      hasKey: true,
      clock: clock,
      writes: writes,
      normalizerFails: true
    )

    await Self.scan(model, at: fixture.root)
    await clock.advance(by: .seconds(1))
    await Task.yield()

    let saved = fixture.root.appendingPathComponent("Working/setlist.txt")
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Song"])
    #expect(model.setlistOrigin == .filenames)
    #expect(!FileManager.default.fileExists(atPath: saved.path))
    #expect(await calls.count == 1)
    #expect(await writes.count == 0)
  }

  @Test
  func handChosenRawTextWithoutKeyKeepsTitlesAndSaysAKeyIsNeeded() async throws {
    let fixture = try Fixture(text: "Raw notes\n01 Song\n", audioNames: ["01 Intro.flac"])
    defer { fixture.remove() }
    let calls = CallCounter()
    let model = Self.makeModel(fixture: fixture, calls: calls, hasKey: false)
    await Self.scan(model, at: fixture.root)

    await model.loadSetlistText(from: fixture.folder.setlistCandidates[0])

    #expect(await calls.count == 0)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Intro"])
    #expect(model.setlistErrorMessage?.contains("Claude key") == true)
  }

  @Test
  func pastedFormattedTextParsesAsPasted() async throws {
    let fixture = try Fixture(text: "Raw notes\n", audioNames: ["01 Intro.flac"])
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    await Self.scan(model, at: fixture.root)

    model.setlistInput = "ARTIST: Artist\nALBUM: Album\n\nPasted song\n"
    await withDependencies {
      $0.uuid = .incrementing
    } operation: {
      await model.parseSetlistInput()
    }

    #expect(model.setlistDraft?.tracks.map(\.title) == ["Pasted song"])
    #expect(model.setlistOrigin == .pasted)
  }

  @Test
  func phaseStopsAtTheEarliestFailedStepAndOffersTryAgain() throws {
    let fixture = try Fixture(text: "")
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    model.scannedShowFolder = fixture.folder

    let plan = Self.applyPlan(for: fixture.folder)
    model.importRun = .stopped(.addToMusic, "denied", plan, .none)
    #expect(model.phase == .stopped(at: .addToMusic))
    model.importRun = .stopped(.verify, "bad", plan, .none)
    #expect(model.phase == .stopped(at: .verify))
    model.importRun = .stopped(.convert, "bad", plan, .none)
    #expect(model.phase == .stopped(at: .convert))
    model.importRun = .stopped(.build, "bad", plan, .none)
    #expect(model.phase == .stopped(at: .build))
    #expect(model.primaryAction == LiveShowPrimaryAction(title: "Try Again", enabled: true, command: .tryAgain))

    model.resetPlanRun()
    model.importRun = .stopped(.confirmInMusic, "Music didn't answer", plan, .none)
    #expect(model.phase == .stopped(at: .confirmInMusic))
  }

  @Test
  func phaseInMusicOffersCleanUpAndReadingWinsWhileTheAIRuns() throws {
    let fixture = try Fixture(text: "")
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false)
    #expect(model.phase == .noShow)
    #expect(model.primaryAction == LiveShowPrimaryAction(title: "Open…", enabled: true))

    model.scannedShowFolder = fixture.folder
    model.importRun = .inMusic(
      Self.applyPlan(for: fixture.folder),
      Self.successfulApply(root: fixture.root),
      Self.successfulConversion(root: fixture.root),
      Self.successfulVerification(root: fixture.root),
      Self.successfulImport(root: fixture.root),
      Self.resolvedResolution()
    )
    #expect(model.phase == .inMusic)
    #expect(model.primaryAction == LiveShowPrimaryAction(title: "Clean Up & Close…", enabled: true, command: .cleanUpAndClose))

    model.setlistDraft = SetlistDraft(tracks: [SetlistTrack(id: UUID(), title: "Song")])
    model.setlistNormalizationState = .running
    #expect(model.phase == .reading)
  }

  @Test
  func recentShowFoldersFilterThroughTheDependencyAndPruneWhenRecording() async throws {
    let fixture = try Fixture(text: "")
    defer { fixture.remove() }
    let model = Self.makeModel(fixture: fixture, calls: CallCounter(), hasKey: false, isDirectory: { $0.standardizedFileURL == fixture.root.standardizedFileURL })
    defer { model.clearRecentShowFolders() }
    let missing = fixture.root.appendingPathComponent("Missing", isDirectory: true)
    model.$recentShowFolderPaths.withLock { $0 = [missing.path] }

    #expect(model.recentShowFolders.isEmpty)
    await Self.scan(model, at: fixture.root)
    #expect(model.recentShowFolderPaths == [fixture.root.path])
    #expect(model.recentShowFolders == [fixture.root])
  }

  private static func resolvedResolution() -> LibraryResolutionResult {
    LibraryResolutionResult(
      albumTitle: "Album",
      libraryTracks: [ImportedTrackRef(id: "track-1")],
      trackResolutions: [
        LibraryTrackResolution(
          id: UUID(),
          producedFile: URL(filePath: "/tmp/show/Output/01 Song.m4a"),
          expectedAlbum: "Album",
          expectedTitle: "Song",
          expectedTrackNumber: 1,
          libraryRef: ImportedTrackRef(id: "track-1")
        )
      ]
    )
  }

  private static func applyPlan(for folder: ScannedShowFolder) -> ApplyPlan {
    ApplyPlan(showPlan: ShowPlan(folder: folder, setlist: SetlistDraft(tracks: []), metadata: ShowMetadata(tags: ShowTags())), showRoot: folder.root)
  }

  private static func successfulApply(root: URL) -> ApplyResult {
    ApplyResult(run: RunRecord(id: UUID(), showRootPath: root.path, kind: .apply, startedAt: Date(), finishedAt: Date(), command: "test"), appliedTracks: [], exitSummary: "Built")
  }

  private static func successfulConversion(root: URL) -> ConversionResult {
    ConversionResult(run: RunRecord(id: UUID(), showRootPath: root.path, kind: .convert, startedAt: Date(), finishedAt: Date(), command: "test"), convertedTracks: [], exitSummary: "Converted")
  }

  private static func successfulVerification(root: URL) -> VerificationResult {
    VerificationResult(run: RunRecord(id: UUID(), showRootPath: root.path, kind: .verify, startedAt: Date(), finishedAt: Date(), command: "test"), expectedFileCount: 0, actualFileCount: 0, files: [], exitSummary: "Verified")
  }

  private static func successfulImport(root: URL) -> ImportResult {
    ImportResult(run: RunRecord(id: UUID(), showRootPath: root.path, kind: .importLibrary, startedAt: Date(), finishedAt: Date(), command: "test"), tracks: [ImportedTrack(id: UUID(), sourceURL: root.appendingPathComponent("Song.flac"), libraryRef: nil, status: .imported)], exitSummary: "Imported")
  }

  private static func makeModel(
    fixture: Fixture,
    calls: CallCounter,
    hasKey: Bool,
    clock: TestClock<Duration> = TestClock(),
    writes: WriteCounter = WriteCounter(),
    trash: TrashCounter = TrashCounter(),
    trashFails: Bool = false,
    normalizerFails: Bool = false,
    isDirectory: @escaping @Sendable (URL) -> Bool = { url in
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
  ) -> LiveShowModel {
    let result = normalizationResult()
    return withDependencies {
      $0.fileSystemClient.isDirectory = isDirectory
      $0.fileSystemClient.scanShowFolder = { _ in fixture.folder }
      $0.fileOperationClient.fileExists = { url in FileManager.default.fileExists(atPath: url.path) }
      $0.fileOperationClient.createDirectory = { url in
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      }
      $0.fileOperationClient.writeData = { data, url in
        await writes.record()
        try data.write(to: url)
      }
      $0.fileOperationClient.trashItem = { url in
        await trash.record(url)
        if trashFails { throw TrashFailure.failed }
      }
      $0.apiKeyStore = .testValue
      $0.uuid = .incrementing
      if hasKey { $0.apiKeyStore.setKey("sk-ant-test", for: .anthropic) }
      $0.continuousClock = clock
      $0.setlistNormalizer.normalize = { _ in
        await calls.record()
        if normalizerFails { throw TestNormalizationError.failed }
        return result
      }
    } operation: {
      LiveShowModel()
    }
  }

  private static func normalizationResult() -> SetlistNormalizationResult {
    let normalized = NormalizedDraft(
      tags: NormalizedTags(artist: "Artist", albumArtist: "Artist"),
      tracks: [NormalizedTrack(title: "Normalized song")],
      sourceEvidence: "",
      confidence: .high,
      dropped: []
    )
    return SetlistNormalizationResult(
      draft: SetlistDraft(
        tags: ShowTags(artist: .value("Artist"), albumArtist: .value("Artist")),
        tracks: [SetlistTrack(id: UUID(), title: "Normalized song")]
      ),
      normalized: normalized,
      issues: [],
      removedHashLines: []
    )
  }

  private static func scan(_ model: LiveShowModel, at url: URL) async {
    let id = UUID()
    await withDependencies {
      $0.uuid = UUIDGenerator { id }
    } operation: {
      await model.scanShowFolder(at: url)
    }
  }
}

private struct Fixture {
  let root: URL
  let folder: ScannedShowFolder

  init(text: String, additionalTexts: [String] = [], audioNames: [String] = [], rootName: String = "live-show") throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("\(rootName)-\(UUID())", isDirectory: true)
    self.root = root
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let setlist = root.appendingPathComponent("notes.txt")
    try Data(text.utf8).write(to: setlist)
    let additionalCandidates = try additionalTexts.enumerated().map { index, text in
      let url = root.appendingPathComponent("notes-\(index + 2).txt")
      try Data(text.utf8).write(to: url)
      return url
    }
    let audio = audioNames.map { name in
      ScannedAudioFile(
        id: UUID(),
        url: root.appendingPathComponent(name),
        format: .flac,
        sortKey: name
      )
    }
    folder = ScannedShowFolder(
      root: root,
      audioFiles: audio,
      setlistCandidates: [setlist] + additionalCandidates,
      coverCandidates: []
    )
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor CallCounter {
  private(set) var count = 0
  func record() { count += 1 }
}

private actor WriteCounter {
  private(set) var count = 0
  func record() { count += 1 }
}

private actor TrashCounter {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}

private enum TrashFailure: Error, LocalizedError {
  case failed
  var errorDescription: String? { "Trash failed" }
}

private enum TestNormalizationError: Error {
  case failed
}
