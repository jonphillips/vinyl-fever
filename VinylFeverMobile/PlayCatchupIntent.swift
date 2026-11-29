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

struct PlayCatchupRunner {
  @Dependency(\.playlistMusicClient) private var musicClient
  @Dependency(\.defaultDatabase) private var database
  private var loadCache: (() throws -> [PlaylistCatchupSong])?

  init(loadCache: (() throws -> [PlaylistCatchupSong])? = nil) {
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
      guard let first = playable.first else {
        return "None of these songs are playable in Apple Music."
      }
      try await musicClient.playSongs(playable, first)
      return "Playing Catchup: \(playable.count) songs."
    } catch {
      return error.localizedDescription
    }
  }
}
