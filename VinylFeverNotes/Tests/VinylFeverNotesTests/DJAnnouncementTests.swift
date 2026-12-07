import Testing
import VinylFeverNotes

struct DJAnnouncementTests {
  @Test func fullSentence() {
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: "Record", releaseYear: 1998)
      == "Song, by Artist, from the 1998 album Record.")
  }

  @Test func appendsCommentaryWithoutLeavingTrailingSpace() {
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: "Record", releaseYear: 1998,
      commentary: "The bridge opens up.") == "Song, by Artist, from the 1998 album Record. The bridge opens up.")
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: nil, releaseYear: nil,
      commentary: nil) == "Song, by Artist.")
    #expect(DJAnnouncement.text(title: "Song", artist: "Artist", album: nil, releaseYear: nil,
      commentary: "  \n ") == "Song, by Artist.")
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

  @Test func shortensLongTitlesAndAlbums() {
    #expect(DJAnnouncement.text(title: "Song [Remastered]", artist: "Artist",
      album: "Record - The Album", releaseYear: 1998) == "Song, by Artist, from the 1998 album Record.")
    #expect(DJAnnouncement.text(title: "Song (feat. Guest)", artist: "Artist",
      album: "A very long album title that is more than forty characters - The Album", releaseYear: 2025)
      == "Song, by Artist.")
    #expect(DJAnnouncement.text(title: "Black Stars", artist: "The Hunger Games & The Smashing Pumpkins",
      album: "The Hunger Games: Sunrise on the Reaping - The Album", releaseYear: 2026)
      == "Black Stars, by The Hunger Games & The Smashing Pumpkins.")
  }
}
