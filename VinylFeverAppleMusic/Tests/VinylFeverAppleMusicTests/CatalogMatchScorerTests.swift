import Testing
import VinylFeverNotes
import VinylFeverAppleMusic

struct CatalogMatchScorerTests {
  @Test func aDifferentSongInAnotherScriptIsNeverAutoMatched() {
    let request = TrackRequest(index: 1, artist: "YOASOBI", title: "夜に駆ける")
    let wrong = CatalogSongCandidate(id: "wrong", title: "アイドル", artistName: "YOASOBI")
    if case .matched = CatalogMatchScorer.score(request, candidates: [wrong]) {
      Issue.record("Different songs matched")
    }
  }

  @Test func sameSongInAnotherScriptMatches() {
    let request = TrackRequest(index: 1, artist: "YOASOBI", title: "夜に駆ける")
    let same = CatalogSongCandidate(id: "same", title: "夜に駆ける", artistName: "YOASOBI")
    #expect(CatalogMatchScorer.score(request, candidates: [same]) == .matched(same, score: 0.9))
  }

  @Test func liveVersionInAnotherScriptDoesNotMatch() {
    let request = TrackRequest(index: 1, artist: "YOASOBI", title: "夜に駆ける (Live)")
    let live = CatalogSongCandidate(id: "live", title: "アイドル (Live)", artistName: "YOASOBI")
    if case .matched = CatalogMatchScorer.score(request, candidates: [live]) {
      Issue.record("Different live songs matched")
    }
  }

  @Test func symbolsDoNotMatchOtherSymbols() {
    let titleRequest = TrackRequest(index: 1, artist: "Artist", title: "!!!")
    let wrongTitle = CatalogSongCandidate(id: "title", title: "???", artistName: "Artist")
    #expect(CatalogMatchScorer.score(titleRequest, wrongTitle) < 0.9)
    let artistRequest = TrackRequest(index: 1, artist: "!!!", title: "Song")
    let wrongArtist = CatalogSongCandidate(id: "artist", title: "Song", artistName: "???")
    #expect(CatalogMatchScorer.score(artistRequest, wrongArtist) < 0.9)
  }

  @Test func okinaIsASeparator() {
    #expect(ListeningTextNormalizer.text("Kealiʻi") == ListeningTextNormalizer.text("Keali'i"))
  }

  @Test func exactSongMatchIsAutomatic() {
    let request = TrackRequest(index: 1, artist: "The Records", title: "Starry Eyes")
    let candidate = CatalogSongCandidate(id: "1", title: "Starry Eyes", artistName: "The Records")
    #expect(CatalogMatchScorer.score(request, candidates: [candidate]) == .matched(candidate, score: 0.9))
  }
}
