import Dependencies
import DependenciesMacros
import Foundation
import VinylFeverNotes

struct LyricsQuery: Equatable, Sendable {
  var title: String
  var artist: String
  var album: String?
  var duration: TimeInterval?
}

@DependencyClient
struct LyricsClient: Sendable {
  var lookup: @Sendable (LyricsQuery) async throws -> LRCLIBRecord?
}

extension LyricsClient: TestDependencyKey {
  static var testValue: Self { Self() }
}

private enum LyricsClientKey: DependencyKey {
  static let liveValue = LyricsClient(lookup: Self.lookup)

  private static func lookup(_ query: LyricsQuery) async throws -> LRCLIBRecord? {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    let session = URLSession(configuration: configuration)
    let duration = query.duration.flatMap { $0.isFinite && (1...3600).contains($0) ? Int($0.rounded()) : nil }
    var getComponents = URLComponents(string: "https://lrclib.net/api/get")!
    getComponents.queryItems = [
      URLQueryItem(name: "track_name", value: query.title),
      URLQueryItem(name: "artist_name", value: query.artist),
    ]
    if let album = query.album { getComponents.queryItems?.append(URLQueryItem(name: "album_name", value: album)) }
    if let duration { getComponents.queryItems?.append(URLQueryItem(name: "duration", value: String(duration))) }

    let response: (Data, URLResponse)
    do {
      response = try await request(getComponents.url!, session: session)
    } catch let error as HTTPStatusError where error.status == 404 {
      return try await search(query, session: session)
    }
    guard let http = response.1 as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard (200..<300).contains(http.statusCode) else { throw HTTPStatusError(status: http.statusCode) }
    let record = try JSONDecoder().decode(LRCLIBRecord.self, from: response.0)
    return hasLyrics(record) ? record : nil
  }

  private static func search(_ query: LyricsQuery, session: URLSession) async throws -> LRCLIBRecord? {
    var components = URLComponents(string: "https://lrclib.net/api/search")!
    components.queryItems = [URLQueryItem(name: "track_name", value: query.title),
      URLQueryItem(name: "artist_name", value: query.artist)]
    let (data, response) = try await request(components.url!, session: session)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw HTTPStatusError(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    let records = try JSONDecoder().decode([LRCLIBRecord].self, from: data)
    guard let record = LyricsMatch.best(records, title: query.title, artist: query.artist, duration: query.duration),
      hasLyrics(record) else { return nil }
    return record
  }

  private static func request(_ url: URL, session: URLSession) async throws -> (Data, URLResponse) {
    var request = URLRequest(url: url)
    request.setValue("VinylFever/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown") (personal iOS app)", forHTTPHeaderField: "User-Agent")
    var attempt = 0
    while true {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse else { return (data, response) }
      if (http.statusCode == 429 || http.statusCode == 503), attempt == 0 {
        attempt += 1
        let seconds = retryDelay(http.value(forHTTPHeaderField: "Retry-After"))
        try await Task.sleep(for: .seconds(seconds))
        continue
      }
      guard (200..<300).contains(http.statusCode) || http.statusCode == 404 else {
        throw HTTPStatusError(status: http.statusCode)
      }
      if http.statusCode == 404 { throw HTTPStatusError(status: 404) }
      return (data, response)
    }
  }

  private static func hasLyrics(_ record: LRCLIBRecord) -> Bool {
    record.instrumental || hasText(record.syncedLyrics) || hasText(record.plainLyrics)
  }

  private static func hasText(_ value: String?) -> Bool {
    guard let value else { return false }
    return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private static func retryDelay(_ value: String?) -> TimeInterval {
    guard let value else { return 0 }
    if let seconds = TimeInterval(value) { return min(5, max(0, seconds)) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
    return min(5, max(0, formatter.date(from: value)?.timeIntervalSinceNow ?? 0))
  }

  private struct HTTPStatusError: Error { var status: Int }
}

extension DependencyValues {
  var lyricsClient: LyricsClient {
    get { self[LyricsClientKey.self] }
    set { self[LyricsClientKey.self] = newValue }
  }
}
