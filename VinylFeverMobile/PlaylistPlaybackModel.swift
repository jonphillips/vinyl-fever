import Dependencies
import MusicKit
import Observation
import OSLog
import VinylFeverNotes

@MainActor
@Observable
final class PlaylistPlaybackModel {
  private(set) var isAuthorized = false
  private(set) var resolvedSongs: [String: Song] = [:]
  private(set) var notFoundSongIDs: Set<String> = []
  private(set) var resolvingSongIDs: Set<String> = []
  private(set) var isPreparingPlayback = false
  private(set) var errorMessage: String?
  private(set) var matchedPlaylist: Playlist?
  private(set) var nowPlayingSongID: String?

  @ObservationIgnored
  @Dependency(\.playlistMusicClient) private var client
  @ObservationIgnored
  @Dependency(\.continuousClock) private var clock
  @ObservationIgnored @Dependency(\.mobileCacheDatabase) private var cacheDatabase
  @ObservationIgnored @Dependency(\.networkPathClient) private var network

  private var activeRoute: PlaylistShelfSelection?
  private var activeDJPreferenceKey: DJPreferenceKey = .catchup
  private var songs: [PlaylistShelfSong] = []
  private var catchupUnplayedIDs: Set<String>?
  private var didLookUpStagedPlaylist = false
  private var stagedPlaylistLookupTask: Task<Playlist?, Never>?
  private var stagedPlaylistLookupRoute: PlaylistShelfSelection?
  private var resolutionTasks: [String: Task<Song?, Never>] = [:]
  private var catchupResolutionTask: Task<Void, Never>?
  private var catchupFillTask: Task<Void, Never>?

  static let resolveAheadCount = 8
  // Decision 2: an afternoon of listening is under 100 songs; the device gate will confirm the cap.
  static let catchupQueueLimit = 100
  // The 15-second limit is the brief's visible failure point, not a cancellation of MusicKit work.
  private static let playbackTimeout: Duration = .seconds(15)
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever.mobile",
    category: "playback")
  private var playbackAttemptID: UUID?

  func prepare(_ playlist: PlaylistShelfPlaylist) async {
    let wasAuthorized = isAuthorized
    isAuthorized = client.isAuthorized()
    let route = PlaylistShelfSelection.playlist(playlist.id)
    activeDJPreferenceKey = DJPreferenceKey(playlist: playlist)
    guard activeRoute != route else {
      if !wasAuthorized && isAuthorized {
        beginStagedPlaylistLookup(for: playlist)
      }
      return
    }
    activeRoute = route
    songs = playlist.songs
    matchedPlaylist = nil
    didLookUpStagedPlaylist = false
    stagedPlaylistLookupTask = nil
    stagedPlaylistLookupRoute = nil
    errorMessage = nil
    guard isAuthorized, network.isOnline() else { return }
    beginStagedPlaylistLookup(for: playlist)
  }

  func prepareCatchup(_ catchupSongs: [PlaylistCatchupSong], unplayedIDs: Set<String>? = nil) async {
    isAuthorized = client.isAuthorized()
    let route = PlaylistShelfSelection.catchup
    activeDJPreferenceKey = .catchup
    catchupUnplayedIDs = unplayedIDs
    guard activeRoute != route || songs.map(\.id) != catchupSongs.map(\.id) else {
      // Also after reconnecting: rows that appeared offline resolved nothing. Resolved songs are skipped.
      if isAuthorized {
        await resolveCatchupSongs(Array(songs.prefix(Self.catchupQueueLimit).map(\.id)))
      }
      return
    }
    activeRoute = route
    songs = catchupSongs.map(PlaylistShelfSong.init(catchup:))
    matchedPlaylist = nil
    didLookUpStagedPlaylist = true
    stagedPlaylistLookupTask = nil
    stagedPlaylistLookupRoute = nil
    errorMessage = nil
    guard isAuthorized, network.isOnline() else { return }
    await resolveCatchupSongs(Array(songs.prefix(Self.catchupQueueLimit).map(\.id)))
  }

  func refreshMatchedPlaylist(_ playlist: PlaylistShelfPlaylist) async {
    activeRoute = nil
    await prepare(playlist)
    await waitForStagedPlaylistLookup()
  }

  private func beginStagedPlaylistLookup(for playlist: PlaylistShelfPlaylist) {
    guard !didLookUpStagedPlaylist, network.isOnline() else { return }
    didLookUpStagedPlaylist = true
    guard let name = playlist.batch.playlist?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
      return
    }
    stagedPlaylistLookupTask = Task { @MainActor in
      do {
        let matches = try await client.playlists().filter { $0.name == name }
        guard matches.count == 1, let match = matches.first else { return nil }
        return try await client.playlistDetails(match)
      } catch {
        return nil
      }
    }
    stagedPlaylistLookupRoute = .playlist(playlist.id)
  }

  private func waitForStagedPlaylistLookup() async {
    guard let stagedPlaylistLookupTask else { return }
    let lookupRoute = stagedPlaylistLookupRoute
    let result = await stagedPlaylistLookupTask.value
    guard activeRoute == lookupRoute else { return }
    matchedPlaylist = result
    self.stagedPlaylistLookupTask = nil
    stagedPlaylistLookupRoute = nil
  }

  func resolveSongs(through index: Int) async {
    guard isAuthorized, network.isOnline(), !songs.isEmpty, index >= 0 else { return }
    if activeRoute == .catchup {
      let startIndex = index / Self.catchupQueueLimit * Self.catchupQueueLimit
      let endIndex = min(startIndex + Self.catchupQueueLimit, songs.count)
      let ids = songs[startIndex..<endIndex].map(\.id)
      await resolveCatchupSongs(ids)
      return
    }
    await waitForStagedPlaylistLookup()
    for song in songs.prefix(index + 1) {
      _ = await resolveSong(song.id)
    }
  }

  private func resolveSong(_ songID: String) async -> Song? {
    guard let reference = songs.first(where: { $0.id == songID }) else { return nil }
    if let resolved = resolvedSongs[songID] { return resolved }
    if notFoundSongIDs.contains(songID) { return nil }
    if activeRoute == .catchup {
      await resolveCatchupSongs([songID])
      return resolvedSongs[songID]
    }
    if let task = resolutionTasks[songID] { return await task.value }

    resolvingSongIDs.insert(songID)
    let task = Task { @MainActor in await resolve(reference) }
    resolutionTasks[songID] = task
    let result = await task.value
    resolutionTasks[songID] = nil
    resolvingSongIDs.remove(songID)
    if let result {
      resolvedSongs[songID] = result
    } else {
      notFoundSongIDs.insert(songID)
    }
    return result
  }

  private func resolveRemainingSongsConcurrently() async {
    let remaining = songs.filter { resolvedSongs[$0.id] == nil && !notFoundSongIDs.contains($0.id) }
    await withTaskGroup(of: Void.self) { group in
      var nextIndex = 0
      for _ in 0..<min(4, remaining.count) {
        let songID = remaining[nextIndex].id
        nextIndex += 1
        group.addTask { _ = await self.resolveSong(songID) }
      }
      while await group.next() != nil, nextIndex < remaining.count {
        let songID = remaining[nextIndex].id
        nextIndex += 1
        group.addTask { _ = await self.resolveSong(songID) }
      }
    }
  }

  func play(_ songID: String, defaultDJEnabled: Bool) async {
    guard songs.contains(where: { $0.id == songID }) else {
      errorMessage = "That song is no longer in this playlist. Refresh and try again."
      return
    }
    guard network.isOnline() else {
      errorMessage = Self.offlinePlaybackMessage
      return
    }
    catchupFillTask?.cancel()
    catchupFillTask = nil
    await waitForStagedPlaylistLookup()
    isPreparingPlayback = true
    let attemptID = UUID()
    playbackAttemptID = attemptID
    defer {
      if playbackAttemptID == attemptID {
        isPreparingPlayback = false
        playbackAttemptID = nil
      }
    }
    if activeRoute == .catchup {
      // A run started from an unplayed song stays among the unplayed songs, so the played
      // section isn't queued behind them. A played row plays on through the played section.
      let queueSource = catchupUnplayedIDs.flatMap { unplayed in
        unplayed.contains(songID) ? songs.filter { unplayed.contains($0.id) } : nil
      } ?? songs
      let queueIDs = PlaylistCatchup.queueIDs(queueSource.map(\.id), startingAt: songID,
        limit: Self.catchupQueueLimit)
      let resolveStart = ContinuousClock.now
      await resolveCatchupSongs(queueIDs)
      Self.logger.info(
        "Catchup resolve count=\(queueIDs.count) elapsed=\(ContinuousClock.now - resolveStart, privacy: .public)"
      )
      guard network.isOnline() else {
        errorMessage = Self.offlinePlaybackMessage
        return
      }
      let playable = queueIDs.compactMap { id -> Song? in
        guard let song = resolvedSongs[id], song.playParameters != nil else {
          if resolvedSongs[id] != nil { notFoundSongIDs.insert(id) }
          return nil
        }
        return song
      }
      guard !playable.isEmpty else {
        errorMessage = "None of these songs are playable in Apple Music."
        return
      }
      errorMessage = nil
      var timeout: Task<Void, Never>?
      defer { timeout?.cancel() }
      timeout = Task { @MainActor in
        do { try await clock.sleep(for: Self.playbackTimeout) } catch { return }
        guard playbackAttemptID == attemptID else { return }
        errorMessage = "Music didn't start. Try again, or open Music."
        isPreparingPlayback = false
        Self.logger.error("Catchup playback timed out after \(Self.playbackTimeout, privacy: .public)")
      }
      let queueStart = ContinuousClock.now
      let playbackRoute = resolvedPlaybackRoute(defaultDJEnabled: defaultDJEnabled)
      if playbackRoute == .vinylFever {
        let startingSong = playable[0]
        do {
          try await client.playSongs(playable, startingSong, playbackRoute,
            djScript(defaultDJEnabled: defaultDJEnabled))
          guard playbackAttemptID == attemptID else { return }
          if let cacheDatabase {
            try ShelfCache.replaceCatchupRun(playable.map {
              CatchupRunSong(id: $0.id.rawValue, title: $0.title, artist: $0.artistName)
            }, to: cacheDatabase)
          }
          errorMessage = nil
        } catch {
          errorMessage = network.isOnline() ? error.localizedDescription : Self.offlinePlaybackMessage
        }
        Self.logger.info(
          "DJ Catchup start catalogID=\(startingSong.id.rawValue, privacy: .public) elapsed=\(ContinuousClock.now - queueStart, privacy: .public)"
        )
        return
      }
      switch await CatchupPlayer(client: client).start(playable) {
      case let .started(startingSong, skipped, remaining):
        Self.logger.info(
          "Catchup start catalogID=\(startingSong.id.rawValue, privacy: .public) elapsed=\(ContinuousClock.now - queueStart, privacy: .public)"
        )
        // A start that returns after a newer play began (the timeout re-enables the buttons) must
        // not fill Up Next behind the newer song or replace its fill task.
        guard playbackAttemptID == attemptID else { return }
        do {
          if let cacheDatabase {
            try ShelfCache.replaceCatchupRun(([startingSong] + remaining).map {
              CatchupRunSong(id: $0.id.rawValue, title: $0.title, artist: $0.artistName)
            }, to: cacheDatabase)
          }
        } catch {
          Self.logger.error("Couldn't save Catchup run: \(error.localizedDescription, privacy: .public)")
        }
        if skipped.count == 1, let skippedSong = skipped.first {
          errorMessage = "Skipped \(skippedSong.title): Music couldn't play it."
        } else if !skipped.isEmpty {
          errorMessage = "Skipped \(skipped.count) songs Music couldn't play."
        } else {
          errorMessage = nil
        }
        let player = CatchupPlayer(client: client)
        catchupFillTask = Task { @MainActor in _ = await player.fill(remaining) }
      case let .failed(message):
        Self.logger.error("Catchup playback failed: \(message, privacy: .public)")
        if playbackAttemptID == attemptID {
          errorMessage = network.isOnline() ? message : Self.offlinePlaybackMessage
        }
      }
      return
    }
    guard let startingSong = await resolveSong(songID) else {
      errorMessage = network.isOnline() ? "That song couldn't be found in Apple Music." : Self.offlinePlaybackMessage
      return
    }
    do {
      if let matchedPlaylist {
        let target = songs.first { $0.id == songID }
        let entry = matchedPlaylist.entries?.first(where: { entry in
          guard let target else { return false }
          return MusicFeedback.matches(
            FeedbackSong(title: entry.title, artist: entry.artistName),
            FeedbackSong(title: target.title, artist: target.artist)
          )
        })
        if let entry {
          let route = resolvedPlaybackRoute(defaultDJEnabled: defaultDJEnabled)
          try await client.playPlaylist(matchedPlaylist, entry, route,
            djScript(defaultDJEnabled: defaultDJEnabled))
          errorMessage = nil
          return
        }
      }

      await resolveRemainingSongsConcurrently()
      let orderedSongs = songs.compactMap { resolvedSongs[$0.id] }
      guard orderedSongs.contains(where: { $0.id == startingSong.id }) else {
        errorMessage = "That song couldn't be added to the queue."
        return
      }
      let route = resolvedPlaybackRoute(defaultDJEnabled: defaultDJEnabled)
      try await client.playSongs(orderedSongs, startingSong, route,
        djScript(defaultDJEnabled: defaultDJEnabled))
      errorMessage = nil
    } catch {
      errorMessage = network.isOnline() ? error.localizedDescription : Self.offlinePlaybackMessage
    }
  }

  func playAllCatchup(defaultDJEnabled: Bool) async {
    guard activeRoute == .catchup else {
      errorMessage = "Playlist Catchup isn't ready yet."
      return
    }
    let unplayed = songs.filter { catchupUnplayedIDs?.contains($0.id) ?? true }
    let ids = Array(unplayed.prefix(Self.catchupQueueLimit).map(\.id))
    guard !ids.isEmpty else {
      errorMessage = "There are no songs in Playlist Catchup."
      return
    }
    guard isAuthorized else {
      errorMessage = "Allow Apple Music in Vinyl Fever first."
      return
    }
    guard network.isOnline() else {
      errorMessage = Self.offlinePlaybackMessage
      return
    }
    isPreparingPlayback = true
    defer { if playbackAttemptID == nil { isPreparingPlayback = false } }
    await resolveCatchupSongs(ids)
    guard network.isOnline() else {
      errorMessage = Self.offlinePlaybackMessage
      return
    }
    guard let firstPlayableID = ids.first(where: { resolvedSongs[$0]?.playParameters != nil }) else {
      errorMessage = "None of these songs are playable in Apple Music."
      return
    }
    await play(firstPlayableID, defaultDJEnabled: defaultDJEnabled)
  }

  func playLike(_ like: RecommendationLike, afterCurrent: Bool) async {
    guard isAuthorized, network.isOnline() else { return }
    let reference = PlaylistShelfSong(
      id: "like|\(like.title)|\(like.artist)", title: like.title, artist: like.artist,
      album: nil, year: nil, familiarity: "", why: nil, like: []
    )
    guard let song = await resolve(reference, includeStagedPlaylist: false) else {
      errorMessage = "Not in Apple Music: \(like.title)"
      return
    }
    do {
      if afterCurrent, !client.hasCurrentEntry() {
        try await client.playSongs([song], song, client.playbackRoute(), nil)
      } else {
        try await client.insertSong(song, afterCurrent, client.playbackRoute())
        if afterCurrent { try await client.play() }
      }
      errorMessage = nil
    } catch {
      errorMessage = network.isOnline() ? error.localizedDescription : Self.offlinePlaybackMessage
    }
  }

  private func resolvedPlaybackRoute(defaultDJEnabled: Bool) -> PlaybackRoute {
    guard let cacheDatabase,
      let preference = try? DJPreferenceStore.preference(for: activeDJPreferenceKey, in: cacheDatabase)
    else { return defaultDJEnabled ? .vinylFever : .music }
    return preference.route(defaultEnabled: defaultDJEnabled)
  }

  private func djScript(defaultDJEnabled: Bool) -> DJScript? {
    let preference = cacheDatabase.flatMap { try? DJPreferenceStore.preference(for: activeDJPreferenceKey, in: $0) }
      ?? .asDefault
    guard let length = preference.length(defaultEnabled: defaultDJEnabled) else { return nil }
    let isWeekly = activeDJPreferenceKey == .newMusicWeekly
    return DJScript(length: length, lines: songs.map { song in
      DJScriptLine(title: song.title, artist: song.artist,
        commentary: DJCommentary.text(for: song, isWeekly: isWeekly))
    })
  }

  func observeCurrentEntry() async {
    for await entry in client.currentEntry() {
      guard let entry else {
        nowPlayingSongID = nil
        continue
      }
      nowPlayingSongID = songs.first(where: { song in
        MusicFeedback.matches(entry, FeedbackSong(title: song.title, artist: song.artist))
      })?.id
    }
  }

  private func resolve(_ reference: PlaylistShelfSong, includeStagedPlaylist: Bool = true) async -> Song? {
    guard network.isOnline() else { return nil }
    if includeStagedPlaylist {
      let stagedMatches = (matchedPlaylist?.tracks?.compactMap { track -> Song? in
        guard case let .song(song) = track else { return nil }
        return song
      } ?? []).filter { matches($0, reference) }
      if let match = stagedMatches.first { return match }
    }

    if let library = try? await client.librarySongs(reference.title),
      let match = library.first(where: { matches($0, reference) }) {
      return match
    }

    let term = "\(reference.title) \(reference.artist)"
    if let catalog = try? await client.catalogSongs(term, 5) {
      return catalog.first(where: { matches($0, reference) })
    }
    return nil
  }

  private func matches(_ song: Song, _ reference: PlaylistShelfSong) -> Bool {
    MusicFeedback.matches(
      FeedbackSong(title: song.title, artist: song.artistName),
      FeedbackSong(title: reference.title, artist: reference.artist)
    )
  }
}

extension PlaylistPlaybackModel {
  static let offlinePlaybackMessage = "You're offline. These songs play once you're back online."

  func clearOfflinePlaybackError() {
    if errorMessage == Self.offlinePlaybackMessage { errorMessage = nil }
  }

  func resolveCatchupSongs(_ requestedIDs: [String]) async {
    guard activeRoute == .catchup, isAuthorized, network.isOnline() else { return }
    if let catchupResolutionTask { await catchupResolutionTask.value }
    let requested = Set(requestedIDs.prefix(Self.catchupQueueLimit))
    let pending = songs.filter { requested.contains($0.id) && resolvedSongs[$0.id] == nil && !notFoundSongIDs.contains($0.id) }
    guard !pending.isEmpty else { return }
    let ids = pending.map(\.id)
    resolvingSongIDs.formUnion(ids)
    let task = Task { @MainActor in
      do {
        let resolveStart = ContinuousClock.now
        let items = try await client.catalogSongsByIDs(ids)
        Self.logger.info(
          "Catchup catalog resolve count=\(ids.count) elapsed=\(ContinuousClock.now - resolveStart, privacy: .public)"
        )
        if activeRoute == .catchup {
          let currentIDs = Set(songs.map(\.id))
          let songsByID = Dictionary(items.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
          for id in ids where currentIDs.contains(id) {
            if let song = songsByID[id] {
              if song.playParameters == nil {
                notFoundSongIDs.insert(id)
              } else {
                resolvedSongs[id] = song
              }
            } else {
              notFoundSongIDs.insert(id)
            }
          }
          errorMessage = nil
        }
      } catch {
        Self.logger.error("Catchup catalog resolve failed: \(error.localizedDescription, privacy: .public)")
        if activeRoute == .catchup, network.isOnline() { errorMessage = error.localizedDescription }
      }
      resolvingSongIDs.subtract(ids)
      catchupResolutionTask = nil
    }
    catchupResolutionTask = task
    await task.value
  }
}
