import Testing
@testable import VinylFeverMobile

struct DJVoiceOutputTests {
  @Test func defaultAndUnknownValuesUseTheOwnSession() {
    #expect(DJVoiceOutput.stored(nil) == .own)
    #expect(DJVoiceOutput.stored("future-value") == .own)
  }
}
