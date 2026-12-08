import Clocks
import Dependencies
import Foundation
import MusicKit
import Testing
@testable import VinylFeverMobile

@MainActor
struct DJPlaybackControllerTests {
  @Test func playNowReplacesTheQueueAndUpcomingStartsAfterTappedSong() async throws {
    let songs = try (0..<12).map { try song($0) }
    var replacements: [[String]] = []
    var modeConfigurations = 0
    let controller = withDependencies({ dependencies in
      dependencies.djSpeechClient.speak = { _, _, _, _ in .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false) }
      dependencies.djSpeechClient.stop = {}
      dependencies.djPlayerClient.configureQueueModes = { modeConfigurations += 1 }
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.changes = { _ in AsyncStream { $0.finish() } }
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    try await controller.playNow(songID: "song-3")

    #expect(replacements == [(3..<12).map { "song-\($0)" }])
    #expect(modeConfigurations == 2)
    #expect(controller.upcoming().map(\.id) == (4..<12).map { "song-\($0)" })
    controller.stop()
  }

  @Test func playNowMovesPastAnUnplayableTappedSong() async throws {
    struct Unplayable: Error {}
    let songs = try (0..<12).map { try song($0) }
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djSpeechClient.stop = {}
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, start in
        replacements.append(batch.map { $0.id.rawValue })
        if start.id.rawValue == "song-3" { throw Unplayable() }
      }
      dependencies.djPlayerClient.changes = { _ in AsyncStream { $0.finish() } }
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    try await controller.playNow(songID: "song-3")

    #expect(replacements == [(3..<12).map { "song-\($0)" }, (4..<12).map { "song-\($0)" }])
    #expect(controller.upcoming().map(\.id) == (5..<12).map { "song-\($0)" })
    controller.stop()
  }

  @Test func speechTrackerCutsOffTheOlderUtteranceAndIgnoresItsLateFinish() {
    var tracker = DJSpeechUtteranceTracker<String>()
    let firstObject = NSObject()
    let secondObject = NSObject()
    let firstID = ObjectIdentifier(firstObject)
    let secondID = ObjectIdentifier(secondObject)

    #expect(tracker.begin(firstID, value: "first") == nil)
    let interrupted = tracker.begin(secondID, value: "second")
    #expect(interrupted?.identifier == firstID)
    #expect(interrupted?.value == "first")
    #expect(tracker.finish(firstID) == nil)
    #expect(tracker.finish(secondID)?.value == "second")
  }

  @Test func shuffleReplacesTheLoadedBatchAndAnnouncesItsFirstUpcomingSong() async throws {
    let songs = try (0..<30).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    var spoken: [String] = []
    let controller = withDependencies({ dependencies in
      dependencies.djQueueShuffleClient.shuffle = { Array($0.reversed()) }
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.changes = { route in
        guard route == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djSpeechClient.speak = { text, _, _, _ in
        spoken.append(text)
        return .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<100 where spoken.isEmpty { await Task.yield() }

    controller.setShuffle(true)
    let nextID = try #require(controller.upcoming().first?.id)
    changes?.yield((track(1), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-1")))
    for _ in 0..<100 where replacements.isEmpty { await Task.yield() }

    #expect(replacements.first?.first == nextID)
    changes?.yield((track(29), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-29")))
    for _ in 0..<100 where spoken.count < 2 { await Task.yield() }
    #expect(spoken.last?.contains("Song 29") == true)
    controller.stop()
  }

  @Test func shuffleAtLoadedBatchEndStartsTheQueueUpcomingSong() async throws {
    let songs = try (0..<15).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djQueueShuffleClient.shuffle = { Array($0.reversed()) }
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.changes = { route in
        guard route == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<30 { await Task.yield() }
    changes?.yield((track(9), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-9")))
    for _ in 0..<30 { await Task.yield() }

    controller.setShuffle(true)
    let expectedNextID = try #require(controller.upcoming().first?.id)
    changes?.yield((track(9), .init(playbackStatus: "stopped", playbackTime: 180, catalogID: "song-9")))
    for _ in 0..<100 where replacements.isEmpty { await Task.yield() }

    #expect(replacements.first?.first == expectedNextID)
    controller.stop()
  }

  @Test func turningShuffleOffRestoresThePendingPlayerTrack() async throws {
    let songs = try (0..<12).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    var spoken: [String] = []
    let controller = withDependencies({ dependencies in
      dependencies.djQueueShuffleClient.shuffle = { Array($0.reversed()) }
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.changes = { route in
        guard route == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djSpeechClient.speak = { text, _, _, _ in
        spoken.append(text)
        return .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<100 where spoken.isEmpty { await Task.yield() }

    controller.setShuffle(true)
    controller.setShuffle(false)
    changes?.yield((track(1), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-1")))
    for _ in 0..<100 where spoken.count < 2 { await Task.yield() }

    #expect(replacements.isEmpty)
    #expect(spoken.last?.contains("Song 1") == true)
    controller.stop()
  }

  @Test func voiceOutputSessionStartsOnceForTheRunAndStopsWithTheDJ() async throws {
    let previous = UserDefaults.standard.string(forKey: "djVoiceOutput")
    UserDefaults.standard.set(DJVoiceOutput.withMusic.rawValue, forKey: "djVoiceOutput")
    defer {
      if let previous { UserDefaults.standard.set(previous, forKey: "djVoiceOutput") }
      else { UserDefaults.standard.removeObject(forKey: "djVoiceOutput") }
    }
    let songs = try (0..<3).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    let activations = LockedCounter()
    let deactivations = LockedCounter()
    var sharedSessionFlags: [Bool] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.changes = { route in
        guard route == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djAudioSessionClient.activate = { activations.increment() }
      dependencies.djAudioSessionClient.deactivate = { deactivations.increment() }
      dependencies.djSpeechClient.speak = { _, withMusic, _, _ in
        sharedSessionFlags.append(withMusic)
        return .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<100 where sharedSessionFlags.count < 1 { await Task.yield() }
    changes?.yield((track(1), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-1")))
    for _ in 0..<100 where sharedSessionFlags.count < 2 { await Task.yield() }
    controller.stop()
    for _ in 0..<20 where deactivations.value == 0 { await Task.yield() }

    #expect(activations.value == 1)
    #expect(sharedSessionFlags == [true, true])
    #expect(deactivations.value == 1)
  }

  @Test func naturalBatchEndStartsFollowingBatch() async throws {
    let songs = try (0..<13).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.stop = { _ in }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == PlaybackRoute.vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    await Task.yield()
    changes?.yield((track(9), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-9")))
    for _ in 0..<30 { await Task.yield() }
    changes?.yield((nil, .init(playbackStatus: "stopped", playbackTime: 180)))
    for _ in 0..<100 where replacements.isEmpty { await Task.yield() }

    #expect(replacements == [(10..<13).map { "song-\($0)" }])
    controller.stop()
  }

  @Test func skipPastLastSongWrapStartsFollowingBatch() async throws {
    let songs = try (0..<13).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.stop = { _ in }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == PlaybackRoute.vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    await Task.yield()
    changes?.yield((track(9), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-9")))
    for _ in 0..<30 { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<100 where replacements.isEmpty { await Task.yield() }

    #expect(replacements == [(10..<13).map { "song-\($0)" }])
    controller.stop()
  }

  @Test func previousFromLastSongDoesNotStartFollowingBatch() async throws {
    let songs = try (0..<13).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.stop = { _ in }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == PlaybackRoute.vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    await Task.yield()
    changes?.yield((track(9), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-9")))
    for _ in 0..<30 { await Task.yield() }
    changes?.yield((track(8), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-8")))
    for _ in 0..<100 { await Task.yield() }

    #expect(replacements.isEmpty)
    controller.stop()
  }

  @Test func playNextReplacementStartsItsOwnBatchAndHandsOffAtTheEnd() async throws {
    let songs = try (0..<13).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var replacements: [[String]] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.replaceQueue = { batch, _ in replacements.append(batch.map { $0.id.rawValue }) }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.stop = { _ in }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == PlaybackRoute.vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0])
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<20 { await Task.yield() }
    #expect(controller.playNext(songs[12]))
    changes?.yield((track(1), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-1")))
    for _ in 0..<100 where replacements.isEmpty { await Task.yield() }
    #expect(replacements.first == ["song-12", "song-1", "song-2", "song-3", "song-4", "song-5", "song-6", "song-7", "song-8", "song-9"])
    changes?.yield((track(12), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-12")))
    for _ in 0..<20 { await Task.yield() }
    changes?.yield((track(9), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-9")))
    for _ in 0..<20 { await Task.yield() }
    changes?.yield((nil, .init(playbackStatus: "stopped", playbackTime: 180)))
    for _ in 0..<100 where replacements.count < 2 { await Task.yield() }

    #expect(replacements.count == 2)
    #expect(replacements.last == ["song-10", "song-11"])
    controller.stop()
  }

  @Test func playNextOnInactiveDJRouteUsesNormalMusicPath() throws {
    let song = try song(3)
    let controller = withDependencies({ _ in }) { DJPlaybackController() }
    #expect(controller.playNext(song) == false)
  }

  @Test func longScriptSpeaksCommentaryForTheMatchingSong() async throws {
    let songs = try (0..<2).map { try song($0) }
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var spoken: [String] = []
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { text, _, _, _ in
        spoken.append(text)
        return .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start(songs, at: songs[0], script: DJScript(length: .long, lines: [
      DJScriptLine(title: "Song 0", artist: "Artist", commentary: "A staged story."),
    ]))
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    for _ in 0..<100 where spoken.isEmpty { await Task.yield() }
    changes?.yield((track(1), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-1")))
    for _ in 0..<100 where spoken.count < 2 { await Task.yield() }

    #expect(spoken == ["Song 0, by Artist. A staged story.", "Song 1, by Artist."])
    controller.stop()
  }

  @Test func playStopsAnInProgressAnnouncementAndResumesOnce() async throws {
    let song = try song(0)
    var changes: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    var speechContinuation: CheckedContinuation<Void, Never>?
    var playCount = 0
    var stopCount = 0
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.pause = { _ in }
      dependencies.djPlayerClient.restart = { _ in }
      dependencies.djPlayerClient.play = { _ in playCount += 1 }
      dependencies.djPlayerClient.changes = { arm in
        guard arm == .vinylFever else { return AsyncStream { $0.finish() } }
        return AsyncStream { changes = $0 }
      }
      dependencies.djPlayerClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 0) }
      dependencies.djSpeechClient.speak = { _, _, _, _ in
        await withCheckedContinuation { speechContinuation = $0 }
        return .init(voice: "test", startedAt: Date(), durationMilliseconds: 0, wasCutOff: true)
      }
      dependencies.djSpeechClient.stop = {
        stopCount += 1
        speechContinuation?.resume()
        speechContinuation = nil
      }
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start([song], at: song)
    while changes == nil { await Task.yield() }
    changes?.yield((track(0), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-0")))
    while speechContinuation == nil { await Task.yield() }
    try await controller.play()

    #expect(stopCount == 2)
    #expect(playCount == 1)
    controller.stop()
  }

  @Test func newMusicSongSwitchesTheObservedPlaybackRoute() async throws {
    let song = try song(0)
    var musicChanges: AsyncStream<(DJTrack?, DJPlayerSnapshot)>.Continuation?
    let controller = withDependencies({ dependencies in
      dependencies.djPlayerClient.startQueue = { _, _ in }
      dependencies.djPlayerClient.changes = { arm in
        AsyncStream { continuation in
          if arm == PlaybackRoute.music { musicChanges = continuation }
        }
      }
      dependencies.djPlayerClient.snapshot = { arm in
        .init(playbackStatus: "paused", playbackTime: 0, catalogID: arm == PlaybackRoute.music ? "old-music" : nil)
      }
      dependencies.djSpeechClient.stop = {}
      dependencies.continuousClock = TestClock()
    }) { DJPlaybackController() }

    try await controller.start([song], at: song)
    while musicChanges == nil { await Task.yield() }
    musicChanges?.yield((track(42), .init(playbackStatus: "playing", playbackTime: 1, catalogID: "song-42")))
    for _ in 0..<50 where controller.currentRoute() != .music { await Task.yield() }

    #expect(controller.currentRoute() == .music)
    controller.stop()
  }

  private func track(_ index: Int) -> DJTrack {
    DJTrack(catalogID: "song-\(index)", title: "Song \(index)", artist: "Artist", album: nil, releaseYear: nil)
  }

  private func song(_ index: Int) throws -> Song {
    let id = "song-\(index)"
    let data = try JSONSerialization.data(withJSONObject: [
      "id": id, "type": "songs",
      "attributes": ["name": id, "artistName": "Artist", "playParams": ["id": id, "kind": "song"]],
    ])
    return try JSONDecoder().decode(Song.self, from: data)
  }
}

private final class LockedCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  var value: Int { lock.withLock { count } }
  func increment() { lock.withLock { count += 1 } }
}
