import Dependencies
import Foundation
import MusicKit
import VinylFeverNotes

@MainActor
final class DJPlaybackController {
  @Dependency(\.djProbeClient) private var probe
  @Dependency(\.continuousClock) private var clock
  private(set) var route: PlaybackRoute = .music
  private(set) var isShuffled = false
  private var queue: DJQueue?
  private var observation: Task<Void, Never>?
  private var endMonitor: Task<Void, Never>?
  private var announcement: Task<Void, Never>?
  private var lastObservedID: String?
  private var musicEntryIDAtStart: String?
  private var pendingPlayNextID: String?

  func currentRoute() -> PlaybackRoute {
    guard route == .vinylFever else { return .music }
    let musicEntry = SystemMusicPlayer.shared.queue.currentEntry
    let musicSong: Song? = if case let .song(song)? = musicEntry?.item { song } else { nil }
    let resolved = PlaybackRoute.resolve(
      isDJActive: route == .vinylFever,
      applicationHasEntry: ApplicationMusicPlayer.shared.queue.currentEntry != nil,
      musicIsPlaying: SystemMusicPlayer.shared.state.playbackStatus == .playing,
      musicEntryChanged: musicSong?.id.rawValue != musicEntryIDAtStart
    )
    if resolved == .music, SystemMusicPlayer.shared.state.playbackStatus == .playing {
      route = .music
      UserDefaults.standard.set(false, forKey: "djPlaybackRoute")
      ApplicationMusicPlayer.shared.pause()
      stopObservation()
      announcement?.cancel()
      probe.stopSpeaking()
      return .music
    }
    guard ApplicationMusicPlayer.shared.queue.currentEntry != nil else {
      route = .music
      UserDefaults.standard.set(false, forKey: "djPlaybackRoute")
      stopObservation()
      announcement?.cancel()
      probe.stopSpeaking()
      return .music
    }
    return .vinylFever
  }

  func start(_ songs: [Song], at song: Song) async throws {
    queue = DJQueue(songs: songs, startingAt: song)
    pendingPlayNextID = nil
    isShuffled = false
    let batch = queue?.currentBatch ?? []
    guard !batch.isEmpty else { return }
    let player = ApplicationMusicPlayer.shared
    let musicEntry = SystemMusicPlayer.shared.queue.currentEntry
    if case let .song(musicSong)? = musicEntry?.item { musicEntryIDAtStart = musicSong.id.rawValue }
    else { musicEntryIDAtStart = nil }
    player.state.repeatMode = .none
    player.state.shuffleMode = .off
    player.queue = ApplicationMusicPlayer.Queue(for: batch, startingAt: batch[0])
    try await player.play()
    route = .vinylFever
    UserDefaults.standard.set(true, forKey: "djPlaybackRoute")
    lastObservedID = nil
    observe()
    monitorBatchEnd()
  }

  func playNext(_ song: Song) {
    queue?.playNext(song)
    pendingPlayNextID = song.id.rawValue
  }

  func shuffle() {
    guard var queue else { return }
    let current = queue.currentID
    let ordered = queue.songs.map(\.id.rawValue).filter { $0 != current }.shuffled()
    queue.reorder(ordered)
    self.queue = queue
    isShuffled = true
  }

  func setShuffle(_ enabled: Bool) {
    guard enabled != isShuffled else { return }
    if enabled { shuffle() }
    else {
      queue?.restoreOrder()
      isShuffled = false
    }
  }

  func stop() {
    if route == .vinylFever { ApplicationMusicPlayer.shared.pause() }
    stopObservation()
    announcement?.cancel()
    probe.stopSpeaking()
    queue = nil
    pendingPlayNextID = nil
    route = .music
    UserDefaults.standard.set(false, forKey: "djPlaybackRoute")
    musicEntryIDAtStart = nil
    isShuffled = false
  }

  private func observe() {
    stopObservation()
    observation = Task { [weak self] in
      guard let self else { return }
      for await (track, snapshot) in probe.changes(.vinylFever) {
        guard !Task.isCancelled else { continue }
        if let track { await songChanged(track, snapshot: snapshot) }
        else { await advanceAfterEnd() }
      }
    }
  }

  private func songChanged(_ track: DJTrack, snapshot: DJProbeSnapshot) async {
    guard var queue else { return }
    if queue.currentBatch.last?.id.rawValue == track.catalogID,
      (snapshot.playbackStatus.localizedCaseInsensitiveContains("stopped")
        || (snapshot.playbackStatus.localizedCaseInsensitiveContains("paused")
          && snapshot.duration.map { snapshot.playbackTime >= $0 - 2 } == true)) {
      queue.noteCurrentSong(track.catalogID)
      self.queue = queue
      lastObservedID = track.catalogID
      await advanceAfterEnd()
      return
    }
    guard track.catalogID != lastObservedID else { return }
    if let pendingPlayNextID, track.catalogID != pendingPlayNextID,
      queue.songs.contains(where: { $0.id.rawValue == pendingPlayNextID }) {
      let queuedID = pendingPlayNextID
      queue.noteCurrentSong(queuedID)
      self.queue = queue
      self.pendingPlayNextID = nil
      lastObservedID = nil
      await replaceQueue(with: queue.batch(startingAt: queuedID))
      return
    }
    pendingPlayNextID = nil
    if let priorID = lastObservedID, priorID != track.catalogID,
      queue.isAtEndOfBatch {
      let nextBatch = queue.advanceToNextBatch()
      if !nextBatch.isEmpty {
        self.queue = queue
        lastObservedID = nil
        await replaceQueue(with: nextBatch)
        return
      }
    }
    queue.noteCurrentSong(track.catalogID)
    self.queue = queue
    lastObservedID = track.catalogID
    let previousAnnouncement = announcement
    previousAnnouncement?.cancel()
    probe.stopSpeaking()
    await previousAnnouncement?.value
    guard lastObservedID == track.catalogID else { return }
    announcement = Task { [weak self] in await self?.announce(track) }
  }

  private func advanceAfterEnd() async {
    guard var queue, let last = queue.currentBatch.last,
      last.id.rawValue == lastObservedID else { return }
    let batch = queue.advanceToNextBatch()
    guard !batch.isEmpty else { return }
    self.queue = queue
    lastObservedID = nil
    await replaceQueue(with: batch)
  }

  private func monitorBatchEnd() {
    endMonitor?.cancel()
    endMonitor = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled, route == .vinylFever {
        do { try await clock.sleep(for: .seconds(2)) } catch { return }
        let snapshot = probe.snapshot(.vinylFever)
        let atLastSong = queue?.currentBatch.last?.id.rawValue == lastObservedID
        let stoppedAtLast = atLastSong && snapshot.playbackStatus.localizedCaseInsensitiveContains("stopped")
        let pausedAtEnd = atLastSong && snapshot.playbackStatus.localizedCaseInsensitiveContains("paused")
          && snapshot.duration.map { snapshot.playbackTime >= $0 - 2 } == true
        if snapshot.catalogID == nil || stoppedAtLast || pausedAtEnd {
          await advanceAfterEnd()
        }
      }
    }
  }

  private func replaceQueue(with songs: [Song]) async {
    guard let first = songs.first else { return }
    do {
      let player = ApplicationMusicPlayer.shared
      player.state.repeatMode = .none
      player.state.shuffleMode = .off
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: first)
      try await player.play()
    } catch { }
  }

  private func announce(_ track: DJTrack) async {
    guard !Task.isCancelled else { return }
    let player = ApplicationMusicPlayer.shared
    player.pause()
    player.restartCurrentEntry()
    let text = DJAnnouncement.text(title: track.title, artist: track.artist, album: track.album,
      releaseYear: track.releaseYear)
    let voice = UserDefaults.standard.string(forKey: "djVoiceIdentifier")
    let rate = (UserDefaults.standard.object(forKey: "djVoiceRate") as? NSNumber)?.floatValue ?? 0.5
    _ = await probe.speak(text, .vinylFever, false, voice, rate)
    guard !Task.isCancelled else { return }
    try? await player.play()
  }

  private func stopObservation() {
    observation?.cancel()
    observation = nil
    endMonitor?.cancel()
    endMonitor = nil
  }
}

enum PlaybackRoute: Equatable, Sendable {
  case music, vinylFever

  static func resolve(
    isDJActive: Bool,
    applicationHasEntry: Bool,
    musicIsPlaying: Bool,
    musicEntryChanged: Bool
  ) -> Self {
    guard isDJActive, applicationHasEntry else { return .music }
    if musicIsPlaying && musicEntryChanged { return .music }
    return .vinylFever
  }
}
