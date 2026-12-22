import Dependencies
import Foundation
import SQLiteData
import Testing
import VinylFeverCore

@testable import VinylFever

@MainActor
@Suite(.serialized)
struct AppModelDeleteCollectionTests {
  @Test("deleting a collection drains its Inbox and leaves related configuration and run history")
  func deletesCollectionAndKeepsRelatedRows() async throws {
    let database = try testDatabase()
    let album = makeAlbum()
    let policy = CollectionPolicy(id: UUID(), name: "Policy")
    let recipe = CollectionRecipe(id: UUID(), collectionPolicyID: policy.id, name: "Recipe", pattern: "x")
    let run = RunRecord(id: UUID(), showRootPath: "/run", kind: .apply, startedAt: .now, command: "run")
    try await database.write { db in
      try CollectionPolicy.upsert { policy }.execute(db)
      try CollectionRecipe.upsert { recipe }.execute(db)
      try CompilationAlbum.upsert { album }.execute(db)
      try RunRecord.upsert { run }.execute(db)
    }
    let drained = DrainRecorder()
    let musicCalls = DrainRecorder()
    let model = withDependencies {
      $0.musicAppClient.automationPermission = { musicCalls.record(album.id); return .authorized }
      $0.musicAppClient.requestAutomationPermission = { musicCalls.record(album.id); return .authorized }
      $0.musicAppClient.add = { _ in musicCalls.record(album.id); return [] }
      $0.musicAppClient.importViaWatchFolder = { _, _ in musicCalls.record(album.id) }
      $0.musicAppClient.readAlbumTracks = { _ in musicCalls.record(album.id); return [] }
      $0.musicAppClient.readLibrarySnapshot = { musicCalls.record(album.id); return LibrarySnapshot(generatedAt: .now, tracks: []) }
      $0.defaultDatabase = database
      $0.collectionInboxClient.drain = { drained.record($0) }
      $0.collectionInboxClient.summary = { [] }
    } operation: { AppModel() }

    #expect(model.deleteCollection(album))
    let rows = try await database.read { db in
      (
        try CompilationAlbum.find(album.id).fetchCount(db),
        try CollectionPolicy.find(policy.id).fetchCount(db),
        try CollectionRecipe.find(recipe.id).fetchCount(db),
        try RunRecord.find(run.id).fetchCount(db)
      )
    }
    #expect(drained.ids == [album.id])
    #expect(musicCalls.ids.isEmpty)
    #expect(rows.0 == 0)
    #expect(rows.1 == 1)
    #expect(rows.2 == 1)
    #expect(rows.3 == 1)
  }

  @Test("a failed Inbox drain keeps the collection")
  func failedDrainKeepsRow() async throws {
    let database = try testDatabase()
    let album = makeAlbum()
    try await database.write { db in try CompilationAlbum.upsert { album }.execute(db) }
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.collectionInboxClient.drain = { _ in throw DrainFailure.failed }
    } operation: { AppModel() }

    #expect(!model.deleteCollection(album))
    #expect(try await database.read { db in try CompilationAlbum.find(album.id).fetchCount(db) } == 1)
    #expect(model.runLogErrorMessage != nil)
  }

  @Test("delete is disabled while that collection's append is running")
  func deleteDisabledDuringAppend() {
    let album = makeAlbum()
    let model = AppModel()
    model.compilationAppendAlbumID = album.id
    model.compilationConversionState = .running(
      ConversionPlan(showRoot: URL(filePath: "/tmp/show"), workingDirectory: URL(filePath: "/tmp/show/Working"), outputDirectory: URL(filePath: "/tmp/show/Output"), tracks: [])
    )
    #expect(!model.isCollectionDeleteEnabled(album))
    #expect(model.isCollectionDeleteEnabled(makeAlbum()))
  }

  @Test("deleting the open collection clears its append state but deleting another leaves it open")
  func clearsOnlyTheDeletedOpenAppend() async throws {
    let database = try testDatabase()
    let openAlbum = makeAlbum()
    let otherAlbum = makeAlbum()
    let untouchedAlbum = makeAlbum()
    try await database.write { db in
      try CompilationAlbum.upsert { openAlbum }.execute(db)
      try CompilationAlbum.upsert { otherAlbum }.execute(db)
      try CompilationAlbum.upsert { untouchedAlbum }.execute(db)
    }
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.collectionInboxClient.drain = { _ in }
      $0.collectionInboxClient.summary = { [] }
    } operation: { AppModel() }

    let openFolder = URL(filePath: "/tmp/open-collection")
    model.compilationAppendAlbumID = openAlbum.id
    model.compilationAppendFolder = openFolder
    model.compilationApplyState = .failed("apply")
    model.compilationConversionState = .failed("convert")
    model.compilationImportState = .failed("import")
    #expect(model.deleteCollection(openAlbum))
    #expect(model.compilationAppendAlbumID == nil)
    #expect(model.compilationAppendFolder == nil)
    #expect(model.compilationApplyState == .idle)
    #expect(model.compilationConversionState == .idle)
    #expect(model.compilationImportState == .idle)

    model.compilationAppendAlbumID = otherAlbum.id
    model.compilationAppendFolder = openFolder
    model.compilationApplyState = .failed("keep open")
    #expect(model.deleteCollection(untouchedAlbum))
    #expect(model.compilationAppendAlbumID == otherAlbum.id)
    #expect(model.compilationAppendFolder == openFolder)
    #expect(model.compilationApplyState == .failed("keep open"))
  }

  private func testDatabase() throws -> any DatabaseWriter {
    try VinylFeverDatabase.open(path: FileManager.default.temporaryDirectory
      .appending(path: "DeleteCollection-\(UUID().uuidString).sqlite").path(percentEncoded: false))
  }

  private func makeAlbum() -> CompilationAlbum {
    CompilationAlbum(id: UUID(), name: "Collection", identity: AlbumIdentity(album: "Album", albumArtist: "Artist"))
  }
}

private enum DrainFailure: Error { case failed }

private final class DrainRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var storedIDs: [UUID] = []
  var ids: [UUID] { lock.withLock { storedIDs } }
  func record(_ id: UUID) { lock.withLock { storedIDs.append(id) } }
}
