import Dependencies
import Observation
import SwiftUI
import VinylFeverCore

@MainActor
@Observable
final class PlaylistRolesModel {
  enum LoadState {
    case loading
    case loaded(LibrarySnapshot, PlaylistRoles?)
    case failed(String)
  }
  private(set) var loadState: LoadState = .loading
  var snapshot: LibrarySnapshot? {
    guard case let .loaded(snapshot, _) = loadState else { return nil }
    return snapshot
  }
  var savedRoles: PlaylistRoles? {
    guard case let .loaded(_, roles) = loadState else { return nil }
    return roles
  }
  var isLoaded: Bool { snapshot != nil }
  var selections: [String: PlaylistRole] = [:]
  var filter: String
  private var saveError: String?
  var errorMessage: String? {
    if case let .failed(message) = loadState { return message }
    return saveError
  }
  var isSaving = false
  @ObservationIgnored @Dependency(\.librarySnapshotStore) private var snapshotStore
  @ObservationIgnored @Dependency(\.playlistRolesStore) private var rolesStore
  @ObservationIgnored @Dependency(\.playlistInboxClient) private var playlistInboxClient

  init(initialFilter: String = "all") {
    filter = initialFilter
  }

  var missingEntries: [PlaylistRoleEntry] {
    guard let snapshot, let savedRoles else { return [] }
    return PlaylistRoleMatcher.missing(snapshot: snapshot, roles: savedRoles)
  }
  var pendingEntries: [PlaylistRoleEntry] { savedRoles.map(PlaylistRoleMatcher.pending(roles:)) ?? [] }
  var rows: [LibraryPlaylist] { snapshot?.playlists ?? [] }

  func load() async {
    loadState = .loading
    selections = [:]
    saveError = nil
    do {
      guard let snapshot = try await snapshotStore.read() else {
        loadState = .failed("Refresh the library snapshot before editing playlist roles.")
        return
      }
      let roles = try await rolesStore.read()
      let resolved = roles.map { PlaylistRoleMatcher.resolve(snapshot: snapshot, roles: $0) } ?? []
      selections = Dictionary(resolved.compactMap { item in
        item.role.map { (item.playlist.persistentID, $0) }
      }, uniquingKeysWith: { first, _ in first })
      loadState = .loaded(snapshot, roles)
    } catch { loadState = .failed(error.localizedDescription) }
  }

  func useSuggestions() {
    let createdNames = (try? playlistInboxClient.processedNames()) ?? []
    for playlist in rows where selections[playlist.persistentID] == nil {
      if let role = PlaylistRoleSuggestion.suggest(name: playlist.name, kind: playlist.kind,
        folder: playlist.folder, createdNames: createdNames) {
        selections[playlist.persistentID] = role
      }
    }
  }

  func removeMissing(_ entry: PlaylistRoleEntry) {
    guard let snapshot, let savedRoles else { return }
    loadState = .loaded(snapshot, PlaylistRoles(updatedAt: savedRoles.updatedAt,
      playlists: savedRoles.playlists.filter { $0.persistentID != entry.persistentID }))
  }

  func save() async {
    guard let snapshot else { return }
    isSaving = true
    defer { isSaving = false }
    let unresolvedExisting = savedRoles.map { PlaylistRoleMatcher.missing(snapshot: snapshot, roles: $0) } ?? []
    let current = snapshot.playlists.compactMap { playlist in
      selections[playlist.persistentID].map { PlaylistRoleEntry(persistentID: playlist.persistentID, name: playlist.name, role: $0) }
    }
    let adoptedNames = Set(current.map(\.name))
    let stillPending = pendingEntries.filter { !adoptedNames.contains($0.name) }
    let roles = PlaylistRoles(updatedAt: .now, playlists: current + unresolvedExisting + stillPending)
    do {
      try await rolesStore.write(roles)
      loadState = .loaded(snapshot, roles)
      saveError = nil
    } catch { saveError = error.localizedDescription }
  }
}

struct PlaylistRolesView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model: PlaylistRolesModel

  init(initialFilter: String = "all") {
    _model = State(initialValue: PlaylistRolesModel(initialFilter: initialFilter))
  }

  private var visibleRows: [LibraryPlaylist] {
    switch model.filter {
    case "unlabeled": model.rows.filter { model.selections[$0.persistentID] == nil }
    case "missing": []
    case let role where role.hasPrefix("role:"):
      model.rows.filter { model.selections[$0.persistentID]?.rawValue == String(role.dropFirst(5)) }
    default: model.rows
    }
  }
  private var visibleMissing: [PlaylistRoleEntry] {
    guard model.filter == "all" || model.filter == "missing" else { return [] }
    return model.pendingEntries + model.missingEntries
  }

  var body: some View {
    NavigationStack {
      List {
        if let error = model.errorMessage {
          Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
        Section {
          Picker("Filter", selection: $model.filter) {
            Text("All").tag("all")
            Text("Unlabeled").tag("unlabeled")
            Text("Missing").tag("missing")
            ForEach(PlaylistRole.allCases, id: \.self) { role in Text(role.rawValue).tag("role:\(role.rawValue)") }
          }
        }
        if model.filter != "missing" {
          Section("Playlists") {
          ForEach(visibleRows) { playlist in
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name)
                Text("\(playlist.folder.map { $0 + " · " } ?? "")\(playlist.kind.rawValue) · \(playlist.members.count) songs")
                  .font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Picker("Role", selection: Binding(
                get: { model.selections[playlist.persistentID] },
                set: { model.selections[playlist.persistentID] = $0 }
              )) {
                Text("Unlabeled").tag(PlaylistRole?.none)
                ForEach(PlaylistRole.allCases.filter { $0 != .replay || !PlaylistRoleSuggestion.isPreCutoffReplay(playlist.name) }, id: \.self) { role in
                  Text(role.rawValue).tag(Optional(role))
                }
              }.labelsHidden().frame(width: 190)
            }
          }
        }
        }
        if !visibleMissing.isEmpty {
          Section("Missing from this library") {
            ForEach(visibleMissing, id: \.persistentID) { entry in
              HStack {
                VStack(alignment: .leading) {
                  Text(entry.name)
                  if let pendingSince = entry.pendingSince {
                    Text("Waiting for sync since \(pendingSince.formatted(date: .abbreviated, time: .omitted))")
                      .font(.caption).foregroundStyle(.secondary)
                  } else {
                    Text(entry.role.rawValue).font(.caption).foregroundStyle(.secondary)
                  }
                }
                Spacer()
                Button("Remove", role: .destructive) { model.removeMissing(entry) }
              }
            }
          }
        }
      }
      .navigationTitle("Playlist Roles")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .primaryAction) { Button("Save") { Task { await model.save(); if model.errorMessage == nil { dismiss() } } }.disabled(!model.isLoaded || model.isSaving) }
        ToolbarItem(placement: .automatic) { Button("Use Suggestions") { model.useSuggestions() }.disabled(!model.isLoaded || model.isSaving) }
      }
      .task { await model.load() }
    }
    .frame(minWidth: 760, minHeight: 520)
  }
}
