import Foundation

/// Deterministic fallback titles for a scanned show when there is no usable setlist.
public enum FilenameTitles {
  public static func titles(for files: [ScannedAudioFile]) -> [String] {
    files.map { title(from: $0.url.lastPathComponent) }
  }

  private static func title(from filename: String) -> String {
    let stem = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
    if stem.range(of: #"(?i)^track\s*\d+$"#, options: .regularExpression) != nil
      || stem.range(of: #"^\d+$"#, options: .regularExpression) != nil
    {
      return ""
    }

    let prefixes = [
      #"(?i)^d\d+t\d+\s*"#,
      #"^\d+-\d+\s*"#,
      #"^\d+\s*(?:-\s*|\.\s+|\s+)"#,
    ]
    for pattern in prefixes {
      guard let range = stem.range(of: pattern, options: .regularExpression) else { continue }
      return String(stem[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return stem.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
