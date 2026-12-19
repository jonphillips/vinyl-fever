import Foundation

/// Intentionally lossy projection of library plays and choosing playlists for Bright Lights.
/// It omits tracks and artists below the export threshold.
public struct ArtistPlaysDocument: Codable, Equatable, Sendable {
  public struct Artist: Codable, Equatable, Sendable {
    public var names: [String]
    public var plays: Int
    public var selectionsYears: [Int]
    public var replayYears: [Int]
  }

  public static let currentVersion = 1
  public var version: Int = Self.currentVersion
  public var generatedAt: Date
  public var artists: [Artist]
}

public enum ArtistPlaysExport {
  /// Intentionally lossy projection of the snapshot into artist totals and yearly memberships.
  public static func make(
    snapshot: LibrarySnapshot, aliases: [String: String], roles: PlaylistRoles, generatedAt: Date
  ) -> ArtistPlaysDocument {
    let identity = ArtistIdentity(aliases: aliases, knownArtists: Set(snapshot.tracks.map(\.artist)))
    let groups = Dictionary(grouping: snapshot.tracks) { identity.key($0.artist) }
    let tracksByID = Dictionary(snapshot.tracks.map { ($0.persistentID, $0) }, uniquingKeysWith: { first, _ in first })
    var selections: [String: Set<Int>] = [:]
    var replay: [String: Set<Int>] = [:]

    for row in PlaylistRoleMatcher.resolve(snapshot: snapshot, roles: roles) {
      let name = row.playlist.name
      let year: Int?
      switch row.role {
      case .keepers:
        guard name.range(of: SelectionPlaylistName.pattern, options: .regularExpression) != nil else { continue }
        year = Int(name.prefix(4))
      case .replay:
        guard name.range(of: #"^Replay \d{4}$"#, options: .regularExpression) != nil else { continue }
        year = Int(name.dropFirst(7))
      default:
        continue
      }
      guard let year, year >= PlaylistRoleSuggestion.sharedAccountCutoffYear else { continue }
      for id in row.playlist.members {
        guard let artist = tracksByID[id]?.artist ?? snapshot.outsideTracks[id]?.artist else { continue }
        let key = identity.key(artist)
        guard !key.isEmpty, groups[key] != nil else { continue }
        if row.role == .keepers {
          selections[key, default: []].insert(year)
        } else {
          replay[key, default: []].insert(year)
        }
      }
    }

    var aliasNames: [String: Set<String>] = [:]
    for (variant, canonical) in aliases {
      for name in [variant, canonical] {
        aliasNames[identity.key(name), default: []].insert(name)
      }
    }
    let artists = groups.compactMap { key, tracks -> ArtistPlaysDocument.Artist? in
      guard !key.isEmpty else { return nil }
      let plays = tracks.reduce(0) { $0 + $1.playCount }
      let selectionYears = (selections[key] ?? []).sorted()
      let replayYears = (replay[key] ?? []).sorted()
      guard plays >= 5 || !selectionYears.isEmpty || !replayYears.isEmpty else { return nil }
      let first = tracks.filter { !$0.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        .min { lhs, rhs in
          lhs.playCount == rhs.playCount ? lhs.artist < rhs.artist : lhs.playCount > rhs.playCount
        }?.artist
      guard let first else { return nil }
      let names = Set(tracks.map(\.artist)).union(aliasNames[key] ?? [])
        .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0 != first }
      return .init(names: [first] + names.sorted(), plays: plays, selectionsYears: selectionYears, replayYears: replayYears)
    }.sorted { lhs, rhs in
      lhs.plays == rhs.plays ? lhs.names[0] < rhs.names[0] : lhs.plays > rhs.plays
    }
    return ArtistPlaysDocument(generatedAt: generatedAt, artists: artists)
  }
}

public enum ArtistPlaysFile {
  /// Lossless encoding of the export document. Atomic writes use a temporary file and replacement.
  public static func write(_ document: ArtistPlaysDocument, root: URL) throws {
    let url = root.appending(path: "Exports/artist-plays.json")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(document).write(to: url, options: .atomic)
  }
}
