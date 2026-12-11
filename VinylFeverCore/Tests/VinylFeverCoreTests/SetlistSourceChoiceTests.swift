import Foundation
import Testing
@testable import VinylFeverCore

@Suite
struct SetlistSourceChoiceTests {
  @Test
  func workingDraftWinsOverRootCandidates() {
    let working = candidate("Working/setlist.txt", "ARTIST: A\nALBUM: B\n\nSong")
    let root = candidate("setlist.txt", "Raw notes")
    #expect(SetlistSourceChoice.choose(workingSetlist: working, candidates: [root], hasFrontierKey: true) == .parse(working))
  }

  @Test
  func aSingleFormattedCandidateParsesAndRawCandidateNeedsKeyForAI() {
    let formatted = candidate("setlist.txt", "ARTIST: A\nALBUM: B\n\nSong")
    let raw = candidate("notes.txt", "Raw notes\n01 Song")
    #expect(SetlistSourceChoice.choose(workingSetlist: nil, candidates: [formatted], hasFrontierKey: false) == .parse(formatted))
    #expect(SetlistSourceChoice.choose(workingSetlist: nil, candidates: [raw], hasFrontierKey: true) == .normalize(raw))
    #expect(SetlistSourceChoice.choose(workingSetlist: nil, candidates: [raw], hasFrontierKey: false) == .filenames)
  }

  @Test
  func zeroOrSeveralCandidatesUseFilenames() {
    let first = candidate("one.txt", "ARTIST: A\nALBUM: B\n\nSong")
    let second = candidate("two.txt", "ARTIST: A\nALBUM: B\n\nOther")
    #expect(SetlistSourceChoice.choose(workingSetlist: nil, candidates: [], hasFrontierKey: true) == .filenames)
    #expect(SetlistSourceChoice.choose(workingSetlist: nil, candidates: [first, second], hasFrontierKey: true) == .filenames)
  }

  private func candidate(_ name: String, _ text: String) -> SetlistSourceCandidate {
    SetlistSourceCandidate(url: URL(fileURLWithPath: "/shows/\(name)"), text: text)
  }
}
