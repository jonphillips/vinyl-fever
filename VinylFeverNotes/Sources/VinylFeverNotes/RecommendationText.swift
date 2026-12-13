import Foundation

public enum RecommendationTextPart: Equatable, Sendable {
  case text(String)
  case link(URL, label: String)
}

public enum RecommendationText {
  public static func parts(_ text: String) -> [RecommendationTextPart] {
    components(text).map { component in
      switch component {
      case let .text(value): .text(value)
      case let .link(url, label, _): .link(url, label: label)
      }
    }
  }

  public static func attributed(_ text: String) -> AttributedString {
    var result = AttributedString()
    for part in parts(text) {
      switch part {
      case let .text(value):
        result.append(AttributedString(value))
      case let .link(url, label):
        var linkedLabel = AttributedString(label)
        linkedLabel.link = url
        result.append(linkedLabel)
      }
    }
    return result
  }

  public static func spoken(_ text: String) -> String {
    let parsed = parts(text)
    guard parsed.contains(where: { if case .link = $0 { true } else { false } }) else { return text }
    let prose = parsed.compactMap { part -> String? in
      guard case let .text(value) = part else { return nil }
      return value
    }.joined()
    return prose
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"\s+([.,;:])"#, with: "$1", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public static func proseCount(_ text: String) -> Int {
    let parsed = parts(text)
    return parsed.enumerated().reduce(into: 0) { count, element in
      guard case let .text(value) = element.element else { return }
      let followsLink = element.offset > parsed.startIndex && isLink(parsed[element.offset - 1])
      let precedesLink = element.offset + 1 < parsed.endIndex && isLink(parsed[element.offset + 1])
      var lowerBound = value.startIndex
      var upperBound = value.endIndex
      if followsLink {
        while lowerBound < upperBound, value[lowerBound].isWhitespace {
          lowerBound = value.index(after: lowerBound)
        }
      }
      if precedesLink {
        while lowerBound < upperBound, value[value.index(before: upperBound)].isWhitespace {
          upperBound = value.index(before: upperBound)
        }
      }
      count += value[lowerBound..<upperBound].count
    }
  }

  private static func isLink(_ part: RecommendationTextPart) -> Bool {
    if case .link = part { true } else { false }
  }

  /// Keeps at most `characterLimit` prose characters and appends each detected URL intact.
  public static func truncatingProse(_ text: String, to characterLimit: Int) -> String {
    let parsed = components(text)
    var prose = ""
    var urls: [String] = []
    for component in parsed {
      switch component {
      case let .text(value): prose += value
      case let .link(_, _, source): urls.append(source)
      }
    }
    let prefix = String(prose.prefix(max(0, characterLimit)))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return ([prefix].filter { !$0.isEmpty } + urls).joined(separator: " ")
  }

  private enum Component {
    case text(String)
    case link(URL, label: String, source: String)
  }

  private static func components(_ text: String) -> [Component] {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
      return [.text(text)]
    }
    let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
    let matches = detector.matches(in: text, range: fullRange)
    var result: [Component] = []
    var cursor = text.startIndex

    for match in matches {
      guard let range = Range(match.range, in: text), match.url != nil
      else { continue }
      let source = String(text[range])
      guard source.lowercased().hasPrefix("http://") || source.lowercased().hasPrefix("https://") else { continue }

      var linkEnd = range.upperBound
      while linkEnd > range.lowerBound, ".,!?;:".contains(text[text.index(before: linkEnd)]) {
        linkEnd = text.index(before: linkEnd)
      }
      guard linkEnd > range.lowerBound else { continue }
      let linkRange = range.lowerBound..<linkEnd
      let linkSource = String(text[linkRange])
      guard let url = URL(string: linkSource), let host = url.host else { continue }

      if cursor < linkRange.lowerBound {
        result.append(.text(String(text[cursor..<linkRange.lowerBound])))
      }
      let label = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
      result.append(.link(url, label: label, source: linkSource))
      cursor = linkRange.upperBound
    }

    if cursor < text.endIndex { result.append(.text(String(text[cursor...]))) }
    return result.isEmpty ? [.text(text)] : result
  }
}
