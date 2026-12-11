import Foundation
import GRDB
import Testing
@testable import VinylFeverCore

struct CollectionsCopyTests {
  @Test("skips an accepted alias when the target already accepts its variant")
  func skipsConflictingAcceptedVariant() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "AliasCopy-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appending(path: "source.sqlite")
    let targetURL = root.appending(path: "target.sqlite")
    do {
      let source = try VinylFeverDatabase.open(path: sourceURL.path)
      try source.write { db in
        try db.execute(sql: "INSERT INTO artistAliases (variant, canonical, decision, decidedAt) VALUES ('variant', 'source-root', 'accepted', '2026-12-11T00:00:00Z')")
      }
    }
    do {
      let target = try VinylFeverDatabase.open(path: targetURL.path)
      try target.write { db in
        try db.execute(sql: "INSERT INTO artistAliases (variant, canonical, decision, decidedAt) VALUES ('variant', 'local-root', 'accepted', '2026-12-10T00:00:00Z')")
      }
      let preview = try CollectionsCopy.preview(from: sourceURL, into: target)
      #expect(preview.newHere.artistAliases == 0)
      #expect(try CollectionsCopy.copy(from: sourceURL, into: target).artistAliases == 0)
      let canonical = try target.read { db in
        try String.fetchOne(db, sql: "SELECT canonical FROM artistAliases WHERE variant = 'variant' AND decision = 'accepted'")
      }
      #expect(canonical == "local-root")
    }
  }

  @Test("a failure partway through collection copying rolls back the earlier inserts")
  func rollsBackPartialCopy() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "RollbackCopy-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appending(path: "source.sqlite")
    let targetURL = root.appending(path: "target.sqlite")
    do {
      let source = try VinylFeverDatabase.open(path: sourceURL.path)
      try source.write { db in
        try db.execute(sql: "INSERT INTO collectionPolicies (id, name) VALUES ('policy', 'Policy')")
        try db.execute(sql: "INSERT INTO compilationAlbums (id, name, album, albumArtist) VALUES ('album', 'Album', 'Album', 'Artist')")
      }
    }
    do {
      let target = try VinylFeverDatabase.open(path: targetURL.path)
      try target.write { db in
        try db.execute(sql: "CREATE TRIGGER reject_album BEFORE INSERT ON compilationAlbums BEGIN SELECT RAISE(ABORT, 'injected failure'); END")
      }
      #expect(throws: (any Error).self) { try CollectionsCopy.copy(from: sourceURL, into: target) }
      let policyCount = try target.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM collectionPolicies") }
      #expect(policyCount == 0)
    }
  }

  @Test("copies configuration rows by id, preserves local values, skips built-ins, and keeps references valid")
  func copiesOnlyNewRows() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "CollectionsCopy-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appending(path: "source.sqlite")
    let targetURL = root.appending(path: "target.sqlite")
    let policyID = UUID().uuidString
    let albumID = UUID().uuidString
    let recipeID = UUID().uuidString

    do {
      let source = try VinylFeverDatabase.open(path: sourceURL.path)
      try source.write { db in
        try db.execute(sql: "INSERT INTO collectionPolicies (id, name, details) VALUES (?, 'Source policy', 'from source')", arguments: [policyID])
        try db.execute(sql: "INSERT INTO collectionRecipes (id, collectionPolicyID, name, pattern) VALUES (?, ?, 'Recipe', 'pattern')", arguments: [recipeID, policyID])
        try db.execute(sql: "INSERT INTO compilationAlbums (id, name, album, albumArtist, collectionPolicyID) VALUES (?, 'New', 'Album', 'Artist', ?)", arguments: [albumID, policyID])
        try db.execute(sql: "INSERT INTO artistAliases (variant, canonical, decision, decidedAt) VALUES ('variant', 'canonical', 'accepted', '2026-12-11T00:00:00Z')")
        try db.execute(sql: "INSERT INTO sourceLabels (id, token, isBuiltIn) VALUES ('custom-label', 'Custom', 0)")
        try db.execute(sql: "INSERT INTO runRecords (id, showRootPath, kind, startedAt) VALUES ('source-run', '/source', 'apply', '2026-12-11T00:00:00Z')")
      }
    }
    do {
      let target = try VinylFeverDatabase.open(path: targetURL.path)
      try target.write { db in
        try db.execute(sql: "INSERT INTO collectionPolicies (id, name, details) VALUES (?, 'Local policy', 'keep local')", arguments: [policyID])
      }

      let preview = try CollectionsCopy.preview(from: sourceURL, into: target)
      #expect(preview.available == CollectionsCopyCounts(collections: 1, policies: 1, recipes: 1, artistAliases: 1, sourceLabels: 1))
      #expect(preview.newHere == CollectionsCopyCounts(collections: 1, policies: 0, recipes: 1, artistAliases: 1, sourceLabels: 1))

      let copied = try CollectionsCopy.copy(from: sourceURL, into: target)
      #expect(copied == CollectionsCopyCounts(collections: 1, policies: 0, recipes: 1, artistAliases: 1, sourceLabels: 1))
      let results = try target.read { db in
        (
          try String.fetchOne(db, sql: "SELECT name FROM collectionPolicies WHERE id = ?", arguments: [policyID]),
          try String.fetchOne(db, sql: "SELECT collectionPolicyID FROM collectionRecipes WHERE id = ?", arguments: [recipeID]),
          try String.fetchOne(db, sql: "SELECT collectionPolicyID FROM compilationAlbums WHERE id = ?", arguments: [albumID]),
          try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sourceLabels WHERE token = 'Custom'"),
          try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sourceLabels WHERE isBuiltIn = 1"),
          try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM runRecords"),
          try String.fetchOne(db, sql: "PRAGMA foreign_key_check")
        )
      }
      #expect(results.0 == "Local policy")
      #expect(results.1 == policyID)
      #expect(results.2 == policyID)
      #expect(results.3 == 1)
      #expect(results.4 == SourceLabel.builtIns.count)
      #expect(results.5 == 0)
      #expect(results.6 == nil)
    }
  }

  @Test("previews can repeat on one database, before and after a copy")
  func repeatsPreview() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "RepeatPreview-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appending(path: "source.sqlite")
    do {
      let source = try VinylFeverDatabase.open(path: sourceURL.path)
      try source.write { db in
        try db.execute(sql: "INSERT INTO collectionPolicies (id, name) VALUES ('policy', 'Policy')")
      }
    }
    let target = try VinylFeverDatabase.open(path: root.appending(path: "target.sqlite").path)
    #expect(try CollectionsCopy.preview(from: sourceURL, into: target).newHere.policies == 1)
    #expect(try CollectionsCopy.preview(from: sourceURL, into: target).newHere.policies == 1)
    #expect(try CollectionsCopy.copy(from: sourceURL, into: target).policies == 1)
    #expect(try CollectionsCopy.preview(from: sourceURL, into: target).newHere.policies == 0)
  }

  @Test("chooses each other Mac's newest correctly named backup and skips this Mac")
  func listsNewestBackups() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "OtherMacBackups-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let own = root.appending(path: DailyBackup.hostFolderName("This Mac"), directoryHint: .isDirectory)
    let other = root.appending(path: "Other_Mac", directoryHint: .isDirectory)
    let empty = root.appending(path: "No_Backups", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    for name in ["VinylFever-2026-12-01.sqlite", "VinylFever-2026-12-09.sqlite", "VinylFever-2026-12-10.db", "other-2026-12-11.sqlite", "VinylFever-2026-99-99.sqlite"] {
      try Data().write(to: other.appending(path: name))
    }
    try Data().write(to: own.appending(path: "VinylFever-2026-12-11.sqlite"))

    let backups = try OtherMacBackups.list(iCloudBackupRoot: root, thisHost: "This Mac")
    #expect(backups.count == 1)
    #expect(backups.first?.host == "Other_Mac")
    #expect(backups.first?.date == "2026-12-09")
    #expect(backups.first?.url.lastPathComponent == "VinylFever-2026-12-09.sqlite")
  }
}
