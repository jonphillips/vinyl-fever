# New Music Weekly automation

**Vinyl Fever doesn't start the week.** A scheduled chat does. Vinyl Fever on the mini only
reacts: once the chat stages the week, it creates the Music playlist, and if nothing is staged by
Saturday noon, it sends the missed-run iMessage. Keep exactly one scheduled task. Two would race
for the same week. The second would get `recorded: false`, so nothing breaks, but there's no point.

## The scheduled task

Use whichever chat you already schedule in. Either one works, provided it can reach the
`vinyl-fever` MCP tools and call `stage_new_music_weekly` with nobody there to approve it:

- **A ChatGPT scheduled task** in the Vinyl Fever project. Jon's existing one is *Predict New
  Music Keepers* (created 2026-10-30). Keep it, and replace its prompt with the one below.
- **A Codex automation** on the mini, with `~/music-chat` as its working folder and no repository,
  shell, or GitHub access.

The prompt, unchanged:

> Do this week's New Music Weekly for Jon with the vinyl-fever tools.

Use only this sentence. A longer prompt that describes the old exercise, such as "predict the
keepers, then stage five extras as their own playlist", overrides the tool instructions and
brings back the separate "Five Apple Missed" playlist. That's what happened on Nov 27 and Dec 4.

Schedule it for Friday morning, and Saturday morning too if the chat allows two times. The second
run is safe: `stage_new_music_weekly` records one batch per saved New Music week, and a repeat
returns `recorded: false` without writing. The Saturday run gives a failed Friday another chance
before the noon alert.

The mini needs the current Vinyl Fever build installed, because `vf-mcp` serves the instructions
that send the week to `stage_new_music_weekly`.

For each run, the chat reads `new_music_weekly_context`, chooses the picks, writes only useful
notes about songs or artists, and chooses one to five extras from the Catchup pool first. Any extra
outside that pool must pass `check_tracks`. Each extra needs a verified release year and a
one-sentence reason. The chat stages the week once, as **New Music Weekly — YYYY-MM-DD**: Apple's 25
songs, then the extras. The listening helper creates it in Music when every track matches.

## Play it with the DJ

On the iPhone, open **New Music Weekly**, open its **DJ** menu, and choose **DJ on** once. That
preference belongs to the Weekly, so each Friday's new Weekly playlist will play with the DJ even
when the shelf's default is off.

## Play Catchup by voice

Songs played on this iPhone sink to **Played on this iPhone** until listening history catches up.
Long-press a Catchup song to mark it played by hand.

Vinyl Fever offers the **Play Catchup** App Shortcut. Try any of these phrases:

- “Play Catchup in Vinyl Fever”
- “Vinyl Fever Catchup”
- “Play Vinyl Fever Catchup”
- “Start Catchup in Vinyl Fever”

For the two-word phrase “Hey Siri, Catchup,” create a Shortcut named **Catchup** in the Shortcuts app
that runs Play Catchup. Don't start the Shortcut's name with “Play”; Siri may hand that phrase to
Music as a song search. The same Shortcut can be assigned to the Action button, which runs it with
no spoken phrase.

## Unattended-write gate

The first unattended Friday run is the gate: **New Music Weekly — YYYY-MM-DD** is on the phone's
shelf by noon, and no separate "Five Apple Missed" playlist was staged. If the scheduled chat can't
make the MCP write without approval, fall back to the same prompt with `codex exec` from a
LaunchAgent on the mini, in `~/music-chat`, with no repository, shell, or GitHub access. Don't
treat the fallback as configured until Jon sets it up.

If the saved New Music week is more than six days old, staging returns an error. If no weekly batch
exists by Saturday noon, the listening helper sends one iMessage: “New Music Weekly didn't run this
week.”
