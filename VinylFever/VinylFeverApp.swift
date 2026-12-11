import AppKit
import Darwin
import Dependencies
import Foundation
import MusicKit
import os
import SQLiteData
import Sharing
import SwiftUI
import VinylFeverCore
import VinylFeverAppleMusicLive
import VinylFeverListening

private let listeningLogger = Logger(subsystem: "com.jonphillips.vinylfever", category: "listening-poller")
private let backupLogger = Logger(subsystem: "com.jonphillips.vinylfever", category: "daily-backup")

@main
enum VinylFeverMain {
  @MainActor
  static func main() async {
    @Dependency(\.context) var context
    if CommandLine.arguments.contains("--poll-listening") {
      do {
        try prepareVinylFeverDependencies(includeDatabase: false, context: context)
      } catch {
        listeningLogger.error("Listening poll could not initialize: \(ListeningErrorDescription.describe(error), privacy: .public)")
        exit(EXIT_FAILURE)
      }
      var pollFailed = false
      do {
        let result = try await ListeningPoller().pollOnce()
        if case let .fetched(fetch) = result, fetch.outcome == .failed {
          listeningLogger.error("Listening poll recorded failure: \(fetch.error ?? "Unknown error", privacy: .public)")
          pollFailed = true
        }
      } catch {
        listeningLogger.error("Listening poll could not write to iCloud: \(ListeningErrorDescription.describe(error), privacy: .public)")
        pollFailed = true
      }
      await StagedPlaylistAutoCreator().processInbox()
      await PlaylistReviewAlertSender().sendPendingAlerts()
      await PlaylistReviewAlertSender().sendMissedWeeklyAlertIfNeeded()
      if shouldRunDailyBackup(in: context) {
        await Task.detached(priority: .utility) { runDailyBackup() }.value
      }
      if pollFailed { exit(EXIT_FAILURE) }
      return
    }
    TerminationSignalHandler.installIfNeeded(arguments: CommandLine.arguments)
    if context == .live, await openInstalledCopyIfRunningBuildIsStale() { return }
    let legacyPath = VinylFeverDatabase.legacyDatabaseURL.path(percentEncoded: false)
    let databasePath = VinylFeverDatabase.liveDatabaseURL.path(percentEncoded: false)
    if context == .live,
      VinylFeverDatabase.needsLegacyAdoption(legacyPath: legacyPath, newPath: databasePath),
      anotherRegularVinylFeverCopyIsRunning()
    {
      showStartupAlert("Quit the other copy of Vinyl Fever, then open this one again.")
      return
    }
    do {
      try prepareVinylFeverDependencies(includeDatabase: true, context: context)
    } catch {
      showStartupAlert(error.localizedDescription)
      return
    }
    if shouldRunDailyBackup(in: context) {
      Task.detached(priority: .utility) { runDailyBackup() }
    }
    VinylFeverWindow.main()
  }
}

func shouldInstallTerminationSignalHandler(arguments: [String]) -> Bool {
  !arguments.contains("--poll-listening")
}

@MainActor
private enum TerminationSignalHandler {
  private static var source: DispatchSourceSignal?

  static func installIfNeeded(arguments: [String]) {
    guard shouldInstallTerminationSignalHandler(arguments: arguments) else { return }
    signal(SIGTERM, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    source.setEventHandler {
      MainActor.assumeIsolated {
        NSApplication.shared.terminate(nil)
      }
    }
    source.resume()
    self.source = source
  }
}

func shouldRunDailyBackup(in context: DependencyContext) -> Bool {
  context == .live
}

private func runDailyBackup() {
  let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  let dailyRoot = DailyBackup.dailyRoot(in: support)
  let iCloudRoot = VinylFeverListeningPaths.iCloudRoot
  let input = DailyBackupInput(
    databaseURL: VinylFeverDatabase.liveDatabaseURL,
    dailyRoot: dailyRoot,
    iCloudRoot: iCloudRoot,
    processedInboxRoot: support.appending(path: "VinylFever/PlaylistInbox/Processed", directoryHint: .isDirectory),
    iCloudDatabaseBackupRoot: iCloudRoot.appending(path: "Backups", directoryHint: .isDirectory),
    host: ListeningStore.liveHostName(),
    build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
  )
  do {
    switch try DailyBackup.make(input) {
    case .created(let date, let bytes, let warnings):
      backupLogger.info("Created daily backup \(date, privacy: .public), \(bytes, privacy: .public) bytes, \(warnings.count, privacy: .public) warnings")
    case .alreadyExists:
      break
    case .anotherRunIsActive:
      backupLogger.info("Daily backup skipped because another run holds the lock")
    }
  } catch {
    try? DailyBackup.recordFailure(error.localizedDescription, in: dailyRoot)
    backupLogger.error("Daily backup failed: \(error.localizedDescription, privacy: .public)")
  }
}

@MainActor
private func openInstalledCopyIfRunningBuildIsStale() async -> Bool {
  let runningURL = Bundle.main.bundleURL
  let installedURL = URL(fileURLWithPath: "/Applications/VinylFever.app", isDirectory: true)
  let installedExists = FileManager.default.fileExists(atPath: installedURL.path)
  let runningDate = InstalledBuildCheck.buildDate(in: runningURL)
  let installedDate = installedExists ? InstalledBuildCheck.buildDate(in: installedURL) : nil
  guard case let .olderThanInstalled(installedDate) = InstalledBuildCheck.result(
    runningBundleURL: runningURL,
    runningBuildDate: runningDate,
    installedBundleURL: installedExists ? installedURL : nil,
    installedBuildDate: installedDate
  ) else { return false }

  let formatter = DateFormatter()
  formatter.dateStyle = .medium
  formatter.timeStyle = .short
  let application = NSApplication.shared
  application.setActivationPolicy(.regular)
  application.activate(ignoringOtherApps: true)
  let alert = NSAlert()
  alert.alertStyle = .warning
  alert.messageText = "This copy of Vinyl Fever was built \(formatter.string(from: runningDate ?? .distantPast)), and the one in Applications was built \(formatter.string(from: installedDate)). Open the installed copy?"
  alert.addButton(withTitle: "Open Installed Copy")
  alert.addButton(withTitle: "Keep This Copy")
  alert.buttons.first?.keyEquivalent = "\r"
  guard alert.runModal() == .alertFirstButtonReturn else { return false }

  let installedPath = installedURL.resolvingSymlinksInPath().standardizedFileURL
  let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever"
  let currentApplication = NSRunningApplication.current
  if let installedApplication = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
    .first(where: {
      !$0.isEqual(currentApplication)
        && $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == installedPath
    })
  {
    _ = installedApplication.activate(options: [])
    return true
  }

  let configuration = NSWorkspace.OpenConfiguration()
  configuration.createsNewApplicationInstance = true
  do {
    _ = try await NSWorkspace.shared.openApplication(at: installedURL, configuration: configuration)
    return true
  } catch {
    listeningLogger.error("Could not open installed Vinyl Fever: \(error.localizedDescription, privacy: .public)")
    return false
  }
}

private struct VinylFeverWindow: App {
  @State private var model: AppModel
  @Shared(.appStorage("liveShowsInspectorPresented")) private var isLiveShowInspectorPresented = true
  @NSApplicationDelegateAdaptor(VinylFeverAppDelegate.self) private var appDelegate
  @Environment(\.openWindow) private var openWindow

  init() {
    _model = State(initialValue: AppModel())
  }

  var body: some Scene {
    WindowGroup {
      AppShellView(model: model)
        .onAppear {
          appDelegate.openShowFolder = { url in
            model.selectedSection = .liveShows
            Task { await model.liveShow.scanShowFolder(at: url) }
          }
          appDelegate.openPendingFolders()
        }
    }
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Open Show Folder…") { openShowFolderPanel { url in
          model.selectedSection = .liveShows
          Task { await model.liveShow.scanShowFolder(at: url) }
        } }
        .keyboardShortcut("o", modifiers: .command)
        Menu("Open Recent") {
          let recent = model.liveShow.recentShowFolders()
          if recent.isEmpty {
            Text("No Recent Shows").disabled(true)
          } else {
            ForEach(recent, id: \.path) { url in
              Button(url.lastPathComponent) {
                model.selectedSection = .liveShows
                Task { await model.liveShow.scanShowFolder(at: url) }
              }
            }
          }
          Divider()
          Button("Clear Menu") { model.liveShow.clearRecentShowFolders() }
            .disabled(recent.isEmpty)
        }
      }
      CommandMenu("Show") {
        Button("Import to Music") { model.liveShow.request(.importToMusic) }
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!model.liveShow.primaryAction.enabled || !(model.liveShow.phase == .review || model.liveShow.phase == .filesReady))
        Button("Build Files Only…") { model.liveShow.request(.buildFilesOnly) }
          .disabled(!model.liveShow.buildFilesAction.enabled)
        Button("Try Again") { model.liveShow.request(.tryAgain) }
          .disabled(model.liveShow.primaryAction.title != "Try Again" || !model.liveShow.primaryAction.enabled)
        Button("Check Music Again") { model.liveShow.request(.checkMusicAgain) }
          .disabled(model.liveShow.primaryAction.title != "Check Music Again" || !model.liveShow.primaryAction.enabled)
        Button("Read Setlist Again") { model.liveShow.request(.readSetlistAgain) }
          .disabled(model.liveShow.scannedShowFolder == nil || model.liveShow.isRunActive)
        Button("Use Filenames as Titles") { model.liveShow.request(.useFilenamesAsTitles) }
          .disabled(model.liveShow.scannedShowFolder == nil || model.liveShow.isRunActive)
        Button("Show in Finder") { model.liveShow.request(.showInFinder) }
          .keyboardShortcut("r", modifiers: [.shift, .command])
          .disabled(model.liveShow.scannedShowFolder == nil)
        Button("Clean Up & Close…") { model.liveShow.request(.cleanUpAndClose) }
          .disabled(model.liveShow.primaryAction.title != "Clean Up & Close…" || !model.liveShow.primaryAction.enabled)
        Button("Close Show") { model.liveShow.request(.closeShow) }
          .disabled(model.liveShow.scannedShowFolder == nil || model.liveShow.isRunActive)
      }
      CommandGroup(after: .sidebar) {
        Toggle("Show Inspector", isOn: Binding($isLiveShowInspectorPresented))
          .keyboardShortcut("i", modifiers: [.command, .option])
      }
      CommandGroup(after: .windowArrangement) {
        Button("Run History") { openWindow(id: "run-history") }
      }
    }

    Settings {
      SettingsView(model: model)
    }

    Window("Run History", id: "run-history") {
      RunHistoryWindow()
    }
    .defaultSize(width: 900, height: 600)
  }
}

@MainActor
private final class VinylFeverAppDelegate: NSObject, NSApplicationDelegate {
  var openShowFolder: ((URL) -> Void)?
  private var pendingFolders: [URL] = []

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let folder = urls.first(where: { url in
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }) else { return }
    guard let openShowFolder else {
      pendingFolders.append(folder)
      return
    }
    openShowFolder(folder)
  }

  func openPendingFolders() {
    let folders = pendingFolders
    pendingFolders = []
    folders.forEach { openShowFolder?($0) }
  }
}

@MainActor
private func openShowFolderPanel(open: (URL) -> Void) {
  let panel = NSOpenPanel()
  panel.allowsMultipleSelection = false
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.canCreateDirectories = false
  panel.prompt = "Open"
  if panel.runModal() == .OK, let url = panel.url { open(url) }
}

@MainActor
private func anotherRegularVinylFeverCopyIsRunning() -> Bool {
  let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.jonphillips.vinylfever"
  let currentProcessID = ProcessInfo.processInfo.processIdentifier
  return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
    .contains { $0.processIdentifier != currentProcessID && $0.activationPolicy == .regular }
}

@MainActor
private func showStartupAlert(_ message: String) {
  let application = NSApplication.shared
  application.setActivationPolicy(.regular)
  application.activate(ignoringOtherApps: true)
  let alert = NSAlert()
  alert.alertStyle = .critical
  alert.messageText = message
  alert.runModal()
}

private func prepareVinylFeverDependencies(includeDatabase: Bool, context: DependencyContext) throws {
  if includeDatabase, context == .live {
    do { try LibrarySnapshotStore.liveValue.repairAliasesMirror() }
    catch { listeningLogger.error("Artist alias mirror repair failed: \(error.localizedDescription, privacy: .public)") }
  }
  let database: (any DatabaseWriter)?
  if includeDatabase {
    database = try VinylFeverDatabase.open()
  } else {
    database = nil
  }
  prepareDependencies {
    $0.listeningStore = .liveValue
    $0.recentlyPlayedClient = .liveValue
    if installsLiveTasteClients(context) {
      $0.newMusicCatalogClient = .liveValue
      $0.appleMusicCatalogClient = .liveValue
      $0.catalogMatchResolver = .liveValue
      $0.playlistCreationClient = .liveValue
      $0.playlistInboxClient = .liveValue
      $0.librarySnapshotStore = .liveValue
      $0.stagedPlaylistRouteClient = .liveValue
      $0.playlistAlertClient = .liveValue
      $0.tasteCurationClient = TasteCurationClient(append: { change, host, folder in
        try TasteCurationLog.append(change, host: host, folder: folder)
      })
    }
    $0.listeningAuthorizationClient = .liveValue
    if let database {
      $0.defaultDatabase = database
      $0.scriptClient = .liveValue
      $0.audioMetadataClient = .liveValue
      $0.toolPathClient = .liveValue
      $0.runLogClient = .liveValue
      $0.fileOperationClient = .liveValue
      $0.musicAppClient = .liveValue
      $0.librarySnapshotStore = .liveValue
      $0.appleMusicCatalogClient = .liveValue
      $0.catalogMatchResolver = .liveValue
      $0.playlistCreationClient = .liveValue
      // LLMClientKit's live defaults read the app's Keychain key per request.
      $0.setlistNormalizer = .liveValue
      $0.collectionRecipeRunner = .liveValue
    }
  }
}
