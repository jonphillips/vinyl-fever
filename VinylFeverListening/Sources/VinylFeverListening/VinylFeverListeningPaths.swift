import Foundation

public enum VinylFeverListeningPaths {
  public static let iCloudRoot = URL(fileURLWithPath: NSHomeDirectory())
    .appendingPathComponent(
      "Library/Mobile Documents/iCloud~com~jonphillips~platform/Documents/Vinyl Fever",
      isDirectory: true
    )
}
