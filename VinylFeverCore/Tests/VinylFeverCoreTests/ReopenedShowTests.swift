import Dependencies
import Foundation
import Testing
@testable import VinylFeverCore

@Suite(.serialized, .dependency(\.uuid, .incrementing))
struct ReopenedShowTests {
  /// M28 states that the scan skips top-level Working/ and Output/, so a show can be reopened.
  @Test
  func reopeningAShowAfterBuildingFilesStillSeesOnlyTheOriginals() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    for path in ["show01.flac", "show02.flac", "Working/01 - One.flac", "Working/02 - Two.flac",
      "Output/01 - One.m4a", "Output/02 - Two.m4a"] {
      let url = root.appending(path: path)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: url)
    }
    let folder = try FileSystemClient.liveValue.scanShowFolder(root: root)
    #expect(folder.audioFiles.map(\.sortKey) == ["show01.flac", "show02.flac"])
  }

  /// Jon corrects the source in the inspector; the review is autosaved and read back on reopen.
  @Test
  func correctedSourceSurvivesTheSavedReview() {
    var draft = SetlistParser().parse("""
      ARTIST: Band
      ALBUM: 1996-05-21: Northampton, MA - Pearl Street (SBD)

      Song
      """)
    #expect(draft.tags.source == .value("SBD"))
    draft.tags.source = .value("FM")
    let before = ShowMetadata(tags: draft.tags).albumTitle
    let reopened = SetlistParser().parse(SetlistText.render(draft, numbered: true))
    #expect(reopened.tags.source == .value("FM"))
    #expect(ShowMetadata(tags: reopened.tags).albumTitle == before)
  }

  /// A show with no known place must keep the same album title after it is reopened.
  @Test
  func unknownLocationKeepsTheSameAlbumTitleAfterReopening() {
    let draft = SetlistDraft(
      tags: ShowTags(artist: .value("Band"), date: .iso(year: 1996, month: 5, day: 21), source: .value("FM")),
      tracks: [SetlistTrack(id: UUID(1), title: "Song")])
    let reopened = SetlistParser().parse(SetlistText.render(draft, numbered: true))
    #expect(ShowMetadata(tags: reopened.tags).albumTitle == ShowMetadata(tags: draft.tags).albumTitle)
  }

  @Test
  func clearedSourceOverridesAlbumAndOldReviewsStillReadTheirSource() {
    let old = "ARTIST: Band\nALBUM: 1996-05-21: City - Venue (SBD)\n\nSong\n"
    var draft = SetlistParser().parse(old)
    #expect(draft.tags.source == .value("SBD"))
    draft.tags.source = .unknown
    let reopened = SetlistParser().parse(SetlistText.render(draft, numbered: true))
    #expect(reopened.tags.source == .unknown)
    let reordered = "SOURCE: unknown\n" + old
    #expect(SetlistParser().parse(reordered).tags.source == .unknown)
  }

  @Test
  func clearedLocationAndVenueStayUnknown() {
    var draft = SetlistParser().parse("ARTIST: Band\nALBUM: 1996-05-21: City - Venue (SBD)\n\nSong\n")
    #expect(draft.tags.location != .unknown)
    draft.tags.location = .unknown
    draft.tags.venue = .unknown
    let reopened = SetlistParser().parse(SetlistText.render(draft, numbered: true))
    #expect(reopened.tags.location == .unknown)
    #expect(reopened.tags.venue == .unknown)
  }

  /// A tag left blank says nothing, so the album line still fills it.
  @Test
  func blankTagsAreFilledFromTheAlbumLine() {
    let draft = SetlistParser().parse(
      "ARTIST: Band\nALBUM: 1996-05-21: City - Venue (SBD)\nVENUE:\nLOCATION: \nSOURCE:\n\nSong\n")
    #expect(draft.tags.location == .value("City"))
    #expect(draft.tags.venue == .value("Venue"))
    #expect(draft.tags.source == .value("SBD"))
  }

  private func temporaryDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
  }
}
