import Dependencies
import Foundation
import MusicKit
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlaylistPlaybackModelTests {
  @Test @MainActor
  func DJShortPlaylistOverridesDefaultOff() async throws {
    #expect(try await playbackRoute(preference: .short, defaultEnabled: false) == .vinylFever)
  }

  @Test @MainActor
  func DJOffPlaylistOverridesDefaultOn() async throws {
    #expect(try await playbackRoute(preference: .off, defaultEnabled: true) == .music)
  }

  @Test @MainActor
  func catchupDoesNotResolveOrPlayWhileOffline() async {
    let catchup = [PlaylistCatchupSong(id: "catalog-a", title: "A", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: ["One"])]
    var started = false
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { false }
      dependencies.playlistMusicClient.startSong = { _, _ in started = true }
    }) { PlaylistPlaybackModel() }

    await model.prepareCatchup(catchup)
    await model.playAllCatchup(defaultDJEnabled: false)

    #expect(!started)
    #expect(model.resolvedSongs.isEmpty)
    #expect(model.notFoundSongIDs.isEmpty)
    #expect(model.errorMessage == PlaylistPlaybackModel.offlinePlaybackMessage)
    #expect(!model.isPreparingPlayback)
  }

  @Test @MainActor
  func catchupPreparedOfflineResolvesWhenPreparedAgainOnline() async throws {
    let catchup = [PlaylistCatchupSong(id: "catalog-a", title: "A", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: ["One"])]
    let online = OnlineBox()
    var requestedBatches: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { online.value }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedBatches.append(ids)
        return [try song("A", "Artist", id: "catalog-a")]
      }
    }) { PlaylistPlaybackModel() }

    await model.prepareCatchup(catchup)
    #expect(requestedBatches.isEmpty)

    online.value = true
    await model.prepareCatchup(catchup)
    await model.prepareCatchup(catchup)

    #expect(requestedBatches == [["catalog-a"]])
    #expect(model.resolvedSongs.keys.sorted() == ["catalog-a"])
  }

  @Test @MainActor
  func catchupStartsWithOnlyThePreparedStartingSong() async throws {
    let clock = TestClock()
    let database = try MobileDatabase.openInMemory()
    var requestedBatches: [[String]] = []
    var startedID: String?
    let first = PlaylistCatchupSong(id: "catalog-a", title: "A", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: ["One"])
    let filtered = PlaylistCatchupSong(id: "catalog-b", title: "B", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: ["Two"])
    let displayed = PlaylistCatchup.filtered([first, filtered], source: "One")

    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedBatches.append(ids)
        return [try song("A", "Artist", id: "catalog-a"), try song("B", "Artist", id: "catalog-b")]
      }
      dependencies.playlistMusicClient.startSong = { song, _ in
        startedID = song.id.rawValue
      }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(displayed)
      return model
    }

    await model.play(first.id, defaultDJEnabled: false)

    #expect(requestedBatches == [["catalog-a"]])
    #expect(model.resolvedSongs.keys.sorted() == ["catalog-a"])
    #expect(startedID == "catalog-a")
    #expect(try ShelfCache.loadCatchupRun(from: database).map(\.id) == ["catalog-a"])
  }

  @Test @MainActor
  func catchupFromAnUnplayedSongQueuesOnlyUnplayedSongs() async throws {
    let clock = TestClock()
    let database = try MobileDatabase.openInMemory()
    let catchup = ["new-1", "new-2", "played-1", "played-2"].map {
      PlaylistCatchupSong(id: $0, title: $0, artist: "Artist", album: nil, releaseDate: nil,
        dateAdded: nil, sources: [])
    }
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { try song($0, "Artist", id: $0) }
      }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup, unplayedIDs: ["new-1", "new-2"])
      return model
    }
    func queuedRun() throws -> [String] { try ShelfCache.loadCatchupRun(from: database).map(\.id) }

    await model.playAllCatchup(defaultDJEnabled: false)
    #expect(try queuedRun() == ["new-1", "new-2"])
    await model.play("new-2", defaultDJEnabled: false)
    #expect(try queuedRun() == ["new-2"])
    await model.play("played-1", defaultDJEnabled: false)
    #expect(try queuedRun() == ["played-1", "played-2"])
  }

  @Test @MainActor
  func playAllSkipsAnUnplayableFirstSong() async throws {
    let clock = TestClock()
    var queuedIDs: [String] = []
    let catchup = [
      PlaylistCatchupSong(id: "unplayable", title: "Unavailable", artist: "Artist", album: nil,
        releaseDate: nil, dateAdded: nil, sources: []),
      PlaylistCatchupSong(id: "playable", title: "Available", artist: "Artist", album: nil,
        releaseDate: nil, dateAdded: nil, sources: []),
    ]
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { id in try song(id == "unplayable" ? "Unavailable" : "Available", "Artist", id: id,
          playable: id == "playable") }
      }
      dependencies.playlistMusicClient.startSong = { song, _ in queuedIDs = [song.id.rawValue] }
      dependencies.playlistMusicClient.appendSongs = { songs in queuedIDs += songs.map { $0.id.rawValue } }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    await model.playAllCatchup(defaultDJEnabled: false)
    #expect(queuedIDs == ["playable"])
    #expect(model.errorMessage == nil)
    #expect(model.notFoundSongIDs == ["unplayable"])
  }

  @Test @MainActor
  func catchupResolvesTheHundredSongBlockContainingTheVisibleRow() async throws {
    var requestedBatches: [[String]] = []
    let catchup = (0..<150).map { index in
      PlaylistCatchupSong(id: "catalog-\(index)", title: "Song \(index)", artist: "Artist",
        album: nil, releaseDate: nil, dateAdded: nil, sources: [])
    }
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        requestedBatches.append(ids)
        return try ids.enumerated().map { offset, id in
          try song("Song \(Int(id.dropFirst("catalog-".count)) ?? offset)", "Artist", id: id)
        }
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      await model.resolveSongs(through: 120)
      return model
    }

    #expect(requestedBatches.map(\.count) == [100, 50])
    #expect(model.resolvedSongs["catalog-120"]?.title == "Song 120")
  }

  @Test @MainActor
  func catchupWithNoPlayableSongsShowsAnError() async throws {
    let clock = TestClock()
    let database = try MobileDatabase.openInMemory()
    let previousRun = [CatchupRunSong(id: "previous", title: "Previous", artist: "Artist")]
    try ShelfCache.replaceCatchupRun(previousRun, to: database)
    let catchup = [PlaylistCatchupSong(id: "unplayable", title: "Unavailable", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: [])]
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { try song("Unavailable", "Artist", id: $0, playable: false) }
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    await model.playAllCatchup(defaultDJEnabled: false)
    #expect(model.errorMessage == "None of these songs are playable in Apple Music.")
    #expect(try ShelfCache.loadCatchupRun(from: database) == previousRun)
  }

  @Test @MainActor
  func catchupReportsSkippedStartAndClearsTheNoteOnSuccess() async throws {
    let clock = TestClock()
    let database = try MobileDatabase.openInMemory()
    let catchup = [
      PlaylistCatchupSong(id: "song-0", title: "Unavailable", artist: "Artist",
        album: nil, releaseDate: nil, dateAdded: nil, sources: []),
      PlaylistCatchupSong(id: "song-1", title: "Available", artist: "Artist",
        album: nil, releaseDate: nil, dateAdded: nil, sources: []),
    ]
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { id in try song(id == "song-0" ? "Unavailable" : "Available", "Artist", id: id) }
      }
      dependencies.playlistMusicClient.startSong = { song, _ in
        if song.id.rawValue == "song-0" { throw NSError(domain: "Music", code: 6) }
      }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    await model.play("song-0", defaultDJEnabled: false)
    #expect(model.errorMessage == "Skipped Unavailable: Music couldn't play it.")
    await model.play("song-1", defaultDJEnabled: false)
    #expect(model.errorMessage == nil)
    #expect(try ShelfCache.loadCatchupRun(from: database).map(\.id) == ["song-1"])
  }

  @Test @MainActor
  func newCatchupPlayCancelsThePreviousFillAtItsBatchBoundary() async throws {
    let clock = TestClock()
    let gate = CatchupAppendGate()
    var startedIDs: [String] = []
    var appendBatches: [[String]] = []
    let catchup = (0..<25).map { index in
      PlaylistCatchupSong(id: "song-\(index)", title: "Song \(index)", artist: "Artist",
        album: nil, releaseDate: nil, dateAdded: nil, sources: [])
    }
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { id in try song(id, "Artist", id: id) }
      }
      dependencies.playlistMusicClient.startSong = { song, _ in startedIDs.append(song.id.rawValue) }
      dependencies.playlistMusicClient.appendSongs = { songs in
        let ids = songs.map { $0.id.rawValue }
        appendBatches.append(ids)
        if ids.first == "song-1" { await gate.block() }
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    await model.play("song-0", defaultDJEnabled: false)
    await gate.waitUntilBlocked()
    await model.play("song-15", defaultDJEnabled: false)
    gate.release()
    await gate.waitUntilFinished()

    #expect(startedIDs == ["song-0", "song-15"])
    #expect(appendBatches.first == (1...10).map { "song-\($0)" })
    #expect(!appendBatches.contains((11...20).map { "song-\($0)" }))
  }

  @Test @MainActor
  func aStartThatReturnsAfterANewerPlayDoesNotFillUpNext() async throws {
    let clock = TestClock()
    let gate = PlaybackPlayGate()
    var appendBatches: [[String]] = []
    let catchup = (0..<25).map { index in
      PlaylistCatchupSong(id: "song-\(index)", title: "Song \(index)", artist: "Artist",
        album: nil, releaseDate: nil, dateAdded: nil, sources: [])
    }
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { ids in
        try ids.map { id in try song(id, "Artist", id: id) }
      }
      dependencies.playlistMusicClient.startSong = { song, _ in
        if song.id.rawValue == "song-0" { await gate.wait() }
      }
      dependencies.playlistMusicClient.appendSongs = { songs in appendBatches.append(songs.map { $0.id.rawValue }) }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    let stale = Task { await model.play("song-0", defaultDJEnabled: false) }
    await gate.waitUntilPlayStarts()
    await clock.advance(by: .seconds(15))
    await Task.yield()
    await model.play("song-20", defaultDJEnabled: false)
    await gate.release()
    await stale.value
    for _ in 0..<20 { await Task.yield() }

    #expect(appendBatches == [(21...24).map { "song-\($0)" }])
  }

  @Test @MainActor
  func catchupPlayTimeoutShowsMessageAndStopsSpinner() async throws {
    let clock = TestClock()
    let gate = PlaybackPlayGate()
    let catchup = [PlaylistCatchupSong(id: "song", title: "Song", artist: "Artist",
      album: nil, releaseDate: nil, dateAdded: nil, sources: [])]
    let model = await withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.catalogSongsByIDs = { _ in [try song("Song", "Artist", id: "song")] }
      dependencies.playlistMusicClient.startSong = { _, _ in await gate.wait() }
      dependencies.playlistMusicClient.appendSongs = { _ in }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepareCatchup(catchup)
      return model
    }

    let playback = Task { await model.play("song", defaultDJEnabled: false) }
    await gate.waitUntilPlayStarts()
    await clock.advance(by: .seconds(15))
    await Task.yield()
    #expect(model.errorMessage == "Music didn't start. Try again, or open Music.")
    #expect(!model.isPreparingPlayback)
    await gate.release()
    await playback.value
  }

  @Test @MainActor
  func libraryResolutionPrecedesCatalogAndMatchesCaseAndDiacritics() async throws {
    var catalogSearches = 0
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [try song("Café", "Bánd", id: "i.library")] }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in
        catalogSearches += 1
        return []
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [(title: "Cafe", artist: "Band")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(model.resolvedSongs.values.first?.id.rawValue == "i.library")
    #expect(catalogSearches == 0)
  }

  @Test @MainActor
  func catalogSearchUsesTitleAndArtistAndIsLimitedToFive() async throws {
    var search: (String, Int)?
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [] }
      dependencies.playlistMusicClient.catalogSongs = { term, limit in
        search = (term, limit)
        return [try song("The Song", "The Band", id: "catalog")]
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [(title: "The Song", artist: "The Band")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(model.resolvedSongs.values.first?.id.rawValue == "catalog")
    #expect(search?.0 == "The Song The Band")
    #expect(search?.1 == 5)
  }

  @Test @MainActor
  func missingSongsAreMarkedNotFound() async {
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [] }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in [] }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [(title: "Unknown", artist: "Artist")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(model.resolvedSongs.isEmpty)
    #expect(model.notFoundSongIDs.count == 1)
  }

  @Test @MainActor
  func stagedPlaylistTracksResolveBeforeLibrarySearch() async throws {
    let stagedSong = try song("Song", "Artist", id: "i.staged")
    let staged = try musicPlaylist("Staged", id: "p.staged", songs: [stagedSong])
    var librarySearches = 0
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [try musicPlaylist("Staged", id: "p.staged")] }
      dependencies.playlistMusicClient.playlistDetails = { _ in staged }
      dependencies.playlistMusicClient.librarySongs = { _ in
        librarySearches += 1
        return []
      }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in [] }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(name: "Staged", tracks: [(title: "Song", artist: "Artist")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(model.resolvedSongs.values.first?.id.rawValue == "i.staged")
    #expect(librarySearches == 0)
  }

  @Test @MainActor
  func refreshingMatchedPlaylistWaitsForTheLibraryLookup() async throws {
    let playlist = try musicPlaylist("Staged", id: "p.staged")
    var detailReads = 0
    let shelf = stagedPlaylist(name: "Staged", tracks: [(title: "Song", artist: "Artist")])
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [playlist] }
      dependencies.playlistMusicClient.playlistDetails = { _ in
        detailReads += 1
        return playlist
      }
    }) { PlaylistPlaybackModel() }

    await model.refreshMatchedPlaylist(shelf)

    #expect(model.matchedPlaylist?.id.rawValue == "p.staged")
    #expect(detailReads == 1)
  }

  @Test @MainActor
  func unresolvedStagedPlaylistLookupIsAwaitedBeforeResolvingRows() async throws {
    let stagedSong = try song("Song", "Artist", id: "i.staged")
    let staged = try musicPlaylist("Staged", id: "p.staged", songs: [stagedSong])
    let gate = PlaylistLookupGate()
    var librarySearches = 0
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { await gate.fetch() }
      dependencies.playlistMusicClient.playlistDetails = { _ in staged }
      dependencies.playlistMusicClient.librarySongs = { _ in
        librarySearches += 1
        return []
      }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in [] }
    }) {
      PlaylistPlaybackModel()
    }
    let shelf = stagedPlaylist(name: "Staged", tracks: [(title: "Song", artist: "Artist")])
    await model.prepare(shelf)
    await gate.waitUntilStarted()
    let resolving = Task { await model.resolveSongs(through: 0) }
    await gate.release([try musicPlaylist("Staged", id: "p.staged")])
    await resolving.value

    #expect(model.resolvedSongs.values.first?.id.rawValue == "i.staged")
    #expect(librarySearches == 0)
  }

  @Test @MainActor
  func duplicatePlaylistNamesSkipDetailsAndResolveFromLibrary() async throws {
    let duplicateA = try musicPlaylist("Staged", id: "p.a")
    let duplicateB = try musicPlaylist("Staged", id: "p.b")
    var detailsReads = 0
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [duplicateA, duplicateB] }
      dependencies.playlistMusicClient.playlistDetails = { _ in
        detailsReads += 1
        return duplicateA
      }
      dependencies.playlistMusicClient.librarySongs = { title in [try song(title, "Artist", id: "i.library")] }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in [] }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(name: "Staged", tracks: [(title: "Song", artist: "Artist")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(detailsReads == 0)
    #expect(model.matchedPlaylist == nil)
    #expect(model.resolvedSongs.values.first?.id.rawValue == "i.library")
  }

  @Test @MainActor
  func missingStagedPlaylistFallsBackToLibraryAndCatalog() async throws {
    var catalogSearches = 0
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [] }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in
        catalogSearches += 1
        return [try song("Song", "Artist", id: "catalog")]
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(name: "Deleted playlist", tracks: [(title: "Song", artist: "Artist")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(catalogSearches == 1)
    #expect(model.resolvedSongs.values.first?.id.rawValue == "catalog")
  }

  @Test @MainActor
  func resolveThroughFourRequestsExactlyFourOfTwentySongs() async throws {
    var librarySearches = 0
    let tracks = (0..<20).map { (title: "Song \($0)", artist: "Artist") }
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { title in
        librarySearches += 1
        return [try song(title, "Artist", id: "i.\(title)")]
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: tracks))
      await model.resolveSongs(through: 3)
      return model
    }

    #expect(librarySearches == 4)
    #expect(model.resolvedSongs.count == 4)
    #expect(!model.isPreparingPlayback)
  }

  @Test @MainActor
  func changingPlaylistThenPlayingQueuesTheNewPlaylist() async throws {
    var queuedIDs: [String] = []
    await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { title in
        [try song(title, "Artist", id: "i.\(title)")]
      }
      dependencies.playlistMusicClient.playSongs = { songs, _, _, _ in
        queuedIDs = songs.map { $0.id.rawValue }
      }
    }) {
      let model = PlaylistPlaybackModel()
      let first = stagedPlaylist(tracks: [(title: "A", artist: "Artist")])
      let second = stagedPlaylist(name: "Second", recordedAt: 2, tracks: [
        (title: "B", artist: "Artist"), (title: "C", artist: "Artist"),
      ])
      await model.prepare(first)
      await model.prepare(second)
      await model.play(second.songs[0].id, defaultDJEnabled: false)
      return model
    }

    #expect(queuedIDs == ["i.B", "i.C"])
  }

  @Test @MainActor
  func matchedPlaylistPlayOnlyResolvesTheTappedEntry() async throws {
    let musicSongs = try (0..<20).map { try song("Song \($0)", "Artist", id: "i.\($0)") }
    let detail = try musicPlaylist("Staged", id: "p.staged", songs: musicSongs)
    var librarySearches = 0
    var catalogSearches = 0
    var playedEntry: String?
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [try musicPlaylist("Staged", id: "p.staged")] }
      dependencies.playlistMusicClient.playlistDetails = { _ in detail }
      dependencies.playlistMusicClient.librarySongs = { _ in
        librarySearches += 1
        return []
      }
      dependencies.playlistMusicClient.catalogSongs = { _, _ in
        catalogSearches += 1
        return []
      }
      dependencies.playlistMusicClient.playPlaylist = { _, entry, _, _ in playedEntry = entry.title }
    }) {
      let model = PlaylistPlaybackModel()
      let shelf = stagedPlaylist(name: "Staged", tracks: musicSongs.enumerated().map {
        (title: $0.element.title, artist: $0.element.artistName)
      })
      await model.prepare(shelf)
      await model.play(shelf.songs[12].id, defaultDJEnabled: false)
      return model
    }

    #expect(playedEntry == "Song 12")
    #expect(model.resolvedSongs.count == 1)
    #expect(librarySearches == 0)
    #expect(catalogSearches == 0)
  }

  @Test @MainActor
  func fallbackPlayQueuesSongsInLedgerOrderAndStartsAtTappedSong() async throws {
    var queuedIDs: [String] = []
    var startingID: String?
    await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { title in [try song(title, "Artist", id: "i.\(title)")] }
      dependencies.playlistMusicClient.playSongs = { songs, startingSong, _, _ in
        queuedIDs = songs.map { $0.id.rawValue }
        startingID = startingSong.id.rawValue
      }
    }) {
      let model = PlaylistPlaybackModel()
      let shelf = stagedPlaylist(tracks: [
        (title: "First", artist: "Artist"),
        (title: "Second", artist: "Artist"),
        (title: "Third", artist: "Artist"),
      ])
      await model.prepare(shelf)
      await model.play(shelf.songs[1].id, defaultDJEnabled: false)
      return model
    }

    #expect(queuedIDs == ["i.First", "i.Second", "i.Third"])
    #expect(startingID == "i.Second")
  }

  @Test @MainActor
  func longPlaylistPassesStagedCommentaryToTheDJ() async throws {
    let (route, script) = try await djScript(preference: .long, defaultEnabled: false)
    #expect(route == .vinylFever)
    #expect(script == DJScript(length: .long, lines: [
      DJScriptLine(title: "Song", artist: "Artist", commentary: "A staged story."),
    ]))
  }

  @Test @MainActor
  func shortPlaylistPassesAShortScriptToTheDJ() async throws {
    let (route, script) = try await djScript(preference: .short, defaultEnabled: false)
    #expect(route == .vinylFever)
    #expect(script?.length == .short)
  }

  @Test @MainActor
  func playlistPlayingThroughMusicPassesNoScript() async throws {
    let (route, script) = try await djScript(preference: .asDefault, defaultEnabled: false)
    #expect(route == .music)
    #expect(script == nil)
  }

  @Test @MainActor
  func soundsLikePlaysAfterSkippingOrStartsAnEmptyQueue() async throws {
    var hasCurrentEntry = true
    var actions: [String] = []
    var routes: [PlaybackRoute] = []
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.hasCurrentEntry = { hasCurrentEntry }
      dependencies.playlistMusicClient.playbackRoute = { .vinylFever }
      dependencies.playlistMusicClient.librarySongs = { title in [try song(title, "Artist", id: title)] }
      dependencies.playlistMusicClient.insertSong = { _, skip, route in
        actions.append(skip ? "insert-skip" : "insert-next")
        routes.append(route)
      }
      dependencies.playlistMusicClient.play = { actions.append("play") }
      dependencies.playlistMusicClient.playSongs = { _, _, _, _ in actions.append("queue-and-play") }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [(title: "Song", artist: "Artist")]))
      await model.playLike(RecommendationLike(artist: "Artist", title: "Like"), afterCurrent: true)
      hasCurrentEntry = false
      await model.playLike(RecommendationLike(artist: "Artist", title: "Empty"), afterCurrent: true)
      await model.playLike(RecommendationLike(artist: "Artist", title: "Next"), afterCurrent: false)
      return model
    }

    #expect(actions == ["insert-skip", "play", "queue-and-play", "insert-next"])
    #expect(routes == [.vinylFever, .vinylFever])
    #expect(model.errorMessage == nil)
  }

  @Test @MainActor
  func nowPlayingSongIDFollowsTheInjectedPlayerStream() async {
    let first = FeedbackSong(title: "First", artist: "Artist")
    let second = FeedbackSong(title: "Second", artist: "Artist")
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.currentEntry = {
        AsyncStream { continuation in
          continuation.yield(first)
          continuation.yield(second)
          continuation.finish()
        }
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [
        (title: "First", artist: "Artist"), (title: "Second", artist: "Artist"),
      ]))
      await model.observeCurrentEntry()
      return model
    }

    #expect(model.nowPlayingSongID?.hasSuffix("|1") == true)
  }

  @Test @MainActor
  func differentLibraryAndCatalogIDsMatchByTitleAndArtist() {
    let library = FeedbackSong(title: "Café", artist: "Bánd", catalogID: "i.library")
    let catalog = FeedbackSong(title: "Cafe", artist: "Band", catalogID: "catalog")
    #expect(MusicFeedback.matches(library, catalog))
  }

  @Test @MainActor
  func unauthorizedDoesNotResolveOrExposePlayback() async {
    var searches = 0
    let model = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { false }
      dependencies.playlistMusicClient.librarySongs = { _ in
        searches += 1
        return []
      }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(stagedPlaylist(tracks: [(title: "Song", artist: "Artist")]))
      await model.resolveSongs(through: 0)
      return model
    }

    #expect(!model.isAuthorized)
    #expect(searches == 0)
    #expect(model.resolvedSongs.isEmpty)
  }

  private func song(_ title: String, _ artist: String, id: String, playable: Bool = true) throws -> Song {
    let type = id.hasPrefix("i.") ? "library-songs" : "songs"
    var attributes: [String: Any] = ["name": title, "artistName": artist]
    if playable { attributes["playParams"] = ["id": id, "kind": "song"] }
    let data = try JSONSerialization.data(withJSONObject: [
      "id": id,
      "type": type,
      "attributes": attributes,
    ])
    return try JSONDecoder().decode(Song.self, from: data)
  }

  @MainActor
  private func djScript(preference: DJPreference, defaultEnabled: Bool) async throws -> (PlaybackRoute?, DJScript?) {
    let database = try MobileDatabase.openInMemory()
    let batch = RecommendationBatch(recordedAt: Date(timeIntervalSince1970: 1), host: "Test", playlist: "Staged",
      tracks: [RecommendationTrack(artist: "Artist", title: "Song", familiar: false, reasons: [],
        artistKnown: true, story: "A staged story.")])
    let playlist = PlaylistShelf.make(from: RecommendationLedgerReadResult(batches: [batch], skippedLines: 0),
      now: Date(timeIntervalSince1970: 2), calendar: .current, timeZone: .current)[0]
    try DJPreferenceStore.set(preference, for: DJPreferenceKey(playlist: playlist), in: database)
    var route: PlaybackRoute?
    var script: DJScript?
    await withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [try song("Song", "Artist", id: "song")] }
      dependencies.playlistMusicClient.playSongs = { _, _, selectedRoute, value in
        route = selectedRoute
        script = value
      }
      dependencies.networkPathClient.isOnline = { true }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(playlist)
      await model.play(playlist.songs[0].id, defaultDJEnabled: defaultEnabled)
    }
    return (route, script)
  }

  @MainActor
  private func playbackRoute(preference: DJPreference, defaultEnabled: Bool) async throws -> PlaybackRoute? {
    let database = try MobileDatabase.openInMemory()
    let playlist = stagedPlaylist(name: "Playlist", tracks: [(title: "Song", artist: "Artist")])
    try DJPreferenceStore.set(preference, for: DJPreferenceKey(playlist: playlist), in: database)
    var route: PlaybackRoute?
    await withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.playlists = { [] }
      dependencies.playlistMusicClient.librarySongs = { _ in [try song("Song", "Artist", id: "song")] }
      dependencies.playlistMusicClient.playSongs = { _, _, selectedRoute, _ in route = selectedRoute }
      dependencies.networkPathClient.isOnline = { true }
    }) {
      let model = PlaylistPlaybackModel()
      await model.prepare(playlist)
      await model.play(playlist.songs[0].id, defaultDJEnabled: defaultEnabled)
    }
    return route
  }

  private func musicPlaylist(_ name: String, id: String, songs: [Song] = []) throws -> Playlist {
    let trackData = songs.map { item -> [String: Any] in
      let type = item.id.rawValue.hasPrefix("i.") ? "library-songs" : "songs"
      return [
        "id": item.id.rawValue,
        "type": type,
        "attributes": ["name": item.title, "artistName": item.artistName],
      ]
    }
    let data = try JSONSerialization.data(withJSONObject: [
      "id": id,
      "type": "library-playlists",
      "attributes": ["name": name],
      "relationships": ["tracks": ["data": trackData]],
    ])
    return try JSONDecoder().decode(Playlist.self, from: data)
  }

  private func stagedPlaylist(
    name: String? = nil,
    recordedAt: TimeInterval = 1,
    tracks: [(title: String, artist: String)]
  ) -> PlaylistShelfPlaylist {
    let batch = RecommendationBatch(
      recordedAt: Date(timeIntervalSince1970: recordedAt), host: "Test", playlist: name,
      tracks: tracks.map { track in
        RecommendationTrack(artist: track.artist, title: track.title, familiar: false, reasons: [], artistKnown: true)
      }
    )
    return PlaylistShelf.make(from: RecommendationLedgerReadResult(batches: [batch], skippedLines: 0),
      now: Date(timeIntervalSince1970: recordedAt + 1), calendar: .current, timeZone: .current)[0]
  }
}

@MainActor
private final class CatchupAppendGate {
  private var continuation: CheckedContinuation<Void, Never>?
  private var isBlocked = false
  private var didFinish = false

  func block() async {
    isBlocked = true
    await withCheckedContinuation { continuation = $0 }
    didFinish = true
  }

  func waitUntilBlocked() async {
    while !isBlocked { await Task.yield() }
  }

  func release() {
    continuation?.resume()
    continuation = nil
  }

  func waitUntilFinished() async {
    while !didFinish { await Task.yield() }
  }
}

private actor PlaybackPlayGate {
  private var continuation: CheckedContinuation<Void, Never>?
  private var startContinuation: CheckedContinuation<Void, Never>?
  private var didStart = false

  func wait() async {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      didStart = true
      startContinuation?.resume()
      startContinuation = nil
    }
  }

  func waitUntilPlayStarts() async {
    if didStart { return }
    await withCheckedContinuation { startContinuation = $0 }
  }

  func release() {
    continuation?.resume()
    continuation = nil
  }
}

private actor PlaylistLookupGate {
  private var continuation: CheckedContinuation<[Playlist], Never>?
  private var startedContinuation: CheckedContinuation<Void, Never>?
  private var started = false

  func fetch() async -> [Playlist] {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      started = true
      startedContinuation?.resume()
      startedContinuation = nil
    }
  }

  func waitUntilStarted() async {
    guard !started else { return }
    await withCheckedContinuation { startedContinuation = $0 }
  }

  func release(_ playlists: [Playlist]) {
    continuation?.resume(returning: playlists)
    continuation = nil
  }
}

private final class OnlineBox: @unchecked Sendable {
  private let lock = NSLock()
  private var online = false

  var value: Bool {
    get { lock.withLock { online } }
    set { lock.withLock { online = newValue } }
  }
}
