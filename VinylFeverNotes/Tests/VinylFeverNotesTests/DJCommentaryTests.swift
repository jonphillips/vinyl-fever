import Testing
@testable import VinylFeverNotes

struct DJCommentaryTests {
  @Test func storyTakesPrecedenceOverWhy() {
    #expect(DJCommentary.text(for: song(why: "Why text", story: "Story text"), isWeekly: false) == "Story text")
  }

  @Test func fallsBackToWhy() {
    #expect(DJCommentary.text(for: song(why: "  Why text  "), isWeekly: false) == "Why text")
  }

  @Test func weeklyNoteComesBeforeParagraph() {
    #expect(DJCommentary.text(for: song(why: "Why text", note: "Weekly note"), isWeekly: true)
      == "Weekly note Why text")
  }

  @Test func ignoresNoteOnOtherPlaylists() {
    #expect(DJCommentary.text(for: song(note: "Private weekly note"), isWeekly: false) == nil)
  }

  @Test func emptyValuesReturnNil() {
    #expect(DJCommentary.text(for: song(why: " \n ", story: " ", note: " "), isWeekly: true) == nil)
  }

  @Test func removesSourceURLFromSpokenCommentary() {
    let url = "https://example.com/review"
    #expect(DJCommentary.text(for: song(why: "A bright melody. \(url)"), isWeekly: false)
      == "A bright melody.")
    #expect(DJCommentary.text(for: song(why: url), isWeekly: false) == nil)
  }

  private func song(why: String? = nil, story: String? = nil, note: String? = nil) -> PlaylistShelfSong {
    PlaylistShelfSong(id: "song", title: "Song", artist: "Artist", album: nil, year: nil,
      familiarity: "", why: why, like: [], story: story, note: note)
  }
}
