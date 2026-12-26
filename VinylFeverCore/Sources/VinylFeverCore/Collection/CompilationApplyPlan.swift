import Foundation

public enum ArtworkDecision: Equatable, Sendable {
  case keepExisting
  case applyFallback
}

public struct CompilationTagDiff: Equatable, Identifiable, Sendable {
  public var id: String { field }
  public var field: String
  public var current: String?
  public var proposed: String?

  public init(field: String, current: String?, proposed: String?) {
    self.field = field
    self.current = current
    self.proposed = proposed
  }
}

public struct CompilationTrackPlan: Equatable, Identifiable, Sendable {
  public let id: UUID
  public var sourceFile: ScannedAudioFile
  public var workingFile: URL
  public var current: AudioTags
  public var proposed: ProposedTags
  public var artwork: ArtworkDecision
  public var fallbackArtworkURL: URL?
  public var diffs: [CompilationTagDiff]

  public init(
    id: UUID,
    sourceFile: ScannedAudioFile,
    workingFile: URL,
    current: AudioTags,
    proposed: ProposedTags,
    artwork: ArtworkDecision,
    fallbackArtworkURL: URL?,
    diffs: [CompilationTagDiff]
  ) {
    self.id = id
    self.sourceFile = sourceFile
    self.workingFile = workingFile
    self.current = current
    self.proposed = proposed
    self.artwork = artwork
    self.fallbackArtworkURL = fallbackArtworkURL
    self.diffs = diffs
  }
}

public struct CompilationApplyPlan: Equatable, Sendable {
  public var entry: CompilationAlbum
  public var sourceRoot: URL
  public var workingDirectory: URL
  public var tracks: [CompilationTrackPlan]

  public init(
    entry: CompilationAlbum,
    sourceRoot: URL,
    workingDirectory: URL? = nil,
    tracks: [CompilationTrackPlan]
  ) {
    let sourceRoot = sourceRoot.standardizedFileURL
    self.entry = entry
    self.sourceRoot = sourceRoot
    self.workingDirectory = workingDirectory?.standardizedFileURL
      ?? sourceRoot.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    self.tracks = tracks
  }

  public init(
    entry: CompilationAlbum,
    sourceRoot: URL,
    files: [ScannedAudioFile],
    currentTagsByFileID: [ScannedAudioFile.ID: AudioTags],
    fallbackArtworkURL: URL? = nil,
    recipeDeltasByFileID: [ScannedAudioFile.ID: [ProposedTags]] = [:],
    commentsNote: String? = nil
  ) {
    let sourceRoot = sourceRoot.standardizedFileURL
    let workingDirectory = sourceRoot.appendingPathComponent(ApplyPlan.workingDirectoryName, isDirectory: true)
    var takenNames: Set<String> = []
    let tracks = files.sorted { lhs, rhs in
      lhs.sortKey.localizedStandardCompare(rhs.sortKey) == .orderedAscending
    }
    .map { file in
      let current = currentTagsByFileID[file.id] ?? AudioTags()
      let artwork: ArtworkDecision = current.hasEmbeddedArtwork ? .keepExisting : .applyFallback
      let compilationDelta = Self.proposedTags(
        entry: entry, current: current, filename: file.url, commentsNote: commentsNote)
      let proposed = RecipeTagMerge.merge(
        compilation: compilationDelta,
        recipes: recipeDeltasByFileID[file.id] ?? []
      )
      return CompilationTrackPlan(
        id: file.id,
        sourceFile: file,
        workingFile: workingDirectory.appendingPathComponent(file.workingCopyName(avoiding: &takenNames)),
        current: current,
        proposed: proposed,
        artwork: artwork,
        fallbackArtworkURL: artwork == .applyFallback ? fallbackArtworkURL?.standardizedFileURL : nil,
        diffs: Self.diffs(
          current: current, proposed: proposed, artwork: artwork,
          filenameTitle: compilationDelta.title == proposed.title ? compilationDelta.title : nil)
      )
    }
    self.init(entry: entry, sourceRoot: sourceRoot, workingDirectory: workingDirectory, tracks: tracks)
  }

  public var requiredTools: Set<AudioTool> {
    Set(
      tracks.map { track in
        switch track.sourceFile.format {
        case .flac:
          AudioTool.metaflac
        case .mp3, .m4a:
          AudioTool.ffmpeg
        }
      }
    )
  }

  private static func proposedTags(
    entry: CompilationAlbum,
    current: AudioTags,
    filename: URL,
    commentsNote: String?
  ) -> ProposedTags {
    let grouping = mergedGrouping(existing: current.grouping, addedTokens: entry.ruleset.groupingTokens)
    let comments: String?
    if let commentsNote, !commentsNote.isEmpty {
      comments = appendedComment(source: current.comments, note: commentsNote)
    } else {
      comments = nil
    }
    var clearedFields: Set<ProposedTags.Field> = [.isCompilation]
    if entry.ruleset.stripTrackAndDisc {
      clearedFields.formUnion([.trackNumber, .trackTotal, .discNumber])
    }
    return ProposedTags(
      title: current.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        ? nil : filename.deletingPathExtension().lastPathComponent,
      album: entry.identity.album,
      albumArtist: entry.identity.albumArtist,
      grouping: grouping,
      comments: comments,
      isCompilation: entry.ruleset.setCompilationFlag ? true : false,
      trackNumber: entry.ruleset.stripTrackAndDisc ? nil : current.trackNumber,
      trackTotal: entry.ruleset.stripTrackAndDisc ? nil : current.trackTotal,
      discNumber: entry.ruleset.stripTrackAndDisc ? nil : current.discNumber,
      clearedFields: clearedFields
    )
  }

  private static func diffs(
    current: AudioTags,
    proposed: ProposedTags,
    artwork: ArtworkDecision,
    filenameTitle: String?
  ) -> [CompilationTagDiff] {
    var diffs = [
      CompilationTagDiff(field: "Album", current: current.album, proposed: proposed.album),
      CompilationTagDiff(field: "Album Artist", current: current.albumArtist, proposed: proposed.albumArtist),
      CompilationTagDiff(field: "Grouping", current: current.grouping, proposed: proposed.grouping),
      CompilationTagDiff(
        field: "Compilation",
        current: current.isCompilation.map { $0 ? "true" : "false" },
        proposed: proposed.isCompilation.map { $0 ? "true" : "clear" }
      ),
      CompilationTagDiff(
        field: "Track Number",
        current: current.trackNumber.map(String.init),
        proposed: proposed.clearedFields.contains(.trackNumber)
          ? nil
          : proposed.trackNumber.map(String.init) ?? current.trackNumber.map(String.init)
      ),
      CompilationTagDiff(
        field: "Disc Number",
        current: current.discNumber.map(String.init),
        proposed: proposed.clearedFields.contains(.discNumber)
          ? nil
          : proposed.discNumber.map(String.init) ?? current.discNumber.map(String.init)
      ),
      CompilationTagDiff(
        field: "Artwork",
        current: current.hasEmbeddedArtwork ? "Embedded artwork" : "No embedded artwork",
        proposed: artwork == .keepExisting ? "Keep existing" : "Apply fallback"
      ),
    ]
    if let title = filenameTitle, title != current.title {
      diffs.insert(CompilationTagDiff(field: "Title", current: current.title, proposed: title), at: 0)
    }
    if proposed.comments != nil {
      diffs.insert(
        CompilationTagDiff(field: "Comments", current: current.comments, proposed: proposed.comments),
        at: 3
      )
    }
    return diffs
  }

  public static func mergedGrouping(existing: String?, addedTokens: [String]) -> String? {
    let existingTokens = existing?
      .components(separatedBy: CompilationRuleset.groupingDelimiter) ?? []
    let tokens = CompilationRuleset.normalizedGroupingTokens(existingTokens + addedTokens)
    return tokens.isEmpty ? nil : tokens.joined(separator: CompilationRuleset.groupingDelimiter)
  }

  public static let commentsAppendSeparator = "\n"

  public static func appendedComment(source: String?, note: String?) -> String? {
    guard let note, !note.isEmpty else {
      return source
    }
    guard let source, !source.isEmpty else {
      return note
    }
    let suffix = commentsAppendSeparator + note
    return source.hasSuffix(suffix) ? source : source + suffix
  }
}

public extension ApplyPlan {
  init(compilationPlan: CompilationApplyPlan) {
    let tracks = compilationPlan.tracks.map { track in
      ApplyTrackPlan(
        id: track.id,
        sourceFile: track.sourceFile,
        workingFile: track.workingFile,
        tags: track.proposed,
        trackTotal: track.current.trackTotal ?? 0,
        coverURL: track.fallbackArtworkURL,
        sourceTags: track.current
      )
    }
    self.init(
      showRoot: compilationPlan.sourceRoot,
      workingDirectory: compilationPlan.workingDirectory,
      coverURL: nil,
      tracks: tracks,
      operations: tracks.flatMap { track in
        [
          .copy(source: track.sourceFile.url, destination: track.workingFile),
          .writeTags(track),
        ]
      }
    )
  }
}

private extension ScannedAudioFile {
  /// Discs can share filenames, and a FLAC's Output copy is an `.m4a`, so the name before the
  /// extension is used once. `takenNames` is lowercased: the Mac's disk ignores case.
  func workingCopyName(avoiding takenNames: inout Set<String>) -> String {
    let component = url.lastPathComponent.isEmpty ? "\(id.uuidString).\(format.rawValue)" : url.lastPathComponent
    let name = component as NSString
    var stem = name.deletingPathExtension
    var attempt = 2
    while !takenNames.insert(stem.lowercased()).inserted {
      stem = "\(name.deletingPathExtension) (\(attempt))"
      attempt += 1
    }
    return name.pathExtension.isEmpty ? stem : "\(stem).\(name.pathExtension)"
  }
}
