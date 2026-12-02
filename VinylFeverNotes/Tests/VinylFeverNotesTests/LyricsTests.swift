import Foundation
import Testing
import VinylFeverNotes

struct LyricsTests {
  @Test
  func parsesAndSortsSyncedLyrics() throws {
    let lines = try #require(SyncedLyrics.parse("""
      [ar:Artist]
      [100:01.12]Later
      [00:12.00][01:30.00]Chorus
      [00:20.123]
      Plain text
      """))
    #expect(lines == [
      LyricLine(time: 12, text: "Chorus"),
      LyricLine(time: 20.123, text: ""),
      LyricLine(time: 90, text: "Chorus"),
      LyricLine(time: 6001.12, text: "Later"),
    ])
  }

  @Test
  func returnsNilForPlainTextAndFindsCurrentLine() throws {
    #expect(SyncedLyrics.parse("just words") == nil)
    let lines = try #require(SyncedLyrics.parse("[00:10]One\n[00:20]Two"))
    #expect(SyncedLyrics.currentIndex(at: 9, in: lines) == nil)
    #expect(SyncedLyrics.currentIndex(at: 10, in: lines) == 0)
    #expect(SyncedLyrics.currentIndex(at: 19, in: lines) == 0)
    #expect(SyncedLyrics.currentIndex(at: 21, in: lines) == 1)
  }

  @Test
  func choosesMatchingLyricsAndClosestDuration() {
    let plain = LRCLIBRecord(id: 1, trackName: "Song", artistName: "Artist", duration: 100,
      plainLyrics: "Words")
    let syncedFar = LRCLIBRecord(id: 2, trackName: "Song (feat. Guest)", artistName: "Artist",
      duration: 99, syncedLyrics: "[00:01]Words")
    let syncedNear = LRCLIBRecord(id: 3, trackName: "Song", artistName: "Artist", duration: 101,
      syncedLyrics: "[00:01]Words")
    #expect(LyricsMatch.best([plain, syncedFar, syncedNear], title: "Song", artist: "Artist",
      duration: 100)?.id == 2)
    #expect(LyricsMatch.best([syncedNear], title: "Song", artist: "Artist", duration: 104) == nil)
  }

  @Test
  func decodesLRCLIBLookupAndNotFoundBodies() throws {
    let lookupFixture = Data(#"{"id":42,"trackName":"Song","artistName":"Artist","albumName":"Album","duration":181,"instrumental":false,"plainLyrics":"Words","syncedLyrics":"[00:01]Words","extra":"ignored"}"#.utf8)
    let record = try JSONDecoder().decode(LRCLIBRecord.self, from: lookupFixture)
    #expect(record.id == 42)
    #expect(record.albumName == "Album")
    #expect(record.syncedLyrics == "[00:01]Words")

    let notFoundFixture = Data(#"{"name":"TrackNotFound","message":"Track not found"}"#.utf8)
    let body = try #require(JSONSerialization.jsonObject(with: notFoundFixture) as? [String: String])
    #expect(body["name"] == "TrackNotFound")
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(LRCLIBRecord.self, from: notFoundFixture) }
  }
}
