import Dependencies
import Foundation
import MusicKit
import SQLiteData
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlayCatchupIntentTests {
  @Test
  func returnsAuthorizationDialog() async throws {
    let database = try MobileDatabase.openInMemory()
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { false }
    }) {
      await PlayCatchupRunner(loadCache: { [] }).run()
    }
    #expect(message == "Allow Apple Music in Vinyl Fever first.")
  }

  @Test
  func returnsEmptyCacheDialog() async throws {
    let database = try MobileDatabase.openInMemory()
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
    }) {
      await PlayCatchupRunner(loadCache: { [] }).run()
    }
    #expect(message == "Open Vinyl Fever once to build Catchup.")
  }

  @Test
  func returnsNothingPlayableDialog() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [catchupSong("unplayable")]
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { try song($0, playable: false) }
      }
    }) {
      await PlayCatchupRunner(loadCache: { cached }).run()
    }
    #expect(message == "None of these songs are playable in Apple Music.")
  }

  @Test
  func returnsThrownErrorDescription() async throws {
    let database = try MobileDatabase.openInMemory()
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { _ in throw NSError(domain: "Catalog", code: 7) }
    }) {
      await PlayCatchupRunner(loadCache: { [catchupSong("a")] }).run()
    }
    #expect(message == NSError(domain: "Catalog", code: 7).localizedDescription)
  }

  @Test
  func playsTheFirstHundredPlayableCachedSongs() async throws {
    let database = try MobileDatabase.openInMemory()
    var requestedIDs: [String] = []
    var playedIDs: [String] = []
    let cached = (0..<105).map { catchupSong("song-\($0)") }
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedIDs = ids
        return try ids.map { try song($0, playable: $0 != "song-0") }
      }
      dependencies.playlistMusicClient.playSongs = { songs, _ in playedIDs = songs.map { $0.id.rawValue } }
    }) {
      await PlayCatchupRunner(loadCache: { cached }).run()
    }
    #expect(requestedIDs.count == 100)
    #expect(playedIDs.count == 99)
    #expect(playedIDs.first == "song-1")
    #expect(message == "Playing Catchup: 99 songs.")
  }

  private func catchupSong(_ id: String) -> PlaylistCatchupSong {
    PlaylistCatchupSong(id: id, title: id, artist: "Artist", album: nil,
      releaseDate: nil, dateAdded: nil, sources: [])
  }

  private func song(_ id: String, playable: Bool) throws -> Song {
    var attributes: [String: Any] = ["name": id, "artistName": "Artist"]
    if playable { attributes["playParams"] = ["id": id, "kind": "song"] }
    let data = try JSONSerialization.data(withJSONObject: [
      "id": id,
      "type": "songs",
      "attributes": attributes,
    ])
    return try JSONDecoder().decode(Song.self, from: data)
  }
}
