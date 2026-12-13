import Foundation
import Testing
import VinylFeverNotes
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
    let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
    let cache = KeepLibraryTrackCache(now: { clock.now }) { id in await reads.read(id) }
    let modified = Date(timeIntervalSince1970: 1_800_000_000)
    let playlist = KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true,
      lastModifiedDate: modified)

    let first = try await cache.keptTrackKeys([playlist])
    clock.advance(by: 9 * 60)
    let second = try await cache.keptTrackKeys([playlist])
    clock.advance(by: 2 * 60)
    let stale = try await cache.keptTrackKeys([playlist])
    let changed = KeepLibraryPlaylist(id: playlist.id, name: playlist.name, isJonsOwn: true,
      lastModifiedDate: modified.addingTimeInterval(1))
    let third = try await cache.keptTrackKeys([changed])

    #expect(first == second)
    #expect(stale == second)
    #expect(third == second)
    #expect(await reads.count == 3)
  }

  @Test func freshReadReplacesCachedTracksEvenWithUnchangedModificationDate() async throws {
    let reads = PlaylistPageReaderProbe(responses: [
      [KeepLibraryTrack(title: "Song A", artist: "Artist")],
      [KeepLibraryTrack(title: "Song A", artist: "Artist"), KeepLibraryTrack(title: "Song B", artist: "Artist")],
    ])
    let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
    let cache = KeepLibraryTrackCache(now: { clock.now }) { id in await reads.read(id) }
    let playlist = KeepLibraryPlaylist(id: "selections", name: "Selections", isJonsOwn: true,
      lastModifiedDate: Date(timeIntervalSince1970: 1_800_000_000))

    let first = try await cache.keptTrackKeys([playlist])
    clock.advance(by: 60)
    let fresh = try await cache.keptTrackKeys([playlist], read: .fresh)

    let songA = ListeningTrackKey.make(artist: "Artist", title: "Song A")
    let songB = ListeningTrackKey.make(artist: "Artist", title: "Song B")
    #expect(first == [songA: ["Selections"]])
    #expect(fresh == [songA: ["Selections"], songB: ["Selections"]])
    #expect(await reads.count == 2)
  }

  @Test func playlistWithoutModificationDateIsAlwaysRead() async throws {
    let reads = PlaylistPageReaderProbe()
    let cache = KeepLibraryTrackCache(now: { Date(timeIntervalSince1970: 1_800_000_000) }) { id in
      await reads.read(id)
    }
    let playlist = KeepLibraryPlaylist(id: "power-pop", name: "Power Pop", isJonsOwn: true)

    _ = try await cache.keptTrackKeys([playlist])
    _ = try await cache.keptTrackKeys([playlist])

    #expect(await reads.count == 2)
  }
}

private actor PlaylistPageReaderProbe {
  private(set) var count = 0
  private var responses: [[KeepLibraryTrack]]

  init(responses: [[KeepLibraryTrack]] = []) {
    self.responses = responses
  }

  func read(_ playlistID: String) -> [KeepLibraryTrack] {
    count += 1
    if !responses.isEmpty { return responses.removeFirst() }
    return [KeepLibraryTrack(title: "Song", artist: playlistID)]
  }
}

private final class TestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var date: Date

  init(_ date: Date) { self.date = date }

  var now: Date {
    lock.lock()
    defer { lock.unlock() }
    return date
  }

  func advance(by interval: TimeInterval) {
    lock.lock()
    defer { lock.unlock() }
    date = date.addingTimeInterval(interval)
  }
}
