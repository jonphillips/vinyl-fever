import CustomDump
import Dependencies
import Foundation
import Testing
@testable import VinylFeverCore

@Suite(.serialized)
struct MusicWatchFolderImporterTests {
  private static let fastImporter = MusicWatchFolderImporter(
    deadline: .milliseconds(50),
    pollInterval: .milliseconds(1)
  )
  private static let watchFolder = URL(filePath: "/tmp/AutomaticallyAdd")

  @Test
  func sameNamedSongsWithoutLengthsAreBothCopied() async throws {
    var mutable = makeMultiTrackConversionPlan()
    for index in mutable.tracks.indices {
      mutable.tracks[index].tags.title = "Intro"
      mutable.tracks[index].tags.trackNumber = nil
      mutable.tracks[index].sourceTags = nil
    }
    let plan = mutable
    let old = ImportedTrackRef(id: "old", title: "Intro", album: plan.albumTitle)
    let music = MusicAppRecorder(albumReads: [[]])
    _ = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [old])
    }
    #expect(await music.droppedFiles().map(\.urls) == [plan.tracks.map(\.verificationFile)])
  }

  @Test
  func confirmsACompletePairingBeforeTheDeadline() async throws {
    var mutable = makeMultiTrackConversionPlan()
    for index in mutable.tracks.indices {
      mutable.tracks[index].tags.title = "Intro"
      mutable.tracks[index].tags.trackNumber = nil
      mutable.tracks[index].sourceTags = AudioTags(durationSeconds: index == 0 ? 100 : 102)
    }
    let plan = mutable
    let a = ImportedTrackRef(id: "a", title: "Intro", album: plan.albumTitle, durationSeconds: 101.5)
    let b = ImportedTrackRef(id: "b", title: "Intro", album: plan.albumTitle, durationSeconds: 103.9)
    let music = MusicAppRecorder(albumReads: [[a, b]])
    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [])
    }
    // Closest first: the 102-second song takes the 101.5-second track.
    #expect(outcomes.map { $0.libraryRef?.id } == ["b", "a"])
    #expect(await music.readCount() == 1)
  }

  /// Both songs are within two seconds of the one in Music. The closer one is it; the other must
  /// still be imported, whichever comes first in the append.
  @Test(arguments: [[100.0, 101.0], [101.0, 100.0]])
  func onlyTheClosestLengthCountsAsAlreadyInMusic(lengths: [Double]) async throws {
    var mutable = makeMultiTrackConversionPlan()
    for index in mutable.tracks.indices {
      mutable.tracks[index].tags.title = "Intro"
      mutable.tracks[index].tags.trackNumber = nil
      mutable.tracks[index].sourceTags = AudioTags(durationSeconds: lengths[index])
    }
    let plan = mutable
    let old = ImportedTrackRef(id: "old", title: "Intro", album: plan.albumTitle, durationSeconds: 101)
    let music = MusicAppRecorder(albumReads: [[old]])
    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [old])
    }
    #expect(outcomes.map(\.status) == lengths.map { $0 == 101 ? .alreadyPresent : .dropped })
    #expect(await music.droppedFiles().map(\.urls)
      == [zip(plan.tracks, lengths).filter { $0.1 == 100 }.map(\.0.verificationFile)])
  }

  /// After the import, one new track for each waiting song confirms them all, whatever the lengths say.
  @Test(arguments: [nil, 150.0])
  func newSongsAreConfirmedWithoutMatchingLengths(lengthInMusic: Double?) async throws {
    var mutable = makeMultiTrackConversionPlan()
    for index in mutable.tracks.indices {
      mutable.tracks[index].tags.title = "Intro"
      mutable.tracks[index].tags.trackNumber = nil
      mutable.tracks[index].sourceTags = lengthInMusic.map { _ in AudioTags(durationSeconds: 100) }
    }
    let plan = mutable
    let refs = ["old", "a", "b"].map {
      ImportedTrackRef(id: $0, title: "Intro", album: plan.albumTitle, durationSeconds: lengthInMusic)
    }
    let music = MusicAppRecorder(albumReads: [[refs[0], refs[1]], refs])
    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [refs[0]])
    }
    #expect(outcomes.map(\.status) == [.imported, .imported])
    #expect(Set(outcomes.compactMap { $0.libraryRef?.id }) == ["a", "b"])
    #expect(await music.readCount() == 2)
  }

  @Test
  func identicalSongsImportOnlyTheMissingDurationAndWaitForNewIDs() async throws {
    var plan = makeMultiTrackConversionPlan()
    for index in plan.tracks.indices {
      plan.tracks[index].tags.title = "Intro"
      plan.tracks[index].tags.trackNumber = nil
      plan.tracks[index].sourceTags = AudioTags(durationSeconds: index == 0 ? 100 : 200)
    }
    let old = ImportedTrackRef(id: "old", title: "Intro", album: plan.albumTitle, durationSeconds: 101)
    let new = ImportedTrackRef(id: "new", title: "Intro", album: plan.albumTitle, durationSeconds: 199)
    let music = MusicAppRecorder(albumReads: [[old], [old, new]])
    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [old])
    }
    #expect(outcomes.map(\.status) == [.alreadyPresent, .imported])
    #expect(outcomes.map { $0.libraryRef?.id } == ["old", "new"])
    #expect(await music.droppedFiles().map(\.urls) == [[plan.tracks[1].verificationFile]])
    #expect(await music.readCount() == 2)
  }

  @Test
  func identicalNewSongsWaitUntilBothAreVisible() async throws {
    var plan = makeMultiTrackConversionPlan()
    for index in plan.tracks.indices {
      plan.tracks[index].tags.title = "Intro"
      plan.tracks[index].tags.trackNumber = nil
      plan.tracks[index].sourceTags = AudioTags(durationSeconds: index == 0 ? 100 : 200)
    }
    let a = ImportedTrackRef(id: "a", title: "Intro", album: plan.albumTitle, durationSeconds: 101)
    let b = ImportedTrackRef(id: "b", title: "Intro", album: plan.albumTitle, durationSeconds: 199)
    let music = MusicAppRecorder(albumReads: [[a], [b, a]])
    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [])
    }
    #expect(outcomes.map { $0.libraryRef?.id } == ["a", "b"])
    #expect(await music.readCount() == 2)
  }

  @Test
  func reportsAlreadyPresentTracksWithoutDropping() async throws {
    let plan = makeMultiTrackConversionPlan()
    let existing = plan.tracks.map(libraryRef(for:))
    let music = MusicAppRecorder(albumReads: [])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { try await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan,
        watchFolder: Self.watchFolder,
        existingLibraryTracks: existing
      )
    }

    expectNoDifference(outcomes.map(\.status), [.alreadyPresent, .alreadyPresent])
    let dropped = await music.droppedFiles()
    expectNoDifference(dropped, [])
  }

  /// A covers collection strips track numbers and a recipe writes "Title (Original Artist)".
  /// A second cover of the same song, by someone else, must still be imported.
  @Test
  func secondCoverOfTheSameSongIsImportedNotSkipped() async throws {
    let root = URL(filePath: "/Inbox/covers", directoryHint: .isDirectory)
    let file = ScannedAudioFile(
      id: UUID(1), url: root.appending(path: "Hurt [Nine Inch Nails].m4a"), format: .m4a,
      sortKey: "Hurt [Nine Inch Nails].m4a")
    let current = AudioTags(title: "Hurt", artist: "Second Performer", hasAudioStream: true)
    let recipe = CollectionRecipe(
      id: UUID(2), collectionPolicyID: UUID(3), name: "Original artist",
      pattern: #"\[(?<value>[^\]]+)\]"#, captureName: "value", targetField: .title,
      op: .appendIfAbsent, affixTemplate: " ({value})")
    let delta = try #require(
      try CollectionRecipeEngine().run(recipe: recipe, filename: file.url.lastPathComponent, current: current)
    ).delta
    let plan = ConversionPlan(applyPlan: ApplyPlan(compilationPlan: CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Great Covers",
        identity: AlbumIdentity(album: "Great Covers", albumArtist: "Various Artists")),
      sourceRoot: root, files: [file], currentTagsByFileID: [file.id: current],
      recipeDeltasByFileID: [file.id: [delta]])))
    // Already in Music: the first performer's cover, imported by an earlier append.
    let firstCover = ImportedTrackRef(
      id: "first-performer", title: "Hurt (Nine Inch Nails)", artist: "First Performer",
      album: "Great Covers", albumArtist: "Various Artists",
      location: URL(filePath: "/Music/Various Artists/Great Covers/First Performer - Hurt.m4a"))
    let music = MusicAppRecorder(albumReads: [[firstCover]])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { try await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan, watchFolder: Self.watchFolder, existingLibraryTracks: [firstCover])
    }

    expectNoDifference(outcomes.map(\.status), [.dropped])
    let dropped = await music.droppedFiles()
    expectNoDifference(dropped.map(\.urls), [[plan.tracks[0].verificationFile]])
  }

  @Test
  func dropsOnlyMissingTracksAndResolvesThem() async throws {
    let plan = makeMultiTrackConversionPlan()
    let present = libraryRef(for: plan.tracks[0])
    let music = MusicAppRecorder(albumReads: [plan.tracks.map(libraryRef(for:))])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { try await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan,
        watchFolder: Self.watchFolder,
        existingLibraryTracks: [present]
      )
    }

    expectNoDifference(outcomes.map(\.status), [.alreadyPresent, .imported])
    let dropped = await music.droppedFiles()
    // Only the missing second track is dropped.
    expectNoDifference(dropped.map(\.urls), [[plan.tracks[1].verificationFile]])
    expectNoDifference(dropped.map(\.folder), [Self.watchFolder])
  }

  @Test
  func keepsPollingUntilMusicIngestsTheDrop() async throws {
    let plan = makeMultiTrackConversionPlan()
    let resolved = plan.tracks.map(libraryRef(for:))
    // Music takes a couple of reads to ingest: two empty reads, then the tracks appear.
    let music = MusicAppRecorder(albumReads: [[], [], resolved])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { try await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan,
        watchFolder: Self.watchFolder,
        existingLibraryTracks: []
      )
    }

    expectNoDifference(outcomes.map(\.status), [.imported, .imported])
    let readCount = await music.readCount()
    #expect(readCount >= 3)
  }

  @Test
  func dropsTracksMusicHasNotYetIngested() async throws {
    let plan = makeMultiTrackConversionPlan()
    let music = MusicAppRecorder(albumReads: [[]])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      $0.musicAppClient.readAlbumTracks = { try await music.readAlbumTracks($0) }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan,
        watchFolder: Self.watchFolder,
        existingLibraryTracks: []
      )
    }

    // The files were copied into the watch folder; the poll just never saw them appear. That is a
    // successful drop awaiting Music's ingest, not a failure.
    expectNoDifference(outcomes.map(\.status), [.dropped, .dropped])
  }

  @Test
  func dropsTracksEvenWhenIngestConfirmationReadThrows() async throws {
    let plan = makeMultiTrackConversionPlan()
    let music = MusicAppRecorder(albumReads: [])

    let outcomes = try await withDependencies {
      $0.musicAppClient.importViaWatchFolder = { try await music.importViaWatchFolder($0, $1) }
      // Music is unresponsive to scripting — the ingest-confirmation read times out.
      $0.musicAppClient.readAlbumTracks = { _ in throw ImporterTestError.readTimedOut }
    } operation: {
      try await Self.fastImporter.importTracks(
        plan: plan,
        watchFolder: Self.watchFolder,
        existingLibraryTracks: []
      )
    }

    // A read that throws must not undo the drop: the files still land in the watch folder and are
    // reported `.dropped`, not failed.
    expectNoDifference(outcomes.map(\.status), [.dropped, .dropped])
    let dropped = await music.droppedFiles()
    expectNoDifference(
      dropped.map(\.urls),
      [[plan.tracks[0].verificationFile, plan.tracks[1].verificationFile]]
    )
  }
}

private enum ImporterTestError: Error {
  case readTimedOut
}

private actor MusicAppRecorder {
  private var albumReads: [[ImportedTrackRef]]
  private var lastRead: [ImportedTrackRef] = []
  private var dropped: [DroppedBatch] = []
  private var reads = 0

  init(albumReads: [[ImportedTrackRef]]) {
    self.albumReads = albumReads
  }

  func readAlbumTracks(_ request: MusicAlbumReadRequest) -> [ImportedTrackRef] {
    _ = request
    reads += 1
    guard !albumReads.isEmpty else {
      return lastRead
    }
    lastRead = albumReads.removeFirst()
    return lastRead
  }

  func importViaWatchFolder(_ urls: [URL], _ folder: URL) {
    dropped.append(DroppedBatch(urls: urls, folder: folder))
  }

  func droppedFiles() -> [DroppedBatch] {
    dropped
  }

  func readCount() -> Int {
    reads
  }
}

private struct DroppedBatch: Equatable, Sendable {
  var urls: [URL]
  var folder: URL
}

private func makeMultiTrackConversionPlan() -> ConversionPlan {
  let showPlan = makeShowPlan(
    files: [
      makeAudioFile(id: UUID(1), name: "01.mp3", format: .mp3, sortKey: "01.mp3"),
      makeAudioFile(id: UUID(2), name: "02.mp3", format: .mp3, sortKey: "02.mp3"),
    ],
    trackTitles: ["The Way It Is", "Mandolin Rain"]
  )
  return ConversionPlan(
    applyPlan: ApplyPlan(showPlan: showPlan, showRoot: applyShowRoot, coverURL: nil)
  )
}

private func libraryRef(for track: ConversionTrackPlan) -> ImportedTrackRef {
  ImportedTrackRef(
    id: "music-\(track.tags.trackNumber ?? 0)",
    title: track.tags.title,
    album: track.tags.album,
    trackNumber: track.tags.trackNumber,
    durationSeconds: 12,
    location: track.verificationFile
  )
}
