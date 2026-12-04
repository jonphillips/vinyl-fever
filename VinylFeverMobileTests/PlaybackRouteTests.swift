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
}
