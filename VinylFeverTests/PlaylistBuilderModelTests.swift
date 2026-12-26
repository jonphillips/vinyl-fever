import Dependencies
import Clocks
import Foundation
import LLMHandoffKit
import Observation
import SQLiteData
import Testing
import VinylFeverCore
import VinylFeverListening

@testable import VinylFever

@MainActor
@Suite("Playlist builder model")
struct PlaylistBuilderModelTests {
  @Test("inbox order, open equivalence, create, and dismiss use the inbox client")
  func inboxFlow() async throws {
    let older = handoff("older")
    let newer = handoff("newer")
    let summaries = [
      StagedPlaylistSummary(handoff: newer, name: "Newer", trackCount: 1, batchHost: "stage-host", recordedAt: newer.stagedAt),
      StagedPlaylistSummary(handoff: older, name: "Older", trackCount: 1, batchHost: "stage-host", recordedAt: older.stagedAt),
    ]
    let stub = InboxStub(summaries: summaries, contents: [newer.url: validPaste, older.url: validPaste])
    let roleMemory = BuilderRolesMemory()
    let creationLog = PlaylistCreationLogStub()
    let resolver: @Sendable (PlaylistRequest, ArtistIdentity) async -> [ResolvedPlaylistRow] = { request, _ in
      request.tracks.map { track in
        let candidate = CatalogSongCandidate(id: "\(track.artist)-\(track.title)", title: track.title, artistName: track.artist)
        return ResolvedPlaylistRow(request: track, status: .matched(candidate, score: 1))
      }
    }
    let opened = withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 10)
      $0.playlistInboxClient = stub.client
      $0.playlistCreationClient = creationLog.client
      $0.playlistRolesStore.read = { await roleMemory.value }
      $0.playlistRolesStore.write = { await roleMemory.write($0) }
      $0.catalogMatchResolver.resolve = resolver
      $0.appleMusicCatalogClient = authorizedClient()
    } operation: { PlaylistBuilderModel() }
    opened.refreshInbox()
    #expect(opened.stagedPlaylists.map(\.name) == ["Newer", "Older"])
    await opened.openStagedPlaylist(summaries[0])

    let pasted = withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 10)
      $0.playlistInboxClient = stub.client
      $0.catalogMatchResolver.resolve = resolver
      $0.appleMusicCatalogClient = authorizedClient()
    } operation: { PlaylistBuilderModel() }
    pasted.pastedText = validPaste
    await pasted.resolve()
    #expect(opened.rows == pasted.rows)
    #expect(opened.playlistName == pasted.playlistName)
    #expect(opened.droppedTracks == pasted.droppedTracks)

    await opened.createPlaylist()
    #expect(stub.processed.map(\.url) == [newer.url])
    #expect(opened.stagedPlaylists.map(\.name) == ["Older"])
    #expect(stub.listCallCount >= 2)
    #expect(opened.createdStatus == "Created and labeled `vinyl-fever`.")
    #expect(creationLog.events.first?.kind == .created)
    #expect(creationLog.events.first?.musicID == "playlist")
    #expect(creationLog.events.first?.songs == 1)
    #expect(creationLog.events.first?.skipped == [])
    #expect(creationLog.events.first?.host == "stage-host")
    #expect(creationLog.events.first?.recordedAt == newer.stagedAt)
    #expect(await roleMemory.value?.playlists == [PlaylistRoleEntry(
      persistentID: "playlist", name: "Test Mix", role: .vinylFever,
      pendingSince: Date(timeIntervalSince1970: 10))])

    let dismissStub = InboxStub(summaries: summaries, contents: [newer.url: validPaste])
    let dismissCreationLog = PlaylistCreationLogStub()
    let dismiss = withDependencies {
      $0.playlistInboxClient = dismissStub.client
      $0.playlistCreationClient = dismissCreationLog.client
    } operation: { PlaylistBuilderModel() }
    dismiss.refreshInbox()
    dismiss.dismissStagedPlaylist(summaries[0])
    #expect(dismissStub.processed.map(\.url) == [newer.url])
    #expect(dismiss.stagedPlaylists.map(\.name) == ["Older"])
    #expect(dismissCreationLog.events.first?.kind == .dismissed)
    #expect(dismissCreationLog.events.first?.host == "stage-host")
    #expect(dismissCreationLog.events.first?.recordedAt == newer.stagedAt)
    #expect(dismissCreationLog.events.first?.writerHost != nil)
    #expect(dismissCreationLog.events.first?.musicID == nil)
  }

  /// Bug hunt: Jon opens one staged playlist, then another while the first is still matching.
  @Test("a slow first staged playlist never supplies the songs of the one opened after it")
  func openingASecondStagedPlaylistWhileTheFirstResolves() async throws {
    let first = handoff("first"), second = handoff("second")
    let summaries = [
      StagedPlaylistSummary(handoff: first, name: "First Mix", trackCount: 1, batchHost: "h", recordedAt: first.stagedAt),
      StagedPlaylistSummary(handoff: second, name: "Second Mix", trackCount: 1, batchHost: "h", recordedAt: second.stagedAt),
    ]
    let stub = InboxStub(summaries: summaries, contents: [
      first.url: "VF-PLAYLIST: v1\n{\"name\":\"First Mix\",\"tracks\":[{\"artist\":\"Band One\",\"title\":\"Song One\"}]}",
      second.url: "VF-PLAYLIST: v1\n{\"name\":\"Second Mix\",\"tracks\":[{\"artist\":\"Band Two\",\"title\":\"Song Two\"}]}",
    ])
    let (matching, matchingContinuation) = AsyncStream.makeStream(of: Void.self)
    let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
    let created = HuntBox<[String: [String]]>([:])
    let model = withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 10)
      $0.playlistInboxClient = stub.client
      $0.playlistCreationClient = PlaylistCreationLogStub().client
      $0.playlistRolesStore.read = { nil }
      $0.playlistRolesStore.write = { _ in }
      $0.catalogMatchResolver.resolve = { request, _ in
        if request.name == "First Mix" {
          matchingContinuation.yield()
          for await _ in release { break }
        }
        return request.tracks.map { track in
          ResolvedPlaylistRow(request: track, status: .matched(
            CatalogSongCandidate(id: track.title, title: track.title, artistName: track.artist), score: 1))
        }
      }
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, songs in
        created.withValue { $0[name] = songs.map(\.id) }
        return CreatedPlaylistRef(id: "p", name: name, trackCount: songs.count)
      })
    } operation: { PlaylistBuilderModel() }
    model.refreshInbox()

    let slow = Task { await model.openStagedPlaylist(summaries[0]) }
    for await _ in matching { break }
    await model.openStagedPlaylist(summaries[1])
    releaseContinuation.yield()
    await slow.value
    await model.createPlaylist()

    #expect(created.value == ["Second Mix": ["Song Two"]])
  }


  @Test
  func createIsRefusedWhileAnUploadIsStillSearching() async {
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    let (release, resume) = AsyncStream.makeStream(of: Void.self)
    let created = HuntBox(0)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(libraryAlbums: { _ in
        signal.yield()
        for await _ in release { break }
        return []
      }, create: { name, _, songs in
        created.withValue { $0 += 1 }
        return CreatedPlaylistRef(id: "p", name: name, trackCount: songs.count)
      })
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0, status: .matched(
          CatalogSongCandidate(id: $0.title, title: $0.title, artistName: $0.artist), score: 1)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload", name: "Live", artist: "Artist", album: "Hall", availability: .uploaded),
    ])
    await model.waitForLibraryIndex()
    model.pastedText = "VF-PLAYLIST: v1\n" + #"{"name":"Mix","tracks":[{"artist":"Band","title":"Song"},{"artist":"Artist","title":"Live","album":"Hall"}]}"#
    let search = Task { await model.resolve() }
    for await _ in started { break }
    #expect(model.matchedCount > 0)
    #expect(!model.canCreate)
    await model.createPlaylist()
    #expect(created.value == 0)
    resume.yield()
    await search.value
  }

  @Test
  func unreadableStagedPlaylistCannotReusePreviousText() async {
    let first = handoff("first"), missing = handoff("missing")
    let summaries = [
      StagedPlaylistSummary(handoff: first, name: "First", trackCount: 1),
      StagedPlaylistSummary(handoff: missing, name: "Missing", trackCount: 1),
    ]
    let stub = InboxStub(summaries: summaries, contents: [first.url: validPaste])
    let model = withDependencies {
      $0.playlistInboxClient = stub.client
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0, status: .matched(
          CatalogSongCandidate(id: "song", title: $0.title, artistName: $0.artist), score: 1)) }
      }
    } operation: { PlaylistBuilderModel() }
    await model.openStagedPlaylist(summaries[0])
    #expect(model.canCreate)
    await model.openStagedPlaylist(summaries[1])
    #expect(model.pastedText.isEmpty)
    #expect(model.operationError != nil)
    #expect(!model.canCreate)
  }

  @Test
  func startOverDuringSearchLeavesBuilderEmpty() async {
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    let (release, resume) = AsyncStream.makeStream(of: Void.self)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { request, _ in
        signal.yield()
        for await _ in release { break }
        return request.tracks.map { ResolvedPlaylistRow(request: $0, status: .notFound(error: nil)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.pastedText = validPaste
    let search = Task { await model.resolve() }
    for await _ in started { break }
    #expect(!model.canCreate)
    model.startOver()
    resume.yield()
    await search.value
    #expect(model.rows.isEmpty)
    #expect(!model.isResolving)
    #expect(!model.canCreate)
  }

  @Test
  func aRetryLeftRunningNeverSearchesTheNextPlaylist() async {
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    let (release, resume) = AsyncStream.makeStream(of: Void.self)
    let searches = HuntBox<[String]>([])
    let model = withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.appleMusicCatalogClient = authorizedClient(search: { term, _ in
        searches.withValue { $0.append(term) }
        signal.yield()
        for await _ in release { break }
        return []
      })
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { track in
          ResolvedPlaylistRow(request: track, status: request.name == "First"
            ? .notFound(error: "busy")
            : .matched(CatalogSongCandidate(id: track.title, title: track.title, artistName: track.artist), score: 1))
        }
      }
    } operation: { PlaylistBuilderModel() }
    model.pastedText = "VF-PLAYLIST: v1\n" + #"{"name":"First","tracks":[{"artist":"Band","title":"One"},{"artist":"Band","title":"Two"}]}"#
    await model.resolve()
    #expect(model.failedSearchCount == 2)
    let retry = Task { await model.retryFailedSearches() }
    for await _ in started { break }
    model.startOver()
    model.pastedText = "VF-PLAYLIST: v1\n" + #"{"name":"Second","tracks":[{"artist":"Band","title":"Three"},{"artist":"Band","title":"Four"}]}"#
    await model.resolve()
    #expect(!model.isRetryingSearches)
    #expect(model.canCreate)
    resume.finish()
    await retry.value
    #expect(searches.value == ["Band One"])
    #expect(model.matchedCount == 2)
  }

  @Test
  func openingAnInvalidStagedPlaylistClearsPreviousRows() async {
    let item = handoff("invalid")
    let summary = StagedPlaylistSummary(handoff: item, name: "Invalid", trackCount: 1,
      batchHost: "host", recordedAt: item.stagedAt)
    let stub = InboxStub(summaries: [summary], contents: [item.url: "invalid"])
    let model = withDependencies {
      $0.playlistInboxClient = stub.client
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0, status: .matched(
          CatalogSongCandidate(id: "song", title: $0.title, artistName: $0.artist), score: 1)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.pastedText = validPaste
    await model.resolve()
    #expect(model.canCreate)
    await model.openStagedPlaylist(summary)
    #expect(model.rows.isEmpty)
    #expect(!model.canCreate)
    #expect(model.decodeError != nil)
  }

  @Test("a batch created on another device is filed and announced")
  func filesAndAnnouncesRemoteCreation() {
    let item = handoff("phone-created")
    let summary = StagedPlaylistSummary(handoff: item, name: "Brooklyn After Dark", trackCount: 1,
      batchHost: "stage-host", recordedAt: item.stagedAt)
    let stub = InboxStub(summaries: [summary], contents: [item.url: validPaste])
    let event = PlaylistCreationEvent(kind: .created, host: "stage-host", recordedAt: item.stagedAt,
      playlist: "Brooklyn After Dark", at: item.stagedAt.addingTimeInterval(5), device: "Jon’s iPhone",
      musicID: "p.1", songs: 1, skipped: [])
    let model = withDependencies {
      $0.playlistInboxClient = stub.client
      $0.playlistCreationClient.read = { .init(events: [event], skippedLines: 0, filesRead: 1) }
    } operation: { PlaylistBuilderModel() }
    model.refreshInbox()
    #expect(stub.processed.map(\.url) == [item.url])
    #expect(model.stagedPlaylists.isEmpty)
    #expect(model.createdElsewhere == [event])
    #expect(model.createdElsewhere.first?.writerName == "Jon’s iPhone")
  }

  @Test("unrelated creations are not announced and local creations are not filed")
  func ignoresUnrelatedAndLocalCreations() {
    let item = handoff("unrelated")
    let summary = StagedPlaylistSummary(handoff: item, name: "Power Pop", trackCount: 1,
      batchHost: "stage-host", recordedAt: item.stagedAt)
    let stub = InboxStub(summaries: [summary], contents: [item.url: validPaste])
    let unrelated = PlaylistCreationEvent(kind: .created, host: "other-stage", recordedAt: item.stagedAt,
      playlist: "Unrelated", at: item.stagedAt.addingTimeInterval(1), device: "Jon’s iPhone",
      musicID: "p.other", songs: 1, skipped: [])
    let local = PlaylistCreationEvent(kind: .created, host: "stage-host", recordedAt: item.stagedAt,
      playlist: "Power Pop", at: item.stagedAt.addingTimeInterval(2), writerHost: ListeningStore.liveHostName(),
      musicID: "p.local", songs: 1, skipped: [])
    let model = withDependencies {
      $0.playlistInboxClient = stub.client
      $0.playlistCreationClient.read = { .init(events: [unrelated, local], skippedLines: 0, filesRead: 1) }
    } operation: { PlaylistBuilderModel() }
    model.refreshInbox()
    #expect(stub.processed.isEmpty)
    #expect(model.stagedPlaylists.map(\.handoff.url) == [item.url])
    #expect(model.createdElsewhere.isEmpty)
  }

  @Test("inbox stays visible when the creation log cannot be read")
  func creationLogReadFailureDoesNotBlockInbox() {
    let item = handoff("log-unreadable")
    let summary = StagedPlaylistSummary(handoff: item, name: "Power Pop", trackCount: 1,
      batchHost: "stage-host", recordedAt: item.stagedAt)
    let stub = InboxStub(summaries: [summary], contents: [item.url: validPaste])
    let model = withDependencies {
      $0.playlistInboxClient = stub.client
      $0.playlistCreationClient.read = { throw CocoaError(.fileReadNoPermission) }
    } operation: { PlaylistBuilderModel() }
    model.refreshInbox()
    #expect(model.stagedPlaylists.map(\.handoff.url) == [item.url])
    #expect(model.creationLogError?.contains("Couldn't check for playlists created on other devices") == true)
    #expect(stub.processed.isEmpty)
  }

  @Test("a creation event arriving after open blocks a second Music create")
  func refusesAlreadyCreatedBatch() async {
    let stagedAt = Date(timeIntervalSince1970: 300)
    let item = handoff("created-after-open")
    let summary = StagedPlaylistSummary(handoff: item, name: "Power Pop", trackCount: 1,
      batchHost: "stage-host", recordedAt: stagedAt)
    let inbox = InboxStub(summaries: [summary], contents: [item.url: validPaste])
    let event = PlaylistCreationEvent(kind: .created, host: "stage-host", recordedAt: stagedAt,
      playlist: "Power Pop", at: stagedAt.addingTimeInterval(1), device: "Jon’s iPhone",
      musicID: "p.1", songs: 1, skipped: [])
    let calls = SearchCallCounter()
    let model = withDependencies {
      $0.playlistInboxClient = inbox.client
      $0.playlistCreationClient.read = { .init(events: [event], skippedLines: 0, filesRead: 1) }
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0,
          status: .matched(CatalogSongCandidate(id: "song", title: $0.title, artistName: $0.artist), score: 1)) }
      }
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, songs in
        await calls.record()
        return CreatedPlaylistRef(id: "duplicate", name: name, trackCount: songs.count)
      })
    } operation: { PlaylistBuilderModel() }
    await model.openStagedPlaylist(summary)
    await model.createPlaylist()
    #expect(model.operationError == "Already created on Jon’s iPhone.")
    #expect(model.createdPlaylist == nil)
    #expect(await calls.count == 0)
  }

  @Test("a partial Music create is recorded as created with missing songs")
  func partialCreateRecordsMissingSongs() async {
    let stagedAt = Date(timeIntervalSince1970: 500)
    let item = StagedHandoff(url: FileManager.default.temporaryDirectory.appending(path: "partial.vfplaylist"),
      stagedAt: stagedAt, slug: "partial")
    let tracks = (1...103).map { "{\"artist\":\"Band\",\"title\":\"Song \($0)\"}" }.joined(separator: ",")
    let paste = "VF-PLAYLIST: v1\n{\"name\":\"Long Mix\",\"tracks\":[\(tracks)]}"
    let summary = StagedPlaylistSummary(handoff: item, name: "Long Mix", trackCount: 103,
      batchHost: "stage-host", recordedAt: stagedAt)
    let inbox = InboxStub(summaries: [summary], contents: [item.url: paste])
    let creationLog = PlaylistCreationLogStub()
    let model = withDependencies {
      $0.date.now = stagedAt.addingTimeInterval(10)
      $0.playlistInboxClient = inbox.client
      $0.playlistCreationClient = creationLog.client
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { track in
          if track.index == 102 {
            return ResolvedPlaylistRow(request: track, status: .ambiguous([
              ScoredCandidate(candidate: CatalogSongCandidate(id: "ambiguous-a", title: track.title, artistName: track.artist), score: 0.8),
              ScoredCandidate(candidate: CatalogSongCandidate(id: "ambiguous-b", title: track.title, artistName: track.artist), score: 0.7),
            ]))
          }
          return ResolvedPlaylistRow(request: track, status: .matched(
            CatalogSongCandidate(id: "id-\(track.index)", title: track.title, artistName: track.artist), score: 1))
        }
      }
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, songs in
        throw CreatedPlaylistPartialError(createdPlaylist: CreatedPlaylistRef(id: "partial-id", name: name, trackCount: 100),
          unaddedSongs: Array(songs.suffix(1)), detail: "network unavailable")
      })
    } operation: { PlaylistBuilderModel() }
    await model.openStagedPlaylist(summary)
    model.remove(trackIndex: 103)
    await model.createPlaylist()
    #expect(model.createdPlaylist?.trackCount == 100)
    #expect(model.createdStatus?.contains("1 songs didn't make it") == true)
    #expect(creationLog.events.first?.kind == .created)
    #expect(creationLog.events.first?.skipped == [
      PlaylistCreationSkippedSong(title: "Song 101", artist: "Band", reason: "not-found"),
      PlaylistCreationSkippedSong(title: "Song 102", artist: "Band", reason: "skipped"),
      PlaylistCreationSkippedSong(title: "Song 103", artist: "Band", reason: "skipped"),
    ])
    #expect(inbox.processed.map(\.url) == [item.url])
  }

  @Test("start over detaches the opened handoff before creating a pasted playlist")
  func startOverDoesNotProcessOpenedItem() async {
    let handoff = handoff("item-a")
    let summary = StagedPlaylistSummary(handoff: handoff, name: "Playlist A", trackCount: 1)
    let stub = InboxStub(summaries: [summary], contents: [handoff.url: validPaste])
    let roleMemory = BuilderRolesMemory()
    let model = withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 10)
      $0.playlistInboxClient = stub.client
      $0.playlistRolesStore.read = { await roleMemory.value }
      $0.playlistRolesStore.write = { await roleMemory.write($0) }
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { track in
          let candidate = CatalogSongCandidate(id: "B", title: track.title, artistName: track.artist)
          return ResolvedPlaylistRow(request: track, status: .matched(candidate, score: 1))
        }
      }
      $0.appleMusicCatalogClient = authorizedClient()
    } operation: { PlaylistBuilderModel() }
    model.refreshInbox()
    await model.openStagedPlaylist(summary)
    model.startOver()
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Playlist B\",\"tracks\":[{\"artist\":\"Other\",\"title\":\"Song B\"}]}"
    await model.resolve()
    await model.createPlaylist()
    #expect(stub.processed.isEmpty)
    #expect(model.stagedPlaylists.map(\.id) == [handoff.url])
    #expect(model.createdPlaylist?.name == "Playlist B")
    #expect(await roleMemory.value == nil)
  }

  @Test("a roles write failure leaves the staged playlist created and explains the fallback")
  func rolesWriteFailureAfterCreate() async {
    let handoff = handoff("write-failure")
    let summary = StagedPlaylistSummary(handoff: handoff, name: "Test Mix", trackCount: 1)
    let stub = InboxStub(summaries: [summary], contents: [handoff.url: validPaste])
    let model = withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 10)
      $0.playlistInboxClient = stub.client
      $0.playlistRolesStore.read = { nil }
      $0.playlistRolesStore.write = { _ in throw BuilderRolesFailure.expected }
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { track in
          ResolvedPlaylistRow(
            request: track,
            status: .matched(CatalogSongCandidate(id: "song", title: track.title, artistName: track.artist), score: 1))
        }
      }
      $0.appleMusicCatalogClient = authorizedClient()
    } operation: { PlaylistBuilderModel() }
    await model.openStagedPlaylist(summary)
    await model.createPlaylist()
    #expect(model.createdPlaylist?.name == "Test Mix")
    #expect(model.createdStatus == "Playlist created, but its role couldn't be saved: The operation could not be completed. It will be labeled when it syncs.")
  }

  @Test("library index arrival invalidates observed annotations")
  func libraryIndexArrivalIsObservable() async {
    let model = PlaylistBuilderModel()
    let candidate = Self.candidate(id: "owned", title: "Owned Song")
    let row = ResolvedPlaylistRow(
      request: TrackRequest(index: 1, artist: "The Records", title: "Owned Song"),
      status: .matched(candidate, score: 1))
    // Set the snapshot first so tracking starts after didSet's synchronous `libraryIndex = nil`;
    // only the off-main build landing can then fire onChange.
    model.librarySnapshot = LibrarySnapshot(
      generatedAt: Date(timeIntervalSince1970: 1),
      tracks: [LibraryTrack(persistentID: "owned", name: "Owned Song", artist: "The Records")])
    let changed = ObservationFlag()
    withObservationTracking {
      _ = model.visibleAnnotation(for: row)
    } onChange: {
      changed.set()
    }
    #expect(!changed.value)
    await model.waitForLibraryIndex()
    await Task.yield()
    #expect(changed.value)
    guard case .inLibrary = model.visibleAnnotation(for: row) else {
      Issue.record("expected an in-library annotation once the index lands")
      return
    }
  }

  @Test("the app library index reads accepted aliases from the snapshot store")
  func acceptedArtistAliasesReachLibraryIndex() async {
    let snapshot = LibrarySnapshot(
      generatedAt: .now,
      tracks: [LibraryTrack(
        persistentID: "mellencamp", name: "Ain't Even Done With the Night",
        artist: "John Mellencamp", albumArtist: "John Mellencamp")])
    let store = LibrarySnapshotStore(
      read: { snapshot }, write: { _ in },
      readAliases: { ["john cougar mellencamp": "john mellencamp"] },
      writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
    let model = withDependencies {
      $0.librarySnapshotStore = store
    } operation: {
      PlaylistBuilderModel()
    }
    model.librarySnapshot = snapshot
    await model.waitForLibraryIndex()
    #expect(model.annotation(
      for: TrackRequest(index: 1, artist: "John Cougar Mellencamp", title: "Ain't Even Done With the Night"))
      == .inLibrary(plays: 0, lastPlayed: nil, favorited: false, versionCount: 1))
  }

  @Test("snapshot annotations bulk removal preserve remaining create order")
  func libraryAnnotationsAndBulkRemove() async {
    let played = Self.candidate(id: "played", title: "Frequently Played")
    let fresh = Self.candidate(id: "fresh", title: "Fresh")
    let playedLater = Self.candidate(id: "played-later", title: "Also Played")
    let last = Self.candidate(id: "last", title: "Last")
    let capture = PlaylistCreateCapture()
    let model = withDependencies {
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
      $0.appleMusicCatalogClient.createLibraryPlaylist = { name, _, ids in
        await capture.record(name: name, description: nil, ids: ids.map(\.id))
        return CreatedPlaylistRef(id: "p", name: name, trackCount: ids.count)
      }
    } operation: {
      PlaylistBuilderModel()
    }
    let older = Date(timeIntervalSince1970: 1_700_000_000)
    model.librarySnapshot = LibrarySnapshot(
      generatedAt: older,
      tracks: [LibraryTrack(persistentID: "superseded", name: "Superseded", artist: "Artist")]
    )
    model.librarySnapshot = LibrarySnapshot(
      generatedAt: older,
      tracks: [
        LibraryTrack(
          persistentID: "owned", name: "Frequently Played", artist: "Artist", playCount: 25,
          favorited: true, lastPlayed: older),
        LibraryTrack(persistentID: "fresh", name: "Fresh", artist: "Artist", playCount: 2),
        LibraryTrack(
          persistentID: "owned-later", name: "Also Played", artist: "Artist", playCount: 20),
        LibraryTrack(persistentID: "last", name: "Last", artist: "Artist", playCount: 4),
      ])
    await model.waitForLibraryIndex()
    #expect(model.annotation(for: TrackRequest(index: 99, artist: "Artist", title: "Superseded")) == .notInLibrary)
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "Artist", title: "Frequently Played"),
        status: .matched(played, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 2, artist: "Artist", title: "Fresh"),
        status: .matched(fresh, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 3, artist: "Artist", title: "Also Played"),
        status: .matched(playedLater, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 4, artist: "Artist", title: "Last"),
        status: .matched(last, score: 0.9)),
    ]
    #expect(model.heavilyPlayedCount == 2)
    model.removeHeavilyPlayedRows()
    await model.createPlaylist()
    #expect(model.visibleRows.map(\.request.index) == [])
    #expect(model.createdTrackIndexes == [2, 4])
    #expect(await capture.value?.2 == ["fresh", "last"])
  }

  @Test("creating a playlist preserves mixed catalog and upload source types in row order")
  func createMixedSongSources() async {
    let capture = PlaylistSongReferenceCapture()
    let catalog = CatalogSongCandidate(id: "same", title: "Studio", artistName: "Artist")
    let upload = CatalogSongCandidate(id: "upload", title: "Live", artistName: "Artist", albumTitle: "Live at Hall", source: .libraryUpload)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, songs in
        await capture.record(songs)
        return CreatedPlaylistRef(id: "p", name: name, trackCount: songs.count)
      })
    } operation: { PlaylistBuilderModel() }
    model.playlistName = "Mixed"
    model.rows = [
      ResolvedPlaylistRow(request: TrackRequest(index: 1, artist: "Artist", title: "Studio"), status: .matched(catalog, score: 1)),
      ResolvedPlaylistRow(request: TrackRequest(index: 2, artist: "Artist", title: "Live", album: "Live at Hall"), status: .matched(upload, score: 1)),
    ]
    await model.createPlaylist()
    #expect(await capture.value == [
      PlaylistSongReference(id: "same", source: .catalog),
      PlaylistSongReference(id: "upload", source: .libraryUpload),
    ])
  }

  @Test("duplicate upload references in the playlist mark the later row as duplicate")
  func duplicateUploadRows() async {
    let upload = CatalogSongCandidate(
      id: "upload", title: "Live", artistName: "Artist", albumTitle: "Live at Hall",
      source: .libraryUpload)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        libraryAlbums: { _ in [LibraryAlbumCandidate(id: "album", title: "Live at Hall")] },
        albumTracks: { _ in [LibrarySongCandidate(
          id: "upload", title: "Live", artist: "Artist", album: "Live at Hall", hasCatalogID: false)] })
    } operation: { PlaylistBuilderModel() }
    model.rows = [
      ResolvedPlaylistRow(request: TrackRequest(index: 1, artist: "Artist", title: "Live", album: "Live at Hall"), status: .matched(upload, score: 1)),
      ResolvedPlaylistRow(request: TrackRequest(index: 2, artist: "Artist", title: "Live", album: "Live at Hall"), status: .notFound(error: nil)),
    ]
    await model.selectCandidate(upload, for: 2)
    guard case .matched(let firstCandidate, let firstScore) = model.rows[0].status else {
      Issue.record("expected the first upload row to remain matched")
      return
    }
    #expect(firstCandidate.id == upload.id)
    #expect(abs(firstScore - 0.95) < 0.001)
    #expect(model.rows[1].status == .duplicate(upload, ofTrackIndex: 1))
  }

  @Test("a catalog miss offers upload candidates during resolve")
  func catalogMissOffersUploads() async {
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0, status: .notFound(error: nil)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload-a", name: "Starry Eyes", artist: "The Records", album: "Live A", playCount: 9, availability: .uploaded),
      LibraryTrack(persistentID: "upload-b", name: "Starry Eyes", artist: "The Records", album: "Live B", playCount: 5, availability: .uploaded),
    ])
    model.pastedText = validPaste
    await model.resolve()
    guard case .ambiguous(let candidates) = model.rows[0].status else {
      Issue.record("expected upload candidates after a catalog miss")
      return
    }
    #expect(candidates.map(\.candidate.id) == ["upload-a", "upload-b"])
  }

  @Test("a mixed resolve sends only catalog rows to the catalog resolver")
  func mixedResolveSkipsCatalogSearchForUploadRoute() async {
    let resolverTracks = RequestTrackLog()
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        libraryAlbums: { _ in [LibraryAlbumCandidate(id: "album", title: "Live at Hall")] },
        albumTracks: { _ in [LibrarySongCandidate(
          id: "upload", title: "Live", artist: "Artist", album: "Live at Hall", hasCatalogID: false)] })
      $0.catalogMatchResolver.resolve = { request, _ in
        await resolverTracks.record(request.tracks.map(\.index))
        return request.tracks.map {
          ResolvedPlaylistRow(request: $0, status: .matched(Self.candidate(id: "catalog", title: $0.title), score: 1))
        }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload", name: "Live", artist: "Artist", album: "Live at Hall", availability: .uploaded)
    ])
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Mixed\",\"tracks\":[{\"artist\":\"Artist\",\"title\":\"Live\",\"album\":\"Live at Hall\"},{\"artist\":\"Other\",\"title\":\"Studio\"}]}"
    await model.resolve()
    #expect(await resolverTracks.values == [[2]])
    #expect(model.rows.map(\.request.index) == [1, 2])
  }

  @Test("the first catalog resolve receives the library index artist identity")
  func catalogResolveReceivesLibraryIdentity() async {
    let identityLog = ArtistIdentityLog()
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { request, identity in
        await identityLog.record(identity)
        return request.tracks.map { ResolvedPlaylistRow(request: $0, status: .notFound(error: nil)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "paul", name: "Graceland", artist: "Paul Simon"),
      LibraryTrack(persistentID: "sting", name: "Englishman in New York", artist: "Sting"),
    ])
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Mix\",\"tracks\":[{\"artist\":\"Sting\",\"title\":\"Fields of Gold\"}]}"
    await model.resolve()
    #expect(await identityLog.recognizedDuetPartner)
  }

  @Test("removing an upload row while candidate resolution is suspended leaves other rows alone")
  func removeDuringUploadSelection() async {
    let gate = AsyncTestGate()
    let upload = CatalogSongCandidate(
      id: "upload", title: "Live", artistName: "Artist", albumTitle: "Live at Hall",
      source: .libraryUpload)
    let other = Self.candidate(id: "other", title: "Other")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        libraryAlbums: { _ in
          await gate.suspend()
          return [LibraryAlbumCandidate(id: "album", title: "Live at Hall")]
        },
        albumTracks: { _ in [LibrarySongCandidate(
          id: "upload", title: "Live", artist: "Artist", album: "Live at Hall", hasCatalogID: false)] })
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { track in
          ResolvedPlaylistRow(
            request: track,
            status: track.index == 1
              ? .notFound(error: nil) : .matched(other, score: 1))
        }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload", name: "Live", artist: "Artist", album: "Live at Hall", availability: .uploaded)
    ])
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Mix\",\"tracks\":[{\"artist\":\"Artist\",\"title\":\"Live\"},{\"artist\":\"The Records\",\"title\":\"Other\"}]}"
    await model.resolve()
    guard case .ambiguous(let candidates) = model.rows[0].status,
      let pickedUpload = candidates.first?.candidate
    else {
      Issue.record("expected a snapshot upload candidate")
      return
    }
    let selection = Task { await model.selectCandidate(pickedUpload, for: 1) }
    await gate.waitUntilEntered()
    #expect(model.isResolvingCandidate(trackIndex: 1))
    model.remove(trackIndex: 1)
    await gate.open()
    await selection.value
    #expect(model.rows.count == 2)
    guard case .matched(let remainingCandidate, let remainingScore) = model.rows[1].status else {
      Issue.record("expected the other row to remain matched")
      return
    }
    #expect(remainingCandidate.id == other.id)
    #expect(remainingScore > 0)
    #expect(model.removedTrackIndexes.contains(1))
    #expect(!model.isResolvingCandidate(trackIndex: 1))
  }

  @Test("retrying an upload-route failure searches the library again")
  func retryUploadRouteUsesLibrarySearch() async {
    let albumCalls = SearchCallCounter()
    let catalogCalls = SearchCallCounter()
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        search: { _, _ in await catalogCalls.record(); return [] },
        libraryAlbums: { _ in
          await albumCalls.record()
          if await albumCalls.count == 1 { throw NSError(domain: "test", code: 1) }
          return []
        })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload", name: "Starry Eyes", artist: "The Records", album: "Live at Hall", availability: .uploaded)
    ])
    model.pastedText = validPaste.replacingOccurrences(
      of: "\"title\":\"Starry Eyes\"", with: "\"title\":\"Starry Eyes\",\"album\":\"Live at Hall\"")
    await model.resolve()
    guard case .uploadNotFound(_, isFailure: true) = model.rows[0].status else {
      Issue.record("expected an upload-route failure that can be retried")
      return
    }
    await model.retryFailedSearches()
    #expect(await albumCalls.count >= 2)
    #expect(await catalogCalls.count == 0)
    #expect(model.failedSearchCount == 0)
  }

  @Test("a library search duplicate can be selected directly without repeating library calls")
  func chooseLibrarySearchDuplicateDirectly() async {
    let libraryCalls = SearchCallCounter()
    let first = LibrarySongCandidate(
      id: "upload-a", title: "Live", artist: "Artist", album: "Live at Hall", hasCatalogID: false)
    let second = LibrarySongCandidate(
      id: "upload-b", title: "Live", artist: "Artist", album: "Live at Hall", hasCatalogID: false)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        libraryAlbums: { _ in await libraryCalls.record(); return [LibraryAlbumCandidate(id: "album", title: "Live at Hall")] },
        albumTracks: { _ in await libraryCalls.record(); return [first, second] })
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "snapshot-upload", name: "Live", artist: "Artist", album: "Live at Hall", availability: .uploaded)
    ])
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Mix\",\"tracks\":[{\"artist\":\"Artist\",\"title\":\"Live\",\"album\":\"Live at Hall\"}]}"
    await model.resolve()
    guard case .ambiguous(let candidates) = model.rows[0].status else {
      Issue.record("expected duplicate library search candidates")
      return
    }
    await model.selectCandidate(candidates[1].candidate, for: 1)
    guard case .matched(let chosen, _) = model.rows[0].status else {
      Issue.record("expected the selected library search result to match directly")
      return
    }
    #expect(chosen.id == second.id)
    #expect(await libraryCalls.count == 2)
  }

  @Test("retry after choosing a snapshot upload retains its album hint")
  func retrySnapshotChoiceRetainsAlbumHint() async {
    let searchedAlbums = SearchTermLog()
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        libraryAlbums: { term in
          await searchedAlbums.record(term)
          if await searchedAlbums.terms.count == 1 { throw NSError(domain: "test", code: 1) }
          return []
        })
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map { ResolvedPlaylistRow(request: $0, status: .notFound(error: nil)) }
      }
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload-a", name: "Starry Eyes", artist: "The Records", album: "Live A", availability: .uploaded),
      LibraryTrack(persistentID: "upload-b", name: "Starry Eyes", artist: "The Records", album: "Live B", availability: .uploaded),
    ])
    model.pastedText = validPaste
    await model.resolve()
    guard case .ambiguous(let candidates) = model.rows[0].status,
      let picked = candidates.first(where: { $0.candidate.id == "upload-b" })?.candidate
    else {
      Issue.record("expected snapshot upload choices")
      return
    }
    await model.selectCandidate(picked, for: 1)
    await model.retryFailedSearches()
    #expect(await searchedAlbums.terms == ["Live B", "Live B"])
  }

  @Test("reopening an upload row searches the catalog with the edited term")
  func reopenUploadReturnsToCatalogSearch() async {
    let albumCalls = SearchCallCounter()
    let searchedTerms = SearchTermLog()
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(
        search: { term, _ in
          await searchedTerms.record(term)
          return [Self.candidate(id: "studio", title: "Starry Eyes")]
        },
        libraryAlbums: { _ in
          await albumCalls.record()
          return [LibraryAlbumCandidate(id: "album", title: "Live at Hall")]
        },
        albumTracks: { _ in [LibrarySongCandidate(
          id: "upload", title: "Starry Eyes", artist: "The Records", album: "Live at Hall", hasCatalogID: false)] })
    } operation: { PlaylistBuilderModel() }
    model.librarySnapshot = LibrarySnapshot(generatedAt: .now, tracks: [
      LibraryTrack(persistentID: "upload", name: "Starry Eyes", artist: "The Records", album: "Live at Hall", availability: .uploaded)
    ])
    model.pastedText = "VF-PLAYLIST: v1\n{\"name\":\"Mix\",\"tracks\":[{\"artist\":\"The Records\",\"title\":\"Starry Eyes\",\"album\":\"Live at Hall\"}]}"
    await model.resolve()
    #expect(await albumCalls.count == 1)
    model.reopen(trackIndex: 1)
    model.searchTerms[1] = "studio rewrite"
    await model.reSearch(trackIndex: 1)
    #expect(await searchedTerms.terms == ["studio rewrite"])
    #expect(await albumCalls.count == 1)
  }

  @Test("upload row badge replaces the library annotation text")
  func uploadBadgeText() {
    let upload = CatalogSongCandidate(
      id: "upload", title: "Live", artistName: "Artist", albumTitle: "Live at Hall",
      source: .libraryUpload)
    #expect(PlaylistRowBadge.text(for: upload) == "Your upload · Live at Hall")
    #expect(PlaylistRowBadge.text(for: Self.candidate(id: "catalog", title: "Studio")) == nil)
  }

  @Test("duplicate detection distinguishes catalog songs from library uploads")
  func duplicateDetectionUsesSourceAndID() async {
    let catalog = CatalogSongCandidate(id: "same", title: "Song", artistName: "Artist")
    let upload = CatalogSongCandidate(id: "same", title: "Song", artistName: "Artist", source: .libraryUpload)
    let model = PlaylistBuilderModel()
    model.rows = [
      ResolvedPlaylistRow(request: TrackRequest(index: 1, artist: "Artist", title: "Song"), status: .matched(upload, score: 1)),
      ResolvedPlaylistRow(request: TrackRequest(index: 2, artist: "Artist", title: "Song"), status: .notFound(error: nil)),
    ]
    await model.selectCandidate(catalog, for: 2)
    #expect(model.rows[1].status == .matched(catalog, score: 0.9))
  }

  @Test("appending an upload sends the library song source")
  func appendUploadSource() async {
    let capture = PlaylistSongReferenceCapture()
    let catalog = Self.candidate(id: "catalog", title: "Studio")
    let upload = CatalogSongCandidate(
      id: "upload", title: "Live", artistName: "Artist", albumTitle: "Live at Hall",
      source: .libraryUpload)
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(append: { _, songs in
        await capture.record(songs)
      })
    } operation: { PlaylistBuilderModel() }
    model.playlistName = "Mixed"
    model.rows = [
      ResolvedPlaylistRow(request: TrackRequest(index: 1, artist: "Artist", title: "Studio"), status: .matched(catalog, score: 1)),
      ResolvedPlaylistRow(request: TrackRequest(index: 2, artist: "Artist", title: "Live", album: "Live at Hall"), status: .notFound(error: nil)),
    ]
    await model.createPlaylist()
    model.rows[1].status = .matched(upload, score: 1)
    await model.addToCreatedPlaylist(trackIndex: 2)
    #expect(await capture.value == [PlaylistSongReference(id: "upload", source: .libraryUpload)])
  }

  @Test("failed snapshot refresh retains the previous snapshot")
  func failedSnapshotRefreshKeepsPrevious() async {
    let previous = LibrarySnapshot(generatedAt: Date(timeIntervalSince1970: 1), tracks: [])
    let model = withDependencies {
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        throw NSError(
          domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Music unavailable"])
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { previous }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
    } operation: {
      PlaylistBuilderModel()
    }
    model.librarySnapshot = previous
    await model.refreshLibrarySnapshot()
    #expect(model.librarySnapshot == previous)
    #expect(model.librarySnapshotError == "Music unavailable")
  }

  @Test("snapshot refresh rebuilds the alias export from accepted database rows")
  func snapshotRefreshExportsAcceptedAliases() async throws {
    let database = try VinylFeverDatabase.open(path: FileManager.default.temporaryDirectory
      .appending(path: "SnapshotAliasExport-\(UUID().uuidString).sqlite").path(percentEncoded: false))
    try await database.write { db in
      try ArtistAlias.decide(variant: "John Cougar Mellencamp", canonical: "John Mellencamp", accepted: true, in: db)
    }
    let writes = SnapshotRefreshWrites()
    let snapshot = LibrarySnapshot(generatedAt: .now, tracks: [])
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { await writes.captureSnapshot($0) }, readAliases: { [:] },
        writeAliases: { await writes.aliases($0) }, repairAliasesMirror: {}, modifiedAt: { nil })
    } operation: {
      PlaylistBuilderModel()
    }
    await model.refreshLibrarySnapshot()
    #expect(await writes.aliasMap == ["john cougar mellencamp": "john mellencamp"])
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshotError == nil)
  }

  @Test("snapshot refresh exports artist plays with accepted aliases and playlist roles")
  func snapshotRefreshExportsArtistPlays() async throws {
    let database = try testDatabase()
    try await database.write { db in
      try ArtistAlias.decide(variant: "Old Example", canonical: "Example Band", accepted: true, in: db)
    }
    let date = Date(timeIntervalSince1970: 1_797_604_800)
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      .init(persistentID: "one", name: "One", artist: "Old Example", playCount: 4),
    ], playlists: [
      .init(persistentID: "selection", name: "2024: Jon's Selections", kind: .user, members: ["one"]),
    ])
    let roles = PlaylistRoles(updatedAt: date, playlists: [
      .init(persistentID: "selection", name: "2024: Jon's Selections", role: .keepers),
    ])
    let writes = SnapshotRefreshWrites()
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { await writes.captureSnapshot($0) }, readAliases: { [:] },
        writeAliases: { await writes.aliases($0) }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.playlistRolesStore.read = { roles }
      $0.artistPlaysExportStore.write = { try ArtistPlaysFile.write($0, root: root) }
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let document = try decoder.decode(ArtistPlaysDocument.self,
      from: Data(contentsOf: root.appending(path: "Exports/artist-plays.json")))
    #expect(document.generatedAt == snapshot.generatedAt)
    #expect(document.artists.first?.names == ["Old Example", "example band", "old example"])
    #expect(document.artists.first?.selectionsYears == [2024])
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshotError == nil)
  }

  @Test("snapshot refresh completes when the artist file cannot be written")
  func snapshotRefreshSurvivesArtistExportFailure() async throws {
    let database = try testDatabase()
    let writes = SnapshotRefreshWrites()
    let snapshot = LibrarySnapshot(generatedAt: .now, tracks: [])
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { await writes.captureSnapshot($0) }, readAliases: { [:] },
        writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.artistPlaysExportStore.write = { _ in
        throw NSError(domain: "artist export", code: 1, userInfo: [NSLocalizedDescriptionKey: "File unavailable"])
      }
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshot == snapshot)
    #expect(model.librarySnapshotError == "Library refreshed, but the artist file could not be written: File unavailable")
  }

  @Test("snapshot refresh completes when the alias export cannot be written")
  func snapshotRefreshSurvivesAliasExportFailure() async throws {
    let database = try testDatabase()
    let writes = SnapshotRefreshWrites()
    let snapshot = LibrarySnapshot(generatedAt: .now, tracks: [])
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { await writes.captureSnapshot($0) }, readAliases: { [:] },
        writeAliases: { _ in throw NSError(domain: "alias export", code: 1, userInfo: [NSLocalizedDescriptionKey: "Alias file unavailable"]) },
        repairAliasesMirror: {}, modifiedAt: { nil })
    } operation: {
      PlaylistBuilderModel()
    }
    await model.refreshLibrarySnapshot()
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshot == snapshot)
    #expect(model.librarySnapshotError?.contains("Alias file unavailable") == true)
  }

  @Test("snapshot refresh succeeds when curation append throws")
  func snapshotRefreshSucceedsWhenCurationAppendThrows() async throws {
    let database = try testDatabase()
    let writes = SnapshotRefreshWrites()
    let snapshot = LibrarySnapshot(generatedAt: .now, tracks: [])
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { await writes.captureSnapshot($0) }, readAliases: { [:] },
        writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.tasteCurationClient.append = { _, _, _ in
        throw NSError(domain: "curation", code: 1, userInfo: [NSLocalizedDescriptionKey: "iCloud unavailable"])
      }
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshot == snapshot)
    #expect(model.librarySnapshotError?.contains("iCloud unavailable") == true)
  }

  @Test("snapshot refresh succeeds when the previous curation snapshot cannot be read")
  func snapshotRefreshSucceedsWhenPreviousCurationSnapshotCannotBeRead() async throws {
    let database = try testDatabase()
    let writes = SnapshotRefreshWrites()
    let snapshot = LibrarySnapshot(generatedAt: .now, tracks: [])
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = snapshot.generatedAt
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { throw CocoaError(.fileReadCorruptFile) }, write: { await writes.captureSnapshot($0) },
        readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    #expect(await writes.snapshot == snapshot)
    #expect(model.librarySnapshot == snapshot)
    #expect(model.librarySnapshotError?.contains("curation changes could not be recorded") == true)
  }

  @Test("snapshot refresh appends curation only for a baseline or a change")
  func refreshAppendsCurationLineOnlyWhenChanged() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let previous = LibrarySnapshot(generatedAt: now.addingTimeInterval(-60), tracks: [])
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [], playlists: [
      LibraryPlaylist(persistentID: "new-playlist", name: "New", kind: .user, members: [])
    ])
    let capture = CurationCapture()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { previous }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.listeningStore = ListeningStore.testValue
      $0.tasteCurationClient.append = { change, host, _ in await capture.record(change, host: host) }
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    #expect(await capture.changes.count == 1)
    #expect(await capture.changes.first?.isEmpty == false)
    #expect(model.librarySnapshotError == nil)
  }

  @Test("the first snapshot refresh records a baseline curation line")
  func refreshAppendsBaselineWhenPreviousSnapshotIsNil() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [])
    let capture = CurationCapture()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.requestAutomationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
      $0.listeningStore = ListeningStore.testValue
      $0.tasteCurationClient.append = { change, host, _ in await capture.record(change, host: host) }
    } operation: { PlaylistBuilderModel() }
    await model.refreshLibrarySnapshot()
    #expect(await capture.changes.count == 1)
    #expect(await capture.changes.first?.baseline == true)
    #expect(await capture.hosts == ["Test Mac"])
    #expect(await capture.changes.first?.observedAt == now)
  }

  @Test(
    "annotations resolve owned and unowned matches and hide badges for failed or duplicate rows")
  func annotationVisibilityByRowState() async throws {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let snapshot = LibrarySnapshot(
      generatedAt: now,
      tracks: [
        LibraryTrack(persistentID: "owned", name: "Owned Song", artist: "The Records", playCount: 4)
      ])
    let store = LibrarySnapshotStore(
      read: { snapshot }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { now })
    let ownedCandidate = Self.candidate(id: "owned", title: "Owned Song")
    let unownedCandidate = Self.candidate(id: "unowned", title: "New Song")
    let model = withDependencies {
      $0.librarySnapshotStore = store
    } operation: {
      PlaylistBuilderModel()
    }
    model.librarySnapshot = try await store.read()
    await model.waitForLibraryIndex()

    let owned = TrackRequest(index: 1, artist: "The Records", title: "Owned Song")
    let unowned = TrackRequest(index: 2, artist: "Other Artist", title: "New Song")
    let failed = TrackRequest(index: 3, artist: "Other Artist", title: "Missing")
    let duplicate = TrackRequest(index: 4, artist: "The Records", title: "Owned Song")
    #expect(
      model.annotation(for: owned, candidate: ownedCandidate)
        == .inLibrary(plays: 4, lastPlayed: nil, favorited: false, versionCount: 1))
    #expect(model.annotation(for: unowned, candidate: unownedCandidate) == .notInLibrary)
    #expect(
      model.visibleAnnotation(
        for: ResolvedPlaylistRow(request: owned, status: .matched(ownedCandidate, score: 1)))
        == .inLibrary(plays: 4, lastPlayed: nil, favorited: false, versionCount: 1))
    #expect(
      model.visibleAnnotation(
        for: ResolvedPlaylistRow(request: unowned, status: .matched(unownedCandidate, score: 1)))
        == .notInLibrary)
    #expect(
      model.visibleAnnotation(
        for: ResolvedPlaylistRow(request: failed, status: .notFound(error: "Search failed"))) == nil
    )
    #expect(
      model.visibleAnnotation(
        for: ResolvedPlaylistRow(
          request: duplicate, status: .duplicate(ownedCandidate, ofTrackIndex: 1))) == nil)
  }

  @Test("no snapshot keeps rows unannotated and bulk removal changes nothing")
  func noSnapshotHasNoBadgesOrRemoval() async throws {
    let store = LibrarySnapshotStore(read: { nil }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
    let model = withDependencies {
      $0.librarySnapshotStore = store
    } operation: {
      PlaylistBuilderModel()
    }
    model.librarySnapshot = try await store.read()
    await model.waitForLibraryIndex()
    let candidate = Self.candidate(id: "owned", title: "Owned Song")
    let rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Owned Song"),
        status: .matched(candidate, score: 1)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 2, artist: "The Records", title: "Maybe"),
        status: .ambiguous([])),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 3, artist: "The Records", title: "Missing"),
        status: .notFound(error: nil)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 4, artist: "The Records", title: "Duplicate"),
        status: .duplicate(candidate, ofTrackIndex: 1)),
    ]
    model.rows = rows

    for row in rows {
      let matchedCandidate: CatalogSongCandidate? =
        if case .matched(let value, _) = row.status { value } else { nil }
      #expect(
        model.annotation(for: row.request, candidate: matchedCandidate) == .snapshotUnavailable)
    }
    #expect(model.heavilyPlayedCount == 0)
    let before = model.visibleRows.map(\.request.index)
    model.removeHeavilyPlayedRows()
    #expect(model.visibleRows.map(\.request.index) == before)
    #expect(model.removedTrackIndexes.isEmpty)
  }

  /// The hourly loop sleeps 60 minutes, so a snapshot it wrote is stale by its next check.
  @Test("a snapshot goes stale at 50 minutes", arguments: [(49, 0), (50, 1), (60, 1)])
  func snapshotStaleBoundary(minutesOld: Int, expectedReads: Int) async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let previous = LibrarySnapshot(generatedAt: now.addingTimeInterval(-Double(minutesOld) * 60), tracks: [])
    let counter = SearchCallCounter()
    _ = await withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await counter.record()
        return LibrarySnapshot(generatedAt: now, tracks: [])
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { previous }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {},
        modifiedAt: { now.addingTimeInterval(-Double(minutesOld) * 60) })
    } operation: {
      let model = PlaylistBuilderModel()
      await model.loadSnapshotAndRefreshIfStale()
      return model
    }
    #expect(await counter.count == expectedReads)
  }

  @Test("launch refresh runs only when the saved snapshot is stale")
  func launchRefreshThreshold() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let previous = LibrarySnapshot(generatedAt: now.addingTimeInterval(-7 * 60 * 60), tracks: [])
    let refreshed = LibrarySnapshot(
      generatedAt: now, tracks: [LibraryTrack(persistentID: "new", name: "Song", artist: "Artist")])
    let staleCounter = SearchCallCounter()
    let staleModel = await withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await staleCounter.record()
        return refreshed
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { previous }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { now.addingTimeInterval(-7 * 60 * 60) })
    } operation: {
      let model = PlaylistBuilderModel()
      await model.loadSnapshotAndRefreshIfStale()
      return model
    }
    #expect(await staleCounter.count == 1)
    #expect(staleModel.librarySnapshot == refreshed)

    let freshCounter = SearchCallCounter()
    let freshModel = await withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await freshCounter.record()
        return refreshed
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { previous }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { now.addingTimeInterval(-10 * 60) })
    } operation: {
      let model = PlaylistBuilderModel()
      await model.loadSnapshotAndRefreshIfStale()
      return model
    }
    #expect(await freshCounter.count == 0)
    #expect(freshModel.librarySnapshot == previous)
  }

  @Test("hourly lifecycle checks staleness and stops when cancelled")
  func hourlySnapshotRefreshAndCancellation() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let clock = TestClock()
    let armCounter = ClockArmCounter()
    let armedClock = ArmedClock(base: clock, armCounter: armCounter)
    let readCounter = SearchCallCounter()
    let modifiedAt = SnapshotModifiedAt(now.addingTimeInterval(-7 * 60 * 60))
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [])
    let requests = AsyncStream<Void>.makeStream()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.continuousClock = armedClock
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = { await readCounter.record(); return snapshot }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { _ in await modifiedAt.set(now) }, readAliases: { [:] },
        writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { await modifiedAt.value })
      $0.snapshotRefreshRequestClient.requests = { requests.stream }
    } operation: { PlaylistBuilderModel() }

    let lifecycle = Task { @MainActor in await model.runSnapshotLifecycle { _ in } }
    let launchRead = await waitUntil { await readCounter.count == 1 }
    #expect(launchRead)
    let firstTimerArmed = await waitUntil { armCounter.count >= 1 }
    #expect(firstTimerArmed)
    await clock.advance(by: .seconds(60 * 60))
    let nextTimerArmed = await waitUntil { armCounter.count >= 2 }
    #expect(nextTimerArmed)
    #expect(await readCounter.count == 1)

    lifecycle.cancel()
    await lifecycle.value
    await clock.advance(by: .seconds(2 * 60 * 60))
    #expect(await readCounter.count == 1)
    requests.continuation.finish()
  }

  @Test("an hourly retry recovers from a failed launch snapshot")
  func hourlySnapshotRetryRecovers() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let clock = TestClock()
    let armCounter = ClockArmCounter()
    let readCounter = SearchCallCounter()
    let readSwitch = SnapshotReadSwitch()
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [])
    let requests = AsyncStream<Void>.makeStream()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.continuousClock = ArmedClock(base: clock, armCounter: armCounter)
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await readCounter.record()
        if await readSwitch.shouldFail { throw CocoaError(.fileReadUnknown) }
        return snapshot
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in },
        repairAliasesMirror: {}, modifiedAt: { now.addingTimeInterval(-7 * 60 * 60) })
      $0.snapshotRefreshRequestClient.requests = { requests.stream }
    } operation: { PlaylistBuilderModel() }

    let lifecycle = Task { @MainActor in await model.runSnapshotLifecycle { _ in } }
    let launchFailed = await waitUntil {
      let count = await readCounter.count
      let hasError = await MainActor.run { model.librarySnapshotError != nil }
      return count == 1 && hasError
    }
    #expect(launchFailed)
    let timerArmed = await waitUntil { armCounter.count >= 1 }
    #expect(timerArmed)
    await readSwitch.recover()
    await clock.advance(by: .seconds(60 * 60))
    let recovered = await waitUntil {
      let count = await readCounter.count
      let hasNoError = await MainActor.run { model.librarySnapshotError == nil }
      return count == 2 && hasNoError
    }
    #expect(recovered)
    #expect(model.librarySnapshot == snapshot)
    requests.continuation.finish()
    lifecycle.cancel()
    await lifecycle.value
  }

  @Test("launch refresh only checks automation permission; manual refresh asks for it")
  func refreshPermissionPrompting() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let refreshed = LibrarySnapshot(
      generatedAt: now, tracks: [LibraryTrack(persistentID: "new", name: "Song", artist: "Artist")])
    let requests = SearchCallCounter()
    let reads = SearchCallCounter()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .notDetermined }
      $0.musicAppClient.requestAutomationPermission = {
        await requests.record()
        return .authorized
      }
      $0.musicAppClient.readLibrarySnapshot = {
        await reads.record()
        return refreshed
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { nil }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { nil })
    } operation: {
      PlaylistBuilderModel()
    }

    await model.loadSnapshotAndRefreshIfStale()
    #expect(await requests.count == 0)
    #expect(await reads.count == 0)
    #expect(model.librarySnapshot == nil)
    #expect(
      model.librarySnapshotError
        == "Click Refresh Library Snapshot to allow Vinyl Fever to read your Music library.")

    await model.refreshLibrarySnapshot()
    #expect(await requests.count == 1)
    #expect(await reads.count == 1)
    #expect(model.librarySnapshot == refreshed)
    #expect(model.librarySnapshotError == nil)
  }

  @Test("a chat refresh runs now, retries after five minutes, and replaces the pending retry")
  func requestedSnapshotRefreshAndRetry() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [])
    let counter = SearchCallCounter()
    let clock = TestClock()
    let armCounter = ClockArmCounter()
    let armedClock = ArmedClock(base: clock, armCounter: armCounter)
    let requests = AsyncStream<Void>.makeStream()
    let loadedCounter = SearchCallCounter()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.continuousClock = armedClock
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await counter.record(); return snapshot
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { snapshot }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { now })
      $0.snapshotRefreshRequestClient.requests = { requests.stream }
    } operation: { PlaylistBuilderModel() }
    requests.continuation.yield(())
    let lifecycle = Task { @MainActor in
      await model.runSnapshotLifecycle { _ in
        await loadedCounter.record()
      }
    }
    let didLoad = await waitUntil { await loadedCounter.count >= 1 }
    #expect(didLoad)
    let firstRead = await waitUntil { await counter.count >= 1 }
    #expect(firstRead)
    // The hourly loop arms the clock once too.
    let firstRetryArmed = await waitUntil { armCounter.count >= 2 }
    #expect(firstRetryArmed)

    await clock.advance(by: .seconds(240))
    #expect(await counter.count == 1)
    requests.continuation.yield(())
    let secondRead = await waitUntil { await counter.count >= 2 }
    #expect(secondRead)
    let replacementRetryArmed = await waitUntil { armCounter.count >= 3 }
    #expect(replacementRetryArmed)

    await clock.advance(by: .seconds(60))
    #expect(await counter.count == 2)
    await clock.advance(by: .seconds(240))
    let retryRead = await waitUntil { await counter.count >= 3 }
    #expect(retryRead)
    #expect(await counter.count == 3)
    requests.continuation.finish()
    lifecycle.cancel()
    await lifecycle.value
  }

  @Test("snapshot lifecycle keeps listening after launch completes")
  func snapshotLifecycleKeepsListeningAfterLaunch() async throws {
    let database = try testDatabase()
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [])
    let counter = SearchCallCounter()
    let clock = TestClock()
    let requests = AsyncStream<Void>.makeStream()
    let loadedCounter = SearchCallCounter()
    let model = withDependencies {
      $0.defaultDatabase = database
      $0.continuousClock = clock
      $0.date.now = now
      $0.musicAppClient.automationPermission = { .authorized }
      $0.musicAppClient.readLibrarySnapshot = {
        await counter.record(); return snapshot
      }
      $0.librarySnapshotStore = LibrarySnapshotStore(
        read: { snapshot }, write: { _ in }, readAliases: { [:] }, writeAliases: { _ in }, repairAliasesMirror: {}, modifiedAt: { now })
      $0.snapshotRefreshRequestClient.requests = { requests.stream }
    } operation: { PlaylistBuilderModel() }
    let lifecycle = Task { @MainActor in
      await model.runSnapshotLifecycle { _ in await loadedCounter.record() }
    }
    let didLoad = await waitUntil { await loadedCounter.count >= 1 }
    #expect(didLoad)
    requests.continuation.yield(())
    let refreshed = await waitUntil { await counter.count >= 1 }
    #expect(refreshed)
    #expect(await counter.count == 1)
    requests.continuation.finish()
    lifecycle.cancel()
    await lifecycle.value
  }

  private func waitUntil(_ condition: @Sendable () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(5)
    while Date() < deadline {
      if await condition() { return true }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
  }

  private func testDatabase() throws -> any SQLiteData.DatabaseWriter {
    try VinylFeverDatabase.open(path: FileManager.default.temporaryDirectory
      .appending(path: "PlaylistBuilder-\(UUID().uuidString).sqlite").path(percentEncoded: false))
  }

  @Test("a denied manual refresh reads nothing and keeps the previous snapshot")
  func deniedManualRefreshKeepsPrevious() async {
    let previous = LibrarySnapshot(generatedAt: Date(timeIntervalSince1970: 1), tracks: [])
    let reads = SearchCallCounter()
    let model = withDependencies {
      $0.musicAppClient.requestAutomationPermission = { .denied }
      $0.musicAppClient.readLibrarySnapshot = {
        await reads.record()
        return previous
      }
    } operation: {
      PlaylistBuilderModel()
    }
    model.librarySnapshot = previous
    await model.refreshLibrarySnapshot()
    #expect(await reads.count == 0)
    #expect(model.librarySnapshot == previous)
    #expect(model.librarySnapshotError == MusicAutomationPermission.denied.displayMessage)
  }

  @Test("a valid paste resolves rows; malformed paste makes no catalog searches")
  func validAndMalformedPaste() async {
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(search: { term, _ in
        [Self.candidate(id: term, title: "Starry Eyes")]
      })
      $0.catalogMatchResolver.resolve = { request, _ in
        request.tracks.map {
          ResolvedPlaylistRow(
            request: $0, status: .matched(Self.candidate(id: "song", title: $0.title), score: 0.9))
        }
      }
    } operation: {
      PlaylistBuilderModel()
    }
    model.pastedText = validPaste
    await model.resolve()
    #expect(model.playlistName == "Test Mix")
    #expect(model.rows.count == 1)
    #expect(model.decodeError == nil)

    let searchCounter = SearchCallCounter()
    let malformed = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(search: { _, _ in
        await searchCounter.record()
        return []
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    malformed.pastedText = "not a playlist"
    await malformed.resolve()
    #expect(malformed.decodeError != nil)
    #expect(await searchCounter.count == 0)
  }

  @Test("candidate selection resolves an ambiguous row")
  func candidateSelection() async {
    let first = Self.candidate(id: "one", title: "Song")
    let second = Self.candidate(id: "two", title: "Song")
    let track = TrackRequest(index: 1, artist: "The Records", title: "Song")
    let model = PlaylistBuilderModel()
    model.rows = [
      ResolvedPlaylistRow(
        request: track,
        status: .ambiguous([
          ScoredCandidate(candidate: first, score: 0.8),
          ScoredCandidate(candidate: second, score: 0.7),
        ]))
    ]
    await model.selectCandidate(second, for: 1)
    #expect(model.rows[0].status == .matched(second, score: 0.9))
  }

  @Test("create requires a match and sends the edited name and only matched IDs in order")
  func createUsesMatchedRows() async {
    let capture = PlaylistCreateCapture()
    let first = Self.candidate(id: "first", title: "First")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(create: { name, description, ids in
        await capture.record(name: name, description: description, ids: ids.map(\.id))
        return CreatedPlaylistRef(id: "playlist-1", name: name, trackCount: ids.count)
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    let firstRow = TrackRequest(index: 1, artist: "Artist", title: "First")
    let secondRow = TrackRequest(index: 2, artist: "Artist", title: "Second")
    model.rows = [
      ResolvedPlaylistRow(request: firstRow, status: .matched(first, score: 0.9)),
      ResolvedPlaylistRow(request: secondRow, status: .notFound(error: nil)),
    ]
    #expect(model.canCreate)
    model.playlistName = "Edited name"
    model.playlistDescription = "  "
    await model.createPlaylist()
    let received = await capture.value
    #expect(received?.0 == "Edited name")
    #expect(received?.1 == nil)
    #expect(received?.2 == ["first"])
    #expect(model.createdTrackIndexes == [1])
    #expect(model.visibleRows.map(\.request.index) == [2])
    #expect(model.matchedCount == 0)
    #expect(model.unresolvedCount == 1)
  }

  @Test("choosing an earlier match reconciles a later matched row and creates one ID")
  func earlierPickDeduplicatesCreateIDs() async {
    let capture = PlaylistCreateCapture()
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, ids in
        await capture.record(name: name, description: nil, ids: ids.map(\.id))
        return CreatedPlaylistRef(id: "p", name: name, trackCount: ids.count)
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    let first = TrackRequest(index: 1, artist: "The Records", title: "Song")
    let second = TrackRequest(index: 2, artist: "The Records", title: "Song")
    model.rows = [
      ResolvedPlaylistRow(request: first, status: .notFound(error: nil)),
      ResolvedPlaylistRow(request: second, status: .matched(song, score: 0.9)),
    ]

    await model.selectCandidate(song, for: 1)

    #expect(model.rows[1].status == .duplicate(song, ofTrackIndex: 1))
    await model.createPlaylist()
    #expect(await capture.value?.2 == ["X"])
  }

  @Test("removing a duplicate's original promotes the duplicate back to matched")
  func removingOriginalPromotesDuplicate() {
    let song = Self.candidate(id: "X", title: "Song")
    let model = PlaylistBuilderModel()
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 2, artist: "The Records", title: "Song"),
        status: .duplicate(song, ofTrackIndex: 1)),
    ]

    model.remove(trackIndex: 1)

    #expect(model.rows[1].status == .matched(song, score: 0.9))
    #expect(model.visibleRows.map(\.request.index) == [2])
  }

  @Test("a picked match stays eligible when the previous matching row was removed")
  func pickMatchingRemovedRow() async {
    let capture = PlaylistCreateCapture()
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(create: { name, _, ids in
        await capture.record(name: name, description: nil, ids: ids.map(\.id))
        return CreatedPlaylistRef(id: "p", name: name, trackCount: ids.count)
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 3, artist: "The Records", title: "Song"),
        status: .notFound(error: nil)),
    ]

    model.remove(trackIndex: 1)
    await model.selectCandidate(song, for: 3)
    await model.createPlaylist()

    #expect(model.rows[1].status == .matched(song, score: 0.9))
    #expect(await capture.value?.2 == ["X"])
  }

  @Test("a leftover pick matching a created song becomes a duplicate")
  func leftoverCannotDuplicateCreatedSong() async {
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 2, artist: "The Records", title: "Song"),
        status: .notFound(error: nil)),
    ]
    await model.createPlaylist()

    await model.selectCandidate(song, for: 2)

    #expect(model.rows[1].status == .duplicate(song, ofTrackIndex: 1))
    #expect(model.visibleRows.map(\.request.index) == [2])
    #expect(!model.canAddToCreatedPlaylist(trackIndex: 2))
  }

  @Test("a leftover before a created match cannot append that song again")
  func earlierLeftoverCannotDuplicateCreatedSong() async {
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .ambiguous([ScoredCandidate(candidate: song, score: 0.9)])
      ),
      ResolvedPlaylistRow(
        request: TrackRequest(index: 2, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)
      ),
    ]
    await model.createPlaylist()

    await model.selectCandidate(song, for: 1)

    #expect(model.rows[0].status == .duplicate(song, ofTrackIndex: 2))
    #expect(model.rows[1].status == .matched(song, score: 0.9))
    #expect(!model.canAddToCreatedPlaylist(trackIndex: 1))
  }

  @Test("only matched leftover rows can be added to a created playlist")
  func canAddOnlyMatchedLeftover() async {
    let song = Self.candidate(id: "X", title: "Song")
    let first = TrackRequest(index: 1, artist: "The Records", title: "Song")
    let second = TrackRequest(index: 2, artist: "The Records", title: "Other")
    let third = TrackRequest(index: 3, artist: "The Records", title: "Missing")
    let fourth = TrackRequest(index: 4, artist: "The Records", title: "Duplicate")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient()
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.rows = [
      ResolvedPlaylistRow(request: first, status: .matched(song, score: 0.9)),
      ResolvedPlaylistRow(request: second, status: .ambiguous([])),
      ResolvedPlaylistRow(request: third, status: .notFound(error: nil)),
      ResolvedPlaylistRow(request: fourth, status: .duplicate(song, ofTrackIndex: 1)),
    ]
    await model.createPlaylist()
    #expect(!model.canAddToCreatedPlaylist(trackIndex: 2))
    #expect(!model.canAddToCreatedPlaylist(trackIndex: 3))
    #expect(!model.canAddToCreatedPlaylist(trackIndex: 4))

    await model.selectCandidate(Self.candidate(id: "Y", title: "Other"), for: 2)

    #expect(model.canAddToCreatedPlaylist(trackIndex: 2))
  }

  @Test("two concurrent add requests append a row only once")
  func duplicateAddRequestsAreSingleFlight() async {
    let barrier = PlaylistAppendBarrier()
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(append: { _, _ in await barrier.append() })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.createdPlaylist = CreatedPlaylistRef(id: "p", name: "Mix", trackCount: 0)
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)
      )
    ]

    async let firstAdd: Void = model.addToCreatedPlaylist(trackIndex: 1)
    await barrier.waitUntilStarted()
    await model.addToCreatedPlaylist(trackIndex: 1)
    await barrier.release()
    await firstAdd

    #expect(await barrier.callCount == 1)
    #expect(model.createdPlaylist?.trackCount == 1)
  }

  @Test("reopening a match removes it from Create until a new search resolves it")
  func reopensAndResolvesMatch() async {
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.appleMusicCatalogClient = authorizedClient(search: { _, _ in [song] })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    model.rows = [
      ResolvedPlaylistRow(
        request: TrackRequest(index: 1, artist: "The Records", title: "Song"),
        status: .matched(song, score: 0.9)
      )
    ]
    model.searchTerms[1] = "The Records Song"

    model.reopen(trackIndex: 1)
    #expect(model.matchedCount == 0)
    #expect(!model.canCreate)
    await model.reSearch(trackIndex: 1)

    #expect(model.rows[0].status == .matched(song, score: 0.9))
    #expect(model.canCreate)
  }

  @Test("a row fixed after creation appends to the new playlist and leaves the table")
  func addsPreviouslyUnresolvedRow() async {
    let appendCapture = PlaylistAppendCapture()
    let client = authorizedClient(append: { id, ids in await appendCapture.record(id: id, ids: ids.map(\.id))
    })
    let model = withDependencies {
      $0.appleMusicCatalogClient = client
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    let track = TrackRequest(index: 8, artist: "Artist", title: "Recovered")
    model.rows = [
      ResolvedPlaylistRow(
        request: track,
        status: .matched(Self.candidate(id: "recovered", title: "Recovered"), score: 0.9))
    ]
    model.createdPlaylist = CreatedPlaylistRef(id: "library-id", name: "Mix", trackCount: 1)
    await model.addToCreatedPlaylist(trackIndex: 8)
    let appended = await appendCapture.value
    #expect(appended?.0 == "library-id")
    #expect(appended?.1 == ["recovered"])
    #expect(model.visibleRows.isEmpty)
    #expect(model.createdPlaylist?.trackCount == 2)
  }

  @Test("authorization, subscription, and Sync Library gates block resolve")
  func gatesBlockResolution() async {
    for (client, expected) in [
      (authorizedClient(authorization: .denied), PlaylistGate.notAuthorized),
      (
        authorizedClient(
          subscription: .init(canPlayCatalogContent: false, hasCloudLibraryEnabled: true)),
        .noSubscription
      ),
      (
        authorizedClient(
          subscription: .init(canPlayCatalogContent: true, hasCloudLibraryEnabled: false)),
        .cloudLibraryOff
      ),
    ] {
      let model = withDependencies {
        $0.appleMusicCatalogClient = client
        $0.catalogMatchResolver.resolve = { _, _ in [] }
      } operation: {
        PlaylistBuilderModel()
      }
      model.pastedText = validPaste
      await model.resolve()
      #expect(model.gate == expected)
      #expect(model.rows.isEmpty)
    }
  }

  @Test("a re-search that is rate-limited retries and then matches")
  func reSearchRetriesBusySearch() async {
    let attempts = SearchCallCounter()
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.appleMusicCatalogClient = authorizedClient(search: { _, _ in
        await attempts.record()
        if await attempts.count < 3 { throw AppleMusicCatalogBusyError() }
        return [song]
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    let track = TrackRequest(index: 1, artist: "The Records", title: "Song")
    model.rows = [ResolvedPlaylistRow(request: track, status: .notFound(error: "busy"))]
    model.searchTerms = [1: "The Records Song"]

    await model.reSearch(trackIndex: 1)

    #expect(await attempts.count == 3)
    #expect(model.rows[0].status == .matched(song, score: 0.9))
  }

  @Test("retrying failed searches re-runs only rows whose search errored")
  func retryFailedSearchesOnlyErroredRows() async {
    let searchedTerms = SearchTermLog()
    let song = Self.candidate(id: "X", title: "Song")
    let model = withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.appleMusicCatalogClient = authorizedClient(search: { term, _ in
        await searchedTerms.record(term)
        return [song]
      })
      $0.catalogMatchResolver.resolve = { _, _ in [] }
    } operation: {
      PlaylistBuilderModel()
    }
    let failed = TrackRequest(index: 1, artist: "The Records", title: "Song")
    let unmatched = TrackRequest(index: 2, artist: "Other", title: "Missing")
    let removed = TrackRequest(index: 3, artist: "Gone", title: "Removed")
    model.rows = [
      ResolvedPlaylistRow(request: failed, status: .notFound(error: "busy")),
      ResolvedPlaylistRow(request: unmatched, status: .notFound(error: nil)),
      ResolvedPlaylistRow(request: removed, status: .notFound(error: "busy")),
    ]
    model.searchTerms = [1: "The Records Song", 2: "Other Missing", 3: "Gone Removed"]
    model.remove(trackIndex: 3)
    #expect(model.failedSearchCount == 1)

    await model.retryFailedSearches()

    #expect(await searchedTerms.terms == ["The Records Song"])
    #expect(model.rows[0].status == .matched(song, score: 0.9))
    #expect(model.rows[1].status == .notFound(error: nil))
    #expect(model.failedSearchCount == 0)
    #expect(!model.isRetryingSearches)
  }

  private var validPaste: String {
    "VF-PLAYLIST: v1\n{\"name\":\"Test Mix\",\"tracks\":[{\"artist\":\"The Records\",\"title\":\"Starry Eyes\"}]}"
  }

  private func authorizedClient(
    authorization: MusicKitAuthorization = .authorized,
    subscription: AppleMusicSubscriptionStatus = .init(
      canPlayCatalogContent: true, hasCloudLibraryEnabled: true),
    search: @escaping @Sendable (String, Int) async throws -> [CatalogSongCandidate] = { _, _ in []
    },
    libraryPlaylistNames: @escaping @Sendable () async throws -> [String] = { [] },
    libraryAlbums: @escaping @Sendable (String) async throws -> [LibraryAlbumCandidate] = { _ in [] },
    albumTracks: @escaping @Sendable (String) async throws -> [LibrarySongCandidate] = { _ in [] },
    create: @escaping @Sendable (String, String?, [PlaylistSongReference]) async throws -> CreatedPlaylistRef = {
      name, _, ids in
      CreatedPlaylistRef(id: "playlist", name: name, trackCount: ids.count)
    },
    append: @escaping @Sendable (String, [PlaylistSongReference]) async throws -> Void = { _, _ in }
  ) -> AppleMusicCatalogClient {
    AppleMusicCatalogClient(
      authorizationStatus: { authorization },
      requestAuthorization: { authorization },
      subscriptionStatus: { subscription },
      searchSongs: search,
      libraryPlaylistNames: libraryPlaylistNames,
      searchLibraryAlbums: libraryAlbums,
      libraryAlbumTracks: albumTracks,
      searchLibrarySongs: { _, _ in [] },
      createLibraryPlaylist: create,
      appendToLibraryPlaylist: append
    )
  }

  nonisolated private static func candidate(id: String, title: String) -> CatalogSongCandidate {
    CatalogSongCandidate(id: id, title: title, artistName: "The Records")
  }

  private func handoff(_ name: String) -> StagedHandoff {
    StagedHandoff(
      url: FileManager.default.temporaryDirectory.appending(path: "\(name).vfplaylist"),
      stagedAt: Date(timeIntervalSince1970: name == "newer" ? 2 : 1), slug: name)
  }
}

private final class InboxStub: @unchecked Sendable {
  private let lock = NSLock()
  private var summaries: [StagedPlaylistSummary]
  private let contents: [URL: String]
  private var processedHandoffs: [StagedHandoff] = []
  private var listCalls = 0

  init(summaries: [StagedPlaylistSummary], contents: [URL: String]) {
    self.summaries = summaries
    self.contents = contents
  }

  var processed: [StagedHandoff] { lock.withLock { processedHandoffs } }
  var listCallCount: Int { lock.withLock { listCalls } }

  var client: PlaylistInboxClient {
    PlaylistInboxClient(
      list: { self.list() },
      read: { try self.read($0) },
      markProcessed: { self.markProcessed($0) },
      processedNames: { [] })
  }

  private func list() -> [StagedPlaylistSummary] {
    lock.withLock {
      listCalls += 1
      return summaries.filter { summary in !processedHandoffs.contains(where: { $0.url == summary.handoff.url }) }
    }
  }

  private func read(_ handoff: StagedHandoff) throws -> String {
    try lock.withLock {
      guard let text = contents[handoff.url] else { throw CocoaError(.fileReadNoSuchFile) }
      return text
    }
  }

  private func markProcessed(_ handoff: StagedHandoff) -> StagedHandoff {
    lock.withLock { processedHandoffs.append(handoff) }
    return handoff
  }
}

private final class PlaylistCreationLogStub: @unchecked Sendable {
  private let lock = NSLock()
  private var storedEvents: [PlaylistCreationEvent] = []
  var events: [PlaylistCreationEvent] { lock.withLock { storedEvents } }
  var client: PlaylistCreationClient {
    PlaylistCreationClient(
      read: { .init(events: self.events, skippedLines: 0, filesRead: self.events.isEmpty ? 0 : 1) },
      append: { event in self.lock.withLock { self.storedEvents.append(event) } }
    )
  }
}

private final class ObservationFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var storage = false
  var value: Bool { lock.withLock { storage } }
  func set() { lock.withLock { storage = true } }
}

private actor SearchCallCounter {
  private(set) var count = 0
  func record() { count += 1 }
}

private actor SnapshotModifiedAt {
  private(set) var value: Date?
  init(_ value: Date?) { self.value = value }
  func set(_ value: Date?) { self.value = value }
}

private actor SnapshotReadSwitch {
  private(set) var shouldFail = true
  func recover() { shouldFail = false }
}

private final class ClockArmCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var storage = 0
  var count: Int { lock.withLock { storage } }
  func increment() { lock.withLock { storage += 1 } }
}

private struct ArmedClock: Clock {
  typealias Instant = TestClock<Duration>.Instant
  let base: TestClock<Duration>
  let armCounter: ClockArmCounter
  var now: Instant { base.now }
  var minimumResolution: Duration { base.minimumResolution }
  func sleep(until deadline: Instant, tolerance: Duration?) async throws {
    armCounter.increment()
    try await base.sleep(until: deadline, tolerance: tolerance)
  }
}

private actor PlaylistCreateCapture {
  private(set) var value: (String, String?, [String])?
  func record(name: String, description: String?, ids: [String]) {
    value = (name, description, ids)
  }
}

private actor SnapshotRefreshWrites {
  private(set) var aliasMap: [String: String] = [:]
  private(set) var snapshot: LibrarySnapshot?
  private(set) var artistDocument: ArtistPlaysDocument?
  func artistPlays(_ value: ArtistPlaysDocument) { artistDocument = value }
  func aliases(_ value: [String: String]) { aliasMap = value }
  func captureSnapshot(_ value: LibrarySnapshot) { snapshot = value }
}

private actor CurationCapture {
  private(set) var changes: [CurationChange] = []
  private(set) var hosts: [String] = []
  func record(_ change: CurationChange, host: String) {
    changes.append(change)
    hosts.append(host)
  }
}

private actor PlaylistSongReferenceCapture {
  private(set) var value: [PlaylistSongReference] = []
  func record(_ songs: [PlaylistSongReference]) { value = songs }
}

private actor PlaylistAppendCapture {
  private(set) var value: (String, [String])?
  func record(id: String, ids: [String]) { value = (id, ids) }
}

private actor PlaylistAppendBarrier {
  private(set) var callCount = 0
  private var startedContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuation: CheckedContinuation<Void, Never>?

  func append() async {
    callCount += 1
    if callCount == 1 {
      startedContinuation?.resume()
      await withCheckedContinuation { releaseContinuation = $0 }
    }
  }

  func waitUntilStarted() async {
    guard callCount == 0 else { return }
    await withCheckedContinuation { startedContinuation = $0 }
  }

  func release() {
    releaseContinuation?.resume()
    releaseContinuation = nil
  }
}

private actor SearchTermLog {
  private(set) var terms: [String] = []
  func record(_ term: String) { terms.append(term) }
}

private actor BuilderRolesMemory {
  private(set) var value: PlaylistRoles?
  func write(_ roles: PlaylistRoles) { value = roles }
}

private enum BuilderRolesFailure: LocalizedError {
  case expected
  var errorDescription: String? { "The operation could not be completed." }
}

private actor RequestTrackLog {
  private(set) var values: [[Int]] = []
  func record(_ indexes: [Int]) { values.append(indexes) }
}

private actor ArtistIdentityLog {
  private(set) var recognizedDuetPartner = false
  func record(_ identity: ArtistIdentity) {
    recognizedDuetPartner = identity.credits("Paul Simon & Sting").contains("sting")
  }
}

private actor AsyncTestGate {
  private var isEntered = false
  private var enteredContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuation: CheckedContinuation<Void, Never>?

  func suspend() async {
    isEntered = true
    enteredContinuation?.resume()
    await withCheckedContinuation { releaseContinuation = $0 }
  }

  func waitUntilEntered() async {
    guard !isEntered else { return }
    await withCheckedContinuation { enteredContinuation = $0 }
  }

  func open() {
    releaseContinuation?.resume()
    releaseContinuation = nil
  }
}

private final class HuntBox<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Value
  init(_ value: Value) { stored = value }
  var value: Value { lock.withLock { stored } }
  func withValue(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
}
