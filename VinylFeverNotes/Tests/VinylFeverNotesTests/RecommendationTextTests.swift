import Foundation
import Testing
import VinylFeverNotes

struct RecommendationTextTests {
  @Test func parsesTheLiveStereogumRecommendation() {
    let url = URL(string: "https://stereogum.com/2525426/sports-team-anywhere-but-this/music")!
    let source = "Sports Team have a concrete lyrical story. \(url.absoluteString)"
    #expect(RecommendationText.parts(source) == [
      .text("Sports Team have a concrete lyrical story. "),
      .link(url, label: "stereogum.com"),
    ])
  }

  @Test func labelsTheLineOfBestFitAndKeepsSentencePunctuationAsProse() {
    #expect(RecommendationText.parts("https://www.thelineofbestfit.com/tracks/moio-reason") == [
      .link(URL(string: "https://www.thelineofbestfit.com/tracks/moio-reason")!, label: "thelineofbestfit.com"),
    ])
    #expect(RecommendationText.parts("Read it at https://example.com/a.") == [
      .text("Read it at "),
      .link(URL(string: "https://example.com/a")!, label: "example.com"),
      .text("."),
    ])
  }

  @Test func ignoresDomainsAndMailtoLinks() {
    #expect(RecommendationText.parts("stereogum.com says so") == [.text("stereogum.com says so")])
    #expect(RecommendationText.parts("mailto:a@b.com") == [.text("mailto:a@b.com")])
  }

  @Test func attributedTextUsesTheSiteLabelAsItsLink() {
    let url = URL(string: "https://example.com/a")!
    let value = RecommendationText.attributed("Read it at https://example.com/a.")
    let linkedRuns = value.runs.filter { $0.link != nil }
    #expect(linkedRuns.count == 1)
    if let run = linkedRuns.first {
      #expect(String(value[run.range].characters) == "example.com")
      #expect(run.link == url)
    }
    #expect(String(RecommendationText.attributed("No link here").characters) == "No link here")
    #expect(RecommendationText.attributed("No link here").runs.allSatisfy { $0.link == nil })
  }

  @Test func spokenTextDropsLinksAndNormalizesTheRemainingProse() {
    let url = "https://stereogum.com/2525426/sports-team-anywhere-but-this/music"
    #expect(RecommendationText.spoken("They have a concrete lyrical story. \(url)")
      == "They have a concrete lyrical story.")
    #expect(RecommendationText.spoken("Read more https://example.com/a, for context") == "Read more, for context")
    #expect(RecommendationText.spoken("No URL stays  just as written") == "No URL stays  just as written")
  }

  @Test func countsAndTruncatesOnlyProse() {
    let url = "https://example.com/a"
    let value = String(repeating: "x", count: 4) + " " + url
    #expect(RecommendationText.proseCount(value) == 4)
    #expect(RecommendationText.proseCount(String(repeating: "x", count: 300) + " " + url) == 300)
    #expect(RecommendationText.truncatingProse(String(repeating: "x", count: 5) + " " + url, to: 3)
      == String(repeating: "x", count: 3) + " " + url)
  }
}
