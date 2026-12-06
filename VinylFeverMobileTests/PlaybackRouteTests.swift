import Dependencies
import Testing
@testable import VinylFeverMobile

struct PlaybackRouteTests {
  @Test func DJStartRoutesThroughVinylFever() {
    #expect(PlaybackRoute.resolve(
      isDJActive: true, applicationHasEntry: true, musicIsPlaying: false, musicEntryChanged: false
    ) == .vinylFever)
  }

  @Test func disabledDJUsesMusic() {
    #expect(PlaybackRoute.resolve(
      isDJActive: false, applicationHasEntry: true, musicIsPlaying: false, musicEntryChanged: false
    ) == .music)
  }

  @Test func absentApplicationEntryFallsBackToMusic() {
    #expect(PlaybackRoute.resolve(
      isDJActive: true, applicationHasEntry: false, musicIsPlaying: false, musicEntryChanged: false
    ) == .music)
  }

  @Test func newMusicPlaybackInterruptsDJRoute() {
    #expect(PlaybackRoute.resolve(
      isDJActive: true, applicationHasEntry: true, musicIsPlaying: true, musicEntryChanged: true
    ) == .music)
  }

  @Test @MainActor func intentPlaybackReaderUsesConfiguredActiveRouteAndItem() async {
    let item = NowPlayingItem(song: .init(title: "Black Stars", artist: "The Hunger Games",
      album: "The Hunger Games: Sunrise on the Reaping - The Album", catalogID: "123", playCount: 4),
      catalogID: "123", isPlaying: true)
    let snapshot = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.playbackRoute = { .vinylFever }
      dependencies.playlistMusicClient.nowPlayingItem = { item }
      dependencies.playlistMusicClient.playbackTime = { 42 }
    }) {
      await IntentPlaybackReader().read()
    }

    let route = snapshot.route
    let catalogID = snapshot.item?.song.catalogID
    let playbackTime = snapshot.playbackTime
    #expect(route == .vinylFever)
    #expect(catalogID == "123")
    #expect(playbackTime == 42)
  }

  @Test @MainActor func intentPlaybackReaderUsesMusicRouteWhenMusicIsActive() async {
    let item = NowPlayingItem(song: .init(title: "Song", artist: "Artist", catalogID: "music"), isPlaying: true)
    let snapshot = await withDependencies({ dependencies in
      dependencies.playlistMusicClient.playbackRoute = { .music }
      dependencies.playlistMusicClient.nowPlayingItem = { item }
    }) {
      await IntentPlaybackReader().read()
    }

    let route = snapshot.route
    let catalogID = snapshot.item?.song.catalogID
    #expect(route == .music)
    #expect(catalogID == "music")
  }
}
