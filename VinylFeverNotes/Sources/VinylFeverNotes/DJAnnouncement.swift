import Foundation

public enum DJAnnouncement {
  public static func text(title: String, artist: String, album: String?, releaseYear: Int?, commentary: String? = nil) -> String {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"\s*(?:\[[^\]]*\]|\(feat\.[^\)]*\))$"#, with: "", options: [.regularExpression, .caseInsensitive])
    let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let album = album?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
      of: #"\s+-\s+(Single|EP|The Album)$"#, with: "", options: [.regularExpression, .caseInsensitive]
    )
    let normalizedAlbum = album.map { value in
      value
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var sentence = "\(title), by \(artist)"
    if let album, !album.isEmpty, album.count < 40, normalizedAlbum?.caseInsensitiveCompare(title) != .orderedSame {
      if let releaseYear { sentence += ", from the \(releaseYear) album \(album)" }
      else { sentence += ", from the album \(album)" }
    }
    sentence += "."
    if let commentary = commentary?.trimmingCharacters(in: .whitespacesAndNewlines), !commentary.isEmpty {
      sentence += " \(commentary)"
    }
    return sentence
  }
}

public enum DJCommentary {
  public static func text(for song: PlaylistShelfSong, isWeekly: Bool) -> String? {
    let note = isWeekly ? song.note?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    let paragraph = song.paragraph?.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = [note, paragraph].compactMap { value in
      value.map(RecommendationText.spoken)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .flatMap { $0.isEmpty ? nil : $0 }
    }
    guard !parts.isEmpty else { return nil }
    return parts.joined(separator: " ")
  }
}
