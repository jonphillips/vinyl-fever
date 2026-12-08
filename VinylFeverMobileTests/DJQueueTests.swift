import Foundation
import MusicKit
import Testing
@testable import VinylFeverMobile

struct DJQueueTests {
  @Test func upcomingContinuesAcrossBatchAndRespectsPlayNextAndShuffleOrder() throws {
    let songs = try songs(15)
    var queue = DJQueue(songs: songs, startingAt: songs[0])
    queue.noteCurrentSong(songs[8].id.rawValue)

    #expect(queue.currentBatch.last?.id.rawValue == "song-9")
    #expect(queue.upcoming.map(\.id) == (9..<15).map { "song-\($0)" })
    queue.noteCurrentSong(songs[9].id.rawValue)
    #expect(queue.upcoming.map(\.id) == (10..<15).map { "song-\($0)" })

    queue.playNext(songs[14])
    #expect(queue.upcoming.first?.id == "song-14")
    let originalUpNext = queue.upcoming
    let order = queue.songs.map(\.id.rawValue).reversed()
    queue.reorder(Array(order))
    #expect(queue.upcoming == queue.songs.dropFirst((queue.currentIndex ?? 0) + 1).map {
      UpNextSong(id: $0.id.rawValue, title: $0.title, artist: $0.artistName, artwork: $0.artwork)
    })
    queue.restoreOrder()
    #expect(queue.upcoming == originalUpNext)
  }

  @Test func upcomingIsEmptyAtTheLastSong() throws {
    let songs = try songs(3)
    var queue = DJQueue(songs: songs, startingAt: songs[0])
    queue.noteCurrentSong(songs[2].id.rawValue)

    #expect(queue.upcoming.isEmpty)
  }

  @Test func handsOffSongsInBatchesOfTen() throws {
    var queue = DJQueue(songs: try songs(15), startingAt: try song(0))

    #expect(queue.currentBatch.map { $0.id.rawValue } == (0..<10).map { "song-\($0)" })
    #expect(queue.advanceToNextBatch().map { $0.id.rawValue } == (10..<15).map { "song-\($0)" })
    #expect(queue.nextBatch.isEmpty)
  }

  @Test func startsAtTappedSongAndKeepsFollowingSongs() throws {
    let queue = DJQueue(songs: try songs(15), startingAt: try song(5))

    #expect(queue.currentBatch.map { $0.id.rawValue } == (5..<15).map { "song-\($0)" })
  }

  @Test func playNextGoesAheadOfTheRemainingSongs() throws {
    var queue = DJQueue(songs: try songs(5), startingAt: try song(0))
    let inserted = try song(99)

    queue.playNext(inserted)

    #expect(queue.nextSong?.id.rawValue == "song-99")
    #expect(Array(queue.currentBatch.map { $0.id.rawValue }.prefix(3)) == ["song-0", "song-99", "song-1"])
  }

  @Test func shuffleReordersPendingSongsButKeepsCurrent() throws {
    var queue = DJQueue(songs: try songs(5), startingAt: try song(0))
    queue.reorder(["song-4", "song-3", "song-2", "song-1"])

    #expect(queue.currentID == "song-0")
    #expect(queue.currentBatch.map { $0.id.rawValue } == ["song-0", "song-4", "song-3", "song-2", "song-1"])
  }

  @Test func restoringShuffleReturnsPendingSongsToOriginalOrder() throws {
    var queue = DJQueue(songs: try songs(5), startingAt: try song(0))
    queue.reorder(["song-4", "song-3", "song-2", "song-1"])

    queue.restoreOrder()

    #expect(queue.currentBatch.map { $0.id.rawValue } == (0..<5).map { "song-\($0)" })
  }

  @Test func endOfListHasNoNextBatch() throws {
    var queue = DJQueue(songs: try songs(3), startingAt: try song(0))

    #expect(queue.nextBatch.isEmpty)
    #expect(queue.advanceToNextBatch().isEmpty)
  }

  @Test func playNextStartsANewBatchAtTheInsertedSong() throws {
    var queue = DJQueue(songs: try songs(15), startingAt: try song(0))
    let inserted = try song(99)
    queue.playNext(inserted)

    let replacement = queue.startBatch(at: inserted.id.rawValue)

    #expect(queue.batchStartIndex == 1)
    #expect(queue.currentID == "song-99")
    #expect(replacement.map { $0.id.rawValue } == ["song-99", "song-1", "song-2", "song-3", "song-4", "song-5", "song-6", "song-7", "song-8", "song-9"])
  }

  private func songs(_ count: Int) throws -> [Song] { try (0..<count).map(song) }

  private func song(_ index: Int) throws -> Song {
    let id = "song-\(index)"
    let data = try JSONSerialization.data(withJSONObject: [
      "id": id,
      "type": "songs",
      "attributes": ["name": id, "artistName": "Artist", "playParams": ["id": id, "kind": "song"]],
    ])
    return try JSONDecoder().decode(Song.self, from: data)
  }
}
