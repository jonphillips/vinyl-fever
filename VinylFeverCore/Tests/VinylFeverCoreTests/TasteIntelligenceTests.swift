import Foundation
import Testing
import VinylFeverCore
import VinylFeverListening

struct TasteIntelligenceTests {
  @Test func curatedAndUnlabeledUserPlaylistsCountButSmartAndLedgerPlaylistsDoNot() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let tracks = [
      LibraryTrack(persistentID: "curated-song", name: "Curated Song", artist: "Artist"),
      LibraryTrack(persistentID: "unlabeled-song", name: "Unlabeled Song", artist: "Artist"),
      LibraryTrack(persistentID: "smart-song", name: "Smart Song", artist: "Artist"),
      LibraryTrack(persistentID: "ledger-song", name: "Ledger Song", artist: "Artist"),
    ]
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: tracks, playlists: [
      LibraryPlaylist(persistentID: "curated", name: "Power Pop", kind: .user, members: ["curated-song"]),
      LibraryPlaylist(persistentID: "unlabeled", name: "Dinner Party", kind: .user, members: ["unlabeled-song"]),
      LibraryPlaylist(persistentID: "smart", name: "Smart Mix", kind: .smart, members: ["smart-song"]),
      LibraryPlaylist(persistentID: "ledger", name: "Vinyl Fever Mix", kind: .user, members: ["ledger-song"]),
    ])
    let roles = PlaylistRoles(updatedAt: date, playlists: [
      PlaylistRoleEntry(persistentID: "curated", name: "Power Pop", role: .curated),
      PlaylistRoleEntry(persistentID: "smart", name: "Smart Mix", role: .keepers),
    ])
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: [
      NewMusicTrack(catalogID: "curated-song", title: "Curated Song", artist: "Artist"),
      NewMusicTrack(catalogID: "unlabeled-song", title: "Unlabeled Song", artist: "Artist"),
      NewMusicTrack(catalogID: "smart-song", title: "Smart Song", artist: "Artist"),
      NewMusicTrack(catalogID: "ledger-song", title: "Ledger Song", artist: "Artist"),
    ])
    let result = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot, roles: roles,
      log: ListeningLog(streams: [], now: date), now: date, vinylFeverNames: ["Vinyl Fever Mix"])[0]

    #expect(result.counts == ["kept": 2, "pending": 2])
  }

  @Test("finished New Music weeks pass unkept songs once the snapshot reaches the finish time")
  func finishedWeekOverridesListeningWindow() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(2 * 86_400)
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: [
      NewMusicTrack(catalogID: "1", title: "Kept", artist: "A"),
      NewMusicTrack(catalogID: "2", title: "Unkept", artist: "B"),
    ])
    let roles = PlaylistRoles(updatedAt: now, playlists: [PlaylistRoleEntry(persistentID: "keep", name: "Keepers", role: .keepers)])
    let snapshot = LibrarySnapshot(generatedAt: finishedAt.addingTimeInterval(1), tracks: [
      LibraryTrack(persistentID: "kept", name: "Kept", artist: "A"),
    ], playlists: [LibraryPlaylist(persistentID: "keep", name: "Keepers", kind: .user, members: ["kept"])])
    let emptyLog = ListeningLog(streams: [], now: now)
    let finished = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot, roles: roles,
      log: emptyLog, now: now, finishedAtByWeek: [date: finishedAt])[0]
    #expect(finished.counts == ["kept": 1, "passed": 1])
    #expect(finished.finishedAt == finishedAt)
    #expect(finished.awaitingSnapshot == false)
    #expect(TasteIntelligence.baselines(weeks: [finished], snapshot: snapshot).pendingWeeks == 0)

    var staleSnapshot = snapshot
    staleSnapshot.generatedAt = finishedAt.addingTimeInterval(-1)
    let awaiting = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: staleSnapshot, roles: roles,
      log: emptyLog, now: now, finishedAtByWeek: [date: finishedAt])[0]
    #expect(awaiting.counts == ["kept": 1, "pending": 1])
    #expect(awaiting.awaitingSnapshot == true)
  }

  @Test("a keep added after a finished week turns its pass into a keep")
  func finishedWeekKeepAddedLaterTurnsPassIntoKeep() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(2 * 86_400)
    let tracks = (0..<25).map { index in
      NewMusicTrack(catalogID: "catalog-\(index)", title: "Track \(index)", artist: "Artist \(index)")
    }
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: tracks)
    func snapshot(keeping count: Int, at: Date) -> LibrarySnapshot {
      let tracks = (0..<count).map { index in
        LibraryTrack(persistentID: "id-\(index)", name: "Track \(index)", artist: "Artist \(index)")
      }
      return LibrarySnapshot(generatedAt: at, tracks: tracks, playlists: [
        LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user,
          members: tracks.map(\.persistentID))
      ])
    }
    let roles = PlaylistRoles(updatedAt: now,
      playlists: [PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers)])
    let log = ListeningLog(streams: [], now: now)

    let first = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot(keeping: 5, at: finishedAt.addingTimeInterval(1)),
      roles: roles, log: log, now: now, finishedAtByWeek: [date: finishedAt])[0]
    let later = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot(keeping: 6, at: finishedAt.addingTimeInterval(2)),
      roles: roles, log: log, now: now, finishedAtByWeek: [date: finishedAt])[0]

    #expect(first.counts == ["kept": 5, "passed": 20])
    #expect(later.counts == ["kept": 6, "passed": 19])
  }

  @Test("finished-week outcomes ignore incomplete listening logs")
  func finishedWeekIgnoresPartialPlays() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(2 * 86_400)
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: [
      NewMusicTrack(catalogID: "1", title: "Played", artist: "A"),
      NewMusicTrack(catalogID: "2", title: "Not logged", artist: "B"),
    ])
    let partialFetch = ListeningFetch(poller: UUID(), host: "Mac", fetchedAt: finishedAt,
      outcome: .plays, newCount: 1, pagesRead: 1,
      items: [ListeningItem(kind: .song, id: "1", title: "Played", artist: "A")])
    let partialLog = ListeningLog(streams: [[partialFetch]], now: now)
    let emptyLog = ListeningLog(streams: [], now: now)
    let snapshot = LibrarySnapshot(generatedAt: finishedAt.addingTimeInterval(1), tracks: [])
    let roles = PlaylistRoles(updatedAt: now, playlists: [])
    let partial = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot, roles: roles,
      log: partialLog, now: now, finishedAtByWeek: [date: finishedAt])[0]
    let empty = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot, roles: roles,
      log: emptyLog, now: now, finishedAtByWeek: [date: finishedAt])[0]

    #expect(partial.tracks.map(\.classification) == [.passed, .passed])
    #expect(partial.counts == empty.counts)
    #expect(partial.tracks.map(\.classification) == empty.tracks.map(\.classification))
  }

  @Test("a staged batch on a finished-week date keeps the 14-day rule")
  func stagedBatchOnFinishedWeekDateKeepsFourteenDayRule() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(2 * 86_400)
    let batch = RecommendationBatch(kind: "staged-playlist", recordedAt: date, host: "Mac",
      playlist: "Staged", tracks: [RecommendationTrack(artist: "Artist", title: "Song",
        familiar: false, reasons: [], artistKnown: false)])
    let snapshot = LibrarySnapshot(generatedAt: finishedAt.addingTimeInterval(1), tracks: [])
    let outcomes = TasteIntelligence.recommendationOutcomes(ledger: .init(batches: [batch], skippedLines: 0),
      weeks: [], snapshot: snapshot, roles: PlaylistRoles(updatedAt: now, playlists: []),
      log: ListeningLog(streams: [], now: now), now: now, finishedAtByWeek: [date: finishedAt])
    #expect(outcomes.batches.first?.songs.first?.classification == .pending)
  }

  @Test("finished New Music picks fill all four outcome cells and omit an empty heard list")
  func finishedWeekPicksFillAllFourCells() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(2 * 86_400)
    let weekTracks = [
      NewMusicTrack(catalogID: "pk", title: "Picked Keep", artist: "A"),
      NewMusicTrack(catalogID: "pp", title: "Picked Pass", artist: "B"),
      NewMusicTrack(catalogID: "nk", title: "Unpicked Keep", artist: "C"),
      NewMusicTrack(catalogID: "np", title: "Unpicked Pass", artist: "D"),
    ]
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: weekTracks)
    let keptTracks = [
      LibraryTrack(persistentID: "pk", name: "Picked Keep", artist: "A"),
      LibraryTrack(persistentID: "nk", name: "Unpicked Keep", artist: "C"),
    ]
    let snapshot = LibrarySnapshot(generatedAt: finishedAt.addingTimeInterval(1), tracks: keptTracks,
      playlists: [LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user,
        members: keptTracks.map(\.persistentID))])
    let roles = PlaylistRoles(updatedAt: now,
      playlists: [PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers)])
    let songs = [
      RecommendationTrack(artist: "A", title: "Picked Keep", familiar: false, reasons: [], artistKnown: false, picked: true),
      RecommendationTrack(artist: "B", title: "Picked Pass", familiar: false, reasons: [], artistKnown: false, picked: true),
      RecommendationTrack(artist: "C", title: "Unpicked Keep", familiar: false, reasons: [], artistKnown: false, picked: false),
      RecommendationTrack(artist: "D", title: "Unpicked Pass", familiar: false, reasons: [], artistKnown: false, picked: false),
    ]
    let picks = RecommendationBatch(kind: "new-music-picks", recordedAt: date.addingTimeInterval(100),
      host: "Mac", tracks: songs, coverage: RecommendationCoverage(listening: true, notes: true,
        snapshotAt: snapshot.generatedAt), batchDate: date)
    let log = ListeningLog(streams: [], now: now)
    let outcomes = TasteIntelligence.recommendationOutcomes(ledger: .init(batches: [picks], skippedLines: 0),
      weeks: [week], snapshot: snapshot, roles: roles, log: log, now: now,
      finishedAtByWeek: [date: finishedAt])
    let outcome = outcomes.batches[0]
    let classified = TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot, roles: roles,
      log: log, now: now, finishedAtByWeek: [date: finishedAt])
    let baselines = TasteIntelligence.baselines(weeks: classified, snapshot: snapshot, outcomes: outcomes)

    #expect(outcome.pickedCounts == ["kept": 1, "passed": 1])
    #expect(outcome.notPickedCounts == ["kept": 1, "passed": 1])
    #expect(outcome.songs.count == 4)
    #expect(outcome.heardBeforePick == nil)
    #expect(baselines.weeklyYield.count == 1)
    #expect(baselines.pendingWeeks == 0)
  }

  @Test("New Music Weekly scores Apple's tracks as picks and its extra as chat only")
  func weeklyBatchSeparatesAppleAndChatSources() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = date.addingTimeInterval(86_400)
    let now = date.addingTimeInterval(20 * 86_400)
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mini", tracks: [
      NewMusicTrack(catalogID: "1", title: "Picked Keep", artist: "A", releaseDate: "2026-10-30"),
      NewMusicTrack(catalogID: "2", title: "Unpicked Pass", artist: "B", releaseDate: "2026-10-30"),
      NewMusicTrack(catalogID: "3", title: "Heard Before Pick", artist: "D", releaseDate: "2026-10-30"),
    ])
    let keptTrack = LibraryTrack(persistentID: "1", name: "Picked Keep", artist: "A")
    let snapshot = LibrarySnapshot(generatedAt: finishedAt.addingTimeInterval(1), tracks: [keptTrack], playlists: [
      LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user, members: ["1"]),
    ])
    let roles = PlaylistRoles(updatedAt: now, playlists: [
      PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers),
    ])
    let batch = RecommendationBatch(kind: "new-music-weekly", recordedAt: date.addingTimeInterval(10), host: "Mini",
      playlist: "New Music Weekly", tracks: [
        RecommendationTrack(artist: "A", title: "Picked Keep", year: 2026, familiar: false,
          reasons: [], artistKnown: false, picked: true, source: "apple-new-music"),
        RecommendationTrack(artist: "B", title: "Unpicked Pass", year: 2026, familiar: false,
          reasons: [], artistKnown: false, picked: false, source: "apple-new-music"),
        RecommendationTrack(artist: "D", title: "Heard Before Pick", year: 2026, familiar: false,
          reasons: [], artistKnown: false, heardBeforePick: true, picked: true, source: "apple-new-music"),
        RecommendationTrack(artist: "C", title: "Chat Extra", year: 2026, familiar: false,
          reasons: [], artistKnown: false, why: "A bright chorus.", source: "chat"),
      ], batchDate: date)
    let outcomes = TasteIntelligence.recommendationOutcomes(ledger: .init(batches: [batch], skippedLines: 0),
      weeks: [week], snapshot: snapshot, roles: roles, log: ListeningLog(streams: [], now: now), now: now,
      finishedAtByWeek: [date: finishedAt])
    let outcome = outcomes.batches[0]

    #expect(outcome.kind == "new-music-weekly")
    #expect(outcome.songs.map { $0.source ?? "" } == ["apple-new-music", "apple-new-music", "chat"])
    #expect(outcome.heardBeforePick == ["D — Heard Before Pick"])
    #expect(outcome.pickedCounts == ["kept": 1])
    #expect(outcome.notPickedCounts == ["passed": 1])
    #expect(outcome.songs[0].classification == .kept)
    #expect(outcome.songs[1].classification == .passed)
    #expect(outcome.songs[2].picked == nil)
    let baselines = TasteIntelligence.baselines(weeks: TasteIntelligence.keptAndPassed(weeks: [week], snapshot: snapshot,
      roles: roles, log: ListeningLog(streams: [], now: now), now: now, finishedAtByWeek: [date: finishedAt]),
      snapshot: snapshot, outcomes: outcomes)
    #expect(baselines.bySourceAndBand["apple-new-music|new"]?.kept == 1)
    #expect(baselines.bySourceAndBand["chat|new"]?.kept == 0)
  }

  @Test("snapshot curation diff ignores playlist reorders and records membership and flag changes")
  func curationDiff() {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    let firstTrack = LibraryTrack(persistentID: "1", name: "One", artist: "A", album: "A", favorited: false)
    let secondTrack = LibraryTrack(persistentID: "2", name: "Two", artist: "A", album: "B")
    let playlist = LibraryPlaylist(persistentID: "p", name: "Keep", kind: .user, members: ["1", "2"])
    let old = LibrarySnapshot(generatedAt: t0, tracks: [firstTrack, secondTrack], playlists: [playlist])
    var changed = firstTrack; changed.favorited = true; changed.disliked = true
    let replacement = LibraryTrack(persistentID: "3", name: "Three", artist: "B", album: "C")
    let reordered = LibraryPlaylist(persistentID: "p", name: "Keep", kind: .user, members: ["2", "1", "3"])
    let current = LibrarySnapshot(generatedAt: t0.addingTimeInterval(60), tracks: [changed, secondTrack, replacement], playlists: [reordered])
    let diff = SnapshotCurationDiff.diff(previous: old, current: current, observedAt: t0.addingTimeInterval(120))
    #expect(diff.baseline == false)
    #expect(diff.playlists.first?.added.map(\.title) == ["Three"])
    #expect(diff.playlists.first?.removed.isEmpty == true)
    #expect(diff.tracks.count == 1)
    #expect(diff.tracks.first?.favoriteFrom == false)
    #expect(diff.tracks.first?.dislikeTo == true)
    #expect(diff.isEmpty == false)
    #expect(SnapshotCurationDiff.diff(previous: old, current: old, observedAt: t0).isEmpty)
    #expect(SnapshotCurationDiff.diff(previous: nil, current: old, observedAt: t0).isEmpty == false)
  }

  @Test("New Music classification includes kept, passed, unheard and pending songs")
  func classifications() {
    let modified = Date(timeIntervalSince1970: 1_800_000_000)
    let now = modified.addingTimeInterval(20 * 86_400)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [
      LibraryTrack(persistentID: "keep", name: "Kept song", artist: "A"),
    ], playlists: [LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user, members: ["keep"])])
    let roles = PlaylistRoles(updatedAt: now, playlists: [PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers)])
    let poller = UUID()
    let play = ListeningFetch(poller: poller, host: "Mac", fetchedAt: modified.addingTimeInterval(2 * 86_400),
      outcome: .plays, newCount: 1, pagesRead: 1,
      items: [ListeningItem(kind: .song, id: "passed", title: "Passed song", artist: "B")])
    let log = ListeningLog(streams: [[play]], now: now)
    let week = NewMusicWeek(lastModifiedDate: modified, fetchedAt: modified,
      host: "Mac", tracks: [
        NewMusicTrack(catalogID: "1", title: "Kept song", artist: "A"),
        NewMusicTrack(catalogID: "2", title: "Passed song", artist: "B"),
        NewMusicTrack(catalogID: "3", title: "Unheard song", artist: "C"),
      ])
    let pending = NewMusicWeek(lastModifiedDate: now.addingTimeInterval(-2 * 86_400), fetchedAt: now,
      host: "Mac", tracks: [NewMusicTrack(catalogID: "4", title: "New song", artist: "D")])
    let result = TasteIntelligence.keptAndPassed(weeks: [week, pending], snapshot: snapshot,
      roles: roles, log: log, now: now)
    #expect(result[0].tracks.map(\.classification) == [.pending])
    #expect(result[1].tracks.map(\.classification) == [.kept, .passed, .unheard])
    #expect(result[1].counts == ["kept": 1, "passed": 1, "unheard": 1])
  }

  @Test("taste baselines use Replay N and N+1 and report counts")
  func baselines() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [], playlists: [
      LibraryPlaylist(persistentID: "selection", name: "2025: Jon's Selections", kind: .user, members: ["one", "two"]),
      LibraryPlaylist(persistentID: "replay", name: "Replay 2026", kind: .subscription, members: ["one"]),
    ], outsideTracks: [
      "one": LibraryOutsideTrack(name: "One", artist: "A", album: "Album"),
      "two": LibraryOutsideTrack(name: "Two", artist: "B", album: "Album"),
    ])
    let week = NewMusicWeekResult(lastModifiedDate: date, fetchedAt: date,
      counts: ["kept": 2, "passed": 1], tracks: [])
    let result = TasteIntelligence.baselines(weeks: [week], snapshot: snapshot)
    #expect(result.overallYield.kept == 2)
    #expect(result.overallYield.passed == 1)
    #expect(result.overallYield.ratio == 2.0 / 3.0)
    #expect(result.stickRates.first(where: { $0.year == 2025 })?.selections == 2)
    #expect(result.stickRates.first(where: { $0.year == 2025 })?.returned == 1)
  }

  @Test("release age boundaries and unknown years")
  func releaseAgeBands() {
    #expect(TasteIntelligence.band(releaseYear: 2026, batchYear: 2026) == .new)
    #expect(TasteIntelligence.band(releaseYear: 2025, batchYear: 2026) == .new)
    #expect(TasteIntelligence.band(releaseYear: 2024, batchYear: 2026) == .recent)
    #expect(TasteIntelligence.band(releaseYear: 2021, batchYear: 2026) == .recent)
    #expect(TasteIntelligence.band(releaseYear: 2020, batchYear: 2026) == .catalog)
    #expect(TasteIntelligence.band(releaseYear: nil, batchYear: 2026) == .unknown)
  }

  @Test("stick rate excludes additions first observed after the following year")
  func stickRateExcludesLateAdds() {
    let observed = ISO8601DateFormatter().date(from: "2026-02-01T12:00:00Z")!
    let snapshot = LibrarySnapshot(generatedAt: observed, tracks: [
      LibraryTrack(persistentID: "early", name: "Early", artist: "A"),
      LibraryTrack(persistentID: "late", name: "Late", artist: "B"),
    ], playlists: [LibraryPlaylist(persistentID: "selection", name: "2024: Jon's Selections", kind: .user, members: ["early", "late"])])
    let curation = CurationChange(observedAt: observed, previousSnapshotAt: observed.addingTimeInterval(-60),
      playlists: [CurationPlaylistChange(name: "2024: Jon's Selections", persistentID: "selection",
        added: [CurationSong(artist: "B", title: "Late", album: "")])])
    let result = TasteIntelligence.baselines(weeks: [], snapshot: snapshot, curation: [curation])
    let rate = result.stickRates.first { $0.year == 2024 }
    #expect(rate?.selections == 1)
    #expect(rate?.excludedLateAdds == 1)
  }

  @Test("New Music picks score picked songs against the rest of the same week")
  func newMusicPickOutcomes() throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let now = date.addingTimeInterval(15 * 86_400)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [
      LibraryTrack(persistentID: "keep-id", name: "Keep Song", artist: "Keep Artist"),
      LibraryTrack(persistentID: "uncovered-id", name: "Uncovered Song", artist: "Other Artist"),
    ], playlists: [LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user, members: ["keep-id", "uncovered-id"])])
    let roles = PlaylistRoles(updatedAt: now,
      playlists: [PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers)])
    let poller = UUID()
    let fetch = ListeningFetch(poller: poller, host: "Mac", fetchedAt: date.addingTimeInterval(3 * 86_400),
      outcome: .plays, newCount: 1, pagesRead: 1,
      items: [
        ListeningItem(kind: .song, id: "pass-id", title: "Pass Song", artist: "Pass Artist"),
        ListeningItem(kind: .song, id: "heard-id", title: "Heard Song", artist: "Heard Artist"),
      ])
    let log = ListeningLog(streams: [[fetch]], now: now)
    let week = NewMusicWeek(lastModifiedDate: date, fetchedAt: date, host: "Mac", tracks: [
      NewMusicTrack(catalogID: "keep-catalog", title: "Keep Song", artist: "Keep Artist", releaseDate: "2027-01-01"),
      NewMusicTrack(catalogID: "pass-catalog", title: "Pass Song", artist: "Pass Artist", releaseDate: "2026-01-01"),
      NewMusicTrack(catalogID: "heard-catalog", title: "Heard Song", artist: "Heard Artist", releaseDate: "2027-01-01"),
    ])
    let ledgerBatch = RecommendationBatch(kind: "new-music-picks", recordedAt: date.addingTimeInterval(100),
      host: "Mac", tracks: [
        RecommendationTrack(artist: "Keep Artist", title: "Keep Song", year: 2027, familiar: false, reasons: [], artistKnown: false, picked: true),
        RecommendationTrack(artist: "Pass Artist", title: "Pass Song", year: 2026, familiar: false, reasons: [], artistKnown: false, picked: false),
        RecommendationTrack(artist: "Heard Artist", title: "Heard Song", year: 2027, familiar: false, reasons: [], artistKnown: false, heardBeforePick: true, picked: true),
      ], coverage: RecommendationCoverage(listening: true, notes: true, snapshotAt: now), batchDate: date)
    let replacementPick = RecommendationBatch(kind: "new-music-picks", recordedAt: date.addingTimeInterval(200),
      host: "Mac", tracks: [
        RecommendationTrack(artist: "Keep Artist", title: "Keep Song", year: 2027, familiar: false, reasons: [], artistKnown: false, picked: false),
        RecommendationTrack(artist: "Pass Artist", title: "Pass Song", year: 2026, familiar: false, reasons: [], artistKnown: false, picked: true),
      ], coverage: RecommendationCoverage(listening: true, notes: true, snapshotAt: now), batchDate: date)
    let uncoveredDate = date.addingTimeInterval(-7 * 86_400)
    let uncoveredWeek = NewMusicWeek(lastModifiedDate: uncoveredDate, fetchedAt: uncoveredDate, host: "Mac", tracks: [
      NewMusicTrack(catalogID: "uncovered", title: "Uncovered Song", artist: "Other Artist", releaseDate: "2027-01-01"),
    ])
    let uncoveredPick = RecommendationBatch(kind: "new-music-picks", recordedAt: uncoveredDate.addingTimeInterval(100),
      host: "Mac", tracks: [RecommendationTrack(artist: "Other Artist", title: "Uncovered Song", year: 2027,
        familiar: false, reasons: [], artistKnown: false, picked: true)],
      coverage: RecommendationCoverage(listening: false, notes: true, snapshotAt: now), batchDate: uncoveredDate)
    let coveredRetry = RecommendationBatch(kind: "new-music-picks", recordedAt: uncoveredDate.addingTimeInterval(200),
      host: "Mac", tracks: [RecommendationTrack(artist: "Other Artist", title: "Uncovered Song", year: 2027,
        familiar: false, reasons: [], artistKnown: false, picked: true)],
      coverage: RecommendationCoverage(listening: true, notes: true, snapshotAt: now), batchDate: uncoveredDate)
    let ledger = RecommendationLedgerReadResult(batches: [replacementPick, uncoveredPick, ledgerBatch, coveredRetry], skippedLines: 0)
    let finishedAt = date.addingTimeInterval(86_400)
    let finishedAtByWeek = [date: finishedAt]
    let classified = TasteIntelligence.keptAndPassed(weeks: [week, uncoveredWeek], snapshot: snapshot,
      roles: roles, log: log, now: now, finishedAtByWeek: finishedAtByWeek)
    let outcomes = TasteIntelligence.recommendationOutcomes(ledger: ledger, weeks: [week, uncoveredWeek],
      snapshot: snapshot, roles: roles, log: log, now: now, finishedAtByWeek: finishedAtByWeek)
    let batch = try #require(outcomes.batches.first { $0.recordedAt == ledgerBatch.recordedAt })
    #expect(batch.pickedCounts == ["kept": 1])
    #expect(batch.notPickedCounts == ["passed": 1])
    #expect(batch.songs.map(\.title).sorted() == ["Keep Song", "Pass Song"])
    #expect(batch.finishedAt == finishedAt)
    #expect(batch.awaitingSnapshot == false)
    #expect(batch.heardBeforePick == ["Heard Artist — Heard Song"])
    let baselines = TasteIntelligence.baselines(weeks: classified, snapshot: snapshot,
      ledger: ledger, outcomes: outcomes)
    #expect(baselines.picksByWeek[uncoveredDate.ISO8601Format()]?.picked == .init(kept: 1, passed: 0))
    let pick = baselines.picksByWeek[date.ISO8601Format()]
    #expect(pick?.picked.kept == 1)
    #expect(pick?.notPicked.passed == 1)
    #expect(baselines.picksByWeek[uncoveredDate.ISO8601Format()]?.picked.kept == 1)
    #expect(baselines.bySourceAndBand["chat|new"]?.ratio == nil)
  }

  @Test("familiar songs are not counted and uncovered batches do not enter baselines")
  func outcomesSkipFamiliarAndUncoveredBatches() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let now = date.addingTimeInterval(15 * 86_400)
    let snapshot = LibrarySnapshot(generatedAt: now, tracks: [
      LibraryTrack(persistentID: "kept", name: "Known Song", artist: "Known Artist"),
      LibraryTrack(persistentID: "uncovered", name: "Uncovered Song", artist: "Uncovered Artist"),
      LibraryTrack(persistentID: "counted", name: "Counted Song", artist: "Counted Artist"),
    ], playlists: [LibraryPlaylist(persistentID: "keepers", name: "Keepers", kind: .user, members: ["kept", "uncovered", "counted"])])
    let roles = PlaylistRoles(updatedAt: now,
      playlists: [PlaylistRoleEntry(persistentID: "keepers", name: "Keepers", role: .keepers)])
    let batch = RecommendationBatch(recordedAt: date, host: "Mac", playlist: "Known songs", tracks: [
      RecommendationTrack(artist: "Known Artist", title: "Known Song", year: 2020,
        familiar: true, reasons: ["owned"], artistKnown: true),
      RecommendationTrack(artist: "Uncovered Artist", title: "Uncovered Song", year: 2020,
        familiar: false, reasons: [], artistKnown: false),
    ], coverage: RecommendationCoverage(listening: false, notes: true, snapshotAt: now))
    let coveredBatch = RecommendationBatch(recordedAt: date.addingTimeInterval(1), host: "Mac", playlist: "Covered", tracks: [
      RecommendationTrack(artist: "Counted Artist", title: "Counted Song", year: 2020,
        familiar: false, reasons: [], artistKnown: false),
    ], coverage: RecommendationCoverage(listening: true, notes: true, snapshotAt: now))
    let outcomes = TasteIntelligence.recommendationOutcomes(ledger: .init(batches: [batch, coveredBatch], skippedLines: 0),
      weeks: [], snapshot: snapshot, roles: roles, log: ListeningLog(streams: [], now: now), now: now)
    let result = outcomes.batches.first { $0.playlist == "Known songs" }!
    #expect(result.notCounted == ["Known Artist — Known Song"])
    #expect(result.songs.map(\.title) == ["Uncovered Song"])
    #expect(result.counts == ["kept": 1])
    #expect(result.notScored == "no listening evidence at staging")
    let baselines = TasteIntelligence.baselines(weeks: [], snapshot: snapshot,
      ledger: .init(batches: [batch, coveredBatch], skippedLines: 0), outcomes: outcomes)
    #expect(baselines.bySourceAndBand["chat|catalog"]?.kept == 1)
    #expect(baselines.bySourceAndBand["chat|catalog"]?.passed == 0)
  }

  @Test("pending weeks do not contribute to yield")
  func baselinesExcludePendingWeeksFromYield() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [], playlists: [])
    let finished = NewMusicWeekResult(lastModifiedDate: date, fetchedAt: date,
      counts: ["kept": 2, "passed": 1], tracks: [])
    let pending = NewMusicWeekResult(lastModifiedDate: date.addingTimeInterval(100), fetchedAt: date,
      counts: ["kept": 3, "pending": 22], tracks: [])
    let result = TasteIntelligence.baselines(weeks: [finished, pending], snapshot: snapshot)
    #expect(result.weeklyYield.count == 1)
    #expect(result.overallYield.kept == 2)
    #expect(result.overallYield.passed == 1)
    #expect(result.pendingWeeks == 1)
  }

  @Test("stick rate merges artist variants between Selections and Replay")
  func stickRateMergesArtistVariants() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = LibrarySnapshot(generatedAt: date, tracks: [
      LibraryTrack(persistentID: "selection-song", name: "The Weight", artist: "The Band"),
      LibraryTrack(persistentID: "replay-song", name: "The Weight", artist: "Band, The"),
    ], playlists: [
      LibraryPlaylist(persistentID: "selection", name: "2025: Jon's Selections", kind: .user, members: ["selection-song"]),
      LibraryPlaylist(persistentID: "replay", name: "Replay 2026", kind: .subscription, members: ["replay-song"]),
    ])
    let result = TasteIntelligence.baselines(weeks: [], snapshot: snapshot)
    #expect(result.stickRates.first(where: { $0.year == 2025 })?.selections == 1)
    #expect(result.stickRates.first(where: { $0.year == 2025 })?.returned == 1)
  }

  @Test("kept and passed scales to Jon's library size", .enabled(if: ProcessInfo.processInfo.environment["VF_PERF_TESTS"] == "1"))
  func keptAndPassedAtJonsScale() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let tracks = (0..<87_000).map { index in
      LibraryTrack(persistentID: "track-\(index)", name: "Track \(index)", artist: "Artist \(index % 500)")
    }
    let playlists = (0..<150).map { index in
      LibraryPlaylist(persistentID: "playlist-\(index)", name: "Playlist \(index)", kind: .user, members: [])
    }
    let snapshot = LibrarySnapshot(generatedAt: start.addingTimeInterval(60 * 86_400), tracks: tracks, playlists: playlists)
    let roles = PlaylistRoles(updatedAt: start, playlists: [])
    let weeks = (0..<8).map { index in
      NewMusicWeek(lastModifiedDate: start.addingTimeInterval(Double(index) * 7 * 86_400), fetchedAt: start,
        host: "Mini", tracks: (0..<25).map { song in NewMusicTrack(catalogID: "week-\(index)-\(song)", title: "New \(song)", artist: "Artist \(song)") })
    }
    let poller = UUID()
    let plays = (0..<15_000).map { index in
      ListeningFetch(poller: poller, host: "Mini", fetchedAt: start.addingTimeInterval(Double(index) * 20),
        outcome: .plays, newCount: 1, pagesRead: 1,
        items: [ListeningItem(kind: .song, id: "play-\(index)", title: "New \(index % 25)", artist: "Artist \(index % 25)")])
    }
    let log = ListeningLog(streams: [plays], now: start.addingTimeInterval(60 * 86_400))
    let clock = ContinuousClock()
    let elapsed = clock.measure {
      _ = TasteIntelligence.keptAndPassed(weeks: weeks, snapshot: snapshot, roles: roles, log: log,
        now: start.addingTimeInterval(60 * 86_400))
    }
    #expect(elapsed < .seconds(1))
  }

  @Test("recommendation outcomes scale to Jon's library size", .enabled(if: ProcessInfo.processInfo.environment["VF_PERF_TESTS"] == "1"))
  func recommendationOutcomesAtJonsScale() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let tracks = (0..<87_000).map { index in
      LibraryTrack(persistentID: "track-\(index)", name: "Track \(index)", artist: "Artist \(index % 500)")
    }
    let playlists = (0..<150).map { index in
      LibraryPlaylist(persistentID: "playlist-\(index)", name: "Playlist \(index)", kind: .user, members: [])
    }
    let snapshot = LibrarySnapshot(generatedAt: start.addingTimeInterval(60 * 86_400), tracks: tracks, playlists: playlists)
    let roles = PlaylistRoles(updatedAt: start, playlists: [])
    let weeks = (0..<8).map { index in
      NewMusicWeek(lastModifiedDate: start.addingTimeInterval(Double(index) * 7 * 86_400), fetchedAt: start,
        host: "Mini", tracks: (0..<25).map { song in
          NewMusicTrack(catalogID: "week-\(index)-\(song)", title: "New \(song)", artist: "Artist \(song)")
        })
    }
    let poller = UUID()
    let plays = (0..<15_000).map { index in
      ListeningFetch(poller: poller, host: "Mini", fetchedAt: start.addingTimeInterval(Double(index) * 20),
        outcome: .plays, newCount: 1, pagesRead: 1,
        items: [ListeningItem(kind: .song, id: "play-\(index)", title: "New \(index % 25)", artist: "Artist \(index % 25)")])
    }
    let log = ListeningLog(streams: [plays], now: start.addingTimeInterval(60 * 86_400))
    let batches = (0..<50).map { batchIndex in
      RecommendationBatch(recordedAt: start.addingTimeInterval(Double(batchIndex) * 7 * 86_400), host: "Mini",
        tracks: (0..<25).map { songIndex in
          RecommendationTrack(artist: "Batch Artist \(songIndex)", title: "Batch Song \(batchIndex)-\(songIndex)",
            year: 2020, familiar: false, reasons: [], artistKnown: false)
        }, coverage: RecommendationCoverage(listening: true, notes: true, snapshotAt: snapshot.generatedAt))
    }
    let ledger = RecommendationLedgerReadResult(batches: batches, skippedLines: 0)
    let clock = ContinuousClock()
    let elapsed = clock.measure {
      _ = TasteIntelligence.recommendationOutcomes(ledger: ledger, weeks: weeks, snapshot: snapshot,
        roles: roles, log: log, now: start.addingTimeInterval(60 * 86_400), limit: 50)
    }
    #expect(elapsed < .seconds(1))
  }
}
