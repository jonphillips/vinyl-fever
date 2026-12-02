import Dependencies
import Foundation
import Observation
import VinylFeverNotes

@MainActor
@Observable
final class LyricsModel {
  enum State: Equatable {
    case idle
    case loading
    case synced([LyricLine])
    case plain(String)
    case instrumental
    case notFound
    case failed(String)
  }

  private(set) var state: State = .idle
  private(set) var isLoadingVisible = false
  @ObservationIgnored @Dependency(\.lyricsClient) private var client
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  @ObservationIgnored @Dependency(\.networkPathClient) private var network
  private var cache: [String: State] = [:]
  private var activeKey: String?
  private var requestID = UUID()
  private var loadingDelayTask: Task<Void, Never>?

  func load(for item: NowPlayingItem) async {
    let key = key(for: item)
    activeKey = key
    if let cached = cache[key] { isLoadingVisible = false; state = cached; return }
    guard network.isOnline() else {
      isLoadingVisible = false
      state = .failed("Lyrics need a connection.")
      return
    }
    let id = UUID()
    requestID = id
    loadingDelayTask?.cancel()
    isLoadingVisible = false
    state = .loading
    loadingDelayTask = Task { @MainActor in
      do { try await clock.sleep(for: .milliseconds(300)) } catch { return }
      guard requestID == id, state == .loading else { return }
      isLoadingVisible = true
    }
    defer {
      if requestID == id {
        loadingDelayTask?.cancel()
        loadingDelayTask = nil
        isLoadingVisible = false
      }
    }
    do {
      let record = try await client.lookup(LyricsQuery(title: item.song.title, artist: item.song.artist,
        album: item.album ?? item.song.album, duration: item.duration))
      guard requestID == id, activeKey == key else { return }
      let resolved: State
      if let synced = record?.syncedLyrics, let lines = SyncedLyrics.parse(synced) {
        resolved = .synced(lines)
      } else if let plain = record?.plainLyrics, !plain.isEmpty {
        resolved = .plain(plain)
      } else if record?.instrumental == true {
        resolved = .instrumental
      } else {
        resolved = .notFound
      }
      cache[key] = resolved
      state = resolved
    } catch {
      guard requestID == id, activeKey == key else { return }
      state = .failed(network.isOnline() ? error.localizedDescription : "Lyrics need a connection.")
    }
  }

  func retry(for item: NowPlayingItem) async {
    cache[key(for: item)] = nil
    await load(for: item)
  }

  private func key(for item: NowPlayingItem) -> String {
    item.catalogID.map { "id:\($0)" } ??
      "text:\(ListeningTextNormalizer.trackKey(artist: item.song.artist, title: item.song.title))"
  }

  func currentIndex(at time: TimeInterval) -> Int? {
    guard case let .synced(lines) = state else { return nil }
    return SyncedLyrics.currentIndex(at: time, in: lines)
  }

  func invalidate() {
    requestID = UUID()
    activeKey = nil
  }
}
