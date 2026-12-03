import Foundation

struct DJProbeLogWriter {
  var defaults: UserDefaults = .standard
  var appendData: (Data, URL) throws -> Void = ProbeLogWriter.append

  func write(_ source: DJProbeRecord, to url: URL) throws -> DJProbeRecord {
    var record = source
    if let data = defaults.data(forKey: "m27-s0-previous-write-failure") {
      let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
      record.previousWriteFailure = try? decoder.decode(DJProbeRecord.Failure.self, from: data)
    }
    do {
      try appendData(DJProbeRecord.encodeLine(record), url)
      defaults.removeObject(forKey: "m27-s0-previous-write-failure")
      return record
    } catch {
      let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
      if let data = try? encoder.encode(DJProbeRecord.Failure(time: record.time, error: error.localizedDescription)) {
        defaults.set(data, forKey: "m27-s0-previous-write-failure")
      }
      throw error
    }
  }
}
