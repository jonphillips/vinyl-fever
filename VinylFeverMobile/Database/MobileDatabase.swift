import Dependencies
import Foundation
import GRDB
import SQLiteData

final class MobileDatabaseDependencyPreparation: @unchecked Sendable {
  private let openDatabase: () -> any DatabaseWriter
  private let prepare: (any DatabaseWriter) -> Void
  private let lock = NSLock()
  private var hasPrepared = false

  init(openDatabase: @escaping () -> any DatabaseWriter, prepare: @escaping (any DatabaseWriter) -> Void) {
    self.openDatabase = openDatabase
    self.prepare = prepare
  }

  func run() {
    lock.lock()
    defer { lock.unlock() }
    guard !hasPrepared else { return }
    let database = openDatabase()
    prepare(database)
    hasPrepared = true
  }
}

enum MobileDatabase {
  static let liveDatabaseURL = FileManager.default
    .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appending(path: "VinylFever/VinylFeverMobile.sqlite")

  private static let dependencyPreparation = MobileDatabaseDependencyPreparation(
    openDatabase: { MobileDatabase.open() },
    prepare: { database in
      prepareDependencies {
        $0.mobileCacheDatabase = database
        $0.defaultDatabase = database
      }
    }
  )

  static func prepareDefaultDependencies() {
    dependencyPreparation.run()
  }

  static func open(path: String? = nil) -> any DatabaseWriter {
    @Dependency(\.context) var context
    let isLive = context == .live && path == nil
    let resolvedPath = path ?? (isLive ? liveDatabaseURL.path(percentEncoded: false) : nil)

    do {
      if let resolvedPath {
        try FileManager.default.createDirectory(
          at: URL(fileURLWithPath: resolvedPath).deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
      }
      return try makeMigratedDatabase(path: resolvedPath)
    } catch {
      NSLog("Vinyl Fever mobile cache database failed to open or migrate: %@", error.localizedDescription)
      if let resolvedPath {
        removeDatabaseFiles(at: resolvedPath)
        do {
          return try makeMigratedDatabase(path: resolvedPath)
        } catch {
          NSLog("Vinyl Fever mobile cache database could not be recreated: %@", error.localizedDescription)
        }
      }
    }

    do {
      let database = try DatabaseQueue()
      do {
        try migrate(database)
      } catch {
        NSLog("Vinyl Fever mobile in-memory cache database migration failed: %@", error.localizedDescription)
      }
      return database
    } catch {
      fatalError("Vinyl Fever mobile in-memory cache database could not open: \(error.localizedDescription)")
    }
  }

  static func openInMemory() throws -> DatabaseQueue {
    let database = try DatabaseQueue()
    try migrate(database)
    return database
  }

  private static func makeMigratedDatabase(path: String?) throws -> any DatabaseWriter {
    let database = try makeDatabase(path: path)
    try migrate(database)
    return database
  }

  private static func makeDatabase(path: String?) throws -> any DatabaseWriter {
    try SQLiteData.defaultDatabase(path: path)
  }

  static func migrate(_ database: any DatabaseWriter) throws {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1 shelf cache") { db in
      try #sql("""
        CREATE TABLE "cachedBatch" (
          "key" TEXT PRIMARY KEY NOT NULL,
          "batch" TEXT NOT NULL
        ) STRICT
        """).execute(db)
      try #sql("""
        CREATE TABLE "cachedCreationEvent" (
          "key" TEXT PRIMARY KEY NOT NULL,
          "event" TEXT NOT NULL
        ) STRICT
        """).execute(db)
      try #sql("""
        CREATE TABLE "cachedLibraryPlaylist" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "name" TEXT NOT NULL
        ) STRICT
        """).execute(db)
      try #sql("""
        CREATE TABLE "cachedSongProgress" (
          "playlistID" TEXT NOT NULL,
          "songID" TEXT NOT NULL,
          "status" TEXT NOT NULL,
          "keptIn" TEXT NOT NULL,
          PRIMARY KEY ("playlistID", "songID")
        ) STRICT
        """).execute(db)
    }
    migrator.registerMigration("v2 catchup cache") { db in
      try #sql("""
        CREATE TABLE "cachedCatchupSong" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "position" INTEGER NOT NULL,
          "title" TEXT NOT NULL,
          "artist" TEXT NOT NULL,
          "album" TEXT,
          "releaseDate" TEXT,
          "dateAdded" REAL,
          "sources" TEXT NOT NULL
        ) STRICT
        """).execute(db)
    }
    migrator.registerMigration("v3 catchup marks") { db in
      try #sql("""
        CREATE TABLE "catchupRunSong" (
          "position" INTEGER PRIMARY KEY NOT NULL,
          "id" TEXT NOT NULL,
          "title" TEXT NOT NULL,
          "artist" TEXT NOT NULL
        ) STRICT
        """).execute(db)
      try #sql("""
        CREATE TABLE "catchupPlayedMark" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "markedAt" REAL NOT NULL
        ) STRICT
        """).execute(db)
    }
    guard try !database.read({ try migrator.hasBeenSuperseded($0) }) else {
      throw MobileDatabaseError.olderBuild
    }
    try migrator.migrate(database)
  }

  private static func removeDatabaseFiles(at path: String) {
    for file in [path, "\(path)-wal", "\(path)-shm"] {
      try? FileManager.default.removeItem(atPath: file)
    }
  }
}

private enum MobileCacheDatabaseKey: DependencyKey {
  static var liveValue: (any DatabaseWriter)? { MobileDatabase.open() }
  static var testValue: (any DatabaseWriter)? { nil }
}

extension DependencyValues {
  var mobileCacheDatabase: (any DatabaseWriter)? {
    get { self[MobileCacheDatabaseKey.self] }
    set { self[MobileCacheDatabaseKey.self] = newValue }
  }
}

private enum MobileDatabaseError: Error {
  case olderBuild
}
