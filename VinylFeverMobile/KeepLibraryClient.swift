import Dependencies
import DependenciesMacros
import Foundation
import MusicKit
import VinylFeverNotes

struct KeepLibraryPlaylist: Equatable, Sendable, Identifiable {
  var id: String
  var name: String
  var isJonsOwn: Bool = false
  var lastModifiedDate: Date? = nil

  /// The role Jon gave this playlist, matched by ID, or by name when the name is unique in the library.
  func role(in library: [KeepLibraryPlaylist], roles: PlaylistRoles?) -> PlaylistRole? {
    guard let roles else { return nil }
    if let match = roles.playlists.first(where: { $0.persistentID == id }) { return match.role }
    guard library.filter({ $0.name == name }).count == 1,
      let match = roles.playlists.first(where: { $0.name == name }) else { return nil }
    return match.role
  }
}

struct KeepLibraryTrack: Equatable, Sendable {
  var title: String
  var artist: String
}

struct KeepLibraryTracksReadError: Error {
  var playlistID: String
  var underlying: Error
}

enum KeptTrackRead: Equatable, Sendable {
  case reuseRecent
  case fresh
}

@DependencyClient
struct KeepLibraryClient {
  var isAuthorized: @MainActor @Sendable () -> Bool = { false }
  var readRoles: @Sendable () async throws -> PlaylistRoles?
  var libraryPlaylists: @Sendable () async throws -> [KeepLibraryPlaylist]
  var editablePlaylists: @Sendable () async throws -> [KeepLibraryPlaylist]
  var tracks: @Sendable (String) async throws -> [KeepLibraryTrack]
  var keptTrackKeys: @Sendable ([KeepLibraryPlaylist], KeptTrackRead) async throws -> [String: Set<String>]
  var append: @Sendable (String, PlaylistSongReference) async throws -> Void
}

extension KeepLibraryClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum KeepLibraryClientKey: DependencyKey {
  static let liveValue: KeepLibraryClient = {
    let trackCache = KeepLibraryTrackCache(now: { Date() }) { playlistID in
      try await Self.readTracks(playlistID)
    }
    return KeepLibraryClient(
    isAuthorized: { MusicAuthorization.currentStatus == .authorized },
    readRoles: {
      try await Task.detached { try PlaylistRolesFolderReader.read() }.value
    },
    libraryPlaylists: {
      var next: String? = "/v1/me/library/playlists"
      var playlists: [KeepLibraryPlaylist] = []
      while let page = next {
        let response = try await Self.getPage(path: page)
        playlists += response.data.map { playlist in
          KeepLibraryPlaylist(id: playlist.id, name: playlist.attributes.name,
            isJonsOwn: playlist.attributes.canEdit == true,
            lastModifiedDate: playlist.attributes.lastModifiedDate)
        }
        next = response.next
      }
      return playlists
    },
    editablePlaylists: {
      var next: String? = "/v1/me/library/playlists"
      var playlists: [KeepLibraryPlaylist] = []
      while let page = next {
        let response = try await Self.getPage(path: page)
        playlists += response.data.compactMap { playlist in
          guard playlist.attributes.canEdit == true else { return nil }
          return KeepLibraryPlaylist(id: playlist.id, name: playlist.attributes.name,
            isJonsOwn: true, lastModifiedDate: playlist.attributes.lastModifiedDate)
        }
        next = response.next
      }
      return playlists
    },
    tracks: { playlistID in try await Self.readTracks(playlistID) },
    keptTrackKeys: { playlists, read in try await trackCache.keptTrackKeys(playlists, read: read) },
    append: { playlistID, song in
      let body = try AppleMusicPlaylistRequestEncoder.appendBody(songs: [song])
      _ = try await Self.request(path: "/v1/me/library/playlists/\(playlistID)/tracks", method: "POST", body: body)
    }
    )
  }()

  private static func readTracks(_ playlistID: String) async throws -> [KeepLibraryTrack] {
    var next: String? = "/v1/me/library/playlists/\(playlistID)/tracks"
    var tracks: [KeepLibraryTrack] = []
    while let page = next {
      let response = try await getTrackPage(path: page)
      tracks += response.data.map { KeepLibraryTrack(title: $0.attributes.name, artist: $0.attributes.artistName) }
      for id in response.skipped {
        NSLog("Vinyl Fever skipped an unreadable track %@ in playlist %@", id, playlistID)
      }
      next = response.next
    }
    return tracks
  }

  private static func getPage(path: String) async throws -> KeepLibraryPages.PlaylistPage {
    guard let url = path.hasPrefix("https://") ? URL(string: path) : URL(string: "https://api.music.apple.com\(path)") else {
      throw KeepLibraryError(statusCode: 0, detail: "Apple Music returned an invalid pagination URL.")
    }
    let response = try await request(url: url, method: "GET", body: nil)
    do { return try KeepLibraryPages.decodePlaylists(response.data) }
    catch { throw KeepLibraryError(statusCode: response.urlResponse.statusCode,
      detail: "Apple Music returned an unreadable playlist response: \(error.localizedDescription)") }
  }

  private static func getTrackPage(path: String) async throws -> KeepLibraryPages.TrackPage {
    guard let url = path.hasPrefix("https://") ? URL(string: path) : URL(string: "https://api.music.apple.com\(path)") else {
      throw KeepLibraryError(statusCode: 0, detail: "Apple Music returned an invalid pagination URL.")
    }
    let response = try await request(url: url, method: "GET", body: nil)
    do { return try KeepLibraryPages.decodeTracks(response.data) }
    catch { throw KeepLibraryError(statusCode: response.urlResponse.statusCode,
      detail: "Apple Music returned an unreadable playlist tracks response: \(error.localizedDescription)") }
  }

  private static func request(path: String, method: String, body: Data) async throws -> MusicDataResponse {
    guard let url = URL(string: "https://api.music.apple.com\(path)") else {
      throw KeepLibraryError(statusCode: 0, detail: "The Apple Music API URL is invalid.")
    }
    return try await request(url: url, method: method, body: body)
  }

  private static func request(url: URL, method: String, body: Data?) async throws -> MusicDataResponse {
    var request = URLRequest(url: url)
    request.httpMethod = method
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    let response: MusicDataResponse
    do {
      response = try await MusicDataRequest(urlRequest: request).response()
    } catch let error as MusicDataRequest.Error {
      throw KeepLibraryError(statusCode: error.status, detail: error.detailText)
    }
    guard (200..<300).contains(response.urlResponse.statusCode) else {
      let detail = (try? JSONSerialization.jsonObject(with: response.data) as? [String: Any])
        .flatMap { ($0["errors"] as? [[String: Any]])?.first?["detail"] as? String }
        ?? String(data: response.data, encoding: .utf8)
        ?? "Apple Music did not provide an error detail."
      throw KeepLibraryError(statusCode: response.urlResponse.statusCode, detail: detail)
    }
    return response
  }
}

private enum PlaylistRolesFolderReader {
  // Match RecommendationLedgerFolderReader's established iCloud read deadline.
  private static let deadline: TimeInterval = 8

  private final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<PlaylistRoles?, Error>?

    func store(_ result: Result<PlaylistRoles?, Error>) {
      lock.lock(); self.result = result; lock.unlock()
    }

    func load() -> Result<PlaylistRoles?, Error>? {
      lock.lock(); defer { lock.unlock() }; return result
    }
  }

  static func read() throws -> PlaylistRoles? {
    let group = DispatchGroup()
    let result = ResultBox()
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      defer { group.leave() }
      do {
        let roles = try ProbeBookmarkStore.withFolder { folder -> PlaylistRoles? in
          let url = folder.appending(path: "Taste Intelligence/playlist-roles.json")
          try? FileManager.default.startDownloadingUbiquitousItem(at: url)
          let coordinator = NSFileCoordinator(filePresenter: nil)
          var coordinationError: NSError?
          var readError: Error?
          var data: Data?
          coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            do { data = try Data(contentsOf: coordinatedURL) } catch { readError = error }
          }
          if let coordinationError { throw coordinationError }
          if let readError { throw readError }
          guard let data else { return nil }
          return try PlaylistRolesCodec.decode(data)
        }
        result.store(.success(roles))
      } catch {
        result.store(.failure(error))
      }
    }

    let timeout = DispatchTimeInterval.milliseconds(Int(deadline * 1_000))
    guard group.wait(timeout: .now() + timeout) == .success else { throw RolesReadTimedOut() }
    return try result.load()?.get()
  }
}

private struct RolesReadTimedOut: LocalizedError {
  var errorDescription: String? { "Playlist roles did not finish loading before the deadline." }
}

enum KeepLibraryPages {
  struct TrackPage: Sendable {
    var data: [Track]
    var next: String?
    var skipped: [String]
  }

  struct Track: Decodable, Sendable {
    var id: String
    var attributes: Attributes
    struct Attributes: Decodable, Sendable { var name: String; var artistName: String }
  }

  struct Playlist: Decodable, Sendable {
    var id: String
    var attributes: Attributes
    struct Attributes: Decodable, Sendable {
      var name: String
      var canEdit: Bool?
      var lastModifiedDate: Date?

      enum CodingKeys: String, CodingKey { case name, canEdit, lastModifiedDate }

      init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        canEdit = try values.decodeIfPresent(Bool.self, forKey: .canEdit)
        if let value = try values.decodeIfPresent(String.self, forKey: .lastModifiedDate) {
          let formatter = ISO8601DateFormatter()
          formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
          lastModifiedDate = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        } else {
          lastModifiedDate = nil
        }
      }
    }
  }

  struct PlaylistPage: Sendable {
    var data: [Playlist]
    var next: String?
    var skipped: [String]
  }

  static func decodeTracks(_ data: Data) throws -> TrackPage {
    let parts = try pageParts(data)
    var tracks: [Track] = []
    var skipped: [String] = []
    for item in parts.items {
      do { tracks.append(try JSONDecoder().decode(Track.self, from: item.data)) }
      catch { if let id = item.id { skipped.append(id) } }
    }
    return TrackPage(data: tracks, next: parts.next, skipped: skipped)
  }

  static func decodePlaylists(_ data: Data) throws -> PlaylistPage {
    let parts = try pageParts(data)
    var playlists: [Playlist] = []
    var skipped: [String] = []
    for item in parts.items {
      do { playlists.append(try JSONDecoder().decode(Playlist.self, from: item.data)) }
      catch { if let id = item.id { skipped.append(id) } }
    }
    return PlaylistPage(data: playlists, next: parts.next, skipped: skipped)
  }

  private static func pageParts(_ data: Data) throws -> (items: [(data: Data, id: String?)], next: String?) {
    let root = try JSONSerialization.jsonObject(with: data)
    guard let object = root as? [String: Any], let rawItems = object["data"] as? [Any] else {
      throw DecodingError.keyNotFound(CodingKeys.data, .init(codingPath: [], debugDescription: "Missing data array."))
    }
    let next: String?
    if let rawNext = object["next"], !(rawNext is NSNull) {
      guard let value = rawNext as? String else {
        throw DecodingError.typeMismatch(String.self, .init(codingPath: [CodingKeys.next], debugDescription: "next must be a string."))
      }
      next = value
    } else { next = nil }
    let items = try rawItems.map { raw -> (data: Data, id: String?) in
      let itemData = try JSONSerialization.data(withJSONObject: raw, options: [.fragmentsAllowed])
      return (itemData, (raw as? [String: Any])?["id"] as? String)
    }
    return (items, next)
  }

  private enum CodingKeys: String, CodingKey { case data, next }
}

actor KeepLibraryTrackCache {
  // Date metadata can miss Mac-side additions, so cached playlist reads are trusted for at most 10 minutes.
  static let maxAge: TimeInterval = 10 * 60

  private struct Entry {
    var lastModifiedDate: Date?
    var readAt: Date
    var tracks: [KeepLibraryTrack]
  }

  private let now: @Sendable () -> Date
  private let readTracks: @Sendable (String) async throws -> [KeepLibraryTrack]
  private var entries: [String: Entry] = [:]

  init(now: @escaping @Sendable () -> Date, readTracks: @escaping @Sendable (String) async throws -> [KeepLibraryTrack]) {
    self.now = now
    self.readTracks = readTracks
  }

  func keptTrackKeys(_ playlists: [KeepLibraryPlaylist], read: KeptTrackRead = .reuseRecent) async throws -> [String: Set<String>] {
    let currentTime = now()
    let changed = playlists.filter { playlist in
      guard read == .reuseRecent,
        let modified = playlist.lastModifiedDate,
        let entry = entries[playlist.id], entry.lastModifiedDate == modified,
        currentTime.timeIntervalSince(entry.readAt) <= Self.maxAge else { return true }
      return false
    }
    let reader = readTracks
    let updates = try await withThrowingTaskGroup(of: (KeepLibraryPlaylist, [KeepLibraryTrack]).self) { group in
      var pending = changed.makeIterator()
      for _ in 0..<4 {
        guard let playlist = pending.next() else { break }
        group.addTask {
          do { return (playlist, try await reader(playlist.id)) }
          catch is CancellationError { throw CancellationError() }
          catch { throw KeepLibraryTracksReadError(playlistID: playlist.id, underlying: error) }
        }
      }
      var values: [(KeepLibraryPlaylist, [KeepLibraryTrack])] = []
      for try await value in group {
        values.append(value)
        if let playlist = pending.next() {
          group.addTask {
            do { return (playlist, try await reader(playlist.id)) }
            catch is CancellationError { throw CancellationError() }
            catch { throw KeepLibraryTracksReadError(playlistID: playlist.id, underlying: error) }
          }
        }
      }
      return values
    }
    for (playlist, tracks) in updates {
      entries[playlist.id] = Entry(lastModifiedDate: playlist.lastModifiedDate, readAt: now(), tracks: tracks)
    }

    var result: [String: Set<String>] = [:]
    for playlist in playlists {
      guard playlist.isJonsOwn,
        let tracks = entries[playlist.id]?.tracks else { continue }
      for track in tracks {
        let key = ListeningTrackKey.make(artist: track.artist, title: track.title)
        result[key, default: []].insert(playlist.name)
      }
    }
    return result
  }
}

private struct KeepLibraryError: LocalizedError {
  var statusCode: Int
  var detail: String
  var errorDescription: String? { "Apple Music returned HTTP \(statusCode): \(detail)" }
}

extension DependencyValues {
  var keepLibraryClient: KeepLibraryClient {
    get { self[KeepLibraryClientKey.self] }
    set { self[KeepLibraryClientKey.self] = newValue }
  }
}
