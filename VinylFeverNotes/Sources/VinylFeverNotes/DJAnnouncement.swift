import Foundation

public enum DJAnnouncement {
  public static func text(title: String, artist: String, album: String?, releaseYear: Int?) -> String {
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
    if let album, !album.isEmpty, album.count <= 40, normalizedAlbum?.caseInsensitiveCompare(title) != .orderedSame {
      if let releaseYear { sentence += ", from the \(releaseYear) album \(album)" }
      else { sentence += ", from the album \(album)" }
    }
    return sentence + "."
  }
}
