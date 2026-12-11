import Dependencies
import Observation
import SQLiteData
import SwiftUI
import VinylFeverCore

@MainActor
@Observable
final class RunHistoryModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database

  var entries: [RunHistoryEntry] = []
  var errorMessage: String?

  func refresh() {
    do {
      entries = try database.read { db in try RunHistoryRequest().fetch(db).entries }
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

struct RunHistoryWindow: View {
  @State private var model = RunHistoryModel()
  @State private var selectedRunID: RunRecord.ID?

  private var selectedEntry: RunHistoryEntry? {
    model.entries.first { $0.id == selectedRunID } ?? model.entries.first
  }

  var body: some View {
    Group {
      if let errorMessage = model.errorMessage {
        ContentUnavailableView("Couldn't Load Run History", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
      } else {
        NavigationSplitView {
          Table(model.entries, selection: $selectedRunID) {
            TableColumn("Kind") { entry in Text(entry.run.kind.displayName) }
            TableColumn("Started") { entry in Text(entry.run.startedAt.formatted(date: .abbreviated, time: .shortened)) }
            TableColumn("Summary") { entry in Text(entry.run.exitSummary).lineLimit(1) }
            TableColumn("Files") { entry in Text(entry.fileOutcomes.count.formatted()).monospacedDigit() }
              .width(min: 55, ideal: 65)
          }
          .overlay {
            if model.entries.isEmpty {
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
      }
    }
    .toolbar { ToolbarItem { Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() } } }
    .task { model.refresh() }
  }
}
