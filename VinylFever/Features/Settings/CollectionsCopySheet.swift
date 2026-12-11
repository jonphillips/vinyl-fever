import SwiftUI
import VinylFeverCore

struct CollectionsCopySheet: View {
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: AppModel
  let backups: [OtherMacBackup]
  @State private var selectedHost: String?
  @State private var preview: CollectionsCopyPreview?
  @State private var copied: CollectionsCopyCounts?
  @State private var errorMessage: String?
  @State private var isLoading = false

  private var selectedBackup: OtherMacBackup? { backups.first { $0.host == selectedHost } }

  var body: some View {
    NavigationStack {
      Form {
        if let copied {
          Section("Copied") {
            Text("Copied \(countsDescription(copied)) from \(selectedBackup?.host ?? "another Mac").")
            Text("Collections, policies, recipes, aliases, and source labels already on this Mac were kept.")
              .foregroundStyle(.secondary)
          }
        } else {
          Section("Other Mac") {
            Picker("Backup", selection: $selectedHost) {
              Text("Choose a Mac").tag(String?.none)
              ForEach(backups) { backup in
                Text("\(backup.host) — \(displayDate(backup.date))")
                  .tag(String?.some(backup.host))
              }
            }
            .onChange(of: selectedHost) { _, _ in loadPreview() }
          }

          if let selectedBackup, isStale(selectedBackup.date) {
            Text("This is that Mac's newest backup. If you've changed collections there since, open Vinyl Fever on that Mac first. It backs up once a day, when it launches or polls.")
              .font(.callout)
              .foregroundStyle(.secondary)
          }

          if isLoading {
            ProgressView("Checking backup…")
          } else if let preview {
            Section("Backup contents") {
              LabeledContent("Collections", value: "\(preview.available.collections)")
              LabeledContent("Policies", value: "\(preview.available.policies)")
              LabeledContent("Recipes", value: "\(preview.available.recipes)")
              LabeledContent("Artist aliases", value: "\(preview.available.artistAliases)")
              LabeledContent("Source labels", value: "\(preview.available.sourceLabels)")
            }
            Section("New here") {
              Text(countsDescription(preview.newHere))
              if preview.newHere.total == 0 {
                Text("Nothing is new. Copy is disabled.").foregroundStyle(.secondary)
              }
            }
          }

          if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
              .foregroundStyle(.red)
              .textSelection(.enabled)
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Copy Collections from Another Mac")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(copied == nil ? "Cancel" : "Done") { dismiss() }
        }
        if copied == nil {
          ToolbarItem(placement: .confirmationAction) {
            Button("Copy") { copy() }
              .keyboardShortcut(.defaultAction)
              .disabled(preview?.newHere.total == 0 || preview == nil || isLoading || selectedBackup == nil)
          }
        }
      }
      .frame(minWidth: 520, minHeight: 440)
    }
    .onAppear {
      if selectedHost == nil { selectedHost = backups.first?.host }
      loadPreview()
    }
  }

  private func loadPreview() {
    guard let selectedBackup else { preview = nil; return }
    isLoading = true
    errorMessage = nil
    do {
      preview = try model.previewCollectionsCopy(from: selectedBackup)
    } catch {
      preview = nil
      errorMessage = error.localizedDescription
    }
    isLoading = false
  }

  private func copy() {
    guard let selectedBackup else { return }
    do {
      copied = try model.copyCollections(from: selectedBackup)
      preview = nil
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func countsDescription(_ counts: CollectionsCopyCounts) -> String {
    "\(counts.collections) collections, \(counts.policies) policies, \(counts.recipes) recipes, \(counts.artistAliases) artist aliases, \(counts.sourceLabels) source labels"
  }

  private func displayDate(_ value: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: value)?.formatted(date: .abbreviated, time: .omitted) ?? value
  }

  private func isStale(_ value: String) -> Bool {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: value), let days = Calendar.current.dateComponents([.day], from: date, to: .now).day else { return false }
    return days > 7
  }
}
