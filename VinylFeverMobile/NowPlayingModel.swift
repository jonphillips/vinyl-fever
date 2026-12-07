import Dependencies
import Foundation
import Observation

@MainActor
@Observable
final class NowPlayingModel {
  enum PlayerPanel: Equatable, Sendable { case lyrics, upNext }

  enum Destination: Hashable, Identifiable {
    case player
    var id: Self { self }
  }

  private(set) var isAuthorized = false
  private(set) var item: NowPlayingItem?
  private(set) var errorMessage: String?
  var destination: Destination?
  private(set) var elapsedTime: TimeInterval = 0
  private(set) var playerPanel: PlayerPanel?
  private(set) var shuffleMode: MusicShuffleMode = .off
  private(set) var repeatMode: MusicRepeatMode = .off
  private(set) var playbackRoute: PlaybackRoute = .music
  private(set) var upNextSongs: [UpNextSong] = []

  @ObservationIgnored @Dependency(\.playlistMusicClient) private var client
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  private var errorTask: Task<Void, Never>?
  private var playbackErrorObservation: Task<Void, Never>?
  private var errorID = UUID()

  var isPlayerOpen: Bool { destination == .player }

  func openPlayer() {
    guard item != nil else { return }
    destination = .player
    elapsedTime = max(0, client.playbackTime())
    if playerPanel == .upNext { refreshPlayerModes() }
  }

  func closePlayer() { destination = nil }

  func pollPlaybackTime() async {
    guard isPlayerOpen else { return }
    while !Task.isCancelled, isPlayerOpen {
      elapsedTime = max(0, client.playbackTime())
      do {
        try await clock.sleep(for: .milliseconds(500))
      } catch {
        return
      }
    }
  }

  var scrubberDuration: TimeInterval? {
    guard let duration = item?.duration, duration.isFinite, duration > 0 else { return nil }
    return duration
  }

  func seek(to time: TimeInterval) {
    guard let duration = scrubberDuration else { return }
    let clamped = min(max(time, 0), duration)
    elapsedTime = clamped
    client.seek(clamped)
  }

  func togglePlayerPanel(_ panel: PlayerPanel) {
    playerPanel = playerPanel == panel ? nil : panel
    if playerPanel == .upNext { refreshPlayerModes() }
  }

  func refreshPlayerModes() {
    playbackRoute = client.playbackRoute()
    shuffleMode = client.shuffleMode()
    repeatMode = client.repeatMode()
    upNextSongs = client.upNext()
  }

  func toggleShuffle() {
    let nextMode: MusicShuffleMode = shuffleMode == .on ? .off : .on
    client.setShuffleMode(nextMode)
    refreshPlayerModes()
  }

  func cycleRepeat() {
    let nextMode: MusicRepeatMode
    switch repeatMode {
    case .off: nextMode = .all
    case .all: nextMode = .one
    case .one: nextMode = .off
    }
    client.setRepeatMode(nextMode)
    refreshPlayerModes()
  }

  func playUpNext(_ song: UpNextSong) async {
    do {
      try await client.playUpNext(song.id)
      refreshPlayerModes()
      clearError()
    } catch {
      showError(error.localizedDescription)
    }
  }

  func refreshAuthorization() {
    let wasAuthorized = isAuthorized
    isAuthorized = client.isAuthorized()
    if wasAuthorized && !isAuthorized {
      item = nil
      destination = nil
    }
  }

  func observe() async {
    refreshAuthorization()
    guard isAuthorized else {
      item = nil
      destination = nil
      return
    }
    playbackErrorObservation?.cancel()
    playbackErrorObservation = Task { [weak self] in
      guard let self else { return }
      for await message in client.playbackErrors() {
        guard !Task.isCancelled else { return }
        showError(message)
      }
    }
    for await item in client.nowPlaying() {
      self.item = item
      playbackRoute = client.playbackRoute()
      if playerPanel == .upNext { upNextSongs = client.upNext() }
      if item == nil { destination = nil }
    }
  }

  func togglePlayback() async {
    guard isAuthorized, item != nil else { return }
    do {
      if item?.isPlaying == true {
        try await client.pause()
      } else {
        try await client.play()
      }
      clearError()
    } catch {
      showError(error.localizedDescription)
    }
  }

  func previous() async {
    guard isAuthorized, item != nil else { return }
    do {
      if client.playbackTime() > 3 {
        try await client.seekToStart()
      } else {
        try await client.skipToPrevious()
      }
      clearError()
    } catch {
      showError(error.localizedDescription)
    }
  }

  func next() async {
    guard isAuthorized, item != nil else { return }
    do {
      try await client.skipToNext()
      clearError()
    } catch {
      showError(error.localizedDescription)
    }
  }

  private func showError(_ message: String) {
    errorTask?.cancel()
    errorID = UUID()
    let currentID = errorID
    errorMessage = message
    errorTask = Task { @MainActor in
      do {
        try await clock.sleep(for: .seconds(4))
      } catch {
        return
      }
      guard errorID == currentID else { return }
      errorMessage = nil
    }
  }

  private func clearError() {
    errorTask?.cancel()
    errorTask = nil
    errorMessage = nil
  }
}
