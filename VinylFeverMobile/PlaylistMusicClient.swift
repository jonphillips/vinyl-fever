import Dependencies
import DependenciesMacros
import Combine
import Foundation
import MusicKit
import VinylFeverNotes

struct NowPlayingItem: Equatable, Sendable {
  var song: FeedbackSong
  var album: String? = nil
  var catalogID: String? = nil
  var catalogURL: URL? = nil
  var duration: TimeInterval? = nil
  var artwork: Artwork?
  var isPlaying: Bool
  var itemMissing: Bool = false
}

enum MusicShuffleMode: Equatable, Sendable { case off, on }
enum MusicRepeatMode: Equatable, Sendable { case off, all, one }

@DependencyClient
struct PlaylistMusicClient: Sendable {
  var playbackRoute: @MainActor @Sendable () -> PlaybackRoute = { .music }
  var isAuthorized: @MainActor @Sendable () -> Bool = { false }
  var hasCurrentEntry: @MainActor @Sendable () -> Bool = { false }
  var playbackTime: @MainActor @Sendable () -> TimeInterval = { 0 }
  var seek: @MainActor @Sendable (TimeInterval) -> Void
  var currentEntry: @MainActor @Sendable () -> AsyncStream<FeedbackSong?> = {
    AsyncStream { $0.finish() }
  }
  var nowPlaying: @MainActor @Sendable () -> AsyncStream<NowPlayingItem?> = {
    AsyncStream { $0.finish() }
  }
  var nowPlayingItem: @MainActor @Sendable () -> NowPlayingItem? = { nil }
  var playbackErrors: @MainActor @Sendable () -> AsyncStream<String> = { AsyncStream { $0.finish() } }
  var playlists: @MainActor @Sendable () async throws -> [Playlist]
  var playlistDetails: @MainActor @Sendable (Playlist) async throws -> Playlist
  var librarySongs: @MainActor @Sendable (String) async throws -> [Song]
  var catalogSongs: @MainActor @Sendable (String, Int) async throws -> [Song]
  var catalogSongsByIDs: @MainActor @Sendable ([String]) async throws -> [Song]
  var playPlaylist: @MainActor @Sendable (Playlist, Playlist.Entry, PlaybackRoute, DJScript?) async throws -> Void
  var startSong: @MainActor @Sendable (Song, PlaybackRoute) async throws -> Void
  var appendSongs: @MainActor @Sendable ([Song]) async throws -> Void
  var playSongs: @MainActor @Sendable ([Song], Song, PlaybackRoute, DJScript?) async throws -> Void
  var insertSong: @MainActor @Sendable (Song, Bool, PlaybackRoute) async throws -> Void
  var play: @MainActor @Sendable () async throws -> Void
  var pause: @MainActor @Sendable () async throws -> Void
  var skipToPrevious: @MainActor @Sendable () async throws -> Void
  var seekToStart: @MainActor @Sendable () async throws -> Void
  var skipToNext: @MainActor @Sendable () async throws -> Void
  var shuffleMode: @MainActor @Sendable () -> MusicShuffleMode = { .off }
  var setShuffleMode: @MainActor @Sendable (MusicShuffleMode) -> Void
  var repeatMode: @MainActor @Sendable () -> MusicRepeatMode = { .off }
  var setRepeatMode: @MainActor @Sendable (MusicRepeatMode) -> Void
  var upNext: @MainActor @Sendable () -> [UpNextSong] = { [] }
  var playUpNext: @MainActor @Sendable (String) async throws -> Void
}

extension PlaylistMusicClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum PlaylistMusicClientKey: DependencyKey {
  typealias Value = PlaylistMusicClient
  @MainActor private static let djPlayback = DJPlaybackController()
  static let liveValue = PlaylistMusicClient(
    playbackRoute: { djPlayback.currentRoute() },
    isAuthorized: { MusicAuthorization.currentStatus == .authorized },
    hasCurrentEntry: {
      if djPlayback.currentRoute() == .vinylFever { return ApplicationMusicPlayer.shared.queue.currentEntry != nil }
      return SystemMusicPlayer.shared.queue.currentEntry != nil
    },
    playbackTime: {
      djPlayback.currentRoute() == .vinylFever
        ? ApplicationMusicPlayer.shared.playbackTime
        : SystemMusicPlayer.shared.playbackTime
    },
    seek: { time in
      if djPlayback.currentRoute() == .vinylFever { ApplicationMusicPlayer.shared.playbackTime = time }
      else { SystemMusicPlayer.shared.playbackTime = time }
    },
    currentEntry: {
      AsyncStream { continuation in
        let system = SystemMusicPlayer.shared
        let application = ApplicationMusicPlayer.shared
        let observation = Task { @MainActor in
          @MainActor func currentSong() -> FeedbackSong? {
            let entry = djPlayback.currentRoute() == .vinylFever
              ? application.queue.currentEntry : system.queue.currentEntry
            guard let entry else { return nil }
            let artist: String
            if case let .song(song)? = entry.item {
              artist = song.artistName
            } else {
              artist = entry.subtitle ?? ""
            }
            return FeedbackSong(title: entry.title, artist: artist)
          }
          continuation.yield(currentSong())
          for await _ in Publishers.Merge(system.queue.objectWillChange, application.queue.objectWillChange).values {
            await Task.yield()
            continuation.yield(currentSong())
          }
        }
        continuation.onTermination = { _ in observation.cancel() }
      }
    },
    nowPlaying: {
      AsyncStream { continuation in
        let system = SystemMusicPlayer.shared
        let application = ApplicationMusicPlayer.shared
        let observation = Task { @MainActor in
          @MainActor func currentItem() -> NowPlayingItem? {
            let isApplicationPlayer = djPlayback.currentRoute() == .vinylFever
            let entry = isApplicationPlayer ? application.queue.currentEntry : system.queue.currentEntry
            guard let entry else { return nil }
            let artist: String
            if case let .song(song)? = entry.item {
              artist = song.artistName
            } else {
              artist = entry.subtitle ?? ""
            }
            let song: Song?
            if case let .song(value)? = entry.item { song = value } else { song = nil }
            return NowPlayingItem(song: FeedbackSong(title: entry.title, artist: artist,
              album: song?.albumTitle, catalogID: song?.id.rawValue,
              duration: song?.duration.map { "\(Int($0.rounded()))" }),
              album: song?.albumTitle, catalogID: song?.id.rawValue, catalogURL: song?.url,
              duration: song?.duration, artwork: entry.artwork,
              isPlaying: isApplicationPlayer
                ? application.state.playbackStatus == .playing
                : system.state.playbackStatus == .playing, itemMissing: song == nil)
          }
          let firstItem = currentItem()
          continuation.yield(firstItem)
          var previousItem = firstItem
          let changes = Publishers.MergeMany([
            system.queue.objectWillChange, system.state.objectWillChange,
            application.queue.objectWillChange, application.state.objectWillChange
          ])
          for await _ in changes.values {
            await Task.yield()
            let nextItem = currentItem()
            if nextItem != previousItem {
              continuation.yield(nextItem)
              previousItem = nextItem
            }
          }
        }
        continuation.onTermination = { _ in observation.cancel() }
      }
    },
    nowPlayingItem: {
      let isApplicationPlayer = djPlayback.currentRoute() == .vinylFever
      let player = isApplicationPlayer ? ApplicationMusicPlayer.shared : nil
      let entry = player?.queue.currentEntry ?? SystemMusicPlayer.shared.queue.currentEntry
      guard let entry else { return nil }
      let song: Song?
      if case let .song(value)? = entry.item { song = value } else { song = nil }
      let playing = isApplicationPlayer
        ? ApplicationMusicPlayer.shared.state.playbackStatus == .playing
        : SystemMusicPlayer.shared.state.playbackStatus == .playing
      let feedback = FeedbackSong(title: entry.title, artist: song?.artistName ?? entry.subtitle ?? "",
        album: song?.albumTitle, catalogID: song?.id.rawValue,
        playCount: song?.playCount,
        releaseDate: song?.releaseDate.map { ISO8601DateFormatter().string(from: $0) },
        duration: song?.duration.map { "\(Int($0.rounded()))" })
      return NowPlayingItem(song: feedback, album: song?.albumTitle, catalogID: song?.id.rawValue,
        catalogURL: song?.url, duration: song?.duration, artwork: entry.artwork, isPlaying: playing,
        itemMissing: song == nil)
    },
    playbackErrors: { djPlayback.errors() },
    playlists: {
      var request = MusicLibraryRequest<Playlist>()
      request.limit = 1_000
      return Array(try await request.response().items)
    },
    playlistDetails: { playlist in
      try await playlist.with(.entries, .tracks, preferredSource: .library)
    },
    librarySongs: { title in
      var request = MusicLibrarySearchRequest(term: title, types: [Song.self])
      request.limit = 25
      return Array(try await request.response().songs)
    },
    catalogSongs: { term, limit in
      var request = MusicCatalogSearchRequest(term: term, types: [Song.self])
      request.limit = limit
      return Array(try await request.response().songs)
    },
    catalogSongsByIDs: { rawIDs in
      // Batches keep each request well under Apple Music's per-request ID limit.
      let ids = rawIDs.map(MusicItemID.init(rawValue:))
      var songs: [Song] = []
      for start in stride(from: 0, to: ids.count, by: 100) {
        let batch = Array(ids[start..<min(start + 100, ids.count)])
        var request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: batch)
        request.limit = batch.count
        songs += try await request.response().items
      }
      return songs
    },
    playPlaylist: { playlist, entry, route, script in
      if route == .vinylFever {
        let detailedPlaylist = try await playlist.with(.entries, .tracks, preferredSource: .library)
        let songs = detailedPlaylist.entries?.compactMap({ entry -> Song? in
          if case let .song(song)? = entry.item { return song }
          return nil
        }) ?? []
        guard !songs.isEmpty else { throw PlaylistPlaybackError.noPlayablePlaylistEntries }
        let startingSong = songs.first(where: { $0.title == entry.title && $0.artistName == entry.artistName })
          ?? songs.first
        guard let startingSong else { throw PlaylistPlaybackError.noPlayablePlaylistEntries }
        try await djPlayback.start(songs, at: startingSong, script: script)
        return
      }
      djPlayback.stop()
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(playlist: playlist, startingAt: entry)
      try await player.play()
    },
    startSong: { song, route in
      if route == .vinylFever {
        try await djPlayback.start([song], at: song)
        return
      }
      djPlayback.stop()
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(for: [song], startingAt: song)
      try await player.play()
    },
    appendSongs: { songs in
      try await SystemMusicPlayer.shared.queue.insert(songs, position: .tail)
    },
    playSongs: { songs, startingSong, route, script in
      if route == .vinylFever {
        try await djPlayback.start(songs, at: startingSong, script: script)
        return
      }
      djPlayback.stop()
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(for: songs, startingAt: startingSong)
      try await player.play()
    },
    insertSong: { song, skip, route in
      if route == .vinylFever, djPlayback.playNext(song) {
        return
      }
      djPlayback.stop()
      let player = SystemMusicPlayer.shared
      try await player.queue.insert(song, position: .afterCurrentEntry)
      if skip { try await player.skipToNextEntry() }
    },
    play: {
      if djPlayback.currentRoute() == .vinylFever { try await djPlayback.play() }
      else { try await SystemMusicPlayer.shared.play() }
    },
    pause: {
      if djPlayback.currentRoute() == .vinylFever { ApplicationMusicPlayer.shared.pause() }
      else { SystemMusicPlayer.shared.pause() }
    },
    skipToPrevious: {
      if djPlayback.currentRoute() == .vinylFever { try await ApplicationMusicPlayer.shared.skipToPreviousEntry() }
      else { try await SystemMusicPlayer.shared.skipToPreviousEntry() }
    },
    seekToStart: {
      if djPlayback.currentRoute() == .vinylFever { ApplicationMusicPlayer.shared.restartCurrentEntry() }
      else { SystemMusicPlayer.shared.restartCurrentEntry() }
    },
    skipToNext: {
      if djPlayback.currentRoute() == .vinylFever { try await ApplicationMusicPlayer.shared.skipToNextEntry() }
      else { try await SystemMusicPlayer.shared.skipToNextEntry() }
    },
    shuffleMode: {
      if djPlayback.currentRoute() == .vinylFever { return djPlayback.isShuffled ? .on : .off }
      return SystemMusicPlayer.shared.state.shuffleMode == .songs ? .on : .off
    },
    setShuffleMode: { mode in
      if djPlayback.currentRoute() == .vinylFever {
        djPlayback.setShuffle(mode == .on)
        return
      }
      SystemMusicPlayer.shared.state.shuffleMode = mode == .on ? .songs : .off
    },
    repeatMode: {
      if djPlayback.currentRoute() == .vinylFever { return .off }
      switch SystemMusicPlayer.shared.state.repeatMode {
      case nil, .some(.none): return MusicRepeatMode.off
      case .some(.all): return MusicRepeatMode.all
      case .some(.one): return MusicRepeatMode.one
      @unknown default: return MusicRepeatMode.off
      }
    },
    setRepeatMode: { mode in
      if djPlayback.currentRoute() == .vinylFever { return }
      switch mode {
      case .off: SystemMusicPlayer.shared.state.repeatMode = MusicPlayer.RepeatMode.none
      case .all: SystemMusicPlayer.shared.state.repeatMode = .all
      case .one: SystemMusicPlayer.shared.state.repeatMode = .one
      }
    },
    upNext: { djPlayback.currentRoute() == .vinylFever ? djPlayback.upcoming() : [] },
    playUpNext: { songID in try await djPlayback.playNow(songID: songID) }
  )
}

private enum PlaylistPlaybackError: LocalizedError {
  case noPlayablePlaylistEntries
  var errorDescription: String? { "This playlist has no playable songs." }
}

extension DependencyValues {
  var playlistMusicClient: PlaylistMusicClient {
    get { self[PlaylistMusicClientKey.self] }
    set { self[PlaylistMusicClientKey.self] = newValue }
  }
}

@MainActor
struct IntentPlaybackSnapshot {
  var route: PlaybackRoute
  var item: NowPlayingItem?
  var playbackTime: TimeInterval
}

@MainActor
struct IntentPlaybackReader {
  @Dependency(\.playlistMusicClient) private var client

  func read() -> IntentPlaybackSnapshot {
    IntentPlaybackSnapshot(route: client.playbackRoute(), item: client.nowPlayingItem(),
      playbackTime: client.playbackTime())
  }
}
