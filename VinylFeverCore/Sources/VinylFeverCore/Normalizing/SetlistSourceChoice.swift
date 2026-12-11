import Foundation

public struct SetlistSourceCandidate: Equatable, Sendable {
  public var url: URL
  public var text: String

  public init(url: URL, text: String) {
    self.url = url
    self.text = text
  }
}

public enum SetlistSourceChoice: Equatable, Sendable {
  case parse(SetlistSourceCandidate)
  case normalize(SetlistSourceCandidate)
  case filenames

  /// Chooses a source without I/O. `candidates` contains the root `.txt` files and
  /// their already-read contents; the working draft always takes precedence.
  public static func choose(
    workingSetlist: SetlistSourceCandidate?,
    candidates: [SetlistSourceCandidate],
    hasFrontierKey: Bool
  ) -> Self {
    if let workingSetlist {
      return .parse(workingSetlist)
    }
    guard candidates.count == 1, let candidate = candidates.first else {
      return .filenames
    }
    if SetlistText.isFormatted(candidate.text) {
      return .parse(candidate)
    }
    return hasFrontierKey ? .normalize(candidate) : .filenames
  }
}
