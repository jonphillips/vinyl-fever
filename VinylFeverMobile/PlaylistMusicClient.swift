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
}

struct QueueEntry: Equatable, Sendable, Identifiable {
  var id: String
  var title: String
  var subtitle: String
  var artwork: Artwork?
}

enum MusicShuffleMode: Equatable, Sendable { case off, on }
enum MusicRepeatMode: Equatable, Sendable { case off, all, one }

private enum QueueEntryUnavailableError: LocalizedError {
  case unavailable
  var errorDescription: String? { "Music doesn’t make its queue available to other apps." }
}

@DependencyClient
struct PlaylistMusicClient: Sendable {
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
  var playlists: @MainActor @Sendable () async throws -> [Playlist]
  var playlistDetails: @MainActor @Sendable (Playlist) async throws -> Playlist
  var librarySongs: @MainActor @Sendable (String) async throws -> [Song]
  var catalogSongs: @MainActor @Sendable (String, Int) async throws -> [Song]
  var catalogSongsByIDs: @MainActor @Sendable ([String]) async throws -> [Song]
  var playPlaylist: @MainActor @Sendable (Playlist, Playlist.Entry) async throws -> Void
  var startSong: @MainActor @Sendable (Song) async throws -> Void
  var appendSongs: @MainActor @Sendable ([Song]) async throws -> Void
  var playSongs: @MainActor @Sendable ([Song], Song) async throws -> Void
  var insertSong: @MainActor @Sendable (Song, Bool) async throws -> Void
  var play: @MainActor @Sendable () async throws -> Void
  var pause: @MainActor @Sendable () async throws -> Void
  var skipToPrevious: @MainActor @Sendable () async throws -> Void
  var seekToStart: @MainActor @Sendable () async throws -> Void
  var skipToNext: @MainActor @Sendable () async throws -> Void
  var upNext: @MainActor @Sendable () -> [QueueEntry] = { [] }
  var playEntry: @MainActor @Sendable (String) async throws -> Void
  var shuffleMode: @MainActor @Sendable () -> MusicShuffleMode = { .off }
  var setShuffleMode: @MainActor @Sendable (MusicShuffleMode) -> Void
  var repeatMode: @MainActor @Sendable () -> MusicRepeatMode = { .off }
  var setRepeatMode: @MainActor @Sendable (MusicRepeatMode) -> Void
}

extension PlaylistMusicClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum PlaylistMusicClientKey: DependencyKey {
  static let liveValue = PlaylistMusicClient(
    isAuthorized: { MusicAuthorization.currentStatus == .authorized },
    hasCurrentEntry: { SystemMusicPlayer.shared.queue.currentEntry != nil },
    playbackTime: { SystemMusicPlayer.shared.playbackTime },
    seek: { time in SystemMusicPlayer.shared.playbackTime = time },
    currentEntry: {
      AsyncStream { continuation in
        let queue = SystemMusicPlayer.shared.queue
        let observation = Task { @MainActor in
          func currentSong() -> FeedbackSong? {
            guard let entry = queue.currentEntry else { return nil }
            let artist: String
            if case let .song(song)? = entry.item {
              artist = song.artistName
            } else {
              artist = entry.subtitle ?? ""
            }
            return FeedbackSong(title: entry.title, artist: artist)
          }
          continuation.yield(currentSong())
          for await _ in queue.objectWillChange.values {
            await Task.yield()
            continuation.yield(currentSong())
          }
        }
        continuation.onTermination = { _ in observation.cancel() }
      }
    },
    nowPlaying: {
      AsyncStream { continuation in
        let player = SystemMusicPlayer.shared
        let observation = Task { @MainActor in
          func currentItem() -> NowPlayingItem? {
            guard let entry = player.queue.currentEntry else { return nil }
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
              isPlaying: player.state.playbackStatus == .playing)
          }
          let firstItem = currentItem()
          continuation.yield(firstItem)
          let changes = Publishers.Merge(player.queue.objectWillChange, player.state.objectWillChange)
          for await _ in changes.values {
            await Task.yield()
            continuation.yield(currentItem())
          }
        }
        continuation.onTermination = { _ in observation.cancel() }
      }
    },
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
    playPlaylist: { playlist, entry in
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(playlist: playlist, startingAt: entry)
      try await player.play()
    },
    startSong: { song in
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(for: [song], startingAt: song)
      try await player.play()
    },
    appendSongs: { songs in
      try await SystemMusicPlayer.shared.queue.insert(songs, position: .tail)
    },
    playSongs: { songs, startingSong in
      let player = SystemMusicPlayer.shared
      player.queue = MusicPlayer.Queue(for: songs, startingAt: startingSong)
      try await player.play()
    },
    insertSong: { song, skip in
      let player = SystemMusicPlayer.shared
      try await player.queue.insert(song, position: .afterCurrentEntry)
      if skip { try await player.skipToNextEntry() }
    },
    play: { try await SystemMusicPlayer.shared.play() },
    pause: { SystemMusicPlayer.shared.pause() },
    skipToPrevious: { try await SystemMusicPlayer.shared.skipToPreviousEntry() },
    seekToStart: { SystemMusicPlayer.shared.restartCurrentEntry() },
    skipToNext: { try await SystemMusicPlayer.shared.skipToNextEntry() },
    upNext: { [] },
    playEntry: { _ in throw QueueEntryUnavailableError.unavailable },
    shuffleMode: {
      SystemMusicPlayer.shared.state.shuffleMode == .songs ? .on : .off
    },
    setShuffleMode: { mode in
      SystemMusicPlayer.shared.state.shuffleMode = mode == .on ? .songs : .off
    },
    repeatMode: {
      switch SystemMusicPlayer.shared.state.repeatMode {
      case nil, .some(.none): .off
      case .some(.all): .all
      case .some(.one): .one
      @unknown default: .off
      }
    },
    setRepeatMode: { mode in
      switch mode {
      case .off: SystemMusicPlayer.shared.state.repeatMode = .none
      case .all: SystemMusicPlayer.shared.state.repeatMode = .all
      case .one: SystemMusicPlayer.shared.state.repeatMode = .one
      }
    }
  )
}

extension DependencyValues {
  var playlistMusicClient: PlaylistMusicClient {
    get { self[PlaylistMusicClientKey.self] }
    set { self[PlaylistMusicClientKey.self] = newValue }
  }
}
