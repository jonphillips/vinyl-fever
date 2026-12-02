import Foundation

public struct LyricLine: Equatable, Sendable {
  public var time: TimeInterval
  public var text: String

  public init(time: TimeInterval, text: String) {
    self.time = time
    self.text = text
  }
}

public enum SyncedLyrics {
  public static func parse(_ lrc: String) -> [LyricLine]? {
    let stamp = /\[(\d+):(\d{2})(?:\.(\d{2,3}))?\]/
    var lines: [LyricLine] = []
    for rawLine in lrc.split(whereSeparator: \.isNewline) {
      var remainder = rawLine[...]
      var times: [TimeInterval] = []
      while true {
        remainder = remainder.drop(while: \.isWhitespace)
        guard let match = remainder.prefixMatch(of: stamp) else { break }
        let minutes = TimeInterval(match.1) ?? 0
        let seconds = TimeInterval(match.2) ?? 0
        let fraction: TimeInterval
        if let digits = match.3 {
          fraction = (TimeInterval(digits) ?? 0) / (digits.count == 2 ? 100 : 1_000)
        } else {
          fraction = 0
        }
        times.append(minutes * 60 + seconds + fraction)
        remainder = remainder[match.range.upperBound...]
      }
      guard !times.isEmpty else { continue }
      let text = String(remainder).trimmingCharacters(in: .whitespaces)
      lines.append(contentsOf: times.map { LyricLine(time: $0, text: text) })
    }
    let sorted = lines.sorted { $0.time < $1.time }
    return sorted.isEmpty ? nil : sorted
  }

  public static func currentIndex(at time: TimeInterval, in lines: [LyricLine]) -> Int? {
    lines.lastIndex(where: { $0.time <= time })
  }
}

public struct LRCLIBRecord: Decodable, Equatable, Sendable {
  public var id: Int
  public var trackName: String
  public var artistName: String
  public var albumName: String?
  public var duration: TimeInterval
  public var instrumental: Bool
  public var plainLyrics: String?
  public var syncedLyrics: String?

  public init(id: Int, trackName: String, artistName: String, albumName: String? = nil,
    duration: TimeInterval, instrumental: Bool = false, plainLyrics: String? = nil,
    syncedLyrics: String? = nil) {
    self.id = id
    self.trackName = trackName
    self.artistName = artistName
    self.albumName = albumName
    self.duration = duration
    self.instrumental = instrumental
    self.plainLyrics = plainLyrics
    self.syncedLyrics = syncedLyrics
  }
}

public enum LyricsMatch {
  public static func best(_ records: [LRCLIBRecord], title: String, artist: String,
    duration: TimeInterval?) -> LRCLIBRecord? {
    let key = ListeningTextNormalizer.trackKey(artist: artist, title: title)
    return records.filter { record in
      guard ListeningTextNormalizer.trackKey(artist: record.artistName, title: record.trackName) == key,
        record.hasLyrics else { return false }
      return duration.map { abs(record.duration - $0) <= 2 } ?? true
    }.sorted { lhs, rhs in
      let lhsRank = hasText(lhs.syncedLyrics) ? 0 : hasText(lhs.plainLyrics) ? 1 : 2
      let rhsRank = hasText(rhs.syncedLyrics) ? 0 : hasText(rhs.plainLyrics) ? 1 : 2
      if lhsRank != rhsRank { return lhsRank < rhsRank }
      return abs(lhs.duration - (duration ?? lhs.duration)) < abs(rhs.duration - (duration ?? rhs.duration))
    }.first
  }

  static func hasText(_ value: String?) -> Bool {
    guard let value else { return false }
    return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}

extension LRCLIBRecord {
  /// Synced or plain lyrics with text, or marked instrumental. A record with none is a miss.
  public var hasLyrics: Bool {
    instrumental || LyricsMatch.hasText(syncedLyrics) || LyricsMatch.hasText(plainLyrics)
  }
}
