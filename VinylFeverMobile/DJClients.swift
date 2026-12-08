import AVFoundation
import Combine
import Dependencies
import DependenciesMacros
import Foundation
import MusicKit
import OSLog

struct DJTrack: Equatable, Sendable {
  var catalogID: String
  var title: String
  var artist: String
  var album: String?
  var releaseYear: Int?
}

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

struct DJPlayerSnapshot: Equatable, Sendable {
  var playbackStatus: String
  var playbackTime: Double
  var catalogID: String?
  var duration: Double? = nil
}

struct UpNextSong: Equatable, Identifiable, Sendable {
  var id: String
  var title: String
  var artist: String
  var artwork: Artwork?
}

enum DJVoiceOutput: String, CaseIterable, Sendable {
  case own
  case withMusic

  static func stored(_ rawValue: String?) -> Self { rawValue.flatMap(Self.init(rawValue:)) ?? .own }
}

private func djTrack(for song: Song?) -> DJTrack? {
  song.map { DJTrack(catalogID: $0.id.rawValue, title: $0.title, artist: $0.artistName,
    album: $0.albumTitle, releaseYear: $0.releaseDate.map { Calendar.current.component(.year, from: $0) }) }
}

struct DJSpeechResult: Sendable {
  var voice: String
  var startedAt: Date
  var durationMilliseconds: Int
  var wasCutOff: Bool
}

struct DJSpeechUtteranceTracker<Value> {
  struct Pending {
    var identifier: ObjectIdentifier
    var value: Value
  }

  private(set) var pending: Pending?

  mutating func begin(_ identifier: ObjectIdentifier, value: Value) -> Pending? {
    let previous = pending
    pending = Pending(identifier: identifier, value: value)
    return previous
  }

  mutating func finish(_ identifier: ObjectIdentifier) -> Pending? {
    guard pending?.identifier == identifier else { return nil }
    defer { pending = nil }
    return pending
  }
}

@DependencyClient
struct DJPlayerClient: Sendable {
  var configureQueueModes: @MainActor @Sendable () -> Void = {}
  var startQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var replaceQueue: @MainActor @Sendable ([Song], Song) async throws -> Void
  var stop: @MainActor @Sendable (PlaybackRoute) async -> Void
  var changes: @MainActor @Sendable (PlaybackRoute) -> AsyncStream<(DJTrack?, DJPlayerSnapshot)> = { _ in AsyncStream { $0.finish() } }
  var snapshot: @MainActor @Sendable (PlaybackRoute) -> DJPlayerSnapshot = { _ in .init(playbackStatus: "unknown", playbackTime: 0, catalogID: nil, duration: nil) }
  var pause: @MainActor @Sendable (PlaybackRoute) async throws -> Void
  var restart: @MainActor @Sendable (PlaybackRoute) async throws -> Void
  var play: @MainActor @Sendable (PlaybackRoute) async throws -> Void
}

extension DJPlayerClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJPlayerClientKey: DependencyKey {
  typealias Value = DJPlayerClient
  static let liveValue = DJPlayerClient(
    configureQueueModes: {
      ApplicationMusicPlayer.shared.state.repeatMode = .none
      ApplicationMusicPlayer.shared.state.shuffleMode = .off
    },
    startQueue: { songs, startingAt in
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: startingAt)
      try await player.play()
    },
    replaceQueue: { songs, startingAt in
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(for: songs, startingAt: startingAt)
      try await player.play()
    },
    stop: { route in
      if route == .vinylFever { ApplicationMusicPlayer.shared.pause() }
      else { SystemMusicPlayer.shared.pause() }
    },
    changes: { route in
      AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
        switch route {
        case .music:
          let player = SystemMusicPlayer.shared
          func value() -> (DJTrack?, DJPlayerSnapshot) {
            let entry = player.queue.currentEntry
            let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
            let track = djTrack(for: song)
            return (track, DJPlayerSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
              playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration))
          }
          continuation.yield(value())
          let task = Task { @MainActor in
            for await _ in Publishers.Merge(player.queue.objectWillChange, player.state.objectWillChange).values {
              await Task.yield()
              continuation.yield(value())
            }
          }
          continuation.onTermination = { _ in task.cancel() }
        case .vinylFever:
          let player = ApplicationMusicPlayer.shared
          func value() -> (DJTrack?, DJPlayerSnapshot) {
            let entry = player.queue.currentEntry
            let song: Song? = if case let .song(value)? = entry?.item { value } else { nil }
            let track = djTrack(for: song)
            return (track, DJPlayerSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
              playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration))
          }
          continuation.yield(value())
          let task = Task { @MainActor in
            for await _ in Publishers.Merge(player.queue.objectWillChange, player.state.objectWillChange).values {
              await Task.yield()
              continuation.yield(value())
            }
          }
          continuation.onTermination = { _ in task.cancel() }
        }
      }
    },
    snapshot: { route in
      switch route {
      case .music:
        let player = SystemMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJPlayerSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
          playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration)
      case .vinylFever:
        let player = ApplicationMusicPlayer.shared
        let song: Song? = if case let .song(song)? = player.queue.currentEntry?.item { song } else { nil }
        let track = djTrack(for: song)
        return DJPlayerSnapshot(playbackStatus: String(describing: player.state.playbackStatus),
          playbackTime: player.playbackTime, catalogID: track?.catalogID, duration: song?.duration)
      }
    },
    pause: { route in
      if route == .vinylFever { ApplicationMusicPlayer.shared.pause() } else { SystemMusicPlayer.shared.pause() }
    },
    restart: { route in
      if route == .vinylFever { ApplicationMusicPlayer.shared.restartCurrentEntry() } else { SystemMusicPlayer.shared.restartCurrentEntry() }
    },
    play: { route in
      if route == .vinylFever { try await ApplicationMusicPlayer.shared.play() } else { try await SystemMusicPlayer.shared.play() }
    }
  )
}

extension DependencyValues {
  var djPlayerClient: DJPlayerClient {
    get { self[DJPlayerClientKey.self] }
    set { self[DJPlayerClientKey.self] = newValue }
  }
}

@DependencyClient
struct DJQueueShuffleClient: Sendable {
  var shuffle: @Sendable ([String]) -> [String] = { $0.shuffled() }
}

extension DJQueueShuffleClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJQueueShuffleClientKey: DependencyKey {
  typealias Value = DJQueueShuffleClient
  static let liveValue = DJQueueShuffleClient()
}

extension DependencyValues {
  var djQueueShuffleClient: DJQueueShuffleClient {
    get { self[DJQueueShuffleClientKey.self] }
    set { self[DJQueueShuffleClientKey.self] = newValue }
  }
}

private enum DJAudioSession {
  static func activate() async throws {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
          try AVAudioSession.sharedInstance().setActive(true)
          continuation.resume()
        } catch { continuation.resume(throwing: error) }
      }
    }
  }

  static func deactivate() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        continuation.resume()
      }
    }
  }
}

@DependencyClient
struct DJSpeechClient: Sendable {
  var voices: @MainActor @Sendable () -> [DJVoice] = { [] }
  var requestPersonalVoice: @MainActor @Sendable () async -> Bool = { false }
  var speak: @MainActor @Sendable (String, Bool, String?, Float) async -> DJSpeechResult = { _, _, _, _ in
    .init(voice: "system default", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
  }
  var stop: @MainActor @Sendable () -> Void = {}
}

extension DJSpeechClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJSpeechClientKey: DependencyKey {
  typealias Value = DJSpeechClient
  static let liveValue: DJSpeechClient = {
    return DJSpeechClient(voices: { DJAudioRuntime.shared.voices }, requestPersonalVoice: { await DJAudioRuntime.shared.requestPersonalVoice() },
      speak: { text, usesSharedSession, voice, rate in
        await DJAudioRuntime.shared.speak(text, usesSharedSession: usesSharedSession, voiceID: voice, rate: rate)
      },
      stop: { DJAudioRuntime.shared.stopSpeaking() })
  }()
}

extension DependencyValues {
  var djSpeechClient: DJSpeechClient {
    get { self[DJSpeechClientKey.self] }
    set { self[DJSpeechClientKey.self] = newValue }
  }
}

@DependencyClient
struct DJAudioSessionClient: Sendable {
  var activate: @Sendable () async throws -> Void = {}
  var deactivate: @Sendable () async -> Void = {}
}

extension DJAudioSessionClient: TestDependencyKey { static var testValue: Self { Self() } }
private enum DJAudioSessionClientKey: DependencyKey {
  typealias Value = DJAudioSessionClient
  static let liveValue = DJAudioSessionClient(
    activate: { try await DJAudioSession.activate() },
    deactivate: { await DJAudioSession.deactivate() }
  )
}

extension DependencyValues {
  var djAudioSessionClient: DJAudioSessionClient {
    get { self[DJAudioSessionClientKey.self] }
    set { self[DJAudioSessionClientKey.self] = newValue }
  }
}

@MainActor
private final class DJAudioRuntime: NSObject, AVSpeechSynthesizerDelegate {
  static let shared = DJAudioRuntime()
  private let synthesizer = AVSpeechSynthesizer()
  private struct PendingSpeech {
    var continuation: CheckedContinuation<DJSpeechResult, Never>
    var startedAt: Date
    var voice: String
  }
  private var speechTracker = DJSpeechUtteranceTracker<PendingSpeech>()

  var voices: [DJVoice] {
    AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }.map { voice in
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
      let rank: [DJVoiceQuality: Int] = [.premium: 0, .enhanced: 1, .defaultVoice: 2, .personal: 3]
      if rank[lhs.quality] != rank[rhs.quality] { return rank[lhs.quality, default: 3] < rank[rhs.quality, default: 3] }
      return lhs.name < rhs.name
    }
  }

  override private init() { super.init(); synthesizer.delegate = self }

  func requestPersonalVoice() async -> Bool {
    return await withCheckedContinuation { continuation in
      AVSpeechSynthesizer.requestPersonalVoiceAuthorization { status in continuation.resume(returning: status == .authorized) }
    }
  }

  func speak(_ text: String, usesSharedSession: Bool, voiceID: String?, rate: Float) async -> DJSpeechResult {
    return await withCheckedContinuation { continuation in
      let selected = DJVoiceSelection.resolve(preferredID: voiceID, voices: voices)
      let voice = selected.flatMap { id in AVSpeechSynthesisVoice.speechVoices().first { $0.identifier == id.id } }
        ?? AVSpeechSynthesisVoice(language: "en-US")
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = voice
      utterance.rate = rate
      let identifier = ObjectIdentifier(utterance)
      let priorSpeech = speechTracker.begin(identifier, value: PendingSpeech(continuation: continuation,
        startedAt: Date(), voice: voice?.name ?? "system default"))
      if let priorSpeech {
        synthesizer.stopSpeaking(at: .immediate)
        resume(priorSpeech.value, cutOff: true)
      }
      synthesizer.usesApplicationAudioSession = usesSharedSession
      synthesizer.speak(utterance)
    }
  }

  func stopSpeaking() { synthesizer.stopSpeaking(at: .immediate) }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let identifier = ObjectIdentifier(utterance)
    Task { @MainActor [weak self] in self?.finish(identifier, cutOff: false) }
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    let identifier = ObjectIdentifier(utterance)
    Task { @MainActor [weak self] in self?.finish(identifier, cutOff: true) }
  }

  private func finish(_ identifier: ObjectIdentifier, cutOff: Bool) {
    guard let pendingSpeech = speechTracker.finish(identifier) else { return }
    resume(pendingSpeech.value, cutOff: cutOff)
  }

  private func resume(_ pendingSpeech: PendingSpeech, cutOff: Bool) {
    pendingSpeech.continuation.resume(returning: DJSpeechResult(voice: pendingSpeech.voice,
      startedAt: pendingSpeech.startedAt,
      durationMilliseconds: Int(Date().timeIntervalSince(pendingSpeech.startedAt) * 1_000), wasCutOff: cutOff))
  }
}
