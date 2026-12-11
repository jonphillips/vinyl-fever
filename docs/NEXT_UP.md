# Next Up — Live Shows as a Mac window: its own model, and the setlist reads itself · Dispatch 1

**Slices:** M28 S1
**Briefs:** docs/milestones/M28-live-show-window.md §S1 (and the Decisions, The window's phase table, and the Shared rules)
**Done when:** per S1's DoD. Live Shows' state and functions live in `LiveShowModel` (moved in its own commit, no behavior change); `SetlistText.isFormatted`, `FilenameTitles`, and `SetlistSourceChoice` are in `VinylFeverCore` with tests; opening a folder reads its setlist without a click (parse a formatted file, the AI for one raw file with a key, filenames otherwise), raw text never reaches `SetlistParser`, and the draft autosaves to `Working/setlist.txt`; `phase` and `primaryAction` cover Reading and Review. The old screen still works on the new model. Green per `docs/verification.md`. Closeout ticks S1 and sets Dispatch 2 (S2).
**Owed:** see [device-passes.md](device-passes.md)
