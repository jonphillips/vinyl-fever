import CustomDump
import Foundation
import Testing
@testable import VinylFeverCore

@Suite(.serialized)
struct MusicLibraryMatcherTests {
  @Test
  func resolvesByExactLocationBeforeFallbackMetadata() {
    let plan = makeConversionPlan(format: .flac)
    let track = plan.tracks[0]
    let libraryTrack = ImportedTrackRef(
      id: "MUSIC-1",
      title: "Wrong Title",
      album: "Wrong Album",
      trackNumber: 99,
      location: track.verificationFile
    )

    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [libraryTrack])

    expectNoDifference(result.didResolveAll, true)
    expectNoDifference(result.resolvedCount, 1)
    expectNoDifference(result.trackResolutions[0].libraryRef, libraryTrack)
    expectNoDifference(result.trackResolutions[0].strategy, .location)
  }

  @Test
  func resolvesByAlbumTrackAndTitleWhenLocationIsMissing() {
    let plan = makeConversionPlan(format: .flac)
    let track = plan.tracks[0]
    let libraryTrack = ImportedTrackRef(
      id: "MUSIC-2",
      title: "  \(track.tags.title ?? "")  ",
      album: track.tags.album,
      trackNumber: track.tags.trackNumber
    )

    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [libraryTrack])

    expectNoDifference(result.didResolveAll, true)
    expectNoDifference(result.trackResolutions[0].libraryRef, libraryTrack)
    expectNoDifference(result.trackResolutions[0].strategy, .albumTrackTitle)
  }

  /// Music has ingested the file. Album, title and (absent) track number all agree with the
  /// file's own tags, so the import must be confirmed instead of polling to its deadline.
  @Test
  func appendWithoutATitleRecipeIsRecognizedInMusic() {
    let root = URL(filePath: "/Inbox/keepers", directoryHint: .isDirectory)
    let file = ScannedAudioFile(id: UUID(1), url: root.appending(path: "Song.m4a"), format: .m4a, sortKey: "Song.m4a")
    let current = AudioTags(title: "Song", artist: "Band", hasAudioStream: true)
    let plan = ConversionPlan(applyPlan: ApplyPlan(compilationPlan: CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Keepers",
        identity: AlbumIdentity(album: "Keepers", albumArtist: "Various Artists")),
      sourceRoot: root, files: [file], currentTagsByFileID: [file.id: current])))
    let ingested = ImportedTrackRef(id: "new", title: "Song", artist: "Band", album: "Keepers",
      albumArtist: "Various Artists", location: URL(filePath: "/Music/Various Artists/Keepers/Song.m4a"))

    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [ingested])

    expectNoDifference(result.didResolveAll, true)
    expectNoDifference(result.trackResolutions[0].expectedTitle, "Song")
  }

  /// A FLAC with two ARTIST tags reads as "Alice / Bob", and ffmpeg writes "Alice;Bob" to the
  /// `.m4a` Music gets. They're the same artists.
  @Test
  func fileWithTwoArtistsIsRecognizedInMusic() {
    let root = URL(filePath: "/Inbox/keepers", directoryHint: .isDirectory)
    let file = ScannedAudioFile(id: UUID(1), url: root.appending(path: "Song.flac"), format: .flac, sortKey: "Song.flac")
    let current = FLACMetadataParser.parse(
      tagsOutput: "TITLE=Song\nARTIST=Alice\nARTIST=Bob\n", streamInfoOutput: "44100\n44100\n", pictureListOutput: "")
    let plan = ConversionPlan(applyPlan: ApplyPlan(compilationPlan: CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Keepers",
        identity: AlbumIdentity(album: "Keepers", albumArtist: "Various Artists")),
      sourceRoot: root, files: [file], currentTagsByFileID: [file.id: current])))
    func inMusic(artist: String) -> ImportedTrackRef {
      ImportedTrackRef(id: "new", title: "Song", artist: artist, album: "Keepers", albumArtist: "Various Artists")
    }

    #expect(MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [inMusic(artist: "Alice;Bob")]).didResolveAll)
    #expect(!MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [inMusic(artist: "Alice;Carol")]).didResolveAll)
  }

  @Test
  func untaggedAppendWritesAndRecognizesFilenameTitle() {
    let root = URL(filePath: "/Inbox/keepers", directoryHint: .isDirectory)
    let file = ScannedAudioFile(id: UUID(1), url: root.appending(path: "Song.m4a"), format: .m4a, sortKey: "Song.m4a")
    let plan = CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Keepers",
        identity: AlbumIdentity(album: "Keepers", albumArtist: "Various Artists")),
      sourceRoot: root, files: [file], currentTagsByFileID: [file.id: AudioTags(title: "  ", hasAudioStream: true)])
    #expect(plan.tracks[0].proposed.title == "Song")
    #expect(plan.tracks[0].diffs.contains { $0.field == "Title" && $0.proposed == "Song" })
    let conversion = ConversionPlan(applyPlan: ApplyPlan(compilationPlan: plan))
    let music = ImportedTrackRef(id: "new", title: "Song", album: "Keepers", albumArtist: "Various Artists")
    #expect(MusicLibraryMatcher.resolve(plan: conversion, libraryTracks: [music]).didResolveAll)
  }

  @Test
  func appendKeepsATitleFromTheFileOrARecipe() {
    let root = URL(filePath: "/Inbox/keepers", directoryHint: .isDirectory)
    let titled = ScannedAudioFile(id: UUID(1), url: root.appending(path: "1.m4a"), format: .m4a, sortKey: "1.m4a")
    let untitled = ScannedAudioFile(id: UUID(2), url: root.appending(path: "2.m4a"), format: .m4a, sortKey: "2.m4a")
    let plan = CompilationApplyPlan(
      entry: CompilationAlbum(id: UUID(4), name: "Keepers",
        identity: AlbumIdentity(album: "Keepers", albumArtist: "Various Artists")),
      sourceRoot: root, files: [titled, untitled],
      currentTagsByFileID: [
        titled.id: AudioTags(title: "From the File", hasAudioStream: true),
        untitled.id: AudioTags(hasAudioStream: true),
      ],
      recipeDeltasByFileID: [untitled.id: [ProposedTags(title: "From a Recipe")]])
    #expect(plan.tracks.map(\.proposed.title) == [nil, "From a Recipe"])
    #expect(plan.tracks.allSatisfy { !$0.diffs.contains { $0.field == "Title" } })
  }

  @Test
  func sameNamedTracksUseDistinctLibraryMatchesByDuration() {
    var plan = makeConversionPlan(format: .flac)
    let first = plan.tracks[0]
    var second = first
    second = ConversionTrackPlan(id: UUID(99), sourceFile: first.sourceFile,
      workingFile: first.workingFile, outputFile: first.outputFile.appendingPathExtension("second"),
      tags: first.tags, trackTotal: first.trackTotal, coverURL: first.coverURL, action: first.action,
      sourceTags: AudioTags(durationSeconds: 200))
    plan.tracks[0].sourceTags = AudioTags(durationSeconds: 100)
    plan.tracks.append(second)
    let a = ImportedTrackRef(id: "a", title: first.tags.title, album: first.tags.album,
      trackNumber: first.tags.trackNumber, durationSeconds: 101)
    let b = ImportedTrackRef(id: "b", title: first.tags.title, album: first.tags.album,
      trackNumber: first.tags.trackNumber, durationSeconds: 199)
    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [b, a])
    #expect(result.trackResolutions.map { $0.libraryRef?.id } == ["a", "b"])
    let partial = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [a])
    #expect(partial.trackResolutions.filter { $0.libraryRef != nil }.count == 1)
  }

  @Test
  func sameNamedTracksWithoutDurationsStayUnresolved() {
    var plan = makeConversionPlan(format: .flac)
    let first = plan.tracks[0]
    plan.tracks.append(ConversionTrackPlan(id: UUID(99), sourceFile: first.sourceFile,
      workingFile: first.workingFile, outputFile: first.outputFile.appendingPathExtension("second"),
      tags: first.tags, trackTotal: first.trackTotal, coverURL: first.coverURL, action: first.action))
    let music = ImportedTrackRef(id: "a", title: first.tags.title, album: first.tags.album,
      trackNumber: first.tags.trackNumber)
    #expect(MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [music]).resolvedCount == 0)
  }

  @Test
  func overlappingCandidatesIncludeExclusiveDurationMatches() {
    var plan = makeConversionPlan(format: .flac)
    let first = plan.tracks[0]
    plan.tracks.append(ConversionTrackPlan(id: UUID(99), sourceFile: first.sourceFile,
      workingFile: first.workingFile, outputFile: first.outputFile.appendingPathExtension("second"),
      tags: first.tags, trackTotal: first.trackTotal, coverURL: first.coverURL, action: first.action))
    for index in plan.tracks.indices {
      plan.tracks[index].tags.title = "Intro"
      plan.tracks[index].tags.artist = index == 0 ? "Alice" : "Bob"
      plan.tracks[index].tags.trackNumber = nil
      plan.tracks[index].sourceTags = AudioTags(durationSeconds: index == 0 ? 100 : 200)
    }
    let a = ImportedTrackRef(id: "a", title: "Intro", artist: "Alice", album: plan.albumTitle, durationSeconds: 100)
    let b = ImportedTrackRef(id: "b", title: "Intro", album: plan.albumTitle, durationSeconds: 200)
    #expect(MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [a, b]).trackResolutions.map { $0.libraryRef?.id } == ["a", "b"])
  }

  @Test
  func ambiguousExactLocationsDoNotFallBackToMetadata() {
    let plan = makeConversionPlan(format: .flac)
    let track = plan.tracks[0]
    let refs = [
      ImportedTrackRef(id: "a", location: track.verificationFile),
      ImportedTrackRef(id: "b", location: track.verificationFile),
      ImportedTrackRef(id: "c", title: track.tags.title, album: track.tags.album, trackNumber: track.tags.trackNumber),
    ]
    #expect(MusicLibraryMatcher.resolve(plan: plan, libraryTracks: refs).trackResolutions[0].failure
      == .ambiguous(strategy: .location, matches: ["a", "b"]))
  }

  @Test
  func leavesAmbiguousFallbackMatchesUnresolved() {
    let plan = makeConversionPlan(format: .flac)
    let track = plan.tracks[0]
    let libraryTracks = [
      ImportedTrackRef(
        id: "MUSIC-A",
        title: track.tags.title,
        album: track.tags.album,
        trackNumber: track.tags.trackNumber
      ),
      ImportedTrackRef(
        id: "MUSIC-B",
        title: track.tags.title,
        album: track.tags.album,
        trackNumber: track.tags.trackNumber
      ),
    ]

    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: libraryTracks)

    expectNoDifference(result.didResolveAll, false)
    expectNoDifference(result.trackResolutions[0].libraryRef, nil)
    expectNoDifference(result.trackResolutions[0].strategy, nil)
    expectNoDifference(
      result.trackResolutions[0].failure,
      .ambiguous(strategy: .albumTrackTitle, matches: ["MUSIC-A", "MUSIC-B"])
    )
  }

  @Test
  func leavesMissingTracksUnresolved() {
    let plan = makeConversionPlan(format: .flac)

    let result = MusicLibraryMatcher.resolve(plan: plan, libraryTracks: [])

    expectNoDifference(result.didResolveAll, false)
    expectNoDifference(result.trackResolutions[0].failure, .notFound)
  }

  @Test
  func normalizesImportedTrackReadModelValues() {
    let track = ImportedTrackRef(
      id: "  PID-1  ",
      title: "   ",
      album: "  Album Title  ",
      trackNumber: 0,
      durationSeconds: 0,
      location: URL(fileURLWithPath: "/Shows/Album/../Album/01.m4a")
    )

    expectNoDifference(track.id, "PID-1")
    expectNoDifference(track.title, nil)
    expectNoDifference(track.album, "Album Title")
    expectNoDifference(track.trackNumber, nil)
    expectNoDifference(track.durationSeconds, nil)
    expectNoDifference(track.locationPath, "/Shows/Album/01.m4a")
  }
}
