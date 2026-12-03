import Dependencies
import Foundation
import MusicKit
import Observation
import UIKit
import VinylFeverNotes

@MainActor
@Observable
final class DJProbeModel {
  enum Destination: Hashable, Identifiable { case probe; var id: Self { self } }
  enum RunState: Equatable { case stopped, running }

  var destination: Destination?
  var arm: DJProbeArm = .music {
    didSet { if oldValue != arm { keepAwake = arm == .music } }
  }
  var style: DJProbeStyle = .overIntro
  var keepAwake = true
  private(set) var state: RunState = .stopped
  private(set) var lastEvent: String?
  private(set) var lastEventTime: Date?
  private(set) var songCount = 0
  private(set) var announcementCount = 0
  private(set) var heartbeatCount = 0
  private(set) var lastError: String?
  private(set) var voice: String?
  private(set) var voiceOptions: [DJVoice] = []
  var voiceIdentifier: String?
  var voiceRate: Float = 0.5
  var appState = "active"

  @ObservationIgnored @Dependency(\.djProbeClient) private var client
  @ObservationIgnored @Dependency(\.playlistMusicClient) private var musicClient
  @ObservationIgnored @Dependency(\.networkPathClient) private var network
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  @ObservationIgnored private var folderAccess: @Sendable (@Sendable (URL) throws -> Void) throws -> Void = { body in
    try ProbeBookmarkStore.withFolder(body)
  }
  @ObservationIgnored private var loadSongsOverride: (@Sendable () async throws -> [Song])?
  private var logFilename: String?
  private var lastAnnouncedID: String?
  private var songTask: Task<Void, Never>?
  private var heartbeatTask: Task<Void, Never>?
  private var signalTask: Task<Void, Never>?
  private var announcementTask: Task<Void, Never>?
  private var applicationBatchIDs: [String] = []
  private var applicationPlaybackModes: DJProbeApplicationPlaybackModes?
  private var applicationRemainingSongs: [Song] = []
  private var applicationBatchNumber = 0
  private var lastObservedApplicationID: String?
  private var applicationQueueReplacementInProgress = false
  private var applicationQueueEnded = false
  private var announcementInProgress = false

  init(
    loadSongs: (@Sendable () async throws -> [Song])? = nil,
    folderAccess: (@Sendable (@Sendable (URL) throws -> Void) throws -> Void)? = nil
  ) {
    self.loadSongsOverride = loadSongs
    if let folderAccess { self.folderAccess = folderAccess }
  }

  func open() { destination = .probe }
  func close() { destination = nil; stop() }

  func configureVoice(identifier: String?, rate: Float) {
    voiceIdentifier = identifier
    voiceRate = rate
    refreshVoices()
  }

  func refreshVoices() { voiceOptions = client.voices() }

  func usePersonalVoice() async {
    guard await client.requestPersonalVoice() else { return }
    refreshVoices()
  }

  func previewVoice(identifier: String?, rate: Float) {
    Task { _ = await client.speak("This is a preview of the selected voice.", arm, keepAwake, identifier, rate) }
  }

  func start() async {
    guard state == .stopped else { return }
    lastError = nil
    guard musicClient.isAuthorized() else { showError("Allow Apple Music in Vinyl Fever first."); return }
    guard network.isOnline() else { showError("You're offline, so Catchup can't start."); return }
    do {
      let songs: [Song]
      if let loadSongsOverride {
        songs = try await loadSongsOverride()
      } else {
        let cached = try ShelfCache.loadCatchup(from: database)
        let played = try ShelfCache.loadCatchupPlayedIDs(from: database)
        let unplayed = cached.filter { !played.contains($0.id) }
        guard !unplayed.isEmpty else { showError("You're caught up on Catchup."); return }
        songs = try await PlayCatchupRunner.resolvePlayableSongs(unplayed, using: musicClient)
      }
      guard !songs.isEmpty else { showError("None of these songs are playable in Apple Music."); return }
      let filename = "m27-s0-\(Self.safeDeviceName()).jsonl"
      try folderAccess { folder in
        let probes = folder.appendingPathComponent("Probes", isDirectory: true)
        try FileManager.default.createDirectory(at: probes, withIntermediateDirectories: true)
      }
      logFilename = filename
      if arm == .vinylFever { keepAwake = false }
      if keepAwake { recordSlowSessionCalls(try await client.startKeepAwake()) }
      let selectedVoice = DJVoiceSelection.resolve(preferredID: voiceIdentifier, voices: client.voices())
      voiceIdentifier = selectedVoice?.id
      voice = selectedVoice?.label ?? "system default"
      let player = CatchupPlayer(client: musicClient)
      var musicRemaining: [Song] = []
      let logSkipped: @MainActor @Sendable (CatchupSkippedSong) -> Void = { [weak self] skipped in
        self?.write("error", where: "start", error: "\(skipped.title) (\(skipped.id)): \(skipped.error)")
      }
      switch arm {
      case .music:
        switch await player.start(songs, onSkipped: logSkipped) {
        case let .started(_, _, remaining):
          musicRemaining = remaining
        case let .failed(message): throw DJProbeStartError(message: message)
        }
      case .vinylFever:
        try await startApplicationQueue(songs, onSkipped: logSkipped)
      }
      state = .running
      songCount = 0; announcementCount = 0; heartbeatCount = 0; lastAnnouncedID = nil
      write("start", voice: voice, songCount: songs.count, batteryLevel: battery(), outputs: client.outputs(),
        voiceIdentifier: selectedVoice?.id, voiceQuality: selectedVoice?.quality, rate: voiceRate,
        repeatMode: applicationPlaybackModes?.repeatMode, shuffleMode: applicationPlaybackModes?.shuffleMode)
      observeSongs()
      observeSignals()
      heartbeatTask = Task { [weak self] in await self?.heartbeatLoop() }
      let logFillSkipped: @MainActor @Sendable (CatchupSkippedSong) -> Void = { [weak self] skipped in
        self?.write("error", where: "fill", error: "\(skipped.title) (\(skipped.id)): \(skipped.error)")
      }
      if arm == .music { _ = await player.fill(musicRemaining, onSkipped: logFillSkipped) }
    } catch {
      write("error", where: "start", error: error.localizedDescription)
      showError(error.localizedDescription)
      if let sessionError = error as? DJAudioSessionError { recordSlowSessionCalls(sessionError.slowCalls) }
      if arm == .music { Task { recordSlowSessionCalls(await client.stopKeepAwake()) } }
    }
  }

  func stop() {
    guard state == .running else { return }
    state = .stopped
    songTask?.cancel(); songTask = nil
    heartbeatTask?.cancel(); heartbeatTask = nil
    signalTask?.cancel(); signalTask = nil
    announcementTask?.cancel(); announcementTask = nil
    client.stopSpeaking()
    if arm == .music {
      Task { [weak self] in
        guard let self else { return }
        recordSlowSessionCalls(await client.stopKeepAwake())
      }
    }
    Task { await client.stopPlayer(arm) }
    write("stop", batteryLevel: battery(), songCountTotal: songCount,
      announcementCount: announcementCount, heartbeatCount: heartbeatCount)
  }

  private func observeSongs() {
    songTask = Task { [weak self] in
      guard let self else { return }
      for await (track, snapshot) in client.changes(arm) {
        guard !Task.isCancelled, state == .running else { continue }
        if arm == .vinylFever, await applicationQueueFinished(track: track, snapshot: snapshot) {
          continue
        }
        guard let track else { continue }
        if arm == .vinylFever { lastObservedApplicationID = track.catalogID }
        guard track.catalogID != lastAnnouncedID else { continue }
        lastAnnouncedID = track.catalogID
        songCount += 1
        let changedAt = Date()
        write("songChange", track: track, snapshot: snapshot, occurredAt: changedAt)
        let previousAnnouncement = announcementTask
        if previousAnnouncement != nil {
          previousAnnouncement?.cancel()
          client.stopSpeaking()
        }
        announcementTask = Task { [weak self] in
          await previousAnnouncement?.value
          guard !Task.isCancelled else { return }
          await self?.announce(track, changedAt: changedAt)
        }
      }
    }
  }

  private func announce(_ track: DJTrack, changedAt: Date) async {
    announcementInProgress = true
    defer { announcementInProgress = false }
    do {
      if style == .pauseThenPlay {
        try await client.pause(arm)
        write("paused", track: track, snapshot: client.snapshot(arm))
        try await client.seekToStart(arm)
        write("seeked", track: track, snapshot: client.snapshot(arm))
      }
      let text = DJAnnouncement.text(title: track.title, artist: track.artist, album: track.album, releaseYear: track.releaseYear)
      write("speechStarted", track: track, text: text)
      let result = await client.speak(text, arm, keepAwake, voiceIdentifier, voiceRate)
      write("speechFinished", track: track, durationMilliseconds: result.durationMilliseconds,
        wasCutOff: result.wasCutOff)
      recordSlowSessionCalls(result.sessionSlowCalls)
      announcementCount += 1
      write("announced", track: track, text: text,
        delayMilliseconds: max(0, Int(result.startedAt.timeIntervalSince(changedAt) * 1_000)),
        durationMilliseconds: result.durationMilliseconds, wasCutOff: result.wasCutOff, voice: result.voice,
        voiceIdentifier: result.voiceIdentifier, voiceQuality: result.voiceQuality, rate: result.rate,
        occurredAt: Date())
      if let restoreError = result.restoreError {
        write("error", where: "unduck", error: restoreError)
        showError(restoreError)
      }
      guard !Task.isCancelled else { return }
      if style == .pauseThenPlay {
        try await client.play(arm)
        write("resumed", track: track, snapshot: client.snapshot(arm))
      }
    } catch {
      write("error", where: "announcement", error: error.localizedDescription)
      showError(error.localizedDescription)
    }
  }

  private func heartbeatLoop() async {
    while !Task.isCancelled, state == .running {
      do { try await clock.sleep(for: .seconds(30)) } catch { return }
      guard state == .running else { return }
      heartbeatCount += 1
      let snapshot = client.snapshot(arm)
      write("heartbeat", snapshot: snapshot)
      if arm == .vinylFever { _ = await applicationQueueFinished(track: nil, snapshot: snapshot) }
    }
  }

  private func observeSignals() {
    signalTask = Task { [weak self] in
      guard let self else { return }
      for await signal in client.signals() {
        guard !Task.isCancelled else { return }
        switch signal {
        case let .interruptionBegan(reason): write("interruption", reason: "began: \(reason)")
        case let .interruptionEnded(reason): write("interruption", reason: "ended: \(reason)")
        case let .routeChange(outputs): write("routeChange", outputs: outputs)
        case let .keepAwake(trigger, error): write("keepAwake", reason: trigger, error: error)
        case let .sessionSlow(milliseconds): recordSlowSessionCalls([milliseconds])
        }
      }
    }
  }

  private func write(_ event: String, track: DJTrack? = nil, snapshot: DJProbeSnapshot? = nil,
    text: String? = nil, delayMilliseconds: Int? = nil, durationMilliseconds: Int? = nil,
    wasCutOff: Bool? = nil, voice: String? = nil, songCount: Int? = nil,
    batteryLevel: Double? = nil, outputs: [String]? = nil, reason: String? = nil,
    voiceIdentifier: String? = nil, voiceQuality: DJVoiceQuality? = nil, rate: Float? = nil,
    songCountTotal: Int? = nil, announcementCount: Int? = nil, heartbeatCount: Int? = nil,
    batchNumber: Int? = nil, repeatMode: String? = nil, shuffleMode: String? = nil,
    where: String? = nil, error: String? = nil, occurredAt: Date? = nil) {
    let now = occurredAt ?? Date()
    lastEvent = event; lastEventTime = now
    guard let logFilename else { return }
    let record = DJProbeRecord(time: now, event: event, device: Self.safeDeviceName(), arm: arm, style: style,
      keepAwake: keepAwake, appState: appState, catalogID: track?.catalogID ?? snapshot?.catalogID,
      title: track?.title, artist: track?.artist, album: track?.album,
      playbackStatus: snapshot?.playbackStatus, playbackTime: snapshot?.playbackTime, duration: snapshot?.duration, text: text,
      delayMilliseconds: delayMilliseconds, durationMilliseconds: durationMilliseconds, wasCutOff: wasCutOff,
      voice: voice, voiceIdentifier: voiceIdentifier, voiceQuality: voiceQuality?.rawValue, rate: rate,
      songCount: songCount, batteryLevel: batteryLevel, outputs: outputs, reason: reason,
      songCountTotal: songCountTotal, announcementCount: announcementCount, heartbeatCount: heartbeatCount,
      batchNumber: batchNumber, repeatMode: repeatMode, shuffleMode: shuffleMode, where: `where`, error: error)
    do {
      try folderAccess { folder in
        let url = folder.appendingPathComponent("Probes", isDirectory: true).appendingPathComponent(logFilename)
        _ = try DJProbeLogWriter().write(record, to: url)
      }
    }
    catch { lastError = error.localizedDescription }
  }

  private func showError(_ message: String) { lastError = message }
  private func recordSlowSessionCalls(_ calls: [Int]) {
    for milliseconds in calls {
      write("error", where: "session", error: "Audio session call took \(milliseconds) ms")
    }
  }

  private func startApplicationQueue(_ songs: [Song], onSkipped: @MainActor @Sendable (CatchupSkippedSong) -> Void) async throws {
    let batchEnd = min(10, songs.count)
    let batch = Array(songs[..<batchEnd])
    for index in 0..<min(3, batch.count) {
      let song = batch[index]
      do {
        applicationPlaybackModes = client.setApplicationPlaybackModes()
        try await client.startApplicationQueue(batch, song)
        applicationBatchIDs = batch.map(\.id.rawValue)
        applicationRemainingSongs = Array(songs.dropFirst(batch.count))
        applicationBatchNumber = 1
        applicationQueueEnded = false
        lastObservedApplicationID = nil
        return
      } catch {
        if error is CancellationError || Task.isCancelled { throw error }
        onSkipped(CatchupSkippedSong(id: song.id.rawValue, title: song.title, error: error.localizedDescription))
      }
    }
    throw DJProbeStartError(message: "None of these songs are playable in Apple Music.")
  }

  private func applicationQueueFinished(track: DJTrack?, snapshot: DJProbeSnapshot) async -> Bool {
    guard !applicationBatchIDs.isEmpty, !applicationQueueReplacementInProgress,
      !applicationQueueEnded else { return false }
    let lastID = applicationBatchIDs.last
    let isLastEntry = snapshot.catalogID == lastID
    let isStoppedAtLastEntry = isLastEntry && snapshot.playbackStatus.localizedCaseInsensitiveContains("stopped")
    let isPausedAtEnd = isLastEntry && snapshot.playbackStatus.localizedCaseInsensitiveContains("paused")
      && snapshot.duration.map { snapshot.playbackTime >= $0 - 2 } == true
    let noEntryAfterLastSong = snapshot.catalogID == nil && lastObservedApplicationID == lastID
    let wrappedToEarlierSong: Bool
    if let track, lastObservedApplicationID == lastID,
      applicationBatchIDs.count > 1,
      // A skip past the last song wraps to the first; Previous from the last song goes to the one before it.
      applicationBatchIDs.firstIndex(of: track.catalogID) == 0 {
      wrappedToEarlierSong = true
    } else {
      wrappedToEarlierSong = false
    }
    let ended = noEntryAfterLastSong || isStoppedAtLastEntry || isPausedAtEnd || wrappedToEarlierSong
    guard ended else { return false }
    applicationQueueEnded = true
    write("queueEnded", snapshot: snapshot, reason: wrappedToEarlierSong ? "wrapped" : nil)
    guard !applicationRemainingSongs.isEmpty else { return true }

    applicationQueueReplacementInProgress = true
    defer { applicationQueueReplacementInProgress = false }
    let nextBatch = Array(applicationRemainingSongs.prefix(10))
    let startingAt = nextBatch[0]
    do {
      applicationPlaybackModes = client.setApplicationPlaybackModes()
      try await client.replaceApplicationQueue(nextBatch, startingAt)
      applicationRemainingSongs = Array(applicationRemainingSongs.dropFirst(nextBatch.count))
      applicationBatchIDs = nextBatch.map(\.id.rawValue)
      applicationBatchNumber += 1
      lastObservedApplicationID = nil
      applicationQueueEnded = false
      write("queueReplaced", snapshot: snapshot, batchNumber: applicationBatchNumber,
        repeatMode: applicationPlaybackModes?.repeatMode, shuffleMode: applicationPlaybackModes?.shuffleMode)
    } catch {
      write("error", where: "queue", error: error.localizedDescription)
      showError(error.localizedDescription)
    }
    return true
  }
  private func battery() -> Double? { let value = client.batteryLevel(); return value < 0 ? nil : value }
  private static func safeDeviceName() -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    let value = UIDevice.current.name.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
    return value.isEmpty ? "device" : value
  }

  private struct DJProbeStartError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
  }
}
