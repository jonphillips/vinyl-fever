import Foundation
import MusicKit

/// The ordered songs owned by the DJ. MusicKit receives only the current batch.
struct DJQueue {
  static let batchSize = 10

  private(set) var songs: [Song]
  private(set) var currentID: String?
  private(set) var batchStartIndex = 0
  private var originalSongs: [Song]

  init(songs: [Song], startingAt song: Song) {
    let start = songs.firstIndex(where: { $0.id == song.id }) ?? 0
    let remainingSongs = Array(songs.dropFirst(start))
    self.songs = remainingSongs
    originalSongs = remainingSongs
    currentID = self.songs.first?.id.rawValue
  }

  var currentIndex: Int? {
    guard let currentID else { return nil }
    return songs.firstIndex(where: { $0.id.rawValue == currentID })
  }

  var currentBatch: [Song] {
    guard batchStartIndex < songs.count else { return [] }
    return Array(songs[batchStartIndex..<min(batchStartIndex + Self.batchSize, songs.count)])
  }

  func batch(startingAt songID: String) -> [Song] {
    guard let index = songs.firstIndex(where: { $0.id.rawValue == songID }) else { return [] }
    return Array(songs[index..<min(index + Self.batchSize, songs.count)])
  }

  mutating func startBatch(at songID: String) -> [Song] {
    guard let index = songs.firstIndex(where: { $0.id.rawValue == songID }) else { return [] }
    batchStartIndex = index
    currentID = songID
    return Array(songs[index..<min(index + Self.batchSize, songs.count)])
  }

  var nextBatch: [Song] {
    let nextIndex = batchStartIndex + currentBatch.count
    guard nextIndex < songs.count else { return [] }
    return Array(songs[nextIndex..<min(nextIndex + Self.batchSize, songs.count)])
  }

  var nextSong: Song? {
    guard let currentIndex, currentIndex + 1 < songs.count else { return nil }
    return songs[currentIndex + 1]
  }

  var upcoming: [UpNextSong] {
    guard let currentIndex else { return [] }
    return songs.dropFirst(currentIndex + 1).map { song in
      UpNextSong(id: song.id.rawValue, title: song.title, artist: song.artistName, artwork: song.artwork)
    }
  }

  var isAtEndOfBatch: Bool {
    guard let currentIndex else { return false }
    return currentIndex + 1 >= batchStartIndex + currentBatch.count
  }

  mutating func noteCurrentSong(_ id: String) {
    guard let index = songs.firstIndex(where: { $0.id.rawValue == id }) else { return }
    if index >= batchStartIndex + Self.batchSize { batchStartIndex = index }
    currentID = id
  }

  mutating func playNext(_ song: Song) {
    guard currentID != song.id.rawValue else { return }
    guard let currentIndex else {
      songs.insert(song, at: 0)
      originalSongs.insert(song, at: 0)
      currentID = song.id.rawValue
      return
    }
    songs.removeAll(where: { $0.id == song.id })
    originalSongs.removeAll(where: { $0.id == song.id })
    let insertionIndex = min(currentIndex + 1, songs.count)
    songs.insert(song, at: insertionIndex)
    let originalIndex = originalSongs.firstIndex(where: { $0.id.rawValue == currentID }).map { $0 + 1 }
      ?? originalSongs.count
    originalSongs.insert(song, at: min(originalIndex, originalSongs.count))
  }

  mutating func restoreOrder() {
    songs = originalSongs
    batchStartIndex = currentIndex ?? batchStartIndex
  }

  mutating func advanceToNextBatch() -> [Song] {
    guard let batch = nextBatch.first else { return [] }
    return startBatch(at: batch.id.rawValue)
  }

  mutating func reorder(_ orderedIDs: [String]) {
    guard let currentIndex else { return }
    let current = songs[currentIndex]
    let tail = Array(songs.dropFirst(currentIndex + 1))
    let byID = Dictionary(tail.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
    var reordered = orderedIDs.compactMap { byID[$0] }
    let included = Set(reordered.map { $0.id.rawValue })
    reordered += tail.filter { !included.contains($0.id.rawValue) }
    songs = Array(songs.prefix(currentIndex)) + [current] + reordered
    batchStartIndex = songs.firstIndex(where: { $0.id.rawValue == currentID }) ?? batchStartIndex
  }
}
