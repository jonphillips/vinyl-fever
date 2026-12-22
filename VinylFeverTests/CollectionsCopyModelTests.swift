import Dependencies
import Foundation
import Testing
import VinylFeverCore

@testable import VinylFever

@MainActor
@Suite(.serialized)
struct CollectionsCopyModelTests {
  @Test("select loads one preview and enters previewed with its counts")
  func selectionLoadsPreviewOnce() async {
    let backup = Self.backup()
    let preview = Self.preview(newHere: CollectionsCopyCounts(collections: 1, policies: 1))
    let recorder = CopyClientRecorder()
    let model = Self.model(backups: [backup], recorder: recorder, preview: preview)

    await model.select(backup)
    await model.select(backup)

    #expect(model.state == .previewed(preview))
    #expect(await recorder.previewCount == 1)
  }

  @Test("Copy remains disabled when the preview has nothing new")
  func copyDisabledWhenNothingNew() async {
    let backup = Self.backup()
    let model = Self.model(backups: [backup], recorder: CopyClientRecorder(), preview: Self.preview(newHere: .init()))

    await model.select(backup)

    #expect(model.selectedBackup?.host == "Other_Mac")
    #expect(model.selectedBackup?.date == "2026-12-11")
    #expect(model.backupTitle(backup) == "Other_Mac — \(Self.date("2026-12-11").formatted(date: .abbreviated, time: .omitted))")
    #expect(model.state == .previewed(Self.preview(newHere: .init())))
    #expect(!model.isCopyEnabled)
  }

  @Test("backup staleness changes after seven days using the injected date")
  func staleThreshold() {
    let backup = Self.backup(date: "2026-12-04")
    let sevenDays = Self.date("2026-12-11")
    let eightDays = Self.date("2026-12-12")
    let freshModel = Self.model(backups: [backup], now: sevenDays)
    let staleModel = Self.model(backups: [backup], now: eightDays)
    freshModel.selectedBackup = backup
    staleModel.selectedBackup = backup

    #expect(!freshModel.isStale)
    #expect(staleModel.isStale)
  }

  @Test("copy backs up before copying and logging, pluralizes counts, and enters copied")
  func copyOrderAndResult() async {
    let backup = Self.backup()
    let counts = CollectionsCopyCounts(collections: 2, policies: 1, recipes: 1, artistAliases: 3, sourceLabels: 1)
    let recorder = CopyClientRecorder()
    let model = Self.model(backups: [backup], recorder: recorder, preview: Self.preview(newHere: counts))

    await model.select(backup)
    #expect(model.isCopyEnabled)
    await model.copy()

    #expect(model.state == .copied(counts))
    #expect(await recorder.events == ["backup", "copy", "log"])
    #expect(await recorder.loggedRun?.exitSummary == "Copied 2 collections, 1 policy, 1 recipe, 3 artist aliases, 1 source label from Other_Mac (2026-12-11).")
    #expect(model.countsDescription(CollectionsCopyCounts(policies: 1, recipes: 1)) == "0 collections, 1 policy, 1 recipe, 0 artist aliases, 0 source labels")
  }

  @Test("a preview error enters failed")
  func previewFailure() async {
    let backup = Self.backup()
    let client = CollectionsCopyClient(
      preview: { _ in throw PreviewFailure.failed },
      makePreCopyBackup: {},
      copy: { _ in .init() },
      logRun: { _ in }
    )
    let model = withDependencies {
      $0.collectionsCopyClient = client
    } operation: {
      CollectionsCopyModel(backups: [backup])
    }

    await model.select(backup)

    guard case let .failed(message) = model.state else {
      Issue.record("Expected the preview failure state")
      return
    }
    #expect(message == PreviewFailure.failed.localizedDescription)
  }

  private static func model(
    backups: [OtherMacBackup],
    recorder: CopyClientRecorder = CopyClientRecorder(),
    preview: CollectionsCopyPreview = preview(newHere: .init()),
    now: Date = date("2026-12-11")
  ) -> CollectionsCopyModel {
    withDependencies {
      $0.date.now = now
      $0.uuid = .incrementing
      $0.collectionsCopyClient = CollectionsCopyClient(
        preview: { _ in await recorder.recordPreview(); return preview },
        makePreCopyBackup: { await recorder.record("backup") },
        copy: { _ in await recorder.record("copy"); return preview.newHere },
        logRun: { run in await recorder.record("log", run: run) }
      )
    } operation: {
      CollectionsCopyModel(backups: backups)
    }
  }

  private static func backup(date: String = "2026-12-11") -> OtherMacBackup {
    OtherMacBackup(host: "Other_Mac", date: date, url: URL(filePath: "/tmp/Other_Mac/VinylFever-\(date).sqlite"))
  }

  private static func preview(newHere: CollectionsCopyCounts) -> CollectionsCopyPreview {
    CollectionsCopyPreview(available: newHere, newHere: newHere)
  }

  private static func date(_ day: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: day)!
  }
}

private enum PreviewFailure: LocalizedError {
  case failed
  var errorDescription: String? { "Preview failed" }
}

private actor CopyClientRecorder {
  private(set) var events: [String] = []
  private(set) var previewCount = 0
  private(set) var loggedRun: RunRecord?

  func recordPreview() {
    previewCount += 1
  }

  func record(_ event: String, run: RunRecord? = nil) {
    events.append(event)
    if let run { loggedRun = run }
  }
}
