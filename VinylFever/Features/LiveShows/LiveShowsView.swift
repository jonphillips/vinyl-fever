import AppKit
import Dependencies
import SQLiteData
import Sharing
import SwiftUI
import UniformTypeIdentifiers
import VinylFeverCore

struct LiveShowsView: View {
  @Bindable var model: LiveShowModel
  @Shared(.appStorage("liveShowsInspectorPresented")) private var isInspectorPresented = true
  @Shared(.appStorage("liveShowsTableColumns")) private var columnCustomization = TableColumnCustomization<ShowTableRow>()
  @State private var selectedRows = Set<ShowTableRow.ID>()
  @State private var isShowingPaste = false
  @State private var pastedText = ""
  @State private var dateText = ""
  @State private var pendingSongRemoval: SongRemovalConfirmation?
  @State private var isShowingSource = false
  @State private var isShowingRunStatus = false
  @State private var coverImage: NSImage?
  @FocusState private var focusedInspectorField: InspectorField?

  @FetchAll(SourceLabel.order(by: \.token))
  private var persistedSourceLabels: [SourceLabel]
  @FetchAll(AppSetting.all)
  private var persistedSettings: [AppSetting]

  var body: some View {
    Group {
      if let folder = model.scannedShowFolder {
        showWindow(folder)
      } else {
        ContentUnavailableView {
          Label("Open a show folder", systemImage: "music.note.list")
        } description: {
          if let message = model.scanErrorMessage {
            Text(message)
          } else {
            Text("Review a live show, prepare its files, and import it to Music — or drop a folder here.")
          }
        } actions: {
          Button(action: openFolder) { Label("Open…", systemImage: "folder") }
            .buttonStyle(.borderedProminent)
        }
      }
    }
    .navigationTitle(model.scannedShowFolder?.root.lastPathComponent ?? "Live Shows")
    .dropDestination(for: URL.self) { urls, _ in
      guard !model.isRunActive else { return false }
      guard let url = urls.first,
        let route = LiveShowDrop.route(url, isDirectory: model.isDirectory)
      else { return false }
      switch route {
      case let .showFolder(folder):
        Task { await model.scanShowFolder(at: folder) }
      case let .setlist(file):
        guard model.scannedShowFolder != nil else { return false }
        Task { await model.loadSetlistText(from: file) }
      case let .cover(image):
        guard model.scannedShowFolder != nil, !model.isRunActive else { return false }
        model.selectedCoverURL = image
      }
      return true
    }
    .toolbar {
      if model.scannedShowFolder != nil {
        ToolbarItem {
          Button { isShowingRunStatus = true } label: {
            HStack(spacing: 7) {
              if model.isRunActive { ProgressView().controlSize(.small) }
              Text(model.statusTitle).foregroundStyle(statusColor)
            }
          }
          .popover(isPresented: $isShowingRunStatus, arrowEdge: .bottom) { runStatusPopover }
          .help("Show import progress and step details")
        }
        ToolbarItem {
          Menu {
            Button("Build Files Only…") { Task { await model.perform(.buildFilesOnly) } }
              .disabled(!model.isEnabled(.buildFilesOnly))
          } label: {
            Label(model.primaryAction.title, systemImage: primaryActionSymbol)
          } primaryAction: { performPrimaryAction() }
          .menuStyle(.button)
          .buttonStyle(.borderedProminent)
          .disabled(!model.primaryAction.enabled)
          .help(model.primaryAction.reason ?? model.primaryAction.title)
        }
        ToolbarItem {
          Toggle(isOn: Binding($isInspectorPresented)) {
            Label("Show Inspector", systemImage: "sidebar.right")
          }
          .toggleStyle(.button)
        }
      } else {
        ToolbarItem { Button(action: openFolder) { Label("Open…", systemImage: "folder") } }
      }
      ToolbarItem(placement: .automatic) {
        Menu {
          Button("Open…", action: openFolder)
          if model.scannedShowFolder != nil {
            Button("Show in Finder") { Task { await model.perform(.showInFinder) } }
            Button("Close Show") { Task { await model.perform(.closeShow) } }
              .disabled(!model.isEnabled(.closeShow))
          }
        } label: { Image(systemName: "ellipsis.circle") }
      }
    }
    .confirmationDialog(model.destination?.title ?? "", item: $model.destination) { choice in
      switch choice {
      case .import:
        Button("Import to Music") { Task { await model.importToMusic() } }
        Button("Cancel", role: .cancel) {}
      case .buildFiles:
        Button("Build Files Only") { Task { await model.buildFilesOnly() } }
        Button("Cancel", role: .cancel) {}
      case .cleanUp:
        Button("Clean Up & Close", role: .destructive) {
          Task { await model.cleanUpAndClose() }
        }
        Button("Cancel", role: .cancel) {}
      }
    } message: { choice in
      Text(confirmationMessage(for: choice))
    }
    .confirmationDialog(pendingSongRemoval?.dialogTitle ?? "Remove Song?", item: $pendingSongRemoval) { confirmation in
      Button("Move to Trash", role: .destructive) {
        Task { await model.removeSong(fileID: confirmation.fileID, undoManager: undoManager) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { confirmation in
      Text(confirmation.dialogMessage)
    }
    .alert("Couldn't Remove Song", isPresented: Binding(
      get: { model.fileOperationErrorMessage != nil },
      set: { if !$0 { model.fileOperationErrorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { model.fileOperationErrorMessage = nil }
    } message: {
      Text(model.fileOperationErrorMessage ?? "")
    }
    .sheet(isPresented: $isShowingPaste) {
      pasteSheet
    }
    .task(id: AppSetting.current(from: persistedSettings)) {
      await model.refreshToolStatuses(settings: AppSetting.current(from: persistedSettings))
    }
  }

  private func showWindow(_ folder: ScannedShowFolder) -> some View {
    let rows = ShowTableRow.rows(folder: folder, draft: model.setlistDraft, metadata: model.currentMetadataByFileID)
    return Table(rows, selection: $selectedRows, columnCustomization: Binding($columnCustomization)) {
      TableColumn("#") { row in Text(row.number).monospacedDigit() }.width(min: 42, ideal: 48, max: 58)
      TableColumn("File") { row in
        if let file = row.file { Text(file.url.lastPathComponent).lineLimit(1).help(file.url.path) }
        else { Label("No file", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
      }.width(min: 170, ideal: 250)
      TableColumn("Title") { row in
        if let track = row.track {
          HStack(spacing: 5) {
            TextField("Title", text: Binding(
              get: { model.setlistDraft?.tracks.first(where: { $0.id == track.id })?.title ?? track.title },
              set: { model.setTrackTitle($0, id: track.id) }
            ))
            .textFieldStyle(.plain)
            if !track.title.contains(where: \.isLetter) && !track.title.contains(where: \.isNumber) {
              Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Title has no letters or numbers")
            }
          }
        } else if let file = row.file,
          let fileIndex = rows.firstIndex(where: { $0.file?.id == file.id }) {
          HStack(spacing: 5) {
            TextField("Add title", text: Binding(
              get: { model.title(forFileAt: fileIndex) ?? "" },
              set: { model.setTitle($0, forFileAt: fileIndex) }
            ))
            .textFieldStyle(.plain)
            if model.title(forFileAt: fileIndex)?.isEmpty != false {
              Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Missing title")
            }
          }
        } else {
          Label("Missing title", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
      }.width(min: 180, ideal: 280)
      TableColumn("Time") { row in Text(row.durationText).monospacedDigit().foregroundStyle(.secondary) }.width(min: 55, ideal: 65, max: 80)
      TableColumn("Format") { row in Text(row.file?.format.rawValue.uppercased() ?? "—").foregroundStyle(.secondary) }.width(min: 65, ideal: 70, max: 90)
    }
    .contextMenu { tableContextMenu }
    .onCopyCommand { model.copyText(for: selectedTrackIDs).map { [NSItemProvider(object: $0 as NSString)] } ?? [] }
    .onDeleteCommand { model.deleteTitles(ids: selectedTrackIDs, undoManager: undoManager) }
    .disabled(model.isRunActive)
    .inspector(isPresented: Binding($isInspectorPresented)) { inspector(folder) }
    .navigationDocument(folder.root)
    .task(id: MetadataRefreshID(root: folder.root, fileIDs: folder.audioFiles.map(\.id), toolStatuses: model.toolStatuses, hasResolvedToolStatuses: model.hasResolvedToolStatuses)) {
      await model.refreshCurrentMetadata()
    }
  }

  @ViewBuilder private var tableContextMenu: some View {
    Button("Insert Title Above", systemImage: "plus") { model.insertTitle(at: firstSelectedTrackIndex, undoManager: undoManager) }
      .disabled(selectedTrackIDs.isEmpty)
    Button("Delete Title", systemImage: "trash", role: .destructive) { model.deleteTitles(ids: selectedTrackIDs, undoManager: undoManager) }
      .disabled(selectedTrackIDs.isEmpty)
    Divider()
    Button("Move Title Up", systemImage: "arrow.up") { moveSelectedTitles(by: -1) }
      .disabled(selectedTrackIDs.isEmpty)
    Button("Move Title Down", systemImage: "arrow.down") { moveSelectedTitles(by: 1) }
      .disabled(selectedTrackIDs.isEmpty)
    Divider()
    Button("Copy", systemImage: "doc.on.doc", action: copySelectedRows)
      .disabled(selectedTrackIDs.isEmpty)
    Divider()
    Button("Remove Song…", systemImage: "trash", role: .destructive) {
      guard let row = selectedSongRow, let file = row.file else { return }
      let title = row.track?.title
      pendingSongRemoval = SongRemovalConfirmation(
        fileID: file.id,
        filename: file.url.lastPathComponent,
        title: title?.isEmpty == false ? title : nil
      )
    }
    .disabled(model.isRunActive || selectedSongRow == nil)
  }

  /// Rows are keyed by file, so the selection follows the moved titles to their new rows.
  private func moveSelectedTitles(by offset: Int) {
    let moving = selectedTrackIDs
    model.moveTitles(ids: moving, by: offset, undoManager: undoManager)
    guard let folder = model.scannedShowFolder else { return }
    let rows = ShowTableRow.rows(folder: folder, draft: model.setlistDraft, metadata: model.currentMetadataByFileID)
    selectedRows = Set(rows.compactMap { row in row.track.map { moving.contains($0.id) } == true ? row.id : nil })
  }

  private var selectedSongRow: ShowTableRow? {
    guard selectedRows.count == 1,
      let folder = model.scannedShowFolder,
      let row = ShowTableRow.rows(folder: folder, draft: model.setlistDraft, metadata: model.currentMetadataByFileID).first(where: { selectedRows.contains($0.id) }),
      row.file != nil
    else { return nil }
    return row
  }

  private func inspector(_ folder: ScannedShowFolder) -> some View {
    Form {
      Section("Show") {
        TextField("Artist", text: fieldBinding(\.artist))
        TextField("Album", text: fieldBinding(\.album))
          .focused($focusedInspectorField, equals: .album)
          .onSubmit(fillAlbumFields)
        TextField("Album Artist", text: fieldBinding(\.albumArtist))
        TextField("Date", text: $dateText)
          .onChange(of: dateText) { _, value in updateDate(value) }
          .onAppear { dateText = model.setlistDraft?.tags.date.text ?? "" }
          .onChange(of: model.setlistDraft?.tags.date) { _, value in dateText = value?.text ?? "" }
        TextField("Venue", text: fieldBinding(\.venue))
        TextField("Location", text: fieldBinding(\.location))
        sourcePicker
        LabeledContent("Album title", value: metadata?.albumTitle ?? "—")
        LabeledContent("Sort album", value: metadata?.sortAlbum ?? "—")
      }
      Section("Cover") {
        if let cover = model.selectedCoverURL {
          HStack {
            Image(nsImage: coverImage ?? NSImage(size: NSSize(width: 44, height: 44)))
              .resizable().scaledToFit().frame(width: 44, height: 44)
            Text(cover.lastPathComponent).lineLimit(1)
          }
        }
        Picker("Artwork", selection: $model.selectedCoverURL) {
          Text("None").tag(URL?.none)
          ForEach(folder.coverCandidates, id: \.self) { url in Text(url.lastPathComponent).tag(Optional(url)) }
        }
      }
      Section("Setlist") {
        setlistSourcePicker(folder)
        Text(originDescription).foregroundStyle(.secondary)
        if case let .readWithAI(result) = model.setlistOrigin {
          ForEach(Array(result.issues.enumerated()), id: \.offset) { _, issue in Label(issue.displayMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
          DisclosureGroup("Dropped lines (\(result.allDropped.count))") {
            ForEach(Array(result.allDropped.enumerated()), id: \.offset) { _, line in Text(line).font(.caption) }
          }
        }
        if let error = model.setlistErrorMessage { Text(error).foregroundStyle(.orange) }
        if !model.isFrontierConfigured, model.setlistErrorMessage != nil {
          SettingsLink { Text("Open Settings…") }
        }
        Button("Show Source Text…") { isShowingSource = true }
          .popover(isPresented: $isShowingSource) {
            ScrollView { Text(model.setlistInput).textSelection(.enabled).padding() }.frame(minWidth: 420, minHeight: 280)
          }
      }
      if let error = model.runLogErrorMessage { Section("Run") { Text(error).foregroundStyle(.red) } }
    }
    .formStyle(.grouped)
    .padding()
    .frame(minWidth: 280)
    .disabled(model.isRunActive)
    .onChange(of: focusedInspectorField) { oldValue, newValue in
      if oldValue == .album, newValue != .album { fillAlbumFields() }
    }
    .task(id: model.selectedCoverURL) {
      coverImage = model.selectedCoverURL.flatMap(NSImage.init(contentsOf:))
    }
  }

  private var sourcePicker: some View {
    Picker("Source", selection: $model.selectedSourceLabelID) {
      Text("Unknown").tag(SourceLabel.ID?.none)
      ForEach(SourceLabel.deduplicated(persistedSourceLabels)) { label in Text(label.token).tag(Optional(label.id)) }
    }
  }

  private func setlistSourcePicker(_ folder: ScannedShowFolder) -> some View {
    Menu {
      Button("Filenames") { model.useFilenameTitles() }
      if let root = model.scannedShowFolder?.root {
        let working = root.appendingPathComponent(ApplyPlan.workingDirectoryName).appendingPathComponent("setlist.txt")
        Button("Your saved review (Working/setlist.txt)") { Task { await model.loadSetlistText(from: working) } }
          .disabled(model.setlistOrigin != .savedReview && !FileManager.default.fileExists(atPath: working.path))
      }
      ForEach(folder.setlistCandidates, id: \.self) { url in
        Button(url.lastPathComponent) { Task { await model.loadSetlistText(from: url) } }
      }
      Divider()
      Button("Choose File…", action: openSetlistFile)
      Button("Paste Text…") { pastedText = ""; isShowingPaste = true }
    } label: {
      Label(originLabel, systemImage: "text.page")
    }
  }

  private var runStatusPopover: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Import to Music").font(.headline)
      stepDisclosure("Build files", step: .build) {
        ApplyRunStatus(state: model.importRun.applyStatus(), revealWorkingDirectory: { Task { await model.revealWorkingDirectory() } })
      }
      if let showPlan = model.currentShowPlan {
        let applyPlan = ApplyPlan(showPlan: showPlan, showRoot: model.scannedShowFolder?.root ?? URL(fileURLWithPath: "/"), coverURL: model.selectedCoverURL)
        let conversionPlan = ConversionPlan(applyPlan: applyPlan)
        stepDisclosure("Convert to ALAC or Copy to Output", step: .convert) {
          ConversionRunStatus(state: model.importRun.conversionStatus(), plan: conversionPlan, revealOutputDirectory: { Task { await model.revealOutputDirectory() } })
        }
        stepDisclosure("Verify", step: .verify) { VerificationRunStatus(state: model.importRun.verificationStatus(), root: model.scannedShowFolder?.root ?? URL(fileURLWithPath: "/")) }
        stepDisclosure("Add to Music", step: .addToMusic) { LibraryImportStatus(state: model.importRun.libraryImportStatus(), root: model.scannedShowFolder?.root ?? URL(fileURLWithPath: "/")) }
        stepDisclosure("Confirm in Music", step: .confirmInMusic) { LibraryReadStatus(state: model.importRun.libraryReadStatus(), root: model.scannedShowFolder?.root ?? URL(fileURLWithPath: "/")) }
      }
      HStack {
        Button("Reveal Working") { Task { await model.revealWorkingDirectory() } }
        Button("Reveal Output") { Task { await model.revealOutputDirectory() } }
      }
    }
    .padding(16)
    .frame(width: 420)
  }

  private func stepDisclosure<Content: View>(_ title: String, step: LiveShowStep, @ViewBuilder content: @escaping () -> Content) -> some View {
    DisclosureGroup { content().padding(.leading, 24) } label: {
      Label(title, systemImage: stepImage(model.stepState(step)))
    }
  }

  private func stepImage(_ state: LiveShowModel.StepState) -> String {
    switch state {
    case .notStarted: "circle"
    case .running: "hourglass"
    case .succeeded: "checkmark.circle.fill"
    case .failed: "xmark.circle.fill"
    }
  }

  private var pasteSheet: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Read Setlist Text").font(.headline)
      TextEditor(text: $pastedText).font(.body.monospaced()).frame(minWidth: 440, minHeight: 260)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel) { isShowingPaste = false }
        Button("Read") {
          model.setlistInput = pastedText
          Task { await model.parseSetlistInput() }
          isShowingPaste = false
        }.keyboardShortcut(.defaultAction)
      }
    }
    .padding(20)
    .fixedSize()
  }

  private var metadata: ShowMetadata? {
    guard let draft = model.setlistDraft else { return nil }
    let label = SourceLabel.deduplicated(persistedSourceLabels).first { $0.id == model.selectedSourceLabelID }
    return ShowMetadata(tags: draft.tags, source: label)
  }

  private var selectedTrackIDs: Set<SetlistTrack.ID> {
    guard let folder = model.scannedShowFolder else { return [] }
    let rows = ShowTableRow.rows(folder: folder, draft: model.setlistDraft, metadata: model.currentMetadataByFileID)
    return Set(rows.compactMap { selectedRows.contains($0.id) ? $0.track?.id : nil })
  }

  private var firstSelectedTrackIndex: Int {
    guard let draft = model.setlistDraft else { return 0 }
    return draft.tracks.firstIndex(where: { selectedTrackIDs.contains($0.id) }) ?? 0
  }

  private var primaryActionSymbol: String {
    switch model.phase {
    case .stopped: "arrow.clockwise"
    case .inMusic: "checkmark.seal"
    case .imported, .inMusicPartial: "arrow.clockwise"
    default: "square.and.arrow.down"
    }
  }

  private var statusColor: Color {
    switch model.phase {
    case .stopped: .red
    case .inMusic: .green
    case .inMusicPartial: .orange
    case .review where !(model.currentShowPlan?.issues.filter(\.isBlocking).isEmpty ?? true): .orange
    default: .secondary
    }
  }

  private var originLabel: String {
    switch model.setlistOrigin {
    case .savedReview: "Your saved review"
    case let .formatted(url): url.lastPathComponent
    case .pasted: "Pasted text"
    case .readWithAI: "AI normalized notes"
    case .filenames: "Filenames"
    }
  }

  private var originDescription: String {
    switch model.setlistOrigin {
    case .savedReview: "Your saved review · parsed from Working/setlist.txt"
    case .formatted: "Formatted setlist · parsed locally"
    case .pasted: SetlistText.isFormatted(model.setlistInput) ? "Formatted setlist · parsed locally" : "Pasted notes · read with AI when available"
    case let .readWithAI(result): "Read with AI · \(result.normalized.confidence.rawValue) confidence"
    case .filenames: "From filenames"
    }
  }

  private func fieldBinding(_ keyPath: WritableKeyPath<ShowTags, Field>) -> Binding<String> {
    Binding(
      get: { model.setlistDraft.map { $0.tags[keyPath: keyPath].text } ?? "" },
      set: { value in
        guard var draft = model.setlistDraft else { return }
        draft.tags[keyPath: keyPath] = Field(value)
        model.setlistDraft = draft
      }
    )
  }

  private func updateDate(_ value: String) {
    guard var draft = model.setlistDraft else { return }
    if value.isEmpty {
      draft.tags.date = .unknown
    } else {
      let parsed = DateField(isoString: value)
      guard parsed != .unknown else { return }
      draft.tags.date = parsed
    }
    model.setlistDraft = draft
  }

  private func fillAlbumFields() {
    guard var draft = model.setlistDraft else { return }
    draft.tags.album = Field(draft.tags.album.text)
    draft.tags = draft.tags.fillingFieldsFromAlbum()
    model.setlistDraft = draft
  }

  private func copySelectedRows() {
    guard let text = model.copyText(for: selectedTrackIDs) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  private func performPrimaryAction() {
    guard let command = model.primaryAction.command else { openFolder(); return }
    Task { await model.perform(command) }
  }

  private func confirmationMessage(for choice: LiveShowModel.Destination) -> String {
    switch choice {
    case .import: return model.importConfirmationMessage
    case .buildFiles: return "Builds the show in Working, converts or copies it to Output, and verifies the files. Existing run files will be replaced; Working/setlist.txt is kept."
    case .cleanUp: return "Deletes Working/ and Output/. The original show folder files remain."
    }
  }

  private func openFolder() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = false
    panel.prompt = "Open"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await model.scanShowFolder(at: url) }
  }

  private func openSetlistFile() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowedContentTypes = [.plainText, .text]
    panel.prompt = "Choose"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await model.loadSetlistText(from: url) }
  }

  @Environment(\.undoManager) private var undoManager

  private enum InspectorField: Hashable {
    case album
  }
}

struct ShowTableRow: Identifiable {
  enum ID: Hashable { case track(UUID); case file(UUID); case empty(Int) }
  var id: ID
  var number: String
  var track: SetlistTrack?
  var file: ScannedAudioFile?
  var durationText: String

  static func rows(folder: ScannedShowFolder, draft: SetlistDraft?, metadata: [ScannedAudioFile.ID: AudioMetadataLoadState]) -> [Self] {
    let files = folder.audioFiles.sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
    let tracks = draft?.tracks ?? []
    let count = max(files.count, tracks.count)
    return (0..<count).map { index in
      let file = files.indices.contains(index) ? files[index] : nil
      let track = tracks.indices.contains(index) ? tracks[index] : nil
      let identifier: ID
      if let file { identifier = .file(file.id) }
      else if let track { identifier = .track(track.id) }
      else { identifier = .empty(index) }
      let duration = file.flatMap { metadata[$0.id]?.tags?.durationSeconds }.map(Self.duration) ?? "—"
      return Self(id: identifier, number: String(index + 1), track: track, file: file, durationText: duration)
    }
  }

  private static func duration(_ seconds: Double) -> String {
    let value = max(0, Int(seconds.rounded()))
    return "\(value / 60):\(String(format: "%02d", value % 60))"
  }
}

private struct SongRemovalConfirmation: Identifiable {
  var fileID: ScannedAudioFile.ID
  var filename: String
  var title: String?

  var id: ScannedAudioFile.ID { fileID }
  var dialogTitle: String { "Remove “\(filename)”?" }
  var dialogMessage: String {
    let titleMessage = title.map { " Its title, “\($0)”, is removed too." } ?? ""
    return "Moves this file to the Trash and removes its row from the show. You can put it back from the Trash in Finder.\(titleMessage)"
  }
}

private struct MetadataRefreshID: Equatable {
  var root: URL
  var fileIDs: [ScannedAudioFile.ID]
  var toolStatuses: [ToolStatus]
  var hasResolvedToolStatuses: Bool
}

private extension URL {
  func relativePath(from root: URL) -> String {
    let rootPath = root.standardizedFileURL.path
    let filePath = standardizedFileURL.path
    guard filePath.hasPrefix(rootPath) else { return lastPathComponent }
    return String(filePath.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
  }
}
private struct ApplyRunStatus: View {
  let state: ApplyRunState
  let revealWorkingDirectory: () -> Void

  var body: some View {
    switch state {
    case .idle:
      EmptyView()
    case let .running(plan):
      Label("Applying \(plan.tracks.count) files", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .completed(result):
      HStack(spacing: 10) {
        Label(
          result.exitSummary,
          systemImage: result.didSucceed ? "checkmark.circle" : "exclamationmark.triangle"
        )
        .foregroundStyle(result.didSucceed ? .green : .orange)
        Button(action: revealWorkingDirectory) {
          Label("Reveal Working", systemImage: "folder")
        }
      }
      .font(.callout)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.red)
    }
  }
}

private struct ConversionRunStatus: View {
  let state: ConversionRunState
  let plan: ConversionPlan
  let revealOutputDirectory: () -> Void

  var body: some View {
    switch state {
    case .idle:
      EmptyView()
    case let .running(plan):
      Label("Preparing Output for \(plan.tracks.count) tracks", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .skipped(message):
      Label(message, systemImage: "forward")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .completed(result):
      HStack(spacing: 10) {
        Label(
          result.exitSummary,
          systemImage: result.didSucceed ? "checkmark.circle" : "exclamationmark.triangle"
        )
        .foregroundStyle(result.didSucceed ? .green : .orange)
        if result.didSucceed {
          Button(action: revealOutputDirectory) {
            Label("Reveal Output", systemImage: "folder")
          }
        }
      }
      .font(.callout)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.red)
    }
  }
}

private struct VerificationRunStatus: View {
  let state: VerificationRunState
  let root: URL

  var body: some View {
    switch state {
    case .idle:
      EmptyView()
    case let .running(plan):
      Label("Verifying \(plan.tracks.count) files", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .completed(result):
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Label(
            result.didVerify ? "Verified" : "Not verified",
            systemImage: result.didVerify ? "checkmark.seal" : "xmark.seal"
          )
          .foregroundStyle(result.didVerify ? .green : .red)
          Text("\(result.actualFileCount)/\(result.expectedFileCount) files")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        LazyVStack(alignment: .leading, spacing: 6) {
          ForEach(result.files) { file in
            VerificationFileResultRow(result: file, root: root)
          }
        }
      }
      .font(.callout)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.red)
    }
  }
}

private struct VerificationFileResultRow: View {
  let result: VerificationFileResult
  let root: URL

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: result.didVerify ? "checkmark.circle" : "exclamationmark.triangle")
        .foregroundStyle(result.didVerify ? .green : .red)
        .frame(width: 18)
      VStack(alignment: .leading, spacing: 2) {
        Text(result.url.relativePath(from: root))
          .font(.caption.monospaced())
          .textSelection(.enabled)
        Text(result.note)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}

private struct LibraryImportStatus: View {
  let state: LibraryImportState
  let root: URL

  var body: some View {
    switch state {
    case .idle:
      EmptyView()
    case .requestingPermission:
      Label("Requesting Music automation access", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .running(plan):
      Label("Importing \(plan.tracks.count) files into Music", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .permission(permission):
      Label(permission.displayMessage, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(permission == .authorized ? .green : .orange)
    case let .completed(result):
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Label(
            result.didSucceed ? "Imported to Music" : "Import incomplete",
            systemImage: result.didSucceed ? "checkmark.seal" : "xmark.seal"
          )
          .foregroundStyle(result.didSucceed ? .green : .red)
          Text(result.exitSummary)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        LazyVStack(alignment: .leading, spacing: 6) {
          ForEach(result.tracks) { track in
            ImportedTrackRow(track: track, root: root)
          }
        }
      }
      .font(.callout)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.red)
    }
  }
}

private struct ImportedTrackRow: View {
  let track: ImportedTrack
  let root: URL

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: systemImage)
        .foregroundStyle(statusColor)
        .frame(width: 18)
      VStack(alignment: .leading, spacing: 2) {
        Text(track.sourceURL.relativePath(from: root))
          .font(.caption.monospaced())
          .textSelection(.enabled)
        Text(track.note)
          .font(.caption)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
      }
    }
  }

  private var systemImage: String {
    switch track.status {
    case .imported:
      "checkmark.circle"
    case .alreadyPresent:
      "checkmark.circle"
    case .dropped:
      "arrow.down.circle"
    case .failed:
      "exclamationmark.triangle"
    }
  }

  private var statusColor: Color {
    switch track.status {
    case .imported:
      .green
    case .alreadyPresent:
      .secondary
    case .dropped:
      .blue
    case .failed:
      .red
    }
  }
}

private struct LibraryReadStatus: View {
  let state: LibraryReadState
  let root: URL

  var body: some View {
    switch state {
    case .idle:
      EmptyView()
    case .requestingPermission:
      Label("Requesting Music automation access", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .running(plan):
      Label("Reading Music for \(plan.albumTitle)", systemImage: "hourglass")
        .font(.callout)
        .foregroundStyle(.secondary)
    case let .permission(permission):
      Label(permission.displayMessage, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(permission == .authorized ? .green : .orange)
    case let .completed(result):
      let total = result.trackResolutions.count
      let alreadyPresent = result.resolvedCount
      let newCount = total - alreadyPresent
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Label(
            Self.dedupSummary(total: total, alreadyPresent: alreadyPresent, newCount: newCount),
            systemImage: alreadyPresent == 0 ? "square.and.arrow.down" : "checkmark.circle.fill"
          )
          .foregroundStyle(newCount == 0 && total > 0 ? Color.secondary : Color.green)
          Text("\(result.libraryTracks.count) in Music album")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        LazyVStack(alignment: .leading, spacing: 6) {
          ForEach(result.trackResolutions) { resolution in
            LibraryTrackResolutionRow(resolution: resolution, root: root)
          }
        }
      }
      .font(.callout)
    case let .failed(message):
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(.red)
    }
  }

  /// Pre-import duplicate verdict for the scoped album read: how many produced
  /// tracks already exist in Music (and would be skipped) versus how many are new.
  static func dedupSummary(total: Int, alreadyPresent: Int, newCount: Int) -> String {
    if total == 0 {
      return "No tracks to import"
    }
    if alreadyPresent == 0 {
      return "All \(total) new — nothing already in Music"
    }
    if newCount == 0 {
      return "All \(total) already in Music — import will skip them"
    }
    return "\(alreadyPresent) already in Music · \(newCount) new to import"
  }
}

private struct LibraryTrackResolutionRow: View {
  let resolution: LibraryTrackResolution
  let root: URL

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: systemImage)
        .foregroundStyle(iconColor)
        .frame(width: 18)
      VStack(alignment: .leading, spacing: 2) {
        Text(resolution.producedFile.relativePath(from: root))
          .font(.caption.monospaced())
          .textSelection(.enabled)
        Text(detail)
          .font(.caption)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
      }
    }
  }

  private var systemImage: String {
    if resolution.isResolved {
      return "checkmark.circle.fill"
    }
    switch resolution.failure {
    case .ambiguous:
      return "exclamationmark.triangle"
    case .notFound, .none:
      return "plus.circle"
    }
  }

  private var iconColor: Color {
    if resolution.isResolved {
      return .secondary
    }
    switch resolution.failure {
    case .ambiguous:
      return .orange
    case .notFound, .none:
      return .green
    }
  }

  private var detail: String {
    if resolution.isResolved {
      let strategy = resolution.strategy?.displayName ?? "unknown"
      return "Already in Music — import will skip (matched by \(strategy))."
    }
    switch resolution.failure {
    case let .ambiguous(strategy, _):
      return "Multiple \(strategy.displayName) matches in Music — import may create a duplicate."
    case .notFound, .none:
      return "New — will import."
    }
  }
}
