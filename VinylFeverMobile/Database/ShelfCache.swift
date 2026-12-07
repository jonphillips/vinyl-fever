import Foundation
import GRDB
import SQLiteData
import VinylFeverNotes

@Table("cachedBatch")
struct CachedBatch: Equatable, Identifiable, Sendable {
  var id: String { key }
  @Column(primaryKey: true)
  var key: String
  @Column("batch")
  var line: String

  var batch: RecommendationBatch? {
    RecommendationLedgerCodec.readFiles([Data(line.utf8)]).batches.first
  }
}

@Table("cachedCreationEvent")
struct CachedCreationEvent: Equatable, Identifiable, Sendable {
  var id: String { key }
  @Column(primaryKey: true)
  var key: String
  @Column("event")
  var line: String

  var event: PlaylistCreationEvent? {
    PlaylistCreationsCodec.readFiles([Data(line.utf8)]).events.first
  }
}

@Table("cachedLibraryPlaylist")
struct CachedLibraryPlaylist: Equatable, Identifiable, Sendable {
  @Column(primaryKey: true)
  var id: String
  var name: String
  var isJonsOwn: Bool
  var lastModifiedDate: Date?
}

@Table("cachedSongProgress")
struct CachedSongProgress: Equatable, Identifiable, Sendable {
  var id: CachedSongProgressID
  var status: String
  @Column(as: [String].JSONRepresentation.self)
  var keptIn: [String]

  init(playlistID: String, songID: String, progress: PlaylistSongProgress) {
    id = CachedSongProgressID(playlistID: playlistID, songID: songID)
    switch progress {
    case let .kept(names):
      status = "kept"
      keptIn = names
    case let .passed(withFeedback):
      status = withFeedback ? "passedWithFeedback" : "passedWithoutFeedback"
      keptIn = []
    case .notHeard:
      status = "notHeard"
      keptIn = []
    }
  }

  var progress: PlaylistSongProgress? {
    switch status {
    case "kept": .kept(in: keptIn)
    case "passedWithFeedback": .passed(withFeedback: true)
    case "passedWithoutFeedback": .passed(withFeedback: false)
    case "notHeard": .notHeard
    default: nil
    }
  }
}

@Table("cachedCatchupSong")
struct CachedCatchupSong: Equatable, Identifiable, Sendable {
  @Column(primaryKey: true)
  var id: String
  var position: Int
  var title: String
  var artist: String
  var album: String?
  var releaseDate: String?
  var dateAdded: Double?
  @Column(as: [String].JSONRepresentation.self)
  var sources: [String]

  init(position: Int, song: PlaylistCatchupSong) {
    id = song.id
    self.position = position
    title = song.title
    artist = song.artist
    album = song.album
    releaseDate = song.releaseDate
    dateAdded = song.dateAdded?.timeIntervalSince1970
    sources = song.sources
  }

  var song: PlaylistCatchupSong {
    PlaylistCatchupSong(id: id, title: title, artist: artist, album: album,
      releaseDate: releaseDate, dateAdded: dateAdded.map(Date.init(timeIntervalSince1970:)), sources: sources)
  }
}

@Table("catchupRunSong")
struct CachedCatchupRunSong: Equatable, Identifiable, Sendable {
  @Column(primaryKey: true)
  var position: Int
  var id: String
  var title: String
  var artist: String

  var song: CatchupRunSong { CatchupRunSong(id: id, title: title, artist: artist) }
}

@Table("catchupPlayedMark")
struct CachedCatchupPlayedMark: Equatable, Identifiable, Sendable {
  @Column(primaryKey: true)
  var id: String
  var markedAt: Double
}

@Selection
struct CachedSongProgressID: Hashable, Sendable {
  var playlistID: String
  var songID: String
}

struct MobileShelfCache: Equatable {
  var batches: [RecommendationBatch]
  var creationEvents: [PlaylistCreationEvent]
  var libraryPlaylists: [KeepLibraryPlaylist]
  var progress: [String: PlaylistProgressResult]

  static let empty = MobileShelfCache(batches: [], creationEvents: [], libraryPlaylists: [], progress: [:])
}

enum ShelfCache {
  static func loadCatchupRun(from database: any DatabaseReader) throws -> [CatchupRunSong] {
    try database.read { db in
      try CachedCatchupRunSong.order(by: \.position).fetchAll(db).map(\.song)
    }
  }

  static func replaceCatchupRun(_ songs: [CatchupRunSong], to database: any DatabaseWriter) throws {
    let rows = songs.enumerated().map {
      CachedCatchupRunSong(position: $0.offset, id: $0.element.id, title: $0.element.title,
        artist: $0.element.artist)
    }
    try database.write { db in
      try CachedCatchupRunSong.delete().execute(db)
      try CachedCatchupRunSong.insert { rows }.execute(db)
    }
  }

  static func loadCatchupPlayedIDs(from database: any DatabaseReader) throws -> Set<String> {
    try database.read { db in Set(try CachedCatchupPlayedMark.all.fetchAll(db).map(\.id)) }
  }

  static func markCatchupPlayed(_ ids: [String], at date: Date, to database: any DatabaseWriter) throws {
    let rows = Set(ids).sorted().map {
      CachedCatchupPlayedMark(id: $0, markedAt: date.timeIntervalSince1970)
    }
    guard !rows.isEmpty else { return }
    try database.write { db in
      try CachedCatchupPlayedMark.insert { rows } onConflictDoUpdate: { _ in }.execute(db)
    }
  }

  static func removeCatchupPlayed(_ ids: [String], from database: any DatabaseWriter) throws {
    let ids = Array(Set(ids))
    try database.write { db in
      try CachedCatchupPlayedMark.where { $0.id.in(ids) }.delete().execute(db)
    }
  }

  static func pruneCatchupPlayed(keeping ids: Set<String>, in database: any DatabaseWriter) throws {
    let ids = Array(ids)
    try database.write { db in
      try CachedCatchupPlayedMark.where { !$0.id.in(ids) }.delete().execute(db)
    }
  }

  static func loadCatchup(from database: any DatabaseReader) throws -> [PlaylistCatchupSong] {
    try database.read { db in
      try CachedCatchupSong.order(by: \.position).fetchAll(db).map(\.song)
    }
  }

  static func replaceCatchup(_ songs: [PlaylistCatchupSong], to database: any DatabaseWriter) throws {
    let rows = songs.enumerated().map { CachedCatchupSong(position: $0.offset, song: $0.element) }
    try database.write { db in
      try CachedCatchupSong.delete().execute(db)
      try CachedCatchupSong.insert { rows }.execute(db)
    }
  }

  static func load(from database: any DatabaseReader) throws -> MobileShelfCache {
    try database.read { db in
      let batches = try CachedBatch.all.fetchAll(db).compactMap(\.batch)
      let events = try CachedCreationEvent.all.fetchAll(db).compactMap(\.event)
      let library = try CachedLibraryPlaylist.all.fetchAll(db).map {
        KeepLibraryPlaylist(id: $0.id, name: $0.name, isJonsOwn: $0.isJonsOwn,
          lastModifiedDate: $0.lastModifiedDate)
      }
      let songs = try CachedSongProgress.all.fetchAll(db)
      var progressByPlaylist: [String: [String: PlaylistSongProgress]] = [:]
      for row in songs {
        if let status = row.progress {
          progressByPlaylist[row.id.playlistID, default: [:]][row.id.songID] = status
        }
      }
      return MobileShelfCache(batches: batches, creationEvents: events, libraryPlaylists: library,
        progress: progressByPlaylist.mapValues(PlaylistProgressResult.init(songs:)))
    }
  }

  static func writeShelf(_ read: RecommendationLedgerFolderRead, to database: any DatabaseWriter) throws -> MobileShelfCache {
    let merged = try mergeShelf(read, with: load(from: database))
    try replaceShelf(merged, to: database)
    return merged
  }

  static func mergeShelf(_ read: RecommendationLedgerFolderRead, with cached: MobileShelfCache) -> MobileShelfCache {
    let clean = read.unreadableFileCount == 0 && read.ledger.skippedLines == 0
      && read.creations.unreadableFileCount == 0 && read.creations.skippedLines == 0
    var batches = clean ? [:] : Dictionary(uniqueKeysWithValues:
      cached.batches.map { (PlaylistCreationsCodec.batchKey(host: $0.host, recordedAt: $0.recordedAt), $0) })
    for batch in read.ledger.batches {
      batches[PlaylistCreationsCodec.batchKey(host: batch.host, recordedAt: batch.recordedAt)] = batch
    }
    var events = clean ? [:] : Dictionary(uniqueKeysWithValues:
      cached.creationEvents.map { (PlaylistCreationsCodec.batchKey(host: $0.host, recordedAt: $0.recordedAt), $0) })
    for event in read.creations.events {
      let key = PlaylistCreationsCodec.batchKey(host: event.host, recordedAt: event.recordedAt)
      if events[key].map({ $0.at < event.at }) ?? true { events[key] = event }
    }
    return MobileShelfCache(batches: Array(batches.values), creationEvents: Array(events.values),
      libraryPlaylists: cached.libraryPlaylists, progress: cached.progress)
  }

  static func writeShelf(_ cache: MobileShelfCache, to database: any DatabaseWriter) throws {
    try replaceShelf(cache, to: database)
  }

  static func replaceShelf(_ cache: MobileShelfCache, to database: any DatabaseWriter) throws {
    let batchRows = try cache.batches.map { batch in
      CachedBatch.Draft(
        key: PlaylistCreationsCodec.batchKey(host: batch.host, recordedAt: batch.recordedAt),
        line: String(decoding: try RecommendationLedgerCodec.encode(batch), as: UTF8.self)
      )
    }
    let eventRows = try cache.creationEvents.map { event in
      CachedCreationEvent.Draft(
        key: PlaylistCreationsCodec.batchKey(host: event.host, recordedAt: event.recordedAt),
        line: String(decoding: try PlaylistCreationsCodec.encode(event), as: UTF8.self)
      )
    }
    try database.write { db in
      try CachedBatch.delete().execute(db)
      try CachedBatch.insert { batchRows }.execute(db)
      try CachedCreationEvent.delete().execute(db)
      try CachedCreationEvent.insert { eventRows }.execute(db)
    }
  }

  static func replaceLibrary(_ playlists: [KeepLibraryPlaylist], to database: any DatabaseWriter) throws {
    try database.write { db in
      try CachedLibraryPlaylist.delete().execute(db)
      try CachedLibraryPlaylist.insert {
        playlists.map { CachedLibraryPlaylist.Draft(id: $0.id, name: $0.name,
          isJonsOwn: $0.isJonsOwn, lastModifiedDate: $0.lastModifiedDate) }
      }.execute(db)
    }
  }

  static func replaceProgress(_ progress: [String: PlaylistProgressResult], to database: any DatabaseWriter) throws {
    try database.write { db in
      try CachedSongProgress.delete().execute(db)
      for (playlistID, result) in progress {
        for (songID, status) in result.songs {
          let row = CachedSongProgress(playlistID: playlistID, songID: songID, progress: status)
          try db.execute(
            sql: "INSERT INTO cachedSongProgress (playlistID, songID, status, keptIn) VALUES (?, ?, ?, ?)",
            arguments: [playlistID, songID, row.status, String(decoding: try JSONEncoder().encode(row.keptIn), as: UTF8.self)]
          )
        }
      }
    }
  }
}
