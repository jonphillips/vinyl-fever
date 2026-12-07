import Foundation
import Testing
@testable import VinylFeverMobile

struct KeepLibraryTrackCacheTests {
  @Test func playlistResponseDecodesOwnershipAndModificationDate() throws {
    let data = Data(#"{"data":[{"id":"power-pop","attributes":{"name":"Power Pop","canEdit":true,"lastModifiedDate":"2026-12-07T12:00:00Z"}},{"id":"smart","attributes":{"name":"Smart Mix","canEdit":false}}]}"#.utf8)

    let page = try KeepLibraryPages.decodePlaylists(data)

    #expect(page.data.count == 2)
    #expect(page.data[0].attributes.canEdit == true)
    #expect(page.data[0].attributes.lastModifiedDate == ISO8601DateFormatter().date(from: "2026-12-07T12:00:00Z"))
    #expect(page.data[1].attributes.canEdit == false)
    #expect(page.data[1].attributes.lastModifiedDate == nil)
  }

  @Test func unchangedPlaylistIsReusedAndChangedPlaylistIsReadAgain() async throws {
    let reads = PlaylistPageReaderProbe()
    let cache = KeepLibraryTrackCache { id in try await reads.read(id) }
    let modified = Date(timeIntervalSince1970: 1_800_000_000)
    let playlist = KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true,
      lastModifiedDate: modified)

    let first = try await cache.keptTrackKeys([playlist])
    let second = try await cache.keptTrackKeys([playlist])
    let changed = KeepLibraryPlaylist(id: playlist.id, name: playlist.name, isJonsOwn: true,
      lastModifiedDate: modified.addingTimeInterval(1))
    let third = try await cache.keptTrackKeys([changed])

    #expect(first == second)
    #expect(second == third)
    #expect(await reads.count == 2)
  }

  @Test func playlistWithoutModificationDateIsAlwaysRead() async throws {
    let reads = PlaylistPageReaderProbe()
    let cache = KeepLibraryTrackCache { id in try await reads.read(id) }
    let playlist = KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true)

    _ = try await cache.keptTrackKeys([playlist])
    _ = try await cache.keptTrackKeys([playlist])

    #expect(await reads.count == 2)
  }
}

private actor PlaylistPageReaderProbe {
  private(set) var count = 0

  func read(_ playlistID: String) -> [KeepLibraryTrack] {
    count += 1
    return [KeepLibraryTrack(title: "Song", artist: playlistID)]
  }
}
