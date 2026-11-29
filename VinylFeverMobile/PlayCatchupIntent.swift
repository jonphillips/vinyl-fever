import AppIntents
import Dependencies
import MusicKit
import SQLiteData
import VinylFeverNotes

struct PlayCatchupIntent: AppIntent {
  static let title: LocalizedStringResource = "Play Catchup"
  static let description = IntentDescription("Play the unheard songs from your tracked playlists.")
  static var supportedModes: IntentModes { .background }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    MobileDatabase.prepareDefaultDependencies()
    return .result(dialog: IntentDialog(stringLiteral: await PlayCatchupRunner().run()))
  }
}

struct PlayCatchupRunner: Sendable {
  @Dependency(\.playlistMusicClient) private var musicClient
  @Dependency(\.defaultDatabase) private var database
  private var loadCache: (@Sendable () throws -> [PlaylistCatchupSong])?

  init(loadCache: (@Sendable () throws -> [PlaylistCatchupSong])? = nil) {
    self.loadCache = loadCache
  }

  func run() async -> String {
    guard await musicClient.isAuthorized() else {
      return "Allow Apple Music in Vinyl Fever first."
    }
    do {
      let cached: [PlaylistCatchupSong]
      if let loadCache {
        cached = try loadCache()
      } else {
        cached = try ShelfCache.loadCatchup(from: database)
      }
      guard !cached.isEmpty else { return "Open Vinyl Fever once to build Catchup." }
      let ids = PlaylistCatchup.queueIDs(cached.map(\.id), startingAt: nil, limit: 100)
      let resolved = try await musicClient.catalogSongsByIDs(ids)
      let songsByID: [String: MusicKit.Song] = Dictionary(
        resolved.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first }
      )
      let playable = ids.compactMap { id -> MusicKit.Song? in
        guard let song = songsByID[id], song.playParameters != nil else { return nil }
        return song
      }
      guard !playable.isEmpty else {
        return "None of these songs are playable in Apple Music."
      }
      switch await CatchupPlayer(client: musicClient).start(playable) {
      case let .started(song, _, remaining):
        await CatchupPlayer(client: musicClient).fill(remaining)
        return "Playing Catchup, starting with \(song.title)."
      case let .failed(message):
        return message
      }
    } catch {
      return error.localizedDescription
    }
  }
}
