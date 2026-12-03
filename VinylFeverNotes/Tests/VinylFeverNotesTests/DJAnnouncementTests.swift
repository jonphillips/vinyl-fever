import Testing
import VinylFeverNotes

struct DJAnnouncementTests {
  @Test func fullSentence() {
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: "Record", releaseYear: 1998)
      == "Song, by Artist, from the 1998 album Record.")
  }

  @Test func omitsMissingOrMatchingAlbum() {
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: nil, releaseYear: 2000)
      == "Song, by Artist.")
    #expect(DJAnnouncement.text(title: "Single", artist: "Artist", album: "Single - Single", releaseYear: 2020)
      == "Single, by Artist.")
    #expect(DJAnnouncement.text(title: "EP", artist: "Artist", album: "EP - EP", releaseYear: nil)
      == "EP, by Artist.")
  }

  @Test func omitsMissingYearAndKeepsDistinctAlbum() {
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: "Song Deluxe", releaseYear: nil)
      == "Song, by Artist, from the album Song Deluxe.")
  }

  @Test func trimsWhitespace() {
    #expect(DJAnnouncement.text(title: " Song ", artist: " Artist ", album: " Record ", releaseYear: 1998)
      == "Song, by Artist, from the 1998 album Record.")
  }
}
