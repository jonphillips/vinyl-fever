import Dependencies
import DependenciesMacros
import Foundation
import LLMHandoffKit
import Observation
import os
import SQLiteData
import VinylFeverCore
import VinylFeverListening
import VinylFeverNotes

@DependencyClient
struct SnapshotRefreshRequestClient: Sendable {
  var requests: @Sendable () -> AsyncStream<Void> = { AsyncStream { _ in } }
}

extension SnapshotRefreshRequestClient: TestDependencyKey {
  static var testValue: Self { Self(requests: { AsyncStream { _ in } }) }
}

extension SnapshotRefreshRequestClient: DependencyKey {
  static var liveValue: Self {
    Self(requests: {
      AsyncStream { continuation in
        #if os(macOS)
        let center = DistributedNotificationCenter.default()
        let observer = center.addObserver(forName: Notification.Name("com.jonphillips.vinylfever.refreshSnapshot"),
          object: nil, queue: .main) { _ in continuation.yield(()) }
        let registration = SnapshotRefreshObserver(center: center, token: observer)
        continuation.onTermination = { _ in registration.remove() }
        #endif
      }
    })
  }
}

private final class SnapshotRefreshObserver: @unchecked Sendable {
  private let center: DistributedNotificationCenter
  private let token: any NSObjectProtocol
  init(center: DistributedNotificationCenter, token: any NSObjectProtocol) {
    self.center = center; self.token = token
  }
  func remove() { center.removeObserver(token) }
}

extension DependencyValues {
  var snapshotRefreshRequestClient: SnapshotRefreshRequestClient {
    get { self[SnapshotRefreshRequestClient.self] }
    set { self[SnapshotRefreshRequestClient.self] = newValue }
  }
}

@MainActor
@Observable
final class PlaylistBuilderModel {
  /// Under the hourly loop's 60-minute sleep, so every hourly check finds the snapshot stale.
  private static let snapshotStaleInterval: TimeInterval = 50 * 60
  private static let snapshotLogger = Logger(subsystem: "com.jonphillips.vinylfever", category: "library-snapshot")
  @ObservationIgnored @Dependency(\.appleMusicCatalogClient) private var appleMusic
  @ObservationIgnored @Dependency(\.catalogMatchResolver) private var resolver
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  @ObservationIgnored @Dependency(\.snapshotRefreshRequestClient) private var snapshotRefreshRequests
  @ObservationIgnored @Dependency(\.musicAppClient) private var musicApp
  @ObservationIgnored @Dependency(\.librarySnapshotStore) private var snapshotStore
  @ObservationIgnored @Dependency(\.tasteCurationClient) private var tasteCuration
  @ObservationIgnored @Dependency(\.listeningStore) private var listeningStore
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.playlistInboxClient) private var playlistInbox
  @ObservationIgnored @Dependency(\.playlistCreationClient) private var playlistCreations
  @ObservationIgnored @Dependency(\.artistPlaysExportStore) private var artistPlaysExportStore
  @ObservationIgnored @Dependency(\.playlistRolesStore) private var playlistRoles
  @ObservationIgnored @Dependency(\.date.now) private var now
  @ObservationIgnored private var pendingSnapshotRefresh: Task<Void, Never>?

  var pastedText = ""
  var playlistName = ""
  var playlistDescription = ""
  var rows: [ResolvedPlaylistRow] = []
  var stagedPlaylists: [StagedPlaylistSummary] = []
  private var openedStagedPlaylist: StagedPlaylistSummary?
  var createdElsewhere: [PlaylistCreationEvent] = []
  private(set) var latestCreationEvents: [String: PlaylistCreationEvent] = [:]
  var creationLogError: String?
  var droppedTracks: [DroppedPlaylistTrack] = []
  var markerWarning: String?
  var decodeError: String?
  var gate: PlaylistGate?
  var operationError: String?
  var createdStatus: String?
  var isResolving = false
  var isCreating = false
  var isRetryingSearches = false
  var isRefreshingSnapshot = false
  var librarySnapshot: LibrarySnapshot? {
    didSet {
      let buildID = UUID()
      snapshotIndexBuildID = buildID
      libraryIndex = nil
      guard let librarySnapshot else { return }
      let aliases = (try? snapshotStore.readAliases()) ?? [:]
      currentArtistAliases = aliases
      libraryIndexTask = Task.detached(priority: .userInitiated) { [weak self] in
        let index = LibraryIndex(snapshot: librarySnapshot, aliases: aliases)
        await MainActor.run {
          guard let self, self.snapshotIndexBuildID == buildID else { return }
          self.libraryIndex = index
        }
      }
    }
  }
  private var libraryIndex: LibraryIndex?
  @ObservationIgnored private var currentArtistAliases: [String: String] = [:]
  @ObservationIgnored private var snapshotIndexBuildID = UUID()
  @ObservationIgnored private var libraryIndexTask: Task<Void, Never>?
  var librarySnapshotError: String?
  var createdPlaylist: CreatedPlaylistRef?
  var hasResolvedPaste = false
  var searchTerms: [Int: String] = [:]
  private(set) var removedTrackIndexes: Set<Int> = []
  private(set) var appendedTrackIndexes: Set<Int> = []
  private(set) var createdTrackIndexes: Set<Int> = []
  private(set) var addingTrackIndexes: Set<Int> = []
  private(set) var resolvingTrackIndexes: Set<Int> = []
  private var libraryAlbumHints: [Int: String] = [:]
  private var snapshotPickerTrackIndexes: Set<Int> = []
  @ObservationIgnored private var rowResolutionTokens: [Int: UUID] = [:]
  @ObservationIgnored private var resolutionToken = UUID()

  var visibleRows: [ResolvedPlaylistRow] {
    rows.filter {
      !removedTrackIndexes.contains($0.request.index)
        && !appendedTrackIndexes.contains($0.request.index)
        && (createdPlaylist == nil || !createdTrackIndexes.contains($0.request.index))
    }
  }

  var matchedCount: Int {
    visibleRows.filter { if case .matched = $0.status { true } else { false } }.count
  }

  var unresolvedCount: Int {
    visibleRows.filter {
      switch $0.status {
      case .ambiguous, .notFound, .uploadNotFound: true
      case .matched, .duplicate: false
      }
    }.count
  }
  var consideredTrackCount: Int { matchedCount + unresolvedCount }
  var canCreate: Bool {
    createdPlaylist == nil && matchedCount > 0 && !isCreating && !isRetryingSearches && !isResolving
  }
  var isAppending: Bool { !addingTrackIndexes.isEmpty }
  var failedSearchCount: Int { failedSearchTrackIndexes.count }
  var heavilyPlayedCount: Int {
    visibleRows.filter { row in
      guard case .matched(let candidate, _) = row.status,
        case .inLibrary(let plays, _, _, _) = annotation(for: row.request, candidate: candidate)
      else { return false }
      return plays >= LibrarySnapshot.heavilyPlayedThreshold
    }.count
  }

  func annotation(for request: TrackRequest, candidate: CatalogSongCandidate? = nil)
    -> LibraryAnnotation
  {
    guard let libraryIndex else { return .snapshotUnavailable }
    return libraryIndex.annotation(
      artist: request.artist, title: request.title,
      candidateArtist: candidate?.artistName, candidateTitle: candidate?.title)
  }

  func waitForLibraryIndex() async {
    await libraryIndexTask?.value
  }

  private func refreshArtistAliases() {
    guard let librarySnapshot, let aliases = try? snapshotStore.readAliases(),
      aliases != currentArtistAliases else { return }
    currentArtistAliases = aliases
    let buildID = UUID()
    snapshotIndexBuildID = buildID
    libraryIndex = nil
    libraryIndexTask = Task.detached(priority: .userInitiated) { [weak self] in
      let index = LibraryIndex(snapshot: librarySnapshot, aliases: aliases)
      await MainActor.run {
        guard let self, self.snapshotIndexBuildID == buildID else { return }
        self.libraryIndex = index
      }
    }
  }

  func visibleAnnotation(for row: ResolvedPlaylistRow) -> LibraryAnnotation? {
    switch row.status {
    case .matched(let candidate, _):
      annotation(for: row.request, candidate: candidate)
    case .ambiguous:
      annotation(for: row.request)
    case .notFound, .uploadNotFound, .duplicate:
      nil
    }
  }

  func loadSnapshotAndRefreshIfStale() async {
    do {
      librarySnapshot = try await snapshotStore.read()
      let modifiedAt = try await snapshotStore.modifiedAt()
      if modifiedAt == nil || now.timeIntervalSince(modifiedAt!) >= Self.snapshotStaleInterval {
        await refreshSnapshot(requestingPermission: false, trigger: .launch)
      }
    } catch { librarySnapshotError = error.localizedDescription }
  }

  func runSnapshotLifecycle(onLoaded: @MainActor (LibrarySnapshot?) async -> Void) async {
    let requests = snapshotRefreshRequests.requests()
    await loadSnapshotAndRefreshIfStale()
    await onLoaded(librarySnapshot)
    async let hourlyRefresh: Void = runHourlySnapshotRefreshLoop()
    for await _ in requests {
      guard !Task.isCancelled else { break }
      await snapshotRefreshRequested()
    }
    _ = await hourlyRefresh
  }

  private func runHourlySnapshotRefreshLoop() async {
    while !Task.isCancelled {
      do { try await clock.sleep(for: .seconds(60 * 60)) }
      catch { return }
      await refreshSnapshotIfStale(trigger: .hourly)
    }
  }

  func snapshotRefreshRequested() async {
    pendingSnapshotRefresh?.cancel()
    await refreshSnapshot(requestingPermission: false, trigger: .requested)
    pendingSnapshotRefresh = Task { @MainActor [weak self, clock] in
      do { try await clock.sleep(for: .seconds(5 * 60)) }
      catch { return }
      await self?.refreshSnapshot(requestingPermission: false, trigger: .requested)
    }
  }

  func refreshInbox() {
    do {
      let items = try playlistInbox.list()
      stagedPlaylists = items
      let creationLog: PlaylistCreationsReadResult
      do {
        creationLog = try playlistCreations.read()
        creationLogError = nil
      } catch {
        latestCreationEvents = [:]
        creationLogError = "Couldn't check for playlists created on other devices: \(error.localizedDescription)"
        return
      }
      let latest = PlaylistCreationsCodec.latestEvents(creationLog.events)
      latestCreationEvents = latest
      let localHost = ListeningStore.liveHostName()
      for item in items {
        guard let host = item.batchHost, let recordedAt = item.recordedAt,
          let event = latest[PlaylistCreationsCodec.batchKey(host: host, recordedAt: recordedAt)],
          event.kind == .created, event.writerHost != localHost else { continue }
        do {
          _ = try playlistInbox.markProcessed(item.handoff)
          let eventKey = PlaylistCreationsCodec.batchKey(host: event.host, recordedAt: event.recordedAt)
          if !createdElsewhere.contains(where: {
            PlaylistCreationsCodec.batchKey(host: $0.host, recordedAt: $0.recordedAt) == eventKey
          }) { createdElsewhere.append(event) }
        } catch { operationError = "Couldn't file a playlist created on another device: \(error.localizedDescription)" }
      }
      stagedPlaylists = try playlistInbox.list()
    }
    catch { operationError = error.localizedDescription }
  }

  func creationStatusText(for item: StagedPlaylistSummary) -> String? {
    guard let host = item.batchHost, let recordedAt = item.recordedAt else { return nil }
    let key = PlaylistCreationsCodec.batchKey(host: host, recordedAt: recordedAt)
    guard let event = latestCreationEvents[key], event.kind == .needsReview else { return nil }
    if let error = event.error, event.skipped?.isEmpty != false { return "Needs you · \(error)" }
    let count = event.skipped?.count ?? 0
    return count == 1 ? "Needs you · 1 song needs you" : "Needs you · \(count) songs need you"
  }

  func openStagedPlaylist(_ summary: StagedPlaylistSummary) async {
    supersedeSearches()
    rows = []
    hasResolvedPaste = false
    openedStagedPlaylist = nil
    pastedText = ""
    do {
      pastedText = try playlistInbox.read(summary.handoff)
      openedStagedPlaylist = summary
      await resolve()
    } catch { operationError = error.localizedDescription }
  }

  /// Files the staged playlist under `Processed/` without creating it; nothing is deleted.
  func dismissStagedPlaylist(_ summary: StagedPlaylistSummary) {
    do {
      if let host = summary.batchHost, let recordedAt = summary.recordedAt {
        try playlistCreations.append(PlaylistCreationEvent(kind: .dismissed, host: host,
          recordedAt: recordedAt, playlist: summary.name, at: now, writerHost: ListeningStore.liveHostName()))
      }
      _ = try playlistInbox.markProcessed(summary.handoff)
      stagedPlaylists = try playlistInbox.list()
    } catch { operationError = error.localizedDescription }
  }

  /// The manual refresh. Unlike the launch refresh, it may show the Automation prompt.
  func refreshLibrarySnapshot() async {
    await refreshSnapshot(requestingPermission: true, trigger: .manual)
  }

  private func refreshSnapshotIfStale(trigger: SnapshotRefreshTrigger) async {
    do {
      let modifiedAt = try await snapshotStore.modifiedAt()
      guard modifiedAt == nil || now.timeIntervalSince(modifiedAt!) >= Self.snapshotStaleInterval else { return }
      await refreshSnapshot(requestingPermission: false, trigger: trigger)
    } catch {
      librarySnapshotError = error.localizedDescription
      Self.snapshotLogger.error("\(trigger.rawValue, privacy: .public) refresh check failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  private func refreshSnapshot(requestingPermission: Bool, trigger: SnapshotRefreshTrigger) async {
    guard !isRefreshingSnapshot else { return }
    let startedAt = ProcessInfo.processInfo.systemUptime
    isRefreshingSnapshot = true
    librarySnapshotError = nil
    defer { isRefreshingSnapshot = false }
    // Launch only checks, so opening the app never raises a permission dialog.
    let permission =
      requestingPermission
      ? await musicApp.requestAutomationPermission() : await musicApp.automationPermission()
    guard permission == .authorized else {
      librarySnapshotError =
        permission == .notDetermined && !requestingPermission
        ? "Click Refresh Library Snapshot to allow Vinyl Fever to read your Music library."
        : permission.displayMessage
      Self.logSnapshotFailure(trigger, startedAt: startedAt, message: librarySnapshotError ?? "Music permission is unavailable.")
      return
    }
    do {
      let snapshot = try await musicApp.readLibrarySnapshot()
      do {
        let previousSnapshot = try await snapshotStore.read()
        let change = SnapshotCurationDiff.diff(previous: previousSnapshot, current: snapshot, observedAt: now)
        if !change.isEmpty {
          let folder = listeningStore.listeningFolder().deletingLastPathComponent()
            .appending(path: "Taste Intelligence/curation", directoryHint: .isDirectory)
          try await tasteCuration.append(change, listeningStore.hostName(), folder)
        }
      } catch {
        librarySnapshotError = "Library refreshed, but curation changes could not be recorded: \(error.localizedDescription)"
      }
      do {
        try await ArtistAliasExporter.export(database: database, store: snapshotStore)
      } catch {
        librarySnapshotError = "Library refreshed, but artist aliases could not be exported: \(error.localizedDescription)"
      }
      do {
        let aliases = try await database.read { db in
          ArtistAlias.acceptedMap(try ArtistAlias.all.fetchAll(db))
        }
        let roles = try await playlistRoles.read() ?? PlaylistRoles(updatedAt: snapshot.generatedAt, playlists: [])
        let document = ArtistPlaysExport.make(
          snapshot: snapshot, aliases: aliases, roles: roles, generatedAt: snapshot.generatedAt)
        try await artistPlaysExportStore.write(document)
      } catch {
        librarySnapshotError = "Library refreshed, but the artist file could not be written: \(error.localizedDescription)"
      }
      try await snapshotStore.write(snapshot)
      librarySnapshot = snapshot
      let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
      Self.snapshotLogger.info("\(trigger.rawValue, privacy: .public) refresh succeeded: \(snapshot.tracks.count) tracks in \(elapsed, format: .fixed(precision: 1)) seconds")
    } catch {
      librarySnapshotError = error.localizedDescription
      Self.logSnapshotFailure(trigger, startedAt: startedAt, message: error.localizedDescription)
    }
  }

  private static func logSnapshotFailure(_ trigger: SnapshotRefreshTrigger, startedAt: TimeInterval, message: String) {
    let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
    snapshotLogger.error("\(trigger.rawValue, privacy: .public) refresh failed after \(elapsed, format: .fixed(precision: 1)) seconds: \(message, privacy: .public)")
  }

  func removeHeavilyPlayedRows() {
    let indexes = visibleRows.compactMap { row -> Int? in
      guard case .matched(let candidate, _) = row.status,
        case .inLibrary(let plays, _, _, _) = annotation(for: row.request, candidate: candidate),
        plays >= LibrarySnapshot.heavilyPlayedThreshold
      else { return nil }
      return row.request.index
    }
    removedTrackIndexes.formUnion(indexes)
    reconcileDuplicates()
  }

  private var failedSearchTrackIndexes: [Int] {
    visibleRows.compactMap { row in
      switch row.status {
      case .notFound(error: .some): row.request.index
      case .uploadNotFound(_, isFailure: true): row.request.index
      default: nil
      }
    }
  }

  /// Every search and retry still running belongs to the playlist that was open before.
  private func supersedeSearches() {
    resolutionToken = UUID()
    isResolving = false
    isRetryingSearches = false
  }

  func resolve() async {
    supersedeSearches()
    let token = resolutionToken
    decodeError = nil
    operationError = nil
    gate = nil
    let decoded: PlaylistDecodeResult
    do {
      decoded = try PlaylistContract.decode(pastedText)
    } catch {
      decodeError = error.localizedDescription
      return
    }
    rows = []
    hasResolvedPaste = false
    isResolving = true
    defer { if resolutionToken == token { isResolving = false } }
    let gateResult = await checkGates()
    guard resolutionToken == token else { return }
    gate = gateResult
    guard gateResult == nil else { return }
    playlistName = decoded.request.name
    playlistDescription = decoded.request.description ?? ""
    droppedTracks = decoded.droppedTracks
    markerWarning = decoded.warning
    removedTrackIndexes = []
    appendedTrackIndexes = []
    createdTrackIndexes = []
    libraryAlbumHints = [:]
    snapshotPickerTrackIndexes = []
    resolvingTrackIndexes = []
    rowResolutionTokens = [:]
    searchTerms = Dictionary(
      uniqueKeysWithValues: decoded.request.tracks.map {
        ($0.index, "\($0.artist) \($0.title)")
      })
    refreshArtistAliases()
    await libraryIndexTask?.value
    guard resolutionToken == token else { return }
    let libraryRequests = decoded.request.tracks.filter {
      libraryIndex?.shouldUseLibraryRoute($0) == true
    }
    let libraryIndexes = Set(libraryRequests.map(\.index))
    libraryAlbumHints = Dictionary(uniqueKeysWithValues: libraryRequests.compactMap { request in
      guard let album = request.album, !album.isEmpty else { return nil }
      return (request.index, album)
    })
    let catalogRequest = PlaylistRequest(
      name: decoded.request.name, description: decoded.request.description,
      tracks: decoded.request.tracks.filter { !libraryIndexes.contains($0.index) })
    let catalogRows: [ResolvedPlaylistRow]
    if catalogRequest.tracks.isEmpty {
      catalogRows = []
    } else {
      catalogRows = await resolver.resolve(catalogRequest, libraryIndex?.artistIdentity ?? .empty)
      guard resolutionToken == token else { return }
    }
    let catalogRowsByIndex = Dictionary(
      uniqueKeysWithValues: catalogRows.map { ($0.request.index, $0) })
    rows = decoded.request.tracks.map { request in
      catalogRowsByIndex[request.index]
        ?? ResolvedPlaylistRow(request: request, status: .notFound(error: nil))
    }
    for index in rows.indices {
      let request = rows[index].request
      if libraryIndexes.contains(request.index) {
        let status = await resolveLibrary(request)
        guard resolutionToken == token else { return }
        rows[index].status = status
      } else if case .notFound = rows[index].status {
        let uploads = libraryIndex?.uploadedCandidates(request) ?? []
        if !uploads.isEmpty {
          snapshotPickerTrackIndexes.insert(request.index)
          rows[index].status = .ambiguous(uploads.map { ScoredCandidate(candidate: $0, score: 1) })
        }
      }
    }
    reconcileDuplicates()
    hasResolvedPaste = true
  }

  func reSearch(trackIndex: Int) async {
    guard !isCreating else { return }
    let token = resolutionToken
    let gateResult = await checkGates()
    guard resolutionToken == token else { return }
    gate = gateResult
    guard gateResult == nil else { return }
    guard !isCreating else { return }
    operationError = nil
    await search(trackIndex: trackIndex)
  }

  /// Searches again, one row at a time, for every row whose search failed (for example, because
  /// Apple Music rate-limited the bulk resolve).
  func retryFailedSearches() async {
    guard !isCreating, !isRetryingSearches else { return }
    isRetryingSearches = true
    let token = resolutionToken
    defer { if resolutionToken == token { isRetryingSearches = false } }
    let gateResult = await checkGates()
    guard resolutionToken == token else { return }
    gate = gateResult
    guard gateResult == nil else { return }
    operationError = nil
    for trackIndex in failedSearchTrackIndexes {
      guard resolutionToken == token, !isCreating else { return }
      await search(trackIndex: trackIndex)
    }
  }

  func selectCandidate(_ candidate: CatalogSongCandidate, for trackIndex: Int) async {
    guard !isCreating, !resolvingTrackIndexes.contains(trackIndex) else { return }
    guard let rowIndex = rows.firstIndex(where: { $0.request.index == trackIndex }) else { return }
    if candidate.source == .libraryUpload, snapshotPickerTrackIndexes.contains(trackIndex) {
      let request = rows[rowIndex].request
      let token = UUID()
      rowResolutionTokens[trackIndex] = token
      resolvingTrackIndexes.insert(trackIndex)
      if let album = candidate.albumTitle, !album.isEmpty {
        libraryAlbumHints[trackIndex] = album
      }
      let status = await resolveLibrary(request, albumHint: libraryAlbumHints[trackIndex])
      defer {
        if rowResolutionTokens[trackIndex] == token {
          rowResolutionTokens.removeValue(forKey: trackIndex)
          resolvingTrackIndexes.remove(trackIndex)
        }
      }
      guard rowResolutionTokens[trackIndex] == token,
        !removedTrackIndexes.contains(trackIndex),
        let currentRowIndex = rows.firstIndex(where: { $0.request.index == trackIndex })
      else { return }
      rows[currentRowIndex].status = status
      snapshotPickerTrackIndexes.remove(trackIndex)
    } else {
      rows[rowIndex].status = .matched(
        candidate, score: CatalogMatchScorer.score(
          rows[rowIndex].request, candidate, identity: libraryIndex?.artistIdentity ?? .empty))
      snapshotPickerTrackIndexes.remove(trackIndex)
      libraryAlbumHints.removeValue(forKey: trackIndex)
    }
    reconcileDuplicates()
  }

  func reopen(trackIndex: Int) {
    guard !isCreating, !createdTrackIndexes.contains(trackIndex),
      !appendedTrackIndexes.contains(trackIndex),
      let rowIndex = rows.firstIndex(where: { $0.request.index == trackIndex }),
      case .matched = rows[rowIndex].status
    else { return }
    rows[rowIndex].status = .notFound(error: nil)
    libraryAlbumHints.removeValue(forKey: trackIndex)
    snapshotPickerTrackIndexes.remove(trackIndex)
    reconcileDuplicates()
  }

  func canReopenMatch(trackIndex: Int) -> Bool {
    guard !createdTrackIndexes.contains(trackIndex),
      !appendedTrackIndexes.contains(trackIndex),
      !removedTrackIndexes.contains(trackIndex),
      let row = rows.first(where: { $0.request.index == trackIndex })
    else { return false }
    if case .matched = row.status { return true }
    return false
  }

  func remove(trackIndex: Int) {
    guard !isCreating else { return }
    removedTrackIndexes.insert(trackIndex)
    rowResolutionTokens.removeValue(forKey: trackIndex)
    resolvingTrackIndexes.remove(trackIndex)
    libraryAlbumHints.removeValue(forKey: trackIndex)
    snapshotPickerTrackIndexes.remove(trackIndex)
    reconcileDuplicates()
  }

  func isResolvingCandidate(trackIndex: Int) -> Bool {
    resolvingTrackIndexes.contains(trackIndex)
  }

  func createPlaylist() async {
    guard canCreate else { return }
    isCreating = true
    operationError = nil
    createdStatus = nil
    defer { isCreating = false }
    if let batch = openedStagedPlaylist, let host = batch.batchHost, let recordedAt = batch.recordedAt {
      do {
        let latest = PlaylistCreationsCodec.latestEvents(try playlistCreations.read().events)
        if let event = latest[PlaylistCreationsCodec.batchKey(host: host, recordedAt: recordedAt)],
          event.kind == .created {
          operationError = "Already created on \(event.writerName)."
          return
        }
      } catch {
        operationError = "Couldn't check whether this playlist was already created: \(error.localizedDescription)"
        return
      }
    }
    let matched = visibleRows.compactMap { row -> PlaylistSongReference? in
      if case .matched(let candidate, _) = row.status {
        PlaylistSongReference(id: candidate.id, source: candidate.source)
      } else {
        nil
      }
    }
    let rowsBeforeCreate = visibleRows
    var partialCreate = false
    var unaddedSongIDs: Set<String> = []
    do {
      let trackIndexes = Set(
        rowsBeforeCreate.compactMap { row in
          if case .matched = row.status { row.request.index } else { nil }
        })
      let playlist: CreatedPlaylistRef
      do {
        playlist = try await appleMusic.createLibraryPlaylist(
          playlistName.trimmingCharacters(in: .whitespacesAndNewlines),
          playlistDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil : playlistDescription.trimmingCharacters(in: .whitespacesAndNewlines),
          matched
        )
      } catch let error as CreatedPlaylistPartialError {
        playlist = error.createdPlaylist
        partialCreate = true
        unaddedSongIDs = Set(error.unaddedSongs.map(\.id))
      }
      createdTrackIndexes = partialCreate
        ? Set(rowsBeforeCreate.compactMap { row -> Int? in
          guard case let .matched(candidate, _) = row.status, !unaddedSongIDs.contains(candidate.id) else { return nil }
          return row.request.index
        })
        : trackIndexes
      createdPlaylist = playlist
      if let openedStagedPlaylist {
        if let host = openedStagedPlaylist.batchHost, let recordedAt = openedStagedPlaylist.recordedAt {
          let skipped = rows.compactMap { row -> PlaylistCreationSkippedSong? in
            guard !createdTrackIndexes.contains(row.request.index) else { return nil }
            let reason: String
            switch row.status {
            case .notFound, .uploadNotFound: reason = "not-found"
            case .duplicate: reason = "duplicate"
            case let .matched(candidate, _) where partialCreate && unaddedSongIDs.contains(candidate.id): reason = "not-found"
            default: reason = "skipped"
            }
            return PlaylistCreationSkippedSong(title: row.request.title, artist: row.request.artist, reason: reason)
          }
          do {
            try playlistCreations.append(PlaylistCreationEvent(kind: .created, host: host,
              recordedAt: recordedAt, playlist: openedStagedPlaylist.name, at: now,
              writerHost: ListeningStore.liveHostName(), musicID: playlist.id,
              songs: playlist.trackCount, skipped: skipped))
          } catch {
            operationError = "Playlist created, but its creation record couldn't be saved: \(error.localizedDescription)"
          }
        }
        do {
          _ = try playlistInbox.markProcessed(openedStagedPlaylist.handoff)
        } catch {
          self.openedStagedPlaylist = nil
          operationError = "Playlist created, but the inbox item couldn't be moved to Processed: \(error.localizedDescription)"
        }
        if self.openedStagedPlaylist != nil {
          self.openedStagedPlaylist = nil
          do {
            stagedPlaylists = try playlistInbox.list()
          } catch {
            operationError = "Playlist created and the inbox item moved to Processed, but the inbox list couldn't be refreshed: \(error.localizedDescription)"
          }
        }
        do {
          var roles = try await playlistRoles.read() ?? PlaylistRoles(updatedAt: now, playlists: [])
          roles.playlists.append(PlaylistRoleEntry(
            persistentID: playlist.id, name: playlist.name, role: .vinylFever, pendingSince: now
          ))
          roles.updatedAt = now
          try await playlistRoles.write(roles)
          createdStatus = partialCreate
            ? "Created and labeled `vinyl-fever`, but \(max(0, matched.count - playlist.trackCount)) songs didn't make it."
            : "Created and labeled `vinyl-fever`."
        } catch {
          let reason = error.localizedDescription.hasSuffix(".")
            ? String(error.localizedDescription.dropLast()) : error.localizedDescription
          createdStatus = partialCreate
            ? "Playlist created with \(playlist.trackCount) songs, but \(max(0, matched.count - playlist.trackCount)) didn't make it. Its role couldn't be saved: \(reason). It will be labeled when it syncs."
            : "Playlist created, but its role couldn't be saved: \(reason). It will be labeled when it syncs."
        }
      } else {
        createdStatus = partialCreate
          ? "Created “\(playlist.name)” with \(playlist.trackCount) of \(matched.count) songs."
          : "Created “\(playlist.name)” with \(playlist.trackCount) songs. It will appear in Music after iCloud sync."
      }
    } catch {
      operationError = error.localizedDescription
    }
  }

  func addToCreatedPlaylist(trackIndex: Int) async {
    guard canAddToCreatedPlaylist(trackIndex: trackIndex),
      let createdPlaylist,
      let row = rows.first(where: { $0.request.index == trackIndex }),
      case .matched(let candidate, _) = row.status
    else { return }
    addingTrackIndexes.insert(trackIndex)
    defer { addingTrackIndexes.remove(trackIndex) }
    operationError = nil
    do {
      try await appleMusic.appendToLibraryPlaylist(
        createdPlaylist.id,
        [PlaylistSongReference(id: candidate.id, source: candidate.source)])
      guard let currentPlaylist = self.createdPlaylist, currentPlaylist.id == createdPlaylist.id
      else { return }
      appendedTrackIndexes.insert(trackIndex)
      self.createdPlaylist = CreatedPlaylistRef(
        id: currentPlaylist.id,
        name: currentPlaylist.name,
        trackCount: currentPlaylist.trackCount + 1
      )
    } catch {
      operationError = error.localizedDescription
    }
    reconcileDuplicates()
  }

  func canAddToCreatedPlaylist(trackIndex: Int) -> Bool {
    guard createdPlaylist != nil,
      !createdTrackIndexes.contains(trackIndex),
      !appendedTrackIndexes.contains(trackIndex),
      !removedTrackIndexes.contains(trackIndex),
      !addingTrackIndexes.contains(trackIndex),
      let row = rows.first(where: { $0.request.index == trackIndex })
    else { return false }
    if case .matched = row.status { return true }
    return false
  }

  func startOver() {
    guard !isCreating, !isAppending else { return }
    supersedeSearches()
    pastedText = ""
    openedStagedPlaylist = nil
    playlistName = ""
    playlistDescription = ""
    rows = []
    droppedTracks = []
    markerWarning = nil
    decodeError = nil
    operationError = nil
    gate = nil
    createdPlaylist = nil
    hasResolvedPaste = false
    searchTerms = [:]
    removedTrackIndexes = []
    appendedTrackIndexes = []
    createdTrackIndexes = []
    addingTrackIndexes = []
    resolvingTrackIndexes = []
    libraryAlbumHints = [:]
    snapshotPickerTrackIndexes = []
    rowResolutionTokens = [:]
  }

  private func search(trackIndex: Int) async {
    guard let request = rows.first(where: { $0.request.index == trackIndex })?.request else {
      return
    }
    guard !resolvingTrackIndexes.contains(trackIndex) else { return }
    let token = UUID()
    rowResolutionTokens[trackIndex] = token
    resolvingTrackIndexes.insert(trackIndex)
    defer {
      if rowResolutionTokens[trackIndex] == token {
        rowResolutionTokens.removeValue(forKey: trackIndex)
        resolvingTrackIndexes.remove(trackIndex)
      }
    }
    let status: ResolvedPlaylistRow.Status
    if let albumHint = libraryAlbumHints[trackIndex] {
      status = await resolveLibrary(request, albumHint: albumHint)
    } else {
      let term = (searchTerms[trackIndex] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !term.isEmpty else { return }
      let client = appleMusic
      do {
        let candidates = try await CatalogMatchResolver.search(term, clock: clock) {
          try await client.searchSongs($0, CatalogMatchResolver.searchResultLimit)
        }
        status =
          switch CatalogMatchScorer.score(
            request, candidates: candidates, identity: libraryIndex?.artistIdentity ?? .empty) {
          case .matched(let candidate, let score): .matched(candidate, score: score)
          case .ambiguous(let candidates): .ambiguous(candidates)
          case .notFound: .notFound(error: nil)
          }
      } catch {
        status = .notFound(error: error.localizedDescription)
      }
    }
    guard rowResolutionTokens[trackIndex] == token,
      !removedTrackIndexes.contains(trackIndex),
      let rowIndex = rows.firstIndex(where: { $0.request.index == trackIndex })
    else { return }
    rows[rowIndex].status = status
    reconcileDuplicates()
  }

  private func resolveLibrary(
    _ request: TrackRequest, albumHint: String? = nil
  ) async -> ResolvedPlaylistRow.Status {
    let client = appleMusic
    let result = await LibraryUploadMatcher.match(
      request, albumHint: albumHint, identity: libraryIndex?.artistIdentity ?? .empty, clock: clock,
      searchAlbums: { try await client.searchLibraryAlbums($0) },
      albumTracks: { try await client.libraryAlbumTracks($0) },
      searchSongs: { try await client.searchLibrarySongs($0, $1) }
    )
    let status: ResolvedPlaylistRow.Status = switch result {
    case let .matched(candidate): .matched(candidate, score: 1)
    case let .ambiguous(candidates):
      .ambiguous(candidates.map { ScoredCandidate(candidate: $0, score: 1) })
    case let .notFound(reason): .uploadNotFound(reason: reason, isFailure: false)
    case let .failed(reason): .uploadNotFound(reason: reason, isFailure: true)
    }
    return status
  }

  private func checkGates() async -> PlaylistGate? {
    let status = await appleMusic.authorizationStatus()
    let authorized = status == .authorized ? status : await appleMusic.requestAuthorization()
    guard authorized == .authorized else { return .notAuthorized }
    do {
      let subscription = try await appleMusic.subscriptionStatus()
      guard subscription.canPlayCatalogContent else { return .noSubscription }
      guard subscription.hasCloudLibraryEnabled else { return .cloudLibraryOff }
      return nil
    } catch { return .checkFailed(error.localizedDescription) }
  }

  private func reconcileDuplicates() {
    var firstRowByCatalogID: [String: Int] = [:]
    let persistedTrackIndexes = createdTrackIndexes.union(appendedTrackIndexes)

    for rowIndex in rows.indices {
      let row = rows[rowIndex]
      guard persistedTrackIndexes.contains(row.request.index) else { continue }
      let candidate: CatalogSongCandidate
      switch row.status {
      case .matched(let value, _), .duplicate(let value, _):
        candidate = value
      case .ambiguous, .notFound, .uploadNotFound:
        continue
      }
      let key = "\(candidate.source.rawValue)|\(candidate.id)"
      if firstRowByCatalogID[key] == nil {
        firstRowByCatalogID[key] = row.request.index
      }
      rows[rowIndex].status = .matched(
        candidate,
        score: CatalogMatchScorer.score(
          row.request, candidate, identity: libraryIndex?.artistIdentity ?? .empty)
      )
    }

    for rowIndex in rows.indices {
      let row = rows[rowIndex]
      guard !removedTrackIndexes.contains(row.request.index),
        !persistedTrackIndexes.contains(row.request.index)
      else { continue }
      let candidate: CatalogSongCandidate
      switch row.status {
      case .matched(let value, _), .duplicate(let value, _):
        candidate = value
      case .ambiguous, .notFound, .uploadNotFound:
        continue
      }
      let key = "\(candidate.source.rawValue)|\(candidate.id)"
      if let firstTrackIndex = firstRowByCatalogID[key] {
        rows[rowIndex].status = .duplicate(candidate, ofTrackIndex: firstTrackIndex)
      } else {
        firstRowByCatalogID[key] = row.request.index
        rows[rowIndex].status = .matched(
          candidate,
          score: CatalogMatchScorer.score(
            row.request, candidate, identity: libraryIndex?.artistIdentity ?? .empty)
        )
      }
    }
  }
}

private enum SnapshotRefreshTrigger: String {
  case launch, hourly, requested, manual
}

enum PlaylistGate: Equatable {
  case notAuthorized
  case noSubscription
  case cloudLibraryOff
  case checkFailed(String)

  var message: String {
    switch self {
    case .notAuthorized:
      "Vinyl Fever needs Apple Music access. Allow it in System Settings → Privacy & Security → Media & Apple Music, then try again."
    case .noSubscription:
      "An Apple Music subscription is required to search the catalog and create this playlist."
    case .cloudLibraryOff:
      "Turn on Sync Library in Music → Settings → General so the playlist can be added to your library."
    case .checkFailed(let message):
      "Could not check Apple Music access: \(message)"
    }
  }
}
