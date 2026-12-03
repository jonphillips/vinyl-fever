import AVFoundation
import Dependencies
import DependenciesMacros
import Foundation
import MusicKit
import UIKit

struct DJTrack: Equatable, Sendable {
  var catalogID: String
  var title: String
  var artist: String
  var album: String?
  var releaseYear: Int?
}

enum DJProbeArm: String, CaseIterable, Codable, Sendable { case music, vinylFever }
enum DJProbeStyle: String, CaseIterable, Codable, Sendable { case overIntro, pauseThenPlay }

struct DJProbeSnapshot: Codable, Equatable, Sendable {
  var playbackStatus: String
  var playbackTime: Double
  var catalogID: String?
}

private func djTrack(for song: Song?) -> DJTrack? {
  song.map { DJTrack(catalogID: $0.id.rawValue, title: $0.title, artist: $0.artistName,
    album: $0.albumTitle, releaseYear: $0.releaseDate.map { Calendar.current.component(.year, from: $0) }) }
}

enum DJProbeSignal: Sendable {
  case interruptionBegan(String)
  case interruptionEnded(String)
  case routeChange([String])
}

struct DJSpeechResult: Sendable {
  var voice: String
  var startedAt: Date
  var durationMilliseconds: Int
  var wasCutOff: Bool
  var restoreError: String?

  init(voice: String, startedAt: Date, durationMilliseconds: Int, wasCutOff: Bool, restoreError: String? = nil) {
    self.voice = voice
    self.startedAt = startedAt
    self.durationMilliseconds = durationMilliseconds
    self.wasCutOff = wasCutOff
    self.restoreError = restoreError
  }
}

@DependencyClient
struct DJProbeClient: Sendable {
  var startApplicationPlayer: @MainActor @Sendable ([Song]) async throws -> Void
  var stopPlayer: @MainActor @Sendable (DJProbeArm) async -> Void
  var changes: @MainActor @Sendable (DJProbeArm) -> AsyncStream<(DJTrack?, DJProbeSnapshot)> = { _ in AsyncStream { $0.finish() } }
  var snapshot: @MainActor @Sendable (DJProbeArm) -> DJProbeSnapshot = { _ in .init(playbackStatus: "unknown", playbackTime: 0) }
  var pause: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var seekToStart: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var play: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var startKeepAwake: @MainActor @Sendable () throws -> Void
  var stopKeepAwake: @MainActor @Sendable () -> Void
  var speak: @MainActor @Sendable (String, Bool) async -> DJSpeechResult = { _, _ in .init(voice: "system default", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false) }
  var stopSpeaking: @MainActor @Sendable () -> Void = {}
  var voiceName: @MainActor @Sendable () -> String = { "system default" }
  var batteryLevel: @MainActor @Sendable () -> Double = { -1 }
  var outputs: @MainActor @Sendable () -> [String] = { [] }
  var signals: @MainActor @Sendable () -> AsyncStream<DJProbeSignal> = { AsyncStream { $0.finish() } }
}

private final class NotificationTokens: @unchecked Sendable {
  var values: [NSObjectProtocol] = []
  func remove(from center: NotificationCenter) { values.forEach(center.removeObserver) }
}

extension DJProbeClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJProbeClientKey: DependencyKey {
  typealias Value = DJProbeClient
  static let liveValue = DJProbeClient(
    startApplicationPlayer: { songs in
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: songs.first)
      try await player.play()
    },
    stopPlayer: { arm in
      switch arm {
      case .music: SystemMusicPlayer.shared.pause()
      case .vinylFever: ApplicationMusicPlayer.shared.pause()
      }
    },
    changes: { arm in
      AsyncStream { continuation in
        let task = Task { @MainActor in
          switch arm {
          case .music:
            let player = SystemMusicPlayer.shared
            func value() -> (DJTrack?, DJProbeSnapshot) {
              let entry = player.queue.currentEntry
              let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
              let track = djTrack(for: song)
              return (track, DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime, catalogID: track?.catalogID))
            }
            continuation.yield(value())
            for await _ in player.queue.objectWillChange.values { await Task.yield(); continuation.yield(value()) }
          case .vinylFever:
            let player = ApplicationMusicPlayer.shared
            func value() -> (DJTrack?, DJProbeSnapshot) {
              let entry = player.queue.currentEntry
              let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
              let track = djTrack(for: song)
              return (track, DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime, catalogID: track?.catalogID))
            }
            continuation.yield(value())
            for await _ in player.queue.objectWillChange.values { await Task.yield(); continuation.yield(value()) }
          }
        }
        continuation.onTermination = { _ in task.cancel() }
      }
    },
    snapshot: { arm in
      switch arm {
      case .music:
        let player = SystemMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime,
          catalogID: track?.catalogID)
      case .vinylFever:
        let player = ApplicationMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime,
          catalogID: track?.catalogID)
      }
    },
    pause: { arm in
      switch arm { case .music: SystemMusicPlayer.shared.pause(); case .vinylFever: ApplicationMusicPlayer.shared.pause() }
    },
    seekToStart: { arm in
      switch arm { case .music: SystemMusicPlayer.shared.restartCurrentEntry(); case .vinylFever: ApplicationMusicPlayer.shared.restartCurrentEntry() }
    },
    play: { arm in
      switch arm { case .music: try await SystemMusicPlayer.shared.play(); case .vinylFever: try await ApplicationMusicPlayer.shared.play() }
    },
    startKeepAwake: { try DJAudioRuntime.shared.startKeepAwake() },
    stopKeepAwake: { DJAudioRuntime.shared.stopKeepAwake() },
    speak: { text, keepAwake in await DJAudioRuntime.shared.speak(text, keepAwake: keepAwake) },
    stopSpeaking: { DJAudioRuntime.shared.stopSpeaking() },
    voiceName: { DJAudioRuntime.shared.voiceName },
    batteryLevel: { UIDevice.current.isBatteryMonitoringEnabled = true; return Double(UIDevice.current.batteryLevel) },
    outputs: { AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue } },
    signals: {
      AsyncStream { continuation in
        let center = NotificationCenter.default
        let tokens = NotificationTokens()
        tokens.values.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main) { note in
          guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
          let reason = String(describing: note.userInfo?[AVAudioSessionInterruptionReasonKey] ?? "unknown")
          continuation.yield(type == .began ? .interruptionBegan(reason) : .interruptionEnded(reason))
        })
        tokens.values.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(), queue: .main) { _ in
          continuation.yield(.routeChange(AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }))
        })
        continuation.onTermination = { _ in tokens.remove(from: center) }
      }
    }
  )
}

extension DependencyValues {
  var djProbeClient: DJProbeClient {
    get { self[DJProbeClientKey.self] }
    set { self[DJProbeClientKey.self] = newValue }
  }
}

@MainActor
private final class DJAudioRuntime: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
  static let shared = DJAudioRuntime()
  @Dependency(\.continuousClock) private var clock
  private let synthesizer = AVSpeechSynthesizer()
  private var engine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var keepAwakeRequested = false
  private var continuation: CheckedContinuation<DJSpeechResult, Never>?
  private var speechStart: Date?
  private var speechKeepsAwake = false
  private var selectedVoice = "system default"
  var voiceName: String {
    let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
    return (voices.first(where: { $0.quality == .premium }) ?? voices.first(where: { $0.quality == .enhanced }))?.name
      ?? AVSpeechSynthesisVoice(language: "en-US")?.name ?? "system default"
  }

  override private init() { super.init(); synthesizer.delegate = self }

  func startKeepAwake() throws {
    keepAwakeRequested = true
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
    try session.setActive(true)
    try startSilentPlayback()
  }

  func stopKeepAwake() {
    keepAwakeRequested = false
    engine?.stop(); engine = nil; playerNode = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func startSilentPlayback() throws {
    if engine == nil {
      let engine = AVAudioEngine()
      let node = AVAudioPlayerNode()
      engine.attach(node)
      let format = engine.mainMixerNode.outputFormat(forBus: 0)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
      buffer.frameLength = 4_800
      if let channels = buffer.floatChannelData {
        for channel in 0..<Int(format.channelCount) {
          channels[channel].initialize(repeating: 0, count: Int(buffer.frameLength))
        }
      }
      engine.connect(node, to: engine.mainMixerNode, format: format)
      node.scheduleBuffer(buffer, at: nil, options: .loops)
      self.engine = engine
      self.playerNode = node
    }
    guard let engine, let playerNode else { return }
    if !engine.isRunning { try engine.start() }
    playerNode.play()
  }

  func speak(_ text: String, keepAwake: Bool) async -> DJSpeechResult {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      speechKeepsAwake = keepAwake
      let session = AVAudioSession.sharedInstance()
      try? session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
      try? session.setActive(true)
      let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
      let best = voices.first(where: { $0.quality == .premium }) ?? voices.first(where: { $0.quality == .enhanced })
      selectedVoice = best?.name ?? AVSpeechSynthesisVoice(language: "en-US")?.name ?? "system default"
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = best ?? AVSpeechSynthesisVoice(language: "en-US")
      utterance.volume = 1
      speechStart = Date()
      synthesizer.speak(utterance)
    }
  }

  func stopSpeaking() { synthesizer.stopSpeaking(at: .immediate) }
  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { finish(cutOff: false) }
  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { finish(cutOff: true) }
  private func finish(cutOff: Bool) {
    guard let continuation else { return }
    let start = speechStart ?? Date()
    let shouldRestoreKeepAwake = speechKeepsAwake
    let voice = selectedVoice
    Task { @MainActor in
      let restoreError = await restoreAudioSession(keepAwake: shouldRestoreKeepAwake)
      guard self.continuation != nil else { return }
      self.continuation = nil
      continuation.resume(returning: DJSpeechResult(voice: voice, startedAt: start,
        durationMilliseconds: Int(Date().timeIntervalSince(start) * 1_000), wasCutOff: cutOff,
        restoreError: restoreError))
    }
  }

  private func restoreAudioSession(keepAwake: Bool) async -> String? {
    engine?.pause()
    let session = AVAudioSession.sharedInstance()
    var deactivationError: Error?
    for attempt in 0...1 {
      do {
        try session.setActive(false, options: .notifyOthersOnDeactivation)
        deactivationError = nil
        break
      } catch {
        deactivationError = error
        if attempt == 0 { try? await clock.sleep(for: .milliseconds(250)) }
      }
    }
    if let deactivationError { return deactivationError.localizedDescription }
    guard keepAwake, keepAwakeRequested else { return nil }
    do {
      try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
      try session.setActive(true)
      try startSilentPlayback()
      return nil
    } catch {
      return error.localizedDescription
    }
  }
}
