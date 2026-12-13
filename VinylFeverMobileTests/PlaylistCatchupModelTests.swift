import Dependencies
import Foundation
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlaylistCatchupModelTests {
  @Test @MainActor
  func offlineRefreshKeepsCachedCatchupAndRequestsRefreshWhenOnline() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("cached", "Cached")]
    try ShelfCache.replaceCatchup(cached, to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { false }
    }) { PlaylistCatchupModel() }

    model.loadCache()
    await model.refresh()

    #expect(model.songs == cached)
    #expect(model.sources == ["Tracked"])
    #expect(model.errorMessage == nil)
    #expect(!model.hasUnreadableFiles)
    #expect(model.needsRefreshWhenOnline)
  }

  @Test @MainActor
  func refreshBackOnlineClearsTheOfflineFlag() async throws {
    let database = try MobileDatabase.openInMemory()
    let network = MutableNetworkStatus(false)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
      dependencies.playlistCatchupFolderClient.read = {
        TrackedPlaylistFolderRead(snapshots: [], unreadableFileCount: 0, totalFileCount: 0)
      }
      dependencies.networkPathClient.isOnline = { network.value }
    }) { PlaylistCatchupModel() }

    await model.refresh()
    #expect(model.needsRefreshWhenOnline)

    network.set(true)
    await model.refresh()

    #expect(!model.needsRefreshWhenOnline)
    #expect(model.isAvailable)
    #expect(model.errorMessage == nil)
  }

  @Test @MainActor
  func requestFailureAfterGoingOfflineKeepsCachedCatchupQuiet() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("cached", "Cached")]
    try ShelfCache.replaceCatchup(cached, to: database)
    let network = MutableNetworkStatus(true)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        network.set(false)
        throw URLError(.networkConnectionLost)
      }
      dependencies.playlistCatchupFolderClient.read = {
        TrackedPlaylistFolderRead(snapshots: [], unreadableFileCount: 0, totalFileCount: 0)
      }
      dependencies.networkPathClient.isOnline = { network.value }
    }) { PlaylistCatchupModel() }

    model.loadCache()
    await model.refresh()

    #expect(model.songs == cached)
    #expect(model.errorMessage == nil)
    #expect(!model.hasUnreadableFiles)
    #expect(model.needsRefreshWhenOnline)
  }

  @Test @MainActor
  func cachedCatchupShowsBeforeFolderReadAndFreshRowsReplaceIt() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("cached", "Cached"), song("cached-2", "Second cached")]
    try ShelfCache.replaceCatchup(cached, to: database)
    let gate = CatchupFolderReadGate()
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
      dependencies.playlistCatchupFolderClient.read = { try await gate.read() }
    }) { PlaylistCatchupModel() }

    model.loadCache()
    let refresh = Task { await model.refresh() }
    await gate.waitUntilRead()
    #expect(model.songs == cached)
    #expect(model.sources == ["Tracked"])

    let fresh = [snapshotSong("fresh", "Fresh")]
    await gate.release(TrackedPlaylistFolderRead(snapshots: [snapshot(fresh)], unreadableFileCount: 0, totalFileCount: 1))
    await refresh.value
    #expect(model.songs.map(\.id) == ["fresh"])
    #expect(try ShelfCache.loadCatchup(from: database).map(\.id) == ["fresh"])
  }

  @Test @MainActor
  func refreshDropsTrackKeptInCuratedPlaylist() async {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let candidate = snapshotSong("candidate", "Candidate")
    let readModes = CatchupKeptTrackReadProbe()
    let model = withDependencies({ dependencies in
      dependencies.date.now = now
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "curated", name: "Power Pop", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = {
        PlaylistRoles(updatedAt: now, playlists: [
          PlaylistRoleEntry(persistentID: "curated", name: "Power Pop", role: .curated),
        ])
      }
      dependencies.keepLibraryClient.keptTrackKeys = { playlists, read in
        await readModes.record(read)
        guard playlists.map(\.name) == ["Power Pop"] else { return [:] }
        return [ListeningTrackKey.make(artist: candidate.artist, title: candidate.title): ["Power Pop"]]
      }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
      dependencies.playlistCatchupFolderClient.read = {
        TrackedPlaylistFolderRead(snapshots: [snapshot([candidate])], unreadableFileCount: 0, totalFileCount: 1)
      }
      dependencies.networkPathClient.isOnline = { true }
    }) { PlaylistCatchupModel() }

    await model.refresh()
    await model.refresh(read: .fresh)

    #expect(model.isAvailable)
    #expect(model.songs.isEmpty)
    #expect(await readModes.values == [.reuseRecent, .fresh])
  }

  @Test @MainActor
  func genericRefreshErrorKeepsCachedSongsAndFolderAccessShowsSetupMessage() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("cached", "Cached")]
    try ShelfCache.replaceCatchup(cached, to: database)
    let failed = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.playlistCatchupFolderClient.read = { throw CocoaError(.fileReadUnknown) }
    }) { PlaylistCatchupModel() }
    failed.loadCache()
    await failed.refresh()
    #expect(failed.songs == cached)
    #expect(failed.errorMessage == CocoaError(.fileReadUnknown).localizedDescription)

    let noAccess = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.playlistCatchupFolderClient.read = { throw ProbeBookmarkError.folderNotSelected }
    }) { PlaylistCatchupModel() }
    noAccess.loadCache()
    await noAccess.refresh()
    #expect(noAccess.songs.isEmpty)
    #expect(noAccess.errorMessage == "Grant iCloud folder access in Setup to read tracked playlists.")
    #expect(try ShelfCache.loadCatchup(from: database) == cached)
  }

  @Test @MainActor
  func unauthorizedDoesNotShowCachedRows() async throws {
    let database = try MobileDatabase.openInMemory()
    try ShelfCache.replaceCatchup([song("cached", "Cached")], to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { false }
    }) { PlaylistCatchupModel() }
    model.loadCache()
    #expect(model.songs.isEmpty)
    #expect(model.sources.isEmpty)
  }

  @Test @MainActor
  func cacheMarksSinkSongsAndApplyAfterSourceFiltering() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("a", "A", sources: ["One"]), song("b", "B", sources: ["Two"]),
      song("c", "C", sources: ["One", "Two"])]
    try ShelfCache.replaceCatchup(cached, to: database)
    try ShelfCache.markCatchupPlayed(["a", "c"], at: Date(timeIntervalSince1970: 10), to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.date.now = Date(timeIntervalSince1970: 10)
    }) { PlaylistCatchupModel() }

    model.loadCache()
    #expect(model.unplayedSongs.map(\.id) == ["b"])
    #expect(model.playedSongs.map(\.id) == ["a", "c"])
    #expect(model.displayedSongs.map(\.id) == ["b", "a", "c"])
    model.sourceFilter = "One"
    #expect(model.displayedSongs.map(\.id) == ["a", "c"])
    #expect(model.unplayedSongs.isEmpty)
    #expect(model.playedSongs.map(\.id) == ["a", "c"])
  }

  @Test @MainActor
  func currentEntryMarksEarlierRunSongsAndNeverUnmarksOnBacktracking() async throws {
    let database = try MobileDatabase.openInMemory()
    try ShelfCache.replaceCatchupRun([
      CatchupRunSong(id: "a", title: "A", artist: "Artist"),
      CatchupRunSong(id: "b", title: "B", artist: "Artist"),
      CatchupRunSong(id: "c", title: "C", artist: "Artist"),
      CatchupRunSong(id: "d", title: "D", artist: "Artist"),
    ], to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.date.now = Date(timeIntervalSince1970: 10)
    }) { PlaylistCatchupModel() }

    model.notePlaying(FeedbackSong(title: "D", artist: "Artist"))
    model.notePlaying(FeedbackSong(title: "B", artist: "Artist"))
    model.notePlaying(FeedbackSong(title: "Outside", artist: "Artist"))
    #expect(model.playedIDs == ["a", "b", "c"])
    #expect(try ShelfCache.loadCatchupPlayedIDs(from: database) == ["a", "b", "c"])
  }

  @Test @MainActor
  func markPlayedThroughUsesOnlyUnplayedRowsInTheCurrentFilter() async throws {
    let database = try MobileDatabase.openInMemory()
    let cached = [song("a", "A", sources: ["One"]), song("b", "B", sources: ["Two"]),
      song("c", "C", sources: ["One"]), song("d", "D", sources: ["One"])]
    try ShelfCache.replaceCatchup(cached, to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.date.now = Date(timeIntervalSince1970: 10)
    }) { PlaylistCatchupModel() }
    model.loadCache()
    model.sourceFilter = "One"
    model.markPlayedThrough("c")
    #expect(model.playedIDs == ["a", "c"])
    model.markUnplayed("a")
    #expect(model.playedIDs == ["c"])
  }

  @Test @MainActor
  func refreshPrunesMarksForSongsThatLeftCatchup() async throws {
    let database = try MobileDatabase.openInMemory()
    try ShelfCache.replaceCatchup([song("kept", "Kept"), song("heard", "Heard")], to: database)
    try ShelfCache.markCatchupPlayed(["kept", "heard"], at: Date(timeIntervalSince1970: 1), to: database)
    let model = withDependencies({ dependencies in
      dependencies.mobileCacheDatabase = database
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
      dependencies.playlistCatchupFolderClient.read = {
        TrackedPlaylistFolderRead(snapshots: [snapshot([snapshotSong("kept", "Kept")])],
          unreadableFileCount: 0, totalFileCount: 1)
      }
    }) { PlaylistCatchupModel() }

    model.loadCache()
    #expect(model.playedIDs == ["kept", "heard"])
    await model.refresh()
    #expect(model.playedIDs == ["kept"])
    #expect(try ShelfCache.loadCatchupPlayedIDs(from: database) == ["kept"])
    #expect(model.playedSongs.map(\.id) == ["kept"])
  }

  private func song(_ id: String, _ title: String, sources: [String] = ["Tracked"]) -> PlaylistCatchupSong {
    PlaylistCatchupSong(id: id, title: title, artist: "Artist", album: nil,
      releaseDate: nil, dateAdded: nil, sources: sources)
  }

  private func snapshotSong(_ id: String, _ title: String) -> TrackedPlaylistTrack {
    TrackedPlaylistTrack(catalogID: id, title: title, artist: "Artist")
  }

  private func snapshot(_ tracks: [TrackedPlaylistTrack]) -> TrackedPlaylistSnapshot {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    return TrackedPlaylistSnapshot(name: "Tracked", catalogID: "playlist", lastModifiedDate: now,
      fetchedAt: now, host: "Mac", tracks: tracks)
  }
}

private actor CatchupFolderReadGate {
  private var continuation: CheckedContinuation<TrackedPlaylistFolderRead, any Error>?
  private var startContinuation: CheckedContinuation<Void, Never>?
  private var didStart = false

  func read() async throws -> TrackedPlaylistFolderRead {
    try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      didStart = true
      startContinuation?.resume()
      startContinuation = nil
    }
  }

  func waitUntilRead() async {
    if didStart { return }
    await withCheckedContinuation { startContinuation = $0 }
  }

  func release(_ result: TrackedPlaylistFolderRead) {
    continuation?.resume(returning: result)
    continuation = nil
  }
}

private final class MutableNetworkStatus: @unchecked Sendable {
  private let lock = NSLock()
  private var online: Bool

  init(_ online: Bool) { self.online = online }

  var value: Bool {
    lock.lock()
    defer { lock.unlock() }
    return online
  }

  func set(_ online: Bool) {
    lock.lock()
    self.online = online
    lock.unlock()
  }
}

private actor CatchupKeptTrackReadProbe {
  private(set) var values: [KeptTrackRead] = []
  func record(_ value: KeptTrackRead) { values.append(value) }
}
