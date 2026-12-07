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

final class MobileDatabaseStartupStatus: @unchecked Sendable {
  private let lock = NSLock()
  private var storedError: String?

  var error: String? {
    lock.lock()
    defer { lock.unlock() }
    return storedError
  }

  func record(_ error: Error?) {
    lock.lock()
    defer { lock.unlock() }
    storedError = error?.localizedDescription
  }
}

enum MobileDatabase {
  static let liveDatabaseURL = FileManager.default
    .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appending(path: "VinylFever/VinylFeverMobile.sqlite")
  private static let startupStatus = MobileDatabaseStartupStatus()

  private static let dependencyPreparation = MobileDatabaseDependencyPreparation(
    openDatabase: { MobileDatabase.open() },
    prepare: { database in
      prepareDependencies {
        $0.mobileCacheDatabase = database
        $0.defaultDatabase = database
      }
    }
  )

  static func prepareDefaultDependencies() -> String? {
    dependencyPreparation.run()
    return startupStatus.error
  }

  static func open(path: String? = nil, backupDirectory: String? = nil) -> any DatabaseWriter {
    do {
      let database = try openThrowing(path: path, backupDirectory: backupDirectory)
      if path == nil { startupStatus.record(nil) }
      return database
    } catch MobileDatabaseError.olderBuild {
      let error = MobileDatabaseError.olderBuild
      NSLog("Vinyl Fever mobile database belongs to a newer build: %@", error.localizedDescription)
      if path == nil { startupStatus.record(error) }
      return migratedInMemoryDatabase()
    } catch {
      NSLog("Vinyl Fever mobile database failed to open or migrate: %@", error.localizedDescription)
      if path == nil { startupStatus.record(nil) }
      let databasePath = path ?? liveDatabaseURL.path(percentEncoded: false)
      let backupRoot = backupDirectory ?? URL(fileURLWithPath: databasePath)
        .deletingLastPathComponent().appending(path: "Backups").path(percentEncoded: false)
      do {
        try moveDatabaseFilesAside(at: databasePath, into: backupRoot)
        return try openThrowing(path: databasePath)
      } catch {
        NSLog("Vinyl Fever mobile database recovery failed: %@", error.localizedDescription)
        return migratedInMemoryDatabase()
      }
    }
  }

  private static func migratedInMemoryDatabase() -> any DatabaseWriter {
    do { return try openInMemory() }
    catch { fatalError("Vinyl Fever mobile in-memory database could not migrate: \(error.localizedDescription)") }
  }

  private static func moveDatabaseFilesAside(at path: String, into directoryPath: String) throws {
    let fileManager = FileManager.default
    let databaseURL = URL(fileURLWithPath: path)
    let directory = URL(fileURLWithPath: directoryPath, isDirectory: true)
    let existingFiles = [databaseURL, URL(fileURLWithPath: "\(path)-wal"), URL(fileURLWithPath: "\(path)-shm")]
      .filter { fileManager.fileExists(atPath: $0.path) }
    guard !existingFiles.isEmpty else { return }
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd'T'HHmmssSSS'Z'"
    let timestamp = formatter.string(from: Date())
    for file in existingFiles {
      let destination = directory.appending(path: "\(timestamp)-\(file.lastPathComponent)")
      try fileManager.moveItem(at: file, to: destination)
    }
  }

  static func openThrowing(path: String? = nil, backupDirectory: String? = nil) throws -> any DatabaseWriter {
    @Dependency(\.context) var context
    let isLive = context == .live && path == nil
    let resolvedPath = path ?? (isLive ? liveDatabaseURL.path(percentEncoded: false) : nil)

    if let resolvedPath {
      try FileManager.default.createDirectory(
        at: URL(fileURLWithPath: resolvedPath).deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
    }
    let database = try makeDatabase(path: resolvedPath)
    let backupRoot = backupDirectory ?? (isLive
      ? liveDatabaseURL.deletingLastPathComponent().appending(path: "Backups").path(percentEncoded: false)
      : nil)
    try migrate(database, backupDirectory: backupRoot)
    return database
  }

  static func openInMemory() throws -> DatabaseQueue {
    let database = try DatabaseQueue()
    try migrate(database)
    return database
  }

  private static func makeDatabase(path: String?) throws -> any DatabaseWriter {
    if let path { return try DatabasePool(path: path) }
    return try SQLiteData.defaultDatabase(path: nil)
  }

  static func migrate(_ database: any DatabaseWriter, backupDirectory: String? = nil) throws {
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
    migrator.registerMigration("v4 dj preferences") { db in
      try #sql("""
        CREATE TABLE "djPreference" (
          "key" TEXT PRIMARY KEY NOT NULL,
          "preference" TEXT NOT NULL
        ) STRICT
        """).execute(db)
    }
    migrator.registerMigration("v5 library playlist metadata") { db in
      try #sql("ALTER TABLE \"cachedLibraryPlaylist\" ADD COLUMN \"isJonsOwn\" INTEGER NOT NULL DEFAULT 0").execute(db)
      try #sql("ALTER TABLE \"cachedLibraryPlaylist\" ADD COLUMN \"lastModifiedDate\" REAL").execute(db)
    }
    migrator.registerMigration("v6 dj lengths") { db in
      try #sql("UPDATE \"djPreference\" SET \"preference\" = 'short' WHERE \"preference\" = 'on'").execute(db)
    }
    guard try !database.read({ try migrator.hasBeenSuperseded($0) }) else {
      throw MobileDatabaseError.olderBuild
    }
    let hasPendingMigrations = try database.read { try !migrator.hasCompletedMigrations($0) }
    let hasAppliedMigrations = try database.read { try !migrator.appliedIdentifiers($0).isEmpty }
    if hasPendingMigrations, hasAppliedMigrations, let backupDirectory {
      try makeMigrationBackup(of: database, in: backupDirectory)
    }
    try migrator.migrate(database)
  }

  private static func makeMigrationBackup(of database: any DatabaseWriter, in directoryPath: String) throws {
    let directory = URL(fileURLWithPath: directoryPath, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd'T'HHmmssSSS'Z'"
    let backupURL = directory.appending(path: "VinylFeverMobile-\(formatter.string(from: Date())).sqlite")
    let destination = try DatabaseQueue(path: backupURL.path(percentEncoded: false))
    try database.backup(to: destination)
    try destination.close()

    let backups = try FileManager.default.contentsOfDirectory(at: directory,
      includingPropertiesForKeys: [.contentModificationDateKey])
      .filter { $0.lastPathComponent.hasPrefix("VinylFeverMobile-") && $0.pathExtension == "sqlite" }
      .sorted { $0.lastPathComponent > $1.lastPathComponent }
    // Match the Mac database's five pre-migration backups.
    for oldBackup in backups.dropFirst(5) { try FileManager.default.removeItem(at: oldBackup) }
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

enum MobileDatabaseError: Error, Equatable {
  case olderBuild
}

extension MobileDatabaseError: LocalizedError {
  var errorDescription: String? {
    switch self {
    case .olderBuild: "This build of Vinyl Fever is older than your data. Install the current build."
    }
  }
}
