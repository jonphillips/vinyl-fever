import Dependencies
import Foundation

public struct SetlistParser: Sendable {
  @Dependency(\.uuid) private var uuid

  public init() {
  }

  public func parse(_ input: String) -> SetlistDraft {
    var tags = ShowTags()
    var tracks: [SetlistTrack] = []
    var explicitTags: Set<String> = []

    for rawLine in input.normalizedSetlistLines {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty else {
        continue
      }

      if applyTag(line, to: &tags, explicitTags: &explicitTags) {
        continue
      }

      guard let title = trackTitle(from: line) else {
        continue
      }
      tracks.append(SetlistTrack(id: uuid(), title: title))
    }

    let explicit = tags
    tags = tags.fillingFieldsFromAlbum()
    if explicitTags.contains("LOCATION") { tags.location = explicit.location }
    if explicitTags.contains("VENUE") { tags.venue = explicit.venue }
    return SetlistDraft(tags: tags, tracks: tracks)
  }

  private func applyTag(_ line: String, to tags: inout ShowTags, explicitTags: inout Set<String>) -> Bool {
    guard let delimiter = line.firstIndex(of: ":") else {
      return false
    }

    let key = line[..<delimiter]
      .trimmingCharacters(in: .whitespaces)
      .uppercased()
      .filter { !$0.isWhitespace }
    let value = String(line[line.index(after: delimiter)...])
    // Left blank, these say nothing, so the album line can still fill them.
    if ["SOURCE", "VENUE", "LOCATION"].contains(key), value.allSatisfy(\.isWhitespace) { return true }

    switch key {
    case "ARTIST":
      tags.artist = Field(value)
    case "ALBUM":
      tags.album = Field(value)
      // Recover the `(Source)` suffix the format embeds in the ALBUM line (e.g.
      // `… - Logo (FM)`) into the first-class source field, so a re-parsed
      // `setlist.txt` carries its source through instead of resetting to unknown.
      if !explicitTags.contains("SOURCE"), let source = sourceToken(fromAlbum: value) {
        tags.source = field(source, unknown: ["unknown"])
      }
    case "SOURCE":
      explicitTags.insert(key)
      tags.source = field(value, unknown: ["unknown"])
    case "ALBUMARTIST":
      tags.albumArtist = Field(value)
    case "DATE":
      tags.date = DateField(isoString: value)
    case "VENUE":
      explicitTags.insert(key)
      tags.venue = field(value, unknown: ["Unknown Venue"])
    case "LOCATION":
      explicitTags.insert(key)
      tags.location = field(value, unknown: ["Unknown Location", "Unknown City"])
    default:
      return false
    }

    return true
  }

  private func field(_ value: String, unknown: [String]) -> Field {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return unknown.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ? .unknown : Field(trimmed)
  }

  /// The source token from an ALBUM value's trailing parenthetical, if any. Uses the
  /// last `(…)` group — a live show may carry a qualifier before it (e.g.
  /// `… (1st Set) (SBD)`) — and ignores the `(Compilation)` marker, which is not a
  /// recording source.
  private func sourceToken(fromAlbum album: String) -> String? {
    guard
      let close = album.lastIndex(of: ")"),
      let open = album[..<close].lastIndex(of: "(")
    else {
      return nil
    }
    let inner = album[album.index(after: open)..<close]
      .trimmingCharacters(in: .whitespaces)
    guard !inner.isEmpty, inner.lowercased() != "compilation" else {
      return nil
    }
    return inner
  }

  private func trackTitle(from line: String) -> String? {
    guard !isSeparator(line) else {
      return nil
    }

    if let numberedTitle = numberedTrackTitle(from: line) {
      if let title = cleanedTitle(numberedTitle) {
        return title
      }
      return numberedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : nil
    }

    guard !isStructuralHeader(line) else {
      return nil
    }

    return cleanedTitle(line)
  }

  private func numberedTrackTitle(from line: String) -> String? {
    var index = line.startIndex

    if line[index].lowercased() == "d" {
      let afterD = line.index(after: index)
      var scan = afterD
      while scan < line.endIndex, line[scan].isNumber {
        scan = line.index(after: scan)
      }
      if scan < line.endIndex, line[scan].lowercased() == "t", scan > afterD {
        index = line.index(after: scan)
      }
    }

    let numberStart = index
    while index < line.endIndex, line[index].isNumber {
      index = line.index(after: index)
    }

    guard index > numberStart else {
      return nil
    }

    let digitCount = line.distance(from: numberStart, to: index)
    guard (1...3).contains(digitCount) else {
      return nil
    }

    if index == line.endIndex {
      return nil
    }

    let separator = line[index]
    if separator == "." || separator == ")" {
      let titleStart = line.index(after: index)
      return String(line[titleStart...])
    }

    if separator.isWhitespace, digitCount > 1, line[numberStart] == "0" {
      return String(line[index...])
    }

    return nil
  }

  private func cleanedTitle(_ title: String) -> String? {
    let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned.isEmpty ? nil : cleaned
  }

  private func isSeparator(_ line: String) -> Bool {
    let characters = line.filter { !$0.isWhitespace }
    guard characters.count >= 3 else {
      return false
    }
    return characters.allSatisfy { $0 == "-" || $0 == "=" || $0 == "_" || $0 == "*" }
  }

  private func isStructuralHeader(_ line: String) -> Bool {
    let normalized = line
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased()
      .replacingOccurrences(of: ":", with: "")

    if normalized == "DISC ONE"
      || normalized == "DISC TWO"
      || normalized == "DISC THREE"
      || normalized == "CD ONE"
      || normalized == "CD TWO"
      || normalized == "SET ONE"
      || normalized == "SET TWO"
      || normalized == "SET THREE"
      || normalized == "SET I"
      || normalized == "SET II"
      || normalized == "ENCORE"
    {
      return true
    }

    return hasStructuralPrefix(normalized, prefix: "DISC ")
      || hasStructuralPrefix(normalized, prefix: "DISC")
      || hasStructuralPrefix(normalized, prefix: "CD ")
      || hasStructuralPrefix(normalized, prefix: "SET ")
      || hasStructuralPrefix(normalized, prefix: "ENCORE ")
      || hasStructuralPrefix(normalized, prefix: "END OF PART ")
  }

  private func hasStructuralPrefix(_ value: String, prefix: String) -> Bool {
    guard value.hasPrefix(prefix) else {
      return false
    }
    let remainder = value.dropFirst(prefix.count)
    return !remainder.isEmpty && remainder.allSatisfy { $0.isNumber }
  }
}

private extension String {
  var normalizedSetlistLines: [String] {
    replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map { line in
        String(line).trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
      }
  }
}
