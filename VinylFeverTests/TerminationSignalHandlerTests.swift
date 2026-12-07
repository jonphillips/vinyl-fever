import Testing

@testable import VinylFever

struct TerminationSignalHandlerTests {
  @Test("SIGTERM handling is enabled for the GUI launch only")
  func guiLaunchInstallsHandlerAndPollLaunchSkipsIt() {
    #expect(shouldInstallTerminationSignalHandler(arguments: ["VinylFever"]))
    #expect(!shouldInstallTerminationSignalHandler(arguments: ["VinylFever", "--poll-listening"]))
  }
}
