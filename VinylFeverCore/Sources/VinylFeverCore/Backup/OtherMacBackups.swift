import Foundation

public struct OtherMacBackup: Equatable, Identifiable, Sendable {
  public var host: String
  public var date: String
  public var url: URL

  public init(host: String, date: String, url: URL) {
    self.host = host
    self.date = date
    self.url = url
  }

  public var id: String { host }
}

public enum OtherMacBackups {
  public static func list(iCloudBackupRoot: URL, thisHost: String) throws -> [OtherMacBackup] {
    let manager = FileManager.default
    guard manager.fileExists(atPath: iCloudBackupRoot.path) else { return [] }
    let ownFolder = DailyBackup.hostFolderName(thisHost)
    let folders = try manager.contentsOfDirectory(at: iCloudBackupRoot, includingPropertiesForKeys: [.isDirectoryKey])
    return folders.compactMap { folder in
      guard folder.lastPathComponent != ownFolder,
        let values = try? folder.resourceValues(forKeys: [.isDirectoryKey]), values.isDirectory == true,
        let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
      else { return nil }
      let dated = files.compactMap { file -> (String, URL)? in
        let name = file.lastPathComponent
        guard name.hasPrefix("VinylFever-"), name.hasSuffix(".sqlite") else { return nil }
        let date = String(name.dropFirst("VinylFever-".count).dropLast(".sqlite".count))
        guard isDay(date), (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return (date, file)
      }.sorted { $0.0 > $1.0 }
      guard let newest = dated.first else { return nil }
      return OtherMacBackup(host: folder.lastPathComponent, date: newest.0, url: newest.1)
    }.sorted { $0.host.localizedStandardCompare($1.host) == .orderedAscending }
  }

  private static func isDay(_ value: String) -> Bool {
    guard value.count == 10 else { return false }
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.calendar = Calendar(identifier: .gregorian)
    parser.timeZone = TimeZone(secondsFromGMT: 0)
    parser.dateFormat = "yyyy-MM-dd"
    return parser.date(from: value).map { parser.string(from: $0) == value } ?? false
  }
}
