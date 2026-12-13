# Effort — The chat's sources are links

**Status:** Ready to dispatch.
**Summary:** The chat ends each New Music Weekly extra's `why` with the URL of the review it came
from. The phone shows that URL as dead text, and the DJ and "Why this song?" read it aloud. The phone
now finds `http(s)` URLs in the chat's text and shows each as a tappable site name. Spoken text leaves
them out, and staging stops counting them toward the 300-character cap.
**Related:** [Efforts index](../README.md)

Branch `effort/chat-source-links`, from a fresh `main`. One PR. No schema change, no iCloud change,
no MCP schema change, nothing new on the Mac screen.

## Why

Jon, 2026-12-13: "The notes from ChatGPT on the new music playlist … typically have a URL in them
that cites the source of the recommendation. It would be nice if those URLs were linkable."

**What the data shows (architect, 2026-12-13).** In the live recommendation ledger, every URL is a
bare `https://` URL at the end of an extra's `why`. There are five, from Stereogum and The Line of
Best Fit, for example "…with a concrete lyrical story. https://stereogum.com/2525426/sports-team-anywhere-but-this/music".
The URLs are already in the text, so a parser can find them. A separate `source_url` field through
the MCP server would mean changing the tool schema, the ledger codec, and the chat's prompt, and the
old entries would still have inline URLs. So: deterministic detection, no new field.

**What the code does today.**
- The phone's song row (`VinylFeverMobileApp.swift`, the row with `song.note` and `song.paragraph`)
  renders both as plain `Text(String)`. `paragraph` is `story ?? why`.
- `DJCommentary.text` (`DJAnnouncement.swift`) joins `note` and `paragraph` for the DJ to speak.
  `WhyThisSong.spokenText` puts `track.why` into the "Why this song?" answer, which Siri speaks and
  the now-playing alert shows. Both would read the URL aloud.
- `stage_new_music_weekly` (`LibraryMCPServer.swift`) stores `String(extra.why.prefix(300))`, so a
  long `why` loses the end of its URL. The live 294-character `why` above is 6 characters from that
  cut. Weekly `notes` over 300 characters are refused outright, URL included.

## Changes

- **One parser, in `VinylFeverNotes`.** Add `RecommendationText.swift` with:
  - `enum RecommendationTextPart: Equatable, Sendable { case text(String), link(URL, label: String) }`.
  - `RecommendationText.parts(_ text: String) -> [RecommendationTextPart]`. It uses
    `NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)` and keeps a match only
    when the source text at that range starts with `http://` or `https://`, so a bare domain or
    "Mr.Brightside" is never linked. The label is the URL's host without a leading `www.`
    (`stereogum.com`, `thelineofbestfit.com`). Sentence punctuation right after a URL stays prose.
  - `RecommendationText.attributed(_ text: String) -> AttributedString`. Prose stays as it is.
    Each link becomes its label, with `.link` set to the URL. This is Foundation's
    `AttributedString`, not SwiftUI's, so it's tested in the package.
  - `RecommendationText.spoken(_ text: String) -> String`. Prose parts only, with runs of
    whitespace collapsed, no space before `.`, `,`, `;`, or `:`, and the ends trimmed. Text with no
    URL comes back unchanged.
  - `RecommendationText.proseCount(_ text: String) -> Int`: the characters outside links.
- **The phone links them.** The song row renders `note` and `paragraph` as
  `Text(RecommendationText.attributed(…))`, with font, color, and `fixedSize` as today. A tap opens
  the URL through SwiftUI's default `openURL`, in Safari. No other surface changes.
- **Spoken text leaves them out.** `DJCommentary.text` passes `note` and `paragraph` through
  `RecommendationText.spoken` before joining. `WhyThisSong.spokenText` does the same for
  `track.why`. Drop a part that's empty afterwards, as an empty part is dropped today.
- **The 300-character cap is on the prose.** In `stage_new_music_weekly`:
  - A weekly `note` is valid when `RecommendationText.proseCount(note) <= 300`, and the error
    message says "at most 300 characters, not counting links".
  - An extra's `why` is stored whole when its `proseCount` is at most 300. Otherwise the stored
    `why` is its prose cut to 300 characters, then a space, then its URLs as written, separated by
    spaces, and `truncated` is set as today. A URL is never cut.

## Done when

- `RecommendationTextTests` in `VinylFeverNotes`:
  - The live Stereogum `why` above: `parts` gives the prose and then
    `.link(URL("https://stereogum.com/2525426/sports-team-anywhere-but-this/music"), label: "stereogum.com")`.
  - `https://www.thelineofbestfit.com/tracks/moio-reason` is labeled `thelineofbestfit.com`.
  - "Read it at https://example.com/a." links `https://example.com/a`, and the `.` stays prose.
  - "stereogum.com says so" and "mailto:a@b.com" have no links.
  - `attributed`: the link run's characters are the label and its `.link` is the URL. Text with no
    URL has no `.link` run.
  - `spoken`: the Stereogum `why` comes back with no URL and ends "…concrete lyrical story."; text
    with no URL is unchanged.
- `DJCommentaryTests` and `WhyThisSongTests`: a `why` ending in a URL is spoken without it.
- An MCP server test of `stage_new_music_weekly`, through the existing stage tests:
  - A `why` with 290 characters of prose and a 60-character URL is stored whole.
  - A `why` with 320 characters of prose and a URL is stored as 300 characters of prose, a space,
    and the whole URL, and reports `truncated`.
  - A weekly `note` with 280 characters of prose and a 60-character URL is accepted.
- Green per [../verification.md](../../verification.md). Append the gate below to `device-passes.md`.

**Gate (Jon, phone).**
1. Open a New Music Weekly whose chat extras cite a source. The site name under the extra's
   `why` is tinted, and tapping it opens the article in Safari.
2. Play that extra with the DJ on. The DJ reads the `why` and doesn't read the URL.
