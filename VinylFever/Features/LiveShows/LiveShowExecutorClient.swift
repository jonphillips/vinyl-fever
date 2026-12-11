import Dependencies
import DependenciesMacros
import Foundation
import SQLiteData
import VinylFeverCore

@DependencyClient
struct LiveShowExecutorClient: Sendable {
  var apply: @Sendable (ApplyPlan, AudioToolPaths) async throws -> ApplyResult
  var convert: @Sendable (ConversionPlan, AudioToolPaths) async throws -> ConversionResult
  var verify: @Sendable (ConversionPlan, AudioToolPaths) async throws -> VerificationResult
  var musicWatchFolder: @Sendable () throws -> URL
  var importToLibrary: @Sendable (ConversionPlan, URL) async throws -> ImportResult
  var readMusicLibrary: @Sendable (MusicAlbumReadRequest) async throws -> [ImportedTrackRef]
}

extension LiveShowExecutorClient: TestDependencyKey {
  static let testValue = Self()
}

extension LiveShowExecutorClient: DependencyKey {
  static let liveValue = Self(
    apply: { try await ApplyExecutor().apply($0, toolPaths: $1) },
    convert: { try await ConversionExecutor().convert($0, toolPaths: $1) },
    verify: { try await VerificationExecutor().verify($0, toolPaths: $1) },
    musicWatchFolder: { try LiveMusicLibraryReader().watchFolder() },
    importToLibrary: { try await LibraryImportExecutor().importToLibrary($0, watchFolder: $1) },
    readMusicLibrary: { try await LiveMusicLibraryReader().read($0) }
  )
}

private struct LiveMusicLibraryReader: Sendable {
  @Dependency(\.musicAppClient) private var musicAppClient

  func read(_ request: MusicAlbumReadRequest) async throws -> [ImportedTrackRef] {
    try await musicAppClient.readAlbumTracks(request)
  }

  func watchFolder() throws -> URL {
    @Dependency(\.defaultDatabase) var database
    let settings = (try? database.read { db in try AppSetting.find(AppSetting.singletonID).fetchOne(db) }) ?? nil
    guard let url = settings?.musicWatchFolderURL else { throw MusicImportSetupError.notConfigured }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory), isDirectory.boolValue else {
      throw MusicImportSetupError.missing(url)
    }
    guard FileManager.default.isWritableFile(atPath: url.path(percentEncoded: false)) else {
      throw MusicImportSetupError.notWritable(url)
    }
    return url
  }
}

extension DependencyValues {
  var liveShowExecutorClient: LiveShowExecutorClient {
    get { self[LiveShowExecutorClient.self] }
    set { self[LiveShowExecutorClient.self] = newValue }
  }
}
