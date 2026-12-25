import CustomDump
import Dependencies
import Foundation
import Testing
@testable import VinylFeverCore

@Suite(.serialized)
struct ApplyExecutorTests {
  @Test
  func copiesTagsAndRecordsOutcomes() async throws {
    let fileOperations = FileOperationRecorder()
    let scripts = ApplyCommandRecorder()
    let runLog = RunLogRecorder()
    let showPlan = makeShowPlan(
      files: [
        makeAudioFile(id: UUID(1), name: "01.flac", format: .flac, sortKey: "01.flac"),
        makeAudioFile(id: UUID(2), name: "02.mp3", format: .mp3, sortKey: "02.mp3"),
      ],
      trackTitles: ["The Way It Is", "Mandolin Rain"]
    )
    let applyPlan = ApplyPlan(
      showPlan: showPlan,
      showRoot: applyShowRoot,
      coverURL: applyShowRoot.appendingPathComponent("front.jpg")
    )

    let result = try await withDependencies {
      $0.fileOperationClient.fileExists = { url in
        await fileOperations.fileExists(url)
      }
      $0.fileOperationClient.createDirectory = { url in
        await fileOperations.createDirectory(url)
      }
      $0.fileOperationClient.copyFile = { source, destination in
        await fileOperations.copyFile(source, destination)
      }
      $0.fileOperationClient.replaceFile = { source, destination in
        await fileOperations.replaceFile(source, destination)
      }
      $0.scriptClient.run = { command in
        await scripts.append(command)
        return ScriptResult(command: command, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.runLogClient = runLog.client
    } operation: {
      try await ApplyExecutor().apply(
        applyPlan,
        toolPaths: AudioToolPaths(paths: [.metaflac: "/tools/metaflac", .ffmpeg: "/tools/ffmpeg"])
      )
    }

    expectNoDifference(result.exitSummary, "ok")
    expectNoDifference(result.appliedTracks.map(\.status), [.created, .created])
    let fileOperationSnapshot = await fileOperations.snapshot()
    let scriptTools = await scripts.snapshot().map(\.tool)
    let outcomeSnapshots = await runLog.fileOutcomes().map(RunOutcomeSnapshot.init(request:))

    expectNoDifference(
      fileOperationSnapshot,
      FileOperationRecorder.Snapshot(
        existenceChecks: [
          "/Shows/BruceHornsby/Working/01 - The Way It Is.flac",
          "/Shows/BruceHornsby/Working/02 - Mandolin Rain.mp3",
        ],
        createdDirectories: ["/Shows/BruceHornsby/Working/"],
        copies: [
          "/Shows/BruceHornsby/01.flac -> /Shows/BruceHornsby/Working/01 - The Way It Is.flac",
          "/Shows/BruceHornsby/02.mp3 -> /Shows/BruceHornsby/Working/02 - Mandolin Rain.mp3",
        ],
        replacements: [
          "/Shows/BruceHornsby/Working/02 - Mandolin Rain.mp3.tagtmp.mp3 -> /Shows/BruceHornsby/Working/02 - Mandolin Rain.mp3",
        ]
      )
    )
    expectNoDifference(scriptTools, [.metaflac, .metaflac, .metaflac, .ffmpeg])
    expectNoDifference(
      outcomeSnapshots,
      [
        RunOutcomeSnapshot(
          status: .created,
          producedPath: "/Shows/BruceHornsby/Working/01 - The Way It Is.flac",
          note: "Copied and tagged."
        ),
        RunOutcomeSnapshot(
          status: .created,
          producedPath: "/Shows/BruceHornsby/Working/02 - Mandolin Rain.mp3",
          note: "Copied and tagged."
        ),
      ]
    )
  }

  @Test
  func reportsConflictWithoutCopying() async throws {
    let fileOperations = FileOperationRecorder(existingPaths: [
      "/Shows/BruceHornsby/Working/01 - The Way It Is.flac",
    ])
    let scripts = ApplyCommandRecorder()
    let runLog = RunLogRecorder()
    let applyPlan = ApplyPlan(
      showPlan: makeShowPlan(
        files: [makeAudioFile(id: UUID(1), name: "01.flac", format: .flac, sortKey: "01.flac")],
        trackTitles: ["The Way It Is"]
      ),
      showRoot: applyShowRoot,
      coverURL: nil
    )

    let result = try await withDependencies {
      $0.fileOperationClient.fileExists = { url in
        await fileOperations.fileExists(url)
      }
      $0.fileOperationClient.createDirectory = { url in
        await fileOperations.createDirectory(url)
      }
      $0.fileOperationClient.copyFile = { source, destination in
        await fileOperations.copyFile(source, destination)
      }
      $0.scriptClient.run = { command in
        await scripts.append(command)
        return ScriptResult(command: command, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.runLogClient = runLog.client
    } operation: {
      try await ApplyExecutor().apply(
        applyPlan,
        toolPaths: AudioToolPaths(paths: [.metaflac: "/tools/metaflac"])
      )
    }

    expectNoDifference(result.exitSummary, "1 conflict")
    expectNoDifference(result.appliedTracks.map(\.status), [.skipped])
    let conflictFileOperationSnapshot = await fileOperations.snapshot()
    let conflictScripts = await scripts.snapshot()
    let conflictOutcomes = await runLog.fileOutcomes().map(RunOutcomeSnapshot.init(request:))

    expectNoDifference(conflictFileOperationSnapshot.copies, [])
    expectNoDifference(conflictScripts, [])
    expectNoDifference(
      conflictOutcomes,
      [
        RunOutcomeSnapshot(
          status: .skipped,
          producedPath: "/Shows/BruceHornsby/Working/01 - The Way It Is.flac",
          note: "Destination already exists."
        ),
      ]
    )
  }

  /// Discs can share filenames. Every track reported `.created` must have its own audio in Working.
  @Test
  func discsThatShareFilenamesEachGetTheirOwnWorkingCopy() async throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    for disc in 1...3 {
      let folder = root.appending(path: "CD\(disc)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data("disc \(disc)".utf8).write(to: folder.appending(path: "01 Intro.flac"))
    }
    let files = try withDependencies { $0.uuid = .incrementing } operation: {
      try FileSystemClient.liveValue.scanAudioFolder(root: root)
    }
    expectNoDifference(files.count, 3)
    let plan = ApplyPlan(compilationPlan: CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Box", identity: AlbumIdentity(album: "Box", albumArtist: "Artist")),
      sourceRoot: root, files: files, currentTagsByFileID: [:]))

    let result = try await withDependencies {
      // The bodies of the app's `FileOperationClient.liveValue`, on a temporary folder.
      $0.fileOperationClient.fileExists = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
      $0.fileOperationClient.createDirectory = {
        try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
      }
      $0.fileOperationClient.copyFile = { source, destination in
        guard !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) else {
          throw FileOperationError.destinationExists(destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
      }
      $0.fileOperationClient.removeItem = {
        guard FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: $0)
      }
      $0.scriptClient.run = {
        ScriptResult(command: $0, exitCode: 0, standardOutput: Data(), standardError: Data())
      }
      $0.runLogClient = RunLogRecorder().client
    } operation: {
      try await ApplyExecutor().apply(plan, toolPaths: AudioToolPaths(paths: [.metaflac: "/tools/metaflac"]))
    }

    expectNoDifference(result.appliedTracks.map(\.status), [.created, .created, .created])
    for track in result.appliedTracks {
      let written = (try? String(contentsOf: track.workingURL, encoding: .utf8)) ?? "<missing>"
      let source = try String(contentsOf: track.sourceURL, encoding: .utf8)
      #expect(written == source, "\(track.sourceURL.path()) was reported created")
    }
  }

  /// A FLAC converts to `.m4a`, so it must not share an Output name with an M4A beside it.
  @Test
  func aFLACAndAnM4AWithOneNameGetSeparateOutputFiles() {
    let files = [
      makeAudioFile(id: UUID(1), name: "Song.flac", format: .flac, sortKey: "Song.flac"),
      makeAudioFile(id: UUID(2), name: "song.m4a", format: .m4a, sortKey: "song.m4a"),
    ]
    let plan = ConversionPlan(applyPlan: ApplyPlan(compilationPlan: CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Box", identity: AlbumIdentity(album: "Box", albumArtist: "Artist")),
      sourceRoot: applyShowRoot, files: files, currentTagsByFileID: [:])))

    let names = plan.tracks.map { $0.outputFile.lastPathComponent.lowercased() }

    expectNoDifference(Set(names).count, 2)
  }
}
