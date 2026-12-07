import Dependencies
import AVFoundation
import AVKit
import MediaPlayer
import MusicKit
import SQLiteData
import SwiftUI
import VinylFeverAppleMusic
import VinylFeverAppleMusicLive
import VinylFeverNotes

@main
struct VinylFeverMobileApp: App {
  @State private var shelfModel: PlaylistShelfModel
  @State private var playbackModel: PlaylistPlaybackModel
  @State private var nowPlayingModel: NowPlayingModel
  @State private var keepModel: PlaylistKeepModel
  @State private var notesModel: PlaylistTasteNotesModel
  @State private var progressModel: PlaylistProgressModel
  @State private var reviewsModel: PlaylistReviewsModel
  @State private var createModel: PlaylistCreateModel
  @State private var catchupModel: PlaylistCatchupModel
  @State private var connectivityModel: ConnectivityModel
  @State private var djPreferenceModel: DJPreferenceModel
  @State private var databaseStartupError: String?

  init() {
    let databaseStartupError = MobileDatabase.prepareDefaultDependencies()
    prepareDependencies {
      $0.appleMusicCatalogClient = .liveValue
      $0.catalogMatchResolver = .liveValue
      $0.playlistCreateSupportClient = PlaylistCreateSupportClientKey.liveValue
    }
    _shelfModel = State(initialValue: PlaylistShelfModel())
    _playbackModel = State(initialValue: PlaylistPlaybackModel())
    _nowPlayingModel = State(initialValue: NowPlayingModel())
    _keepModel = State(initialValue: PlaylistKeepModel())
    _notesModel = State(initialValue: PlaylistTasteNotesModel())
    _progressModel = State(initialValue: PlaylistProgressModel())
    _reviewsModel = State(initialValue: PlaylistReviewsModel())
    _createModel = State(initialValue: PlaylistCreateModel())
    _catchupModel = State(initialValue: PlaylistCatchupModel())
    _connectivityModel = State(initialValue: ConnectivityModel())
    _djPreferenceModel = State(initialValue: DJPreferenceModel())
    _databaseStartupError = State(initialValue: databaseStartupError)
  }

  var body: some Scene {
    WindowGroup {
      PlaylistHomeView(model: shelfModel, playbackModel: playbackModel, nowPlayingModel: nowPlayingModel,
        keepModel: keepModel, notesModel: notesModel, progressModel: progressModel,
        reviewsModel: reviewsModel, createModel: createModel, catchupModel: catchupModel,
        connectivityModel: connectivityModel, djPreferenceModel: djPreferenceModel,
        databaseStartupError: databaseStartupError)
    }
  }
}

private struct PlaylistHomeView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.scenePhase) private var scenePhase
  @State private var didApplyInitialSelection = false
  @AppStorage("djEnabled") private var djEnabled = false
  @Bindable var model: PlaylistShelfModel
  let playbackModel: PlaylistPlaybackModel
  let nowPlayingModel: NowPlayingModel
  @Bindable var keepModel: PlaylistKeepModel
  @Bindable var notesModel: PlaylistTasteNotesModel
  @Bindable var progressModel: PlaylistProgressModel
  @Bindable var reviewsModel: PlaylistReviewsModel
  @Bindable var createModel: PlaylistCreateModel
  @Bindable var catchupModel: PlaylistCatchupModel
  let connectivityModel: ConnectivityModel
  @Bindable var djPreferenceModel: DJPreferenceModel
  let databaseStartupError: String?

  private var selectedPlaylist: PlaylistShelfPlaylist? {
    guard case let .playlist(id) = model.selection else { return nil }
    return model.playlists.first { $0.id == id }
  }

  var body: some View {
    NavigationSplitView {
      List(selection: $model.selection) {
        Picker("Playlist status", selection: Binding(
          get: { model.selectedSegment },
          set: { model.selectSegment($0) }
        )) {
          Text("Active \(model.count(in: .active))").tag(PlaylistShelfSegment.active)
          Text("Archived \(model.count(in: .archived))").tag(PlaylistShelfSegment.archived)
        }
        .pickerStyle(.segmented)

        if let weekly = model.weeklyPlaylist {
          Section {
            NavigationLink(value: PlaylistShelfSelection.playlist(weekly.id)) {
              PlaylistRow(playlist: weekly, progress: progressModel.results[weekly.id],
                isFinished: reviewsModel.finishedEntries[weekly.id] != nil,
                creationStatusText: model.creationStatusText(for: weekly),
                djPreferenceModel: djPreferenceModel, defaultDJEnabled: djEnabled)
            }
            .tag(PlaylistShelfSelection.playlist(weekly.id))
            .contextMenu { DJPreferenceMenu(model: djPreferenceModel,
              key: DJPreferenceKey(playlist: weekly), defaultEnabled: djEnabled) }
          } header: {
            Text("New Music Weekly")
          }
        }

        Section {
          NavigationLink(value: PlaylistShelfSelection.catchup) {
            HStack {
              Label("Playlist Catchup", systemImage: "arrow.uturn.forward")
              Spacer()
              DJPreferenceStatus(preference: djPreferenceModel.preference(for: .catchup))
              Text("\(catchupModel.songs.count)").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            }
          }
          .tag(PlaylistShelfSelection.catchup)
          .contextMenu { DJPreferenceMenu(model: djPreferenceModel, key: .catchup, defaultEnabled: djEnabled) }
        }

        Section {
          if model.hasUnreadableFiles || progressModel.hasUnreadableListeningLog || reviewsModel.hasUnreadableFiles || catchupModel.hasUnreadableFiles {
            Label("Some playlist, review, or listening data is still downloading from iCloud. Pull to refresh.",
              systemImage: "icloud.and.arrow.down")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          if let failure = progressModel.refreshFailure {
            Text("Progress couldn't refresh: \(failure). Showing the last saved progress.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          if let message = model.emptyMessage {
            PlaylistShelfEmptyView(segment: model.selectedSegment, message: message)
          }
          ForEach(model.displayedPlaylists) { playlist in
            NavigationLink(value: PlaylistShelfSelection.playlist(playlist.id)) {
              PlaylistRow(playlist: playlist, progress: progressModel.results[playlist.id],
                isFinished: reviewsModel.finishedEntries[playlist.id] != nil,
                creationStatusText: model.creationStatusText(for: playlist),
                djPreferenceModel: djPreferenceModel, defaultDJEnabled: djEnabled)
            }
            .tag(PlaylistShelfSelection.playlist(playlist.id))
            .contextMenu { DJPreferenceMenu(model: djPreferenceModel,
              key: DJPreferenceKey(playlist: playlist), defaultEnabled: djEnabled) }
          }
        } header: {
          Text("Playlists")
        }
      }
      .listStyle(.sidebar)
      .navigationTitle("Playlists")
      .refreshable {
        await model.refresh()
        await catchupModel.refresh(currentWeeklyTrackKeys: model.weeklyTrackKeys)
        await progressModel.refresh(model.playlists, libraryPlaylists: model.libraryPlaylists)
        await reviewsModel.refresh()
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Toggle(isOn: $djEnabled) { Label("DJ", systemImage: "waveform") }
            .toggleStyle(.button)
            .help("When on, playlists using the default play with Short announcements.")
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Setup", systemImage: "gearshape") { model.setupButtonTapped() }
        }
      }
    } detail: {
      Group {
        if model.selection == .catchup {
          PlaylistCatchupDetailView(model: catchupModel, playbackModel: playbackModel,
            connectivityModel: connectivityModel,
            keepModel: keepModel, notesModel: notesModel, defaultDJEnabled: djEnabled)
        } else if let playlist = selectedPlaylist {
          let weeklyPresentation = playlist.batch.kind == "new-music-weekly"
            ? WeeklyPlaylistPresentation(playlist: playlist,
              isFinished: reviewsModel.finishedEntries[playlist.id] != nil,
              progress: progressModel.results[playlist.id])
            : nil
          PlaylistDetailView(playlist: playlist,
            weeklyPresentation: weeklyPresentation,
            archiveStatus: model.archiveStatusText(for: playlist),
            hasUnreadableFiles: model.hasUnreadableFiles || notesModel.hasUnreadableFiles ||
              progressModel.hasUnreadableListeningLog || reviewsModel.hasUnreadableFiles,
            playbackModel: playbackModel, connectivityModel: connectivityModel,
            keepModel: keepModel, notesModel: notesModel,
            progressModel: progressModel, reviewsModel: reviewsModel, createModel: createModel,
            creationStatusText: model.creationStatusText(for: playlist), defaultDJEnabled: djEnabled) {
            await model.refresh()
            await notesModel.refresh()
            await progressModel.refresh(model.playlists, libraryPlaylists: model.libraryPlaylists)
            await reviewsModel.refresh()
          }
        } else if model.requiresFolderAccess {
          ContentUnavailableView {
            Label("Grant folder access in Setup", systemImage: "folder.badge.questionmark")
          } actions: {
            Button("Open Setup") { model.setupButtonTapped() }
              .buttonStyle(.borderedProminent)
          }
        } else if model.isLoading && model.playlists.isEmpty {
          ProgressView("Loading playlists…")
        } else if let message = model.emptyMessage {
          PlaylistShelfEmptyView(segment: model.selectedSegment, message: message)
        } else {
          ContentUnavailableView("Select a playlist", systemImage: "music.note.list")
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Toggle(isOn: $djEnabled) { Label("DJ", systemImage: "waveform") }
            .toggleStyle(.button)
            .help("When on, playlists using the default play with Short announcements.")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          if model.selection == .catchup {
            DJPreferenceMenu(model: djPreferenceModel, key: .catchup, defaultEnabled: djEnabled)
          } else if let selectedPlaylist {
            DJPreferenceMenu(model: djPreferenceModel, key: DJPreferenceKey(playlist: selectedPlaylist),
              defaultEnabled: djEnabled)
          }
          Button("Setup", systemImage: "gearshape") { model.setupButtonTapped() }
        }
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      NowPlayingBar(model: nowPlayingModel, notesModel: notesModel)
    }
    .sheet(item: $model.destination, onDismiss: {
      Task {
        await model.refresh()
        await catchupModel.refresh(currentWeeklyTrackKeys: model.weeklyTrackKeys)
        await progressModel.refresh(model.playlists, libraryPlaylists: model.libraryPlaylists)
        await reviewsModel.refresh()
        if let selectedPlaylist { await playbackModel.prepare(selectedPlaylist) }
      }
    }) { destination in
      switch destination {
      case .setup:
        MobileSetupView()
      }
    }
    .sheet(item: $keepModel.destination) { destination in
      switch destination {
      case .keep:
        KeepSheetView(model: keepModel)
      }
    }
    .sheet(item: $notesModel.destination) { destination in
      switch destination {
      case .note:
        PlaylistNoteSheet(model: notesModel)
      }
    }
    .task {
      model.loadCache()
      progressModel.loadCache()
      catchupModel.loadCache()
      await model.refresh()
      await catchupModel.refresh(currentWeeklyTrackKeys: model.weeklyTrackKeys)
      await notesModel.refresh()
      await progressModel.refresh(model.playlists, libraryPlaylists: model.libraryPlaylists)
      guard !didApplyInitialSelection else { return }
      didApplyInitialSelection = true
      if horizontalSizeClass == .regular, model.selection == nil {
        model.selectFirstPlaylistIfNeeded()
      }
    }
    .task { djPreferenceModel.load([.catchup]) }
    .onChange(of: model.playlists) { _, playlists in
      djPreferenceModel.load(playlists.map(DJPreferenceKey.init))
    }
    .onChange(of: model.selectedSegment) { _, _ in
      if horizontalSizeClass == .regular { model.selectFirstPlaylistIfNeeded() }
    }
    .onChange(of: model.displayedPlaylists.map(\.id)) { _, _ in
      if horizontalSizeClass == .regular { model.selectFirstPlaylistIfNeeded() }
    }
    .task { await playbackModel.observeCurrentEntry() }
    .task { await connectivityModel.observe() }
    .task { await catchupModel.observeCurrentEntry() }
    .task(id: nowPlayingModel.isAuthorized) { await nowPlayingModel.observe() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        nowPlayingModel.refreshAuthorization()
        Task { await catchupModel.noteCurrentEntry() }
      }
    }
    .onChange(of: notesModel.notes) { _, notes in progressModel.updateSavedNotes(notes) }
    .onChange(of: keepModel.keptPlaylistsBySong) { _, keeps in progressModel.updateSavedKeeps(keeps) }
    .task { await reviewsModel.refresh() }
    .onChange(of: model.selection) { _, selection in
      if selection == .catchup {
        Task {
          await playbackModel.prepareCatchup(catchupModel.displayedSongs,
            unplayedIDs: Set(catchupModel.unplayedSongs.map(\.id)))
        }
      }
    }
    .onChange(of: connectivityModel.isOnline) { wasOnline, isOnline in
      guard !wasOnline, isOnline else { return }
      Task {
        playbackModel.clearOfflinePlaybackError()
        if catchupModel.needsRefreshWhenOnline {
          await catchupModel.refresh(currentWeeklyTrackKeys: model.weeklyTrackKeys)
        }
        if model.selection == .catchup {
          await playbackModel.prepareCatchup(catchupModel.displayedSongs,
            unplayedIDs: Set(catchupModel.unplayedSongs.map(\.id)))
        }
      }
    }
    .onChange(of: [catchupModel.displayedSongs.map(\.id), catchupModel.unplayedSongs.map(\.id)]) { _, _ in
      if model.selection == .catchup {
        Task {
          await playbackModel.prepareCatchup(catchupModel.displayedSongs,
            unplayedIDs: Set(catchupModel.unplayedSongs.map(\.id)))
        }
      }
    }
    .overlay {
      if let databaseStartupError {
        ContentUnavailableView("Install the current Vinyl Fever build", systemImage: "exclamationmark.triangle",
          description: Text(databaseStartupError))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(.regularMaterial)
      }
    }
  }
}

private struct PlaylistCatchupDetailView: View {
  @Bindable var model: PlaylistCatchupModel
  let playbackModel: PlaylistPlaybackModel
  let connectivityModel: ConnectivityModel
  let keepModel: PlaylistKeepModel
  let notesModel: PlaylistTasteNotesModel
  let defaultDJEnabled: Bool

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 10) {
          Text("Playlist Catchup").font(.largeTitle.bold())
          Text("\(model.unplayedSongs.count) unheard songs from your tracked playlists")
            .foregroundStyle(.secondary)
          HStack(spacing: 12) {
            Button {
              Task {
                await playbackModel.prepareCatchup(model.displayedSongs,
                  unplayedIDs: Set(model.unplayedSongs.map(\.id)))
                await playbackModel.playAllCatchup(defaultDJEnabled: defaultDJEnabled)
              }
            } label: {
              if playbackModel.isPreparingPlayback { ProgressView().accessibilityLabel("Preparing playlist") }
              else { Label("Play All", systemImage: "play.fill") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.unplayedSongs.isEmpty || playbackModel.isPreparingPlayback)
            Menu {
              Button("All sources") { model.sourceFilter = nil }
              ForEach(model.sources, id: \.self) { source in
                Button(source) { model.sourceFilter = source }
              }
            } label: {
              HStack(spacing: 8) {
                Label(model.sourceFilter ?? "All sources", systemImage: "line.3.horizontal.decrease")
                Image(systemName: "chevron.down").font(.caption2)
              }
            }
            .buttonStyle(.bordered)
          }
          if !connectivityModel.isOnline {
            Label("Offline · showing what this iPhone saved", systemImage: "wifi.slash")
              .font(.callout).foregroundStyle(.secondary)
            // Offline refreshes set no error, so one here (authorization, folder access) is real.
            if let error = model.errorMessage {
              Text(error).font(.callout).foregroundStyle(.secondary)
            }
            if let error = playbackModel.errorMessage, error == PlaylistPlaybackModel.offlinePlaybackMessage {
              Text(error).font(.callout).foregroundStyle(.secondary)
            }
          } else if let error = model.errorMessage, error == playbackModel.errorMessage {
            Text(error).font(.callout).foregroundStyle(.red)
          } else {
            if let error = model.errorMessage {
              Text(error).font(.callout).foregroundStyle(.secondary)
            }
            if let error = playbackModel.errorMessage {
              Text(error).font(.callout).foregroundStyle(.red)
            }
          }
        }
        ForEach(Array(model.unplayedSongs.enumerated()), id: \.element.id) { index, song in
          PlaylistSongView(song: PlaylistShelfSong(catchup: song), playbackModel: playbackModel,
            keepModel: keepModel, notesModel: notesModel, progress: nil, weeklyPresentation: nil)
            .task { await playbackModel.resolveSongs(through: index) }
            .contextMenu {
              Button("Mark as Played", systemImage: "checkmark.circle") { model.markPlayed(song.id) }
              Button("Mark Played Through Here", systemImage: "checkmark.circle.fill") {
                model.markPlayedThrough(song.id)
              }
            }
        }
        if model.unplayedSongs.isEmpty && !model.playedSongs.isEmpty {
          ContentUnavailableView("You're caught up", systemImage: "checkmark.circle",
            description: Text("New songs from your tracked playlists will appear here."))
        }
        if !model.playedSongs.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            Text("Played on this iPhone (\(model.playedSongs.count))")
              .font(.title3.weight(.semibold))
              .accessibilityAddTraits(.isHeader)
            Text("These leave Catchup once your listening history catches up, usually within a day.")
              .font(.subheadline).foregroundStyle(.secondary)
            ForEach(Array(model.playedSongs.enumerated()), id: \.element.id) { index, song in
              PlaylistSongView(song: PlaylistShelfSong(catchup: song), playbackModel: playbackModel,
                keepModel: keepModel, notesModel: notesModel, progress: nil, weeklyPresentation: nil,
                isPlayed: true)
                .task { await playbackModel.resolveSongs(through: model.unplayedSongs.count + index) }
                .contextMenu {
                  Button("Mark as Unplayed", systemImage: "arrow.uturn.backward") {
                    model.markUnplayed(song.id)
                  }
                }
            }
          }
        }
        if model.isLoading && model.songs.isEmpty { ProgressView("Loading Playlist Catchup…") }
        if model.isAvailable && model.displayedSongs.isEmpty && !model.isLoading {
          ContentUnavailableView("You're caught up", systemImage: "checkmark.circle",
            description: Text("New songs from your tracked playlists will appear here."))
        }
      }
      .padding()
    }
    .refreshable { await model.refresh() }
    .task {
      await playbackModel.prepareCatchup(model.displayedSongs,
        unplayedIDs: Set(model.unplayedSongs.map(\.id)))
    }
  }
}

private struct PlaylistShelfEmptyView: View {
  let segment: PlaylistShelfSegment
  let message: String

  var body: some View {
    switch segment {
    case .archived:
      ContentUnavailableView("No archived playlists", systemImage: "archivebox", description: Text(message))
    case .active:
      ContentUnavailableView(message, systemImage: "music.note.list")
    }
  }
}

private struct PlaylistRow: View {
  let playlist: PlaylistShelfPlaylist
  let progress: PlaylistProgressResult?
  let isFinished: Bool
  let creationStatusText: String?
  @Bindable var djPreferenceModel: DJPreferenceModel
  let defaultDJEnabled: Bool

  private var title: String {
    guard let name = playlist.batch.playlist?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
      return "Staged playlist"
    }
    return name
  }

  var body: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline).lineLimit(2)
        if isFinished {
          Label("Done", systemImage: "checkmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Text("\(playlist.stagedDate) · \(playlist.songCount) songs · \(playlist.newSongCount) new\(creationStatusText.map { " · " + $0 } ?? "")")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
        if let progress { PlaylistProgressBar(counts: progress.counts) }
      }
      Spacer(minLength: 0)
      DJPreferenceStatus(preference: djPreferenceModel.preference(for: DJPreferenceKey(playlist: playlist)))
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

private struct DJPreferenceMenu: View {
  @Bindable var model: DJPreferenceModel
  let key: DJPreferenceKey
  let defaultEnabled: Bool

  private var preference: DJPreference { model.preference(for: key) }

  var body: some View {
    Menu {
      Picker("DJ", selection: Binding(
        get: { preference },
        set: { model.set($0, for: key) }
      )) {
        Text("Use default (\(defaultEnabled ? "Short" : "Off"))").tag(DJPreference.asDefault)
        Text("DJ off").tag(DJPreference.off)
        Text("Short").tag(DJPreference.short)
        if key != .catchup { Text("Long").tag(DJPreference.long) }
      }
      .pickerStyle(.inline)
    } label: {
      Label("DJ", systemImage: preference.route(defaultEnabled: defaultEnabled) == .vinylFever
        ? "waveform" : "waveform.slash")
    }
    .accessibilityLabel("DJ preference")
  }
}

private struct DJPreferenceStatus: View {
  let preference: DJPreference

  var body: some View {
    switch preference {
    case .asDefault: EmptyView()
    case .off: Image(systemName: "waveform.slash").accessibilityLabel("DJ off for this playlist")
    case .short: Image(systemName: "waveform").accessibilityLabel("DJ short for this playlist")
    case .long: Image(systemName: "waveform").accessibilityLabel("DJ long for this playlist")
    }
  }
}

private struct PlaylistProgressBar: View {
  let counts: PlaylistProgressCounts

  private var accessibilityText: String {
    "\(counts.heard) of \(counts.songCount) heard, \(counts.kept) kept, \(counts.withFeedback) with feedback"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      GeometryReader { geometry in
        let total = max(1, counts.songCount)
        let segmentWidth = max(0, geometry.size.width - 3)
        HStack(spacing: 1) {
          segment(counts.kept, color: .green, width: segmentWidth, total: total)
          segment(counts.passedWithFeedback, color: .red.opacity(0.55), width: segmentWidth, total: total)
          segment(counts.passedWithoutFeedback, color: .secondary.opacity(0.55), width: segmentWidth, total: total)
          segment(counts.notHeard, color: .secondary.opacity(0.12), width: segmentWidth, total: total)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 8)
        .clipShape(Capsule())
      }
      .frame(height: 8)
      Text("\(counts.heard) of \(counts.songCount) heard · \(counts.withFeedback) with feedback")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
  }

  private func segment(_ count: Int, color: Color, width: CGFloat, total: Int) -> some View {
    Rectangle().fill(color).frame(width: width * CGFloat(count) / CGFloat(total))
  }
}

private struct PlaylistSongProgressPill: View {
  let progress: PlaylistSongProgress

  var body: some View {
    Group {
      switch progress {
      case .kept(let names):
        Label("Kept · \(names.joined(separator: " and "))", systemImage: "checkmark")
          .foregroundStyle(.green)
          .padding(.horizontal, 9).padding(.vertical, 4)
          .background(.green.opacity(0.12), in: Capsule())
      case .passed:
        Text("Passed")
          .foregroundStyle(.red)
          .padding(.horizontal, 9).padding(.vertical, 4)
          .background(.red.opacity(0.1), in: Capsule())
      case .notHeard:
        Text("Not heard yet")
          .foregroundStyle(.secondary)
          .padding(.horizontal, 9).padding(.vertical, 4)
          .overlay(Capsule().stroke(.secondary.opacity(0.35), lineWidth: 1))
      }
    }
    .font(.caption.weight(.medium))
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}

private struct PlaylistDetailView: View {
  @State private var confirmsDoneListening = false
  let playlist: PlaylistShelfPlaylist
  let weeklyPresentation: WeeklyPlaylistPresentation?
  let archiveStatus: String?
  let hasUnreadableFiles: Bool
  let playbackModel: PlaylistPlaybackModel
  let connectivityModel: ConnectivityModel
  let keepModel: PlaylistKeepModel
  let notesModel: PlaylistTasteNotesModel
  let progressModel: PlaylistProgressModel
  let reviewsModel: PlaylistReviewsModel
  @Bindable var createModel: PlaylistCreateModel
  let creationStatusText: String?
  let defaultDJEnabled: Bool
  let refresh: () async -> Void

  private var isNotInMusicYet: Bool { creationStatusText != nil }

  private var title: String {
    guard let name = playlist.batch.playlist?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
      return "Staged playlist"
    }
    return name
  }

  private var isWeekly: Bool { weeklyPresentation != nil }

  @ViewBuilder
  private var playAllButton: some View {
    if isNotInMusicYet {
      playAllAction.buttonStyle(.bordered)
    } else {
      playAllAction.buttonStyle(.borderedProminent)
    }
  }

  private var playAllAction: some View {
    Button {
      guard let first = playlist.songs.first else { return }
      Task { await playbackModel.play(first.id, defaultDJEnabled: defaultDJEnabled) }
    } label: {
      if playbackModel.isPreparingPlayback {
        ProgressView().accessibilityLabel("Preparing playlist")
      } else {
        Label("Play All", systemImage: "play.fill")
      }
    }
    .disabled(playbackModel.isPreparingPlayback)
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 24) {
        if hasUnreadableFiles {
          Label("Some recommendations are still downloading from iCloud. Pull to refresh.", systemImage: "icloud.and.arrow.down")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        VStack(alignment: .leading, spacing: 10) {
          if let artwork = playbackModel.matchedPlaylist?.artwork {
            ArtworkImage(artwork, width: 180)
              .clipShape(.rect(cornerRadius: 8))
              .accessibilityLabel("\(title) artwork")
          }
          Text(title).font(.largeTitle.bold())
          if let description = playlist.batch.description,
            !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(description)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Text("\(playlist.stagedDate) · \(playlist.songCount) songs · \(playlist.newSongCount) new to you")
            .foregroundStyle(.secondary)
          if let creationStatusText { Text(creationStatusText).font(.callout).foregroundStyle(.secondary) }
          if let archiveStatus {
            Text(archiveStatus)
              .font(.callout)
              .foregroundStyle(.secondary)
          }
          if let progress = progressModel.results[playlist.id] {
            PlaylistProgressBar(counts: progress.counts)
              .padding(.top, 2)
          }
          if let summary = weeklyPresentation?.summary {
            Text(summary)
              .font(.callout)
              .foregroundStyle(.secondary)
          }
          if let review = reviewsModel.reviews[playlist.id] {
            VStack(alignment: .leading, spacing: 6) {
              Text("Chat review · \(review.at.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption)
                .foregroundStyle(.secondary)
              Text(review.text ?? "")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          if !isWeekly, reviewsModel.waitingEntries[playlist.id] != nil {
            VStack(alignment: .leading, spacing: 8) {
              Text("Done · waiting for the chat’s review")
                .font(.callout)
                .foregroundStyle(.secondary)
              Button("Not done", systemImage: "arrow.uturn.backward") {
                Task { await reviewsModel.reopen(playlist) }
              }
              .buttonStyle(.bordered)
              .disabled(reviewsModel.isSaving)
            }
          } else if !isWeekly, reviewsModel.finishedEntries[playlist.id] != nil, reviewsModel.reviews[playlist.id] != nil {
            Button("Not done", systemImage: "arrow.uturn.backward") {
              Task { await reviewsModel.reopen(playlist) }
            }
            .buttonStyle(.bordered)
            .disabled(reviewsModel.isSaving)
          }
          if !isWeekly && (reviewsModel.finishedEntries[playlist.id] != nil || reviewsModel.reviews[playlist.id] != nil) {
            VStack(alignment: .leading, spacing: 10) {
              Text("Your reaction").font(.headline)
              ForEach(notesModel.notes(forPlaylist: title), id: \.playlistReactionID) { note in
                Text(note.note)
                  .font(.body)
                  .fontDesign(.serif)
                  .italic()
                  .fixedSize(horizontal: false, vertical: true)
                  .padding(.leading, 12)
                  .overlay(alignment: .leading) {
                    Rectangle().fill(.secondary.opacity(0.45)).frame(width: 2)
                  }
              }
              Button("Your reaction", systemImage: "quote.bubble") {
                notesModel.playlistNoteButtonTapped(title)
              }
              .buttonStyle(.bordered)
              .disabled(notesModel.isSaving)
            }
          }
          if let error = reviewsModel.errorMessage {
            Text(error).font(.callout).foregroundStyle(.red)
          }
          if let request = playlist.batch.request, !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch PlaylistRequestHeader.forBatch(playlist.batch) {
            case .jonWords:
              VStack(alignment: .leading, spacing: 6) {
                Text("You asked").font(.headline)
                JonWordsView(text: request)
              }
              .padding(.top, 8)
            case .unattributed:
              VStack(alignment: .leading, spacing: 6) {
                Text("Request").font(.headline)
                Text(request).fixedSize(horizontal: false, vertical: true)
              }
              .padding(.top, 8)
            }
          }
          if let noReasons = PlaylistShelf.noReasonsText(for: playlist) {
            Text(noReasons).foregroundStyle(.secondary).padding(.top, 4)
          }
          if !playbackModel.isAuthorized {
            Label("Allow Apple Music access in Setup", systemImage: "music.note")
              .font(.callout)
              .foregroundStyle(.secondary)
          } else {
            if isNotInMusicYet {
              Button {
                Task { await createModel.createButtonTapped(playlist) }
              } label: {
                if createModel.isResolving {
                  Label("Finding songs…", systemImage: "hourglass")
                } else {
                  Label("Create in Music", systemImage: "plus")
                }
              }
              .buttonStyle(.borderedProminent)
              .disabled(createModel.isResolving || createModel.isCreating)
            }
            playAllButton
          }
          if let gateMessage = createModel.gate(for: playlist.id) {
            Text(gateMessage).font(.callout).foregroundStyle(.secondary)
          }
          if let outcome = createModel.outcome(for: playlist.id) {
            if let message = outcome.message { Text(message).font(.callout).foregroundStyle(.secondary) }
            if let recordError = outcome.recordError { Text(recordError).font(.callout).foregroundStyle(.red) }
            if let error = outcome.error { Text(error).font(.callout).foregroundStyle(.red) }
            if !outcome.skipped.isEmpty {
              VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(outcome.skipped.enumerated()), id: \.offset) { _, skipped in
                  Text("\(skipped.title) · \(skipped.artist) · \(skipped.reason)")
                    .font(.callout).foregroundStyle(.secondary)
                }
              }
            }
          }
          if reviewsModel.finishedEntries[playlist.id] == nil {
            Button("Done listening", systemImage: "checkmark.circle") {
              confirmsDoneListening = true
            }
            .buttonStyle(.bordered)
            .disabled(reviewsModel.isSaving)
          }
          if let errorMessage = playbackModel.errorMessage {
            Text(errorMessage).font(.callout)
              .foregroundStyle(connectivityModel.isOnline ? .red : .secondary)
          }
        }

        ForEach(Array(playlist.songs.enumerated()), id: \.element.id) { index, song in
          VStack(spacing: 18) {
            if let heading = song.sectionHeading {
              Text(heading)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            }
            PlaylistSongView(song: song, playbackModel: playbackModel, keepModel: keepModel,
              notesModel: notesModel, progress: progressModel.results[playlist.id]?.songs[song.id],
              weeklyPresentation: weeklyPresentation)
            if song.id != playlist.songs.last?.id { Divider() }
          }
          .task {
            await playbackModel.resolveSongs(through: index + PlaylistPlaybackModel.resolveAheadCount)
          }
        }
      }
      .padding()
      .frame(maxWidth: 760, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .refreshable {
      await refresh()
      createModel.clearMessages(for: playlist.id)
    }
    .sheet(item: $createModel.destination, onDismiss: {
      Task {
        await refresh()
        await playbackModel.refreshMatchedPlaylist(playlist)
      }
    }) { _ in
      PlaylistCreateSheet(model: createModel)
    }
    .alert("Done listening?", isPresented: $confirmsDoneListening) {
      Button("Cancel", role: .cancel) {}
      Button("Done listening") { Task { await reviewsModel.finish(playlist, progress: progressModel.results[playlist.id]) } }
    } message: {
      Text(isWeekly ? "This finishes the week and reveals the chat’s picks." : "This tells the chat your playlist is ready for review.")
    }
    .task(id: playlist.id) {
      await playbackModel.prepare(playlist)
      await notesModel.refresh()
      await playbackModel.resolveSongs(through: PlaylistPlaybackModel.resolveAheadCount)
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
  }
}

private extension TasteNote {
  var playlistReactionID: String { id ?? "\(notedAt.timeIntervalSince1970)|\(note)" }
}

private struct NowPlayingBar: View {
  @Bindable var model: NowPlayingModel
  let notesModel: PlaylistTasteNotesModel
  @Namespace private var artworkTransition
  @State private var lyricsModel = LyricsModel()

  var body: some View {
    if model.isAuthorized, let item = model.item {
      HStack(spacing: 12) {
        Button { model.openPlayer() } label: {
          HStack(spacing: 12) {
            artwork(item, size: 40)
              .matchedTransitionSource(id: "player-artwork", in: artworkTransition)
            VStack(alignment: .leading, spacing: 2) {
              Text(item.song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
              Text(item.song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open player for \(item.song.title) by \(item.song.artist)")

        if let errorMessage = model.errorMessage {
          Text(errorMessage).font(.callout).foregroundStyle(.red).lineLimit(2)
        } else {
          transportButton("Previous", systemImage: "backward.fill") { await model.previous() }
          transportButton(item.isPlaying ? "Pause" : "Play",
            systemImage: item.isPlaying ? "pause.fill" : "play.fill") { await model.togglePlayback() }
          transportButton("Next", systemImage: "forward.fill") { await model.next() }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .padding(.horizontal, 8)
      .glassEffect(in: .rect(cornerRadius: 16))
      .accessibilityElement(children: .contain)
      .fullScreenCover(item: $model.destination) { destination in
        switch destination {
        case .player:
          FullScreenPlayerView(model: model, notesModel: notesModel, lyricsModel: lyricsModel,
            artworkTransition: artworkTransition)
            .navigationTransition(.zoom(sourceID: "player-artwork", in: artworkTransition))
        }
      }
    } else if model.isAuthorized, let errorMessage = model.errorMessage {
      Text(errorMessage)
        .font(.callout)
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .padding(.horizontal, 8)
        .glassEffect(in: .rect(cornerRadius: 16))
    }
  }

  @ViewBuilder
  private func artwork(_ item: NowPlayingItem, size: CGFloat) -> some View {
    if let artwork = item.artwork {
      ArtworkImage(artwork, width: size).scaledToFill()
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: 6)).accessibilityHidden(true)
    } else {
      Image(systemName: "music.note").font(.title3).foregroundStyle(.secondary)
        .frame(width: size, height: size).background(.quaternary, in: .rect(cornerRadius: 6))
    }
  }

  private func transportButton(_ label: String, systemImage: String, action: @escaping () async -> Void) -> some View {
    Button {
      Task { await action() }
    } label: {
      Image(systemName: systemImage)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

private struct FullScreenPlayerView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.openURL) private var openURL
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: NowPlayingModel
  @Bindable var notesModel: PlaylistTasteNotesModel
  @Bindable var lyricsModel: LyricsModel
  let artworkTransition: Namespace.ID
  @State private var scrubberValue: TimeInterval = 0
  @State private var isScrubbing = false
  @State private var whyText: String?
  @State private var isAutoScrollPaused = false
  @State private var resumeAutoScrollTask: Task<Void, Never>?

  private var item: NowPlayingItem? { model.item }
  private var isRegular: Bool { horizontalSizeClass == .regular }
  private var lyricsTaskID: String { item?.catalogID ?? "\(item?.song.title ?? "")|\(item?.song.artist ?? "")" }
  private var backgroundColor: Color { item?.artwork?.backgroundColor.map(Color.init(cgColor:)) ?? .black }

  var body: some View {
    Group {
      if let item {
        GeometryReader { geometry in
          VStack(spacing: 0) {
            HStack {
              Button { close() } label: {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold))
                  .frame(width: 44, height: 44).contentShape(Rectangle())
              }
              .accessibilityLabel("Close player")
              Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)

            if isRegular {
              HStack(spacing: 36) {
                artworkImage(item, size: min(geometry.size.height * 0.62, geometry.size.width * 0.42))
                VStack(spacing: 18) {
                  if model.playerPanel != nil {
                    playerPanel(item).frame(maxWidth: .infinity, maxHeight: .infinity)
                  }
                  playerControls(item)
                }
                .frame(maxWidth: 450, maxHeight: .infinity)
              }
              .padding(.horizontal, 44)
              .frame(maxHeight: .infinity)
            } else {
              VStack(spacing: 22) {
                artworkOrLyrics(item, size: min(geometry.size.width - 48, geometry.size.height * 0.40))
                titleRow(item)
                scrubber
                transport
                VolumeSlider().frame(height: 32)
                bottomControls
              }
              .padding(.horizontal, 24)
              .frame(maxHeight: .infinity)
            }
          }
          .foregroundStyle(.white)
          .background(LinearGradient(colors: [backgroundColor, backgroundColor.opacity(0.68), .black],
            startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        }
        .task(id: model.isPlayerOpen) { if model.isPlayerOpen { await model.pollPlaybackTime() } }
        .task(id: model.playerPanel == .lyrics ? lyricsTaskID : nil) {
          guard model.playerPanel == .lyrics else { return }
          await lyricsModel.load(for: item)
        }
        .onChange(of: model.elapsedTime) { _, time in if !isScrubbing { scrubberValue = time } }
        .onAppear { scrubberValue = model.elapsedTime }
        .onChange(of: model.item == nil) { _, gone in if gone { close() } }
        .sheet(item: $notesModel.destination) { destination in
          switch destination { case .note: PlaylistNoteSheet(model: notesModel) }
        }
        .alert("Why this song?", isPresented: Binding(get: { whyText != nil }, set: { if !$0 { whyText = nil } })) {
          Button("OK", role: .cancel) { whyText = nil }
        } message: { Text(whyText ?? "") }
      }
    }
    .preferredColorScheme(.dark)
  }

  @ViewBuilder
  private func artworkOrLyrics(_ item: NowPlayingItem, size: CGFloat) -> some View {
    if model.playerPanel != nil {
      playerPanel(item).frame(width: size, height: size)
    } else {
      artworkImage(item, size: size)
    }
  }

  @ViewBuilder
  private func playerPanel(_ item: NowPlayingItem) -> some View {
    if model.playerPanel == .upNext && model.playbackRoute == .music {
      upNextContent(item)
    } else {
      lyricsContent(item)
    }
  }

  @ViewBuilder
  private func artworkImage(_ item: NowPlayingItem, size: CGFloat) -> some View {
    Group {
      if let artwork = item.artwork {
        ArtworkImage(artwork, width: size).scaledToFit()
      } else {
        Image(systemName: "music.note").resizable().scaledToFit().padding(size * 0.3)
          .foregroundStyle(.white.opacity(0.65)).background(.white.opacity(0.08))
      }
    }
    .frame(width: size, height: size)
    .clipShape(.rect(cornerRadius: 14))
    .scaleEffect(item.isPlaying ? 1 : 0.85)
    .animation(.easeInOut(duration: 0.35), value: item.isPlaying)
  }

  @ViewBuilder
  private func playerControls(_ item: NowPlayingItem) -> some View {
    VStack(spacing: 22) {
      titleRow(item)
      scrubber
      transport
      VolumeSlider().frame(height: 32)
      bottomControls
    }
    .frame(maxWidth: 420)
  }

  private func titleRow(_ item: NowPlayingItem) -> some View {
    HStack(spacing: 14) {
      if model.playerPanel != nil {
        Group {
          if let artwork = item.artwork {
            ArtworkImage(artwork, width: 42).frame(width: 42, height: 42)
          } else {
            Image(systemName: "music.note").frame(width: 42, height: 42)
              .background(.white.opacity(0.12), in: .rect(cornerRadius: 5))
          }
        }.clipShape(.rect(cornerRadius: 5)).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(item.song.title).font(.title3.weight(.semibold)).lineLimit(1)
        Text(item.song.artist).font(.subheadline).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button { notesModel.nowPlayingNoteButtonTapped(item.song) } label: {
        Image(systemName: "square.and.pencil").font(.title3).frame(width: 44, height: 44)
      }.accessibilityLabel("Note on this song")
      Button { whyText = whyThisSongText(for: item.song) } label: {
        Image(systemName: "questionmark.bubble").font(.title3).frame(width: 44, height: 44)
      }.accessibilityLabel("Why this song?")
    }
  }

  @ViewBuilder
  private var scrubber: some View {
    if let duration = model.scrubberDuration {
      VStack(spacing: 2) {
        Slider(value: $scrubberValue, in: 0...duration, onEditingChanged: { editing in
          isScrubbing = editing
          if !editing { model.seek(to: scrubberValue) }
        })
        HStack {
          Text(timeString(scrubberValue))
          Spacer()
          Text("−\(timeString(max(0, duration - scrubberValue)))")
        }.font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
      }
    }
  }

  private var transport: some View {
    VStack(spacing: 8) {
      HStack(spacing: 38) {
      Button { Task { await model.previous() } } label: { Image(systemName: "backward.fill").font(.title2) }
        .accessibilityLabel("Previous")
      Button { Task { await model.togglePlayback() } } label: {
        Image(systemName: item?.isPlaying == true ? "pause.fill" : "play.fill").font(.system(size: 32))
          .frame(width: 72, height: 72).background(.white.opacity(0.16), in: Circle())
      }.accessibilityLabel(item?.isPlaying == true ? "Pause" : "Play")
      Button { Task { await model.next() } } label: { Image(systemName: "forward.fill").font(.title2) }
        .accessibilityLabel("Next")
      }.frame(maxWidth: .infinity)
      if let error = model.errorMessage {
        Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
      }
    }
  }

  private var bottomControls: some View {
    HStack {
      Button { toggleLyrics() } label: {
        Image(systemName: model.playerPanel == .lyrics ? "quote.bubble.fill" : "quote.bubble")
          .frame(width: 48, height: 44)
      }.accessibilityLabel(model.playerPanel == .lyrics ? "Hide lyrics" : "Lyrics")
      Spacer()
      AirPlayPicker().frame(width: 54, height: 44)
      Spacer()
      if model.playbackRoute == .vinylFever {
        Button { model.toggleShuffle() } label: {
          Image(systemName: "shuffle")
            .foregroundStyle(.white.opacity(model.shuffleMode == .on ? 1 : 0.6))
            .frame(width: 44, height: 44)
        }.accessibilityLabel(model.shuffleMode == .on ? "Turn Shuffle off" : "Turn Shuffle on")
      }
      if model.playbackRoute == .music {
        Button { toggleUpNext() } label: {
        Image(systemName: "list.bullet")
          .frame(width: 44, height: 44)
          .background(model.playerPanel == .upNext ? .white.opacity(0.16) : .clear, in: Circle())
          .frame(width: 48, height: 44)
        }.accessibilityLabel(model.playerPanel == .upNext ? "Hide Up Next" : "Up Next")
      }
    }
  }

  private func upNextContent(_ item: NowPlayingItem) -> some View {
    VStack(spacing: 14) {
      HStack {
        Button { model.toggleShuffle() } label: {
          Image(systemName: "shuffle")
            .foregroundStyle(.white.opacity(model.shuffleMode == .on ? 1 : 0.6))
            .frame(width: 44, height: 44)
            .background(model.shuffleMode == .on ? .white.opacity(0.16) : .clear, in: Circle())
        }
        .accessibilityLabel(model.shuffleMode == .on ? "Turn Shuffle off" : "Turn Shuffle on")
        Spacer()
        Text("Up Next").font(.headline)
        Spacer()
        Button { model.cycleRepeat() } label: {
          Image(systemName: model.repeatMode == .one ? "repeat.1" : "repeat")
            .foregroundStyle(.white.opacity(model.repeatMode == .off ? 0.6 : 1))
            .frame(width: 44, height: 44)
            .background(model.repeatMode == .off ? .clear : .white.opacity(0.16), in: Circle())
        }
        .accessibilityLabel("Repeat \(model.repeatMode.accessibilityName)")
      }
      VStack(spacing: 12) {
        Text("Music doesn’t share its queue with other apps. Open Music to see Up Next.")
          .multilineTextAlignment(.center)
          .foregroundStyle(.white.opacity(0.72))
        Button("Open in Music") { openMusic(for: item) }
          .buttonStyle(.bordered)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .padding(.horizontal, 4)
  }

  @ViewBuilder
  private func lyricsContent(_ item: NowPlayingItem) -> some View {
    switch lyricsModel.state {
    case .idle, .loading:
      if lyricsModel.isLoadingVisible { ProgressView().tint(.white) }
      else { Color.clear }
    case let .synced(lines):
      let currentIndex = lyricsModel.currentIndex(at: model.elapsedTime)
      ScrollViewReader { proxy in
        VStack(spacing: 10) {
          ScrollView {
            LazyVStack(spacing: 24) {
              ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Button {
                  model.seek(to: line.time)
                } label: {
                  Text(line.text.isEmpty ? "♪" : line.text)
                    .font(.title2.bold()).multilineTextAlignment(.leading)
                    .foregroundStyle(index == currentIndex
                      ? Color.white : Color.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).id(index)
              }
            }.padding(.vertical, 32)
          }
          .onScrollPhaseChange { _, phase in
            if phase == .interacting {
              isAutoScrollPaused = true
              resumeAutoScrollTask?.cancel()
            } else if phase == .idle, isAutoScrollPaused {
              resumeAutoScrollTask?.cancel()
              resumeAutoScrollTask = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                isAutoScrollPaused = false
              }
            }
          }
          Text("Lyrics from LRCLIB").font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .onChange(of: currentIndex) { _, index in
          guard !isAutoScrollPaused, let index else { return }
          withAnimation(.easeInOut) { proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.33)) }
        }
      }
    case let .plain(text):
      VStack(spacing: 10) {
        ScrollView { Text(text).font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading) }
        Text("These lyrics aren’t time-synced.").font(.caption).foregroundStyle(.white.opacity(0.6))
        Text("Lyrics from LRCLIB").font(.caption).foregroundStyle(.white.opacity(0.6))
      }
    case .instrumental:
      Text("Instrumental").font(.title2.bold())
    case .notFound:
      lyricsFallback("No lyrics found for this song.", item: item)
    case .failed:
      lyricsFallback("Lyrics couldn’t load.", item: item, retry: true)
    }
  }

  private func lyricsFallback(_ message: String, item: NowPlayingItem, retry: Bool = false) -> some View {
    VStack(spacing: 14) {
      Text(message).multilineTextAlignment(.center)
      if retry {
        Button("Try Again") { Task { await lyricsModel.retry(for: item) } }.buttonStyle(.bordered)
      }
      Button("Open in Music") { openMusic(for: item) }.buttonStyle(.bordered)
    }
  }

  private func toggleLyrics() {
    model.togglePlayerPanel(.lyrics)
  }

  private func toggleUpNext() {
    model.togglePlayerPanel(.upNext)
  }

  private func openMusic(for item: NowPlayingItem) {
    if let url = item.catalogURL {
      openURL(url)
    } else if let id = item.catalogID, let url = URL(string: "https://music.apple.com/song/\(id)") {
      openURL(url)
    } else if let url = URL(string: "music://") {
      openURL(url)
    }
  }

  private func whyThisSongText(for song: FeedbackSong) -> String {
    do { return try WhyThisSongPreview.read(song: song) }
    catch ProbeBookmarkError.folderNotSelected, ProbeBookmarkError.accessRefused {
      return "Open Vinyl Fever to grant folder access."
    } catch { return "Recommendations could not be read: \(error.localizedDescription)" }
  }

  private func close() { model.closePlayer(); dismiss() }
  private func timeString(_ time: TimeInterval) -> String {
    let seconds = max(0, Int(time.rounded()))
    return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
  }
}

private struct AirPlayPicker: UIViewRepresentable {
  func makeUIView(context: Context) -> AVRoutePickerView {
    let view = AVRoutePickerView()
    view.prioritizesVideoDevices = false
    view.tintColor = .white
    view.activeTintColor = .white
    return view
  }
  func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private struct VolumeSlider: UIViewRepresentable {
  func makeUIView(context: Context) -> MPVolumeView {
    let view = MPVolumeView()
    view.showsRouteButton = false
    view.tintColor = .white
    return view
  }
  func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

private extension MusicRepeatMode {
  var accessibilityName: String {
    switch self {
    case .off: "off"
    case .all: "all"
    case .one: "one"
    }
  }
}

private struct PlaylistSongView: View {
  @AppStorage("djEnabled") private var djEnabled = false
  let song: PlaylistShelfSong
  let playbackModel: PlaylistPlaybackModel
  let keepModel: PlaylistKeepModel
  let notesModel: PlaylistTasteNotesModel
  let progress: PlaylistSongProgress?
  let weeklyPresentation: WeeklyPlaylistPresentation?
  var isPlayed = false

  @ViewBuilder
  private var songActionContent: some View {
    if !playbackModel.isAuthorized {
      EmptyView()
    } else if playbackModel.notFoundSongIDs.contains(song.id) {
      Text("Not in Apple Music").font(.caption).foregroundStyle(.secondary)
    } else if playbackModel.resolvingSongIDs.contains(song.id) {
      ProgressView().accessibilityLabel("Finding \(song.title)")
    } else if let resolved = playbackModel.resolvedSongs[song.id] {
      Button("Play", systemImage: "play.fill") {
        Task { await playbackModel.play(song.id, defaultDJEnabled: djEnabled) }
      }
      .accessibilityLabel("Play \(song.title) by \(song.artist)")

      let isKept = !(keepModel.keptPlaylistsBySong[song.id]?.isEmpty ?? true) || isKept(progress)
      Button(isKept ? "Kept" : "Keep", systemImage: isKept ? "checkmark" : "bookmark") {
        Task { await keepModel.keepButtonTapped(for: song, resolvedSong: resolved) }
      }
      .tint(isKept ? .green : .accentColor)
      .accessibilityLabel("Keep \(song.title) by \(song.artist)")
    }

    let savedNotes = notesModel.notes(for: song)
    let hasNotes = !savedNotes.isEmpty
    let noteCount = savedNotes.count
    let noteLabel = hasNotes
      ? "Add a note on \(song.title) by \(song.artist), \(noteCount) \(noteCount == 1 ? "note" : "notes") saved"
      : "Note on \(song.title) by \(song.artist)"
    Button(hasNotes ? "Noted" : "Note", systemImage: hasNotes ? "text.bubble.fill" : "pencil") {
      notesModel.noteButtonTapped(for: song, resolvedSong: playbackModel.resolvedSongs[song.id])
    }
    .accessibilityLabel(noteLabel)
  }

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      if let resolved = playbackModel.resolvedSongs[song.id], let artwork = resolved.artwork {
        ArtworkImage(artwork, width: 68)
          .clipShape(.rect(cornerRadius: 6))
          .accessibilityHidden(true)
      } else {
        Image(systemName: "music.note")
          .font(.title2)
          .foregroundStyle(.secondary)
          .frame(width: 68, height: 68)
          .background(.quaternary, in: .rect(cornerRadius: 6))
      }
      VStack(alignment: .leading, spacing: 9) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(song.title).font(.title3.weight(.semibold))
            .foregroundStyle(isPlayed ? Color.secondary : Color.primary)
          if playbackModel.nowPlayingSongID == song.id {
            Image(systemName: "waveform").foregroundStyle(.tint).accessibilityLabel("Now playing")
          }
          Spacer()
        }
        Text(song.artist).foregroundStyle(.secondary)
        if weeklyPresentation?.showsCalledIt(for: song.id) == true {
          Label("Called it", systemImage: "checkmark.seal.fill")
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        if weeklyPresentation != nil, let note = song.note {
          Text(note).font(.body).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let tag = song.tag {
          Text(tag)
            .font(.caption.weight(.medium))
            .foregroundStyle(.indigo)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(.indigo.opacity(0.12), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
        }
        if !song.details.isEmpty {
          Text(song.details.joined(separator: " · "))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let progress { PlaylistSongProgressPill(progress: progress) }
        if song.album != nil || song.year != nil {
          Text([song.album, song.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) { songActionContent }
          HStack(spacing: 8) { songActionContent }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .padding(.top, 4)

        if !song.familiarity.isEmpty { Text(song.familiarity).font(.subheadline.weight(.medium)) }
        if let paragraph = song.paragraph {
          Text(paragraph).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Array(notesModel.notes(for: song).enumerated()), id: \.offset) { _, note in
          VStack(alignment: .leading, spacing: 3) {
            Text(note.notedAt.formatted(date: .abbreviated, time: .omitted))
              .font(.caption).foregroundStyle(.secondary)
            JonWordsView(text: note.note)
          }
          .padding(.top, 3)
        }
        if !song.like.isEmpty {
          VStack(alignment: .leading, spacing: 5) {
            Text("Sounds like").font(.subheadline.weight(.semibold))
            ForEach(Array(song.like.enumerated()), id: \.offset) { _, like in
              Button {
                Task { await playbackModel.playLike(like, afterCurrent: true) }
              } label: {
                Label("\(like.title) · \(like.artist)", systemImage: "play.fill")
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
              }
              .buttonStyle(.plain)
              .contextMenu {
                Button("Play Next", systemImage: "text.insert") {
                  Task { await playbackModel.playLike(like, afterCurrent: false) }
                }
              }
            }
          }
          .padding(.top, 4)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .opacity(isPlayed ? 0.72 : 1)
  }

  private func isKept(_ progress: PlaylistSongProgress?) -> Bool {
    if case .kept? = progress { return true }
    return false
  }
}

private struct JonWordsView: View {
  let text: String

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Rectangle()
        .fill(.secondary)
        .frame(width: 2)
      Text(text)
        .font(.body)
        .fontDesign(.serif)
        .italic()
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

private struct PlaylistNoteSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: PlaylistTasteNotesModel

  var body: some View {
    NavigationStack {
      Form {
        if let playlist = model.currentPlaylist {
          Section { Text(playlist).font(.headline) }
        } else if let song = model.currentSong {
          Section {
            Text(song.title).font(.headline)
            Text(song.artist).foregroundStyle(.secondary)
          }
        }
        Section("Note") {
          TextField("Write or dictate a note", text: $model.draft, axis: .vertical)
            .lineLimit(5...12)
            .accessibilityLabel("Note")
        }
        if let errorMessage = model.errorMessage {
          Section { Text(errorMessage).foregroundStyle(.red) }
        }
      }
      .navigationTitle(model.currentPlaylist == nil ? "Note on song" : "Your reaction")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { model.cancel(); dismiss() }.disabled(model.isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { Task { await model.save() } }.disabled(model.isSaving)
        }
      }
      .onChange(of: model.destination == nil) { _, dismissed in
        if dismissed { dismiss() }
      }
    }
  }
}

private struct KeepSheetView: View {
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: PlaylistKeepModel

  var body: some View {
    NavigationStack {
      Form {
        if let request = model.currentRequest {
          Section {
            LabeledContent("Artist", value: request.artist)
          }
        }
        if model.rolesReadFallback {
          Section { Text(PlaylistKeepOptions.rolesReadFallback).foregroundStyle(.secondary) }
        }
        Section("Keep in") {
          if model.isLoading {
            ProgressView("Loading playlists…")
          } else {
            ForEach(model.playlists) { playlist in
              Toggle(isOn: Binding(
                get: { playlist.isChecked },
                set: { model.toggle(playlist.id, isChecked: $0) }
              )) {
                VStack(alignment: .leading, spacing: 3) {
                  Text(playlist.name)
                  if playlist.isAlreadyThere {
                    Text("Already there").font(.caption).foregroundStyle(.secondary)
                  }
                }
              }
              .disabled(playlist.isDisabled || model.isSaving)
            }
          }
        }
        Section {
          Text("To take a song back out, use Music.").font(.footnote).foregroundStyle(.secondary)
        }
        if !model.savedPlaylistNames.isEmpty {
          Section { Text("Kept in \(model.savedPlaylistNames.joined(separator: " and "))") }
        }
        if let errorMessage = model.errorMessage {
          Section { Text(errorMessage).foregroundStyle(.red) }
        }
      }
      .navigationTitle(model.currentRequest?.title ?? "Keep song")
      .interactiveDismissDisabled(model.isSaving)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { model.cancel(); dismiss() }
            .disabled(model.isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { Task { await model.save() } }
            .disabled(model.isLoading || model.isSaving || model.playlists.isEmpty)
        }
      }
      .onChange(of: model.destination == nil) { _, dismissed in
        if dismissed { dismiss() }
      }
    }
  }
}

private struct MobileSetupView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var authorizationStatus = MusicAuthorization.currentStatus
  @State private var folderName: String?
  @State private var errorMessage: String?
  @State private var isImportingFolder = false
  @State private var lastNote = FeedbackLastNote.load()
  @State private var feedbackCheck: String?
  @State private var whyCheck: String?
  @State private var whyPreviewChoices: [FeedbackSong] = []
  @State private var isPickingWhyPreview = false
  @State private var djProbeModel = DJProbeModel()
  @AppStorage("djVoiceIdentifier") private var djVoiceIdentifier = ""
  @AppStorage("djVoiceRate") private var djVoiceRate = 0.5

  var body: some View {
    NavigationStack {
      Form {
        Section("iCloud Drive") {
          Button("Grant folder access…") { isImportingFolder = true }
          if let folderName { LabeledContent("Folder", value: folderName) }
        }
        Section("Apple Music") {
          LabeledContent("Authorization", value: String(describing: authorizationStatus))
          Button("Request Music access") {
            Task { authorizationStatus = await MusicAuthorization.request() }
          }
        }
        Section("DJ voice") {
          Picker("Voice", selection: $djVoiceIdentifier) {
            Text("Automatic").tag("")
            ForEach(djProbeModel.voiceOptions) { voice in Text(voice.label).tag(voice.id) }
          }
          Button("Use my Personal Voice") { Task { await djProbeModel.usePersonalVoice() } }
          LabeledContent("Rate", value: djVoiceRate.formatted(.number.precision(.fractionLength(2))))
          Slider(value: $djVoiceRate, in: 0.4...0.6, step: 0.01) { Text("Rate") }
          Button("Preview") {
            let voice = DJVoiceSelection.resolve(
              preferredID: djVoiceIdentifier.isEmpty ? nil : djVoiceIdentifier,
              voices: djProbeModel.voiceOptions
            )
            djProbeModel.previewVoice(identifier: voice?.id, rate: Float(djVoiceRate))
          }
          Text("More voices: Settings → Accessibility → Read & Speak → Voices → English")
            .font(.footnote).foregroundStyle(.secondary)
        }
        Section("Music Feedback") {
          if let lastNote {
            let song = [lastNote.title, lastNote.artist].compactMap { $0 }.joined(separator: " by ")
            LabeledContent("Last note", value: song.isEmpty ? "Time only" : song)
            LabeledContent("Saved", value: lastNote.notedAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Source", value: lastNote.source)
          } else {
            Text("No note saved on this device yet.").foregroundStyle(.secondary)
          }
          Button("Test song identification") {
            Task { await testSongIdentification() }
          }
          if let feedbackCheck { Text(feedbackCheck).foregroundStyle(.secondary) }
        }
        Section("Why This Song") {
          Button("Test Why This Song") {
            Task { await testWhyThisSong() }
          }
          if let whyCheck { Text(whyCheck).foregroundStyle(.secondary) }
        }
        Section("DJ probe") {
          Button("Open DJ probe") { djProbeModel.open() }
        }
        if let errorMessage {
          Section { Text(errorMessage).foregroundStyle(.red) }
        }
      }
      .navigationTitle("Setup")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
        }
      }
      .onAppear {
        lastNote = FeedbackLastNote.load()
        djProbeModel.refreshVoices()
      }
      .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
        djProbeModel.refreshVoices()
      }
      .fileImporter(isPresented: $isImportingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
        do {
          let folder = try result.get().first ?? { throw ProbeBookmarkError.folderNotSelected }()
          try ProbeBookmarkStore.save(folder)
          folderName = folder.lastPathComponent
          errorMessage = nil
        } catch {
          errorMessage = error.localizedDescription
        }
      }
      .confirmationDialog("Which song?", isPresented: $isPickingWhyPreview) {
        ForEach(Array(whyPreviewChoices.enumerated()), id: \.offset) { _, song in
          Button("\(song.title) by \(song.artist)") { Task { await previewWhyThisSong(for: song) } }
        }
        Button("None of these", role: .cancel) { whyCheck = "No song picked. Nothing was saved." }
      }
      .sheet(item: $djProbeModel.destination) { destination in
        switch destination {
        case .probe: DJProbeView(model: djProbeModel)
        }
      }
    }
  }

  @MainActor
  private func testSongIdentification() async {
    let player = SystemMusicPlayer.shared
    let entry = player.queue.currentEntry
    let song: Song?
    if case let .song(value)? = entry?.item { song = value } else { song = nil }
    let current = entry.map {
      FeedbackSong(title: $0.title, artist: song?.artistName ?? "", album: song?.albumTitle, catalogID: song?.id.rawValue)
    }
    var recent: [FeedbackSong] = []
    do {
      var request = MusicRecentlyPlayedRequest<Song>()
      request.limit = 5
      recent = try await request.response().items.map {
        FeedbackSong(title: $0.title, artist: $0.artistName, catalogID: $0.id.rawValue)
      }
    } catch {
      whyCheck = "Recently played could not be read: \(error.localizedDescription)"
      return
    }
    let result = MusicFeedback.identify(
      entry: current,
      playbackStatus: String(describing: player.state.playbackStatus),
      recentlyPlayed: recent
    )
    if result.isTrusted, let current {
      feedbackCheck = "Trusted: \(current.title) by \(current.artist). Nothing was saved."
    } else {
      feedbackCheck = "Needs a song choice (\(result.staleReason?.rawValue ?? "unknown")). Nothing was saved."
    }
  }

  @MainActor
  private func testWhyThisSong() async {
    let player = SystemMusicPlayer.shared
    let entry = player.queue.currentEntry
    let currentSong: Song?
    if case let .song(song)? = entry?.item { currentSong = song } else { currentSong = nil }
    let current = entry.map {
      FeedbackSong(title: $0.title, artist: currentSong?.artistName ?? "", album: currentSong?.albumTitle,
        catalogID: currentSong?.id.rawValue)
    }
    var recent: [FeedbackSong] = []
    do {
      var request = MusicRecentlyPlayedRequest<Song>()
      request.limit = 5
      recent = try await request.response().items.map {
        FeedbackSong(title: $0.title, artist: $0.artistName, catalogID: $0.id.rawValue)
      }
    } catch {}
    let identification = MusicFeedback.identify(
      entry: current, playbackStatus: String(describing: player.state.playbackStatus), recentlyPlayed: recent
    )
    guard identification.isTrusted, let current else {
      whyPreviewChoices = identification.choices
      isPickingWhyPreview = true
      return
    }
    await previewWhyThisSong(for: current)
  }

  @MainActor
  private func previewWhyThisSong(for song: FeedbackSong) async {
    do {
      let text = try WhyThisSongPreview.read(song: song)
      whyCheck = "\(text) Nothing was saved."
    } catch ProbeBookmarkError.folderNotSelected, ProbeBookmarkError.accessRefused {
      whyCheck = "Open Vinyl Fever to grant folder access."
    } catch {
      whyCheck = "Recommendations could not be read: \(error.localizedDescription)"
    }
  }
}

private struct DJProbeView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Bindable var model: DJProbeModel
  @AppStorage("djVoiceIdentifier") private var savedVoiceIdentifier = ""
  @AppStorage("djVoiceRate") private var savedVoiceRate = 0.5

  var body: some View {
    NavigationStack {
      Form {
        Section("Run") {
          Picker("Player", selection: $model.arm) {
            Text("Music plays").tag(DJProbeArm.music)
            Text("Vinyl Fever plays").tag(DJProbeArm.vinylFever)
          }
          .disabled(model.state == .running)
          Picker("Style", selection: $model.style) {
            Text("Over the intro").tag(DJProbeStyle.overIntro)
            Text("Pause, then play").tag(DJProbeStyle.pauseThenPlay)
          }
          .disabled(model.state == .running)
          if model.arm == .vinylFever {
            Text("Vinyl Fever plays can't lower its own music; the voice plays over it.")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          Toggle("Keep awake with silence", isOn: $model.keepAwake)
            .disabled(model.state == .running || model.arm == .vinylFever)
          HStack {
            Button("Start") { Task { await model.start() } }.disabled(model.state == .running)
            Button("Stop", role: .destructive) { model.stop() }.disabled(model.state == .stopped)
          }
        }
        Section("Voice") {
          Picker("Voice", selection: Binding(
            get: {
              return DJVoiceSelection.resolve(preferredID: savedVoiceIdentifier.isEmpty ? nil : savedVoiceIdentifier,
                voices: model.voiceOptions)?.id ?? ""
            },
            set: { value in
              savedVoiceIdentifier = value
              model.configureVoice(identifier: value.isEmpty ? nil : value, rate: Float(savedVoiceRate))
            }
          )) {
            ForEach([DJVoiceQuality.premium, .enhanced, .defaultVoice], id: \.self) { quality in
              let voices = model.voiceOptions.filter { $0.quality == quality }
              if !voices.isEmpty {
                Section(quality == .defaultVoice ? "Default" : quality.rawValue.capitalized) {
                  ForEach(voices) { voice in Text(voice.label).tag(voice.id) }
                }
              }
            }
            let personalVoices = model.voiceOptions.filter { $0.quality == .personal }
            if !personalVoices.isEmpty {
              Section("Personal Voice") {
                ForEach(personalVoices) { voice in Text(voice.label).tag(voice.id) }
              }
            }
          }
          Text("More voices: Settings → Accessibility → Read & Speak → Voices → English")
            .font(.footnote).foregroundStyle(.secondary)
          Button("Use my Personal Voice") { Task { await model.usePersonalVoice() } }
          LabeledContent("Rate", value: savedVoiceRate.formatted(.number.precision(.fractionLength(2))))
          Slider(value: $savedVoiceRate, in: 0.4...0.6, step: 0.01) { Text("Rate") }
            .onChange(of: savedVoiceRate) { _, value in
              model.configureVoice(identifier: savedVoiceIdentifier.isEmpty ? nil : savedVoiceIdentifier, rate: Float(value))
            }
          Button("Preview") {
            let voice = DJVoiceSelection.resolve(preferredID: savedVoiceIdentifier.isEmpty ? nil : savedVoiceIdentifier,
              voices: model.voiceOptions)
            model.previewVoice(identifier: voice?.id, rate: Float(savedVoiceRate))
          }
        }
        Section("Status") {
          LabeledContent("State", value: model.state == .running ? "Running" : "Stopped")
          LabeledContent("Player", value: model.arm == .music ? "Music plays" : "Vinyl Fever plays")
          LabeledContent("Style", value: model.style == .overIntro ? "Over the intro" : "Pause, then play")
          LabeledContent("Keep awake", value: model.keepAwake ? "On" : "Off")
          LabeledContent("Last event", value: model.lastEvent ?? "None")
          if let date = model.lastEventTime { LabeledContent("Event time", value: date.formatted(date: .omitted, time: .standard)) }
          LabeledContent("Songs", value: "\(model.songCount)")
          LabeledContent("Announcements", value: "\(model.announcementCount)")
          LabeledContent("Heartbeats", value: "\(model.heartbeatCount)")
          if let error = model.lastError { Text(error).foregroundStyle(.red) }
          if let voice = model.voice { LabeledContent("Voice", value: voice) }
        }
      }
      .navigationTitle("DJ probe")
      .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { model.close(); dismiss() } } }
      .onChange(of: scenePhase) { _, phase in
        model.appState = switch phase { case .active: "active"; case .inactive: "inactive"; case .background: "background"; @unknown default: "inactive" }
        if phase == .active { model.refreshVoices() }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in model.refreshVoices() }
      .task { model.configureVoice(identifier: savedVoiceIdentifier.isEmpty ? nil : savedVoiceIdentifier, rate: Float(savedVoiceRate)) }
      .onDisappear { model.stop() }
    }
  }
}

private enum WhyThisSongPreview {
  static func read(song: FeedbackSong) throws -> String {
    try ProbeBookmarkStore.withFolder { folder in
      let read = RecommendationLedgerFolderReader.read(folder: folder)
      let answer = WhyThisSong.answer(
        for: song, ledger: read.ledger, unreadableFileCount: read.unreadableFileCount
      )
      return WhyThisSong.spokenText(
        for: song, answer: answer, now: .now, calendar: .current, timeZone: .current
      )
    }
  }
}
