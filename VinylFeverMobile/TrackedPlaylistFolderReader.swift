import Foundation
import VinylFeverNotes

struct TrackedPlaylistFolderRead: Sendable {
  var snapshots: [TrackedPlaylistSnapshot]
  var unreadableFileCount: Int
  var totalFileCount: Int
  var vinylFeverNames: Set<String> = []
}

enum TrackedPlaylistFolderReader {
  static func read(folder: URL) -> TrackedPlaylistFolderRead {
    let files = TasteFolderReader.read(folder: folder, subdirectory: "tracked",
      includes: { $0.hasSuffix(".jsonl") }, missingDirectoryIsUnavailable: false,
      emptyDirectoryIsUnavailable: false)
    let records = TrackedPlaylistExposureCodec.readFiles(files.files)
    let recommendations = TasteFolderReader.read(folder: folder, subdirectory: "recommendations",
      includes: { $0.hasSuffix(".jsonl") }, missingDirectoryIsUnavailable: false,
      emptyDirectoryIsUnavailable: false)
    let ledger = RecommendationLedgerCodec.readFiles(recommendations.files)
    return TrackedPlaylistFolderRead(
      snapshots: records.compactMap { if case let .snapshot(value) = $0 { value } else { nil } },
      unreadableFileCount: files.unreadableFileCount + recommendations.unreadableFileCount,
      totalFileCount: files.totalFileCount + recommendations.totalFileCount,
      vinylFeverNames: Set(ledger.batches.compactMap(\.playlist).filter { !$0.isEmpty }))
  }
}
