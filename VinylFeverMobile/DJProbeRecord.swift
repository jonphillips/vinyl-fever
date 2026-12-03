import Foundation

struct DJProbeRecord: Codable, Equatable {
  var time: Date
  var event: String
  var device: String
  var arm: DJProbeArm
  var style: DJProbeStyle
  var keepAwake: Bool
  var appState: String
  var catalogID: String? = nil
  var title: String? = nil
  var artist: String? = nil
  var album: String? = nil
  var playbackStatus: String? = nil
  var playbackTime: Double? = nil
  var duration: Double? = nil
  var text: String? = nil
  var delayMilliseconds: Int? = nil
  var durationMilliseconds: Int? = nil
  var wasCutOff: Bool? = nil
  var voice: String? = nil
  var voiceIdentifier: String? = nil
  var voiceQuality: String? = nil
  var rate: Float? = nil
  var songCount: Int? = nil
  var batteryLevel: Double? = nil
  var outputs: [String]? = nil
  var reason: String? = nil
  var songCountTotal: Int? = nil
  var announcementCount: Int? = nil
  var heartbeatCount: Int? = nil
  var batchNumber: Int? = nil
  var repeatMode: String? = nil
  var shuffleMode: String? = nil
  var `where`: String? = nil
  var error: String? = nil
  var previousWriteFailure: Failure? = nil

  struct Failure: Codable, Equatable { var time: Date; var error: String }

  private enum CodingKeys: String, CodingKey {
    case time, event, device, arm, style, keepAwake, appState, catalogID, title, artist, album
    case playbackStatus, playbackTime, duration, text, delayMilliseconds, durationMilliseconds, wasCutOff
    case voice, voiceIdentifier, voiceQuality, rate, songCount, batteryLevel, outputs, reason, songCountTotal, announcementCount
    case heartbeatCount, batchNumber, repeatMode, shuffleMode, `where`, error, previousWriteFailure
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(time, forKey: .time); try values.encode(event, forKey: .event)
    try values.encode(device, forKey: .device); try values.encode(arm, forKey: .arm)
    try values.encode(style, forKey: .style); try values.encode(keepAwake, forKey: .keepAwake)
    try values.encode(appState, forKey: .appState)
    try values.encodeIfPresent(catalogID, forKey: .catalogID); try values.encodeIfPresent(title, forKey: .title)
    try values.encodeIfPresent(artist, forKey: .artist); try values.encodeIfPresent(album, forKey: .album)
    try values.encodeIfPresent(playbackStatus, forKey: .playbackStatus); try values.encodeIfPresent(playbackTime, forKey: .playbackTime)
    try values.encodeIfPresent(duration, forKey: .duration)
    try values.encodeIfPresent(text, forKey: .text); try values.encodeIfPresent(delayMilliseconds, forKey: .delayMilliseconds)
    try values.encodeIfPresent(durationMilliseconds, forKey: .durationMilliseconds); try values.encodeIfPresent(wasCutOff, forKey: .wasCutOff)
    try values.encodeIfPresent(voice, forKey: .voice); try values.encodeIfPresent(voiceIdentifier, forKey: .voiceIdentifier)
    try values.encodeIfPresent(voiceQuality, forKey: .voiceQuality); try values.encodeIfPresent(rate, forKey: .rate)
    try values.encodeIfPresent(songCount, forKey: .songCount)
    try values.encodeIfPresent(batteryLevel, forKey: .batteryLevel); try values.encodeIfPresent(outputs, forKey: .outputs)
    try values.encodeIfPresent(reason, forKey: .reason); try values.encodeIfPresent(songCountTotal, forKey: .songCountTotal)
    try values.encodeIfPresent(announcementCount, forKey: .announcementCount); try values.encodeIfPresent(heartbeatCount, forKey: .heartbeatCount)
    try values.encodeIfPresent(batchNumber, forKey: .batchNumber)
    try values.encodeIfPresent(repeatMode, forKey: .repeatMode); try values.encodeIfPresent(shuffleMode, forKey: .shuffleMode)
    try values.encodeIfPresent(`where`, forKey: .where); try values.encodeIfPresent(error, forKey: .error)
    try values.encodeIfPresent(previousWriteFailure, forKey: .previousWriteFailure)
  }

  static func encodeLine(_ record: Self) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(record)
    data.append(0x0A)
    return data
  }
}
