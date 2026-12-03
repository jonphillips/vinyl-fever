import Foundation

public enum DJAnnouncement {
  public static func text(title: String, artist: String, album: String?, releaseYear: Int?) -> String {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let album = album?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedAlbum = album.map { value in
      value.replacingOccurrences(of: #"\s+-\s+(Single|EP)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var sentence = "\(title), by \(artist)"
    if let album, !album.isEmpty, normalizedAlbum?.caseInsensitiveCompare(title) != .orderedSame {
      if let releaseYear { sentence += ", from the \(releaseYear) album \(album)" }
      else { sentence += ", from the album \(album)" }
    }
    return sentence + "."
  }
}
