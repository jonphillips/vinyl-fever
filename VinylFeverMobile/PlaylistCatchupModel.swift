import Dependencies
import DependenciesMacros
import Foundation
import MusicKit
import Observation
import OSLog
import VinylFeverNotes

@DependencyClient
struct PlaylistCatchupFolderClient {
  var read: @Sendable () async throws -> TrackedPlaylistFolderRead
}

extension PlaylistCatchupFolderClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum PlaylistCatchupFolderClientKey: DependencyKey {
  static let liveValue = PlaylistCatchupFolderClient {
    try await Task.detached {
      try ProbeBookmarkStore.withFolder { TrackedPlaylistFolderReader.read(folder: $0) }
    }.value
  }
}

extension DependencyValues {
  var playlistCatchupFolderClient: PlaylistCatchupFolderClient {
    get { self[PlaylistCatchupFolderClientKey.self] }
    set { self[PlaylistCatchupFolderClientKey.self] = newValue }
  }
}

extension PlaylistShelfSong {
  /// A Catchup song as a shelf row: its sources are the row's labels.
  init(catchup song: PlaylistCatchupSong) {
    self.init(id: song.id, title: song.title, artist: song.artist, album: song.album,
      year: song.releaseDate.flatMap { Int($0.prefix(4)) }, familiarity: "",
      why: nil, like: [], details: song.sources)
  }
}

@MainActor
@Observable
final class PlaylistCatchupModel {
  static let earliestListeningDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2018, month: 1, day: 1))!

  private(set) var songs: [PlaylistCatchupSong] = []
  private(set) var playedIDs: Set<String> = []
  private(set) var sources: [String] = []
  private(set) var isLoading = false
  private(set) var isAvailable = false
  private(set) var hasUnreadableFiles = false
  private(set) var errorMessage: String?
  private(set) var needsRefreshWhenOnline = false
  var sourceFilter: String?

  @ObservationIgnored @Dependency(\.keepLibraryClient) private var keepClient
  @ObservationIgnored @Dependency(\.playlistListeningLogClient) private var listeningClient
  @ObservationIgnored @Dependency(\.date.now) private var now
  @ObservationIgnored @Dependency(\.mobileCacheDatabase) private var database
  @ObservationIgnored @Dependency(\.playlistCatchupFolderClient) private var folderClient
  @ObservationIgnored @Dependency(\.playlistMusicClient) private var musicClient
  @ObservationIgnored @Dependency(\.networkPathClient) private var network
  private var didLoadCache = false

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever.mobile",
    category: "playback")

  var unplayedSongs: [PlaylistCatchupSong] {
    PlaylistCatchup.filtered(songs, source: sourceFilter).filter { !playedIDs.contains($0.id) }
  }
  var playedSongs: [PlaylistCatchupSong] {
    PlaylistCatchup.filtered(songs, source: sourceFilter).filter { playedIDs.contains($0.id) }
  }
  var displayedSongs: [PlaylistCatchupSong] { unplayedSongs + playedSongs }

  func loadCache() {
    guard !didLoadCache else { return }
    didLoadCache = true
    guard keepClient.isAuthorized(), let database else { return }
    do {
      let cached = try ShelfCache.loadCatchup(from: database)
      playedIDs = try ShelfCache.loadCatchupPlayedIDs(from: database)
      guard !cached.isEmpty else { return }
      songs = cached
      sources = PlaylistCatchup.sources(in: cached)
      isAvailable = true
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func notePlaying(_ entry: FeedbackSong?) {
    guard let entry, let database else { return }
    do {
      let run = try ShelfCache.loadCatchupRun(from: database)
      let newIDs = PlaylistCatchup.playedBefore(entry, in: run).filter { !playedIDs.contains($0) }
      guard !newIDs.isEmpty else { return }
      try ShelfCache.markCatchupPlayed(newIDs, at: now, to: database)
      playedIDs.formUnion(newIDs)
    } catch {
      Self.logger.error("Couldn't mark Catchup songs played: \(error.localizedDescription, privacy: .public)")
    }
  }

  func observeCurrentEntry() async {
    for await entry in musicClient.currentEntry() { notePlaying(entry) }
  }

  func noteCurrentEntry() async {
    var entries = musicClient.currentEntry().makeAsyncIterator()
    notePlaying(await entries.next() ?? nil)
  }

  func markPlayed(_ id: String) { updateMarks([id], played: true) }

  func markPlayedThrough(_ id: String) {
    guard let index = unplayedSongs.firstIndex(where: { $0.id == id }) else { return }
    updateMarks(unplayedSongs.prefix(through: index).map(\.id), played: true)
  }

  func markUnplayed(_ id: String) { updateMarks([id], played: false) }

  private func updateMarks(_ ids: [String], played: Bool) {
    guard let database else { return }
    do {
      if played {
        let newIDs = ids.filter { !playedIDs.contains($0) }
        try ShelfCache.markCatchupPlayed(newIDs, at: now, to: database)
        playedIDs.formUnion(newIDs)
      } else {
        try ShelfCache.removeCatchupPlayed(ids, from: database)
        playedIDs.subtract(ids)
      }
    } catch {
      Self.logger.error("Couldn't update Catchup marks: \(error.localizedDescription, privacy: .public)")
    }
  }

  func refresh(currentWeeklyTrackKeys: Set<String> = []) async {
    isLoading = true
    defer { isLoading = false }
    guard keepClient.isAuthorized() else {
      isAvailable = false
      songs = []
      sources = []
      errorMessage = "Authorize Apple Music to build Playlist Catchup."
      return
    }
    guard network.isOnline() else {
      needsRefreshWhenOnline = true
      return
    }
    do {
      let folderRead = try await folderClient.read()
      let library = try await keepClient.libraryPlaylists()
      let roles = try await keepClient.readRoles()
      let keptPlaylists = library.filter { playlist in
        KeptPlaylistRule.counts(role: Self.role(for: playlist, in: library, roles: roles),
          isJonsOwn: playlist.isJonsOwn, name: playlist.name, vinylFeverNames: folderRead.vinylFeverNames)
      }
      let keeperTrackKeys = Set(try await keepClient.keptTrackKeys(keptPlaylists).keys)
      let plays = try await listeningClient.read(Self.earliestListeningDate, now)
      let heardKeys = Set(plays.map { ListeningTextNormalizer.trackKey(artist: $0.item.artist, title: $0.item.title) })
      songs = PlaylistCatchup.make(snapshots: folderRead.snapshots, heardTrackKeys: heardKeys,
        keeperTrackKeys: keeperTrackKeys, currentWeeklyTrackKeys: currentWeeklyTrackKeys)
      sources = PlaylistCatchup.sources(in: songs)
      if let database {
        try ShelfCache.replaceCatchup(songs, to: database)
        let currentIDs = Set(songs.map(\.id))
        try ShelfCache.pruneCatchupPlayed(keeping: currentIDs, in: database)
        playedIDs.formIntersection(currentIDs)
      }
      if let sourceFilter, !sources.contains(sourceFilter) { self.sourceFilter = nil }
      hasUnreadableFiles = folderRead.unreadableFileCount > 0
      isAvailable = true
      errorMessage = nil
      needsRefreshWhenOnline = false
    } catch is CancellationError {
      return
    } catch ProbeBookmarkError.folderNotSelected, ProbeBookmarkError.accessRefused {
      isAvailable = false
      songs = []
      sources = []
      hasUnreadableFiles = false
      errorMessage = "Grant iCloud folder access in Setup to read tracked playlists."
    } catch {
      if network.isOnline() {
        errorMessage = error.localizedDescription
      } else {
        hasUnreadableFiles = false
        errorMessage = nil
        needsRefreshWhenOnline = true
      }
    }
  }

  private static func role(
    for playlist: KeepLibraryPlaylist, in library: [KeepLibraryPlaylist], roles: PlaylistRoles?
  ) -> PlaylistRole? {
    guard let roles else { return nil }
    if let match = roles.playlists.first(where: { $0.persistentID == playlist.id }) { return match.role }
    guard library.filter({ $0.name == playlist.name }).count == 1,
      let match = roles.playlists.first(where: { $0.name == playlist.name }) else { return nil }
    return match.role
  }
}
