import SwiftUI
import VinylFeverCore

struct CollectionsCopySheet: View {
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: CollectionsCopyModel

  var body: some View {
    NavigationStack {
      Form {
        if case .copied(let counts) = model.state {
          Section("Copied") {
            Text("Copied \(model.countsDescription(counts)) from \(model.selectedBackup?.host ?? "another Mac").")
            Text("Collections, policies, recipes, aliases, and source labels already on this Mac were kept.")
              .foregroundStyle(.secondary)
          }
        } else {
          Section("Other Mac") {
            Picker("Backup", selection: selectedHost) {
              Text("Choose a Mac").tag(String?.none)
              ForEach(model.backups) { backup in
                Text(model.backupTitle(backup)).tag(String?.some(backup.host))
              }
            }
            // A preview started mid-copy could land after it and replace the copied result.
            .disabled(model.state == .loading)
          }

          if model.selectedBackup != nil, model.isStale {
            Text("This is that Mac's newest backup. If you've changed collections there since, open Vinyl Fever on that Mac first. It backs up once a day, when it launches or polls.")
              .font(.callout)
              .foregroundStyle(.secondary)
          }

          switch model.state {
          case .choosing:
            EmptyView()
          case .loading:
            ProgressView("Working…")
          case let .previewed(preview):
            Section("Backup contents") {
              LabeledContent("Collections", value: "\(preview.available.collections)")
              LabeledContent("Policies", value: "\(preview.available.policies)")
              LabeledContent("Recipes", value: "\(preview.available.recipes)")
              LabeledContent("Artist aliases", value: "\(preview.available.artistAliases)")
              LabeledContent("Source labels", value: "\(preview.available.sourceLabels)")
            }
            Section("New here") {
              Text(model.countsDescription(preview.newHere))
              if preview.newHere.total == 0 {
                Text("Nothing is new. Copy is disabled.").foregroundStyle(.secondary)
              }
            }
          case .copied:
            EmptyView()
          case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
              .foregroundStyle(.red)
              .textSelection(.enabled)
            Button("Try Again") { Task { await model.retryPreview() } }
              .disabled(model.selectedBackup == nil)
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Copy Collections from Another Mac")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(isCopied ? "Done" : "Cancel") { dismiss() }
        }
        if !isCopied {
          ToolbarItem(placement: .confirmationAction) {
            Button("Copy") { Task { await model.copy() } }
              .keyboardShortcut(.defaultAction)
              .disabled(!model.isCopyEnabled)
          }
        }
      }
      .frame(minWidth: 520, minHeight: 440)
    }
    .task {
      guard model.selectedBackup == nil, let backup = model.backups.first else { return }
      await model.select(backup)
    }
  }

  private var selectedHost: Binding<String?> {
    Binding(
      get: { model.selectedBackup?.host },
      set: { host in
        Task { await model.select(model.backups.first { $0.host == host }) }
      }
    )
  }

  private var isCopied: Bool {
    if case .copied = model.state { return true }
    return false
  }
}
