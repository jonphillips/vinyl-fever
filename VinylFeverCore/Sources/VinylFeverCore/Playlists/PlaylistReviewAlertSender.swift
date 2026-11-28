import Dependencies
import Foundation
import VinylFeverNotes
import VinylFeverListening

public struct PlaylistReviewAlertSender {
  @Dependency(\.playlistInboxClient) private var inbox
  @Dependency(\.playlistCreationClient) private var creations
  @Dependency(\.playlistAlertClient) private var alerts
  private let tasteRootURL: URL

  public init(tasteRootURL: URL = LibraryMCPServer.defaultTasteRootURL) { self.tasteRootURL = tasteRootURL }

  public func sendPendingAlerts() async {
    let log: PlaylistCreationsReadResult
    do { log = try creations.read() }
    catch {
      NSLog("Vinyl Fever could not read playlist alerts: %@", error.localizedDescription)
      return
    }
    let latest = PlaylistCreationsCodec.latestEvents(log.events)
    let events = latest.values.filter { $0.kind == .needsReview }.sorted { $0.at < $1.at }
    let items = (try? inbox.list()) ?? []
    for event in events {
      let eventKey = alertKey(event)
      guard !alerts.hasAttempted(eventKey) else { continue }
      let itemKey = PlaylistCreationsCodec.batchKey(host: event.host, recordedAt: event.recordedAt)
      let total = items.first(where: {
        guard let host = $0.batchHost, let recordedAt = $0.recordedAt else { return false }
        return PlaylistCreationsCodec.batchKey(host: host, recordedAt: recordedAt) == itemKey
      })?.trackCount ?? (event.skipped?.count ?? 0)
      let message = Self.message(for: event, totalSongs: total)
      let phoneNumber = alerts.phoneNumber().trimmingCharacters(in: .whitespacesAndNewlines)
      guard !phoneNumber.isEmpty else {
        NSLog("Vinyl Fever alert: %@", message)
        alerts.markAttempted(eventKey)
        continue
      }
      alerts.markAttempted(eventKey)
      do { try await alerts.send(phoneNumber, message) }
      catch { NSLog("Vinyl Fever could not send a playlist alert: %@", error.localizedDescription) }
    }
  }

  public func sendMissedWeeklyAlertIfNeeded(now: Date = .now, calendar: Calendar = .current) async {
    let exposureFolder = tasteRootURL.appending(path: "exposure", directoryHint: .isDirectory)
    guard let exposureFiles = try? Self.readJSONL(in: exposureFolder) else { return }
    let latest = NewMusicExposureCodec.readFiles(exposureFiles).records.compactMap { record -> NewMusicWeek? in
      if case let .week(week) = record { week } else { nil }
    }.max { $0.lastModifiedDate < $1.lastModifiedDate }
    guard let latest else { return }
    let calendar = calendar
    let startOfFetchedDay = calendar.startOfDay(for: latest.fetchedAt)
    guard let deadline = calendar.nextDate(after: startOfFetchedDay,
      matching: DateComponents(hour: 12, weekday: 7), matchingPolicy: .nextTime), now >= deadline else { return }
    let ledgerFolder = tasteRootURL.appending(path: "recommendations", directoryHint: .isDirectory)
    guard let ledgerFiles = try? Self.readJSONL(in: ledgerFolder) else { return }
    let hasBatch = RecommendationLedgerCodec.readFiles(ledgerFiles).batches.contains {
      $0.kind == "new-music-weekly" && $0.batchDate == latest.lastModifiedDate
    }
    guard !hasBatch else { return }
    let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime]
    let key = "new-music-weekly-missed|\(formatter.string(from: latest.lastModifiedDate))"
    guard !alerts.hasAttempted(key) else { return }
    let message = "New Music Weekly didn't run this week.\nAsk the chat to do this week's New Music Weekly."
    let phoneNumber = alerts.phoneNumber().trimmingCharacters(in: .whitespacesAndNewlines)
    alerts.markAttempted(key)
    guard !phoneNumber.isEmpty else {
      NSLog("Vinyl Fever alert: %@", message)
      return
    }
    do { try await alerts.send(phoneNumber, message) }
    catch { NSLog("Vinyl Fever could not send the New Music Weekly alert: %@", error.localizedDescription) }
  }

  private static func readJSONL(in folder: URL) throws -> [Data] {
    guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
    let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    return try urls.map { url in
      let coordinator = NSFileCoordinator(filePresenter: nil)
      var coordinationError: NSError?
      var result: Result<Data, Error>?
      coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
        result = Result { try Data(contentsOf: coordinatedURL) }
      }
      if let coordinationError { throw coordinationError }
      return try result?.get() ?? Data()
    }
  }

  public static func message(for event: PlaylistCreationEvent, totalSongs: Int) -> String {
    let firstLine: String
    if let error = event.error, event.skipped?.isEmpty != false {
      firstLine = "\(event.playlist): \(error)"
    } else {
      let skipped = event.skipped ?? []
      let found = max(0, totalSongs - skipped.count)
      let names = skipped.prefix(2).map { "\($0.title) — \($0.artist)" }.joined(separator: "; ")
      firstLine = names.isEmpty
        ? "\(event.playlist): \(found) of \(totalSongs) songs found."
        : "\(event.playlist): \(found) of \(totalSongs) songs found. Needs: \(names)."
    }
    return "\(firstLine)\nFinish it in Vinyl Fever on your phone."
  }

  private func alertKey(_ event: PlaylistCreationEvent) -> String {
    let batch = PlaylistCreationsCodec.batchKey(host: event.host, recordedAt: event.recordedAt)
    return "\(batch)|\(event.at.timeIntervalSince1970.bitPattern)"
  }
}
