import CustomDump
import DependenciesTestSupport
import Foundation
import Testing
@testable import VinylFeverCore

@Suite(.dependency(\.uuid, .incrementing))
struct SetlistTextTests {
  @Test
  func composesAlbumLineFromComponents() {
    let tags = ShowTags(
      date: .iso(year: 1996, month: 5, day: 21),
      venue: .value("Pearl Street Grill"),
      location: .value("Northampton, MA"),
      source: .value("SBD")
    )
    expectNoDifference(
      SetlistText.composedAlbum(tags),
      "1996-05-21: Northampton, MA - Pearl Street Grill (SBD)"
    )
  }

  @Test
  func composesAlbumWithDocumentedUnknownFallbacks() {
    expectNoDifference(
      SetlistText.composedAlbum(ShowTags()),
      "Unknown Date: Unknown City - Unknown Venue (unknown)"
    )
  }

  @Test
  func explicitAlbumOverridesComposition() {
    let tags = ShowTags(album: .value("Christmas & Fan Club Singles 1988-2011 (Compilation)"))
    expectNoDifference(
      SetlistText.composedAlbum(tags),
      "Christmas & Fan Club Singles 1988-2011 (Compilation)"
    )
  }

  @Test
  func rendersCanonicalSetlistFile() {
    let draft = SetlistDraft(
      tags: ShowTags(
        artist: .value("Bruce Hornsby and The Range"),
        albumArtist: .value("Bruce Hornsby"),
        date: .iso(year: 1996, month: 5, day: 21),
        venue: .value("Pearl Street Grill"),
        location: .value("Northampton, MA"),
        source: .value("SBD")
      ),
      tracks: [
        SetlistTrack(id: UUID(1), title: "The Way It Is"),
        SetlistTrack(id: UUID(2), title: "Mandolin Rain", note: "> segue"),
      ]
    )

    expectNoDifference(
      SetlistText.render(draft),
      """
      ARTIST: Bruce Hornsby and The Range
      ALBUM: 1996-05-21: Northampton, MA - Pearl Street Grill (SBD)
      ALBUMARTIST: Bruce Hornsby
      DATE: 1996-05-21
      VENUE: Pearl Street Grill
      LOCATION: Northampton, MA

      The Way It Is
      Mandolin Rain

      """
    )
  }

  @Test
  func recognizesRenderedDrafts() {
    let withSource = SetlistDraft(
      tags: ShowTags(artist: .value("Artist"), venue: .value("Venue"), source: .value("FM")),
      tracks: [SetlistTrack(id: UUID(1), title: "First"), SetlistTrack(id: UUID(2), title: "Second")]
    )
    let withoutSource = SetlistDraft(
      tags: ShowTags(artist: .value("Artist"), album: .value("Album")),
      tracks: [SetlistTrack(id: UUID(3), title: "First"), SetlistTrack(id: UUID(4), title: "Second")]
    )
    let oneTrack = SetlistDraft(
      tags: ShowTags(artist: .value("Artist")),
      tracks: [SetlistTrack(id: UUID(5), title: "Only")]
    )
    #expect(SetlistText.isFormatted(SetlistText.render(withSource)))
    #expect(SetlistText.isFormatted(SetlistText.render(withoutSource)))
    #expect(SetlistText.isFormatted(SetlistText.render(oneTrack)))
  }

  @Test
  func recognizesOnlyTheRenderedHeaderAndOrdering() {
    #expect(SetlistText.isFormatted("ARTIST: Artist\nALBUM: Album\n\nMedley: One / Two"))
    #expect(SetlistText.isFormatted("ARTIST: Artist\nALBUM: Album"))
    #expect(!SetlistText.isFormatted("Trading note\n01 First Song\nALBUM: Late"))
    #expect(!SetlistText.isFormatted("ARTIST: Artist\nFirst Song\nALBUM: Late"))
    #expect(!SetlistText.isFormatted("ARTIST: Artist\nMedley: One / Two\nALBUM: Late"))
    #expect(!SetlistText.isFormatted("ARTIST: Artist\nFirst Song"))
  }

  @Test
  func rawSetlistFixturesAreNeverRecognizedAsFormatted() throws {
    let directory = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("Fixtures/RawSetlists", isDirectory: true)
    let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "txt" && $0.lastPathComponent != "00_manifest.txt" }
    #expect(!urls.isEmpty)
    for url in urls {
      let text = try String(contentsOf: url, encoding: .utf8)
      #expect(!SetlistText.isFormatted(text), "\(url.lastPathComponent) must remain raw")
    }
  }

  @Test
  func renderThenParseKeepsAlbumTitleAndSource() {
    let original = SetlistDraft(
      tags: ShowTags(
        artist: .value("Artist"),
        albumArtist: .value("Artist"),
        date: .iso(year: 1982, month: 12, day: 12),
        venue: .value("The Armadillo"),
        location: .value("Austin, TX"),
        source: .value("FM")
      ),
      tracks: [SetlistTrack(id: UUID(1), title: "Footloose")]
    )

    let parsed = SetlistParser().parse(SetlistText.render(original))
    let originalMetadata = ShowMetadata(tags: original.tags)
    let parsedMetadata = ShowMetadata(tags: parsed.tags)
    #expect(parsedMetadata.albumTitle == originalMetadata.albumTitle)
    #expect(parsedMetadata.sortAlbum == originalMetadata.sortAlbum)
    #expect(parsed.tags.source == .value("FM"))
  }

  @Test
  func numberedWorkingSetlistRoundTripsEveryTrackTitle() {
    let titles = ["Intro", "", "Encore", "Set 2", "Medley: A / B", "05 Song"]
    let draft = SetlistDraft(
      tracks: titles.enumerated().map { index, title in
        SetlistTrack(id: UUID(index + 1), title: title)
      }
    )

    let rendered = SetlistText.render(draft, numbered: true)
    let parsed = SetlistParser().parse(rendered)

    #expect(SetlistText.isFormatted(rendered))
    #expect(parsed.tracks.map(\.title) == titles)
  }
}
