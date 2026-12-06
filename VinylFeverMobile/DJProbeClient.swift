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
enum DJVoiceQuality: String, Codable, Hashable, Sendable { case premium, enhanced, defaultVoice = "default", personal }
struct DJVoice: Equatable, Identifiable, Sendable {
  var id: String
  var name: String
  var region: String
  var quality: DJVoiceQuality
  var label: String { "\(name) · \(region)" }
}

enum DJVoiceSelection {
  static func resolve(preferredID: String?, voices: [DJVoice]) -> DJVoice? {
    if let preferredID, let saved = voices.first(where: { $0.id == preferredID }) { return saved }
    if let zoe = voices.first(where: { $0.quality == .premium && $0.name.localizedCaseInsensitiveContains("Zoe") }) {
      return zoe
    }
    return voices.first(where: { $0.quality == .premium })
      ?? voices.first(where: { $0.quality == .enhanced })
      ?? voices.first(where: { $0.quality == .defaultVoice })
      ?? voices.first
  }
}

struct DJProbeSnapshot: Codable, Equatable, Sendable {
  var playbackStatus: String
  var playbackTime: Double
  var catalogID: String?
  var duration: Double? = nil
}

struct DJProbeApplicationPlaybackModes: Equatable, Sendable {
  var repeatMode: String
  var shuffleMode: String

  static let disabled = Self(repeatMode: "none", shuffleMode: "off")
}

private func djTrack(for song: Song?) -> DJTrack? {
  song.map { DJTrack(catalogID: $0.id.rawValue, title: $0.title, artist: $0.artistName,
    album: $0.albumTitle, releaseYear: $0.releaseDate.map { Calendar.current.component(.year, from: $0) }) }
}

enum DJProbeSignal: Sendable {
  case interruptionBegan(String)
  case interruptionEnded(String)
  case routeChange([String])
  case keepAwake(trigger: String, error: String?)
  case sessionSlow(Int)
}

private struct DJSessionCall: Sendable {
  var milliseconds: Int
  var error: String?
}

private actor DJAudioSession {
  func setCategory(mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) -> DJSessionCall {
    measure { try AVAudioSession.sharedInstance().setCategory(.playback, mode: mode, options: options) }
  }

  func setActive(_ active: Bool, notifyOthers: Bool = false) -> DJSessionCall {
    measure {
      try AVAudioSession.sharedInstance().setActive(active,
        options: notifyOthers ? [.notifyOthersOnDeactivation] : [])
    }
  }

  private func measure(_ operation: () throws -> Void) -> DJSessionCall {
    let start = Date()
    do {
      try operation()
      return DJSessionCall(milliseconds: Int((Date().timeIntervalSince(start) * 1_000).rounded(.up)), error: nil)
    } catch {
      return DJSessionCall(milliseconds: Int((Date().timeIntervalSince(start) * 1_000).rounded(.up)), error: error.localizedDescription)
    }
  }
}

struct DJSpeechResult: Sendable {
  var voice: String
  var voiceIdentifier: String
  var voiceQuality: DJVoiceQuality
  var rate: Float
  var startedAt: Date
  var durationMilliseconds: Int
  var wasCutOff: Bool
  var restoreError: String?
  var sessionSlowCalls: [Int]

  init(voice: String, voiceIdentifier: String = "", voiceQuality: DJVoiceQuality = .defaultVoice, rate: Float = 0.5,
    startedAt: Date, durationMilliseconds: Int, wasCutOff: Bool, restoreError: String? = nil,
    sessionSlowCalls: [Int] = []) {
    self.voice = voice
    self.voiceIdentifier = voiceIdentifier
    self.voiceQuality = voiceQuality
    self.rate = rate
    self.startedAt = startedAt
    self.durationMilliseconds = durationMilliseconds
    self.wasCutOff = wasCutOff
    self.restoreError = restoreError
    self.sessionSlowCalls = sessionSlowCalls
  }
}

@DependencyClient
struct DJProbeClient: Sendable {
  var setApplicationPlaybackModes: @MainActor @Sendable () -> DJProbeApplicationPlaybackModes = { .disabled }
  var startApplicationQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var replaceApplicationQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var stopPlayer: @MainActor @Sendable (DJProbeArm) async -> Void
  var changes: @MainActor @Sendable (DJProbeArm) -> AsyncStream<(DJTrack?, DJProbeSnapshot)> = { _ in AsyncStream { $0.finish() } }
  var snapshot: @MainActor @Sendable (DJProbeArm) -> DJProbeSnapshot = { _ in .init(playbackStatus: "unknown", playbackTime: 0) }
  var pause: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var seekToStart: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var play: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var startKeepAwake: @MainActor @Sendable () async throws -> [Int]
  var stopKeepAwake: @MainActor @Sendable () async -> [Int] = { [] }
  var speak: @MainActor @Sendable (String, DJProbeArm, Bool, String?, Float) async -> DJSpeechResult = { _, _, _, _, _ in .init(voice: "system default", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false) }
  var stopSpeaking: @MainActor @Sendable () -> Void = {}
  var voices: @MainActor @Sendable () -> [DJVoice] = { [] }
  var requestPersonalVoice: @MainActor @Sendable () async -> Bool = { false }
  var batteryLevel: @MainActor @Sendable () -> Double = { -1 }
  var outputs: @MainActor @Sendable () -> [String] = { [] }
  var signals: @MainActor @Sendable () -> AsyncStream<DJProbeSignal> = { AsyncStream { $0.finish() } }
}

private final class NotificationTokens: @unchecked Sendable {
  var values: [NSObjectProtocol] = []
  func remove(from center: NotificationCenter) { values.forEach(center.removeObserver) }
}

@MainActor
private final class DJObservationTasks {
  private var values: [Task<Void, Never>] = []
  func add(_ task: Task<Void, Never>) { values.append(task) }
  func cancel() { values.forEach { $0.cancel() } }
}

extension DJProbeClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJProbeClientKey: DependencyKey {
  typealias Value = DJProbeClient
  static let liveValue = DJProbeClient(
    setApplicationPlaybackModes: {
      let player = ApplicationMusicPlayer.shared
      player.state.repeatMode = MusicPlayer.RepeatMode.none
      player.state.shuffleMode = MusicPlayer.ShuffleMode.off
      return .disabled
    },
    startApplicationQueue: { songs, startingAt in
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: startingAt)
      try await player.play()
    },
    replaceApplicationQueue: { songs, startingAt in
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: startingAt)
      try await player.play()
    },
    stopPlayer: { arm in
      switch arm {
      case .music: SystemMusicPlayer.shared.pause()
      case .vinylFever: ApplicationMusicPlayer.shared.pause()
      }
    },
    changes: { arm in
      AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
        let tasks = DJObservationTasks()
        switch arm {
        case .music:
          let player = SystemMusicPlayer.shared
          func value() -> (DJTrack?, DJProbeSnapshot) {
            let entry = player.queue.currentEntry
            let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
            let track = djTrack(for: song)
            return (track, DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
              playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration))
          }
          continuation.yield(value())
          tasks.add(Task { @MainActor in
            for await _ in player.queue.objectWillChange.values {
              await Task.yield()
              continuation.yield(value())
            }
          })
        case .vinylFever:
          let player = ApplicationMusicPlayer.shared
          func value() -> (DJTrack?, DJProbeSnapshot) {
            let entry = player.queue.currentEntry
            let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
            let track = djTrack(for: song)
            return (track, DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
              playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration))
          }
          continuation.yield(value())
          tasks.add(Task { @MainActor in
            for await _ in player.queue.objectWillChange.values {
              await Task.yield()
              continuation.yield(value())
            }
          })
          tasks.add(Task { @MainActor in
            for await _ in player.state.objectWillChange.values {
              await Task.yield()
              continuation.yield(value())
            }
          })
        }
        continuation.onTermination = { _ in Task { @MainActor in tasks.cancel() } }
      }
    },
    snapshot: { arm in
      switch arm {
      case .music:
        let player = SystemMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime,
          catalogID: track?.catalogID, duration: song?.duration)
      case .vinylFever:
        let player = ApplicationMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJProbeSnapshot(playbackStatus: String(describing: player.state.playbackStatus), playbackTime: player.playbackTime,
          catalogID: track?.catalogID, duration: song?.duration)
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
    startKeepAwake: { try await DJAudioRuntime.shared.startKeepAwake() },
    stopKeepAwake: { await DJAudioRuntime.shared.stopKeepAwake() },
    speak: { text, arm, keepAwake, voiceID, rate in await DJAudioRuntime.shared.speak(text, arm: arm, keepAwake: keepAwake, voiceID: voiceID, rate: rate) },
    stopSpeaking: { DJAudioRuntime.shared.stopSpeaking() },
    voices: { DJAudioRuntime.shared.voices },
    requestPersonalVoice: { await DJAudioRuntime.shared.requestPersonalVoice() },
    batteryLevel: { UIDevice.current.isBatteryMonitoringEnabled = true; return Double(UIDevice.current.batteryLevel) },
    outputs: { AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue } },
    signals: { DJAudioRuntime.shared.signals() }
  )
}

extension DependencyValues {
  var djProbeClient: DJProbeClient {
    get { self[DJProbeClientKey.self] }
    set { self[DJProbeClientKey.self] = newValue }
  }
}

@DependencyClient
struct DJPlayerClient: Sendable {
  var startQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var replaceQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var stop: @MainActor @Sendable (DJProbeArm) async -> Void
  var changes: @MainActor @Sendable (DJProbeArm) -> AsyncStream<(DJTrack?, DJProbeSnapshot)> = { _ in AsyncStream { $0.finish() } }
  var snapshot: @MainActor @Sendable (DJProbeArm) -> DJProbeSnapshot = { _ in .init(playbackStatus: "unknown", playbackTime: 0) }
  var pause: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var restart: @MainActor @Sendable (DJProbeArm) async throws -> Void
  var play: @MainActor @Sendable (DJProbeArm) async throws -> Void
}

extension DJPlayerClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJPlayerClientKey: DependencyKey {
  typealias Value = DJPlayerClient
  static let liveValue: DJPlayerClient = {
    let client = DJProbeClientKey.liveValue
    return DJPlayerClient(startQueue: client.startApplicationQueue,
      replaceQueue: client.replaceApplicationQueue, stop: client.stopPlayer,
      changes: client.changes, snapshot: client.snapshot, pause: client.pause,
      restart: client.seekToStart, play: client.play)
  }()
}

extension DependencyValues {
  var djPlayerClient: DJPlayerClient {
    get { self[DJPlayerClientKey.self] }
    set { self[DJPlayerClientKey.self] = newValue }
  }
}

@DependencyClient
struct DJSpeechClient: Sendable {
  var speak: @MainActor @Sendable (String, DJProbeArm, Bool, String?, Float) async -> DJSpeechResult = { _, _, _, _, _ in
    .init(voice: "system default", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
  }
  var stop: @MainActor @Sendable () -> Void = {}
  var voices: @MainActor @Sendable () -> [DJVoice] = { [] }
}

extension DJSpeechClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJSpeechClientKey: DependencyKey {
  typealias Value = DJSpeechClient
  static let liveValue: DJSpeechClient = {
    let client = DJProbeClientKey.liveValue
    return DJSpeechClient(speak: client.speak, stop: client.stopSpeaking, voices: client.voices)
  }()
}

extension DependencyValues {
  var djSpeechClient: DJSpeechClient {
    get { self[DJSpeechClientKey.self] }
    set { self[DJSpeechClientKey.self] = newValue }
  }
}

@MainActor
private final class DJAudioRuntime: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
  static let shared = DJAudioRuntime()
  @Dependency(\.continuousClock) private var clock
  private let audioSession = DJAudioSession()
  private let synthesizer = AVSpeechSynthesizer()
  private var engine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var keepAwakeRequested = false
  private var continuation: CheckedContinuation<DJSpeechResult, Never>?
  private var speechStart: Date?
  private var speechKeepsAwake = false
  private var speechSetupError: String?
  private var speechSetupSlowCalls: [Int] = []
  private var selectedVoice = "system default"
  private var selectedVoiceIdentifier = ""
  private var selectedVoiceQuality: DJVoiceQuality = .defaultVoice
  private var selectedRate: Float = 0.5
  var voices: [DJVoice] { Self.availableVoices() }

  private static func availableVoices() -> [DJVoice] {
    let available = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }.map { voice in
      let region = voice.language.split(separator: "-").last.map(String.init) ?? voice.language
      let quality: DJVoiceQuality
      if voice.voiceTraits.contains(.isPersonalVoice) { quality = .personal }
      else {
        quality = switch voice.quality {
        case .premium: .premium
        case .enhanced: .enhanced
        default: .defaultVoice
        }
      }
      return DJVoice(id: voice.identifier, name: voice.name, region: region, quality: quality)
    }.sorted { lhs, rhs in
      let order: [DJVoiceQuality: Int] = [.premium: 0, .enhanced: 1, .defaultVoice: 2, .personal: 3]
      if order[lhs.quality] != order[rhs.quality] { return order[lhs.quality, default: 3] < order[rhs.quality, default: 3] }
      return lhs.name < rhs.name
    }
    guard available.isEmpty, let fallback = AVSpeechSynthesisVoice(language: "en-US") else { return available }
    return [DJVoice(id: fallback.identifier, name: fallback.name, region: "US", quality: .defaultVoice)]
  }

  func requestPersonalVoice() async -> Bool {
    return await withCheckedContinuation { continuation in
      AVSpeechSynthesizer.requestPersonalVoiceAuthorization { status in
        continuation.resume(returning: status == .authorized)
      }
    }
  }

  func signals() -> AsyncStream<DJProbeSignal> {
    AsyncStream { continuation in
      let center = NotificationCenter.default
      let tokens = NotificationTokens()
      tokens.values.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let reason = String(describing: note.userInfo?[AVAudioSessionInterruptionReasonKey] ?? "unknown")
        if type == .began { continuation.yield(.interruptionBegan(reason)) }
        else {
          continuation.yield(.interruptionEnded(reason))
          Task { @MainActor in self?.restartKeepAwake(trigger: "interruptionEnded", continuation: continuation) }
        }
      })
      tokens.values.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
        let changed = (note.object as AnyObject?).map(ObjectIdentifier.init)
        MainActor.assumeIsolated {
          // Only the keep-awake engine's own changes; restarting replaces it.
          guard let self, let engine = self.engine, changed == ObjectIdentifier(engine) else { return }
          self.restartKeepAwake(trigger: "engineConfigurationChange", continuation: continuation)
        }
      })
      tokens.values.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in self?.restartKeepAwake(trigger: "mediaServicesReset", continuation: continuation) }
      })
      tokens.values.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(), queue: .main) { _ in
        continuation.yield(.routeChange(AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }))
      })
      continuation.onTermination = { _ in tokens.remove(from: center) }
    }
  }

  private func restartKeepAwake(trigger: String, continuation: AsyncStream<DJProbeSignal>.Continuation) {
    guard keepAwakeRequested else { return }
    Task { @MainActor in
      let category = await audioSession.setCategory(mode: .default, options: [.mixWithOthers])
      let active = await audioSession.setActive(true)
      for call in [category, active] where call.milliseconds > 1_000 {
        continuation.yield(.sessionSlow(call.milliseconds))
      }
      do {
        if let error = category.error ?? active.error { throw DJAudioSessionError(message: error) }
        engine?.stop()
        engine = nil
        playerNode = nil
        try startSilentPlayback()
        continuation.yield(.keepAwake(trigger: trigger, error: nil))
      } catch {
        continuation.yield(.keepAwake(trigger: trigger, error: error.localizedDescription))
      }
    }
  }

  override private init() { super.init(); synthesizer.delegate = self }

  func startKeepAwake() async throws -> [Int] {
    keepAwakeRequested = true
    let category = await audioSession.setCategory(mode: .spokenAudio, options: [.mixWithOthers])
    let active = await audioSession.setActive(true)
    let slowCalls = [category, active].filter { $0.milliseconds > 1_000 }.map(\.milliseconds)
    if let error = category.error ?? active.error { throw DJAudioSessionError(message: error, slowCalls: slowCalls) }
    try startSilentPlayback()
    return slowCalls
  }

  func stopKeepAwake() async -> [Int] {
    keepAwakeRequested = false
    engine?.stop(); engine = nil; playerNode = nil
    let call = await audioSession.setActive(false, notifyOthers: true)
    return call.milliseconds > 1_000 ? [call.milliseconds] : []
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

  func speak(_ text: String, arm: DJProbeArm, keepAwake: Bool, voiceID: String?, rate: Float) async -> DJSpeechResult {
    speechSetupError = nil
    speechSetupSlowCalls = []
    synthesizer.usesApplicationAudioSession = arm == .music
    if arm == .music {
      let category = await audioSession.setCategory(mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
      let active = await audioSession.setActive(true)
      speechSetupSlowCalls = [category, active].filter { $0.milliseconds > 1_000 }.map(\.milliseconds)
      speechSetupError = category.error ?? active.error
    }
    return await withCheckedContinuation { continuation in
      self.continuation = continuation
      speechKeepsAwake = keepAwake
      speechUsesSession = arm == .music
      let catalog = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
      let selected = DJVoiceSelection.resolve(preferredID: voiceID, voices: Self.availableVoices())
      let best = catalog.first(where: { $0.identifier == selected?.id }) ?? AVSpeechSynthesisVoice(language: "en-US")
      selectedVoice = best?.name ?? "system default"
      selectedVoiceIdentifier = best?.identifier ?? ""
      selectedVoiceQuality = selected?.quality ?? .defaultVoice
      selectedRate = rate
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = best ?? AVSpeechSynthesisVoice(language: "en-US")
      utterance.rate = rate
      utterance.volume = 1
      speechStart = Date()
      synthesizer.speak(utterance)
    }
  }

  func stopSpeaking() { synthesizer.stopSpeaking(at: .immediate) }
  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    Task { @MainActor [weak self] in self?.finish(cutOff: false) }
  }
  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    Task { @MainActor [weak self] in self?.finish(cutOff: true) }
  }
  private var speechUsesSession = true
  private func finish(cutOff: Bool) {
    guard let continuation else { return }
    let start = speechStart ?? Date()
    let shouldRestoreKeepAwake = speechKeepsAwake
    let shouldUseSession = speechUsesSession
    let voice = selectedVoice
    Task { @MainActor in
      let restore = await restoreAudioSession(keepAwake: shouldRestoreKeepAwake, usesSession: shouldUseSession)
      guard self.continuation != nil else { return }
      self.continuation = nil
      continuation.resume(returning: DJSpeechResult(voice: voice, voiceIdentifier: selectedVoiceIdentifier,
        voiceQuality: selectedVoiceQuality, rate: selectedRate, startedAt: start,
        durationMilliseconds: Int(Date().timeIntervalSince(start) * 1_000), wasCutOff: cutOff,
        restoreError: restore.error ?? speechSetupError,
        sessionSlowCalls: speechSetupSlowCalls + restore.slowCalls))
    }
  }

  private func restoreAudioSession(keepAwake: Bool, usesSession: Bool) async -> (error: String?, slowCalls: [Int]) {
    guard usesSession else { return (nil, []) }
    engine?.pause()
    var slowCalls: [Int] = []
    var deactivationError: String?
    for attempt in 0...1 {
      let call = await audioSession.setActive(false, notifyOthers: true)
      if call.milliseconds > 1_000 { slowCalls.append(call.milliseconds) }
      if call.error == nil {
        deactivationError = nil
        break
      } else {
        deactivationError = call.error
        if attempt == 0 { try? await clock.sleep(for: .milliseconds(250)) }
      }
    }
    if let deactivationError {
      guard keepAwake, keepAwakeRequested else { return (deactivationError, slowCalls) }
      let category = await audioSession.setCategory(mode: .default, options: [.mixWithOthers])
      let active = await audioSession.setActive(true)
      slowCalls += [category, active].filter { $0.milliseconds > 1_000 }.map(\.milliseconds)
      do {
        if let error = category.error ?? active.error { throw DJAudioSessionError(message: error) }
        try startSilentPlayback()
      } catch { return ("\(deactivationError); keep-awake restart failed: \(error.localizedDescription)", slowCalls) }
      return (deactivationError, slowCalls)
    }
    guard keepAwake, keepAwakeRequested else { return (nil, slowCalls) }
    let category = await audioSession.setCategory(mode: .spokenAudio, options: [.mixWithOthers])
    let active = await audioSession.setActive(true)
    slowCalls += [category, active].filter { $0.milliseconds > 1_000 }.map(\.milliseconds)
    do {
      if let error = category.error ?? active.error { throw DJAudioSessionError(message: error) }
      try startSilentPlayback()
      return (nil, slowCalls)
    } catch {
      return (error.localizedDescription, slowCalls)
    }
  }
}

struct DJAudioSessionError: LocalizedError {
  var message: String
  var slowCalls: [Int] = []
  var errorDescription: String? { message }
}
