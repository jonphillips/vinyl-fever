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
      dependencies.djProbeClient.startApplicationPlayer = { _ in }
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.pause = { _ in actions.append("pause") }
      dependencies.djProbeClient.seekToStart = { _ in actions.append("seek") }
      dependencies.djProbeClient.speak = { _, _ in actions.append("speak"); return .init(voice: "Alex", startedAt: Date(), durationMilliseconds: 10, wasCutOff: false) }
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
      dependencies.djProbeClient.startApplicationPlayer = { _ in }
      dependencies.djProbeClient.changes = { _ in AsyncStream { _ in } }
      dependencies.djProbeClient.startKeepAwake = {}
      dependencies.djProbeClient.stopKeepAwake = { stoppedKeepAwake += 1 }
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
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _ in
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
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.pause = { _ in actions.append("pause") }
      dependencies.djProbeClient.seekToStart = { _ in actions.append("seek") }
      dependencies.djProbeClient.speak = { _, _ in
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
      dependencies.djProbeClient.changes = { _ in AsyncStream { continuation = $0 } }
      dependencies.djProbeClient.speak = { _, _ in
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

  private func testSong(id: String = "song-1", title: String = "Song") throws -> Song {
    let data = try JSONSerialization.data(withJSONObject: ["id": id, "type": "songs",
      "attributes": ["name": title, "artistName": "Artist", "playParams": ["id": id, "kind": "song"]]])
    return try JSONDecoder().decode(Song.self, from: data)
  }
}
