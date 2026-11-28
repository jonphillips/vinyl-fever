# New Music Weekly automation

Configure this on the M6 mini after the updated `vf-mcp` helper is installed and ChatGPT can
reach Vinyl Fever's MCP tools.

## Codex automation

Create a Codex automation on the mini with this prompt, unchanged:

> Do this week's New Music Weekly for Jon with the vinyl-fever tools.

Schedule it for Friday morning and Saturday morning. The second run is safe: `stage_new_music_weekly`
records one batch per saved New Music week, and a repeat returns `recorded: false` without writing.
The Saturday run gives the Friday attempt another chance before the noon missed-run alert.

The automation needs the `vinyl-fever` MCP tools, including write access to
`stage_new_music_weekly`. Its working folder can be `~/music-chat`; it needs no repository,
shell, or GitHub access.

For each run, the chat reads `new_music_weekly_context`, chooses the picks, writes only useful
notes about songs or artists, and chooses one to five extras from the Catchup pool first. Any extra
outside that pool must pass `check_tracks`. Each extra needs a verified release year and one-sentence
reason. The chat stages the week once, and the listening helper creates the Music playlist when all
tracks match.

## Unattended-write gate

Confirm the automation can call `stage_new_music_weekly` without a person approving the write. The
first unattended Friday run is the gate. If Codex automations cannot make that MCP write, use the
same prompt with `codex exec` from a LaunchAgent on the mini, in `~/music-chat`, with no repository,
shell, or GitHub access. Do not treat the fallback as configured until Jon sets it up.

If the saved New Music week is more than six days old, staging returns an error. If no weekly batch
exists by Saturday noon, the listening helper sends one iMessage: “New Music Weekly didn't run this
week.”
