import Foundation
import MusicKit
import Testing
@testable import VinylFeverMobile

struct CatchupPlayerTests {
  @Test @MainActor
  func startsOneSongThenFillsInBatchesOfTen() async throws {
    var calls: [String] = []
    var client = PlaylistMusicClient()
    client.startSong = { song, _ in calls.append("start:\(song.id.rawValue)") }
    client.appendSongs = { songs in calls.append("append:\(songs.map { $0.id.rawValue }.joined(separator: ","))") }
    let songs = try (0..<25).map(song)

    let result = await CatchupPlayer(client: client).start(songs)
    guard case let .started(startingSong, skipped, remaining) = result else {
      Issue.record("Expected Catchup to start")
      return
    }
    await CatchupPlayer(client: client).fill(remaining)

    #expect(startingSong.id.rawValue == "song-0")
    #expect(skipped.isEmpty)
    #expect(calls == [
      "start:song-0",
      "append:song-1,song-2,song-3,song-4,song-5,song-6,song-7,song-8,song-9,song-10",
      "append:song-11,song-12,song-13,song-14,song-15,song-16,song-17,song-18,song-19,song-20",
      "append:song-21,song-22,song-23,song-24",
    ])
  }

  @Test @MainActor
  func skipsAFailedStartAndMovesToTheNextSong() async throws {
    var attempts: [String] = []
    var client = PlaylistMusicClient()
    client.startSong = { song, _ in
      attempts.append(song.id.rawValue)
      if song.id.rawValue == "song-0" { throw TestFailure.unavailable }
    }
    client.appendSongs = { _ in }
    let result = await CatchupPlayer(client: client).start(try (0..<4).map(song))

    guard case let .started(startingSong, skipped, remaining) = result else {
      Issue.record("Expected the second song to start")
      return
    }
    #expect(attempts == ["song-0", "song-1"])
    #expect(startingSong.id.rawValue == "song-1")
    #expect(skipped.map { $0.id } == ["song-0"])
    #expect(remaining.map { $0.id.rawValue } == ["song-2", "song-3"])
  }

  @Test @MainActor
  func failsAfterThreeUnplayableStarts() async throws {
    var attempts: [String] = []
    var client = PlaylistMusicClient()
    client.startSong = { song, _ in
      attempts.append(song.id.rawValue)
      throw TestFailure.unavailable
    }
    client.appendSongs = { _ in }
    let result = await CatchupPlayer(client: client).start(try (0..<5).map(song))

    guard case .failed = result else {
      Issue.record("Expected Catchup to fail after three starts")
      return
    }
    #expect(attempts == ["song-0", "song-1", "song-2"])
  }

  @Test @MainActor
  func fallsBackToSingleSongAppendsWhenABatchFails() async throws {
    var appended: [String] = []
    var client = PlaylistMusicClient()
    client.startSong = { _, _ in }
    client.appendSongs = { songs in
      if songs.count > 1, songs.contains(where: { $0.id.rawValue == "song-13" }) {
        throw TestFailure.unavailable
      }
      if songs.first?.id.rawValue != "song-13" { appended += songs.map { $0.id.rawValue } }
      else { throw TestFailure.unavailable }
    }

    await CatchupPlayer(client: client).fill(try (1..<25).map(song))

    #expect(appended.count == 23)
    #expect(!appended.contains("song-13"))
  }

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

private enum TestFailure: Error {
  case unavailable
}
