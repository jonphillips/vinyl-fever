import Dependencies
import Foundation
import Observation
import SQLiteData
import VinylFeverCore

@MainActor
@Observable
final class CollectionsCopyModel: Identifiable {
  enum State: Equatable {
    case choosing
    case loading
    case previewed(CollectionsCopyPreview)
    case copied(CollectionsCopyCounts)
    case failed(String)
  }

  let backups: [OtherMacBackup]
  var selectedBackup: OtherMacBackup?
  private(set) var state: State = .choosing

  @ObservationIgnored @Dependency(\.collectionsCopyClient) private var client
  @ObservationIgnored @Dependency(\.date) private var date
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored private var previewGeneration = 0

  init(backups: [OtherMacBackup]) {
    self.backups = backups
  }

  var isCopyEnabled: Bool {
    guard case let .previewed(preview) = state else { return false }
    return preview.newHere.total > 0
  }

  var isStale: Bool {
    guard let selectedBackup,
      let backupDate = Self.date(from: selectedBackup.date)
    else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let backupDay = calendar.startOfDay(for: backupDate)
    let today = calendar.startOfDay(for: date())
    return (calendar.dateComponents([.day], from: backupDay, to: today).day ?? 0) > 7
  }

  func backupTitle(_ backup: OtherMacBackup) -> String {
    let displayedDate = Self.date(from: backup.date)?.formatted(date: .abbreviated, time: .omitted) ?? backup.date
    return "\(backup.host) — \(displayedDate)"
  }

  func countsDescription(_ counts: CollectionsCopyCounts) -> String {
    [
      countDescription(counts.collections, singular: "collection", plural: "collections"),
      countDescription(counts.policies, singular: "policy", plural: "policies"),
      countDescription(counts.recipes, singular: "recipe", plural: "recipes"),
      countDescription(counts.artistAliases, singular: "artist alias", plural: "artist aliases"),
      countDescription(counts.sourceLabels, singular: "source label", plural: "source labels"),
    ].joined(separator: ", ")
  }

  func select(_ backup: OtherMacBackup?) async {
    guard selectedBackup != backup || isRetryable else { return }
    selectedBackup = backup
    guard let backup else {
      previewGeneration += 1
      state = .choosing
      return
    }
    previewGeneration += 1
    await loadPreview(from: backup, generation: previewGeneration)
  }

  func retryPreview() async {
    guard let selectedBackup else { return }
    previewGeneration += 1
    await loadPreview(from: selectedBackup, generation: previewGeneration)
  }

  func copy() async {
    guard isCopyEnabled, let backup = selectedBackup else { return }
    state = .loading
    let startedAt = date()
    do {
      try await client.makePreCopyBackup()
      let counts = try await client.copy(backup.url)
      let summary = "Copied \(countsDescription(counts)) from \(backup.host) (\(backup.date))."
      let run = RunRecord(
        id: uuid(),
        showRootPath: backup.url.path(percentEncoded: false),
        kind: .collectionsCopy,
        startedAt: startedAt,
        finishedAt: date(),
        command: "Copy collections from \(backup.host) backup dated \(backup.date)",
        exitSummary: summary
      )
      try await client.logRun(run)
      state = .copied(counts)
    } catch {
      state = .failed(error.localizedDescription)
    }
  }

  private var isRetryable: Bool {
    if case .failed = state { return true }
    return false
  }

  private func loadPreview(from backup: OtherMacBackup, generation: Int) async {
    state = .loading
    do {
      let preview = try await client.preview(backup.url)
      guard previewGeneration == generation else { return }
      state = .previewed(preview)
    } catch {
      guard previewGeneration == generation else { return }
      state = .failed(error.localizedDescription)
    }
  }

  private func countDescription(_ count: Int, singular: String, plural: String) -> String {
    "\(count) \(count == 1 ? singular : plural)"
  }

  private static func date(from day: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = .gmt
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: day)
  }
}

struct CollectionsCopyClient: Sendable {
  var preview: @Sendable (_ sourceURL: URL) async throws -> CollectionsCopyPreview
  var makePreCopyBackup: @Sendable () async throws -> Void
  var copy: @Sendable (_ sourceURL: URL) async throws -> CollectionsCopyCounts
  var logRun: @Sendable (_ run: RunRecord) async throws -> Void
}

extension CollectionsCopyClient: TestDependencyKey {
  static var testValue: Self {
    Self(
      preview: { _ in throw UnimplementedCollectionsCopyClientError() },
      makePreCopyBackup: { throw UnimplementedCollectionsCopyClientError() },
      copy: { _ in throw UnimplementedCollectionsCopyClientError() },
      logRun: { _ in throw UnimplementedCollectionsCopyClientError() }
    )
  }
}

private struct UnimplementedCollectionsCopyClientError: Error {}

extension CollectionsCopyClient: DependencyKey {
  static var liveValue: Self {
    @Dependency(\.defaultDatabase) var database
    let operations = CollectionsCopyOperations(database: database)
    return Self(
      preview: { try await operations.preview($0) },
      makePreCopyBackup: { try await operations.makePreCopyBackup() },
      copy: { try await operations.copy($0) },
      logRun: { try await operations.logRun($0) }
    )
  }
}

private actor CollectionsCopyOperations {
  private let database: any DatabaseWriter

  init(database: any DatabaseWriter) {
    self.database = database
  }

  func preview(_ sourceURL: URL) throws -> CollectionsCopyPreview {
    try CollectionsCopy.preview(from: sourceURL, into: database)
  }

  func makePreCopyBackup() throws {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let backupDirectory = support.appending(path: "VinylFever/Backups", directoryHint: .isDirectory)
    try VinylFeverDatabase.makeBackup(of: database, in: backupDirectory.path(percentEncoded: false))
  }

  func copy(_ sourceURL: URL) throws -> CollectionsCopyCounts {
    try CollectionsCopy.copy(from: sourceURL, into: database)
  }

  func logRun(_ run: RunRecord) async throws {
    try await database.write { db in try RunRecord.upsert { run }.execute(db) }
  }
}

extension DependencyValues {
  var collectionsCopyClient: CollectionsCopyClient {
    get { self[CollectionsCopyClient.self] }
    set { self[CollectionsCopyClient.self] = newValue }
  }
}
