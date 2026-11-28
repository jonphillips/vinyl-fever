import Dependencies
import Foundation
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlaylistShelfModelTests {
  @Test @MainActor
  func currentWeeklyPlaylistIsPinnedAndRemovedFromTheOrdinarySegments() async {
    let now = ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z")!
    let weekDate = ISO8601DateFormatter().date(from: "2026-11-27T00:00:00Z")!
    let weekly = RecommendationBatch(kind: "new-music-weekly", recordedAt: now, host: "Mini",
      playlist: "New Music Weekly — 2026-11-27", tracks: [
        RecommendationTrack(artist: "Apple Artist", title: "Song", familiar: false, reasons: [], artistKnown: false,
          picked: true, source: "apple-new-music"),
      ], batchDate: weekDate)
    let ordinary = RecommendationBatch(recordedAt: now.addingTimeInterval(-60), host: "Mini",
      playlist: "Other", tracks: [])
    let model = await withDependencies({ dependencies in
      dependencies.date.now = now
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(ledger: RecommendationLedgerReadResult(
          batches: [weekly, ordinary], skippedLines: 0), filesRead: 1, unreadableFileCount: 0, totalFileCount: 1)
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.weeklyPlaylist?.batch == weekly)
    #expect(model.weeklyPlaylist?.id == PlaylistReviewsCodec.newMusicWeekID(weekDate))
    #expect(model.displayedPlaylists.map(\.batch.playlist) == ["Other"])
  }

  @Test @MainActor
  func loadedAndPartlyUnreadable() async {
    let batch = RecommendationBatch(recordedAt: .now, host: "Test", playlist: "Power Pop", tracks: [
      RecommendationTrack(artist: "Band", title: "Song", familiar: false, reasons: [], artistKnown: true),
    ])
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [batch], skippedLines: 0),
          filesRead: 1,
          unreadableFileCount: 1,
          totalFileCount: 2
        )
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.playlists.map { $0.batch.playlist } == ["Power Pop"])
    #expect(model.hasUnreadableFiles)
    #expect(!model.requiresFolderAccess)
    #expect(model.selection == nil)
  }

  @Test @MainActor
  func needsReviewShowsTheUnresolvedSongCount() async {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    let batch = RecommendationBatch(recordedAt: at, host: "Test", playlist: "Power Pop", tracks: [])
    let event = PlaylistCreationEvent(kind: .needsReview, host: "Test", recordedAt: at,
      playlist: "Power Pop", at: at, writerHost: "Mac", songs: 1,
      skipped: [PlaylistCreationSkippedSong(title: "Song", artist: "Band", reason: "not-found")])
    let model = await withDependencies({ dependencies in
      dependencies.date.now = at
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [batch], skippedLines: 0),
          creations: PlaylistCreationsReadResult(events: [event], skippedLines: 0, filesRead: 1),
          filesRead: 1, unreadableFileCount: 0, totalFileCount: 1)
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.creationStatusText(for: model.playlists[0]) == "Needs you · 1 song needs you")
    #expect(model.isNotInMusicYet(model.playlists[0]))
  }

  @Test @MainActor
  func needsReviewWithoutSongFailuresShowsAppleMusicError() async {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    let batch = RecommendationBatch(recordedAt: at, host: "Test", playlist: "Power Pop", tracks: [])
    let event = PlaylistCreationEvent(kind: .needsReview, host: "Test", recordedAt: at,
      playlist: "Power Pop", at: at, writerHost: "Mac", error: "Apple Music is unavailable.")
    let model = await withDependencies({ dependencies in
      dependencies.date.now = at
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [batch], skippedLines: 0),
          creations: PlaylistCreationsReadResult(events: [event], skippedLines: 0, filesRead: 1),
          filesRead: 1, unreadableFileCount: 0, totalFileCount: 1)
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.creationStatusText(for: model.playlists[0]) == "Needs you · Apple Music error")
  }

  @Test @MainActor
  func unknownCreationKindsDoNotLookLikeUnreadableICloudFiles() async {
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [], skippedLines: 0),
          creations: PlaylistCreationsReadResult(events: [], skippedLines: 0, filesRead: 1, unknownKindCount: 1),
          filesRead: 1, unreadableFileCount: 0, totalFileCount: 0)
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(!model.hasUnreadableFiles)
  }

  @Test @MainActor
  func unreadableCreationLogIsSurfaced() async {
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [], skippedLines: 0),
          creations: PlaylistCreationsReadResult(events: [], skippedLines: 0, filesRead: 0, unreadableFileCount: 1),
          filesRead: 1, unreadableFileCount: 0, totalFileCount: 1)
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }
    #expect(model.hasUnreadableFiles)
  }

  @Test @MainActor
  func refreshKeepsAnExistingSelectionAndClearsOneThatDisappears() async {
    let first = RecommendationBatch(recordedAt: Date(timeIntervalSince1970: 2), host: "Test", playlist: "First", tracks: [])
    let second = RecommendationBatch(recordedAt: Date(timeIntervalSince1970: 1), host: "Test", playlist: "Second", tracks: [])
    let rows = PlaylistShelf.make(
      from: RecommendationLedgerReadResult(batches: [first, second], skippedLines: 0),
      now: Date(timeIntervalSince1970: 3), calendar: Calendar.current, timeZone: .current
    )
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 3)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [first, second], skippedLines: 0),
          filesRead: 1,
          unreadableFileCount: 0,
          totalFileCount: 1
        )
      }
    }) {
      PlaylistShelfModel()
    }

    model.selection = .playlist(rows[1].id)
    await model.refresh()
    #expect(model.selection == .playlist(rows[1].id))

    model.selection = .playlist("removed-playlist")
    await model.refresh()
    #expect(model.selection == nil)
  }

  @Test @MainActor
  func catchupSelectionSurvivesShelfRefreshAndSegmentSwitch() async {
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = { folderRead([batch(name: "Playlist", stagedAt: 1_799_999_000)]) }
    }) {
      let model = PlaylistShelfModel()
      model.selection = .catchup
      model.selectSegment(.archived)
      await model.refresh()
      return model
    }

    #expect(model.selection == .catchup)
    model.selectSegment(.active)
    #expect(model.selection == .catchup)
  }

  @Test @MainActor
  func noFolderAccessShowsSetupAndNothingStagedIsDistinct() async {
    let noAccess = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.playlistShelfClient.read = { throw ProbeBookmarkError.folderNotSelected }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }
    #expect(noAccess.requiresFolderAccess)
    #expect(noAccess.playlists.isEmpty)
    noAccess.setupButtonTapped()
    #expect(noAccess.destination == PlaylistShelfModel.Destination.setup)
    #expect(noAccess.emptyMessage == nil)

    let empty = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [], skippedLines: 0),
          filesRead: 0,
          unreadableFileCount: 0,
          totalFileCount: 0
        )
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }
    #expect(!empty.requiresFolderAccess)
    #expect(empty.playlists.isEmpty)
    #expect(!empty.hasUnreadableFiles)
    #expect(empty.emptyMessage == "No Vinyl Fever playlists yet. Ask the chat for some.")
  }

  @Test @MainActor
  func noEmptyMessageWhileTheLedgerIsLoading() async {
    let gate = ReadGate()
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        await gate.wait()
        return RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [], skippedLines: 0),
          filesRead: 0, unreadableFileCount: 0, totalFileCount: 0)
      }
    }) {
      PlaylistShelfModel()
    }

    let refresh = Task { await model.refresh() }
    while !model.isLoading { await Task.yield() }
    #expect(model.emptyMessage == nil)
    await gate.open()
    await refresh.value
    #expect(model.emptyMessage == "No Vinyl Fever playlists yet. Ask the chat for some.")
  }

  @Test @MainActor
  func pullToRefreshReadsAgain() async {
    let counter = ReadCounter()
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 0)
      dependencies.keepLibraryClient.isAuthorized = { false }
      dependencies.playlistShelfClient.read = {
        await counter.increment()
        return RecommendationLedgerFolderRead(
          ledger: RecommendationLedgerReadResult(batches: [], skippedLines: 0),
          filesRead: 0,
          unreadableFileCount: 0,
          totalFileCount: 0
        )
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      await model.refresh()
      return model
    }
    #expect(await counter.value == 2)
    #expect(!model.isLoading)
  }

  @Test @MainActor
  func archiveCountsAndSegmentSwitchesClearSelectionsOutsideTheSegment() async throws {
    let present = batch(name: "Power Pop", stagedAt: 1_000)
    let archived = batch(name: "Old Mix", stagedAt: 0)
    let now = PlaylistArchive.gracePeriod + 100_000
    let recent = batch(name: "Just Staged", stagedAt: now - 1_000)
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: now)
      dependencies.playlistShelfClient.read = { folderRead([present, archived, recent]) }
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = {
        [KeepLibraryPlaylist(id: "power-pop", name: "Power Pop")]
      }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.selectedSegment == .active)
    #expect(model.count(in: .active) == 2)
    #expect(model.count(in: .archived) == 1)
    let archivedPlaylist = try #require(model.playlists.first { $0.batch.playlist == "Old Mix" })
    #expect(model.archiveStatusText(for: archivedPlaylist) == "No longer in your Music library.")

    model.selection = .playlist(model.displayedPlaylists[0].id)
    model.selectSegment(.archived)
    #expect(model.selection == nil)
    #expect(model.displayedPlaylists.map(\.id) == [archivedPlaylist.id])

    model.selection = .playlist(archivedPlaylist.id)
    model.selectSegment(.active)
    #expect(model.selection == nil)
  }

  @Test @MainActor
  func anEmptyArchiveSegmentShowsItsGuidanceAndLibraryReadFailureKeepsAllActive() async {
    let oldPlaylist = batch(name: "Old Mix", stagedAt: 0)
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: PlaylistArchive.gracePeriod + 100_000)
      dependencies.playlistShelfClient.read = { folderRead([oldPlaylist]) }
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { throw CocoaError(.fileReadUnknown) }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.count(in: .active) == 1)
    #expect(model.count(in: .archived) == 0)
    model.selectSegment(.archived)
    #expect(model.emptyMessage == "Playlists you delete in Music move here.")
  }

  @Test @MainActor
  func activeWithEveryPlaylistArchivedPointsToANewOne() async {
    let model = await withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: PlaylistArchive.gracePeriod + 100_000)
      dependencies.playlistShelfClient.read = { folderRead([batch(name: "Old Mix", stagedAt: 0)]) }
      dependencies.keepLibraryClient.isAuthorized = { true }
      dependencies.keepLibraryClient.libraryPlaylists = { [] }
    }) {
      let model = PlaylistShelfModel()
      await model.refresh()
      return model
    }

    #expect(model.count(in: .archived) == 1)
    #expect(model.emptyMessage == "No active playlists. Ask the chat for a new one.")
    model.selectSegment(.archived)
    #expect(model.emptyMessage == nil)
  }

  private func batch(name: String?, stagedAt: TimeInterval) -> RecommendationBatch {
    RecommendationBatch(recordedAt: Date(timeIntervalSince1970: stagedAt), host: "Test",
      playlist: name, tracks: [])
  }

  private func folderRead(_ batches: [RecommendationBatch]) -> RecommendationLedgerFolderRead {
    RecommendationLedgerFolderRead(ledger: RecommendationLedgerReadResult(batches: batches, skippedLines: 0),
      filesRead: batches.count, unreadableFileCount: 0, totalFileCount: batches.count)
  }
}

private actor ReadGate {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    guard !isOpen else { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func open() {
    isOpen = true
    waiters.forEach { $0.resume() }
    waiters = []
  }
}

private actor ReadCounter {
  private(set) var value = 0
  func increment() { value += 1 }
}
