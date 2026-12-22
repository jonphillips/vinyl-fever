import Dependencies
import Foundation
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlaylistProgressModelTests {
  @Test @MainActor
  func freshWeeklyReadUpdatesKeptCountAndSummary() async throws {
    let now = date(101)
    let batch = RecommendationBatch(kind: "new-music-weekly", recordedAt: now, host: "Mini",
      playlist: "New Music Weekly — fixture", tracks: [
        RecommendationTrack(artist: "Artist", title: "Song", familiar: false, reasons: [],
          artistKnown: false, picked: true, source: "apple-new-music"),
      ], batchDate: now)
    let playlist = try #require(PlaylistShelf.make(from: RecommendationLedgerReadResult(
      batches: [batch], skippedLines: 0), now: now, calendar: .current, timeZone: .current).first)
    let reads = KeptTrackReadProbe()
    let model = withDependencies({ dependencies in
      dependencies.date.now = now
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "selections", name: "2026: Jon's Selections", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.keepLibraryClient.keptTrackKeys = { playlists, read in
        await reads.record(read)
        guard read == .fresh, playlists.map(\.id) == ["selections"] else { return [:] }
        return [ListeningTrackKey.make(artist: "Artist", title: "Song"): ["2026: Jon's Selections"]]
      }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])
    let before = try #require(model.results[playlist.id])
    #expect(before.counts.kept == 0)
    #expect(WeeklyPlaylistPresentation(playlist: playlist, isFinished: true, progress: before).summary?.contains("you kept 0") == true)
    await model.refresh([playlist], read: .fresh)
    let after = try #require(model.results[playlist.id])
    #expect(after.counts.kept == 1)
    #expect(WeeklyPlaylistPresentation(playlist: playlist, isFinished: true, progress: after).summary?.contains("you kept 1") == true)
    #expect(await reads.values == [.reuseRecent, .fresh])
  }

  @Test @MainActor
  func unlabeledUserPlaylistCountsAsKept() async {
    let playlist = fixture()
    let readModes = KeptTrackReadProbe()
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.keepLibraryClient.keptTrackKeys = { playlists, read in
        await readModes.record(read)
        guard playlists.map(\.name) == ["Power Pop"] else { return [:] }
        return [ListeningTrackKey.make(artist: "Artist", title: "Kept"): ["Power Pop"]]
      }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])
    await model.refresh([playlist], read: .fresh)

    #expect(model.results[playlist.id]?.songs["kept"] == .kept(in: ["Power Pop"]))
    #expect(await readModes.values == [.reuseRecent, .fresh])
  }

  @Test @MainActor
  func nonEditableAndLedgerNamedPlaylistsDoNotCountAsKept() async {
    let staged = fixture()
    var batch = staged.batch
    batch.playlist = "Power Pop"
    let playlist = PlaylistShelfPlaylist(id: staged.id, batch: batch, stagedDate: staged.stagedDate,
      songCount: staged.songCount, newSongCount: staged.newSongCount, songs: staged.songs)
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "smart", name: "Smart Mix", isJonsOwn: false),
         KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { playlists, _ in
        [ListeningTrackKey.make(artist: "Artist", title: "Kept"): Set(playlists.map(\.name))]
      }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [play("Kept", end: 101)] }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])

    #expect(model.results[playlist.id]?.songs["kept"] == .passed(withFeedback: false))
  }

  @Test
  func listeningLogReaderLoadsEligiblePollerMonths() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let fetchedAt = Date(timeIntervalSince1970: 1_798_732_800) // 2026-12-01 UTC
    let fetch = ListeningFetch(poller: UUID(), host: "Mac", fetchedAt: fetchedAt, outcome: .plays,
      newCount: 1, pagesRead: 1, items: [.init(kind: .song, id: "one", title: "Song", artist: "Artist")])
    let stream = root.appending(path: "Listening/fetches/one", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: stream, withIntermediateDirectories: true)
    let logData = try ListeningLogCodec.encode(fetch)
    try Data().write(to: stream.appendingPathComponent(".2026-12.jsonl.icloud"))

    let plays = try PlaylistListeningLogReader.read(folder: root, from: Date(timeIntervalSince1970: 1_798_732_800),
      now: Date(timeIntervalSince1970: 1_801_411_200), startDownload: { _ in }, coordinatedRead: {
        guard $0.lastPathComponent == "2026-12.jsonl" else { throw CocoaError(.fileNoSuchFile) }
        return logData
      })
    #expect(plays.count == 1)
    #expect(plays.first?.item.id == "one")
  }

  @Test @MainActor
  func refreshBuildsStatusesAndACompleteBarFromTheReads() async {
    let playlist = fixture()
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "keepers", name: "Vinyl Fever Keepers", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in
        [ListeningTrackKey.make(artist: "Artist", title: "Kept"): ["Vinyl Fever Keepers"]]
      }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [play("Played", end: 101)] }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])

    let progress = model.results[playlist.id]
    #expect(model.isAvailable)
    #expect(progress?.songs["kept"] == .kept(in: ["Vinyl Fever Keepers"]))
    #expect(progress?.songs["played"] == .passed(withFeedback: false))
    #expect(progress?.songs["unheard"] == .notHeard)
    #expect(progress?.counts == PlaylistProgressCounts(kept: 1, passedWithFeedback: 0, passedWithoutFeedback: 1, notHeard: 1))
    #expect(model.refreshFailure == nil)
  }

  @Test @MainActor
  func failedPlaylistRefreshKeepsResultsAndLaterSuccessClearsFailure() async {
    let playlist = fixture()
    let trackReads = ProgressTrackReadSwitch()
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "keepers", name: "Vinyl Fever Keepers", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in try await trackReads.read() }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])
    let saved = model.results
    await trackReads.fail()
    await model.refresh([playlist])
    #expect(model.results == saved)
    #expect(model.refreshFailure?.hasPrefix("Couldn't read Vinyl Fever Keepers from Apple Music: ") == true)

    await trackReads.succeed()
    await model.refresh([playlist])
    #expect(model.refreshFailure == nil)
  }

  @Test @MainActor
  func savedNoteAndKeepRecomputeTheSongAndPlaylistCounts() async {
    let playlist = fixture()
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "keepers", name: "Vinyl Fever Keepers", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in [] }
    }) { PlaylistProgressModel() }
    await model.refresh([playlist])
    model.updateSavedNotes([TasteNote(notedAt: date(101), note: "Loved it", source: "playlist", title: "Unheard", artist: "Artist")])

    #expect(model.results[playlist.id]?.songs["unheard"] == .passed(withFeedback: true))
    #expect(model.results[playlist.id]?.counts.passedWithFeedback == 1)
    model.updateSavedKeeps(["played": ["Vinyl Fever Keepers"]])
    #expect(model.results[playlist.id]?.songs["played"] == .kept(in: ["Vinyl Fever Keepers"]))
    #expect(model.results[playlist.id]?.counts.kept == 1)
    #expect(model.results[playlist.id]?.counts.songCount == 3)
  }

  @Test @MainActor
  func cancelledKeptTrackReadIsNotReportedAsAFailure() async {
    let playlist = fixture()
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { nil }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in throw CancellationError() }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])

    #expect(model.refreshFailure == nil)
  }

  @Test @MainActor
  func unavailableEvidenceHidesEveryStatus() async {
    let playlist = fixture()
    let denied = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { false }
    }) { PlaylistProgressModel() }
    await denied.refresh([playlist])
    #expect(!denied.isAvailable)
    #expect(denied.results.isEmpty)

    let failedRoles = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.readRoles = { throw CocoaError(.fileReadUnknown) }
    }) { PlaylistProgressModel() }
    await failedRoles.refresh([playlist])
    #expect(!failedRoles.isAvailable)
    #expect(failedRoles.results.isEmpty)

    let failedKeepers = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "keepers", name: "Vinyl Fever Keepers", isJonsOwn: true)]
      }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in throw CocoaError(.fileReadUnknown) }
    }) { PlaylistProgressModel() }
    await failedKeepers.refresh([playlist])
    #expect(!failedKeepers.isAvailable)
    #expect(failedKeepers.results.isEmpty)

    let failedLog = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { _, _ in throw CocoaError(.fileReadUnknown) }
    }) { PlaylistProgressModel() }
    await failedLog.refresh([playlist])
    #expect(!failedLog.isAvailable)
    #expect(failedLog.results.isEmpty)
    #expect(failedLog.hasUnreadableListeningLog)
    #expect(failedLog.refreshFailure == nil)
  }

  @Test @MainActor
  func missingListeningLogFolderThrowsAndHidesProgress() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let playlist = fixture()
    #expect(throws: CocoaError.self) {
      try PlaylistListeningLogReader.read(folder: root, from: date(100), now: date(200))
    }
    let model = withDependencies({ dependencies in
      dependencies.date.now = date(101)
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.keepLibraryClient.readRoles = { try roles() }
      dependencies.keepLibraryClient.keptTrackKeys = { _, _ in [:] }
      dependencies.playlistTasteNotesClient.read = { emptyNotes() }
      dependencies.playlistListeningLogClient.read = { oldest, now in
        try PlaylistListeningLogReader.read(folder: root, from: oldest, now: now)
      }
    }) { PlaylistProgressModel() }

    await model.refresh([playlist])
    #expect(!model.isAvailable)
    #expect(model.results.isEmpty)
    #expect(model.hasUnreadableListeningLog)
    #expect(model.refreshFailure == nil)
  }

  private func fixture() -> PlaylistShelfPlaylist {
    let songs = ["kept", "played", "unheard"].map { id in
      PlaylistShelfSong(id: id, title: id.capitalized, artist: "Artist", album: nil, year: nil,
        familiarity: "New to you", why: nil, like: [])
    }
    let batch = RecommendationBatch(recordedAt: date(100), host: "Test", playlist: "Test",
      tracks: songs.map { RecommendationTrack(artist: $0.artist, title: $0.title, familiar: false, reasons: [], artistKnown: true) })
    return PlaylistShelfPlaylist(id: "playlist", batch: batch, stagedDate: "today", songCount: 3,
      newSongCount: 3, songs: songs)
  }

  private func roles() throws -> PlaylistRoles {
    PlaylistRoles(updatedAt: date(100), playlists: [
      PlaylistRoleEntry(persistentID: "keepers", name: "Vinyl Fever Keepers", role: .keepers),
    ])
  }

  private func emptyNotes() -> PlaylistTasteNotesFolderRead {
    PlaylistTasteNotesFolderRead(result: TasteNotesCodec.readFiles([]), unreadableFileCount: 0, totalFileCount: 0)
  }

  private func play(_ title: String, end: TimeInterval) -> ListeningPlay {
    ListeningPlay(item: .init(kind: .song, id: title, title: title, artist: "Artist"),
      windowStart: date(end - 1), windowEnd: date(end), poller: UUID())
  }

  private func date(_ value: TimeInterval) -> Date { Date(timeIntervalSince1970: value) }
}

private actor KeptTrackReadProbe {
  private(set) var values: [KeptTrackRead] = []
  func record(_ value: KeptTrackRead) { values.append(value) }
}

private actor ProgressTrackReadSwitch {
  private var shouldFail = false
  func fail() { shouldFail = true }
  func succeed() { shouldFail = false }
  func read() throws -> [String: Set<String>] {
    if shouldFail { throw NSError(domain: "Music", code: 503, userInfo: [NSLocalizedDescriptionKey: "Unavailable"]) }
    return [ListeningTrackKey.make(artist: "Artist", title: "Kept"): ["Vinyl Fever Keepers"]]
  }
}
