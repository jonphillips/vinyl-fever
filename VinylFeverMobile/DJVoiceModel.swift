import Dependencies
import Observation

@MainActor
@Observable
final class DJVoiceModel {
  private(set) var voiceOptions: [DJVoice] = []
  @ObservationIgnored @Dependency(\.djSpeechClient) private var speech

  func refreshVoices() { voiceOptions = speech.voices() }

  func usePersonalVoice() async {
    guard await speech.requestPersonalVoice() else { return }
    refreshVoices()
  }

  func previewVoice(identifier: String?, rate: Float) {
    Task { _ = await speech.speak("This is a preview of your DJ voice.", false, identifier, rate) }
  }
}
