import Foundation
import UniformTypeIdentifiers

enum RecentShowFolders {
  /// M28 S4's Open Recent menu is explicitly capped at the last ten folders.
  static let capacity = 10

  static func record(_ path: String, in paths: [String]) -> [String] {
    ([path] + paths.filter { $0 != path }).prefix(capacity).map { $0 }
  }

  static func available(_ paths: [String], isDirectory: (URL) -> Bool) -> [URL] {
    paths.compactMap { path in
      let url = URL(fileURLWithPath: path, isDirectory: true)
      return isDirectory(url) ? url : nil
    }
  }

  static func pruned(_ paths: [String], isDirectory: (URL) -> Bool) -> [String] {
    paths.filter { isDirectory(URL(fileURLWithPath: $0, isDirectory: true)) }
  }

  static func clear() -> [String] {
    []
  }
}

enum LiveShowDrop: Equatable {
  case showFolder(URL)
  case setlist(URL)
  case cover(URL)

  static func route(_ url: URL, isDirectory: (URL) -> Bool) -> Self? {
    if isDirectory(url) { return .showFolder(url) }
    if url.pathExtension.caseInsensitiveCompare("txt") == .orderedSame { return .setlist(url) }
    if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) { return .cover(url) }
    return nil
  }
}
