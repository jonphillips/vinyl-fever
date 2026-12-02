import Dependencies
import Testing
@testable import VinylFeverMobile
import VinylFeverNotes

struct LyricsModelTests {
  @Test @MainActor
  func uncachedLyricsShowConnectionRequirementOffline() async {
    let model = withDependencies({ dependencies in
      dependencies.networkPathClient.isOnline = { false }
    }) { LyricsModel() }
    let item = NowPlayingItem(song: FeedbackSong(title: "Song", artist: "Artist"), isPlaying: true)

    await model.load(for: item)

    #expect(model.state == .failed("Lyrics need a connection."))
    #expect(!model.isLoadingVisible)
  }

  @Test @MainActor
  func cachesFoundAndNotFoundResults() async {
    let calls = LyricsCallCounter()
    let clock = TestClock()
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.lyricsClient.lookup = { _ in
        if await calls.incrementAndRead() == 1 {
          return LRCLIBRecord(id: 1, trackName: "Song", artistName: "Artist", duration: 100,
            syncedLyrics: "[00:10]Line")
        }
        return nil
      }
    }) { LyricsModel() }
    let item = NowPlayingItem(song: FeedbackSong(title: "Song", artist: "Artist"),
      duration: 100, isPlaying: true)
    await model.load(for: item)
    #expect(model.state == .synced([LyricLine(time: 10, text: "Line")]))
    await model.load(for: item)
    #expect(await calls.value == 1)
    #expect(model.currentIndex(at: 11) == 0)

    let other = NowPlayingItem(song: FeedbackSong(title: "Other", artist: "Artist"), isPlaying: true)
    await model.load(for: other)
    #expect(model.state == .notFound)
    await model.load(for: other)
    #expect(await calls.value == 2)
  }

  @Test @MainActor
  func mapsPlainAndInstrumentalLyricsAndRetriesFailure() async {
    let calls = LyricsCallCounter()
    let clock = TestClock()
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.lyricsClient.lookup = { query in
        if query.title == "Plain" {
          return LRCLIBRecord(id: 2, trackName: query.title, artistName: query.artist,
            duration: 60, plainLyrics: "Words")
        }
        if query.title == "Instrumental" {
          return LRCLIBRecord(id: 3, trackName: query.title, artistName: query.artist,
            duration: 60, instrumental: true)
        }
        if await calls.incrementAndRead() == 1 { throw TestError.failed }
        return LRCLIBRecord(id: 4, trackName: query.title, artistName: query.artist,
          duration: 60, plainLyrics: "Recovered")
      }
    }) { LyricsModel() }
    let plain = NowPlayingItem(song: FeedbackSong(title: "Plain", artist: "Artist"), isPlaying: true)
    await model.load(for: plain)
    #expect(model.state == .plain("Words"))
    let instrumental = NowPlayingItem(song: FeedbackSong(title: "Instrumental", artist: "Artist"), isPlaying: true)
    await model.load(for: instrumental)
    #expect(model.state == .instrumental)
    let failed = NowPlayingItem(song: FeedbackSong(title: "Retry", artist: "Artist"), isPlaying: true)
    await model.load(for: failed)
    #expect(model.state == .failed(TestError.failed.localizedDescription))
    await model.retry(for: failed)
    #expect(model.state == .plain("Recovered"))
    #expect(await calls.value == 2)
  }

  @Test @MainActor
  func dropsAResponseForASongThatIsNoLongerPlaying() async {
    let gate = LyricsLookupGate()
    let clock = TestClock()
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.lyricsClient.lookup = { query in
        if query.title == "First" { return await gate.lookup() }
        return nil
      }
    }) { LyricsModel() }
    let first = NowPlayingItem(song: FeedbackSong(title: "First", artist: "Artist"), isPlaying: true)
    let second = NowPlayingItem(song: FeedbackSong(title: "Second", artist: "Artist"), isPlaying: true)
    let oldLoad = Task { await model.load(for: first) }
    await gate.waitUntilStarted()
    await model.load(for: second)
    await gate.resume(with: LRCLIBRecord(id: 10, trackName: "First", artistName: "Artist",
      duration: 10, plainLyrics: "Stale"))
    await oldLoad.value
    #expect(model.state == .notFound)
  }

  @Test @MainActor
  func aSupersededLoadCannotCancelTheNewSongsLoadingIndicator() async {
    let firstGate = LyricsLookupGate()
    let secondGate = LyricsLookupGate()
    let clock = TestClock()
    let model = withDependencies({ dependencies in
      dependencies.continuousClock = clock
      dependencies.lyricsClient.lookup = { query in
        if query.title == "First" { return await firstGate.lookup() }
        return await secondGate.lookup()
      }
    }) { LyricsModel() }
    let first = NowPlayingItem(song: FeedbackSong(title: "First", artist: "Artist"), isPlaying: true)
    let second = NowPlayingItem(song: FeedbackSong(title: "Second", artist: "Artist"), isPlaying: true)

    let firstLoad = Task { await model.load(for: first) }
    await firstGate.waitUntilStarted()
    let secondLoad = Task { await model.load(for: second) }
    await secondGate.waitUntilStarted()
    await firstGate.resume(with: LRCLIBRecord(id: 20, trackName: "First", artistName: "Artist",
      duration: 30, plainLyrics: "Old"))
    await firstLoad.value

    await clock.advance(by: .milliseconds(300))
    #expect(model.isLoadingVisible)

    await secondGate.resume(with: LRCLIBRecord(id: 21, trackName: "Second", artistName: "Artist",
      duration: 30, plainLyrics: "Current"))
    await secondLoad.value
  }

  private enum TestError: Error { case failed }
}

private actor LyricsCallCounter {
  private(set) var value = 0
  func incrementAndRead() -> Int { value += 1; return value }
}

private actor LyricsLookupGate {
  private var continuation: CheckedContinuation<LRCLIBRecord?, Never>?
  private var hasStarted = false
  private var startWaiters: [CheckedContinuation<Void, Never>] = []

  func lookup() async -> LRCLIBRecord? {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      hasStarted = true
      startWaiters.forEach { $0.resume() }
      startWaiters.removeAll()
    }
  }

  func waitUntilStarted() async {
    guard !hasStarted else { return }
    await withCheckedContinuation { startWaiters.append($0) }
  }

  func resume(with record: LRCLIBRecord?) {
    continuation?.resume(returning: record)
    continuation = nil
  }
}
