import CustomDump
import Foundation
import Testing
import VinylFeverCore

@Suite("Artist plays export")
struct ArtistPlaysExportTests {
  private let date = Date(timeIntervalSince1970: 1_797_604_800)

  @Test("groups spellings and accepted aliases, with the most-played track's spelling first")
  func aliases() {
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      .init(persistentID: "1", name: "One", artist: "Example Band", playCount: 8),
      .init(persistentID: "2", name: "Two", artist: "The Example Band", playCount: 4),
      .init(persistentID: "3", name: "Three", artist: "Old Example", playCount: 3),
      .init(persistentID: "4", name: "Four", artist: "  ", playCount: 20),
    ])
    let roles = PlaylistRoles(updatedAt: date, playlists: [])
    let document = ArtistPlaysExport.make(
      snapshot: snapshot, aliases: ["old example": "example band", "unused spelling": "example band"],
      roles: roles, generatedAt: date)
    expectNoDifference(document.artists.map(\.names), [
      ["Example Band", "Old Example", "The Example Band", "example band", "old example", "unused spelling"]
    ])
    #expect(document.artists.first?.plays == 15)
  }

  @Test("roles count years from library and outside members, ignoring old and unrelated playlists")
  func years() {
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      .init(persistentID: "one", name: "One", artist: "Example Band", playCount: 4),
      .init(persistentID: "two", name: "Two", artist: "Four Plays", playCount: 4),
      .init(persistentID: "three", name: "Three", artist: "Five Plays", playCount: 5),
    ], playlists: [
      .init(persistentID: "s", name: "2024: Jon's Selections", kind: .user, members: ["one", "outside", "one"]),
      .init(persistentID: "r", name: "Replay 2023", kind: .subscription, members: ["one"]),
      .init(persistentID: "old", name: "Replay 2016", kind: .subscription, members: ["two"]),
      .init(persistentID: "ignored", name: "2025: Jon's Selections", kind: .user, members: ["two"]),
    ], outsideTracks: [
      "outside": .init(name: "Outside", artist: "The Example Band", album: ""),
    ])
    let roles = PlaylistRoles(updatedAt: date, playlists: [
      .init(persistentID: "s", name: "2024: Jon's Selections", role: .keepers),
      .init(persistentID: "r", name: "Replay 2023", role: .replay),
      .init(persistentID: "old", name: "Replay 2016", role: .replay),
      .init(persistentID: "ignored", name: "2025: Jon's Selections", role: .curated),
    ])
    let document = ArtistPlaysExport.make(snapshot: snapshot, aliases: [:], roles: roles, generatedAt: date)
    #expect(document.artists.count == 2)
    #expect(document.artists[0].names == ["Five Plays"])
    #expect(document.artists[1].plays == 4)
    #expect(document.artists[1].selectionsYears == [2024])
    #expect(document.artists[1].replayYears == [2023])
  }

  @Test("outside members alone count by artist and years are unique and sorted")
  func outsideMembers() {
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      .init(persistentID: "one", name: "One", artist: "Example Band", playCount: 1),
    ], playlists: [
      .init(persistentID: "a", name: "2025: Jon's Selections", kind: .user, members: ["outside"]),
      .init(persistentID: "b", name: "2024: Jon's Selections", kind: .user, members: ["outside"]),
      .init(persistentID: "c", name: "2024: Jon's Selections", kind: .user, members: ["outside"]),
    ], outsideTracks: ["outside": .init(name: "Outside", artist: "The Example Band", album: "")])
    let roles = PlaylistRoles(updatedAt: date, playlists: snapshot.playlists.map {
      .init(persistentID: $0.persistentID, name: $0.name, role: .keepers)
    })
    let document = ArtistPlaysExport.make(snapshot: snapshot, aliases: [:], roles: roles, generatedAt: date)
    #expect(document.artists.first?.selectionsYears == [2024, 2025])
  }

  @Test("atomic writes round-trip, are stable, and replace the previous document")
  func file() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      .init(persistentID: "a", name: "One", artist: "Zebra", playCount: 5),
      .init(persistentID: "b", name: "Two", artist: "Alpha", playCount: 5),
    ])
    let roles = PlaylistRoles(updatedAt: date, playlists: [])
    let document = ArtistPlaysExport.make(snapshot: snapshot, aliases: [:], roles: roles, generatedAt: date)
    #expect(document.version == 1)
    #expect(document.artists.map(\.names) == [["Alpha"], ["Zebra"]])
    let url = root.appending(path: "Exports/artist-plays.json")
    try ArtistPlaysFile.write(document, root: root)
    let first = try Data(contentsOf: url)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    expectNoDifference(try decoder.decode(ArtistPlaysDocument.self, from: first), document)
    #expect(String(decoding: first, as: UTF8.self).contains("2026-12-18T"))
    try ArtistPlaysFile.write(document, root: root)
    #expect(try Data(contentsOf: url) == first)
    let replacement = ArtistPlaysExport.make(
      snapshot: LibrarySnapshot(generatedAt: date, tracks: []), aliases: [:], roles: roles, generatedAt: date)
    try ArtistPlaysFile.write(replacement, root: root)
    expectNoDifference(try decoder.decode(ArtistPlaysDocument.self, from: Data(contentsOf: url)), replacement)
  }
}
