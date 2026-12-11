import Foundation
import GRDB
import SQLiteData

public struct CollectionsCopyCounts: Equatable, Sendable {
  public var collections: Int = 0
  public var policies: Int = 0
  public var recipes: Int = 0
  public var artistAliases: Int = 0
  public var sourceLabels: Int = 0

  public init(collections: Int = 0, policies: Int = 0, recipes: Int = 0, artistAliases: Int = 0, sourceLabels: Int = 0) {
    self.collections = collections
    self.policies = policies
    self.recipes = recipes
    self.artistAliases = artistAliases
    self.sourceLabels = sourceLabels
  }

  public var total: Int { collections + policies + recipes + artistAliases + sourceLabels }
}

public struct CollectionsCopyPreview: Equatable, Sendable {
  public var available: CollectionsCopyCounts
  public var newHere: CollectionsCopyCounts

  public init(available: CollectionsCopyCounts, newHere: CollectionsCopyCounts) {
    self.available = available
    self.newHere = newHere
  }
}

public enum CollectionsCopyError: Error, LocalizedError {
  case newerBackup

  public var errorDescription: String? {
    switch self {
    case .newerBackup: "That Mac's backup is from a newer Vinyl Fever. Update this Mac first."
    }
  }
}

/// Imports configuration from another Mac while preserving every local row.
/// The source is staged and migrated in a temporary copy before any reads occur.
public enum CollectionsCopy {
  public static func preview(from sourceURL: URL, into target: any DatabaseWriter) throws -> CollectionsCopyPreview {
    try withMigratedCopy(of: sourceURL) { migratedURL in
      // Not `read`: a pool reader runs inside a transaction, where DETACH fails and
      // leaves `source` attached to that connection, so the next preview can't ATTACH.
      try target.writeWithoutTransaction { db in
        try withAttached(migratedURL, to: db) {
          CollectionsCopyPreview(available: try counts(in: db, schema: "source"), newHere: try newCounts(in: db))
        }
      }
    }
  }

  @discardableResult
  public static func copy(from sourceURL: URL, into target: any DatabaseWriter) throws -> CollectionsCopyCounts {
    try withMigratedCopy(of: sourceURL) { migratedURL in
      try target.writeWithoutTransaction { targetDB in
        try withAttached(migratedURL, to: targetDB) {
          var copied = CollectionsCopyCounts()
          try targetDB.inTransaction {
            for table in ["collectionPolicies", "collectionRecipes", "compilationAlbums", "artistAliases"] {
              try targetDB.execute(sql: "INSERT OR IGNORE INTO \(table) SELECT * FROM source.\(table)")
              setCount(Int(targetDB.changesCount), for: table, in: &copied)
            }
            try targetDB.execute(sql: "INSERT OR IGNORE INTO sourceLabels SELECT * FROM source.sourceLabels WHERE isBuiltIn = 0")
            copied.sourceLabels = Int(targetDB.changesCount)
            return .commit
          }
          return copied
        }
      }
    }
  }

  private static func counts(in db: Database, schema: String = "main") throws -> CollectionsCopyCounts {
    CollectionsCopyCounts(
      collections: try count("\(schema).compilationAlbums", in: db),
      policies: try count("\(schema).collectionPolicies", in: db),
      recipes: try count("\(schema).collectionRecipes", in: db),
      artistAliases: try count("\(schema).artistAliases", in: db),
      sourceLabels: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(schema).sourceLabels WHERE isBuiltIn = 0") ?? 0
    )
  }

  private static func newCounts(in db: Database) throws -> CollectionsCopyCounts {
    func missingIDs(_ table: String, filter: String = "") throws -> Int {
      let clause = filter.isEmpty ? "" : " AND \(filter)"
      return try Int.fetchOne(
        db,
        sql: "SELECT COUNT(*) FROM source.\(table) s WHERE NOT EXISTS (SELECT 1 FROM main.\(table) t WHERE t.id = s.id)\(clause)"
      ) ?? 0
    }
    let aliases = try Int.fetchOne(db, sql: """
      SELECT COUNT(*) FROM source.artistAliases s
      WHERE NOT EXISTS (
        SELECT 1 FROM main.artistAliases t
        WHERE t.variant = s.variant AND t.canonical = s.canonical
      )
      AND NOT (s.decision = 'accepted' AND EXISTS (
        SELECT 1 FROM main.artistAliases t WHERE t.variant = s.variant AND t.decision = 'accepted'
      ))
      """) ?? 0
    let labels = try Int.fetchOne(db, sql: """
      SELECT COUNT(*) FROM source.sourceLabels s
      WHERE s.isBuiltIn = 0 AND NOT EXISTS (SELECT 1 FROM main.sourceLabels t WHERE t.id = s.id)
      """) ?? 0
    return CollectionsCopyCounts(
      collections: try missingIDs("compilationAlbums"),
      policies: try missingIDs("collectionPolicies"),
      recipes: try missingIDs("collectionRecipes"),
      artistAliases: aliases,
      sourceLabels: labels
    )
  }

  private static func count(_ table: String, in db: Database) throws -> Int {
    try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
  }

  private static func setCount(_ count: Int, for table: String, in value: inout CollectionsCopyCounts) {
    switch table {
    case "collectionPolicies": value.policies = count
    case "collectionRecipes": value.recipes = count
    case "compilationAlbums": value.collections = count
    case "artistAliases": value.artistAliases = count
    default: break
    }
  }

  private static func withMigratedCopy<Value>(of sourceURL: URL, _ body: (URL) throws -> Value) throws -> Value {
    let temporaryURL = FileManager.default.temporaryDirectory
      .appending(path: "VinylFever-copy-\(UUID().uuidString).sqlite")
    defer {
      for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: temporaryURL.path + suffix) }
    }
    try FileManager.default.copyItem(at: sourceURL, to: temporaryURL)
    let writableCopy = try DatabaseQueue(path: temporaryURL.path)
    var migrator = DatabaseMigrator()
    VinylFeverDatabase.registerMigrations(in: &migrator)
    if try writableCopy.read({ try migrator.hasBeenSuperseded($0) }) { throw CollectionsCopyError.newerBackup }
    try migrator.migrate(writableCopy)

    return try body(temporaryURL)
  }

  private static func withAttached<Value>(_ sourceURL: URL, to db: Database, _ body: () throws -> Value) throws -> Value {
    try db.execute(sql: "ATTACH DATABASE ? AS source", arguments: [sourceURL.path])
    do {
      let value = try body()
      try db.execute(sql: "DETACH DATABASE source")
      return value
    } catch {
      try? db.execute(sql: "DETACH DATABASE source")
      throw error
    }
  }
}
