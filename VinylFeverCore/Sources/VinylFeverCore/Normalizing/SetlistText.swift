import Foundation

/// Renders a `SetlistDraft` into the canonical `setlist.txt` shape
/// (setlist-formatting-rules.md, *Standard Output Shape*). Pure and deterministic —
/// the same renderer drives the preview and the eventual write, so what Jon approves
/// is byte-for-byte what lands on disk.
public enum SetlistText {
  /// Identifies the canonical rendered-setlist shape before invoking the permissive
  /// parser: the first non-blank line is an `ARTIST:` tag and an `ALBUM:` tag comes
  /// before the first track line. Tag lines are recognized by the parser's own keys, so
  /// a track title that contains a colon (`Medley: …`) still counts as a track line.
  public static func isFormatted(_ text: String) -> Bool {
    let lines = text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .split(separator: "\n")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    guard let first = lines.first, tagKey(first) == "ARTIST" else {
      return false
    }
    for line in lines.dropFirst() {
      switch tagKey(line) {
      case "ALBUM": return true
      case .some: continue
      case .none: return false
      }
    }
    return false
  }

  /// The tag keys `SetlistParser` reads, matched the way it matches them: the text
  /// before the first colon, uppercased, with whitespace removed.
  private static let tagKeys: Set<String> = [
    "ARTIST", "ALBUM", "ALBUMARTIST", "DATE", "VENUE", "LOCATION", "SOURCE",
  ]

  private static func tagKey(_ line: String) -> String? {
    guard let colon = line.firstIndex(of: ":") else { return nil }
    let key = line[..<colon].uppercased().filter { !$0.isWhitespace }
    return tagKeys.contains(key) ? key : nil
  }

  /// The composed `ALBUM:` value: `YYYY-MM-DD: Location - Venue (Source)`, with the
  /// documented per-field fallbacks (`Unknown Date`, `Unknown City`, `Unknown Venue`,
  /// `(unknown)`). If the draft already carries an explicit `album` (e.g. a curated
  /// compilation title), that verbatim value wins over composition.
  public static func composedAlbum(_ tags: ShowTags) -> String {
    if case let .value(album) = tags.album {
      return album
    }
    let date = value(tags.date.text, unknown: "Unknown Date")
    let location = value(tags.location.text, unknown: "Unknown City")
    let venue = value(tags.venue.text, unknown: "Unknown Venue")
    return "\(date): \(location) - \(venue) (\(sourceToken(tags.source)))"
  }

  /// The full `setlist.txt`: tags block, one blank line, then track titles. The canonical
  /// output is plain stacked titles; `numbered` preserves blank rows in Working drafts.
  public static func render(_ draft: SetlistDraft, numbered: Bool = false) -> String {
    let tags = draft.tags
    var lines = [
      "ARTIST: \(draft.tags.artist.text)",
      "ALBUM: \(composedAlbum(tags))",
      "ALBUMARTIST: \(draft.tags.albumArtist.text)",
      "DATE: \(value(tags.date.text, unknown: "Unknown Date"))",
      "VENUE: \(value(tags.venue.text, unknown: "Unknown Venue"))",
      "LOCATION: \(value(tags.location.text, unknown: "Unknown Location"))",
    ]
    if numbered {
      lines.append("SOURCE: \(sourceToken(tags.source))")
    }
    lines.append("")
    if numbered {
      let width = max(2, String(draft.tracks.count).count)
      lines += draft.tracks.enumerated().map { index, track in
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = String(format: "%0*d", width, index + 1)
        return title.isEmpty ? "\(number)." : "\(number). \(title)"
      }
    } else {
      lines += draft.tracks
        .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// The bare source token for the `(Source)` suffix — the controlled-vocabulary
  /// token without parentheses, or `unknown` when absent.
  static func sourceToken(_ source: Field) -> String {
    let normalized = SourceLabel.normalizedToken(source.text)
    return normalized.isEmpty ? "unknown" : normalized
  }

  private static func value(_ text: String, unknown: String) -> String {
    text.isEmpty ? unknown : text
  }
}
