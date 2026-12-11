import Foundation
import Testing
@testable import VinylFever

@Suite
struct LiveShowCommandsTests {
  @Test
  func recentFoldersAreNewestFirstDeduplicatedAndCapped() {
    let existing = (0..<12).map { "/Shows/\($0)" }
    let recorded = RecentShowFolders.record("/Shows/4", in: existing)
    #expect(recorded.first == "/Shows/4")
    #expect(recorded.count == 10)
    #expect(recorded.filter { $0 == "/Shows/4" }.count == 1)
    #expect(recorded.last == "/Shows/9")
  }

  @Test
  func missingRecentFoldersArePrunedAndClearEmptiesTheList() {
    let urls = RecentShowFolders.available(["/Shows/a", "/gone", "/Shows/b"]) {
      $0.path.hasPrefix("/Shows/")
    }
    #expect(urls.map(\.path) == ["/Shows/a", "/Shows/b"])
    #expect(RecentShowFolders.clear().isEmpty)
  }

  @Test
  func routesFolderTextAndImageDropsAndIgnoresOtherFiles() {
    let folder = URL(fileURLWithPath: "/Shows/Live", isDirectory: true)
    let text = URL(fileURLWithPath: "/Shows/setlist.TXT")
    let image = URL(fileURLWithPath: "/Shows/cover.jpg")
    let other = URL(fileURLWithPath: "/Shows/readme.md")
    let isDirectory: (URL) -> Bool = { $0 == folder }

    #expect(LiveShowDrop.route(folder, isDirectory: isDirectory) == .showFolder(folder))
    #expect(LiveShowDrop.route(text, isDirectory: isDirectory) == .setlist(text))
    #expect(LiveShowDrop.route(image, isDirectory: isDirectory) == .cover(image))
    #expect(LiveShowDrop.route(other, isDirectory: isDirectory) == nil)
  }
}
