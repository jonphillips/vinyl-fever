import Foundation
import Testing
@testable import VinylFeverMobile

struct DJProbeRecordTests {
  @Test func eventJSONLinesMatchGoldenFixtures() throws {
    let date = Date(timeIntervalSince1970: 0)
    let base = DJProbeRecord(time: date, event: "start", device: "iPhone", arm: .music,
      style: .overIntro, keepAwake: true, appState: "active")
    let fixtures: [(DJProbeRecord, String)] = [
      (base, #"{"appState":"active","arm":"music","device":"iPhone","event":"start","keepAwake":true,"style":"overIntro","time":"1970-01-01T00:00:00Z"}"#),
      (record(base, event: "songChange", catalogID: "123", title: "Song", artist: "Artist", album: "Record", playbackStatus: "playing", playbackTime: 1.5), #"{"album":"Record","appState":"active","arm":"music","artist":"Artist","catalogID":"123","device":"iPhone","event":"songChange","keepAwake":true,"playbackStatus":"playing","playbackTime":1.5,"style":"overIntro","time":"1970-01-01T00:00:00Z","title":"Song"}"#),
      (record(base, event: "announced", text: "Song, by Artist.", delayMilliseconds: 200, durationMilliseconds: 900,
        wasCutOff: false, voice: "Alex", voiceIdentifier: "com.apple.voice.enhanced.en-US.Ava", voiceQuality: "enhanced", rate: 0.55),
        #"{"appState":"active","arm":"music","delayMilliseconds":200,"device":"iPhone","durationMilliseconds":900,"event":"announced","keepAwake":true,"rate":0.55,"style":"overIntro","text":"Song, by Artist.","time":"1970-01-01T00:00:00Z","voice":"Alex","voiceIdentifier":"com.apple.voice.enhanced.en-US.Ava","voiceQuality":"enhanced","wasCutOff":false}"#),
      (record(base, event: "heartbeat", catalogID: "123", playbackStatus: "playing", playbackTime: 30), #"{"appState":"active","arm":"music","catalogID":"123","device":"iPhone","event":"heartbeat","keepAwake":true,"playbackStatus":"playing","playbackTime":30,"style":"overIntro","time":"1970-01-01T00:00:00Z"}"#),
      (record(base, event: "interruption", reason: "began: unknown"), #"{"appState":"active","arm":"music","device":"iPhone","event":"interruption","keepAwake":true,"reason":"began: unknown","style":"overIntro","time":"1970-01-01T00:00:00Z"}"#),
      (record(base, event: "routeChange", outputs: ["headphones"]), #"{"appState":"active","arm":"music","device":"iPhone","event":"routeChange","keepAwake":true,"outputs":["headphones"],"style":"overIntro","time":"1970-01-01T00:00:00Z"}"#),
      (record(base, event: "error", where: "start", error: "failed"), #"{"appState":"active","arm":"music","device":"iPhone","error":"failed","event":"error","keepAwake":true,"style":"overIntro","time":"1970-01-01T00:00:00Z","where":"start"}"#),
      (record(base, event: "stop", batteryLevel: 0.8, songCountTotal: 2, announcementCount: 2, heartbeatCount: 1), #"{"announcementCount":2,"appState":"active","arm":"music","batteryLevel":0.8,"device":"iPhone","event":"stop","heartbeatCount":1,"keepAwake":true,"songCountTotal":2,"style":"overIntro","time":"1970-01-01T00:00:00Z"}"#),
    ]
    for (record, expected) in fixtures {
      let encoded = String(decoding: try DJProbeRecord.encodeLine(record).dropLast(), as: UTF8.self)
      #expect(encoded == expected)
    }
  }

  private func record(_ base: DJProbeRecord, event: String, catalogID: String? = nil,
    title: String? = nil, artist: String? = nil, album: String? = nil,
    playbackStatus: String? = nil, playbackTime: Double? = nil, text: String? = nil,
    delayMilliseconds: Int? = nil, durationMilliseconds: Int? = nil, wasCutOff: Bool? = nil,
    voice: String? = nil, voiceIdentifier: String? = nil, voiceQuality: String? = nil, rate: Float? = nil,
    batteryLevel: Double? = nil, outputs: [String]? = nil,
    reason: String? = nil, songCountTotal: Int? = nil, announcementCount: Int? = nil,
    heartbeatCount: Int? = nil, where: String? = nil, error: String? = nil) -> DJProbeRecord {
    DJProbeRecord(time: base.time, event: event, device: base.device, arm: base.arm, style: base.style,
      keepAwake: base.keepAwake, appState: base.appState, catalogID: catalogID, title: title,
      artist: artist, album: album, playbackStatus: playbackStatus, playbackTime: playbackTime,
      text: text, delayMilliseconds: delayMilliseconds, durationMilliseconds: durationMilliseconds,
      wasCutOff: wasCutOff, voice: voice, voiceIdentifier: voiceIdentifier, voiceQuality: voiceQuality, rate: rate,
      batteryLevel: batteryLevel, outputs: outputs, reason: reason,
      songCountTotal: songCountTotal, announcementCount: announcementCount, heartbeatCount: heartbeatCount,
      where: `where`, error: error)
  }
}
