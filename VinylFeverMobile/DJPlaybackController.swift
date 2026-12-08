import Dependencies
import AVFoundation
import Foundation
import MediaPlayer
import OSLog
import MusicKit
import VinylFeverNotes

@MainActor
final class DJPlaybackController {
  @Dependency(\.djPlayerClient) private var player
  @Dependency(\.djQueueShuffleClient) private var queueShuffle
  @Dependency(\.djSpeechClient) private var speech
  @Dependency(\.djAudioSessionClient) private var audioSession
  @Dependency(\.continuousClock) private var clock
  private(set) var route: PlaybackRoute = .music
  private(set) var isShuffled = false
  private var activeVoiceOutput: DJVoiceOutput = .own
  private var sharedSessionActive = false
  private var queue: DJQueue?
  private var script: DJScript?
  private var observation: Task<Void, Never>?
  private var endMonitor: Task<Void, Never>?
  private var announcement: Task<Void, Never>?
  private var remotePlayCommandTarget: Any?
  private var remoteToggleCommandTarget: Any?
  private var lastObservedID: String?
  private var musicEntryIDAtStart: String?
  private var pendingPlayNextID: String?
  private var loadedBatchIDs: [String] = []
  private var musicObservation: Task<Void, Never>?
  private let logger = Logger(subsystem: "VinylFever", category: "DJPlayback")
  private var errorContinuations: [UUID: AsyncStream<String>.Continuation] = [:]

  func errors() -> AsyncStream<String> {
    AsyncStream { continuation in
      let id = UUID()
      errorContinuations[id] = continuation
      continuation.onTermination = { [weak self] _ in
        Task { @MainActor in self?.errorContinuations[id] = nil }
      }
    }
  }

  func currentRoute() -> PlaybackRoute {
    route
  }

  func start(_ songs: [Song], at song: Song, script: DJScript? = nil) async throws {
    activeVoiceOutput = DJVoiceOutput.stored(UserDefaults.standard.string(forKey: "djVoiceOutput"))
    self.script = script
    queue = DJQueue(songs: songs, startingAt: song)
    pendingPlayNextID = nil
    isShuffled = false
    let batch = queue?.currentBatch ?? []
    guard !batch.isEmpty else { return }
    if activeVoiceOutput == .withMusic, !sharedSessionActive {
      try await audioSession.activate()
      sharedSessionActive = true
    }
    musicEntryIDAtStart = player.snapshot(.music).catalogID
    var startError: Error?
    var didStart = false
    for candidate in batch.prefix(3) {
      do {
        guard let index = batch.firstIndex(where: { $0.id == candidate.id }) else { continue }
        player.configureQueueModes()
        try await player.startQueue(Array(batch[index...]), candidate)
        if var queue { _ = queue.startBatch(at: candidate.id.rawValue); self.queue = queue }
        loadedBatchIDs = Array(batch[index...]).map(\.id.rawValue)
        didStart = true
        break
      } catch { startError = error }
    }
    if !didStart, let startError {
      deactivateSharedSession()
      throw startError
    }
    route = .vinylFever
    lastObservedID = nil
    observe()
    observeMusicRoute()
    monitorBatchEnd()
  }

  func playNext(_ song: Song) -> Bool {
    guard route == .vinylFever, queue != nil else { return false }
    queue?.playNext(song)
    pendingPlayNextID = song.id.rawValue
    return true
  }

  func upcoming() -> [UpNextSong] { queue?.upcoming ?? [] }

  func playNow(songID: String) async throws {
    guard route == .vinylFever, var queue else { return }
    let batch = queue.startBatch(at: songID)
    guard !batch.isEmpty else { return }
    self.queue = queue
    pendingPlayNextID = nil
    lastObservedID = nil
    await replaceQueue(with: batch)
  }

  func shuffle() {
    guard var queue else { return }
    let current = queue.currentID
    let ordered = queueShuffle.shuffle(queue.songs.map(\.id.rawValue).filter { $0 != current })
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
    pendingPlayNextID = queue?.nextSong?.id.rawValue
  }

  func stop() {
    if route == .vinylFever { Task { await player.stop(.vinylFever) } }
    stopObservation()
    announcement?.cancel()
    removeRemotePlaybackTargets()
    speech.stop()
    deactivateSharedSession()
    queue = nil
    script = nil
    pendingPlayNextID = nil
    loadedBatchIDs = []
    route = .music
    musicEntryIDAtStart = nil
    isShuffled = false
  }

  func play() async throws {
    guard route == .vinylFever else { return }
    let currentAnnouncement = announcement
    currentAnnouncement?.cancel()
    removeRemotePlaybackTargets()
    speech.stop()
    await currentAnnouncement?.value
    announcement = nil
    guard route == .vinylFever else { return }
    try await player.play(.vinylFever)
  }

  private func observe() {
    stopObservation()
    observation = Task { [weak self] in
      guard let self else { return }
      for await (track, snapshot) in player.changes(.vinylFever) {
        guard !Task.isCancelled else { continue }
        if let track { await songChanged(track, snapshot: snapshot) }
        else { await advanceAfterEnd() }
      }
    }
  }

  private func songChanged(_ track: DJTrack, snapshot: DJPlayerSnapshot) async {
    guard var queue else { return }
    if loadedBatchIDs.last == track.catalogID,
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
    if let pendingPlayNextID, track.catalogID != pendingPlayNextID, track.catalogID != lastObservedID,
      queue.songs.contains(where: { $0.id.rawValue == pendingPlayNextID }) {
      let queuedID = pendingPlayNextID
      let replacement = queue.startBatch(at: queuedID)
      self.queue = queue
      self.pendingPlayNextID = nil
      lastObservedID = nil
      await replaceQueue(with: replacement)
      return
    }
    pendingPlayNextID = nil
    if let priorID = lastObservedID, priorID != track.catalogID,
      // A skip past the batch's last song wraps to its first (S0d's walk). Previous from the last
      // song goes to the one before it, which isn't a handover.
      loadedBatchIDs.count > 1, loadedBatchIDs.last == priorID,
      loadedBatchIDs.first == track.catalogID {
      self.queue = queue
      await advanceAfterEnd()
      return
    }
    queue.noteCurrentSong(track.catalogID)
    self.queue = queue
    lastObservedID = track.catalogID
    let previousAnnouncement = announcement
    previousAnnouncement?.cancel()
    speech.stop()
    await previousAnnouncement?.value
    guard lastObservedID == track.catalogID else { return }
    announcement = Task { [weak self] in await self?.announce(track) }
  }

  private func advanceAfterEnd() async {
    guard loadedBatchIDs.last == lastObservedID, var queue else { return }
    guard let nextID = pendingPlayNextID ?? queue.nextSong?.id.rawValue else {
      finishQueue()
      return
    }
    let batch = queue.startBatch(at: nextID)
    guard !batch.isEmpty else {
      finishQueue()
      return
    }
    self.queue = queue
    pendingPlayNextID = nil
    lastObservedID = nil
    await replaceQueue(with: batch)
  }

  private func finishQueue() {
    route = .music
    script = nil
    loadedBatchIDs = []
    stopObservation()
    announcement?.cancel()
    speech.stop()
    deactivateSharedSession()
  }

  private func monitorBatchEnd() {
    endMonitor?.cancel()
    endMonitor = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled, route == .vinylFever {
        do { try await clock.sleep(for: .seconds(2)) } catch { return }
        let snapshot = player.snapshot(.vinylFever)
        let atLastSong = loadedBatchIDs.last == lastObservedID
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
    guard !songs.isEmpty else { return }
    var lastError: Error?
    for index in 0..<min(3, songs.count) {
      do {
        let candidate = songs[index]
        player.configureQueueModes()
        try await player.replaceQueue(Array(songs[index...]), candidate)
        if index > 0, var queue { _ = queue.startBatch(at: candidate.id.rawValue); self.queue = queue }
        loadedBatchIDs = Array(songs[index...]).map(\.id.rawValue)
        return
      } catch { lastError = error }
    }
    guard let lastError else { return }
    logger.error("DJ queue replacement failed: \(lastError.localizedDescription, privacy: .public)")
    errorContinuations.values.forEach { $0.yield(lastError.localizedDescription) }
  }

  private func announce(_ track: DJTrack) async {
    guard !Task.isCancelled else { return }
    try? await player.pause(.vinylFever)
    guard !Task.isCancelled else { return }
    try? await player.restart(.vinylFever)
    guard !Task.isCancelled else { return }
    let line = script?.lines.first { line in
      MusicFeedback.matches(FeedbackSong(title: line.title, artist: line.artist),
        FeedbackSong(title: track.title, artist: track.artist))
    }
    let commentary = script?.length == .long ? line?.commentary : nil
    let text = DJAnnouncement.text(title: track.title, artist: track.artist, album: track.album,
      releaseYear: track.releaseYear, commentary: commentary)
    let voice = UserDefaults.standard.string(forKey: "djVoiceIdentifier")
    let rate = (UserDefaults.standard.object(forKey: "djVoiceRate") as? NSNumber)?.floatValue ?? 0.5
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
      .map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ", ")
    logger.info("Voice output \(self.activeVoiceOutput.rawValue, privacy: .public); route outputs: \(outputs, privacy: .public)")
    installRemotePlaybackTargets()
    _ = await speech.speak(text, activeVoiceOutput == .withMusic, voice, rate)
    removeRemotePlaybackTargets()
    guard !Task.isCancelled else { return }
    try? await player.play(.vinylFever)
  }

  private func deactivateSharedSession() {
    guard sharedSessionActive else { return }
    sharedSessionActive = false
    Task { await audioSession.deactivate() }
  }

  private func installRemotePlaybackTargets() {
    removeRemotePlaybackTargets()
    let center = MPRemoteCommandCenter.shared()
    remotePlayCommandTarget = center.playCommand.addTarget { [weak self] _ in
      Task { @MainActor [weak self] in try? await self?.play() }
      return .success
    }
    remoteToggleCommandTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor [weak self] in try? await self?.play() }
      return .success
    }
  }

  private func removeRemotePlaybackTargets() {
    let center = MPRemoteCommandCenter.shared()
    if let remotePlayCommandTarget {
      center.playCommand.removeTarget(remotePlayCommandTarget)
      self.remotePlayCommandTarget = nil
    }
    if let remoteToggleCommandTarget {
      center.togglePlayPauseCommand.removeTarget(remoteToggleCommandTarget)
      self.remoteToggleCommandTarget = nil
    }
  }

  private func stopObservation() {
    observation?.cancel()
    observation = nil
    endMonitor?.cancel()
    endMonitor = nil
    musicObservation?.cancel()
    musicObservation = nil
  }

  private func observeMusicRoute() {
    musicObservation?.cancel()
    musicObservation = Task { [weak self] in
      guard let self else { return }
      for await (track, snapshot) in player.changes(.music) {
        guard !Task.isCancelled, route == .vinylFever else { return }
        guard snapshot.playbackStatus.localizedCaseInsensitiveContains("playing"),
          let track, track.catalogID != musicEntryIDAtStart else { continue }
        route = .music
        announcement?.cancel()
        speech.stop()
        pendingPlayNextID = nil
        loadedBatchIDs = []
        await player.stop(.vinylFever)
        deactivateSharedSession()
        stopObservation()
        return
      }
    }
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
