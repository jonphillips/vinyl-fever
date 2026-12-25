import Dependencies
import Clocks
import Foundation
import Testing
import VinylFeverCore

@testable import VinylFever

@MainActor
@Suite
struct LiveShowPipelineTests {
  @Test
  func importRunsAllStagesInOrder() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let recorder = PipelineRecorder()
    let model = makeModel(fixture: fixture)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
    }) {
      await model.importToMusic()
    }
    #expect(await recorder.events == ["apply", "convert", "verify", "import", "read"])
  }

  @Test
  func conversionFailureRetryResumesAtConversion() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let recorder = PipelineRecorder(failFirstConversion: true)
    let model = makeModel(fixture: fixture)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
    }) {
      await model.importToMusic()
      #expect(model.phase == .stopped(at: .convert))
      #expect(await recorder.events == ["apply", "convert"])
      await model.tryAgain()
    }
    #expect(await recorder.events == ["apply", "convert", "convert", "verify", "import", "read"])
  }

  @Test
  func conversionThatReportsFailedFilesStopsAtConvertWithItsSummary() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    var client = executors(recorder: PipelineRecorder())
    client.convert = { plan, _ in
      ConversionResult(
        run: self.runRecord(root: plan.showRoot, kind: .convert),
        convertedTracks: plan.tracks.map { ConvertedTrack(id: $0.id, sourceURL: $0.workingFile, outputURL: $0.outputFile, status: .failed, note: "afconvert failed") },
        exitSummary: "1 file failed"
      )
    }
    await withDependencies({ $0.liveShowExecutorClient = client }) {
      await model.buildFilesOnly()
    }
    #expect(model.phase == .stopped(at: .convert))
    guard case let .stopped(_, message, _, _) = model.importRun else {
      Issue.record("Expected a stopped run")
      return
    }
    #expect(message == "1 file failed")
    #expect(model.stepState(.build) == .succeeded)
    #expect(model.stepState(.convert) == .failed)
    #expect(model.stepState(.verify) == .notStarted)
  }

  /// The files are already in Music's import folder when the confirming read times out.
  /// "Try Again" must repeat the read, not copy every file into Music a second time.
  @Test
  func tryAgainAfterAFailedMusicReadDoesNotImportTheShowTwice() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    struct MusicTimedOut: Error {}
    let copies = LockedValue(0)
    let model = makeModel(fixture: fixture)
    var client = executors(recorder: PipelineRecorder())
    // The app's real importer. Music is slow, so its best-effort duplicate check fails too.
    client.importToLibrary = { plan, folder in
      try await LibraryImportExecutor().importToLibrary(plan, watchFolder: folder)
    }
    client.readMusicLibrary = { _ in throw MusicTimedOut() }
    let run = runRecord(root: fixture.root, kind: .importLibrary)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = client
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
      dependencies.musicAppClient.readAlbumTracks = { _ in throw MusicTimedOut() }
      dependencies.musicAppClient.importViaWatchFolder = { urls, _ in copies.withValue { $0 += urls.count } }
      dependencies.runLogClient.open = { _ in run }
      dependencies.runLogClient.appendFileOutcome = { request in
        RunFileOutcome(id: UUID(), runID: run.id, sourcePath: request.sourcePath, producedPath: request.producedPath, status: request.status, note: request.note)
      }
      dependencies.runLogClient.close = { _ in run }
    }) {
      await model.importToMusic()
      #expect(model.phase == .stopped(at: .confirmInMusic))
      #expect(model.stepState(.addToMusic) == .succeeded)
      #expect(copies.value == 1)
      await model.perform(.tryAgain)
    }
    #expect(copies.value == 1, "The show was copied into Music's import folder \(copies.value) times")
  }

  @Test
  func filesOnlyRetryDoesNotImportOrReadMusic() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let recorder = PipelineRecorder(failFirstConversion: true)
    let model = makeModel(fixture: fixture)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
    }) {
      await model.buildFilesOnly()
      #expect(model.phase == .stopped(at: .convert))
      await model.tryAgain()
    }
    #expect(model.phase == .filesReady)
    #expect(model.primaryAction.title == "Import to Music…")
    #expect(await recorder.events == ["apply", "convert", "convert", "verify"])
    if case .filesReady = model.importRun {
    } else {
      Issue.record("Files-only retry should leave only verified files ready")
    }
  }

  @Test
  func titleEditAfterFilesReadyStartsTheNextImportAtBuild() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let recorder = PipelineRecorder()
    let model = makeModel(fixture: fixture)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
    }) {
      await model.buildFilesOnly()
      #expect(model.phase == .filesReady)
      guard let track = model.setlistDraft?.tracks.first else { Issue.record("Expected a track"); return }
      model.setTrackTitle("Edited title", id: track.id)
      #expect(model.phase == .review)
      #expect(model.importRun == .idle)
      await model.importToMusic()
    }
    #expect(await recorder.events == ["apply", "convert", "verify", "apply", "convert", "verify", "import", "read"])
  }

  @Test
  func buildFilesOnlyClearsOldOutputsAndPreservesSavedReview() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let working = fixture.root.appendingPathComponent("Working", isDirectory: true)
    let output = fixture.root.appendingPathComponent("Output", isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let savedReview = working.appendingPathComponent("setlist.txt")
    let oldWorkingFile = working.appendingPathComponent("old.flac")
    let oldOutputFile = output.appendingPathComponent("old.m4a")
    try Data("saved".utf8).write(to: savedReview)
    try Data("old".utf8).write(to: oldWorkingFile)
    try Data("old".utf8).write(to: oldOutputFile)
    let model = makeModel(fixture: fixture)
    let recorder = PipelineRecorder()
    await withDependencies({ dependencies in
      dependencies.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path) }
      dependencies.fileOperationClient.directoryFiles = { try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
      dependencies.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
    }) {
      await model.buildFilesOnly()
    }
    #expect(FileManager.default.fileExists(atPath: savedReview.path))
    #expect(!FileManager.default.fileExists(atPath: oldWorkingFile.path))
    #expect(!FileManager.default.fileExists(atPath: oldOutputFile.path))
    #expect(await recorder.events == ["apply", "convert", "verify"])
  }

  @Test
  func importClearsTheEarlierRunBeforeApplyAndKeepsTheSavedReview() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let working = fixture.root.appendingPathComponent("Working", isDirectory: true)
    let output = fixture.root.appendingPathComponent("Output", isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let savedReview = working.appendingPathComponent("setlist.txt")
    let oldWorkingFile = working.appendingPathComponent("old.flac")
    let oldOutputFile = output.appendingPathComponent("old.m4a")
    try Data("saved".utf8).write(to: savedReview)
    try Data("old".utf8).write(to: oldWorkingFile)
    try Data("old".utf8).write(to: oldOutputFile)
    let model = makeModel(fixture: fixture)
    let recorder = PipelineRecorder()
    var client = executors(recorder: recorder)
    let recordedApply = client.apply
    client.apply = { plan, paths in
      let sawOldFiles = FileManager.default.fileExists(atPath: oldWorkingFile.path)
        || FileManager.default.fileExists(atPath: oldOutputFile.path)
      let keptReview = FileManager.default.fileExists(atPath: savedReview.path)
      await recorder.record("before apply: old files \(sawOldFiles ? "present" : "gone"), review \(keptReview ? "kept" : "gone")")
      return try await recordedApply(plan, paths)
    }
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = client
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
    }) {
      await model.importToMusic()
    }
    #expect(await recorder.events == [
      "before apply: old files gone, review kept", "apply", "convert", "verify", "import", "read",
    ])
    #expect(FileManager.default.fileExists(atPath: savedReview.path))
  }

  @Test
  func copyTextUsesDraftOrderAndPadsTrackNumbers() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    let tracks = (1...12).map { SetlistTrack(id: UUID(), title: "Song \($0)") }
    model.setlistDraft = SetlistDraft(tracks: tracks)
    #expect(model.copyText(for: [tracks[9].id, tracks[1].id]) == "02. Song 2\n10. Song 10")
  }

  @Test
  func reviewPrimaryActionNamesMissingConversionToolAndBuildFilesOnlyIsDisabled() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    model.toolStatuses = AudioTool.allCases.map { tool in
      ToolStatus(tool: tool, resolvedPath: tool == .ffmpeg ? nil : "/usr/bin/\(tool.rawValue)", version: "1", source: .userOverride)
    }
    #expect(model.primaryAction.reason?.contains("ffmpeg") == true)
    #expect(model.statusTitle.contains("1 problems"))
    #expect(model.buildFilesAction.enabled == false)
  }

  @Test
  func buildFilesActionIsAvailableOnlyForReviewAndFilesReady() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    #expect(model.buildFilesAction.enabled)
    let plan = makeApplyPlan(fixture)
    model.importRun = .stopped(.confirmInMusic, "read failed", plan, .none)
    #expect(!model.buildFilesAction.enabled)
    model.resetPlanRun()
    let recorder = PipelineRecorder()
    await withDependencies({ $0.liveShowExecutorClient = executors(recorder: recorder) }) {
      await model.buildFilesOnly()
    }
    #expect(model.phase == .filesReady)
    #expect(model.buildFilesAction.enabled)
  }

  @Test
  func partialMusicResolutionOffersAnotherCheck() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    seedVerifiedFiles(model, fixture: fixture)
    model.importRun = .inMusic(
      makeApplyPlan(fixture), successfulApply(root: fixture.root), successfulConversion(root: fixture.root),
      successfulVerification(root: fixture.root), importResult(root: fixture.root),
      LibraryResolutionResult(albumTitle: "Album", libraryTracks: [], trackResolutions: [
        LibraryTrackResolution(id: UUID(), producedFile: fixture.root.appendingPathComponent("Song.m4a"), expectedAlbum: "Album", expectedTitle: "Song", expectedTrackNumber: 1, libraryRef: nil),
      ])
    )
    #expect(model.phase == .inMusicPartial)
    #expect(model.primaryAction == LiveShowPrimaryAction(title: "Check Music Again", enabled: true, command: .checkMusicAgain))
  }

  @Test
  func failedConversionChecklistShowsFailureAndLaterStepsNotStarted() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    model.importRun = .stopped(.convert, "convert failed", makeApplyPlan(fixture), .applied(successfulApply(root: fixture.root)))
    #expect(model.stepState(.build) == .succeeded)
    #expect(model.stepState(.convert) == .failed)
    #expect(model.stepState(.verify) == .notStarted)
    #expect(model.stepState(.addToMusic) == .notStarted)
  }

  @Test
  func checkMusicAgainRunsOnlyLibraryRead() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let recorder = PipelineRecorder()
    let model = makeModel(fixture: fixture)
    await withDependencies({ dependencies in
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
      dependencies.musicAppClient.requestAutomationPermission = { .authorized }
    }) {
      await model.buildFilesOnly()
      await model.checkMusicAgain()
    }
    #expect(await recorder.events == ["apply", "convert", "verify", "read"])
  }

  @Test
  func openingAnotherFolderWhileApplyIsSuspendedLeavesTheActiveRunUntouched() async throws {
    let first = try Fixture()
    let second = try Fixture()
    defer { first.remove(); second.remove() }
    let latch = ApplyLatch()
    let model = makeModel(fixture: first)
    var client = executors(recorder: PipelineRecorder())
    client.apply = { plan, _ in
      await latch.pause()
      return ApplyResult(run: self.runRecord(root: plan.showRoot, kind: .apply), appliedTracks: [], exitSummary: "Built")
    }

    await withDependencies({ $0.liveShowExecutorClient = client }) {
      let task = Task { await model.applyShowPlan(model.currentShowPlan!, coverURL: nil) }
      await latch.waitUntilStarted()
      await model.scanShowFolder(at: second.root)
      #expect(model.scannedShowFolder?.root == first.root)
      if case let .running(step, plan, _) = model.importRun {
        #expect(step == .build)
        #expect(plan.showRoot == first.root)
      } else {
        Issue.record("The original apply run should remain active")
      }
      await latch.release()
      await task.value
    }
  }

  @Test
  func commandEnablementAndPrimaryMenuAgreementFollowThePhaseTable() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    let plan = makeApplyPlan(fixture)
    let apply = successfulApply(root: fixture.root)
    let conversion = successfulConversion(root: fixture.root)
    let verification = successfulVerification(root: fixture.root)
    let importResult = ImportResult(run: runRecord(root: fixture.root, kind: .importLibrary), tracks: [ImportedTrack(id: UUID(), sourceURL: fixture.root.appendingPathComponent("Song.flac"), libraryRef: nil, status: .imported)], exitSummary: "Imported")
    let resolved = LibraryResolutionResult(albumTitle: "Album", libraryTracks: [ImportedTrackRef(id: "track")], trackResolutions: [LibraryTrackResolution(id: UUID(), producedFile: fixture.root.appendingPathComponent("Song.m4a"), expectedAlbum: "Album", expectedTitle: "Song", expectedTrackNumber: 1, libraryRef: ImportedTrackRef(id: "track"))])
    let partial = LibraryResolutionResult(albumTitle: "Album", libraryTracks: [], trackResolutions: [LibraryTrackResolution(id: UUID(), producedFile: fixture.root.appendingPathComponent("Song.m4a"), expectedAlbum: "Album", expectedTitle: "Song", expectedTrackNumber: 1, libraryRef: nil)])

    model.scannedShowFolder = nil
    #expect(model.phase == .noShow)
    for command in [
      LiveShowCommand.importToMusic, .buildFilesOnly, .tryAgain, .checkMusicAgain,
      .readSetlistAgain, .useFilenamesAsTitles, .showInFinder, .cleanUpAndClose, .closeShow,
    ] {
      #expect(!model.isEnabled(command))
    }
    model.scannedShowFolder = fixture.folder
    model.setlistNormalizationState = .running
    #expect(model.phase == .reading)
    #expect(!model.isEnabled(.importToMusic))
    #expect(!model.isEnabled(.buildFilesOnly))
    model.setlistNormalizationState = .idle

    let phases: [(LiveShowPhase, ImportRun)] = [
      (.review, .idle),
      (.applying, .running(.build, plan, .none)),
      (.converting, .running(.convert, plan, .applied(apply))),
      (.verifying, .running(.verify, plan, .converted(apply, conversion))),
      (.importing, .running(.addToMusic, plan, .verified(apply, conversion, verification))),
      (.readingMusic, .running(.confirmInMusic, plan, .imported(apply, conversion, verification, importResult))),
      (.stopped(at: .convert), .stopped(.convert, "failed", plan, .applied(apply))),
      (.filesReady, .filesReady(plan, apply, conversion, verification)),
      (.imported, .inMusic(plan, apply, conversion, verification, importResult, nil)),
      (.inMusicPartial, .inMusic(plan, apply, conversion, verification, importResult, partial)),
      (.inMusic, .inMusic(plan, apply, conversion, verification, importResult, resolved)),
    ]

    for (phase, run) in phases {
      model.importRun = run
      #expect(model.phase == phase)
      if let command = model.primaryAction.command {
        #expect(model.isEnabled(command) == model.primaryAction.enabled)
      }
      if phase == .applying || phase == .converting || phase == .verifying || phase == .importing || phase == .readingMusic {
        #expect(!model.isEnabled(.importToMusic))
        #expect(!model.isEnabled(.buildFilesOnly))
        #expect(!model.isEnabled(.closeShow))
      }
    }
  }

  @Test
  func menuCommandsOpenTheirModelDestinationsWithoutTheView() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    await model.perform(.importToMusic)
    #expect(model.destination == .import)
    model.destination = nil
    model.importRun = .inMusic(makeApplyPlan(fixture), successfulApply(root: fixture.root), successfulConversion(root: fixture.root), successfulVerification(root: fixture.root), importResult(root: fixture.root), LibraryResolutionResult(albumTitle: "Album", libraryTracks: [ImportedTrackRef(id: "track")], trackResolutions: [LibraryTrackResolution(id: UUID(), producedFile: fixture.root.appendingPathComponent("Song.m4a"), expectedAlbum: "Album", expectedTitle: "Song", expectedTrackNumber: 1, libraryRef: ImportedTrackRef(id: "track"))]))
    await model.perform(.cleanUpAndClose)
    #expect(model.destination == .cleanUp)
  }

  @Test
  func confirmationMessagesMatchReviewAndFilesReadyStates() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let model = makeModel(fixture: fixture)
    let working = fixture.root.appendingPathComponent("Working", isDirectory: true)
    let output = fixture.root.appendingPathComponent("Output", isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try Data("saved".utf8).write(to: working.appendingPathComponent("setlist.txt"))
    await model.prepareImportConfirmation()
    #expect(!model.importConfirmationMessage.contains("Existing run files"))

    try Data("old".utf8).write(to: working.appendingPathComponent("old.flac"))
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    await model.prepareImportConfirmation()
    #expect(model.importConfirmationMessage.contains("Existing run files will be replaced"))
    #expect(model.importConfirmationMessage.contains("Working/setlist.txt is kept"))

    let recorder = PipelineRecorder()
    await withDependencies({ dependencies in
      dependencies.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path) }
      dependencies.fileOperationClient.directoryFiles = { try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
      dependencies.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
      dependencies.liveShowExecutorClient = executors(recorder: recorder)
    }) {
      await model.buildFilesOnly()
      await model.prepareImportConfirmation()
    }
    #expect(model.phase == .filesReady)
    #expect(model.importConfirmationMessage == "Adds the 1 verified files in Output to Music.")
  }

  @Test
  func cleanupAndCloseDeletesProducedFoldersAndClearsShow() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let working = fixture.root.appendingPathComponent("Working", isDirectory: true)
    let output = fixture.root.appendingPathComponent("Output", isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try Data().write(to: working.appendingPathComponent("made.flac"))
    try Data().write(to: output.appendingPathComponent("made.m4a"))
    let model = makeModel(fixture: fixture)
    seedVerifiedFiles(model, fixture: fixture)
    model.importRun = .inMusic(makeApplyPlan(fixture), successfulApply(root: fixture.root), successfulConversion(root: fixture.root), successfulVerification(root: fixture.root), importResult(root: fixture.root), LibraryResolutionResult(
      albumTitle: "Album",
      libraryTracks: [ImportedTrackRef(id: "music-track")],
      trackResolutions: [LibraryTrackResolution(
        id: UUID(), producedFile: output.appendingPathComponent("made.m4a"), expectedAlbum: "Album",
        expectedTitle: "Song", expectedTrackNumber: 1, libraryRef: ImportedTrackRef(id: "music-track")
      )]
    ))
    await withDependencies({ dependencies in
      dependencies.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
    }) {
      await model.cleanUpAndClose()
    }
    #expect(!FileManager.default.fileExists(atPath: working.path))
    #expect(!FileManager.default.fileExists(atPath: output.path))
    #expect(model.scannedShowFolder == nil)
    #expect(model.phase == .noShow)
  }

  private func executors(recorder: PipelineRecorder) -> LiveShowExecutorClient {
    var client = LiveShowExecutorClient.testValue
    client.apply = { plan, _ in
      await recorder.record("apply")
      return ApplyResult(
        run: runRecord(root: plan.showRoot, kind: .apply),
        appliedTracks: plan.tracks.map { AppliedTrack(id: $0.id, sourceURL: $0.sourceFile.url, workingURL: $0.workingFile, status: .created, note: "") },
        exitSummary: "Built"
      )
    }
    client.convert = { plan, _ in
      let shouldFail = await recorder.recordConversion()
      if shouldFail { throw PipelineFailure.convert }
      return ConversionResult(
        run: runRecord(root: plan.showRoot, kind: .convert),
        convertedTracks: plan.tracks.map { ConvertedTrack(id: $0.id, sourceURL: $0.workingFile, outputURL: $0.outputFile, status: .created, note: "") },
        exitSummary: "Converted"
      )
    }
    client.verify = { plan, _ in
      await recorder.record("verify")
      let files = plan.tracks.map { VerificationFileResult(id: $0.id, url: $0.verificationFile, status: .read, note: "", actualTags: nil, mismatches: []) }
      return VerificationResult(run: runRecord(root: plan.showRoot, kind: .verify), expectedFileCount: files.count, actualFileCount: files.count, files: files, exitSummary: "Verified")
    }
    client.musicWatchFolder = { URL(filePath: "/tmp") }
    client.importToLibrary = { plan, _ in
      await recorder.record("import")
      return ImportResult(run: runRecord(root: plan.showRoot, kind: .importLibrary), tracks: plan.tracks.map { ImportedTrack(id: $0.id, sourceURL: $0.outputFile, libraryRef: nil, status: .imported) }, exitSummary: "Imported")
    }
    client.readMusicLibrary = { _ in
      await recorder.record("read")
      return []
    }
    return client
  }

  nonisolated private func runRecord(root: URL, kind: RunRecord.Kind) -> RunRecord {
    RunRecord(id: UUID(), showRootPath: root.path, kind: kind, startedAt: Date(), finishedAt: Date(), command: "test")
  }

  private func makeApplyPlan(_ fixture: Fixture) -> ApplyPlan {
    ApplyPlan(showPlan: modelPlan(fixture), showRoot: fixture.root)
  }

  private func modelPlan(_ fixture: Fixture) -> ShowPlan {
    ShowPlan(folder: fixture.folder, setlist: SetlistDraft(tags: ShowTags(artist: .value("Artist"), album: .value("Album")), tracks: [SetlistTrack(id: fixture.folder.audioFiles[0].id, title: "Song")]), metadata: ShowMetadata(tags: ShowTags(artist: .value("Artist"), album: .value("Album"))))
  }

  private func successfulApply(root: URL) -> ApplyResult {
    ApplyResult(run: runRecord(root: root, kind: .apply), appliedTracks: [], exitSummary: "Built")
  }

  private func successfulConversion(root: URL) -> ConversionResult {
    ConversionResult(run: runRecord(root: root, kind: .convert), convertedTracks: [], exitSummary: "Converted")
  }

  private func successfulVerification(root: URL) -> VerificationResult {
    VerificationResult(run: runRecord(root: root, kind: .verify), expectedFileCount: 0, actualFileCount: 0, files: [], exitSummary: "Verified")
  }

  private func importResult(root: URL) -> ImportResult {
    ImportResult(
      run: runRecord(root: root, kind: .importLibrary),
      tracks: [ImportedTrack(id: UUID(), sourceURL: root.appendingPathComponent("Song.flac"), libraryRef: ImportedTrackRef(id: "track"), status: .imported)],
      exitSummary: "Imported"
    )
  }

  private func seedVerifiedFiles(_ model: LiveShowModel, fixture: Fixture) {
    let plan = makeApplyPlan(fixture)
    model.importRun = .filesReady(plan, successfulApply(root: fixture.root), successfulConversion(root: fixture.root), successfulVerification(root: fixture.root))
  }
}

private enum PipelineFailure: Error { case convert }

private actor PipelineRecorder {
  private(set) var events: [String] = []
  private var failFirstConversion: Bool

  init(failFirstConversion: Bool = false) { self.failFirstConversion = failFirstConversion }

  func record(_ event: String) { events.append(event) }

  func recordConversion() -> Bool {
    events.append("convert")
    if failFirstConversion {
      failFirstConversion = false
      return true
    }
    return false
  }
}

private actor ApplyLatch {
  private var started = false
  private var startWaiter: CheckedContinuation<Void, Never>?
  private var releaseWaiter: CheckedContinuation<Void, Never>?

  func pause() async {
    started = true
    startWaiter?.resume()
    startWaiter = nil
    await withCheckedContinuation { releaseWaiter = $0 }
  }

  func waitUntilStarted() async {
    if started { return }
    await withCheckedContinuation { startWaiter = $0 }
  }

  func release() {
    releaseWaiter?.resume()
    releaseWaiter = nil
  }
}

private struct Fixture {
  let root: URL
  let folder: ScannedShowFolder

  init() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent("live-show-pipeline-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let audio = ScannedAudioFile(id: UUID(), url: root.appendingPathComponent("01 Song.flac"), format: .flac, sortKey: "01")
    folder = ScannedShowFolder(root: root, audioFiles: [audio], setlistCandidates: [], coverCandidates: [])
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

extension LiveShowPipelineTests {
  private func makeModel(fixture: Fixture) -> LiveShowModel {
    let model = withDependencies {
      $0.fileSystemClient.scanShowFolder = { _ in fixture.folder }
      $0.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path) }
      $0.fileOperationClient.directoryFiles = { try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
      $0.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
      $0.fileOperationClient.createDirectory = { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) }
      $0.continuousClock = TestClock()
    } operation: {
      LiveShowModel()
    }
    model.scannedShowFolder = fixture.folder
    model.setlistDraft = SetlistDraft(tags: ShowTags(artist: .value("Artist"), album: .value("Album")), tracks: [SetlistTrack(id: UUID(), title: "Song")])
    model.toolStatuses = AudioTool.allCases.map { ToolStatus(tool: $0, resolvedPath: "/usr/bin/\($0.rawValue)", version: "1", source: .userOverride) }
    model.hasResolvedToolStatuses = true
    return model
  }
}
