import Dependencies
import DependenciesMacros
import Foundation
import GRDB
import Observation
import SQLiteData
import VinylFeverNotes

enum PlaylistShelfSegment: String, CaseIterable, Equatable, Identifiable {
  case active
  case archived

  var id: Self { self }
}

enum PlaylistShelfSelection: Hashable {
  case catchup
  case playlist(String)
}

struct WeeklyPlaylistPresentation: Equatable {
  let revealsPicks: Bool
  let calledItSongIDs: Set<String>
  let summary: String?

  init(playlist: PlaylistShelfPlaylist, isFinished: Bool, progress: PlaylistProgressResult?) {
    let appleSongs = playlist.songs.filter { $0.source == "apple-new-music" }
    revealsPicks = isFinished
    calledItSongIDs = isFinished
      ? Set(appleSongs.filter { $0.picked == true }.map(\.id))
      : []
    guard isFinished, let progress else {
      summary = nil
      return
    }
    func isKept(_ song: PlaylistShelfSong) -> Bool {
      if case .kept? = progress.songs[song.id] { return true }
      return false
    }
    let pickedSongs = appleSongs.filter { $0.picked == true }
    let keptPicked = pickedSongs.filter(isKept).count
    let keptUnpicked = appleSongs.filter { $0.picked != true && isKept($0) }.count
    summary = "The chat picked \(pickedSongs.count); you kept \(keptPicked) of them, and \(keptUnpicked) it didn’t pick."
  }

  func showsCalledIt(for songID: String) -> Bool {
    revealsPicks && calledItSongIDs.contains(songID)
  }
}

@DependencyClient
struct PlaylistShelfClient {
  var read: @Sendable () async throws -> RecommendationLedgerFolderRead
}

extension PlaylistShelfClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum PlaylistShelfClientKey: DependencyKey {
  static let liveValue = PlaylistShelfClient {
    try await Task.detached {
      try ProbeBookmarkStore.withFolder { folder in
        RecommendationLedgerFolderReader.read(folder: folder)
      }
    }.value
  }
}

extension DependencyValues {
  var playlistShelfClient: PlaylistShelfClient {
    get { self[PlaylistShelfClientKey.self] }
    set { self[PlaylistShelfClientKey.self] = newValue }
  }
}

@MainActor
@Observable
final class PlaylistShelfModel {
  enum Destination: Hashable, Identifiable {
    case setup
    var id: Self { self }
  }

  private(set) var playlists: [PlaylistShelfPlaylist] = []
  private(set) var creationEvents: [PlaylistCreationEvent] = []
  private(set) var hasUnreadableFiles = false
  private(set) var isLoading = false
  private(set) var requiresFolderAccess = false
  private(set) var libraryPlaylists: [KeepLibraryPlaylist]?
  private(set) var selectedSegment: PlaylistShelfSegment = .active
  var selection: PlaylistShelfSelection?
  var destination: Destination?

  @ObservationIgnored
  @Dependency(\.playlistShelfClient) private var client
  @ObservationIgnored
  @Dependency(\.keepLibraryClient) private var keepClient
  @ObservationIgnored
  @Dependency(\.date.now) private var now
  @ObservationIgnored
  @Dependency(\.mobileCacheDatabase) private var database

  private var didLoadCache = false
  private var shelfCache = MobileShelfCache.empty
  private var latestCreationEvents: [String: PlaylistCreationEvent] = [:]

  private var libraryPlaylistNames: [String]? {
    guard let libraryPlaylists else { return nil }
    return libraryPlaylists.map(\.name)
  }

  private var archivedPlaylistIDs: Set<String> {
    PlaylistArchive.archivedPlaylistIDs(from: playlists, libraryPlaylistNames: libraryPlaylistNames,
      creationEventsByBatch: latestCreationEvents, now: now)
  }

  var displayedPlaylists: [PlaylistShelfPlaylist] {
    playlists(in: selectedSegment).filter { $0.id != weeklyPlaylist?.id }
  }

  var weeklyPlaylist: PlaylistShelfPlaylist? {
    playlists.filter { playlist in
      guard playlist.batch.kind == "new-music-weekly", let date = playlist.batch.batchDate else { return false }
      return now.timeIntervalSince(date) <= 6 * 86_400 && now >= date
    }.max { ($0.batch.batchDate ?? .distantPast) < ($1.batch.batchDate ?? .distantPast) }
  }

  var weeklyTrackKeys: Set<String> {
    Set((weeklyPlaylist?.songs ?? []).map {
      ListeningTextNormalizer.trackKey(artist: $0.artist, title: $0.title)
    })
  }

  /// The empty segment's message, only once the ledger has been read with folder access.
  var emptyMessage: String? {
    guard !isLoading, !requiresFolderAccess, displayedPlaylists.isEmpty else { return nil }
    switch selectedSegment {
    case .archived: return "Playlists you delete in Music move here."
    case .active where !playlists.isEmpty: return "No active playlists. Ask the chat for a new one."
    case .active: return "No Vinyl Fever playlists yet. Ask the chat for some."
    }
  }

  func playlists(in segment: PlaylistShelfSegment) -> [PlaylistShelfPlaylist] {
    let archivedIDs = archivedPlaylistIDs
    return playlists.filter { archivedIDs.contains($0.id) == (segment == .archived) }
  }

  func count(in segment: PlaylistShelfSegment) -> Int {
    playlists(in: segment).count
  }

  func isArchived(_ playlist: PlaylistShelfPlaylist) -> Bool {
    archivedPlaylistIDs.contains(playlist.id)
  }

  func archiveStatusText(for playlist: PlaylistShelfPlaylist) -> String? {
    isArchived(playlist) ? "No longer in your Music library." : nil
  }

  func isNotInMusicYet(_ playlist: PlaylistShelfPlaylist) -> Bool {
    guard keepClient.isAuthorized(), let libraryPlaylistNames,
      let name = playlist.batch.playlist?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
      !libraryPlaylistNames.contains(name)
    else { return false }
    let key = PlaylistCreationsCodec.batchKey(host: playlist.batch.host, recordedAt: playlist.batch.recordedAt)
    return latestCreationEvents[key]?.kind != .created
  }

  func creationStatusText(for playlist: PlaylistShelfPlaylist) -> String? {
    guard isNotInMusicYet(playlist) else { return nil }
    let key = PlaylistCreationsCodec.batchKey(host: playlist.batch.host, recordedAt: playlist.batch.recordedAt)
    guard let event = latestCreationEvents[key], event.kind == .needsReview else { return "Not in Music yet" }
    if event.error != nil, event.skipped?.isEmpty != false { return "Needs you · Apple Music error" }
    let count = event.skipped?.count ?? 0
    return count == 1 ? "Needs you · 1 song needs you" : "Needs you · \(count) songs need you"
  }

  func selectSegment(_ segment: PlaylistShelfSegment) {
    let playlistIDs = Set(playlists(in: segment).map(\.id))
    selectedSegment = segment
    if case let .playlist(playlistID)? = selection,
      playlistID != weeklyPlaylist?.id, !playlistIDs.contains(playlistID) {
      selection = nil
    }
  }

  func selectFirstPlaylistIfNeeded() {
    guard selection == nil else { return }
    if let weeklyPlaylist { selection = .playlist(weeklyPlaylist.id) }
    else if let first = displayedPlaylists.first { selection = .playlist(first.id) }
  }

  func refresh() async {
    loadCacheIfNeeded()
    isLoading = true
    defer { isLoading = false }
    do {
      let result = try await client.read()
      requiresFolderAccess = false
      let merged = ShelfCache.mergeShelf(result, with: shelfCache)
      shelfCache = merged
      playlists = PlaylistShelf.make(
        from: RecommendationLedgerReadResult(batches: merged.batches, skippedLines: 0),
        now: now, calendar: .current, timeZone: .current
      )
      creationEvents = merged.creationEvents
      latestCreationEvents = PlaylistCreationsCodec.latestEvents(merged.creationEvents)
      if let database {
        do {
          try ShelfCache.writeShelf(merged, to: database)
        } catch {
          NSLog("Vinyl Fever mobile shelf cache could not be saved: %@", error.localizedDescription)
        }
      }
      if keepClient.isAuthorized() {
        do {
          libraryPlaylists = try await keepClient.libraryPlaylists()
          if let libraryPlaylists, let database { try ShelfCache.replaceLibrary(libraryPlaylists, to: database) }
        } catch {
          // Keep the last successfully read Music library snapshot.
        }
      } else {
        libraryPlaylists = nil
      }
      hasUnreadableFiles = (result.totalFileCount > 0 && result.unreadableFileCount > 0)
        || result.creations.unreadableFileCount > 0 || result.creations.skippedLines > 0
      if case let .playlist(playlistID)? = selection,
        !playlists.contains(where: { $0.id == playlistID }) {
        selection = nil
      }
    } catch ProbeBookmarkError.folderNotSelected, ProbeBookmarkError.accessRefused {
      requiresFolderAccess = true
      playlists = []
      libraryPlaylists = nil
      if case .playlist? = selection { selection = nil }
      hasUnreadableFiles = false
    } catch {
      requiresFolderAccess = false
      hasUnreadableFiles = true
    }
  }

  func loadCache() {
    loadCacheIfNeeded()
  }

  private func loadCacheIfNeeded() {
    guard !didLoadCache else { return }
    didLoadCache = true
    guard let database else { return }
    do {
      let cache = try ShelfCache.load(from: database)
      shelfCache = cache
      playlists = PlaylistShelf.make(
        from: RecommendationLedgerReadResult(batches: cache.batches, skippedLines: 0),
        now: now, calendar: .current, timeZone: .current
      )
      creationEvents = cache.creationEvents
      latestCreationEvents = PlaylistCreationsCodec.latestEvents(cache.creationEvents)
      libraryPlaylists = keepClient.isAuthorized() ? cache.libraryPlaylists : nil
    } catch {
      NSLog("Vinyl Fever mobile shelf cache could not be loaded: %@", error.localizedDescription)
    }
  }

  func setupButtonTapped() {
    destination = .setup
  }
}
