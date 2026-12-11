import AppKit
import Dependencies
import Foundation
import Testing
import VinylFeverCore

@testable import VinylFever

@MainActor
@Suite
struct LiveShowWindowTests {
  @Test
  func tablePairsTracksAndFilesByPositionAndKeepsUnmatchedRows() {
    let first = file("01.flac", sortKey: "01")
    let second = file("02.flac", sortKey: "02")
    let third = file("03.flac", sortKey: "03")
    let folder = ScannedShowFolder(root: URL(filePath: "/show"), audioFiles: [first, second, third], setlistCandidates: [], coverCandidates: [])
    let one = SetlistTrack(id: UUID(), title: "One")
    let two = SetlistTrack(id: UUID(), title: "Two")

    let extraFileRows = ShowTableRow.rows(folder: folder, draft: SetlistDraft(tracks: [one, two]), metadata: [:])
    #expect(extraFileRows.count == 3)
    #expect(extraFileRows[0].file == first)
    #expect(extraFileRows[0].track == one)
    #expect(extraFileRows[1].file == second)
    #expect(extraFileRows[1].track == two)
    #expect(extraFileRows[2].file == third)
    #expect(extraFileRows[2].track == nil)

    let extraTitleRows = ShowTableRow.rows(folder: ScannedShowFolder(root: folder.root, audioFiles: [first], setlistCandidates: [], coverCandidates: []), draft: SetlistDraft(tracks: [one, two]), metadata: [:])
    #expect(extraTitleRows.count == 2)
    #expect(extraTitleRows[0].file == first)
    #expect(extraTitleRows[0].track == one)
    #expect(extraTitleRows[1].file == nil)
    #expect(extraTitleRows[1].track == two)
  }

  @Test
  func insertDeleteAndMoveTitlesCanBeUndone() {
    let model = makeModel()
    let first = SetlistTrack(id: UUID(), title: "First")
    let second = SetlistTrack(id: UUID(), title: "Second")
    model.setlistDraft = SetlistDraft(tracks: [first, second])
    let undoManager = UndoManager()

    model.insertTitle(at: 1, undoManager: undoManager)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "", "Second"])
    undoManager.undo()
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Second"])

    model.moveTitles(ids: [second.id], by: -1, undoManager: undoManager)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Second", "First"])
    undoManager.undo()
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Second"])

    model.deleteTitles(ids: [first.id], undoManager: undoManager)
    #expect(model.setlistDraft?.tracks.map(\.title) == ["Second"])
    undoManager.undo()
    #expect(model.setlistDraft?.tracks.map(\.title) == ["First", "Second"])
  }

  private func file(_ name: String, sortKey: String) -> ScannedAudioFile {
    ScannedAudioFile(id: UUID(), url: URL(filePath: "/show/\(name)"), format: .flac, sortKey: sortKey)
  }

  private func makeModel() -> LiveShowModel {
    withDependencies { $0.uuid = .incrementing } operation: { LiveShowModel() }
  }
}
