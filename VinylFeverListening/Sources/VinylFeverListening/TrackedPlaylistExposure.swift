import Dependencies
import DependenciesMacros
import Foundation
import MusicKit
import VinylFeverNotes

public enum TrackedPlaylistCatalogResult: Equatable, Sendable {
  case snapshot(TrackedPlaylistSnapshot)
  case gap(TrackedPlaylistGap)
}

public struct TrackedPlaylistLibraryEntry: Equatable, Sendable {
  public var name: String
  public var catalogID: String?
  public init(name: String, catalogID: String?) { self.name = name; self.catalogID = catalogID }
}

public enum TrackedPlaylistCatalogResolution: Equatable, Sendable {
  case found(String)
  case gap(String)
}

public enum TrackedPlaylistCatalogResolver {
  public static func resolve(
    name: String,
    library: [TrackedPlaylistLibraryEntry],
    cachedID: String? = nil
  ) -> TrackedPlaylistCatalogResolution {
    let matches = library.filter { $0.name == name }
    guard matches.count == 1 else {
      return .gap(matches.isEmpty
        ? "Apple Music couldn't find this tracked catalog playlist."
        : "Apple Music returned more than one library playlist with this name.")
    }
    guard let catalogID = matches[0].catalogID ?? cachedID, !catalogID.isEmpty else {
      return .gap("Apple Music did not provide a catalog ID for this tracked playlist.")
    }
    return .found(catalogID)
  }
}

public enum TrackedPlaylistSnapshotPolicy {
  public static func shouldAppend(_ snapshot: TrackedPlaylistSnapshot, after records: [TrackedPlaylistRecord]) -> Bool {
    let latest = records.compactMap { record -> TrackedPlaylistSnapshot? in
      guard case let .snapshot(value) = record, value.name == snapshot.name else { return nil }
      return value
    }.max { $0.fetchedAt < $1.fetchedAt }
    return latest?.catalogID != snapshot.catalogID || latest?.lastModifiedDate != snapshot.lastModifiedDate
  }
}

public enum TrackedPlaylistCatalogError: Error, Equatable, LocalizedError, Sendable {
  case invalidEndpoint
  case storefrontUnresolved
  case unreadablePlaylist
  case request(detail: String)

  public var errorDescription: String? {
    switch self {
    case .invalidEndpoint: "Apple Music returned an invalid tracked playlist endpoint."
    case .storefrontUnresolved: "Apple Music did not return a storefront for tracked playlists."
    case .unreadablePlaylist: "Apple Music returned an unreadable tracked playlist."
    case let .request(detail): "Apple Music could not load a tracked playlist: \(detail)"
    }
  }
}

@DependencyClient
public struct TrackedPlaylistCatalogClient: Sendable {
  public var fetch: @Sendable (
    _ playlists: [PlaylistRoleEntry], _ host: String, _ fetchedAt: Date
  ) async -> [TrackedPlaylistCatalogResult] = { _, _, _ in [] }
}

extension TrackedPlaylistCatalogClient: TestDependencyKey {
  public static var testValue: Self { Self(fetch: { _, _, _ in [] }) }
}

extension DependencyValues {
  public var trackedPlaylistCatalogClient: TrackedPlaylistCatalogClient {
    get { self[TrackedPlaylistCatalogClient.self] }
    set { self[TrackedPlaylistCatalogClient.self] = newValue }
  }
}

extension TrackedPlaylistCatalogClient: DependencyKey {
  public static var liveValue: Self {
    Self(fetch: { playlists, host, fetchedAt in
      guard !playlists.isEmpty else { return [] }
      do {
        let library = try await Self.libraryPlaylists()
        let storefront = try await Self.storefront()
        var results: [TrackedPlaylistCatalogResult] = []
        for playlist in playlists {
          let cachedID = Self.readCache()[playlist.name]
          let entries = library.map { TrackedPlaylistLibraryEntry(name: $0.name, catalogID: $0.catalogID) }
          switch TrackedPlaylistCatalogResolver.resolve(
            name: playlist.name, library: entries, cachedID: cachedID
          ) {
          case let .gap(detail):
            let gap = TrackedPlaylistGap(name: playlist.name, fetchedAt: fetchedAt, host: host, detail: detail)
            results.append(.gap(gap))
          case let .found(catalogID):
            var cache = Self.readCache()
            cache[playlist.name] = catalogID
            Self.writeCache(cache)
            do {
              let value = try await Self.fetch(catalogID: catalogID, storefront: storefront)
              results.append(.snapshot(TrackedPlaylistSnapshot(name: playlist.name, catalogID: catalogID,
                lastModifiedDate: value.lastModifiedDate, fetchedAt: fetchedAt, host: host, tracks: value.tracks)))
            } catch {
              results.append(.gap(TrackedPlaylistGap(name: playlist.name, fetchedAt: fetchedAt, host: host,
                detail: ListeningErrorDescription.describe(error))))
            }
          }
        }
        return results
      } catch {
        let detail = ListeningErrorDescription.describe(Self.trackedError(error))
        return playlists.map {
          .gap(TrackedPlaylistGap(name: $0.name, fetchedAt: fetchedAt, host: host, detail: detail))
        }
      }
    })
  }

  private static func libraryPlaylists() async throws -> [NewMusicLibraryPlaylist] {
    let firstRequest = try NewMusicCatalogClient.libraryPlaylistsRequest()
    var next: String? = firstRequest.url?.absoluteString
    var playlists: [NewMusicLibraryPlaylist] = []
    while let url = next {
      let response = try await MusicDataRequest(urlRequest: NewMusicCatalogClient.request(absoluteURL: url)).response()
      let page = try NewMusicCatalogParser.libraryPlaylists(response.data)
      playlists.append(contentsOf: page.playlists)
      next = page.next
    }
    return playlists
  }

  private static func storefront() async throws -> String {
    do {
      let request = try NewMusicCatalogClient.request(path: "/v1/me/storefront")
      let response = try await MusicDataRequest(urlRequest: request).response()
      guard let storefront = try NewMusicCatalogParser.storefront(response.data) else {
        throw TrackedPlaylistCatalogError.storefrontUnresolved
      }
      return storefront
    } catch { throw Self.trackedError(error) }
  }

  private static func fetch(
    catalogID: String,
    storefront: String
  ) async throws -> (lastModifiedDate: Date, tracks: [TrackedPlaylistTrack]) {
    do {
      let request = try NewMusicCatalogClient.catalogPlaylistRequest(storefront: storefront, catalogID: catalogID)
      let response = try await MusicDataRequest(urlRequest: request).response()
      let firstPage = try NewMusicCatalogParser.catalogPlaylist(response.data)
      var tracks = firstPage.tracks.map(Self.track)
      var next = firstPage.next
      while let nextURL = next, tracks.count < 1_000 {
        let nextRequest = try NewMusicCatalogClient.request(absoluteURL: nextURL)
        let pageResponse = try await MusicDataRequest(urlRequest: nextRequest).response()
        let page = try NewMusicCatalogParser.catalogTracks(pageResponse.data)
        tracks.append(contentsOf: page.tracks.map(Self.track))
        next = page.next
      }
      return (firstPage.lastModifiedDate, Array(tracks.prefix(1_000)))
    } catch {
      throw Self.trackedError(error)
    }
  }

  private static func trackedError(_ error: Error) -> TrackedPlaylistCatalogError {
    if let error = error as? TrackedPlaylistCatalogError { return error }
    if let error = error as? NewMusicExposureError {
      switch error {
      case .invalidEndpoint: return .invalidEndpoint
      case .invalidPlaylist: return .unreadablePlaylist
      case .storefrontUnresolved: return .storefrontUnresolved
      case .playlistUnresolved, .staleCatalogID, .notConfigured:
        return .request(detail: "Apple Music returned an unexpected response for a tracked playlist.")
      }
    }
    return .request(detail: ListeningErrorDescription.describe(error))
  }

  private static func track(_ value: NewMusicTrack) -> TrackedPlaylistTrack {
    TrackedPlaylistTrack(catalogID: value.catalogID, title: value.title, artist: value.artist,
      album: value.album, releaseDate: value.releaseDate, dateAdded: value.dateAdded)
  }

  private static var cacheURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appending(path: "VinylFever/Listening/tracked-playlist-catalog-ids.json")
  }

  private static func readCache() -> [String: String] {
    guard let data = try? Data(contentsOf: cacheURL),
      let cache = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
    return cache
  }

  private static func writeCache(_ value: [String: String]) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    try? FileManager.default.createDirectory(
      at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    try? data.write(to: cacheURL, options: .atomic)
  }
}
