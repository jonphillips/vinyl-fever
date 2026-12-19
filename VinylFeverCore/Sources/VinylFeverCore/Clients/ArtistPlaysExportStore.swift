import Dependencies
import DependenciesMacros
import VinylFeverListening

@DependencyClient
public struct ArtistPlaysExportStore: Sendable {
  public var write: @Sendable (_ document: ArtistPlaysDocument) async throws -> Void
}

extension ArtistPlaysExportStore: TestDependencyKey {
  public static var testValue: Self { Self(write: { _ in }) }
}

extension ArtistPlaysExportStore: DependencyKey {
  public static var liveValue: Self {
    Self(write: { document in
      try ArtistPlaysFile.write(document, root: VinylFeverListeningPaths.iCloudRoot)
    })
  }
}

extension DependencyValues {
  public var artistPlaysExportStore: ArtistPlaysExportStore {
    get { self[ArtistPlaysExportStore.self] }
    set { self[ArtistPlaysExportStore.self] = newValue }
  }
}
