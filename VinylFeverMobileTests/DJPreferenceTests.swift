import Foundation
import GRDB
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct DJPreferenceTests {
  @Test(arguments: [false, true])
  func preferencesResolveAgainstTheShelfDefault(defaultEnabled: Bool) {
    #expect(DJPreference.asDefault.route(defaultEnabled: defaultEnabled) == (defaultEnabled ? .vinylFever : .music))
    #expect(DJPreference.off.route(defaultEnabled: defaultEnabled) == .music)
    #expect(DJPreference.short.route(defaultEnabled: defaultEnabled) == .vinylFever)
    #expect(DJPreference.long.route(defaultEnabled: defaultEnabled) == .vinylFever)
    #expect(DJPreference.asDefault.length(defaultEnabled: defaultEnabled) == (defaultEnabled ? .short : nil))
    #expect(DJPreference.off.length(defaultEnabled: defaultEnabled) == nil)
    #expect(DJPreference.short.length(defaultEnabled: defaultEnabled) == .short)
    #expect(DJPreference.long.length(defaultEnabled: defaultEnabled) == .long)
  }

  @Test
  func keysDistinguishCatchupWeeklyAndOtherPlaylists() {
    #expect(DJPreferenceKey.catchup.storageKey == "catchup")
    let firstWeekly = playlist(id: "week-1", kind: "new-music-weekly")
    let secondWeekly = playlist(id: "week-2", kind: "new-music-weekly")
    let ordinary = playlist(id: "batch-3", kind: "staged-playlist")
    #expect(DJPreferenceKey(playlist: firstWeekly) == .newMusicWeekly)
    #expect(DJPreferenceKey(playlist: secondWeekly) == .newMusicWeekly)
    #expect(DJPreferenceKey(playlist: ordinary) == .playlist("batch-3"))
  }

  @Test
  func preferenceRoundTripsAndDefaultDeletesItsRow() throws {
    let database = try MobileDatabase.openInMemory()
    let key = DJPreferenceKey.playlist("batch")

    #expect(try DJPreferenceStore.preference(for: key, in: database) == .asDefault)
    try DJPreferenceStore.set(.off, for: key, in: database)
    #expect(try DJPreferenceStore.preference(for: key, in: database) == .off)
    try DJPreferenceStore.set(.asDefault, for: key, in: database)
    #expect(try DJPreferenceStore.preference(for: key, in: database) == .asDefault)
    let rowCount = try database.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM djPreference") }
    #expect(rowCount == 0)
  }

  @Test
  func v4MigrationRunsOnARecordedV3Database() throws {
    let database = try DatabaseQueue()
    var v3 = DatabaseMigrator()
    for migration in ["v1 shelf cache", "v2 catchup cache", "v3 catchup marks"] {
      v3.registerMigration(migration) { db in
        if migration == "v1 shelf cache" {
          try db.execute(sql: "CREATE TABLE cachedLibraryPlaylist (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL)")
        }
      }
    }
    try v3.migrate(database)

    try MobileDatabase.migrate(database)

    let columns = try database.read { try Row.fetchAll($0, sql: "PRAGMA table_info(djPreference)") }
    #expect(columns.map { $0["name"] as String } == ["key", "preference"])
  }

  @Test
  func v6MigrationChangesStoredOnToShort() throws {
    let database = try DatabaseQueue()
    var v5 = DatabaseMigrator()
    for migration in ["v1 shelf cache", "v2 catchup cache", "v3 catchup marks", "v4 dj preferences",
      "v5 library playlist metadata"] {
      v5.registerMigration(migration) { _ in }
    }
    try v5.migrate(database)
    try database.write { db in
      try db.execute(sql: "CREATE TABLE djPreference (key TEXT PRIMARY KEY NOT NULL, preference TEXT NOT NULL)")
      try db.execute(sql: "INSERT INTO djPreference (key, preference) VALUES ('playlist:old', 'on')")
    }
    try MobileDatabase.migrate(database)
    #expect(try DJPreferenceStore.preference(for: .playlist("old"), in: database) == .short)
  }

  @Test
  func pendingLiveMigrationBacksUpBeforeCreatingThePreferenceTable() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "mobile-db-\(UUID().uuidString)")
    let path = root.appending(path: "VinylFeverMobile.sqlite").path(percentEncoded: false)
    let backupDirectory = root.appending(path: "Backups").path(percentEncoded: false)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let database = try DatabaseQueue(path: path)
    var v3 = DatabaseMigrator()
    for migration in ["v1 shelf cache", "v2 catchup cache", "v3 catchup marks"] {
      v3.registerMigration(migration) { db in
        if migration == "v1 shelf cache" {
          try db.execute(sql: "CREATE TABLE cachedLibraryPlaylist (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL)")
        }
      }
    }
    try v3.migrate(database)
    try database.close()

    let migrated = try MobileDatabase.openThrowing(path: path, backupDirectory: backupDirectory)
    let backups = try FileManager.default.contentsOfDirectory(atPath: backupDirectory)
    #expect(backups.count == 1)
    let backup = try DatabaseQueue(path: URL(fileURLWithPath: backupDirectory).appending(path: backups[0]).path)
    let oldTable = try backup.read {
      try String.fetchOne($0, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'djPreference'")
    }
    let newTable = try migrated.read {
      try String.fetchOne($0, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'djPreference'")
    }
    #expect(oldTable == nil)
    #expect(newTable == "djPreference")
    try backup.close()
    try migrated.close()
    try FileManager.default.removeItem(at: root)
  }

  private func playlist(id: String, kind: String) -> PlaylistShelfPlaylist {
    let batch = RecommendationBatch(kind: kind, recordedAt: Date(timeIntervalSince1970: 1),
      host: "Mini", playlist: id, tracks: [])
    return PlaylistShelfPlaylist(id: id, batch: batch, stagedDate: "Today", songCount: 0,
      newSongCount: 0, songs: [])
  }
}
