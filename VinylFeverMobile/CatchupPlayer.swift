import Foundation
import MusicKit
import OSLog

struct CatchupSkippedSong: Sendable {
  var id: String
  var title: String
  var error: String
}

enum CatchupPlayResult {
  case started(song: Song, skipped: [CatchupSkippedSong], remaining: [Song])
  case failed(String)
}

struct CatchupPlayer: Sendable {
  private static let batchSize = 10
  private static let startLimit = 3
  private static let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever.mobile",
    category: "playback"
  )

  var client: PlaylistMusicClient

  func start(_ songs: [Song], onSkipped: @MainActor @Sendable (CatchupSkippedSong) -> Void = { _ in }) async -> CatchupPlayResult {
    var skipped: [CatchupSkippedSong] = []
    let startCount = min(Self.startLimit, songs.count)

    for index in 0..<startCount {
      let song = songs[index]
      do {
        try await client.startSong(song, .music)
        return .started(song: song, skipped: skipped, remaining: Array(songs.dropFirst(index + 1)))
      } catch {
        if error is CancellationError || Task.isCancelled { return .failed(error.localizedDescription) }
        let skippedSong = CatchupSkippedSong(
          id: song.id.rawValue,
          title: song.title,
          error: error.localizedDescription
        )
        skipped.append(skippedSong)
        await onSkipped(skippedSong)
        Self.logger.error(
          "Catchup skipped start catalogID=\(skippedSong.id, privacy: .public) title=\(skippedSong.title, privacy: .public) error=\(skippedSong.error, privacy: .public)"
        )
      }
    }

    return .failed(skipped.last?.error ?? "None of these songs are playable in Apple Music.")
  }

  func fill(_ songs: [Song], onSkipped: @MainActor @Sendable (CatchupSkippedSong) -> Void = { _ in }) async -> [CatchupSkippedSong] {
    var appended = 0
    var skipped: [CatchupSkippedSong] = []
    var start = 0

    while start < songs.count, !Task.isCancelled {
      let end = min(start + Self.batchSize, songs.count)
      let batch = Array(songs[start..<end])
      do {
        try await client.appendSongs(batch)
        appended += batch.count
      } catch {
        if error is CancellationError || Task.isCancelled { break }
        for song in batch {
          guard !Task.isCancelled else { break }
          do {
            try await client.appendSongs([song])
            appended += 1
          } catch {
            if error is CancellationError || Task.isCancelled { break }
            let skippedSong = CatchupSkippedSong(id: song.id.rawValue, title: song.title, error: error.localizedDescription)
            skipped.append(skippedSong)
            await onSkipped(skippedSong)
            Self.logger.error(
              "Catchup skipped fill catalogID=\(song.id.rawValue, privacy: .public) title=\(song.title, privacy: .public) error=\(error.localizedDescription, privacy: .public)"
            )
          }
        }
      }
      start = end
    }

    Self.logger.info(
      "Catchup fill appended=\(appended, privacy: .public) skipped=\(skipped.count, privacy: .public)"
    )
    return skipped
  }
}
