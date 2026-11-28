import Dependencies
import MusicKit
import Observation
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

  private var activeRoute: PlaylistShelfSelection?
  private var songs: [PlaylistShelfSong] = []
  private var didLookUpStagedPlaylist = false
  private var stagedPlaylistLookupTask: Task<Playlist?, Never>?
  private var stagedPlaylistLookupRoute: PlaylistShelfSelection?
  private var resolutionTasks: [String: Task<Song?, Never>] = [:]
  private var catchupResolutionTask: Task<Void, Never>?

  static let resolveAheadCount = 8

  func prepare(_ playlist: PlaylistShelfPlaylist) async {
    let wasAuthorized = isAuthorized
    isAuthorized = client.isAuthorized()
    let route = PlaylistShelfSelection.playlist(playlist.id)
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
    guard isAuthorized else { return }
    beginStagedPlaylistLookup(for: playlist)
  }

  func prepareCatchup(_ catchupSongs: [PlaylistCatchupSong]) async {
    let wasAuthorized = isAuthorized
    isAuthorized = client.isAuthorized()
    let route = PlaylistShelfSelection.catchup
    guard activeRoute != route || songs.map(\.id) != catchupSongs.map(\.id) else {
      if !wasAuthorized && isAuthorized { await resolveCatchupSongs() }
      return
    }
    activeRoute = route
    songs = catchupSongs.map(PlaylistShelfSong.init(catchup:))
    matchedPlaylist = nil
    didLookUpStagedPlaylist = true
    stagedPlaylistLookupTask = nil
    stagedPlaylistLookupRoute = nil
    errorMessage = nil
    guard isAuthorized else { return }
    await resolveCatchupSongs()
  }

  func refreshMatchedPlaylist(_ playlist: PlaylistShelfPlaylist) async {
    activeRoute = nil
    await prepare(playlist)
    await waitForStagedPlaylistLookup()
  }

  private func beginStagedPlaylistLookup(for playlist: PlaylistShelfPlaylist) {
    guard !didLookUpStagedPlaylist else { return }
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
    guard isAuthorized, !songs.isEmpty, index >= 0 else { return }
    if activeRoute == .catchup {
      await resolveCatchupSongs()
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
      await resolveCatchupSongs()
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

  func play(_ songID: String) async {
    guard songs.contains(where: { $0.id == songID }) else { return }
    await waitForStagedPlaylistLookup()
    isPreparingPlayback = true
    defer { isPreparingPlayback = false }
    guard let startingSong = await resolveSong(songID) else { return }
    do {
      if activeRoute == .catchup {
        let orderedSongs = songs.compactMap { resolvedSongs[$0.id] }
        guard orderedSongs.contains(where: { $0.id == startingSong.id }) else { return }
        try await client.playSongs(orderedSongs, startingSong)
        errorMessage = nil
        return
      }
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
          try await client.playPlaylist(matchedPlaylist, entry)
          errorMessage = nil
          return
        }
      }

      await resolveRemainingSongsConcurrently()
      let orderedSongs = songs.compactMap { resolvedSongs[$0.id] }
      guard orderedSongs.contains(where: { $0.id == startingSong.id }) else { return }
      try await client.playSongs(orderedSongs, startingSong)
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func playLike(_ like: RecommendationLike, afterCurrent: Bool) async {
    guard isAuthorized else { return }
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
        try await client.playSongs([song], song)
      } else {
        try await client.insertSong(song, afterCurrent)
        if afterCurrent { try await client.play() }
      }
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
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

private extension PlaylistPlaybackModel {
  func resolveCatchupSongs() async {
    guard activeRoute == .catchup, isAuthorized else { return }
    if let catchupResolutionTask { await catchupResolutionTask.value }
    let pending = songs.filter { resolvedSongs[$0.id] == nil && !notFoundSongIDs.contains($0.id) }
    guard !pending.isEmpty else { return }
    let ids = pending.map(\.id)
    resolvingSongIDs.formUnion(ids)
    let task = Task { @MainActor in
      do {
        let items = try await client.catalogSongsByIDs(ids)
        if activeRoute == .catchup {
          let currentIDs = Set(songs.map(\.id))
          let songsByID = Dictionary(items.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
          for id in ids where currentIDs.contains(id) {
            if let song = songsByID[id] {
              resolvedSongs[id] = song
            } else {
              notFoundSongIDs.insert(id)
            }
          }
          errorMessage = nil
        }
      } catch {
        if activeRoute == .catchup { errorMessage = error.localizedDescription }
      }
      resolvingSongIDs.subtract(ids)
      catchupResolutionTask = nil
    }
    catchupResolutionTask = task
    await task.value
  }
}
