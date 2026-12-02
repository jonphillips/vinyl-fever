import Dependencies
import DependenciesMacros
import Foundation
import Network
import Observation

@DependencyClient
struct NetworkPathClient {
  var isOnline: @Sendable () -> Bool = { true }
  var updates: @Sendable () -> AsyncStream<Bool> = { AsyncStream { _ in } }
}

// `DependencyKey`, not `TestDependencyKey`: a live context reads `liveValue` only through a
// `DependencyKey` conformance, and otherwise falls back to `testValue`, which is always online.
private enum NetworkPathClientKey: DependencyKey {
  static let liveValue = NetworkPathMonitor.shared.client
  static let testValue = NetworkPathClient(
    isOnline: { true },
    updates: { AsyncStream { $0.yield(true) } }
  )
  static let previewValue = testValue
}

extension DependencyValues {
  var networkPathClient: NetworkPathClient {
    get { self[NetworkPathClientKey.self] }
    set { self[NetworkPathClientKey.self] = newValue }
  }
}

@MainActor
@Observable
final class ConnectivityModel {
  private(set) var isOnline = true

  @ObservationIgnored @Dependency(\.networkPathClient) private var network

  func observe() async {
    for await isOnline in network.updates() {
      self.isOnline = isOnline
    }
  }
}

private final class NetworkPathMonitor: @unchecked Sendable {
  static let shared = NetworkPathMonitor()

  private let monitor = NWPathMonitor()
  private let queue = DispatchQueue(label: "com.jonphillips.vinylfever.network-path")
  private let lock = NSLock()
  private var online = true
  private var continuations: [UUID: AsyncStream<Bool>.Continuation] = [:]

  private init() {
    monitor.pathUpdateHandler = { [weak self] path in
      self?.setOnline(path.status == .satisfied)
    }
    monitor.start(queue: queue)
  }

  var client: NetworkPathClient {
    NetworkPathClient(
      isOnline: { [weak self] in self?.currentValue ?? true },
      updates: { [weak self] in self?.makeUpdates() ?? AsyncStream { _ in } }
    )
  }

  private var currentValue: Bool {
    lock.lock()
    defer { lock.unlock() }
    return online
  }

  private func makeUpdates() -> AsyncStream<Bool> {
    let id = UUID()
    return AsyncStream { continuation in
      lock.lock()
      continuations[id] = continuation
      let current = online
      continuation.yield(current)
      lock.unlock()
      continuation.onTermination = { [weak self] _ in self?.removeContinuation(id) }
    }
  }

  private func setOnline(_ isOnline: Bool) {
    lock.lock()
    guard online != isOnline else {
      lock.unlock()
      return
    }
    online = isOnline
    let activeContinuations = Array(continuations.values)
    lock.unlock()
    for continuation in activeContinuations { continuation.yield(isOnline) }
  }

  private func removeContinuation(_ id: UUID) {
    lock.lock()
    continuations[id] = nil
    lock.unlock()
  }
}
