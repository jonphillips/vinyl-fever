import Foundation
import Dependencies
import GRDB
import Observation
import SQLiteData
import VinylFeverNotes

enum DJPreference: String, CaseIterable, Equatable, Hashable, Sendable {
  case asDefault = "as-default"
  case off
  case short
  case long

  func route(defaultEnabled: Bool) -> PlaybackRoute {
    switch self {
    case .asDefault: defaultEnabled ? .vinylFever : .music
    case .off: .music
    case .short, .long: .vinylFever
    }
  }

  func length(defaultEnabled: Bool) -> DJLength? {
    switch self {
    case .asDefault: defaultEnabled ? .short : nil
    case .off: nil
    case .short: .short
    case .long: .long
    }
  }
}

enum DJLength: Equatable, Sendable { case short, long }

struct DJScript: Equatable, Sendable {
  var length: DJLength
  var lines: [DJScriptLine]
}

struct DJScriptLine: Equatable, Sendable {
  var title: String
  var artist: String
  var commentary: String?
}

enum DJPreferenceKey: Hashable, Sendable {
  case catchup
  case newMusicWeekly
  case playlist(String)

  init(playlist: PlaylistShelfPlaylist) {
    if playlist.batch.kind == "new-music-weekly" {
      self = .newMusicWeekly
    } else {
      self = .playlist(playlist.id)
    }
  }

  var storageKey: String {
    switch self {
    case .catchup: "catchup"
    case .newMusicWeekly: "new-music-weekly"
    case let .playlist(id): "playlist:\(id)"
    }
  }
}

enum DJPreferenceStore {
  static func preference(for key: DJPreferenceKey, in database: any DatabaseWriter) throws -> DJPreference {
    try database.read { db in
      guard let rawValue = try String.fetchOne(
        db, sql: "SELECT preference FROM djPreference WHERE key = ?", arguments: [key.storageKey]
      ) else { return .asDefault }
      return DJPreference(rawValue: rawValue) ?? .asDefault
    }
  }

  static func set(_ preference: DJPreference, for key: DJPreferenceKey, in database: any DatabaseWriter) throws {
    try database.write { db in
      if preference == .asDefault {
        try db.execute(sql: "DELETE FROM djPreference WHERE key = ?", arguments: [key.storageKey])
      } else {
        try db.execute(sql: "INSERT OR REPLACE INTO djPreference (key, preference) VALUES (?, ?)",
          arguments: [key.storageKey, preference.rawValue])
      }
    }
  }
}

@MainActor
@Observable
final class DJPreferenceModel {
  private(set) var values: [DJPreferenceKey: DJPreference] = [:]
  @ObservationIgnored
  @Dependency(\.mobileCacheDatabase) private var database

  func preference(for key: DJPreferenceKey) -> DJPreference {
    values[key] ?? .asDefault
  }

  func load(_ keys: [DJPreferenceKey]) {
    guard let database else { return }
    for key in Set(keys) {
      do { values[key] = try DJPreferenceStore.preference(for: key, in: database) }
      catch { values[key] = .asDefault }
    }
  }

  func set(_ preference: DJPreference, for key: DJPreferenceKey) {
    guard let database else { return }
    do {
      try DJPreferenceStore.set(preference, for: key, in: database)
      if preference == .asDefault { values[key] = nil }
      else { values[key] = preference }
    } catch {
      values[key] = (try? DJPreferenceStore.preference(for: key, in: database)) ?? .asDefault
    }
  }
}
