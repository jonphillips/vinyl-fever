import AppKit
import Dependencies
import Foundation
import LLMClientKit
import Observation
import SQLiteData
import Sharing
import VinylFeverCore

@MainActor
@Observable
final class LiveShowModel {
  @ObservationIgnored @Shared(.appStorage("recentShowFolders")) var recentShowFolderPaths: [String] = []
  @ObservationIgnored @Dependency(\.fileSystemClient) private var fileSystemClient
  @ObservationIgnored @Dependency(\.fileOperationClient) private var fileOperationClient
  @ObservationIgnored @Dependency(\.toolPathClient) private var toolPathClient
  @ObservationIgnored @Dependency(\.audioMetadataClient) private var audioMetadataClient
  @ObservationIgnored @Dependency(\.scriptClient) private var scriptClient
  @ObservationIgnored @Dependency(\.runLogClient) private var runLogClient
  @ObservationIgnored @Dependency(\.musicAppClient) private var musicAppClient
  @ObservationIgnored @Dependency(\.liveShowExecutorClient) private var executors
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.setlistNormalizer) private var setlistNormalizer
  @ObservationIgnored @Dependency(\.apiKeyStore) private var apiKeyStore
  @ObservationIgnored @Dependency(\.continuousClock) private var clock

  var scannedShowFolder: ScannedShowFolder?
  var scanErrorMessage: String?
  var setlistInput = ""
  var setlistOrigin: SetlistOrigin = .filenames
  var setlistDraft: SetlistDraft? {
    didSet {
      if oldValue != setlistDraft, !isRunActive { invalidateRunForPlanChange() }
      if !isLoadingSetlistDraft { scheduleSetlistAutosave() }
    }
  }
  var selectedCoverURL: URL? {
    didSet {
      if oldValue != selectedCoverURL, !isRunActive { invalidateRunForPlanChange() }
    }
  }
  var setlistErrorMessage: String?
  var fileOperationErrorMessage: String?
  var setlistNormalizationState: SetlistNormalizationRunState = .idle
  var selectedSourceLabelID: SourceLabel.ID? {
    didSet { applySelectedSourceLabel() }
  }
  var currentMetadataByFileID: [ScannedAudioFile.ID: AudioMetadataLoadState] = [:]
  var importRun: ImportRun = .idle
  var destination: Destination?
  var didCleanUpProducedFolders = false
  var toolStatuses = AudioTool.allCases.map { ToolStatus.missing(tool: $0) }
  var hasResolvedToolStatuses = false
  var toolStatusErrorMessage: String?
  var runLogErrorMessage: String?
  var runGoal: RunGoal = .music
  var importConfirmationMessage = ""

  @ObservationIgnored private var setlistAutosaveTask: Task<Void, Never>?
  @ObservationIgnored private var isLoadingSetlistDraft = false
  @ObservationIgnored private var normalizationRequestID = 0

  /// The one-second delay is the M28 S1 autosave debounce from the accepted brief.
  private static let setlistAutosaveDebounce = Duration.seconds(1)

  var isFrontierConfigured: Bool { apiKeyStore.key(.anthropic) != nil }

  var phase: LiveShowPhase {
    guard scannedShowFolder != nil else { return .noShow }
    if setlistNormalizationState.isRunning { return .reading }
    switch importRun {
    case .idle: return .review
    case let .running(step, _, _):
      switch step {
      case .build: return .applying
      case .convert: return .converting
      case .verify: return .verifying
      case .addToMusic: return .importing
      case .confirmInMusic: return .readingMusic
      }
    case let .stopped(step, _, _, _): return .stopped(at: step)
    case .filesReady: return .filesReady
    case let .inMusic(_, _, _, _, _, read):
      guard let read else { return .imported }
      return read.didResolveAll ? .inMusic : .inMusicPartial
    }
  }

  var currentShowPlan: ShowPlan? {
    guard let scannedShowFolder, let setlistDraft else { return nil }
    let selectedSourceLabel = selectedSourceLabelID.flatMap { id in
      (try? database.read { db in try SourceLabel.find(id).fetchOne(db) }) ?? nil
    }
    let metadata = ShowMetadata(tags: setlistDraft.tags, source: selectedSourceLabel)
    return ShowPlan(folder: scannedShowFolder, setlist: setlistDraft, metadata: metadata)
  }

  private var runPlan: ApplyPlan? {
    switch importRun {
    case .idle: nil
    case let .running(_, plan, _), let .stopped(_, _, plan, _), let .filesReady(plan, _, _, _), let .inMusic(plan, _, _, _, _, _): plan
    }
  }

  private var finishedRun: ImportRun.Finished {
    switch importRun {
    case .idle: .none
    case let .running(_, _, finished), let .stopped(_, _, _, finished): finished
    case let .filesReady(_, apply, conversion, verification): .verified(apply, conversion, verification)
    case let .inMusic(_, apply, conversion, verification, libraryImport, libraryRead):
      if let libraryRead { .read(apply, conversion, verification, libraryImport, libraryRead) }
      else { .imported(apply, conversion, verification, libraryImport) }
    }
  }

  private func stop(_ step: LiveShowStep, _ message: String, plan: ApplyPlan, finished: ImportRun.Finished? = nil) {
    importRun = .stopped(step, message, plan, finished ?? finishedRun)
  }

  private func run(_ step: LiveShowStep, plan: ApplyPlan, finished: ImportRun.Finished? = nil) {
    importRun = .running(step, plan, finished ?? finishedRun)
  }

  func setApplyStatus(_ state: ApplyRunState) {
    switch state {
    case .idle: importRun = .idle
    case let .running(plan): run(.build, plan: plan, finished: .none)
    case let .completed(result):
      guard let plan = runPlan else { return }
      if result.didSucceed { run(.convert, plan: plan, finished: .applied(result)) }
      else { stop(.build, result.exitSummary, plan: plan, finished: .none) }
    case let .failed(message):
      guard let plan = runPlan else { return }
      stop(.build, message, plan: plan, finished: .none)
    }
  }

  func setConversionStatus(_ state: ConversionRunState) {
    switch state {
    case .idle:
      if case let .running(.convert, plan, finished) = importRun {
        stop(.convert, "Conversion was cancelled.", plan: plan, finished: finished)
      }
    case .skipped: break
    case .running:
      guard let plan = runPlan else { return }
      run(.convert, plan: plan, finished: finishedRun)
    case let .completed(result):
      guard let plan = runPlan else { return }
      guard result.didSucceed else { stop(.convert, result.exitSummary, plan: plan); return }
      let finished = finishedRun.afterConversion(result)
      run(.verify, plan: plan, finished: finished)
    case let .failed(message): if let plan = runPlan { stop(.convert, message, plan: plan) }
    }
  }

  func setVerificationStatus(_ state: VerificationRunState) {
    switch state {
    case .idle:
      if case let .running(.verify, plan, finished) = importRun {
        stop(.verify, "Verification was cancelled.", plan: plan, finished: finished)
      }
    case .running:
      guard let plan = runPlan else { return }
      run(.verify, plan: plan, finished: finishedRun)
    case let .completed(result):
      guard let plan = runPlan, let apply = finishedRun.apply, let conversion = finishedRun.conversion else { return }
      if result.didVerify { importRun = .filesReady(plan, apply, conversion, result) }
      else { stop(.verify, result.exitSummary, plan: plan) }
    case let .failed(message): if let plan = runPlan { stop(.verify, message, plan: plan) }
    }
  }

  func setLibraryImportStatus(_ state: LibraryImportState) {
    switch state {
    case .idle:
      if case let .running(.addToMusic, plan, finished) = importRun,
        let apply = finished.apply, let conversion = finished.conversion, let verification = finished.verification
      {
        importRun = .filesReady(plan, apply, conversion, verification)
      }
    case .requestingPermission: if let plan = runPlan { run(.addToMusic, plan: plan, finished: finishedRun) }
    case .running:
      guard let plan = runPlan else { return }
      run(.addToMusic, plan: plan, finished: finishedRun)
    case let .permission(permission): if let plan = runPlan { stop(.addToMusic, permission.displayMessage, plan: plan) }
    case let .completed(result):
      guard let plan = runPlan, let apply = finishedRun.apply, let conversion = finishedRun.conversion, let verification = finishedRun.verification else { return }
      if result.didSucceed { importRun = .inMusic(plan, apply, conversion, verification, result, nil) }
      else { stop(.addToMusic, result.exitSummary, plan: plan) }
    case let .failed(message): if let plan = runPlan { stop(.addToMusic, message, plan: plan) }
    }
  }

  func setLibraryReadStatus(_ state: LibraryReadState) {
    switch state {
    case .idle:
      if case let .running(.confirmInMusic, plan, finished) = importRun,
        let apply = finished.apply, let conversion = finished.conversion,
        let verification = finished.verification, let libraryImport = finished.libraryImport
      {
        importRun = .inMusic(plan, apply, conversion, verification, libraryImport, nil)
      }
    case .requestingPermission: if let plan = runPlan { run(.confirmInMusic, plan: plan, finished: finishedRun) }
    case .running:
      guard let plan = runPlan else { return }
      run(.confirmInMusic, plan: plan, finished: finishedRun)
    case let .permission(permission): if let plan = runPlan { stop(.confirmInMusic, permission.displayMessage, plan: plan) }
    case let .completed(result):
      guard let plan = runPlan, let apply = finishedRun.apply, let conversion = finishedRun.conversion, let verification = finishedRun.verification else { return }
      guard let libraryImport = finishedRun.libraryImport else {
        stop(.confirmInMusic, "Import to Music must finish before checking the library.", plan: plan)
        return
      }
      importRun = .inMusic(plan, apply, conversion, verification, libraryImport, result)
    case let .failed(message): if let plan = runPlan { stop(.confirmInMusic, message, plan: plan) }
    }
  }

  var statusTitle: String {
    switch phase {
    case .noShow: return ""
    case .reading: return "Reading setlist with AI…"
    case .review:
      let files = scannedShowFolder?.audioFiles.count ?? 0
      let issues = currentShowPlan?.issues.filter(\.isBlocking).count ?? 0
      let missingTools = missingRequiredTools(for: currentShowPlan).count
      let problems = issues + missingTools
      return problems == 0 ? "Ready · \(files) tracks" : "\(problems) problems · \(files) files"
    case .applying: return "Building files…"
    case .converting: return "Converting…"
    case .verifying: return "Verifying…"
    case .importing: return "Adding to Music…"
    case .readingMusic: return "Checking Music…"
    case let .stopped(step): return "Stopped at \(step.title)"
    case .filesReady: return "Files ready · \(currentShowPlan?.tracks.count ?? 0) tracks"
    case .imported: return "Imported · ready to check Music"
    case .inMusicPartial:
      let resolution = completedLibraryResolution
      return "In Music · \(resolution?.resolvedCount ?? 0) of \(resolution?.trackResolutions.count ?? 0)"
    case .inMusic:
      let count = completedLibraryResolution?.trackResolutions.count ?? 0
      return "In Music · \(count) of \(count)"
    }
  }

  var primaryAction: LiveShowPrimaryAction {
    switch phase {
    case .noShow:
      return LiveShowPrimaryAction(title: "Open…", enabled: true, command: nil)
    case .reading:
      return LiveShowPrimaryAction(title: "Import to Music…", enabled: false, reason: "Reading the setlist.", command: .importToMusic)
    case .review:
      guard let plan = currentShowPlan else {
        return LiveShowPrimaryAction(title: "Import to Music…", enabled: false, reason: "The show is still being read.", command: .importToMusic)
      }
      if let issue = plan.issues.first(where: \.isBlocking) {
        return LiveShowPrimaryAction(title: "Import to Music…", enabled: false, reason: issue.message, command: .importToMusic)
      }
      let missingTools = missingRequiredTools(for: plan)
      guard missingTools.isEmpty else {
        return LiveShowPrimaryAction(title: "Import to Music…", enabled: false, reason: "Missing required tools: \(missingTools.map(\.displayName).joined(separator: ", ")).", command: .importToMusic)
      }
      return LiveShowPrimaryAction(title: "Import to Music…", enabled: true, command: .importToMusic)
    case .applying, .converting, .verifying, .importing, .readingMusic:
      return LiveShowPrimaryAction(title: "Import to Music…", enabled: false, reason: "A step is already running.", command: .importToMusic)
    case .filesReady:
      return LiveShowPrimaryAction(title: "Import to Music…", enabled: true, command: .importToMusic)
    case .stopped:
      return LiveShowPrimaryAction(title: "Try Again", enabled: true, command: .tryAgain)
    case .imported, .inMusicPartial:
      return LiveShowPrimaryAction(title: "Check Music Again", enabled: true, command: .checkMusicAgain)
    case .inMusic:
      return LiveShowPrimaryAction(title: "Clean Up & Close…", enabled: true, command: .cleanUpAndClose)
    }
  }

  var buildFilesAction: LiveShowPrimaryAction {
    let allowedPhase = phase == .review || phase == .filesReady
    let blockers = currentShowPlan?.issues.filter(\.isBlocking) ?? []
    let missingTools = missingRequiredTools(for: currentShowPlan)
    guard allowedPhase, blockers.isEmpty, missingTools.isEmpty else {
      let reason = blockers.first?.message
        ?? (missingTools.isEmpty ? "Build Files Only is unavailable while a run is active." : "Missing required tools: \(missingTools.map(\.displayName).joined(separator: ", ")).")
      return LiveShowPrimaryAction(title: "Build Files Only…", enabled: false, reason: reason, command: .buildFilesOnly)
    }
    return LiveShowPrimaryAction(title: "Build Files Only…", enabled: true, command: .buildFilesOnly)
  }

  func isEnabled(_ command: LiveShowCommand) -> Bool {
    switch command {
    case .importToMusic, .tryAgain, .checkMusicAgain, .cleanUpAndClose:
      return primaryAction.command == command && primaryAction.enabled
    case .buildFilesOnly:
      return buildFilesAction.enabled
    case .readSetlistAgain, .useFilenamesAsTitles:
      return scannedShowFolder != nil && !isRunActive
    case .showInFinder:
      return scannedShowFolder != nil
    case .closeShow:
      return scannedShowFolder != nil && !isRunActive
    }
  }

  func perform(_ command: LiveShowCommand) async {
    guard isEnabled(command) else { return }
    switch command {
    case .importToMusic:
      await prepareImportConfirmation()
      destination = .import
    case .buildFilesOnly:
      destination = .buildFiles
    case .tryAgain:
      await tryAgain()
    case .checkMusicAgain:
      await checkMusicAgain()
    case .readSetlistAgain:
      await readSetlistAgain()
    case .useFilenamesAsTitles:
      useFilenameTitles()
    case .showInFinder:
      guard let root = scannedShowFolder?.root else { return }
      do { try await fileOperationClient.reveal(root) }
      catch { runLogErrorMessage = error.localizedDescription }
    case .cleanUpAndClose:
      destination = .cleanUp
    case .closeShow:
      clearScannedShow()
    }
  }

  enum RunGoal { case filesOnly, music }
  enum StepState { case notStarted, running, succeeded, failed }

  func stepState(_ step: LiveShowStep) -> StepState {
    switch importRun {
    case .idle:
      return .notStarted
    case let .running(activeStep, _, finished):
      return activeStep == step ? .running : (finished.didFinish(step) ? .succeeded : .notStarted)
    case let .stopped(failedStep, _, _, finished):
      return failedStep == step ? .failed : (finished.didFinish(step) ? .succeeded : .notStarted)
    case .filesReady:
      return [.build, .convert, .verify].contains(step) ? .succeeded : .notStarted
    case let .inMusic(_, _, _, _, _, read):
      switch step {
      case .build, .convert, .verify, .addToMusic: return .succeeded
      case .confirmInMusic:
        guard let read else { return .notStarted }
        return read.didResolveAll ? .succeeded : .failed
      }
    }
  }

  func scanShowFolder(at url: URL) async {
    guard !isRunActive else { return }
    normalizationRequestID += 1
    didCleanUpProducedFolders = false
    runGoal = .music
    importConfirmationMessage = ""
    do {
      scannedShowFolder = try fileSystemClient.scanShowFolder(root: url)
      rememberShowFolder(scannedShowFolder?.root ?? url)
      setlistDraft = nil
      setlistOrigin = .filenames
      selectedSourceLabelID = nil
      selectedCoverURL = scannedShowFolder?.coverCandidates.first
      setlistInput = ""
      setlistNormalizationState = .idle
      currentMetadataByFileID = [:]
      importRun = .idle
      scanErrorMessage = nil
      await readSetlistOnOpen()
    } catch {
      scannedShowFolder = nil
      selectedCoverURL = nil
      currentMetadataByFileID = [:]
      importRun = .idle
      scanErrorMessage = error.localizedDescription
      pruneRecentShowFolder(url)
    }
  }

  var recentShowFolders: [URL] {
    RecentShowFolders.available(recentShowFolderPaths, isDirectory: fileSystemClient.isDirectory)
  }

  func isDirectory(_ url: URL) -> Bool { fileSystemClient.isDirectory(url) }

  func clearRecentShowFolders() {
    $recentShowFolderPaths.withLock { $0 = RecentShowFolders.clear() }
  }

  private func rememberShowFolder(_ url: URL) {
    $recentShowFolderPaths.withLock {
      let existing = RecentShowFolders.pruned($0, isDirectory: fileSystemClient.isDirectory)
      $0 = RecentShowFolders.record(url.standardizedFileURL.path, in: existing)
    }
  }

  private func pruneRecentShowFolder(_ url: URL) {
    let path = url.standardizedFileURL.path
    $recentShowFolderPaths.withLock { $0.removeAll { $0 == path } }
  }

  /// Terminal state: the produced files are all resolved back in the Music library.
  var isShowComplete: Bool { phase == .inMusic }

  /// Whether any live-show pipeline step is mid-run. Drives the sidebar spinner so the
  /// slower steps (Import into Music, Read Music) show activity even when the user has
  /// navigated away from the Output tab.
  var isRunActive: Bool {
    if case .running = importRun { return true }
    return false
  }

  /// The resolved library read, when the show has reached its terminal state. Drives the
  /// completion pill's `resolved n/n` copy; `nil` until every produced file resolves.
  var completedLibraryResolution: LibraryResolutionResult? {
    guard case let .inMusic(_, _, _, _, _, result?) = importRun, result.didResolveAll else {
      return nil
    }
    return result
  }

  /// Reset just the pipeline run states (apply → resolve) plus the remembered apply plan,
  /// leaving the scanned folder and parsed setlist intact so a plan can be re-run.
  func resetPlanRun() {
    importRun = .idle
    didCleanUpProducedFolders = false
    runGoal = .music
  }

  private func invalidateRunForPlanChange() {
    importRun = .idle
    didCleanUpProducedFolders = false
    runGoal = .music
  }

  /// Terminal "Done": drop the scanned show so `LiveShowsView` falls back to its empty
  /// state. Clears the folder, the raw + parsed setlist, per-file metadata, and every
  /// run state. (No persistent imported-show list — that's out of scope for M6.)
  func clearScannedShow() {
    normalizationRequestID += 1
    setlistNormalizationState = .idle
    scannedShowFolder = nil
    scanErrorMessage = nil
    setlistInput = ""
    setlistDraft = nil
    selectedCoverURL = nil
    setlistOrigin = .filenames
    setlistErrorMessage = nil
    currentMetadataByFileID = [:]
    resetPlanRun()
  }

  func loadSetlistText(from url: URL) async {
    guard !isRunActive else { return }
    do {
      setlistInput = try loadTextFile(at: url)
    } catch {
      setlistErrorMessage = error.localizedDescription
      return
    }
    await applySetlistInput(origin: .formatted(url))
  }

  func parseSetlistInput() async {
    await applySetlistInput(origin: .pasted)
  }

  /// A setlist Jon chose by hand: formatted text is parsed and stamped with `origin`;
  /// raw text goes to the AI, or, with no key, leaves the titles and says a key is needed.
  private func applySetlistInput(origin: SetlistOrigin) async {
    guard SetlistText.isFormatted(setlistInput) else {
      guard isFrontierConfigured else {
        setlistErrorMessage = "Raw notes need a saved Claude key. Filenames remain the titles until one is available."
        return
      }
      await normalizeSetlistInput()
      return
    }
    let draft = SetlistParser().parse(setlistInput)
    loadSetlistDraft(draft, origin: origin)
    setlistErrorMessage = nil
    syncSelectedSourceLabel(to: draft.tags.source)
  }

  private func readSetlistOnOpen() async {
    guard let folder = scannedShowFolder else { return }
    let requestID = normalizationRequestID
    let workingURL = folder.root
      .appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
      .appendingPathComponent("setlist.txt")
    let workingExists = (try? await fileOperationClient.fileExists(workingURL)) == true
    guard normalizationRequestID == requestID else { return }
    let workingCandidate: SetlistSourceCandidate? = if workingExists,
      let text = try? loadTextFile(at: workingURL)
    {
      SetlistSourceCandidate(url: workingURL, text: text)
    } else {
      nil
    }
    let candidates = folder.setlistCandidates.compactMap { url -> SetlistSourceCandidate? in
      guard let text = try? loadTextFile(at: url) else { return nil }
      return SetlistSourceCandidate(url: url, text: text)
    }
    switch SetlistSourceChoice.choose(
      workingSetlist: workingCandidate,
      candidates: candidates,
      hasFrontierKey: isFrontierConfigured
    ) {
    case let .parse(candidate):
      if SetlistText.isFormatted(candidate.text) {
        setlistInput = candidate.text
        let origin: SetlistOrigin = candidate.url == workingURL ? .savedReview : .formatted(candidate.url)
        loadSetlistDraft(SetlistParser().parse(candidate.text), origin: origin)
        syncSelectedSourceLabel(to: setlistDraft?.tags.source ?? .unknown)
        setlistErrorMessage = nil
      } else {
        await normalizeOrFallback(candidate, for: folder)
      }
    case let .normalize(candidate):
      await normalizeOrFallback(candidate, for: folder)
    case .filenames:
      setlistInput = ""
      loadSetlistDraft(filenameDraft(for: folder), origin: .filenames)
      setlistErrorMessage = nil
    }
  }

  func readSetlistAgain() async {
    await readSetlistOnOpen()
  }

  private func normalizeOrFallback(_ candidate: SetlistSourceCandidate, for folder: ScannedShowFolder) async {
    setlistInput = candidate.text
    guard isFrontierConfigured else {
      loadSetlistDraft(filenameDraft(for: folder), origin: .filenames)
      setlistErrorMessage = "Raw notes need a saved Claude key. Filenames remain the titles until one is available."
      return
    }
    setlistNormalizationState = .running
    normalizationRequestID += 1
    let requestID = normalizationRequestID
    do {
      let result = try await setlistNormalizer.normalize(candidate.text)
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .completed(result)
      loadSetlistDraft(result.draft, origin: .readWithAI(result))
      syncSelectedSourceLabel(to: result.draft.tags.source)
      setlistErrorMessage = nil
    } catch is CancellationError {
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .idle
    } catch {
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .failed(error.localizedDescription)
      setlistErrorMessage = error.localizedDescription
      loadSetlistDraft(filenameDraft(for: folder), origin: .filenames)
    }
  }

  private func filenameDraft(for folder: ScannedShowFolder) -> SetlistDraft {
    SetlistDraft(
      tracks: zip(FilenameTitles.titles(for: folder.audioFiles), folder.audioFiles).map { pair in
        SetlistTrack(id: uuid(), title: pair.0)
      }
    )
  }

  private func loadSetlistDraft(_ draft: SetlistDraft, origin: SetlistOrigin) {
    setlistAutosaveTask?.cancel()
    setlistOrigin = origin
    isLoadingSetlistDraft = true
    setlistDraft = draft
    isLoadingSetlistDraft = false
    if origin != .filenames {
      scheduleSetlistAutosave()
    }
  }

  private func applySelectedSourceLabel() {
    guard var draft = setlistDraft else { return }
    guard let selectedSourceLabelID else {
      draft.tags.source = .unknown
      setlistDraft = draft
      return
    }
    let source = (try? database.read { db in
      try SourceLabel.find(selectedSourceLabelID).fetchOne(db)
    }) ?? nil
    guard let source else { return }
    draft.tags.source = Field(source.token)
    setlistDraft = draft
  }

  private func scheduleSetlistAutosave() {
    setlistAutosaveTask?.cancel()
    guard setlistDraft != nil, scannedShowFolder != nil else { return }
    setlistAutosaveTask = Task { [weak self] in
      guard let self else { return }
      do {
        try await clock.sleep(for: Self.setlistAutosaveDebounce)
        try Task.checkCancellation()
        guard let draft = setlistDraft, let folder = scannedShowFolder else { return }
        let working = folder.root.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
        try await fileOperationClient.createDirectory(working)
        try await fileOperationClient.writeData(
          Data(SetlistText.render(draft, numbered: true).utf8),
          working.appendingPathComponent("setlist.txt")
        )
      } catch is CancellationError {
      } catch {
        runLogErrorMessage = error.localizedDescription
      }
    }
  }

  /// Point the header Source picker at the source the parser/Normalizer inferred, so a
  /// show that already names its source (`… (FM)`) shows it without a manual pick. Only
  /// matches the built-in vocabulary; a custom inferred token still drives the album
  /// title via `ShowMetadata`'s fallback but leaves the picker on its current value.
  private func syncSelectedSourceLabel(to source: Field) {
    let key = SourceLabel.normalizedToken(source.text).lowercased()
    guard !key.isEmpty else {
      selectedSourceLabelID = nil
      return
    }
    guard let match = SourceLabel.builtIns.first(where: { $0.normalizedTokenKey == key })
    else { return }
    selectedSourceLabelID = match.id
  }

  // MARK: - Setlist Normalizer (raw notes → setlist.txt)

  func normalizeSetlistInput() async {
    let rawInput = setlistInput
    guard !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      setlistNormalizationState = .failed("Paste or load raw notes before normalizing.")
      return
    }

    setlistNormalizationState = .running
    normalizationRequestID += 1
    let requestID = normalizationRequestID
    do {
      let result = try await setlistNormalizer.normalize(rawInput)
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .completed(result)
      loadSetlistDraft(result.draft, origin: .readWithAI(result))
      syncSelectedSourceLabel(to: result.draft.tags.source)
      setlistErrorMessage = nil
    } catch is CancellationError {
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .idle
    } catch {
      guard normalizationRequestID == requestID else { return }
      setlistNormalizationState = .failed(error.localizedDescription)
    }
  }

  /// Write the approved, rendered `setlist.txt`. The single write in the flow — only
  /// reachable from the preview's explicit Save.
  func writeNormalizedSetlist(_ result: SetlistNormalizationResult, to url: URL) async {
    do {
      try await fileOperationClient.writeData(Data(result.renderedText.utf8), url)
      // Fold the approved result into the parsed-setlist surface so the rest of the
      // live-show flow can pick it up.
      setlistInput = result.renderedText
      setlistDraft = result.draft
      syncSelectedSourceLabel(to: result.draft.tags.source)
      setlistNormalizationState = .saved(url)
      runLogErrorMessage = nil
    } catch {
      setlistNormalizationState = .failed(error.localizedDescription)
      runLogErrorMessage = error.localizedDescription
    }
  }


  func toolStatus(for tool: AudioTool) -> ToolStatus {
    toolStatuses.first { $0.tool == tool } ?? .missing(tool: tool)
  }

  func refreshToolStatuses(settings: AppSetting) async {
    do {
      toolStatuses = try await toolPathClient.resolveTools(settings.toolPathOverrides)
      hasResolvedToolStatuses = true
      toolStatusErrorMessage = nil
    } catch is CancellationError {
    } catch {
      hasResolvedToolStatuses = false
      toolStatusErrorMessage = error.localizedDescription
    }
  }

  func hasRequiredApplyTools(for plan: ShowPlan?) -> Bool {
    guard let plan else {
      return false
    }
    let applyPlan = ApplyPlan(showPlan: plan, showRoot: scannedShowFolder?.root ?? URL(fileURLWithPath: "/"))
    return applyPlan.requiredTools.allSatisfy { tool in
      toolStatus(for: tool).resolvedPath != nil
    }
  }

  func hasRequiredConversionTools(for applyPlan: ApplyPlan?) -> Bool {
    guard let applyPlan else {
      return false
    }
    return ConversionPlan(applyPlan: applyPlan).requiredTools.allSatisfy { tool in
      toolStatus(for: tool).resolvedPath != nil
    }
  }

  func missingRequiredTools(for plan: ShowPlan?) -> [AudioTool] {
    guard let plan else { return [] }
    let applyPlan = ApplyPlan(showPlan: plan, showRoot: scannedShowFolder?.root ?? URL(fileURLWithPath: "/"), coverURL: selectedCoverURL)
    let requiredApplyTools = applyPlan.requiredTools
    let requiredConversionTools = ConversionPlan(applyPlan: applyPlan).requiredTools
    let requiredTools = requiredApplyTools.union(requiredConversionTools)
    let missingTools = requiredTools.filter { toolStatus(for: $0).resolvedPath == nil }
    return missingTools.sorted { $0.rawValue < $1.rawValue }
  }

  private func appliedResult(for applyPlan: ApplyPlan) -> ApplyResult? {
    switch importRun {
    case let .running(_, plan, finished), let .stopped(_, _, plan, finished):
      return plan == applyPlan ? finished.apply : nil
    case let .filesReady(plan, apply, _, _), let .inMusic(plan, apply, _, _, _, _):
      return plan == applyPlan ? apply : nil
    case .idle: return nil
    }
  }

  func applyShowPlan(_ showPlan: ShowPlan, coverURL: URL?) async {
    guard let scannedShowFolder else {
      setApplyStatus(.failed("Open a show folder before applying."))
      return
    }

    let applyPlan = ApplyPlan(
      showPlan: showPlan,
      showRoot: scannedShowFolder.root,
      coverURL: coverURL
    )
    setApplyStatus(.running(applyPlan))
    setConversionStatus(.idle)
    setVerificationStatus(.idle)
    setLibraryImportStatus(.idle)
    setLibraryReadStatus(.idle)

    do {
      let result = try await executors.apply(applyPlan, AudioToolPaths(statuses: toolStatuses))
      setApplyStatus(.completed(result))
      runLogErrorMessage = nil
    } catch is CancellationError {
      setApplyStatus(.idle)
    } catch {
      setApplyStatus(.failed(error.localizedDescription))
      runLogErrorMessage = error.localizedDescription
    }
  }

  func convertAndVerify(_ applyPlan: ApplyPlan) async {
    guard appliedResult(for: applyPlan) != nil else {
      setConversionStatus(.failed("Apply must finish successfully before conversion."))
      setVerificationStatus(.idle)
      setLibraryImportStatus(.idle)
      setLibraryReadStatus(.idle)
      return
    }

    let conversionPlan = ConversionPlan(applyPlan: applyPlan)
    let toolPaths = AudioToolPaths(statuses: toolStatuses)
    guard conversionPlan.requiredTools.allSatisfy({ toolStatus(for: $0).resolvedPath != nil }) else {
      setConversionStatus(.failed("Required output and verification tools are missing."))
      setVerificationStatus(.idle)
      setLibraryImportStatus(.idle)
      setLibraryReadStatus(.idle)
      return
    }

    setVerificationStatus(.idle)
    setLibraryImportStatus(.idle)
    setLibraryReadStatus(.idle)
    setConversionStatus(.running(conversionPlan))
    do {
      let result = try await executors.convert(conversionPlan, toolPaths)
      setConversionStatus(.completed(result))
      runLogErrorMessage = nil
      // A failed conversion already stopped the run at Convert, with its own summary.
      guard result.didSucceed else { return }
    } catch is CancellationError {
      setConversionStatus(.idle)
      setLibraryImportStatus(.idle)
      setLibraryReadStatus(.idle)
      return
    } catch {
      setConversionStatus(.failed(error.localizedDescription))
      setVerificationStatus(.idle)
      setLibraryImportStatus(.idle)
      setLibraryReadStatus(.idle)
      runLogErrorMessage = error.localizedDescription
      return
    }

    setVerificationStatus(.running(conversionPlan))
    do {
      let result = try await executors.verify(conversionPlan, toolPaths)
      setVerificationStatus(.completed(result))
      runLogErrorMessage = nil
    } catch is CancellationError {
      setVerificationStatus(.idle)
    } catch {
      setVerificationStatus(.failed(error.localizedDescription))
      setLibraryImportStatus(.idle)
      setLibraryReadStatus(.idle)
      runLogErrorMessage = error.localizedDescription
    }
  }

  private func verifiedResult(for plan: ConversionPlan) -> VerificationResult? {
    switch importRun {
    case let .running(_, applyPlan, finished), let .stopped(_, _, applyPlan, finished):
      return ConversionPlan(applyPlan: applyPlan) == plan ? finished.verification : nil
    case let .filesReady(applyPlan, _, _, verification), let .inMusic(applyPlan, _, _, verification, _, _):
      return ConversionPlan(applyPlan: applyPlan) == plan ? verification : nil
    case .idle: return nil
    }
  }

  func importIntoMusicLibrary(for plan: ConversionPlan) async {
    guard verifiedResult(for: plan) != nil else {
      setLibraryImportStatus(.failed("File verification must finish successfully before import."))
      setLibraryReadStatus(.idle)
      return
    }

    setLibraryImportStatus(.requestingPermission)
    let permission = await musicAppClient.requestAutomationPermission()
    guard permission == .authorized else {
      setLibraryImportStatus(.permission(permission))
      return
    }

    setLibraryImportStatus(.running(plan))
    setLibraryReadStatus(.idle)
    do {
      let watchFolder = try executors.musicWatchFolder()
      let result = try await executors.importToLibrary(plan, watchFolder)
      setLibraryImportStatus(.completed(result))
      runLogErrorMessage = nil
    } catch is CancellationError {
      setLibraryImportStatus(.idle)
    } catch {
      setLibraryImportStatus(.failed(error.localizedDescription))
      runLogErrorMessage = error.localizedDescription
    }
  }

  func readMusicLibrary(for plan: ConversionPlan) async {
    guard verifiedResult(for: plan) != nil else {
      setLibraryReadStatus(.failed("File verification must finish successfully before reading Music."))
      return
    }

    setLibraryReadStatus(.requestingPermission)
    let permission = await musicAppClient.requestAutomationPermission()
    guard permission == .authorized else {
      setLibraryReadStatus(.permission(permission))
      return
    }

    setLibraryReadStatus(.running(plan))
    do {
      let libraryTracks = try await executors.readMusicLibrary(MusicAlbumReadRequest(albumTitle: plan.albumTitle))
      setLibraryReadStatus(.completed(
        MusicLibraryMatcher.resolve(plan: plan, libraryTracks: libraryTracks)
      ))
      runLogErrorMessage = nil
    } catch is CancellationError {
      setLibraryReadStatus(.idle)
    } catch {
      setLibraryReadStatus(.failed(error.localizedDescription))
      runLogErrorMessage = error.localizedDescription
    }
  }

  func importToMusic() async {
    runGoal = .music
    guard let folder = scannedShowFolder, let showPlan = currentShowPlan else { return }
    let blockers = showPlan.issues.filter(\.isBlocking)
    guard blockers.isEmpty else { return }
    let applyPlan = ApplyPlan(showPlan: showPlan, showRoot: folder.root, coverURL: selectedCoverURL)
    guard hasRequiredApplyTools(for: showPlan), hasRequiredConversionTools(for: applyPlan) else {
      runLogErrorMessage = "Required audio tools are missing."
      return
    }

    if appliedResult(for: applyPlan) == nil {
      do {
        try await clearPreviousRunFiles(in: folder.root)
      } catch {
        runLogErrorMessage = error.localizedDescription
        return
      }
    }

    if appliedResult(for: applyPlan) == nil {
      await applyShowPlan(showPlan, coverURL: selectedCoverURL)
      guard appliedResult(for: applyPlan) != nil else { return }
    }
    let conversionPlan = ConversionPlan(applyPlan: applyPlan)
    if verifiedResult(for: conversionPlan) == nil {
      if appliedResult(for: applyPlan) != nil {
        do {
          try await fileOperationClient.removeItem(
            folder.root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true)
          )
        } catch {
          runLogErrorMessage = error.localizedDescription
          return
        }
      }
      await convertAndVerify(applyPlan)
      guard verifiedResult(for: conversionPlan) != nil else { return }
    }
    if successfulImportResult == nil {
      await importIntoMusicLibrary(for: conversionPlan)
      guard successfulImportResult != nil else { return }
    }
    await readMusicLibrary(for: conversionPlan)
  }

  func buildFilesOnly() async {
    runGoal = .filesOnly
    guard let folder = scannedShowFolder, let showPlan = currentShowPlan else { return }
    guard showPlan.issues.allSatisfy({ !$0.isBlocking }) else { return }
    let applyPlan = ApplyPlan(showPlan: showPlan, showRoot: folder.root, coverURL: selectedCoverURL)
    guard hasRequiredApplyTools(for: showPlan), hasRequiredConversionTools(for: applyPlan) else {
      runLogErrorMessage = "Required audio tools are missing."
      return
    }
    do {
      try await clearPreviousRunFiles(in: folder.root)
    } catch {
      runLogErrorMessage = error.localizedDescription
      return
    }
    await applyShowPlan(showPlan, coverURL: selectedCoverURL)
    guard appliedResult(for: applyPlan) != nil else { return }
    await convertAndVerify(applyPlan)
  }

  func tryAgain() async {
    switch runGoal {
    case .music:
      await importToMusic()
    case .filesOnly:
      guard let folder = scannedShowFolder, let showPlan = currentShowPlan else { return }
      let applyPlan = ApplyPlan(showPlan: showPlan, showRoot: folder.root, coverURL: selectedCoverURL)
      guard showPlan.issues.allSatisfy({ !$0.isBlocking }), hasRequiredApplyTools(for: showPlan), hasRequiredConversionTools(for: applyPlan) else { return }
      if appliedResult(for: applyPlan) == nil {
        do { try await clearPreviousRunFiles(in: folder.root) }
        catch { runLogErrorMessage = error.localizedDescription; return }
        await applyShowPlan(showPlan, coverURL: selectedCoverURL)
        guard appliedResult(for: applyPlan) != nil else { return }
      }
      let conversionPlan = ConversionPlan(applyPlan: applyPlan)
      if verifiedResult(for: conversionPlan) == nil {
        do {
          try await fileOperationClient.removeItem(folder.root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true))
        } catch { runLogErrorMessage = error.localizedDescription; return }
        await convertAndVerify(applyPlan)
      }
    }
  }

  func prepareImportConfirmation() async {
    guard let root = scannedShowFolder?.root else { importConfirmationMessage = ""; return }
    let count = currentShowPlan?.tracks.count ?? 0
    let warnings: String
    if case let .readWithAI(result) = setlistOrigin {
      warnings = result.issues.map(\.displayMessage).joined(separator: "; ")
    } else { warnings = "" }
    if phase == .filesReady {
      importConfirmationMessage = "Adds the \(count) verified files in Output to Music.\(warnings.isEmpty ? "" : " Warnings: \(warnings)")"
      return
    }
    let working = root.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    let output = root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true)
    let workingExists = (try? await fileOperationClient.fileExists(working)) == true
    let workingFiles = workingExists ? ((try? await fileOperationClient.directoryFiles(working)) ?? []) : []
    let hasReplaceableWorkingFiles = workingFiles.contains { $0.lastPathComponent != "setlist.txt" }
    let hasOutput = (try? await fileOperationClient.fileExists(output)) == true
    var message = "Builds \(count) files in Working, converts or copies them to Output, verifies them, and adds them to Music."
    if hasReplaceableWorkingFiles || hasOutput {
      message += " Existing run files will be replaced; Working/setlist.txt is kept."
    }
    if !warnings.isEmpty { message += " Warnings: \(warnings)" }
    importConfirmationMessage = message
  }

  func checkMusicAgain() async {
    guard let folder = scannedShowFolder, let showPlan = currentShowPlan else { return }
    let applyPlan = ApplyPlan(showPlan: showPlan, showRoot: folder.root, coverURL: selectedCoverURL)
    await readMusicLibrary(for: ConversionPlan(applyPlan: applyPlan))
  }

  func cleanUpAndClose() async {
    await cleanUpProducedFolders()
    if didCleanUpProducedFolders { clearScannedShow() }
  }

  func copyText(for ids: Set<SetlistTrack.ID>) -> String? {
    guard let draft = setlistDraft, !ids.isEmpty else { return nil }
    let width = max(2, String(draft.tracks.count).count)
    let selected = draft.tracks.enumerated().filter { ids.contains($0.element.id) }
    guard !selected.isEmpty else { return nil }
    return selected.map { index, track in "\(String(format: "%0*d", width, index + 1)). \(track.title)" }.joined(separator: "\n")
  }

  /// Kept when a later step stops the run, so "Try Again" doesn't import the show a second time.
  private var successfulImportResult: ImportResult? {
    if let result = finishedRun.libraryImport, result.didSucceed { return result }
    return nil
  }

  private func clearPreviousRunFiles(in root: URL) async throws {
    let working = root.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    if try await fileOperationClient.fileExists(working) {
      for url in try await fileOperationClient.directoryFiles(working) where url.lastPathComponent != "setlist.txt" {
        try await fileOperationClient.removeItem(url)
      }
    }
    try await fileOperationClient.removeItem(root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true))
  }

  func setTrackTitle(_ title: String, id: SetlistTrack.ID) {
    guard var draft = setlistDraft, let index = draft.tracks.firstIndex(where: { $0.id == id }) else { return }
    draft.tracks[index].title = title
    setlistDraft = draft
  }

  func setTitle(_ title: String, forFileAt index: Int) {
    guard var draft = setlistDraft, let folder = scannedShowFolder else { return }
    let files = folder.audioFiles.sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
    guard files.indices.contains(index) else { return }
    // An empty edit on an untitled row (focus in, then out) must not pad the draft.
    guard !title.isEmpty || draft.tracks.indices.contains(index) else { return }
    while draft.tracks.count <= index {
      draft.tracks.append(SetlistTrack(id: uuid(), title: ""))
    }
    draft.tracks[index].title = title
    setlistDraft = draft
  }

  func title(forFileAt index: Int) -> String? {
    guard let tracks = setlistDraft?.tracks, tracks.indices.contains(index) else { return nil }
    return tracks[index].title
  }

  func removeSong(fileID: ScannedAudioFile.ID, undoManager: UndoManager? = nil) async {
    guard !isRunActive, var folder = scannedShowFolder else { return }
    let files = folder.audioFiles.sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
    guard let fileIndex = files.firstIndex(where: { $0.id == fileID }),
      let file = files.first(where: { $0.id == fileID })
    else { return }

    let root = folder.root.standardizedFileURL
    let target = file.url.standardizedFileURL
    // The scan is recursive, so a disc subfolder is inside the show.
    let rootPath = root.path(percentEncoded: false)
    let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    guard target.path(percentEncoded: false).hasPrefix(rootPrefix) else {
      fileOperationErrorMessage = "\(target.path(percentEncoded: false)) is outside the show folder; refusing to move it to the Trash."
      return
    }

    do {
      try await fileOperationClient.trashItem(target)
    } catch {
      fileOperationErrorMessage = error.localizedDescription
      return
    }

    fileOperationErrorMessage = nil
    // Title undo restores whole-draft snapshots; one taken before the removal would put the
    // removed title back and shift every row below it.
    undoManager?.removeAllActions(withTarget: self)
    folder.audioFiles.removeAll { $0.id == fileID }
    scannedShowFolder = folder
    currentMetadataByFileID.removeValue(forKey: fileID)
    if var draft = setlistDraft, draft.tracks.indices.contains(fileIndex) {
      draft.tracks.remove(at: fileIndex)
      setlistDraft = draft
    } else {
      invalidateRunForPlanChange()
    }
  }

  func useFilenameTitles() {
    guard let folder = scannedShowFolder else { return }
    setlistInput = ""
    setlistErrorMessage = nil
    setlistNormalizationState = .idle
    loadSetlistDraft(filenameDraft(for: folder), origin: .filenames)
  }

  func insertTitle(at index: Int, undoManager: UndoManager? = nil) {
    performUndoableDraftEdit(named: "Insert Title", undoManager: undoManager) { draft in
      let boundedIndex = min(max(index, 0), draft.tracks.count)
      draft.tracks.insert(SetlistTrack(id: uuid(), title: ""), at: boundedIndex)
    }
  }

  func deleteTitles(ids: Set<SetlistTrack.ID>, undoManager: UndoManager? = nil) {
    performUndoableDraftEdit(named: "Delete Title", undoManager: undoManager) { draft in
      draft.tracks.removeAll { ids.contains($0.id) }
    }
  }

  func moveTitles(ids: Set<SetlistTrack.ID>, by offset: Int, undoManager: UndoManager? = nil) {
    performUndoableDraftEdit(named: "Move Title", undoManager: undoManager) { draft in
      guard !ids.isEmpty else { return }
      let moving = draft.tracks.filter { ids.contains($0.id) }
      var remaining = draft.tracks.filter { !ids.contains($0.id) }
      let firstIndex = draft.tracks.firstIndex(where: { ids.contains($0.id) }) ?? 0
      let destination = min(max(firstIndex + offset, 0), remaining.count)
      remaining.insert(contentsOf: moving, at: destination)
      draft.tracks = remaining
    }
  }

  func replaceDraft(_ draft: SetlistDraft) {
    setlistDraft = draft
  }

  private func performUndoableDraftEdit(
    named name: String,
    undoManager: UndoManager?,
    edit: (inout SetlistDraft) -> Void
  ) {
    guard var draft = setlistDraft else { return }
    let before = draft
    edit(&draft)
    guard draft != before else { return }
    setlistDraft = draft
    guard let undoManager else { return }
    let after = draft
    undoManager.registerUndo(withTarget: self) { model in
      model.setlistDraft = before
      undoManager.registerUndo(withTarget: model) { redoModel in redoModel.setlistDraft = after }
    }
    undoManager.setActionName(name)
  }

  func revealWorkingDirectory() async {
    guard let scannedShowFolder else {
      return
    }
    do {
      try await fileOperationClient.reveal(
        scannedShowFolder.root.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
      )
      runLogErrorMessage = nil
    } catch {
      runLogErrorMessage = error.localizedDescription
    }
  }

  /// Delete the derived `Working/` and `Output/` folders once the show is fully
  /// resolved in Music. Gated on `isShowComplete` so the on-disk copies are only removed
  /// after Music holds the tracks — the source audio and setlist at the root are left
  /// untouched. `removeItem` is recursive and a no-op on a missing path, so an absent
  /// derived folder is fine.
  func cleanUpProducedFolders() async {
    guard let scannedShowFolder, isShowComplete else {
      return
    }
    let root = scannedShowFolder.root
    do {
      try await fileOperationClient.removeItem(
        root.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
      )
      try await fileOperationClient.removeItem(
        root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true)
      )
      didCleanUpProducedFolders = true
      runLogErrorMessage = nil
    } catch {
      runLogErrorMessage = error.localizedDescription
    }
  }

  func revealOutputDirectory() async {
    guard let scannedShowFolder else {
      return
    }
    do {
      try await fileOperationClient.reveal(
        scannedShowFolder.root.appendingPathComponent(ConversionPlan.outputDirectoryName, isDirectory: true)
      )
      runLogErrorMessage = nil
    } catch {
      runLogErrorMessage = error.localizedDescription
    }
  }

  func refreshCurrentMetadata() async {
    guard let scannedShowFolder else {
      currentMetadataByFileID = [:]
      return
    }

    let files = scannedShowFolder.audioFiles
    guard hasResolvedToolStatuses else {
      currentMetadataByFileID = Dictionary(
        uniqueKeysWithValues: files.map { ($0.id, .notLoaded) }
      )
      return
    }

    currentMetadataByFileID = Dictionary(
      uniqueKeysWithValues: files.map { ($0.id, .loading) }
    )

    let toolPaths = AudioToolPaths(statuses: toolStatuses)
    let audioMetadataClient = self.audioMetadataClient
    var outcomes: [MetadataReadOutcome] = []
    await withTaskGroup(of: (ScannedAudioFile.ID, AudioMetadataLoadState).self) { group in
      for file in files {
        group.addTask {
          do {
            try Task.checkCancellation()
            let tags = try await audioMetadataClient.read(
              AudioMetadataRequest(file: file, toolPaths: toolPaths)
            )
            return (file.id, .loaded(tags))
          } catch is CancellationError {
            return (file.id, .notLoaded)
          } catch {
            return (file.id, .failed(error.localizedDescription))
          }
        }
      }

      for await (id, state) in group {
        currentMetadataByFileID[id] = state
        guard let file = files.first(where: { $0.id == id }) else {
          continue
        }
        let outcome = metadataReadOutcome(file: file, state: state)
        outcomes.append(outcome)
      }
    }

    guard !Task.isCancelled else {
      return
    }
    guard shouldRecordMetadataReadRun(folder: scannedShowFolder, outcomes: outcomes) else {
      return
    }

    let run = await openMetadataReadRun(
      folder: scannedShowFolder,
      files: files,
      toolPaths: toolPaths
    )
    let sortedOutcomes = outcomes.sorted {
      $0.file.url.path(percentEncoded: false) < $1.file.url.path(percentEncoded: false)
    }
    for outcome in sortedOutcomes {
      await appendMetadataReadOutcome(outcome, to: run)
    }
    let failedCount = sortedOutcomes.count { $0.status == .failed }
    await closeMetadataReadRun(run, fileCount: files.count, failedCount: failedCount)
  }


  private func loadTextFile(at url: URL) throws -> String {
    var detectedEncoding = String.Encoding.utf8
    if let text = try? String(contentsOf: url, usedEncoding: &detectedEncoding) {
      return text
    }

    let data = try Data(contentsOf: url)
    for encoding in fallbackTextEncodings {
      if let text = String(data: data, encoding: encoding) {
        return text
      }
    }

    throw CocoaError(.fileReadInapplicableStringEncoding)
  }

  private var fallbackTextEncodings: [String.Encoding] {
    [
      .utf8,
      .windowsCP1252,
      .macOSRoman,
      .isoLatin1,
    ]
  }

  private func openMetadataReadRun(
    folder: ScannedShowFolder,
    files: [ScannedAudioFile],
    toolPaths: AudioToolPaths
  ) async -> RunRecord? {
    do {
      let run = try await runLogClient.open(
        RunLogOpenRequest(
          showRootPath: folder.root.path(percentEncoded: false),
          kind: .metadataRead,
          command: metadataReadCommandText(files: files, toolPaths: toolPaths)
        )
      )
      runLogErrorMessage = nil
      return run
    } catch {
      runLogErrorMessage = error.localizedDescription
      return nil
    }

  }

  private func appendMetadataReadOutcome(_ outcome: MetadataReadOutcome, to run: RunRecord?) async {
    guard let run else {
      return
    }

    do {
      _ = try await runLogClient.appendFileOutcome(
        RunLogFileOutcomeRequest(
          runID: run.id,
          sourcePath: outcome.file.url.path(percentEncoded: false),
          status: outcome.status,
          note: outcome.note
        )
      )
      runLogErrorMessage = nil
    } catch {
      runLogErrorMessage = error.localizedDescription
    }
  }

  private func closeMetadataReadRun(
    _ run: RunRecord?,
    fileCount: Int,
    failedCount: Int
  ) async {
    guard let run else {
      return
    }

    do {
      _ = try await runLogClient.close(
        RunLogCloseRequest(
          runID: run.id,
          exitSummary: metadataReadExitSummary(fileCount: fileCount, failedCount: failedCount)
        )
      )
      runLogErrorMessage = nil
    } catch {
      runLogErrorMessage = error.localizedDescription
    }
  }

  private func shouldRecordMetadataReadRun(
    folder: ScannedShowFolder,
    outcomes: [MetadataReadOutcome]
  ) -> Bool {
    do {
      let rootPath = folder.root.path(percentEncoded: false)
      let current = metadataReadSnapshots(from: outcomes)
      return try database.read { db in
        guard let previous = try RunHistory.mostRecentMetadataReadOutcomes(
          showRootPath: rootPath,
          in: db
        ) else {
          return true
        }
        return previous != current
      }
    } catch {
      runLogErrorMessage = error.localizedDescription
      return true
    }
  }

  private func metadataReadSnapshots(
    from outcomes: [MetadataReadOutcome]
  ) -> [RunFileOutcomeSummary] {
    outcomes
      .map { outcome in
        RunFileOutcomeSummary(
          sourcePath: outcome.file.url.path(percentEncoded: false),
          status: outcome.status,
          note: outcome.note
        )
      }
      .sorted { $0.sourcePath < $1.sourcePath }
  }

  private func metadataReadOutcome(
    file: ScannedAudioFile,
    state: AudioMetadataLoadState
  ) -> MetadataReadOutcome {
    switch state {
    case .notLoaded:
      MetadataReadOutcome(file: file, status: .skipped, note: "Metadata read was cancelled.")
    case .loading:
      MetadataReadOutcome(file: file, status: .skipped, note: "Metadata read did not finish.")
    case .loaded:
      MetadataReadOutcome(file: file, status: .read, note: "Read current tags.")
    case let .failed(message):
      MetadataReadOutcome(file: file, status: .failed, note: message)
    }
  }

  private func metadataReadExitSummary(fileCount: Int, failedCount: Int) -> String {
    if failedCount == 0 {
      return "ok"
    }
    return "\(failedCount) of \(fileCount) failed"
  }

  private func metadataReadCommandText(
    files: [ScannedAudioFile],
    toolPaths: AudioToolPaths
  ) -> String {
    let commands = files.flatMap { file in
      metadataReadCommands(file: file, toolPaths: toolPaths)
    }
    guard !commands.isEmpty else {
      return "No metadata commands could be constructed; one or more tools are missing."
    }
    return commands.map(\.commandLine).joined(separator: "\n")
  }

  private func metadataReadCommands(
    file: ScannedAudioFile,
    toolPaths: AudioToolPaths
  ) -> [ScriptCommand] {
    do {
      switch file.format {
      case .flac:
        return [
          try AudioMetadataCommands.flacTagExport(url: file.url, toolPaths: toolPaths),
          try AudioMetadataCommands.flacStreamInfo(url: file.url, toolPaths: toolPaths),
          try AudioMetadataCommands.flacPictureList(url: file.url, toolPaths: toolPaths),
        ]
      case .mp3, .m4a:
        return [
          try AudioMetadataCommands.ffprobeJSON(url: file.url, toolPaths: toolPaths),
        ]
      }
    } catch {
      return []
    }
  }

}

enum LiveShowPhase: Equatable {
  case noShow
  case reading
  case review
  case applying
  case converting
  case verifying
  case importing
  case readingMusic
  case filesReady
  case stopped(at: LiveShowStep)
  case imported
  case inMusicPartial
  case inMusic
}

enum ImportRun: Equatable {
  enum Finished: Equatable {
    case none
    case applied(ApplyResult)
    case converted(ApplyResult, ConversionResult)
    case verified(ApplyResult, ConversionResult, VerificationResult)
    case imported(ApplyResult, ConversionResult, VerificationResult, ImportResult)
    case read(ApplyResult, ConversionResult, VerificationResult, ImportResult, LibraryResolutionResult)

    var apply: ApplyResult? {
      switch self {
      case .none: nil
      case let .applied(apply), let .converted(apply, _), let .verified(apply, _, _), let .imported(apply, _, _, _), let .read(apply, _, _, _, _): apply
      }
    }

    var conversion: ConversionResult? {
      switch self {
      case .none, .applied: nil
      case let .converted(_, conversion), let .verified(_, conversion, _), let .imported(_, conversion, _, _), let .read(_, conversion, _, _, _): conversion
      }
    }

    var verification: VerificationResult? {
      switch self {
      case .none, .applied, .converted: nil
      case let .verified(_, _, verification), let .imported(_, _, verification, _), let .read(_, _, verification, _, _): verification
      }
    }

    var libraryImport: ImportResult? {
      switch self {
      case .none, .applied, .converted, .verified: nil
      case let .imported(_, _, _, result), let .read(_, _, _, result, _): result
      }
    }

    func didFinish(_ step: LiveShowStep) -> Bool {
      switch self {
      case .none: false
      case .applied: step == .build
      case .converted: step == .build || step == .convert
      case .verified: step == .build || step == .convert || step == .verify
      case .imported, .read:
        step == .build || step == .convert || step == .verify || step == .addToMusic
      }
    }

    func afterConversion(_ result: ConversionResult) -> Self {
      guard let apply else { return self }
      return .converted(apply, result)
    }
  }

  case idle
  case running(LiveShowStep, ApplyPlan, Finished)
  case stopped(LiveShowStep, String, ApplyPlan, Finished)
  case filesReady(ApplyPlan, ApplyResult, ConversionResult, VerificationResult)
  case inMusic(ApplyPlan, ApplyResult, ConversionResult, VerificationResult, ImportResult, LibraryResolutionResult?)
}

extension ImportRun {
  func applyStatus() -> ApplyRunState {
    switch self {
    case .idle: return .idle
    case let .running(step, plan, finished):
      return step == .build ? .running(plan) : finished.apply.map(ApplyRunState.completed) ?? .idle
    case let .stopped(step, message, _, finished):
      return step == .build ? .failed(message) : finished.apply.map(ApplyRunState.completed) ?? .idle
    case let .filesReady(_, result, _, _), let .inMusic(_, result, _, _, _, _): return .completed(result)
    }
  }

  func conversionStatus() -> ConversionRunState {
    switch self {
    case .idle: return .idle
    case let .running(step, plan, finished):
      if step == .convert { return .running(ConversionPlan(applyPlan: plan)) }
      return finished.conversion.map(ConversionRunState.completed) ?? .idle
    case let .stopped(step, message, _, finished):
      if step == .convert { return .failed(message) }
      return finished.conversion.map(ConversionRunState.completed) ?? .idle
    case let .filesReady(_, _, result, _), let .inMusic(_, _, result, _, _, _): return .completed(result)
    }
  }

  func verificationStatus() -> VerificationRunState {
    switch self {
    case .idle: return .idle
    case let .running(step, plan, finished):
      if step == .verify { return .running(ConversionPlan(applyPlan: plan)) }
      return finished.verification.map(VerificationRunState.completed) ?? .idle
    case let .stopped(step, message, _, finished):
      if step == .verify { return .failed(message) }
      return finished.verification.map(VerificationRunState.completed) ?? .idle
    case let .filesReady(_, _, _, result), let .inMusic(_, _, _, result, _, _): return .completed(result)
    }
  }

  func libraryImportStatus() -> LibraryImportState {
    switch self {
    case .idle: return .idle
    case let .running(step, plan, finished):
      if step == .addToMusic { return .running(ConversionPlan(applyPlan: plan)) }
      return finished.libraryImport.map(LibraryImportState.completed) ?? .idle
    case let .stopped(step, message, _, finished):
      if step == .addToMusic { return .failed(message) }
      return finished.libraryImport.map(LibraryImportState.completed) ?? .idle
    case .filesReady: return .idle
    case let .inMusic(_, _, _, _, result, _): return .completed(result)
    }
  }

  func libraryReadStatus() -> LibraryReadState {
    switch self {
    case .idle, .filesReady: return .idle
    case let .running(step, plan, _):
      if step == .confirmInMusic { return .running(ConversionPlan(applyPlan: plan)) }
      return .idle
    case let .stopped(step, message, _, _):
      if step == .confirmInMusic { return .failed(message) }
      return .idle
    case let .inMusic(_, _, _, _, _, result): return result.map(LibraryReadState.completed) ?? .idle
    }
  }
}

enum SetlistOrigin: Equatable {
  case savedReview
  case formatted(URL)
  case pasted
  case readWithAI(SetlistNormalizationResult)
  case filenames
}

/// The five steps of an import, in order. `phase` names the one a run stopped at.
enum LiveShowStep: Equatable {
  case build
  case convert
  case verify
  case addToMusic
  case confirmInMusic

  var title: String {
    switch self {
    case .build: "Build"
    case .convert: "Convert"
    case .verify: "Verify"
    case .addToMusic: "Add to Music"
    case .confirmInMusic: "Confirm in Music"
    }
  }
}

struct LiveShowPrimaryAction: Equatable {
  var title: String
  var enabled: Bool
  var reason: String? = nil
  var command: LiveShowCommand? = nil
}

extension LiveShowModel {
  enum Destination: String, Identifiable {
    case `import`
    case buildFiles
    case cleanUp

    var id: Self { self }
    var title: String {
      switch self {
      case .import: "Import to Music"
      case .buildFiles: "Build Files Only"
      case .cleanUp: "Clean Up & Close"
      }
    }
  }
}

enum LiveShowCommand: Equatable {
  case importToMusic
  case buildFilesOnly
  case tryAgain
  case checkMusicAgain
  case readSetlistAgain
  case useFilenamesAsTitles
  case showInFinder
  case cleanUpAndClose
  case closeShow
}
