import AppIntents
import Dependencies
import Foundation
import MusicKit
import OSLog
import SQLiteData
import VinylFeverNotes

struct PlayCatchupIntent: AppIntent {
  static let title: LocalizedStringResource = "Play Catchup"
  static let description = IntentDescription("Play the unheard songs from your tracked playlists.")
  static var supportedModes: IntentModes { .background }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    if let databaseError = MobileDatabase.prepareDefaultDependencies() {
      return .result(dialog: IntentDialog(stringLiteral: databaseError))
    }
    return .result(dialog: IntentDialog(stringLiteral: await PlayCatchupRunner().run()))
  }
}

struct PlayCatchupRunner: Sendable {
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever.mobile",
    category: "playback")
  @Dependency(\.playlistMusicClient) private var musicClient
  @Dependency(\.networkPathClient) private var network
  @Dependency(\.defaultDatabase) private var database
  private var loadCache: (@Sendable () throws -> [PlaylistCatchupSong])?

  init(loadCache: (@Sendable () throws -> [PlaylistCatchupSong])? = nil) {
    self.loadCache = loadCache
  }

  func run() async -> String {
    guard await musicClient.isAuthorized() else {
      return "Allow Apple Music in Vinyl Fever first."
    }
    guard network.isOnline() else {
      return "You're offline, so Catchup can't play right now."
    }
    do {
      let cached: [PlaylistCatchupSong]
      cached = try loadCache?() ?? ShelfCache.loadCatchup(from: database)
      guard !cached.isEmpty else { return "Open Vinyl Fever once to build Catchup." }
      let playedIDs = try ShelfCache.loadCatchupPlayedIDs(from: database)
      let unplayed = cached.filter { !playedIDs.contains($0.id) }
      guard !unplayed.isEmpty else { return "You're caught up on Catchup." }
      let playable = try await Self.resolvePlayableSongs(unplayed, using: musicClient)
      guard !playable.isEmpty else {
        return "None of these songs are playable in Apple Music."
      }
      let preference = (try? DJPreferenceStore.preference(for: .catchup, in: database)) ?? .asDefault
      let route = preference.route(defaultEnabled: UserDefaults.standard.bool(forKey: "djEnabled"))
      if route == .vinylFever {
        let song = playable[0]
        let script = preference.length(defaultEnabled: UserDefaults.standard.bool(forKey: "djEnabled")).map { length in
          DJScript(length: length, lines: playable.map {
            DJScriptLine(title: $0.title, artist: $0.artistName, commentary: nil)
          })
        }
        try await musicClient.playSongs(playable, song, route, script)
        do {
          try ShelfCache.replaceCatchupRun(playable.map {
            CatchupRunSong(id: $0.id.rawValue, title: $0.title, artist: $0.artistName)
          }, to: database)
        } catch {
          Self.logger.error("Couldn't save Catchup run: \(error.localizedDescription, privacy: .public)")
        }
        return "Playing Catchup with the DJ, starting with \(song.title)."
      }
      switch await CatchupPlayer(client: musicClient).start(playable) {
      case let .started(song, _, remaining):
        do {
          try ShelfCache.replaceCatchupRun(([song] + remaining).map {
            CatchupRunSong(id: $0.id.rawValue, title: $0.title, artist: $0.artistName)
          }, to: database)
        } catch {
          Self.logger.error("Couldn't save Catchup run: \(error.localizedDescription, privacy: .public)")
        }
        _ = await CatchupPlayer(client: musicClient).fill(remaining)
        return "Playing Catchup, starting with \(song.title)."
      case let .failed(message):
        return message
      }
    } catch {
      return network.isOnline() ? error.localizedDescription : "You're offline, so Catchup can't play right now."
    }
  }

  static func resolvePlayableSongs(_ cached: [PlaylistCatchupSong], using client: PlaylistMusicClient) async throws -> [MusicKit.Song] {
    let ids = PlaylistCatchup.queueIDs(cached.map(\.id), startingAt: nil, limit: 100)
    let resolved = try await client.catalogSongsByIDs(ids)
    let songsByID = Dictionary(resolved.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
    return ids.compactMap { id in
      guard let song = songsByID[id], song.playParameters != nil else { return nil }
      return song
    }
  }
}
