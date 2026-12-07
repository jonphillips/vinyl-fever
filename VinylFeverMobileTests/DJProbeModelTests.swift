import Clocks
import Dependencies
import Foundation
import MusicKit
import Testing
@testable import VinylFeverMobile

@MainActor
struct DJProbeModelTests {
  @Test func songChangesAnnounceOnceAndPauseStyleOrdersActions() async throws {
    let song = try testSong()
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var actions: [String] = []
    let temporaryFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.pause = { _ in actions.append("pause") }
      dependencies.djProbeClient.seekToStart = { _ in actions.append("seek") }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in actions.append("speak"); return .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false) }
      dependencies.djProbeClient.play = { _ in actions.append("play") }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(temporaryFolder) })
    }
    model.style = .pauseThenPlay
    await model.start()
    while continuation == nil { await Task.yield() }
    let track = DJTrack(catalogID: song.id.rawValue, title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<20 where model.announcementCount == 0 { await Task.yield() }
    #expect(model.songCount == 1)
    #expect(model.announcementCount == 1)
    #expect(actions == ["pause", "seek", "speak", "play"])
    let logURL = try #require(FileManager.default.contentsOfDirectory(at: temporaryFolder.appendingPathComponent("Probes"), includingPropertiesForKeys: nil).first)
    let events = try String(contentsOf: logURL, encoding: .utf8).split(separator: "\n").compactMap { line -> String? in
      guard let data = line.data(using: .utf8),
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
      return object["event"] as? String
    }
    let steps = ["paused", "seeked", "speechStarted", "speechFinished", "resumed"]
    let stepPositions = steps.compactMap { events.firstIndex(of: $0) }
    #expect(stepPositions.count == steps.count)
    #expect(stepPositions == stepPositions.sorted())
    model.stop()
  }

  @Test func heartbeatRunsEveryThirtySecondsAndStopCancelsIt() async throws {
    let clock = TestClock()
    let song = try testSong()
    let temporaryFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var stoppedKeepAwake = 0
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.changes = { _ in AsyncStream { _ in } }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.djProbeClient.stopKeepAwake = { stoppedKeepAwake += 1; return [] }
      dependencies.djProbeClient.snapshot = { _ in .init(playbackStatus: "playing", playbackTime: 30) }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(temporaryFolder) })
    }
    await model.start()
    await clock.advance(by: .seconds(30))
    #expect(model.heartbeatCount == 1)
    model.stop()
    await clock.advance(by: .seconds(60))
    #expect(model.heartbeatCount == 1)
    #expect(stoppedKeepAwake == 1)
  }

  @Test func newerSongStopsSpeechAndIsAnnounced() async throws {
    let songs = try [testSong(), testSong(id: "song-2", title: "Second")]
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var firstSpeech: CheckedContinuation<DJSpeechResult, Never>?
    var speechCount = 0
    var stopCount = 0
    let temporaryFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        speechCount += 1
        if speechCount == 1 {
          return await withCheckedContinuation { firstSpeech = $0 }
        }
        return .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false)
      }
      dependencies.djProbeClient.stopSpeaking = {
        stopCount += 1
        firstSpeech?.resume(returning: .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: true))
        firstSpeech = nil
      }
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(temporaryFolder) })
    }
    await model.start()
    while continuation == nil { await Task.yield() }
    let first = DJTrack(catalogID: "song-1", title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    let second = DJTrack(catalogID: "song-2", title: "Second", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((first, .init(playbackStatus: "playing", playbackTime: 0, catalogID: first.catalogID)))
    while speechCount == 0 { await Task.yield() }
    continuation?.yield((second, .init(playbackStatus: "playing", playbackTime: 0, catalogID: second.catalogID)))
    for _ in 0..<30 where model.announcementCount < 2 { await Task.yield() }
    #expect(stopCount == 1)
    #expect(speechCount == 2)
    #expect(model.songCount == 2)
    #expect(model.announcementCount == 2)
    model.stop()
  }

  @Test func interruptedPauseStyleSpeechResumesPlayback() async throws {
    let song = try testSong()
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var actions: [String] = []
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.pause = { _ in actions.append("pause") }
      dependencies.djProbeClient.seekToStart = { _ in actions.append("seek") }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        actions.append("speak")
        return .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: true)
      }
      dependencies.djProbeClient.play = { _ in actions.append("play") }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    model.style = .pauseThenPlay
    await model.start()
    while continuation == nil { await Task.yield() }
    let track = DJTrack(catalogID: song.id.rawValue, title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<30 where model.announcementCount == 0 { await Task.yield() }
    #expect(actions == ["pause", "seek", "speak", "play"])
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func failedUnduckRestoreIsLogged() async throws {
    let song = try testSong()
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false, restoreError: "session busy")
      }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    await model.start()
    while continuation == nil { await Task.yield() }
    let track = DJTrack(catalogID: song.id.rawValue, title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<30 where model.lastError == nil { await Task.yield() }
    let directory = root.appendingPathComponent("Probes")
    let url = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    #expect(lines.contains { $0.contains("\"event\":\"error\"") && $0.contains("\"where\":\"unduck\"") && $0.contains("session busy") })
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func keepAwakeDefaultFollowsPlayerArm() {
    let model = DJProbeModel()
    #expect(model.keepAwake)
    model.arm = .vinylFever
    #expect(!model.keepAwake)
    model.arm = .music
    #expect(model.keepAwake)
  }

  @Test func applicationPlayerSpeechNeverTouchesAudioSession() async throws {
    let song = try testSong()
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var sessionCallCount = 0
    var spokenArm: DJProbeArm?
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in }
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.startKeepAwake = { sessionCallCount += 1; return [] }
      dependencies.djProbeClient.stopKeepAwake = { sessionCallCount += 1; return [] }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, arm, _, _, _ in
        spokenArm = arm
        return .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false)
      }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    #expect(!model.keepAwake)
    await model.start()
    while continuation == nil { await Task.yield() }
    let track = DJTrack(catalogID: song.id.rawValue, title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<30 where model.announcementCount == 0 { await Task.yield() }
    #expect(spokenArm == .vinylFever)
    #expect(sessionCallCount == 0)
    #expect(model.lastError == nil)
    model.stop()
    #expect(sessionCallCount == 0)
    try? FileManager.default.removeItem(at: root)
  }

  @Test func applicationPlayerStartsAndReplacesQueuesWithoutInserting() async throws {
    let songs = try (0..<13).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var startedQueues: [[String]] = []
    var startingIDs: [String] = []
    var replacedQueues: [[String]] = []
    var insertedCount = 0
    var modeSetCount = 0
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.playlistMusicClient.appendSongs = { _ in insertedCount += 1 }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.startApplicationQueue = { queue, startingAt in
        startedQueues.append(queue.map(\.id.rawValue))
        startingIDs.append(startingAt.id.rawValue)
        if startingAt.id.rawValue == "song-0" { throw NSError(domain: "start", code: 1) }
      }
      dependencies.djProbeClient.setApplicationPlaybackModes = {
        modeSetCount += 1
        return .disabled
      }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in
        replacedQueues.append(queue.map(\.id.rawValue))
      }
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    #expect(startedQueues.map(\.count) == [10, 10])
    #expect(startingIDs == ["song-0", "song-1"])
    #expect(modeSetCount == 2)
    while continuation == nil { await Task.yield() }
    let finalTrack = DJTrack(catalogID: "song-9", title: "Song 9", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((finalTrack, .init(playbackStatus: "paused", playbackTime: 179, catalogID: "song-9", duration: 180)))
    for _ in 0..<30 where replacedQueues.isEmpty { await Task.yield() }
    #expect(replacedQueues == [["song-10", "song-11", "song-12"]])
    #expect(modeSetCount == 3)
    #expect(insertedCount == 0)
    let logURL = try #require(FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Probes"), includingPropertiesForKeys: nil).first)
    let log = try String(contentsOf: logURL, encoding: .utf8)
    #expect(log.contains("\"event\":\"error\"") && log.contains("\"where\":\"start\"") && log.contains("song-0"))
    #expect(log.contains("\"event\":\"queueEnded\"") && log.contains("\"duration\":180"))
    #expect(log.contains("\"event\":\"queueReplaced\"") && log.contains("\"batchNumber\":2"))
    #expect(log.contains("\"event\":\"start\"") && log.contains("\"repeatMode\":\"none\"")
      && log.contains("\"shuffleMode\":\"off\""))
    #expect(log.contains("\"event\":\"queueReplaced\"") && log.contains("\"repeatMode\":\"none\"")
      && log.contains("\"shuffleMode\":\"off\""))
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func applicationPlayerTreatsLastSongWrapAsBatchEnd() async throws {
    let songs = try (0..<13).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var replacedQueues: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 1, wasCutOff: false)
      }
      dependencies.continuousClock = TestClock()
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    while continuation == nil { await Task.yield() }
    let wrappedTrack = DJTrack(catalogID: "song-9", title: "Song 9", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((wrappedTrack, .init(playbackStatus: "playing", playbackTime: 179,
      catalogID: "song-9", duration: 180)))
    for _ in 0..<20 { await Task.yield() }
    let earlierTrack = DJTrack(catalogID: "song-0", title: "Song 0", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((earlierTrack, .init(playbackStatus: "playing", playbackTime: 1,
      catalogID: "song-0", duration: 180)))
    for _ in 0..<30 where replacedQueues.isEmpty { await Task.yield() }
    #expect(replacedQueues == [["song-10", "song-11", "song-12"]])
    let logURL = try #require(FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Probes"), includingPropertiesForKeys: nil).first)
    let log = try String(contentsOf: logURL, encoding: .utf8)
    #expect(log.contains("\"event\":\"queueEnded\"") && log.contains("\"reason\":\"wrapped\""))
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func applicationPlayerBackwardSkipBeforeLastSongDoesNotReplaceQueue() async throws {
    let songs = try (0..<13).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var replacedQueues: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.continuousClock = TestClock()
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    while continuation == nil { await Task.yield() }
    let fifthTrack = DJTrack(catalogID: "song-4", title: "Song 4", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((fifthTrack, .init(playbackStatus: "playing", playbackTime: 100,
      catalogID: "song-4", duration: 180)))
    for _ in 0..<20 { await Task.yield() }
    let thirdTrack = DJTrack(catalogID: "song-2", title: "Song 2", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((thirdTrack, .init(playbackStatus: "playing", playbackTime: 1,
      catalogID: "song-2", duration: 180)))
    for _ in 0..<30 { await Task.yield() }
    #expect(replacedQueues.isEmpty)
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func applicationPlayerPreviousFromLastSongDoesNotReplaceQueue() async throws {
    let songs = try (0..<13).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var replacedQueues: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.continuousClock = TestClock()
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    while continuation == nil { await Task.yield() }
    let fifthTrack = DJTrack(catalogID: "song-9", title: "Song 9", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((fifthTrack, .init(playbackStatus: "playing", playbackTime: 100,
      catalogID: "song-9", duration: 180)))
    for _ in 0..<20 { await Task.yield() }
    let thirdTrack = DJTrack(catalogID: "song-8", title: "Song 8", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((thirdTrack, .init(playbackStatus: "playing", playbackTime: 1,
      catalogID: "song-8", duration: 180)))
    for _ in 0..<30 { await Task.yield() }
    #expect(replacedQueues.isEmpty)
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func deliberatePauseAtStartOfLastSongDoesNotReplaceQueue() async throws {
    let songs = try (0..<11).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var replacedQueues: [[String]] = []
    let finalTrack = DJTrack(catalogID: "song-9", title: "Song 9", artist: "Artist", album: nil, releaseYear: nil)
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.pause = { _ in
        continuation?.yield((finalTrack, .init(playbackStatus: "paused", playbackTime: 0,
          catalogID: "song-9", duration: 180)))
      }
      dependencies.djProbeClient.seekToStart = { _ in }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false)
      }
      dependencies.djProbeClient.play = { _ in }
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    model.style = .pauseThenPlay
    await model.start()
    while continuation == nil { await Task.yield() }
    continuation?.yield((finalTrack, .init(playbackStatus: "playing", playbackTime: 20,
      catalogID: "song-9", duration: 180)))
    for _ in 0..<30 where model.announcementCount == 0 { await Task.yield() }
    #expect(model.announcementCount == 1)
    #expect(replacedQueues.isEmpty)
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func userPauseMidSongDoesNotReplaceQueue() async throws {
    let songs = try (0..<11).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    var replacedQueues: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, _, _ in
        .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false)
      }
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    while continuation == nil { await Task.yield() }
    let finalTrack = DJTrack(catalogID: "song-9", title: "Song 9", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((finalTrack, .init(playbackStatus: "paused", playbackTime: 50,
      catalogID: "song-9", duration: 180)))
    for _ in 0..<20 { await Task.yield() }
    #expect(replacedQueues.isEmpty)
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func heartbeatReplacesQueueWhenEndedStateIsNotStreamed() async throws {
    let songs = try (0..<11).map { try testSong(id: "song-\($0)", title: "Song \($0)") }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let clock = TestClock()
    var replacedQueues: [[String]] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.continuousClock = clock
      dependencies.djProbeClient.startApplicationQueue = { _, _ in }
      dependencies.djProbeClient.replaceApplicationQueue = { queue, _ in replacedQueues.append(queue.map(\.id.rawValue)) }
      dependencies.djProbeClient.changes = { _ in AsyncStream { _ in } }
      dependencies.djProbeClient.snapshot = { _ in .init(playbackStatus: "paused", playbackTime: 179,
        catalogID: "song-9", duration: 180) }
    }) {
      DJProbeModel(loadSongs: { songs }, folderAccess: { body in try body(root) })
    }
    model.arm = .vinylFever
    await model.start()
    await clock.advance(by: .seconds(30))
    for _ in 0..<30 where replacedQueues.isEmpty { await Task.yield() }
    #expect(replacedQueues == [["song-10"]])
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func savedVoiceIsUsedAndMissingVoiceFallsBack() async throws {
    let song = try testSong()
    let voices = [
      DJVoice(id: "enhanced", name: "Ava", region: "US", quality: .enhanced),
      DJVoice(id: "premium", name: "Zoe", region: "US", quality: .premium),
      DJVoice(id: "default", name: "Samantha", region: "US", quality: .defaultVoice)
    ]
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var spokenIDs: [String?] = []
    var continuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.djProbeClient.voices = { voices }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, identifier, _ in
        spokenIDs.append(identifier)
        return .init(voice: "Test", voiceIdentifier: identifier ?? "", startedAt: Date(), durationMilliseconds: 1, wasCutOff: false)
      }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    model.configureVoice(identifier: "enhanced", rate: 0.55)
    await model.start()
    while continuation == nil { await Task.yield() }
    let track = DJTrack(catalogID: song.id.rawValue, title: "Song", artist: "Artist", album: nil, releaseYear: nil)
    continuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<30 where spokenIDs.isEmpty { await Task.yield() }
    #expect(model.voice == "Ava · US")
    #expect(spokenIDs == ["enhanced"])
    model.stop()
    try? FileManager.default.removeItem(at: root)

    var fallbackSpokenIDs: [String?] = []
    var fallbackContinuation: AsyncStream<(DJTrack?, DJProbeSnapshot)>.Continuation?
    let fallbackModel = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.continuousClock = TestClock()
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.djProbeClient.voices = { voices }
      dependencies.djProbeClient.changes = { _ in AsyncStream { fallbackContinuation = $0 } }
      dependencies.djProbeClient.speak = { _, _, _, identifier, _ in
        fallbackSpokenIDs.append(identifier)
        return .init(voice: "Test", voiceIdentifier: identifier ?? "", startedAt: Date(), durationMilliseconds: 1, wasCutOff: false)
      }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    fallbackModel.configureVoice(identifier: "missing", rate: 0.5)
    await fallbackModel.start()
    while fallbackContinuation == nil { await Task.yield() }
    fallbackContinuation?.yield((track, .init(playbackStatus: "playing", playbackTime: 0, catalogID: track.catalogID)))
    for _ in 0..<30 where fallbackSpokenIDs.isEmpty { await Task.yield() }
    #expect(fallbackModel.voice == "Zoe · US")
    #expect(fallbackModel.voiceIdentifier == "premium")
    #expect(fallbackSpokenIDs == ["premium"])
    fallbackModel.stop()
    try? FileManager.default.removeItem(at: root)
  }

  @Test func keepAwakeRestartSignalIsLogged() async throws {
    let song = try testSong()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var continuation: AsyncStream<DJProbeSignal>.Continuation?
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.networkPathClient.isOnline = { true }
      dependencies.continuousClock = TestClock()
      dependencies.djProbeClient.startKeepAwake = { [] }
      dependencies.djProbeClient.stopKeepAwake = { [] }
      dependencies.playlistMusicClient.startSong = { _, _ in }
      dependencies.djProbeClient.signals = { AsyncStream { continuation = $0 } }
    }) {
      DJProbeModel(loadSongs: { [song] }, folderAccess: { body in try body(root) })
    }
    await model.start()
    while continuation == nil { await Task.yield() }
    continuation?.yield(.keepAwake(trigger: "interruptionEnded", error: "session unavailable"))
    for _ in 0..<30 where model.lastError == nil { await Task.yield() }
    let logURL = try #require(FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Probes"), includingPropertiesForKeys: nil).first)
    let log = try String(contentsOf: logURL, encoding: .utf8)
    #expect(log.contains("\"event\":\"keepAwake\"") && log.contains("\"reason\":\"interruptionEnded\"") && log.contains("session unavailable"))
    model.stop()
    try? FileManager.default.removeItem(at: root)
  }

  private func testSong(id: String = "song-1", title: String = "Song") throws -> Song {
    let data = try JSONSerialization.data(withJSONObject: ["id": id, "type": "songs",
      "attributes": ["name": title, "artistName": "Artist", "playParams": ["id": id, "kind": "song"]]])
    return try JSONDecoder().decode(Song.self, from: data)
  }
}
