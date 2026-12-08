import Dependencies
import Foundation
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct NowPlayingModelTests {
  @Test @MainActor
  func isHiddenWithoutAuthorizationOrCurrentEntry() async {
    let unauthorized = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { false }
      dependencies.playlistMusicClient.nowPlaying = { stream(nil) }
    }) { NowPlayingModel() }
    await unauthorized.observe()
    #expect(!unauthorized.isAuthorized)
    #expect(unauthorized.item == nil)

    let noEntry = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(nil) }
    }) { NowPlayingModel() }
    await noEntry.observe()
    #expect(noEntry.isAuthorized)
    #expect(noEntry.item == nil)
  }

  @Test @MainActor
  func playPauseUsesTheLatestOutsidePlaybackState() async {
    var paused = 0
    var played = 0
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = {
        AsyncStream { continuation in
          continuation.yield(item(isPlaying: true))
          continuation.yield(item(isPlaying: false))
          continuation.finish()
        }
      }
      dependencies.playlistMusicClient.pause = { paused += 1 }
      dependencies.playlistMusicClient.play = { played += 1 }
    }) { NowPlayingModel() }

    await model.observe()
    await model.togglePlayback()

    #expect(model.item?.isPlaying == false)
    #expect(paused == 0)
    #expect(played == 1)
  }

  @Test @MainActor
  func previousRestartsAfterThreeSecondsAndStepsBackAtOrBeforeThree() async {
    var playbackTime: TimeInterval = 3.01
    var actions: [String] = []
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: false)) }
      dependencies.playlistMusicClient.playbackTime = { playbackTime }
      dependencies.playlistMusicClient.seekToStart = { actions.append("restart") }
      dependencies.playlistMusicClient.skipToPrevious = { actions.append("previous") }
    }) { NowPlayingModel() }
    await model.observe()

    await model.previous()
    playbackTime = 3
    await model.previous()

    #expect(actions == ["restart", "previous"])
  }

  @Test @MainActor
  func commandErrorClearsAfterFourSeconds() async {
    let clock = TestClock()
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.pause = { throw TestError.failed }
    }) { NowPlayingModel() }
    await model.observe()

    await model.togglePlayback()
    #expect(model.errorMessage != nil)
    await clock.advance(by: .seconds(4))
    #expect(model.errorMessage == nil)
  }

  @Test @MainActor
  func playerOpensPollsAndClampsSeeking() async {
    let clock = TestClock()
    var playbackTime: TimeInterval = 12
    var playbackReads = 0
    var seeks: [TimeInterval] = []
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true, duration: 90)) }
      dependencies.playlistMusicClient.playbackTime = { playbackReads += 1; return playbackTime }
      dependencies.playlistMusicClient.seek = { seeks.append($0) }
    }) { NowPlayingModel() }
    await model.observe()
    model.openPlayer()
    #expect(model.destination == .player)
    #expect(model.elapsedTime == 12)
    model.seek(to: -5)
    model.seek(to: 120)
    #expect(seeks == [0, 90])
    #expect(model.scrubberDuration == 90)
    let poll = Task { await model.pollPlaybackTime() }
    await Task.yield()
    playbackTime = 18
    await clock.advance(by: .milliseconds(500))
    #expect(model.elapsedTime == 18)
    let readsBeforeClose = playbackReads
    model.closePlayer()
    await clock.advance(by: .milliseconds(500))
    await poll.value
    #expect(playbackReads == readsBeforeClose)
  }

  @Test @MainActor
  func aNilStreamValueClosesTheOpenPlayer() async {
    let streams = NowPlayingStreamSequence([[item(isPlaying: true)], [nil]])
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { streams.next() }
    }) { NowPlayingModel() }
    await model.observe()
    model.openPlayer()
    #expect(model.destination == .player)
    await model.observe()
    #expect(model.item == nil)
    #expect(model.destination == nil)
  }

  @Test @MainActor
  func noDurationHidesScrubber() async {
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
    }) { NowPlayingModel() }
    await model.observe()
    model.openPlayer()
    #expect(model.destination == .player)
    #expect(model.scrubberDuration == nil)
  }

  @Test @MainActor
  func openingUpNextReadsMusicShuffleAndRepeatModes() async {
    var shuffleReads = 0
    var repeatReads = 0
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.shuffleMode = { shuffleReads += 1; return .on }
      dependencies.playlistMusicClient.repeatMode = { repeatReads += 1; return .one }
    }) { NowPlayingModel() }
    await model.observe()
    model.togglePlayerPanel(.upNext)

    #expect(model.playerPanel == .upNext)
    #expect(model.shuffleMode == .on)
    #expect(model.repeatMode == .one)
    #expect(shuffleReads == 1)
    #expect(repeatReads == 1)
  }

  @Test @MainActor
  func djUpNextRefreshesOnOpenAndShuffleAndTapPlaysTheSelectedSong() async {
    var reads = 0
    var playedID: String?
    let upcoming = [UpNextSong(id: "song-1", title: "Song 1", artist: "Artist", artwork: nil)]
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.playbackRoute = { .vinylFever }
      dependencies.playlistMusicClient.upNext = { reads += 1; return upcoming }
      dependencies.playlistMusicClient.setShuffleMode = { _ in }
      dependencies.playlistMusicClient.playUpNext = { playedID = $0 }
    }) { NowPlayingModel() }
    await model.observe()
    model.togglePlayerPanel(.upNext)
    #expect(model.upNextSongs == upcoming)
    model.toggleShuffle()
    #expect(reads == 2)
    await model.playUpNext(upcoming[0])
    #expect(playedID == "song-1")
  }

  @Test @MainActor
  func musicRouteKeepsUpNextEmpty() async {
    var reads = 0
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.playbackRoute = { .music }
      dependencies.playlistMusicClient.upNext = { reads += 1; return [] }
    }) { NowPlayingModel() }
    await model.observe()
    model.togglePlayerPanel(.upNext)
    #expect(model.upNextSongs.isEmpty)
    #expect(reads == 1)
  }

  @Test @MainActor
  func reopeningPlayerRefreshesModesWhenUpNextWasLeftSelected() async {
    var shuffle: MusicShuffleMode = .off
    var repeatMode: MusicRepeatMode = .off
    var shuffleReads = 0
    var repeatReads = 0
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.shuffleMode = { shuffleReads += 1; return shuffle }
      dependencies.playlistMusicClient.repeatMode = { repeatReads += 1; return repeatMode }
    }) { NowPlayingModel() }
    await model.observe()

    model.togglePlayerPanel(.upNext)
    model.closePlayer()
    shuffle = .on
    repeatMode = .all
    model.openPlayer()

    #expect(model.shuffleMode == .on)
    #expect(model.repeatMode == .all)
    #expect(shuffleReads == 2)
    #expect(repeatReads == 2)
  }

  @Test @MainActor
  func shuffleAndRepeatRefreshFromMusicAfterEachTap() async {
    var shuffle: MusicShuffleMode = .off
    var repeatMode: MusicRepeatMode = .off
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.shuffleMode = { shuffle }
      dependencies.playlistMusicClient.setShuffleMode = { shuffle = $0 }
      dependencies.playlistMusicClient.repeatMode = { repeatMode }
      dependencies.playlistMusicClient.setRepeatMode = { repeatMode = $0 }
    }) { NowPlayingModel() }
    await model.observe()
    model.togglePlayerPanel(.upNext)

    model.toggleShuffle()
    #expect(shuffle == .on)
    #expect(model.shuffleMode == .on)
    model.toggleShuffle()
    #expect(shuffle == .off)
    model.cycleRepeat()
    #expect(model.repeatMode == .all)
    #expect(repeatMode == .all)
    model.cycleRepeat()
    #expect(model.repeatMode == .one)
    #expect(repeatMode == .one)
    model.cycleRepeat()
    #expect(repeatMode == .off)
    #expect(model.repeatMode == .off)
  }

  @Test @MainActor
  func ignoredModeSettersLeaveTheDisplayedModeUnchanged() async {
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.isAuthorized = { true }
      dependencies.playlistMusicClient.nowPlaying = { stream(item(isPlaying: true)) }
      dependencies.playlistMusicClient.shuffleMode = { .off }
      dependencies.playlistMusicClient.setShuffleMode = { _ in }
      dependencies.playlistMusicClient.repeatMode = { .off }
      dependencies.playlistMusicClient.setRepeatMode = { _ in }
    }) { NowPlayingModel() }
    await model.observe()
    model.togglePlayerPanel(.upNext)

    model.toggleShuffle()
    #expect(model.shuffleMode == .off)
    model.cycleRepeat()
    #expect(model.repeatMode == .off)
  }

  @Test @MainActor
  func lyricsAndUpNextPanelsAreExclusive() {
    let model = withDependencies({ dependencies in
      dependencies.playlistMusicClient.shuffleMode = { .off }
      dependencies.playlistMusicClient.repeatMode = { .off }
    }) { NowPlayingModel() }

    model.togglePlayerPanel(.lyrics)
    #expect(model.playerPanel == .lyrics)
    model.togglePlayerPanel(.upNext)
    #expect(model.playerPanel == .upNext)
    model.togglePlayerPanel(.upNext)
    #expect(model.playerPanel == nil)
    model.togglePlayerPanel(.lyrics)
    model.togglePlayerPanel(.upNext)
    #expect(model.playerPanel == .upNext)
  }

  private func item(isPlaying: Bool, duration: TimeInterval? = nil) -> NowPlayingItem {
    NowPlayingItem(song: FeedbackSong(title: "Song", artist: "Artist"), duration: duration, artwork: nil,
      isPlaying: isPlaying)
  }

  private func stream(_ item: NowPlayingItem?) -> AsyncStream<NowPlayingItem?> {
    AsyncStream { continuation in
      continuation.yield(item)
      continuation.finish()
    }
  }

  private enum TestError: Error { case failed }
}

@MainActor
private final class NowPlayingStreamSequence {
  private var streams: [[NowPlayingItem?]]

  init(_ streams: [[NowPlayingItem?]]) { self.streams = streams }

  func next() -> AsyncStream<NowPlayingItem?> {
    let values = streams.removeFirst()
    return AsyncStream<NowPlayingItem?> { continuation in
      values.forEach { value in continuation.yield(value) }
      continuation.finish()
    }
  }
}
