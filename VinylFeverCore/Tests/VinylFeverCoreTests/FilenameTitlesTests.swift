import Foundation
import Testing
@testable import VinylFeverCore

@Suite
struct FilenameTitlesTests {
  @Test
  func stripsSupportedLeadingTrackNumbers() {
    let titles = FilenameTitles.titles(for: [
      file("01 Interview.flac"),
      file("01 - Interview.flac"),
      file("01. Interview.flac"),
      file("1-03 Interview.flac"),
      file("d1t03 Interview.flac"),
      file("Interview.flac"),
      file("Track03.flac"),
      file("03.flac"),
    ])
    #expect(titles == ["Interview", "Interview", "Interview", "Interview", "Interview", "Interview", "", ""])
  }

  private func file(_ name: String) -> ScannedAudioFile {
    ScannedAudioFile(
      id: UUID(),
      url: URL(fileURLWithPath: "/shows/\(name)"),
      format: .flac,
      sortKey: name
    )
  }
}
