import Dependencies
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

  init() {
    MobileDatabase.prepareDefaultDependencies()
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
  }

  var body: some Scene {
    WindowGroup {
      PlaylistHomeView(model: shelfModel, playbackModel: playbackModel, nowPlayingModel: nowPlayingModel,
        keepModel: keepModel, notesModel: notesModel, progressModel: progressModel,
        reviewsModel: reviewsModel, createModel: createModel, catchupModel: catchupModel)
    }
  }
}

private struct PlaylistHomeView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.scenePhase) private var scenePhase
  @State private var didApplyInitialSelection = false
  @Bindable var model: PlaylistShelfModel
  let playbackModel: PlaylistPlaybackModel
  let nowPlayingModel: NowPlayingModel
  @Bindable var keepModel: PlaylistKeepModel
  @Bindable var notesModel: PlaylistTasteNotesModel
  @Bindable var progressModel: PlaylistProgressModel
  @Bindable var reviewsModel: PlaylistReviewsModel
  @Bindable var createModel: PlaylistCreateModel
  @Bindable var catchupModel: PlaylistCatchupModel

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
                creationStatusText: model.creationStatusText(for: weekly))
            }
            .tag(PlaylistShelfSelection.playlist(weekly.id))
          } header: {
            Text("New Music Weekly")
          }
        }

        Section {
          NavigationLink(value: PlaylistShelfSelection.catchup) {
            HStack {
              Label("Playlist Catchup", systemImage: "arrow.uturn.forward")
              Spacer()
              Text("\(catchupModel.songs.count)").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            }
          }
          .tag(PlaylistShelfSelection.catchup)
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
                creationStatusText: model.creationStatusText(for: playlist))
            }
            .tag(PlaylistShelfSelection.playlist(playlist.id))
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
        ToolbarItem(placement: .topBarTrailing) {
          Button("Setup", systemImage: "gearshape") { model.setupButtonTapped() }
        }
      }
    } detail: {
      Group {
        if model.selection == .catchup {
          PlaylistCatchupDetailView(model: catchupModel, playbackModel: playbackModel,
            keepModel: keepModel, notesModel: notesModel)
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
            playbackModel: playbackModel, keepModel: keepModel, notesModel: notesModel,
            progressModel: progressModel, reviewsModel: reviewsModel, createModel: createModel,
            creationStatusText: model.creationStatusText(for: playlist)) {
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
        ToolbarItem(placement: .topBarTrailing) {
          Button("Setup", systemImage: "gearshape") { model.setupButtonTapped() }
        }
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      NowPlayingBar(model: nowPlayingModel)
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
    .onChange(of: model.selectedSegment) { _, _ in
      if horizontalSizeClass == .regular { model.selectFirstPlaylistIfNeeded() }
    }
    .onChange(of: model.displayedPlaylists.map(\.id)) { _, _ in
      if horizontalSizeClass == .regular { model.selectFirstPlaylistIfNeeded() }
    }
    .task { await playbackModel.observeCurrentEntry() }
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
    .onChange(of: [catchupModel.displayedSongs.map(\.id), catchupModel.unplayedSongs.map(\.id)]) { _, _ in
      if model.selection == .catchup {
        Task {
          await playbackModel.prepareCatchup(catchupModel.displayedSongs,
            unplayedIDs: Set(catchupModel.unplayedSongs.map(\.id)))
        }
      }
    }
  }
}

private struct PlaylistCatchupDetailView: View {
  @Bindable var model: PlaylistCatchupModel
  let playbackModel: PlaylistPlaybackModel
  let keepModel: PlaylistKeepModel
  let notesModel: PlaylistTasteNotesModel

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
                await playbackModel.playAllCatchup()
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
          if let error = model.errorMessage {
            Text(error).font(.callout).foregroundStyle(.secondary)
          }
          if let error = playbackModel.errorMessage {
            Text(error).font(.callout).foregroundStyle(.red)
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

  private var title: String {
    guard let name = playlist.batch.playlist?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
      return "Staged playlist"
    }
    return name
  }

  var body: some View {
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
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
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
  let keepModel: PlaylistKeepModel
  let notesModel: PlaylistTasteNotesModel
  let progressModel: PlaylistProgressModel
  let reviewsModel: PlaylistReviewsModel
  @Bindable var createModel: PlaylistCreateModel
  let creationStatusText: String?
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
      Task { await playbackModel.play(first.id) }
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
            Text(errorMessage).font(.callout).foregroundStyle(.red)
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
  let model: NowPlayingModel

  var body: some View {
    if model.isAuthorized, let item = model.item {
      HStack(spacing: 12) {
        if let artwork = item.artwork {
          ArtworkImage(artwork, width: 40)
          .clipShape(.rect(cornerRadius: 6))
          .accessibilityHidden(true)
        } else {
          artworkPlaceholder
        }

        if let errorMessage = model.errorMessage {
          Text(errorMessage)
            .font(.callout)
            .foregroundStyle(.red)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          VStack(alignment: .leading, spacing: 2) {
            Text(item.song.title)
              .font(.subheadline.weight(.semibold))
              .lineLimit(1)
            Text(item.song.artist)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          transportButton("Previous", systemImage: "backward.fill") {
            await model.previous()
          }
          transportButton(item.isPlaying ? "Pause" : "Play",
            systemImage: item.isPlaying ? "pause.fill" : "play.fill") {
            await model.togglePlayback()
          }
          transportButton("Next", systemImage: "forward.fill") {
            await model.next()
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .padding(.horizontal, 8)
      .glassEffect(in: .rect(cornerRadius: 16))
      .accessibilityElement(children: .contain)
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

  private var artworkPlaceholder: some View {
    Image(systemName: "music.note")
      .font(.title3)
      .foregroundStyle(.secondary)
      .frame(width: 40, height: 40)
      .background(.quaternary, in: .rect(cornerRadius: 6))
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

private struct PlaylistSongView: View {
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
        Task { await playbackModel.play(song.id) }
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
      .onAppear { lastNote = FeedbackLastNote.load() }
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
      let text = try ProbeBookmarkStore.withFolder { folder in
        let read = RecommendationLedgerFolderReader.read(folder: folder)
        let answer = WhyThisSong.answer(
          for: song, ledger: read.ledger, unreadableFileCount: read.unreadableFileCount
        )
        return WhyThisSong.spokenText(
          for: song, answer: answer, now: .now, calendar: .current, timeZone: .current
        )
      }
      whyCheck = "\(text) Nothing was saved."
    } catch ProbeBookmarkError.folderNotSelected, ProbeBookmarkError.accessRefused {
      whyCheck = "Open Vinyl Fever to grant folder access."
    } catch {
      whyCheck = "Recommendations could not be read: \(error.localizedDescription)"
    }
  }
}
