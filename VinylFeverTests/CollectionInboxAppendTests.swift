import Dependencies
import Foundation
import SQLiteData
import Testing
import VinylFeverCore

@testable import VinylFever

/// M10 · S1 wiring: dropping loose songs onto a compilation album stages them into the
/// app-owned Inbox and drives the existing append rail, and a certified append drains that
/// album's staged copies while a folder-picked append never does.
@MainActor
@Suite
struct CollectionInboxAppendTests {
  /// A dropped file is copied into the album's Inbox (original preserved) and the append rail
  /// is pointed at the Inbox folder — i.e. `stageDroppedFilesForAppend` reaches
  /// `buildCompilationAppendPlan` with the staging directory as its source folder.
  @Test
  func stagingADropPointsTheAppendRailAtTheInboxFolder() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inboxRoot = temp.appendingPathComponent("Inbox", isDirectory: true)

    let source = temp.appendingPathComponent("one-hit-wonder.m4a")
    try Data("audio".utf8).write(to: source)

    let album = Self.album()
    let model = withDependencies {
      $0.collectionInboxClient = .live(root: inboxRoot)
      // Keep the plan build cheap and device-free: no files scanned means no metadata read.
      $0.fileSystemClient.scanAudioFolder = { _ in [] }
    } operation: {
      AppModel()
    }

    await model.stageDroppedFilesForAppend(entry: album, files: [source])

    let expectedInbox = inboxRoot.appendingPathComponent(album.id.uuidString, isDirectory: true)
    #expect(model.compilationAppendFolder?.standardizedFileURL == expectedInbox.standardizedFileURL)
    #expect(model.compilationAppendAlbumID == album.id)
    // The original is untouched and a copy now lives in the Inbox.
    #expect(FileManager.default.fileExists(atPath: source.path(percentEncoded: false)))
    #expect(
      FileManager.default.fileExists(
        atPath: expectedInbox.appendingPathComponent("one-hit-wonder.m4a").path(
          percentEncoded: false)
      )
    )
  }

  /// The certify-success cleanup drains the album's Inbox when the append was sourced from that
  /// album's staging folder.
  @Test
  func certifiedInboxAppendDrainsThatAlbum() async {
    let drained = DrainRecorder()
    let inboxRoot = URL(filePath: "/tmp/vinyl-fever-inbox-test", directoryHint: .isDirectory)
    let album = Self.album()

    let model = withDependencies {
      $0.collectionInboxClient.stagingDirectory = { id in
        inboxRoot.appendingPathComponent(id.uuidString, isDirectory: true)
      }
      $0.collectionInboxClient.remove = { _, _ in }
      $0.collectionInboxClient.contents = { _ in [] }
      $0.collectionInboxClient.drain = { drained.record($0) }
      $0.collectionInboxClient.summary = { [] }
    } operation: {
      AppModel()
    }

    let plan = CompilationApplyPlan(
      entry: album,
      sourceRoot: inboxRoot.appendingPathComponent(album.id.uuidString, isDirectory: true),
      tracks: []
    )
    await model.drainInboxIfStaged(plan: plan)

    #expect(drained.ids == [album.id])
  }

  /// A folder-picked append (source is the user's own folder, not the Inbox) never drains.
  @Test
  func folderPickedAppendNeverDrains() async {
    let drained = DrainRecorder()
    let inboxRoot = URL(filePath: "/tmp/vinyl-fever-inbox-test", directoryHint: .isDirectory)
    let album = Self.album()

    let model = withDependencies {
      $0.collectionInboxClient.stagingDirectory = { id in
        inboxRoot.appendingPathComponent(id.uuidString, isDirectory: true)
      }
      $0.collectionInboxClient.drain = { drained.record($0) }
    } operation: {
      AppModel()
    }

    let plan = CompilationApplyPlan(
      entry: album,
      sourceRoot: URL(filePath: "/Users/jon/Downloads/loose-songs", directoryHint: .isDirectory),
      tracks: []
    )
    await model.drainInboxIfStaged(plan: plan)

    #expect(drained.ids.isEmpty)
  }

  /// Confirming an Append Preview must run the already-reviewed plan. Rebuilding here used to
  /// synchronously scan and re-read every staged file before exposing any progress, so the action
  /// could look inert (or stall) even though the preview was ready.
  @Test
  func applyingPreviewDoesNotRebuildIt() async {
    let album = Self.album()
    let sourceFolder = URL(filePath: "/tmp/append-preview")
    let scanRecorder = FolderScanRecorder()
    let run = RunRecord(
      id: UUID(3),
      showRootPath: sourceFolder.path(percentEncoded: false),
      kind: .apply,
      startedAt: .distantPast,
      command: "apply"
    )
    let model = withDependencies {
      $0.fileSystemClient.scanAudioFolder = { folder in
        scanRecorder.record(folder)
        struct UnexpectedRebuild: Error {}
        throw UnexpectedRebuild()
      }
      $0.runLogClient.open = { _ in run }
      $0.runLogClient.close = { request in
        var closed = run
        closed.finishedAt = .distantPast
        closed.exitSummary = request.exitSummary
        return closed
      }
      $0.musicAppClient.requestAutomationPermission = { .denied }
    } operation: {
      AppModel()
    }
    model.compilationAppendFolder = sourceFolder
    model.compilationAppendAlbumID = album.id
    model.compilationApplyPlan = CompilationApplyPlan(
      entry: album,
      sourceRoot: sourceFolder,
      tracks: []
    )

    await withDependencies {
      $0.runLogClient.open = { _ in run }
      $0.runLogClient.close = { request in
        var closed = run
        closed.finishedAt = .distantPast
        closed.exitSummary = request.exitSummary
        return closed
      }
      $0.fileOperationClient.createDirectory = { _ in }
      $0.musicAppClient.requestAutomationPermission = { .denied }
    } operation: {
      await model.applyCurrentCompilationAppend(entry: album)
    }

    #expect(scanRecorder.folders.isEmpty)
    #expect(model.compilationImportState == .permission(.denied))
  }

  /// A staged drop shows up in `inboxSummary` with the right count once refreshed.
  @Test
  func stagingADropIsReflectedInInboxSummary() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inboxRoot = temp.appendingPathComponent("Inbox", isDirectory: true)

    let source = temp.appendingPathComponent("one-hit-wonder.m4a")
    try Data("audio".utf8).write(to: source)

    let album = Self.album()
    let model = withDependencies {
      $0.collectionInboxClient = .live(root: inboxRoot)
      $0.fileSystemClient.scanAudioFolder = { _ in [] }
    } operation: {
      AppModel()
    }

    await model.stageDroppedFilesForAppend(entry: album, files: [source])

    #expect(model.inboxSummary == [InboxAlbumSummary(albumID: album.id, fileCount: 1)])
    #expect(
      model.inboxFilesByAlbumID[album.id] == [
        inboxRoot.appendingPathComponent(album.id.uuidString, isDirectory: true)
          .appendingPathComponent("one-hit-wonder.m4a")
          .standardizedFileURL
      ]
    )
  }

  /// Resuming a staged queue removes stale derived Working and Output copies before rebuilding
  /// the Inbox preview. The source copies remain intact, so a fresh append does not trip
  /// destination conflicts or mistake prior outputs for new source tracks.
  @Test
  func resumingInboxRebuildsFromStagedFilesAndClearsDerivedFolders() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inbox = CollectionInboxClient.live(
      root: temp.appendingPathComponent("Inbox", isDirectory: true))
    let album = Self.album()
    let staging = try inbox.stagingDirectory(album.id)
    let stagedFile = staging.appendingPathComponent("queued.mp3")
    try Data("source".utf8).write(to: stagedFile)
    let working = staging.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try Data("derived".utf8).write(to: working.appendingPathComponent("queued.mp3"))
    let output = staging.appendingPathComponent(
      ConversionPlan.outputDirectoryName, isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try Data("derived".utf8).write(to: output.appendingPathComponent("queued.mp3"))

    let model = await withDependencies {
      $0.collectionInboxClient = inbox
      $0.fileSystemClient.scanAudioFolder = { root in
        try FileSystemClient.liveValue.scanAudioFolder(root: root)
      }
      $0.audioMetadataClient.read = { _ in AudioTags(title: "Queued Song", hasAudioStream: true) }
      $0.fileOperationClient.removeItem = { url in
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
          return
        }
        try FileManager.default.removeItem(at: url)
      }
      $0.uuid = .incrementing
    } operation: {
      let model = AppModel()
      await model.resumeInboxAppend(entry: album)
      return model
    }

    #expect(model.compilationAppendFolder?.standardizedFileURL == staging.standardizedFileURL)
    #expect(model.compilationAppendAlbumID == album.id)
    #expect(
      model.compilationApplyPlan?.tracks.map(\.sourceFile.url) == [stagedFile.standardizedFileURL])
    #expect(FileManager.default.fileExists(atPath: stagedFile.path(percentEncoded: false)))
    #expect(!FileManager.default.fileExists(atPath: working.path(percentEncoded: false)))
    #expect(!FileManager.default.fileExists(atPath: output.path(percentEncoded: false)))
  }

  /// A manual Clear (drain without appending) zeroes that album out of the summary.
  @Test
  func clearInboxQueueZeroesTheSummary() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inboxRoot = temp.appendingPathComponent("Inbox", isDirectory: true)

    let source = temp.appendingPathComponent("one-hit-wonder.m4a")
    try Data("audio".utf8).write(to: source)

    let album = Self.album()
    let model = withDependencies {
      $0.collectionInboxClient = .live(root: inboxRoot)
      $0.fileSystemClient.scanAudioFolder = { _ in [] }
    } operation: {
      AppModel()
    }

    await model.stageDroppedFilesForAppend(entry: album, files: [source])
    #expect(!model.inboxSummary.isEmpty)

    model.clearInboxQueue(albumID: album.id)

    #expect(model.inboxSummary.isEmpty)
    #expect(model.inboxFilesByAlbumID.isEmpty)
  }

  /// A staged album ID with no backing registry entry (a since-deleted album) still surfaces
  /// in `inboxSummary` — the store has no concept of the registry, so orphan detection is the
  /// view's job of resolving the ID, not the model's job of filtering it out.
  @Test
  func refreshInboxSummaryRepresentsAnOrphanedAlbumID() throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inboxRoot = temp.appendingPathComponent("Inbox", isDirectory: true)

    let source = temp.appendingPathComponent("orphan-song.m4a")
    try Data("audio".utf8).write(to: source)

    let orphanedAlbumID = CompilationAlbum.ID(uuidString: "22222222-2222-2222-2222-222222222222")!
    let liveClient = CollectionInboxClient.live(root: inboxRoot)
    _ = try liveClient.stage([source], orphanedAlbumID)

    let model = withDependencies {
      $0.collectionInboxClient = liveClient
    } operation: {
      AppModel()
    }

    model.refreshInboxSummary()

    #expect(model.inboxSummary == [InboxAlbumSummary(albumID: orphanedAlbumID, fileCount: 1)])
    #expect(
      model.inboxFilesByAlbumID[orphanedAlbumID] == [
        inboxRoot.appendingPathComponent(orphanedAlbumID.uuidString, isDirectory: true)
          .appendingPathComponent("orphan-song.m4a")
          .standardizedFileURL
      ]
    )
  }

  /// The repair rail can only replace the app-owned Inbox copy. On success it discards the
  /// derived Working folder and rebuilds the preview, so a retry cannot conflict with files from
  /// the partial append.
  @Test
  func strippingArtworkRepairsTheStagedCopyAndClearsWorking() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let inbox = CollectionInboxClient.live(
      root: temp.appendingPathComponent("Inbox", isDirectory: true))
    let album = Self.album()
    let staging = try inbox.stagingDirectory(album.id)
    let stagedFile = staging.appendingPathComponent("broken-cover.mp3")
    try Data("before".utf8).write(to: stagedFile)
    let working = staging.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
    try Data("derived".utf8).write(to: working.appendingPathComponent("broken-cover.mp3"))

    let file = ScannedAudioFile(
      id: UUID(4),
      url: stagedFile,
      format: .mp3,
      sortKey: stagedFile.lastPathComponent
    )
    let plan = CompilationApplyPlan(
      entry: album,
      sourceRoot: staging,
      tracks: [
        CompilationTrackPlan(
          id: file.id,
          sourceFile: file,
          workingFile: working.appendingPathComponent(file.url.lastPathComponent),
          current: AudioTags(),
          proposed: ProposedTags(),
          artwork: .keepExisting,
          fallbackArtworkURL: nil,
          diffs: []
        )
      ]
    )
    let model = AppModel()
    model.toolStatuses = [
      ToolStatus(tool: .ffmpeg, resolvedPath: "/tools/ffmpeg", version: nil, source: .userOverride)
    ]
    model.compilationAppendFolder = staging
    model.compilationAppendAlbumID = album.id
    model.compilationApplyPlan = plan

    await withDependencies {
      $0.collectionInboxClient = inbox
      $0.fileSystemClient.scanAudioFolder = { _ in [] }
      $0.scriptClient.run = { command in
        let replacement = URL(filePath: try #require(command.arguments.last))
        try Data("after".utf8).write(to: replacement)
        return ScriptResult(
          command: command, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.fileOperationClient.replaceFile = { source, destination in
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: source)
      }
      $0.fileOperationClient.removeItem = { url in
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
          return
        }
        try FileManager.default.removeItem(at: url)
      }
      $0.uuid = .incrementing
    } operation: {
      await model.stripArtworkFromCurrentCompilationAppend(album: album, file: stagedFile)
    }

    #expect(try Data(contentsOf: stagedFile) == Data("after".utf8))
    #expect(!FileManager.default.fileExists(atPath: working.path(percentEncoded: false)))
    #expect(model.compilationArtworkRepairState == .idle)
  }

  /// A song dropped while an earlier append is still waiting for Music must stay queued.
  /// Only files the finished append actually imported may leave the Inbox.
  @Test
  func songDroppedDuringARunningAppendStaysInTheInbox() async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let manager = FileManager.default
    let watchFolder = temp.appendingPathComponent("AutomaticallyAdd", isDirectory: true)
    try manager.createDirectory(at: watchFolder, withIntermediateDirectories: true)
    let first = temp.appendingPathComponent("first.m4a")
    let second = temp.appendingPathComponent("second.m4a")
    try Data("first".utf8).write(to: first)
    try Data("second".utf8).write(to: second)
    let database = try VinylFeverDatabase.open(
      path: temp.appendingPathComponent("test.sqlite").path(percentEncoded: false))
    try await database.write { db in
      try AppSetting.upsert {
        AppSetting.default.withMusicWatchFolderPath(watchFolder.path(percentEncoded: false))
      }.execute(db)
    }

    let album = Self.album()
    // The real store's logic, except that "Trash" is a delete so the test leaves nothing behind.
    var inbox = CollectionInboxClient.live(root: temp.appendingPathComponent("Inbox", isDirectory: true))
    let liveInbox = inbox
    inbox.drain = { id in try FileManager.default.removeItem(at: liveInbox.stagingDirectory(id)) }
    inbox.remove = { files, _ in
      for file in files { try FileManager.default.removeItem(at: file) }
    }
    let run = RunRecord(id: UUID(3), showRootPath: "", kind: .apply, startedAt: .distantPast, command: "")
    let (waiting, waitingContinuation) = AsyncStream.makeStream(of: Void.self)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let droppedIntoMusic = LockedValue<[String]>([])
    struct MusicReadTimedOut: Error {}

    let configure: (inout DependencyValues) -> Void = {
      $0.defaultDatabase = database
      $0.collectionInboxClient = inbox
      $0.fileSystemClient.scanAudioFolder = { try FileSystemClient.liveValue.scanAudioFolder(root: $0) }
      $0.audioMetadataClient.read = { _ in AudioTags(title: "Song", hasAudioStream: true) }
      $0.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
      $0.fileOperationClient.createDirectory = {
        try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
      }
      $0.fileOperationClient.copyFile = { try FileManager.default.copyItem(at: $0, to: $1) }
      $0.fileOperationClient.replaceFile = { _ = try FileManager.default.replaceItemAt($1, withItemAt: $0) }
      $0.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
      $0.scriptClient.run = { command in
        try Data("tagged".utf8).write(to: URL(filePath: try #require(command.arguments.last)))
        return ScriptResult(command: command, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.runLogClient.open = { _ in run }
      $0.runLogClient.appendFileOutcome = { request in
        RunFileOutcome(id: UUID(), runID: run.id, sourcePath: request.sourcePath,
          producedPath: request.producedPath, status: request.status, note: request.note)
      }
      $0.runLogClient.close = { _ in run }
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.importViaWatchFolder = { urls, _ in
        droppedIntoMusic.withValue { $0 += urls.map(\.lastPathComponent) }
      }
      // Empty before the import; afterwards Music is slow to answer the confirming read.
      $0.musicAppClient.readAlbumTracks = { _ in
        guard !droppedIntoMusic.value.isEmpty else { return [] }
        waitingContinuation.yield()
        for await _ in release { break }
        throw AppendTestReadTimeout()
      }
      $0.uuid = UUIDGenerator { UUID() }
    }

    let model = withDependencies(configure) { AppModel() }
    model.toolStatuses = AudioTool.allCases.map {
      ToolStatus(tool: $0, resolvedPath: "/tools/\($0.rawValue)", version: nil, source: .userOverride)
    }
    await withDependencies(configure) {
      await model.stageDroppedFilesForAppend(entry: album, files: [first])
      let append = Task { await model.applyCurrentCompilationAppend(entry: album) }
      for await _ in waiting { break }
      // The drop zone stays active during an append.
      await model.stageDroppedFilesForAppend(entry: album, files: [second])
      releaseContinuation.yield()
      await append.value
    }

    #expect(droppedIntoMusic.value == ["first.m4a"])
    let queued = try inbox.contents(album.id).map(\.lastPathComponent)
    #expect(queued == ["second.m4a"])
    // The finished run's derived copies are gone, so the next append starts clean.
    let staging = try inbox.stagingDirectory(album.id)
    for name in [ApplyPlan.workingDirectoryName, ConversionPlan.outputDirectoryName] {
      #expect(!manager.fileExists(atPath: staging.appendingPathComponent(name).path(percentEncoded: false)))
    }
  }

  /// Tags that couldn't be read are not empty tags. Planning them as empty replaces the file's
  /// real grouping and cover, so the file is left out of the append and named instead.
  @Test
  func unreadableFilesAreLeftOutOfTheAppendAndNamed() async {
    var album = Self.album()
    album.fallbackArtwork = Data([0xFF, 0xD8, 0xFF])
    album.ruleset = CompilationRuleset(groupingTokens: ["Power Pop"])
    let good = ScannedAudioFile(id: UUID(4), url: URL(filePath: "/songs/good.m4a"), format: .m4a, sortKey: "good.m4a")
    let bad = ScannedAudioFile(id: UUID(5), url: URL(filePath: "/songs/bad.m4a"), format: .m4a, sortKey: "bad.m4a")
    struct UnreadableTags: Error {}
    let model = withDependencies {
      $0.fileSystemClient.scanAudioFolder = { _ in [good, bad] }
      $0.audioMetadataClient.read = { request in
        guard request.url == good.url else { throw UnreadableTags() }
        return AudioTags(title: "Good", hasAudioStream: true)
      }
    } operation: { AppModel() }

    await model.buildCompilationAppendPlan(entry: album, sourceFolder: URL(filePath: "/songs"))

    #expect(model.compilationApplyPlan?.tracks.map(\.sourceFile) == [good])
    #expect(model.compilationAppendUnreadableFiles == [bad])
  }

  /// Bug hunt: a song dropped while an earlier append is still waiting for Music must stay
  /// queued. Only files the finished append actually imported may leave the Inbox.
  @Test(arguments: [(fail: false, selectAnother: false), (true, false), (false, true)])
  func songDroppedDuringARunningAppendIsNotTrashedWithTheFinishedOnes(
    fail: Bool, selectAnother: Bool
  ) async throws {
    let temp = try Self.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: temp) }
    let manager = FileManager.default
    let watchFolder = temp.appendingPathComponent("AutomaticallyAdd", isDirectory: true)
    try manager.createDirectory(at: watchFolder, withIntermediateDirectories: true)
    let first = temp.appendingPathComponent("first.m4a")
    let second = temp.appendingPathComponent("second.m4a")
    try Data("first".utf8).write(to: first)
    try Data("second".utf8).write(to: second)
    let database = try VinylFeverDatabase.open(
      path: temp.appendingPathComponent("test.sqlite").path(percentEncoded: false))
    try await database.write { db in
      try AppSetting.upsert {
        AppSetting.default.withMusicWatchFolderPath(watchFolder.path(percentEncoded: false))
      }.execute(db)
    }

    let album = Self.album()
    // The real store's logic, except that "Trash" is a delete so the test leaves nothing behind.
    var inbox = CollectionInboxClient.live(root: temp.appendingPathComponent("Inbox", isDirectory: true))
    let liveInbox = inbox
    inbox.drain = { id in try FileManager.default.removeItem(at: liveInbox.stagingDirectory(id)) }
    let run = RunRecord(id: UUID(3), showRootPath: "", kind: .apply, startedAt: .distantPast, command: "")
    let (waiting, waitingContinuation) = AsyncStream.makeStream(of: Void.self)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let droppedIntoMusic = LockedValue<[String]>([])

    let configure: (inout DependencyValues) -> Void = {
      $0.defaultDatabase = database
      $0.collectionInboxClient = inbox
      $0.fileSystemClient.scanAudioFolder = { try FileSystemClient.liveValue.scanAudioFolder(root: $0) }
      $0.audioMetadataClient.read = { _ in AudioTags(title: "Song", hasAudioStream: true) }
      $0.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
      $0.fileOperationClient.createDirectory = {
        try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
      }
      $0.fileOperationClient.copyFile = { try FileManager.default.copyItem(at: $0, to: $1) }
      $0.fileOperationClient.replaceFile = { _ = try FileManager.default.replaceItemAt($1, withItemAt: $0) }
      $0.fileOperationClient.removeItem = { try? FileManager.default.removeItem(at: $0) }
      $0.scriptClient.run = { command in
        try Data("tagged".utf8).write(to: URL(filePath: try #require(command.arguments.last)))
        return ScriptResult(command: command, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.runLogClient.open = { _ in run }
      $0.runLogClient.appendFileOutcome = { request in
        RunFileOutcome(id: UUID(), runID: run.id, sourcePath: request.sourcePath,
          producedPath: request.producedPath, status: request.status, note: request.note)
      }
      $0.runLogClient.close = { _ in run }
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.importViaWatchFolder = { urls, _ in
        droppedIntoMusic.withValue { $0 += urls.map(\.lastPathComponent) }
        if fail {
          waitingContinuation.yield()
          for await _ in release { break }
          throw AppendTestReadTimeout()
        }
      }
      // Empty before the import; afterwards Music is slow to answer the confirming read.
      $0.musicAppClient.readAlbumTracks = { _ in
        guard !droppedIntoMusic.value.isEmpty else { return [] }
        if fail { return [] }
        waitingContinuation.yield()
        for await _ in release { break }
        throw AppendTestReadTimeout()
      }
      $0.uuid = UUIDGenerator { UUID() }
    }

    let model = withDependencies(configure) { AppModel() }
    model.toolStatuses = AudioTool.allCases.map {
      ToolStatus(tool: $0, resolvedPath: "/tools/\($0.rawValue)", version: nil, source: .userOverride)
    }
    await withDependencies(configure) {
      await model.stageDroppedFilesForAppend(entry: album, files: [first])
      let append = Task { await model.applyCurrentCompilationAppend(entry: album) }
      for await _ in waiting { break }
      // The drop zone stays active during an append.
      let state = model.compilationApplyState
      #expect(model.isCompilationAppendRunning)
      await model.stageDroppedFilesForAppend(entry: album, files: [second])
      // Dropping on a collection's row selects it, and that must not forget the drop.
      model.collectionSelectionChanged(to: album)
      #expect(model.deferredAppend == album)
      if selectAnother {
        model.collectionSelectionChanged(to: nil)
        #expect(model.deferredAppend == nil)
      }
      #expect(model.compilationApplyState == state)
      #expect(model.isCompilationAppendRunning)
      let folder = try? inbox.stagingDirectory(album.id)
      let working = folder?.appendingPathComponent("Working", isDirectory: true)
      let output = folder?.appendingPathComponent("Output", isDirectory: true)
      #expect(working.map { manager.fileExists(atPath: $0.path) } == true)
      #expect(output.map { manager.fileExists(atPath: $0.path) } == true)
      await model.resumeInboxAppend(entry: album)
      #expect(working.map { manager.fileExists(atPath: $0.path) } == true)
      #expect(output.map { manager.fileExists(atPath: $0.path) } == true)
      releaseContinuation.yield()
      await append.value
    }

    #expect(droppedIntoMusic.value == ["first.m4a"])
    let queued = try inbox.contents(album.id).map(\.lastPathComponent)
    #expect(queued.contains("second.m4a"), "never imported, and the queue is now \(queued)")
    #expect(!model.isCompilationAppendRunning)
    if fail {
      if case .failed = model.compilationImportState {} else { Issue.record("Expected the import failure to remain visible") }
      #expect(model.deferredAppend == nil)
    } else if selectAnother {
      #expect(model.compilationApplyPlan == nil)
    } else {
      #expect(model.compilationApplyPlan?.tracks.map(\.sourceFile.url.lastPathComponent) == ["second.m4a"])
    }
  }

  @Test
  func olderPreviewCannotReplaceTheSelectedCollectionsPreview() async {
    let first = Self.album()
    let second = CompilationAlbum(id: UUID(), name: "Second",
      identity: AlbumIdentity(album: "Second", albumArtist: "Various Artists"))
    let firstFolder = URL(filePath: "/Inbox/first", directoryHint: .isDirectory)
    let secondFolder = URL(filePath: "/Inbox/second", directoryHint: .isDirectory)
    let (started, start) = AsyncStream.makeStream(of: Void.self)
    let (release, resume) = AsyncStream.makeStream(of: Void.self)
    let model = withDependencies {
      $0.fileSystemClient.scanAudioFolder = { folder in
        [ScannedAudioFile(id: UUID(), url: folder.appending(path: "Song.m4a"), format: .m4a, sortKey: "Song.m4a")]
      }
      $0.audioMetadataClient.read = { request in
        if request.url.deletingLastPathComponent().lastPathComponent == "first" {
          start.yield()
          for await _ in release { break }
        }
        return AudioTags(title: "Song", hasAudioStream: true)
      }
    } operation: { AppModel() }
    let slow = Task { await model.buildCompilationAppendPlan(entry: first, sourceFolder: firstFolder) }
    for await _ in started { break }
    model.collectionSelectionChanged(to: second)
    await model.buildCompilationAppendPlan(entry: second, sourceFolder: secondFolder)
    resume.yield()
    await slow.value
    #expect(model.compilationAppendAlbumID == second.id)
    #expect(model.compilationApplyPlan?.sourceRoot == secondFolder)
  }

  // MARK: - Fixtures

  private static func album() -> CompilationAlbum {
    CompilationAlbum(
      id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
      name: "One-Hit Wonders",
      identity: AlbumIdentity(album: "One-Hit Wonders", albumArtist: "Various Artists")
    )
  }

  private static func makeTempDirectory() throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
      .appendingPathComponent("vinyl-fever-inbox-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}

/// Sendable sink for the `drain(albumID:)` calls the model makes.
private final class DrainRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var _ids: [CompilationAlbum.ID] = []

  func record(_ id: CompilationAlbum.ID) {
    lock.withLock { _ids.append(id) }
  }

  var ids: [CompilationAlbum.ID] {
    lock.withLock { _ids }
  }
}

/// Thread-safe observation for a `@Sendable` dependency closure.
private final class FolderScanRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var _folders: [URL] = []

  func record(_ folder: URL) {
    lock.withLock { _folders.append(folder) }
  }

  var folders: [URL] {
    lock.withLock { _folders }
  }
}

/// A lock-guarded value for `@Sendable` dependency closures.
final class LockedValue<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Value
  init(_ value: Value) { stored = value }
  var value: Value { lock.withLock { stored } }
  func withValue(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
}

private struct AppendTestReadTimeout: Error {}
