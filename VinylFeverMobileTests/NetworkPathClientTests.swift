import Dependencies
import Testing
@testable import VinylFeverMobile

struct NetworkPathClientTests {
  @Test @MainActor
  func connectivityModelAppliesInitialValueAndChanges() async {
    let (stream, continuation) = AsyncStream<Bool>.makeStream()
    let model = withDependencies({ dependencies in
      dependencies.networkPathClient.updates = { stream }
    }) { ConnectivityModel() }

    let observation = Task { await model.observe() }
    continuation.yield(true)
    continuation.yield(false)
    while model.isOnline { await Task.yield() }
    #expect(!model.isOnline)
    continuation.yield(true)
    continuation.finish()
    await observation.value

    #expect(model.isOnline)
  }
}
