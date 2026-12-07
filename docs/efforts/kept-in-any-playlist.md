# Effort — A song is kept when Jon files it in any playlist he made

Status: Ready
Summary: Today a song counts as kept only in a `keepers` playlist (Vinyl Fever Keepers or a Selections playlist). A song Jon files in Power Pop or Dinner Party 2024 shows as passed on the phone, and the chat counts it as passed too. Jon (2026-12-07): adding a song to any playlist counts as keeping it. One shared rule now decides which playlists count: any playlist Jon made himself, except Vinyl Fever's own, and except the ones he marked `ignore` or `discovery-inbox`. The phone's progress and Catchup use it, and so do the Mac's playlist reviews, New Music weeks, outcomes, and the Weekly's Catchup pool.

Related: [Taste intelligence](../taste-intelligence.md) (roles) · [Feedback guide](../feedback-guide.md) ·
[Reviews count the keeps Jon saw](archive/review-keeps-from-phone.md) · [Efforts index](README.md)

Branch `effort/kept-in-any-playlist`, from a fresh `main`. One PR. No change to synced data or
file formats.

## Why

Jon, 2026-12-07: "Right now, vinyl fever mobile thinks I've passed on a song if it doesn't end up
in Vinyl Fever Keepers. Can we expand that so if I add a song to any playlist, that's considered
as being kept?"

The rule lives in five places, each with its own copy of "role is `keepers`, or the name looks like
Keepers or Selections":

| Where | What it decides |
| --- | --- |
| `VinylFeverMobile/PlaylistProgressModel.refresh` | the phone's kept / passed / unheard per song |
| `VinylFeverMobile/PlaylistCatchupModel` (`keeperNames`) | which songs leave the phone's Catchup |
| `LibraryMCPServer.playlistReviewProgresses` | `playlist_reviews`, `record_playlist_review` |
| `LibraryMCPServer` weekly context (`keeperKeys`) | the Weekly's Catchup pool |
| `TasteIntelligence.keepKeys` | `kept_and_passed`, `recommendation_outcomes`, the yield and both baselines |

`docs/feedback-guide.md` says it outright: "Unlabeled playlists still count as 'you know this song',
but only `keepers` count as kept." Jon has reversed that.

## Changes

- **One rule, in `VinylFeverNotes`** (shared by the Mac, the helper, and the phone).
  - Add `PlaylistRole.keepRoles: Set<PlaylistRole> = [.keepers, .curated, .situational, .collection]`.
  - Add `KeptPlaylistRule.counts(role: PlaylistRole?, isJonsOwn: Bool, name: String,
    vinylFeverNames: Set<String>) -> Bool`. It's true when all three hold:
    - `isJonsOwn`: Jon made the playlist (see the two platform bullets below);
    - `role` is `nil` (unlabeled) or in `keepRoles`;
    - `name` isn't in `vinylFeverNames`, the playlist names in the recommendation ledger
      (`RecommendationBatch.playlist`). That catches a Vinyl Fever playlist the Mac hasn't
      labeled `vinyl-fever` yet, such as one just created on the phone.
  - So these never count: `vinyl-fever`, `ignore`, `discovery-inbox` (Shazam adds songs, not
    Jon), and every playlist Jon didn't make (`replay`, `apple-mix`, `followed`, `tracked`,
    `auditioned`), whatever role it carries.
  - Delete the five copies above, including the Keepers/Selections name fallback. Without a
    roles file, every playlist Jon made counts except the ledger's.
- **The phone.**
  - `KeepLibraryPlaylist` gains `isJonsOwn` (`attributes.canEdit == true`; smart playlists and
    subscribed playlists report `false`) and `lastModifiedDate` (optional, decoded from
    `attributes.lastModifiedDate`). `libraryPlaylists` fills both; `editablePlaylists` is
    unchanged.
  - Add `KeepLibraryClient.keptTrackKeys(_ playlists: [KeepLibraryPlaylist]) async throws ->
    [String: Set<String>]` (track key → playlist names). The live value reads tracks with at most
    four playlists in flight, and keeps an in-memory cache keyed by playlist id, reusing a
    playlist's tracks while its `lastModifiedDate` is unchanged (a playlist without one is always
    read). Jon has about 150 playlists, so a cold read is a few hundred requests; after that a
    refresh reads only what changed.
  - `PlaylistProgressModel` and `PlaylistCatchupModel` choose playlists with `KeptPlaylistRule`,
    reading the ledger names they already have (the shelf's batches; Catchup's folder read), and
    call `keptTrackKeys`. A failed read still fails the refresh, as today: a missing playlist
    would show its songs as passed, which is the bug.
- **The Mac and the helper.**
  - `isJonsOwn` is `playlist.kind == .user`.
  - `vinylFeverNames` is `RecommendationLedgerCodec.playlistNames(inFolder:)`, already used by
    `PlaylistRoleBannerModel`.
  - `playlistReviewProgresses`, the weekly `keeperKeys`, and `TasteIntelligence.keepKeys` go
    through `KeptPlaylistRule`. `keepKeys` gains the ledger names as a parameter.
- **Unchanged on purpose.**
  - The phone's **Keep** sheet still offers `keepers` playlists only: it's where Jon files a keep
    quickly, not the definition of one.
  - In the chat's instructions, "keepers are the strongest evidence" stays. The `keepers` role
    is still the example set behind the `keepers` and `neglected_keepers` tools.
- **Docs.**
  - `docs/feedback-guide.md`: the short version, the table row, step 5, and the "A new playlist
    needs a role" bullet say any playlist Jon made counts as kept, except Vinyl Fever's own and
    playlists labeled `ignore` or `discovery-inbox`. A role still says what kind of keep it is.
  - `docs/taste-intelligence.md` § Feedback: "didn't add (curation log)" means didn't add to any
    playlist the rule counts.
  - Add the decision to `docs/taste-intelligence.md`'s decision list, dated 2026-12-07.

## Decisions

1. **"Any playlist" means one Jon made.** He asked for any playlist he adds a song to. Smart,
   subscribed, and Apple playlists fill themselves, so their tracks aren't his choice. Vinyl
   Fever's own playlists hold every song under review, so counting them would mark everything
   kept.
2. **Unlabeled counts.** A new playlist shouldn't need a role before its songs count as kept.
   A playlist that shouldn't count gets `ignore`.
3. **Past numbers move.** `kept_and_passed`, the yield, and Apple's baseline are recomputed with
   the new rule, so earlier weeks may show more keeps. Both sides of the comparison use the same
   rule, so it stays fair. Nothing records the old numbers, so nothing needs migrating.
4. **A song already in one of Jon's playlists before it was staged counts as kept.** This
   happens with Selections today. Neither the snapshot nor the Apple Music API gives the date a
   track joined a playlist, so there's nothing better to use.

## Done when

- **`VinylFeverNotes` tests** for `KeptPlaylistRule`:
  - unlabeled, `keepers`, `curated`, `situational`, `collection` count when Jon's own;
  - `vinyl-fever`, `ignore`, `discovery-inbox` don't;
  - a playlist that isn't Jon's own never counts, whatever its role;
  - an unlabeled playlist named in the ledger doesn't count.
- **Phone model tests** (injected `keepLibraryClient`):
  - a song in an unlabeled playlist Jon made shows `.kept(in: [that name])`, not passed;
  - a song only in a non-editable playlist, or only in the ledger-named playlist, shows passed
    when heard;
  - Catchup drops a song kept in a `curated` playlist;
  - the existing Keepers tests still pass, renamed where they asserted the name fallback.
- **Client test:** `keptTrackKeys` reads a playlist again only when its `lastModifiedDate`
  changes (test the cache through an injected page reader; don't hit the network).
- **Mac tests** (fixture snapshot and roles):
  - `kept_and_passed` and `playlist_reviews` count a song filed in a `curated` playlist as kept;
  - a song in a `vinyl-fever` or smart playlist alone isn't kept;
  - the Weekly's Catchup pool drops a song kept in an unlabeled user playlist.
- Green per `docs/verification.md`.
- Closeout (ADR-0005 D16) records one gate. **Jon, on the phone:** files a song from a staged
  playlist into a playlist that isn't Keepers or Selections, such as Power Pop. Pulled to refresh,
  the song shows kept, with that playlist's name. A second pull right after is quick.

## Out of scope

- **Which playlists the Keep sheet offers.** Jon can ask for that separately.
- **Persisting the track cache across launches.** Add it if a cold refresh is too slow on the
  device pass.
- **The Mac snapshot's own staleness** (as in
  [Reviews count the keeps Jon saw](archive/review-keeps-from-phone.md)).
