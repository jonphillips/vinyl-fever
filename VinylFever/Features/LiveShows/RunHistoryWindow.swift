import SQLiteData
import SwiftUI
import VinylFeverCore

struct RunHistoryWindow: View {
  @Fetch(RunHistoryRequest()) private var response = RunHistoryRequest.Value()
  @State private var selectedRunID: RunRecord.ID?

  private var entries: [RunHistoryEntry] { response.entries }
  private var selectedEntry: RunHistoryEntry? {
    entries.first { $0.id == selectedRunID }
  }

  var body: some View {
    NavigationSplitView {
      Table(entries, selection: $selectedRunID) {
        TableColumn("Kind") { entry in Text(entry.run.kind.displayName) }
        TableColumn("Started") { entry in Text(entry.run.startedAt.formatted(date: .abbreviated, time: .shortened)) }
        TableColumn("Summary") { entry in Text(entry.run.exitSummary).lineLimit(1) }
        TableColumn("Files") { entry in Text(entry.fileOutcomes.count.formatted()).monospacedDigit() }
          .width(min: 55, ideal: 65)
      }
      .overlay {
        if entries.isEmpty {
          ContentUnavailableView("No Runs Yet", systemImage: "clock.arrow.circlepath")
        }
      }
      .navigationTitle("Runs")
      .navigationSplitViewColumnWidth(min: 320, ideal: 520)
    } detail: {
      if let entry = selectedEntry {
        Table(entry.fileOutcomes) {
          TableColumn("File") { outcome in Text(URL(fileURLWithPath: outcome.sourcePath).lastPathComponent) }
          TableColumn("Status") { outcome in Text(outcome.status.displayName) }
          TableColumn("Details") { outcome in Text(outcome.note).lineLimit(1) }
        }
        .navigationTitle("File Outcomes")
      } else {
        ContentUnavailableView("Select a Run", systemImage: "list.bullet.rectangle")
      }
    }
    .navigationSplitViewStyle(.balanced)
    .onChange(of: entries) { _, current in
      if let selectedRunID, current.contains(where: { $0.id == selectedRunID }) { return }
      selectedRunID = current.first?.id
    }
    .task {
      if selectedRunID == nil { selectedRunID = entries.first?.id }
    }
  }
}
