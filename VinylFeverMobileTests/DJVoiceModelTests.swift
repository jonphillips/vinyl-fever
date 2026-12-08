import Dependencies
import Foundation
import Testing
@testable import VinylFeverMobile

@MainActor
struct DJVoiceModelTests {
  @Test func readsVoiceOptionsAndPreviewsTheChosenVoiceAndRate() async {
    let option = DJVoice(id: "voice-1", name: "Zoe", region: "US", quality: .premium)
    var spoken: (String, Bool, String?, Float)?
    let model = withDependencies({ dependencies in
      dependencies.djSpeechClient.voices = { [option] }
      dependencies.djSpeechClient.speak = { text, sharedSession, identifier, rate in
        spoken = (text, sharedSession, identifier, rate)
        return .init(voice: "Zoe", startedAt: Date(), durationMilliseconds: 0, wasCutOff: false)
      }
    }) { DJVoiceModel() }

    model.refreshVoices()
    model.previewVoice(identifier: option.id, rate: 0.54)
    for _ in 0..<20 where spoken == nil { await Task.yield() }

    #expect(model.voiceOptions == [option])
    #expect(spoken?.0 == "This is a preview of your DJ voice.")
    #expect(spoken?.1 == false)
    #expect(spoken?.2 == option.id)
    #expect(spoken?.3 == 0.54)
  }
}
