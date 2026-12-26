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
    let request = TrackRequest(index: 1, artist: "YOASOBI", title: "夜に駆ける")
    let live = CatalogSongCandidate(id: "live", title: "夜に駆ける (Live)", artistName: "YOASOBI")
    if case .matched = CatalogMatchScorer.score(request, candidates: [live]) {
      Issue.record("Live version matched the studio song")
    }
  }

  @Test func symbolsDoNotMatchOtherSymbols() {
    let request = TrackRequest(index: 1, artist: "!!!", title: "!!!")
    let wrong = CatalogSongCandidate(id: "wrong", title: "???", artistName: "???")
    #expect(CatalogMatchScorer.score(request, wrong) < 0.9)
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
