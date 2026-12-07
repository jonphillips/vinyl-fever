import Dependencies
import Foundation
import MusicKit
import SQLiteData
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlayCatchupIntentTests {
  @Test
  func returnsOfflineDialogBeforeReadingOrResolvingCatchup() async throws {
    let database = try MobileDatabase.openInMemory()
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { false }
    }) {
      await PlayCatchupRunner(loadCache: { [catchupSong("a")] }).run()
    }
    #expect(message == "You're offline, so Catchup can't play right now.")
  }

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
  func returnsCaughtUpWhenEveryCachedSongIsMarked() async throws {
    let database = try MobileDatabase.openInMemory()
    try ShelfCache.markCatchupPlayed(["a", "b"], at: Date(timeIntervalSince1970: 1), to: database)
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
    }) {
      await PlayCatchupRunner(loadCache: { [catchupSong("a"), catchupSong("b")] }).run()
    }
    #expect(message == "You're caught up on Catchup.")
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
  @MainActor
  func playsTheFirstHundredPlayableCachedSongs() async throws {
    let database = try MobileDatabase.openInMemory()
    var requestedIDs: [String] = []
    var startedID: String?
    let cached = (0..<105).map { catchupSong("song-\($0)") }
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedIDs = ids
        return try ids.map { try song($0, playable: $0 != "song-0") }
      }
      dependencies.playlistMusicClient.startSong = { song, _ in startedID = song.id.rawValue }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      await PlayCatchupRunner(loadCache: { cached }).run()
    }
    #expect(requestedIDs.count == 100)
    #expect(startedID == "song-1")
    #expect(message == "Playing Catchup, starting with song-1.")
    #expect(try ShelfCache.loadCatchupRun(from: database).map(\.id) == (1..<100).map { "song-\($0)" })
  }

  @Test @MainActor
  func intentDoesNotQueueMarkedSongs() async throws {
    let database = try MobileDatabase.openInMemory()
    try ShelfCache.markCatchupPlayed(["song-0", "song-2"], at: Date(timeIntervalSince1970: 1), to: database)
    var requestedIDs: [String] = []
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedIDs = ids
        return try ids.map { try song($0, playable: true) }
      }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      await PlayCatchupRunner(loadCache: { (0..<4).map { catchupSong("song-\($0)") } }).run()
    }
    #expect(requestedIDs == ["song-1", "song-3"])
    #expect(message == "Playing Catchup, starting with song-1.")
  }

  @Test @MainActor
  func intentUsesTheDJPlayerWhenEnabled() async throws {
    let database = try MobileDatabase.openInMemory()
    try DJPreferenceStore.set(.short, for: .catchup, in: database)
    var playedIDs: [String] = []
    var route: PlaybackRoute?
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in try ids.map { try song($0, playable: true) } }
      dependencies.playlistMusicClient.playSongs = { songs, _, routeValue, script in
        playedIDs = songs.map { $0.id.rawValue }
        route = routeValue
        #expect(script?.length == .short)
        #expect(script?.lines.map(\.title) == songs.map(\.title))
      }
      dependencies.playlistMusicClient.startSong = { _, _ in Issue.record("DJ Catchup should replace its queue in one operation") }
      dependencies.playlistMusicClient.appendSongs = { _ in Issue.record("DJ Catchup must not append to Music's queue") }
    }) {
      await PlayCatchupRunner(loadCache: { (0..<12).map { catchupSong("song-\($0)") } }).run()
    }

    #expect(playedIDs == (0..<12).map { "song-\($0)" })
    #expect(route == .vinylFever)
    #expect(message == "Playing Catchup with the DJ, starting with song-0.")
    #expect(try ShelfCache.loadCatchupRun(from: database).map(\.id) == (0..<12).map { "song-\($0)" })
  }

  @Test
  @MainActor
  func returnsTheLastStartErrorWhenThreeStartsFail() async throws {
    let database = try MobileDatabase.openInMemory()
    var attempts: [String] = []
    let message = await withDependencies({ dependencies in
      dependencies.defaultDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in try ids.map { try song($0, playable: true) } }
      dependencies.playlistMusicClient.startSong = { song, _ in
        attempts.append(song.id.rawValue)
        throw NSError(domain: "Music", code: attempts.count)
      }
      dependencies.playlistMusicClient.appendSongs = { _ in Issue.record("A failed start must not fill Up Next") }
    }) {
      await PlayCatchupRunner(loadCache: { (0..<5).map { catchupSong("song-\($0)") } }).run()
    }
    #expect(attempts == ["song-0", "song-1", "song-2"])
    #expect(message == NSError(domain: "Music", code: 3).localizedDescription)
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
