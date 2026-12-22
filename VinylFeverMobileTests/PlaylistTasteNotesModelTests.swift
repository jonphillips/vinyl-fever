import Dependencies
import Foundation
import Testing
import VinylFeverNotes
@testable import VinylFeverMobile

struct PlaylistTasteNotesModelTests {
  @Test @MainActor
  func songNotesIncludeFeedbackAndSessionNotesButExcludePlaylistReactions() async {
    let songNote = TasteNote(notedAt: Date(timeIntervalSince1970: 10), note: "From Siri",
      source: "picked", title: "Song", artist: "Artist")
    let reaction = TasteNote(notedAt: Date(timeIntervalSince1970: 11), note: "Playlist reaction",
      source: "playlist", playlist: "Power Pop")
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.playlistTasteNotesClient.read = {
        let data = try [songNote, reaction].reduce(into: Data()) { data, note in
          data.append(try TasteNotesCodec.encode(note))
        }
        return PlaylistTasteNotesFolderRead(result: TasteNotesCodec.readFiles([data]),
          unreadableFileCount: 0, totalFileCount: 1)
      }
      dependencies.playlistTasteNotesClient.deviceName = { "Test iPhone" }
      dependencies.playlistTasteNotesClient.save = { _, _ in }
    }) { PlaylistTasteNotesModel() }
    await model.refresh()

    #expect(model.notes(for: playlistSong()).map(\.note) == ["From Siri"])
    #expect(model.notes(for: PlaylistShelfSong(
      id: "other", title: "Other", artist: "Artist", album: nil, year: nil, familiarity: "",
      why: nil, like: []
    )).isEmpty)

    model.noteButtonTapped(for: playlistSong(), resolvedSong: nil)
    model.draft = "Saved just now"
    await model.save()
    #expect(model.notes(for: playlistSong()).map(\.note).contains("Saved just now"))
    #expect(model.notes(for: playlistSong()).count == 2)
  }

  @Test @MainActor
  func savesPlaylistReactionWithPlaylistContextAndDisplaysItSeparately() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let tasteFolder = root.appendingPathComponent("Taste Intelligence", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let seededNotes = [
      TasteNote(notedAt: Date(timeIntervalSince1970: 100), note: "Chat song note", source: "chat",
        title: "Song", artist: "Artist", playlist: "Power Pop"),
      TasteNote(notedAt: Date(timeIntervalSince1970: 101), note: "Chat question", source: "chat",
        playlist: "Power Pop", kind: "question"),
    ]
    let seededData = try seededNotes.reduce(into: Data()) { data, note in
      data.append(try TasteNotesCodec.encode(note))
    }
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      dependencies.playlistTasteNotesClient.read = {
        PlaylistTasteNotesFolderRead(result: TasteNotesCodec.readFiles([seededData]),
          unreadableFileCount: 0, totalFileCount: 1)
      }
      dependencies.playlistTasteNotesClient.deviceName = { "Test iPhone" }
      dependencies.playlistTasteNotesClient.save = { note, device in
        try TasteNotesCodec.appendFeedbackNote(note, device: device, folder: tasteFolder)
      }
    }) { PlaylistTasteNotesModel() }
    await model.refresh()
    #expect(model.notes.count == 2)
    #expect(model.notes(forPlaylist: "Power Pop").isEmpty)
    model.playlistNoteButtonTapped("Power Pop")
    model.draft = "The whole sequence feels bright."

    await model.save()

    let file = tasteFolder.appendingPathComponent("notes-feedback-Test_iPhone.jsonl")
    let note = try #require(TasteNotesCodec.readFiles([Data(contentsOf: file)]).notes.first)
    #expect(note.title == nil)
    #expect(note.playlist == "Power Pop")
    #expect(note.about?.playlists == ["Power Pop"])
    #expect(note.source == "playlist")
    #expect(model.notes(forPlaylist: "Power Pop").map(\.note) == ["The whole sequence feels bright."])
    #expect(model.notes(for: playlistSong()).map(\.note) == ["Chat song note"])
  }

  @Test @MainActor
  func savesOneCoordinatedLineAndShowsItUnderTheSong() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let tasteFolder = root.appendingPathComponent("Taste Intelligence", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let saveCount = SaveCounter()
    let model = withDependencies({ dependencies in
      dependencies.networkPathClient.isOnline = { false }
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000.123456)
      dependencies.playlistTasteNotesClient.deviceName = { "Test iPhone" }
      dependencies.playlistTasteNotesClient.save = { note, device in
        await saveCount.increment()
        try TasteNotesCodec.appendFeedbackNote(note, device: device, folder: tasteFolder)
      }
    }) { PlaylistTasteNotesModel() }

    let song = playlistSong()
    model.noteButtonTapped(for: song, resolvedSong: nil)
    model.draft = "  The chorus opens up.  "
    await model.save()

    #expect(await saveCount.value == 1)
    let file = tasteFolder.appendingPathComponent("notes-feedback-Test_iPhone.jsonl")
    let loaded = TasteNotesCodec.readFiles([try Data(contentsOf: file)])
    #expect(loaded.notes.count == 1)
    #expect(loaded.notes.first?.source == "playlist")
    #expect(loaded.notes.first?.note == "  The chorus opens up.  ")
    #expect(model.notes(for: song).map(\.note) == ["  The chorus opens up.  "])
    #expect(model.destination == nil)
  }

  @Test @MainActor
  func nowPlayingNoteUsesNowPlayingSourceAndCatalogID() async throws {
    let saved = TasteNoteCapture()
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 100)
      dependencies.playlistTasteNotesClient.deviceName = { "Test iPhone" }
      dependencies.playlistTasteNotesClient.save = { note, _ in await saved.store(note) }
    }) { PlaylistTasteNotesModel() }
    model.nowPlayingNoteButtonTapped(FeedbackSong(title: "Song", artist: "Artist", catalogID: "123"))
    model.draft = "A live note."
    await model.save()
    #expect(await saved.value?.source == "now-playing")
    #expect(await saved.value?.catalogID == "123")
  }

  @Test @MainActor
  func emptyAndCancelTextWriteNothing() async {
    let saveCount = SaveCounter()
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 100)
      dependencies.playlistTasteNotesClient.deviceName = { "Test" }
      dependencies.playlistTasteNotesClient.save = { _, _ in await saveCount.increment() }
    }) { PlaylistTasteNotesModel() }
    let song = playlistSong()

    model.noteButtonTapped(for: song, resolvedSong: nil)
    await model.save()
    model.noteButtonTapped(for: song, resolvedSong: nil)
    model.draft = "Cancel, cancel!"
    await model.save()

    #expect(await saveCount.value == 0)
    #expect(model.notes.isEmpty)
    #expect(model.destination == nil)
  }

  @Test @MainActor
  func noBookmarkShowsFolderGrantMessageAndWritesNothing() async {
    let saveCount = SaveCounter()
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 100)
      dependencies.playlistTasteNotesClient.deviceName = { "Test" }
      dependencies.playlistTasteNotesClient.save = { _, _ in
        await saveCount.increment()
        throw ProbeBookmarkError.folderNotSelected
      }
    }) { PlaylistTasteNotesModel() }
    model.noteButtonTapped(for: playlistSong(), resolvedSong: nil)
    model.draft = "A real note."
    await model.save()

    #expect(await saveCount.value == 1)
    #expect(model.errorMessage == FeedbackNoteSaver.folderGrantMessage)
    #expect(model.destination == .note)
  }

  @Test @MainActor
  func noteSavedDuringInFlightRefreshStaysShown() async {
    let gate = TasteNotesReadGate()
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000.123456)
      dependencies.playlistTasteNotesClient.read = { await gate.read() }
      dependencies.playlistTasteNotesClient.deviceName = { "Test" }
      dependencies.playlistTasteNotesClient.save = { _, _ in }
    }) { PlaylistTasteNotesModel() }

    let refresh = Task { await model.refresh() }
    await gate.waitUntilReadStarts()
    let song = playlistSong()
    model.noteButtonTapped(for: song, resolvedSong: nil)
    model.draft = "Saved during refresh."
    await model.save()
    await gate.resume(with: emptyRead())
    await refresh.value

    #expect(model.notes(for: song).map(\.note) == ["Saved during refresh."])
  }

  @Test @MainActor
  func savedNoteIsNotDuplicatedByLaterRefresh() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = withDependencies({ dependencies in
      dependencies.date.now = Date(timeIntervalSince1970: 1_800_000_000.123456)
      dependencies.playlistTasteNotesClient.deviceName = { "Test iPhone" }
      dependencies.playlistTasteNotesClient.save = { note, device in
        try TasteNotesCodec.appendFeedbackNote(
          note, device: device, folder: root.appendingPathComponent("Taste Intelligence", isDirectory: true)
        )
      }
      dependencies.playlistTasteNotesClient.read = { PlaylistTasteNotesFolderReader.read(folder: root) }
    }) { PlaylistTasteNotesModel() }

    let song = playlistSong()
    model.noteButtonTapped(for: song, resolvedSong: nil)
    model.draft = "A note saved with fractional time."
    await model.save()
    await model.refresh()

    #expect(model.notes(for: song).count == 1)
    #expect(model.notes(for: song).first?.note == "A note saved with fractional time.")
  }

  @Test @MainActor
  func readsNotesFromMultipleFilesNewestFirst() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = root.appendingPathComponent("Taste Intelligence", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let older = TasteNote(notedAt: Date(timeIntervalSince1970: 1), note: "Older.", source: "picked", title: "Song", artist: "Artist")
    let newer = TasteNote(notedAt: Date(timeIntervalSince1970: 2), note: "Newer.", source: "shortcut", title: "Song", artist: "Artist")
    try TasteNotesCodec.encode(older).write(to: folder.appendingPathComponent("notes-feedback-phone.jsonl"))
    try TasteNotesCodec.encode(newer).write(to: folder.appendingPathComponent("notes-chat-mac.jsonl"))

    let read = PlaylistTasteNotesFolderReader.read(folder: root)
    #expect(read.totalFileCount == 2)
    #expect(read.unreadableFileCount == 0)
    #expect(PlaylistTasteNotes.matching(read.result.notes, title: "Song", artist: "Artist").map(\.note) == ["Newer.", "Older."])
  }

  private func playlistSong() -> PlaylistShelfSong {
    PlaylistShelfSong(id: "one", title: "Song", artist: "Artist", album: "Ledger Album", year: 2023,
      familiarity: "New", why: "A reason.", like: [])
  }

  private func emptyRead() -> PlaylistTasteNotesFolderRead {
    PlaylistTasteNotesFolderRead(
      result: TasteNotesCodec.readFiles([]), unreadableFileCount: 0, totalFileCount: 0
    )
  }
}

private actor SaveCounter {
  private(set) var value = 0
  func increment() { value += 1 }
}

private actor TasteNoteCapture {
  private(set) var value: TasteNote?
  func store(_ note: TasteNote) { value = note }
}

private actor TasteNotesReadGate {
  private var continuation: CheckedContinuation<PlaylistTasteNotesFolderRead, Never>?
  private var didStartRead = false
  private var startWaiters: [CheckedContinuation<Void, Never>] = []

  func read() async -> PlaylistTasteNotesFolderRead {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      didStartRead = true
      startWaiters.forEach { $0.resume() }
      startWaiters.removeAll()
    }
  }

  func waitUntilReadStarts() async {
    guard !didStartRead else { return }
    await withCheckedContinuation { startWaiters.append($0) }
  }

  func resume(with result: PlaylistTasteNotesFolderRead) {
    continuation?.resume(returning: result)
    continuation = nil
  }
}
