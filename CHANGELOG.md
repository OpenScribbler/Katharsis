# Changelog

Every change an installer can see is listed here, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). A release is the `katharsis--v<version>` tag whose
section this file carries. Tests, CI, and repo housekeeping are not listed.

## [Unreleased]

## [0.14.0] - 2026-12-23

### Changed

- Katharsis now costs about 80% less of your usage to run. A replay of two months of this
  machine's sessions priced its overhead at 82% below the current release. The output style
  shrinks to a card per exchange type, giving each type's opening, exclusions, and ceiling, plus
  the shared rules in short. Each guidance file stays in full for a turn whose card leaves the
  shape unclear.
- The routing script stamps the type and prints one line instead of the whole guidance file;
  `katharsis-exchange-style.sh --full <type>` prints the file without its cues. The style tells
  the model to run the script beside its first other tool call, and not at all on a reply that
  makes no tool call. `gate-misses.jsonl` counts such a turn as `carded`, not as a miss.
- The prompt hook no longer adds the classify and verify lines to every message, and a message you
  did not type, such as a task notification, gets no line. The counters, autonomy, richness, and
  Claude Motion lines go out on a session's first typed message, after a compaction, and when
  `/config` changes the option. The full question rules and the autonomy levels move to
  `styles/attach/` and go out once, when a question is open or answered and at the `standard` or
  `autonomous` level.
- A step only you can take, an `MV` line, now gives its commands as a plain list: one command per
  line in a fenced block under the line, in the order to run them, starting with a `cd` when the
  directory matters, each in its simplest literal form with no `$(...)`, `git -C`, or `!` prefix.
  Click steps go in a numbered list under the line instead of `1) ...; 2) ...` in its body, and the
  ledger keeps that list in the step's drawer card. Steps packed inline, and commands built with
  `$(...)`, `git -C`, or `!`, are now counted in `replies.jsonl` and never hold a reply.
- A step only you can take, an `MV` line, that works only after the session's own owed work
  lands, such as a command a coming release adds, now waits for the reply that reports that work
  done, instead of going out beside the next actions it depends on. Steps that wait on a reviewer
  or on your own earlier steps go out as before.

The [real-path check](docs/release-check.md) ran on 2026-12-24 against Claude Code 2.1.358,
with 0.14.0 installed from the marketplace. In the maintainer's session, `/katharsis:setup` added
both permission entries and the ledger listed that session's items. An agent then ran the turns,
each in a new session, answering no prompt itself: the style loaded at 7,093 characters, the
active marker was written, turn 2 was stamped `diagnosis` (with `factual-question` as its
secondary, where the check expects an empty third field), and the routing script ran alone with
`status-and-resume`, then `diagnosis`, without a prompt, its stamp consumed and no miss counted.
Not proven: the carded turn, because the model made tool calls for turn 1; turn 2's ledger
items, because its reply stopped at a prompt on the model's own chained command; and the
`! kref` and PATH rows, because the agent's driver cannot enter bash mode.

## [0.13.0] - 2026-11-19

### Changed

- Large work no longer ends the turn after its first slice. The work-request guidance now says to
  slice the work and keep going through every slice until the job is done or blocked, and the Opus
  model note says a finished slice does not end the turn. A work-request reply now rarely carries an
  `NA` line, and follow-up outside what you asked for goes out as a question instead.

The [real-path check](docs/release-check.md) ran on 2026-11-19 against Claude Code 2.1.329,
headless, on the release branch with the version bump before the tag. The hook and ledger rows
passed. The PATH and permission rows were not rerun, because no change since 0.12.0 touches
bash mode's PATH or the routing permission entry.

## [0.12.0] - 2026-11-16

### Changed

- When you ask for a change, a defect the model finds in the work, or at the root of the problem
  you brought it, is fixed in the same turn and reported as an `AT` line rather than left as a
  finding or a caveat. A review, a diagnosis, or another turn that changes nothing reports the
  defect as a finding. A `C` line about something left unchecked now says why no check that turn
  could remove it: who else has to verify it, what access is missing, or what is out of reach.

### Added

- A new detector rule, `r17-caveat-unblocked`, counts in `telemetry/replies.jsonl` each `C` line
  that matches a phrase in the new `scripts/packs/caveat-open.txt`, such as "left open" or
  "haven't tested", and no phrase in `caveat-reasons.txt`, such as "can't".
  Without either pack it counts nothing. It matches phrases, not meaning: on 169 hand-labeled
  caveat lines from the ledger it flagged 33, of which 18 named a fixable defect or a check the
  reply could have run (55% precision), and it found 18 of the 29 such lines (62% recall). It
  never holds the reply.

- The reply verifier counts each question whose title is worded as a request for a fact,
  `r18-fact-question`, in `telemetry/replies.jsonl`. It is a phrase heuristic, so the count is a
  rough rate: over 192 earlier questions it flagged 24, of which 9 ask for a fact, and it missed
  1 of the 10 that do. It never holds the reply.

- An open question that has gone 5 of your messages without an answer is named on its own
  `Recheck` line in the turn's context, with the date it was asked and its title, and the model
  checks it against the current state that turn: a question the work settled closes in a `V`
  line naming that check, or an `AT` line for work done that turn, one no longer worth settling
  or with out-of-date options is dismissed in an `X` line, and one still valid stays open and
  unmentioned. A new Question recheck option in `/config` sets the count. A session resumed
  from a `/punt` file and the first turn after a compaction check every open question, whatever
  its age. The style has a message such as "review open questions" run the same check, with the
  answer line naming by code the questions that stay open.

- A step only you can take, an `MV` line, now carries its own command, or numbered steps written
  inline in the line, and the result to expect, in both output styles and `styles/README.md`, and
  never points at "the command below" or "as before". A command too long for one line goes in a
  fenced block directly under the `MV` line.
- The ledger keeps that fenced block as part of the step's entry, as a `block` field, up to
  20,000 characters. A longer block keeps its whole lines up to that cap and is marked cut. The
  step's drawer card shows the block in a frame with a **copy command** button that puts the
  whole block on your clipboard, or, for a cut block, says so and offers no copy, even when no
  whole line fit under the cap. Its hover card
  shows the block, the drawer's search matches it, the owed list sent after a compaction carries
  a one-line preview of it, with a note outside the quoted items that `kref --json` prints the
  stored block unchanged and a cut block holds only its kept lines, and `kref` prints it line for line
  at the left margin with its whitespace kept and control and bidi characters removed, in `--html` as a code
  block, and in `--json` as `items[].block` and `items[].block_cut`.
- The Stop hook's verifier records two new rules in `telemetry/replies.jsonl` and never holds on
  them: an `MV` line with no code span, URL, numbered steps, or attached block
  (`r19-user-step-no-command`), and one that points elsewhere, its own block included
  (`r20-user-step-points-away`).

### Fixed

- On a Claude Code account its organization manages, `/plugin` no longer lists Katharsis under
  Errors for a hook on `classic.Stop`, which such an account skips for a plugin you install. The
  drawer's hooks module no longer listens on it: the drawer reloads at the end of each turn, and
  `scripts/ledger-stop.sh` writes the transcript path beside the session record, in
  `sessions/<id>.transcript`, with `sessions/<id>.transcript-seen` once the transcript file existed,
  so on a managed account the session gets its path again. kref reads both with the record.

- A settings file whose `outputStyle` is the bare `Katharsis` or `Katharsis coding` no longer
  leaves the hooks running with no style loaded. Claude Code loads the style only as
  `katharsis:Katharsis` or `katharsis:Katharsis coding`. The hooks now look for an output style
  file of your own by that name where Claude Code loads them, and under a bare name none goes by, the prompt hook, the Stop hooks, and the drawer
  stay idle, and the first turn of each session, and the first after a `/config` change reloads the
  plugin, tells you the qualified name to pick in `/config`, or, for a name the managed settings
  set, which `/config` cannot override, that whoever manages them can change it. A bare name still counts as Katharsis
  when it loaded an output style file of your own by that name. The same goes for another spelling of a
  Katharsis name, such as `katharsis` or one with spaces around it. `/katharsis:setup` names each
  settings file that holds a bare name, the managed settings files included. One that loads your
  own file wherever it applies gets a line saying to leave it. A user or managed file whose only
  matching style file is in this project gets the qualified name to set, as does a name no file of
  yours answers, and every line says when a later settings file overrides it. Setup now reads and writes the user settings in `CLAUDE_CONFIG_DIR` when that
  is set, as Claude Code does, instead of always `~/.claude`.

The [real-path check](docs/release-check.md) ran on 2026-11-16 against Claude Code 2.1.325,
headless, on the release branch with the version bump before the tag. The hook and ledger rows
passed. The PATH and permission rows were not rerun, because no change since 0.11.0 touches
bash mode's PATH or the routing permission entry.

## [0.11.0] - 2026-10-23

### Added

- A reply whose point is a shape that a numbered list or a table cannot show, such as a call tree
  that branches, a directory tree with depth, pseudocode with conditions or loops, or what a change
  moves in an existing structure, can show it as an inline text sketch of at most 12 lines outside
  the word ceiling, under a new Richness level option in `/config`: `text` (the default),
  `sketch`, or `rich` (`sketch` plus rendered diagrams and Claude Motion, below). At `sketch` or `rich`, the prompt hook names
  the level in the turn's context and attaches the sketch rules from the new `styles/richness/sketches.md`;
  at `text`, the output styles and the turn's context are as they were before the richness option.
- At the `rich` richness level, a shape too dense for a 12-line sketch is rendered as a diagram:
  the new `scripts/katharsis-artifact.sh` draws it with D2 or the Mermaid CLI, writes a Flexoki-styled
  HTML page that follows your OS theme under `~/.claude/katharsis-data/pages/`, readable only by you,
  and opens it, and the reply carries the takeaway and the page's path. A drawing wider than the page
  keeps its size and scrolls sideways. With neither renderer installed, or when a render fails or,
  where `timeout` is installed, runs past 60 seconds, the reply draws the inline sketch.
- `/katharsis:setup` also adds `Bash(~/.claude/katharsis/scripts/katharsis-artifact.sh:*)` to
  `permissions.allow`, so a diagram render does not prompt. Run setup again to add it to an
  existing install.
- At `rich`, a reply can animate a change over time that a list, a table, or a sketch cannot
  show, or an animation the user asks for, with Claude Motion when the session offers a Motion
  artifact type, under a new Claude Motion option in `/config`,
  on by default. Each animation publishes a private artifact and counts against plan usage;
  turning the option off makes the prompt hook tell every turn, at any richness level, that no
  reply uses Motion.
- At `rich`, a change over time that a list, a table, a sketch, or a diagram cannot show, such as a
  TUI flow, becomes a short local video when `vhs` or `ffmpeg` is on your PATH or setup has
  created the Katharsis Remotion project in `~/.claude/katharsis-data/remotion/`, ahead of Claude
  Motion, since a local video costs no plan usage and stays on your machine.
  `katharsis-artifact.sh detect` adds a `video:` line naming the tool, the new `path` subcommand
  reserves a file readable only by you under `~/.claude/katharsis-data/pages/`, under a name no
  other video, tape, or Remotion composition holds, the model writes a
  vhs tape beside that file or a Remotion composition inside the project, never in your working
  directory, and runs the tool itself as an ordinary Bash call under your own permission prompt,
  and `open` also opens `.gif`, `.mp4`, and `.webm` files there. With no video tool, or when it
  fails, the reply uses Motion where allowed, else the diagram or the sketch.
- A question round gets one local page when your message asks for one, at any richness level:
  the new `katharsis-artifact.sh ask` subcommand writes the page under
  `~/.claude/katharsis-data/pages/` with a tab per question, options you pick, links to each
  question a pick affects, and a Copy answers button that copies your picks as the drawer's send
  posts them. The page covers the latest open round: a reply that asks the round still carries it
  in full, and a page for a round an earlier reply asked comes with one line naming it and no
  restated questions. The script refuses a page body with a script, an inline event handler, or a
  remote reference, and the page's Content-Security-Policy loads nothing over the network; a link
  you follow still leaves the page, as any link does.
- `/katharsis:setup` reports which diagram renderers (`d2`, `mmdc`) and video tools (`vhs`,
  `ffmpeg`, `remotion`) it finds, with an install command for each one missing when its installer
  is on your PATH, and none for Remotion when `vhs` or `ffmpeg` is found, and runs an install
  command only after you say yes to it. Its Remotion command creates the Katharsis Remotion
  project, downloads the browser Remotion renders with, and marks the project ready only then. It
  hands a command that contains `sudo`, or one that fails for lack of permission, to you to run in
  a terminal outside Claude Code.
- `/katharsis:pr` drafts a title and body for the current branch's pull request. It follows the
  repo's PR template, else a git skill under `.claude/skills/`, else the rules in `CLAUDE.md`,
  `AGENTS.md`, or `CONTRIBUTING.md`, else the shape of recent merged PRs. With none, it writes a
  visual Summary, before-and-after Evidence, and Merge Danger. Only you can run it, and it pushes
  or opens a PR only when you ask in the same command; asking it to open the PR also lets it push
  the current branch when it has no upstream or has commits its upstream lacks, never with force.
- `/katharsis:commit` writes a commit message for the staged change. It runs the same convention
  lookup as `/katharsis:pr`, so a subject matches the `type(scope):` prefix, ticket key, or
  `[area]` tag the recent history repeats; with none, it writes an imperative subject under 72
  characters and a body that says only what the diff can't show, or no body. Only you can run it,
  it never stages files, and it commits only when you ask in the same command, with
  `git commit -F`, never amending, skipping hooks, or pushing.
- `/katharsis:review-reply` writes a PR review comment on a line, a reply in a review thread, or a
  comment on the PR's conversation, from the point you type. It follows a review convention in a git
  or review skill under `.claude/skills/`, else in `CLAUDE.md`, `AGENTS.md`, or `CONTRIBUTING.md`.
  With none, the comment opens with the change, then the reason, gives the file and line beside the
  claim, cuts praise, how the problem was found, and closing offers, runs one or two sentences for
  one change, and says it is non-blocking last when you call it that. Only you can run it, and it
  posts only when you ask in the same command.

### Changed

- "I didn't read that", "tl;dr", and "walk me through it" route to `redirect`, which answers with a
  walkthrough of the unread reply: one line of where things stand, the step or decision due
  soonest first, one line for each other thing the user owes, then the number left, with every
  item the user owes carrying a reference code.

The [real-path check](docs/release-check.md) ran on 2026-10-25 against Claude Code 2.1.310,
interactive, on the release branch with the version bump before the tag. The hook, ledger, and
permission rows passed, and setup added the new artifact script entry. The PATH row was not
rerun, because no change since 0.10.0 touches bash mode's PATH.

## [0.10.1] - 2026-10-15

### Added

- Once two or more open questions hold a pick or a note, a line under the heading of the drawer's first
  section that lists an open question counts and names them, such as `2 of 3 answered`, and its
  **send** posts them all as one message, one answer per line, including any the list does not show.
  A card's own **send** still posts that question alone.

### Changed

- The drawer's line on how to answer a question shows once, under the heading of the first section
  that lists an open question, rather than in every open card.

The [real-path check](docs/release-check.md) ran on 2026-10-15 against Claude Code 2.1.301,
headless, on `main` with the version bump before the tag. The hook and ledger rows passed. The
PATH and permission rows were not rerun, because no change since 0.10.0 touches bash mode's PATH
or setup's permission entry.

## [0.10.0] - 2026-10-15

### Added

- An open question's card in the drawer, or its entry in the full view, answers it. Pick an option or **dismiss**, add a note in the
  field below, and press **send** or Enter: the card posts the answer as your next message, such as
  `Q3 a`, `Q3 a your note`, or `Q3 x - your note`, and a note with nothing picked is your own answer,
  `Q3 z your note`. The card shows what it will send, pressing the picked option again unpicks it,
  and the prompt box is left alone. The question closes in the drawer as the answer is sent.
- The drawer's view toggle is now a **View** menu with a third view, current. It lists what the rows
  under the latest reply list, in full: the codes the reply cites under Codes this turn, then every
  open item under Still open. It follows each new reply and ignores Status.
- The drawer's **View** menu has a settings view, which lists Katharsis's own `/config` options, such as
  the autonomy level and the band, with a button per value. A press sets the option as its `/config` row
  does, saved to your user settings, and the drawer stays on settings while the plugin reloads.

### Changed

- The band above the prompt is off by default, since it shares that row with other plugins. Turn on the
  Band above the prompt row in `/config` to draw it. While the band holds the focus, k opens the
  drawer. `/kdrawer` and the codes in each reply open the drawer either way.

### Fixed

- In a terminal Claude Code judges unable to show links, such as herdr, a reply's codes no longer
  print as `F3 (https://katharsis.invalid/F3/…)`. The codes stay plain there, and the chips under
  the reply still open them. `FORCE_HYPERLINK=1` overrides the judgment for a terminal that shows links
  Claude Code does not recognize.
- The autonomy level's description in `/config` ends where it should. It ran to 1,220 characters,
  and Claude Code cuts an option's description at 1,024, so it stopped mid-word.
- The stale-build notice no longer fires on an edit to `tmp/` notes or `.claude/` rules after a
  build run from the repo root. A build that `cd`s into a site names that site from the cds before
  the build step, so a trailing `&& cd ..` keeps it, and a `cd` that persists into later turns no
  longer clears it or hides edits outside it. A repo inside a folder named `skills/` no longer
  counts every README edit against plugin validation.

The [real-path check](docs/release-check.md) ran on 2026-10-15 against Claude Code 2.1.301, in an
interactive session on `main` with the version bump before the tag. The hook and ledger rows
passed. The PATH row, run for the first time, did not pass as written: `! command -v kref` printed
a personal `kref` link on this machine, and `! type -a kref` showed the plugin's `bin/` later on
the same PATH. The permission row went untested, because the session ran in auto mode, and the
screen showed its classifier allowing turn 1's routing call. A later run of that row alone, on
the installed 0.10.0 with `--permission-mode default`, passed.

## [0.9.2] - 2026-10-08

### Changed

- The style says a list never stands in for reference codes: the test for coding a line applies to
  each item of a turn's final report, so a run of changes, findings, or risks is a run of coded
  lines. A worked example turns a list of fixes into `AT` lines.
- The style says a new reference code holds a new kind of item, never the source an item came
  from, so a second reviewer's or a later round's findings are `F` lines under their topic's
  heading. A new code is defined on its own line, without a number, before its first item.
- A card in the drawer and a chip's hover card lead their header with the same colored status mark
  as the item's drawer row, so an open item shows `○` and a corrected one `!` there too.
- The style says a name the work creates, such as a directory, a file, a branch, a tmux session, or
  a tracker item's title, describes what it holds rather than carrying a reference code, because the name
  outlives the chat that could decode the code.

### Fixed

- The capture-only check for a decision handed over in prose no longer counts a question the reply
  carries as content, such as review criteria: a question word opening a list item, a table cell, or
  the text after a colon, optionally after a short prepositional lead-in such as "For headings,",
  with no first- or second-person pronoun in its sentence and no go-ahead word in its clause, such
  as "OK", "proceed", or "merging". A real ask later on the same line still counts outside a table
  row, and so does an ask phrase anywhere outside quotes, or a second clause after a comma,
  semicolon, dash, slash, ellipsis, or bracket that opens with a question word or an auxiliary
  verb, such as "What's left is the docs, can they land tonight?", or that is only a tag such as
  "right" or "any objections".
- "The docs now say so" no longer counts as an ask, in prose, on a coded line, or in the telemetry's
  count of replies that end on an ask.
- The same check now counts a real ask that follows a bold question label on its line, such as
  "**Is this the hardest case?** It is. Merge now?"; it used to skip every "?" on that line.
- The same check now counts a real ask that follows a quoted question or a quoted ask phrase on its
  line, such as 'The prompt asked "is it ready?" Should we merge?'; it used to skip the line.
- The check for an ask on a coded line now counts a real ask that follows a quoted ask phrase or a
  quoted question on the same line, such as an example quoting "let me know"; it used to test only
  the first match.

The [real-path check](docs/release-check.md) ran on 2026-10-08 against Claude Code 2.1.295,
headless, on `main` with the version bump before the tag. The hook and ledger rows passed; the two
bash-mode rows are not yet run.

## [0.9.1] - 2026-10-06

### Changed

- A row in the band's hover popup leads with the same status mark, in the same color, as the item's
  row in the drawer, so an open item shows `○` and a corrected one `!` there too.

### Fixed

- The Stop hook that asks for a line about a file a Bash call replaced unread no longer asks again
  on every later Stop of a turn that background task notifications keep extending. The first reply
  after the call settles each file. A file restored from its saved copy, or one the reply says was
  lost, needs no line. A reply that says the file was never there gets a notice instead. One hold
  asks for a line about every other file, and no later reply is held for those files.
- A chip's hover card under a reply moves left as far as it needs to end inside the screen; at 80
  columns it ran off the right edge.
- The band's hover popup pads every code to the widest one shown, so titles line up in one column
  past F9.
- The drawer's Filter and Status menus no longer stop at the drawer's bottom edge when the drawer
  sits above the prompt: the drawer grows to fit an open menu, a Filter menu taller than the
  drawer's room splits into columns, up to as many as the drawer's width holds, and what still
  does not fit scrolls with the drawer.
- The drawer's full view starts each item's body, options, and recommendation under its title,
  rather than at the drawer's first column.

The [real-path check](docs/release-check.md) ran on 2026-10-06 against Claude Code 2.1.291,
headless, on `main` with the version bump before the tag. The hook and ledger rows passed; the two
bash-mode rows are not yet run.

## [0.9.0] - 2026-10-05

### Added

- An Autonomy level setting in `/config` (`katharsis.autonomy`): `guided`, the default, keeps the
  style's "When a call is mine" test as it was; `standard` lets further publishing inside a scope
  you approved this session go ahead; `autonomous` adds pushing a branch the work created and
  opening or updating a PR from it once the work is verified, but not a push to the default branch
  or anything for a PR against a repo you can't push to. The prompt hook names a level other than
  `guided` on each turn, and a new section of the style says what each level moves.
- At `guided`, the drawer suggests `standard` under the latest reply once you have answered 50
  questions that carried a recommendation and taken it on at least 70% of them. **dismiss** hides
  the suggestion for good.

### Changed

- Katharsis needs Claude Code 2.1.287 or later, the first version that loads mods without a flag,
  and setup no longer checks `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS`. Setup used to fail without it,
  asking you to set it.

### Fixed

- The band above the prompt draws what other plugins put there beneath its own row. It used to
  replace them, so a second plugin's band never showed while Katharsis was the active style.
- A reply that another plugin draws keeps that plugin's drawing, with the code chips under it.
  Katharsis used to draw its own version of the reply in place of the other plugin's. Nothing
  changes for a reply Claude Code draws itself.

The [real-path check](docs/release-check.md) ran on 2026-10-05 against Claude Code 2.1.291,
headless, on `main` with the version bump before the tag. The hook and ledger rows passed; the two
bash-mode rows are not yet run.

## [0.8.0] - 2026-10-02

### Added

- A Status menu in the drawer picks all, open, or resolved items, carries the key to the row
  marks, and stays set between opens. A code you search for or open from a reply, the band, or
  show all appears whatever it says.
- The routing script ends its output with an `=== END: <type> ===` line, and the Stop gate
  counts a stamped turn whose output lacks it as a truncated read in `gate-misses.jsonl`, with
  the stamped type. A read cut short by `| head` used to pass as a full one.
- A Stop hook checks the reply's test, build, validation, lint, CI, verified, and count claims,
  and the ticked checks in a PR body or commit, against the session's tool results, and shows one
  `Katharsis check:` line for each contradiction. A word count taken with `grep -r` or `rg` over
  a folder and piped to `wc -l` is recounted over every file: the line names the files the count
  skipped when they hold the whole difference, and says nothing about skipped files when the
  recount agrees. `scripts/mistakes.sh --replay <transcript>`
  runs the same checks over a finished session, without the recount or any body file.
- A Bash call that replaces a file no earlier call named saves the earlier copy under
  `clobbered/`, shows one line with the command that restores it, and tells the model, through
  PreToolUse and PostToolUse hooks that run without function hooks. The copy and the record of
  the loss are readable only by you, and the record counts the lost lines without quoting them.
  A reply that then says nothing about it is held once for one appended line.

### Changed

- Drawer rows are a table: the code, a mark (a grey `○` while open or for a type that never
  closes, a green `✓` once answered, settled, or done, a red `✗` once dismissed, dropped, or
  withdrawn), and the title, which starts in the same column on every row and wraps instead of
  being cut off. Press the code to open the card, which no longer repeats the title. Each group
  heading counts its type under the search and filter, whatever Status hides, and for a type
  that can close, the open ones.
- A card's closing line names how the item ended, with a verb per way: `✓ Answered a`,
  `✓ Settled by AT3`, `✓ Done in AT3` for owed work, `✓ Cleared by` for a block, `✓ Retired by`
  for a risk, `✓ Lifted by` for a caveat, `✗ Dropped by X2` for anything an `X` line drops,
  `✗ Dismissed`, and `✗ Withdrawn by E2`. Only the mark and verb are coloured, green or red.
- A card's recommendation reads `Recommended:` in bold instead of a green arrow, and a question's
  reason is dim so its options stand out.
- A block or a risk now closes only on a later `AT`, `V`, or `X` line that cites it, where any
  coded line closed it, so an erratum or a finding that mentions one no longer marks it closed in
  the drawer.
- An `X` line that cites an unanswered question now dismisses it, marked `✗` in the drawer. An
  `X` line that names one option, such as `Q3b`, leaves the question open.
- A caveat now closes when a later `AT` or `V` line cites it, and a finding an erratum restates as
  `Withdrawn:` shows `✗ Withdrawn by E2` in the drawer instead of staying open.
- The writing-rule check no longer flags the colon in the style's own erratum forms,
  `Withdrawn: <why>` and `F3 as first written: <old title>`.

### Fixed

- A code written inside a code span, such as `kref Q4` or `Q3 a`, no longer closes the item
  with that code. Those spans hold examples, and each one closed an unrelated item.

- A coded line inside a `~~~` fence is an example and no longer reaches the ledger, and prose
  checks skip that fence as they skip a backtick fence. A fence now closes only on a bare run of
  its own mark, at least as long as the one that opened it.

- A line an erratum corrected without restating it no longer reads as true in the drawer. Its
  row carries a yellow `!` while open, and its card carries `! Corrected by E1` and the erratum's
  body. The writing-rule check counts such errata in each reply's `replies.jsonl` row without
  holding the reply.
- `/kdrawer` and the band work from the start of a session, in a new, forked, or cleared session
  alike. The drawer read the active-session marker the prompt hook writes, so `/kdrawer` was an
  unknown command until the first prompt; it now registers at session start and reads the output
  style from settings.

The [real-path check](docs/release-check.md) ran on 2026-10-02 against Claude Code 2.1.287,
headless, on the release branch before the tag. The hook and ledger rows passed; the two bash-mode
rows are not yet run.

## [0.7.0] - 2026-09-28

### Added

- A record per session in `sessions/<session id>.json` under the data directory: its working
  directory, branch, handoff parent, start and last-prompt times, each Katharsis version that ran
  it, and its transcript path once a reply finishes. From the third turn, a short model call names
  the session, and it renames it every 15 turns after that.
- `/katharsis:rules-check` finds rules in the instruction files Claude Code loads for a project
  (`CLAUDE.md`, `AGENTS.md` where it loads, `.claude/rules/`, and their `@` imports) that repeat
  or contradict the style, and suggests an edit for each. It changes a file only after you approve
  that edit, and asks separately for a file that reaches every project. Setup offers it at the end.

### Changed

- The style runs any check it can before making a claim, rather than writing the claim as a caveat, a
  next action, or a question. A caveat now names only a limit no check available that turn removes,
  and the guidance files no longer offer "say what would settle it" or "name what you did not reach"
  in place of the check. A correction to a finding the user already read goes out as an erratum,
  where two guidance files had told the model to leave it out.
- `kref` is now a Node.js command and needs Node.js 22.18 or later. Outside Claude Code it reads
  the newest session that ran in the current folder, or lists the sessions below it and asks which
  to open. `kref search <text>` finds items across every session, `kref sessions` lists sessions,
  `--json` prints one JSON document in the `katharsis.kref/1` format, and `--html` writes the page.
  `-h` now prints help. A code the current session lacks now comes back from the 5 newest sessions
  that define it rather than from every project, and `--all` lifts the cap. `--session <id>` opens
  any session, and `--here` keeps `kref search` to the current session or, where
  none is picked, to the sessions in that folder and below it.

- The prompt hook counts the next free code numbers itself instead of starting `kref.sh` on
  every prompt, and the drawer reads the ledger through the same code.

### Removed

- `kref-m`, `kref-h`, `kref -n`, and the short flags `-s`, `-c`, and `-m`. Use `kref`,
  `kref --html`, `--short`, `--chrono`, and the next-code line the prompt hook adds each turn.

### Fixed

- `/katharsis:setup` compares Claude Code versions without `sort -V`, which macOS `sort` lacks.
- `kref` linked into a folder on PATH, as the docs say to do, now finds its CLI. It looked for
  the CLI beside the link and failed with "Cannot find module".
- An answer to a question now wins over an older answer from earlier in the handoff chain. The
  prompt hook read the chain's answer files newest first, so the older answer could win.

The [real-path check](docs/release-check.md) ran on 2026-09-28 against Claude Code 2.1.284,
headless, on the release branch before the tag. The hook and ledger rows passed; the two bash-mode
rows are not yet run.

## [0.6.0] - 2026-09-25

### Added

- Dismiss a question you no longer care about with `x`, or with the word dismiss or cancel, such
  as `Q3 x` or `Q3 dismiss`. The drawer marks it `✗` with a dim `✗ Dismissed` line, and the
  prompt hook tells the model to drop it rather than act on any of its options.
- An `X` line that cites an `NA`, `MV`, or `W` now closes it as dismissed, marked `✗` in the
  drawer.
- A `telemetry/replies.jsonl` row for every finished message: the full model id, the last exchange
  type stamped, the word count, whether its last line outside `## Questions` asks, and a count per
  detector rule, with no reply text. A hold's repair gets its own row. The verifier's capture-only
  rules now land somewhere you can count.
- The prompt hook looks for a model note named for the running version, such as `opus-5-5.md`,
  before the family's note, so a lean one version shows no longer has to ride along on every version
  of that family.
- After a compaction, the prompt hook lists each owed item the ledger still has open, with its body
  and a question's options and recommendation, each shortened to 200 characters: next actions, your
  moves, waits, blocks, and questions, the oldest 12. The compaction summary's paraphrase of that
  list no longer stands in for it.

### Changed

- A closed item's card now gives the title of the line that closed it, such as
  `✓ Closed by AT22: added the missing test`, where it gave only the code for everything but a
  risk.
- The style and `styles/README.md` no longer let an inference authorize deleting data the session
  did not create or a force-push, and stop dependent work on a failure the model cannot explain,
  reporting it as a finding.

### Fixed

- A bare answer such as `2 a` to a question from an earlier round is now recorded. It used to be
  dropped whenever the number was past the latest round's length, so the question stayed in the
  Still open row after you answered it.
- `Q3 x-axis labels are wrong` no longer reads as an answer to Q3.
- README no longer lists a hold for a misplaced decision, which the verifier no longer holds, and no
  longer says coded items are exempt from ceilings.

The [real-path check](docs/release-check.md) ran on 2026-09-25 against Claude Code 2.1.283,
headless, on the release branch before the tag. The hook and ledger rows passed; the two bash-mode
rows are not yet run.

## [0.5.0] - 2026-09-25

### Removed

- `scripts/turn-reminder.sh`, the command-hook copy of the per-turn reminder. The prompt hook in
  `hooks/register.ts` does the whole job, so Katharsis now needs Claude Code 2.1.278 or later
  with `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1`. Without it, no reminder reaches the model and the
  Stop hooks stay idle.
- `docs/design.md`, `docs/evals/`, `docs/proposals/`, and `docs/research/`. The three rules every
  change follows now live in CONTRIBUTING.md and the pull request template, and the real-path check
  a release runs moved to `docs/release-check.md`, with the function-hooks variable it now needs.

### Added

- A documentation site at <https://openscribbler.github.io/Katharsis/>, built with Astro Starlight
  from `website/` and deployed to GitHub Pages on every push to `main` that changes it. It covers
  install, the exchange types, the reference codes, `kref`, and the drawer, including the Still open
  row. The demo GIFs moved from `docs/media/` to `demo/media/`, beside the scripts that record them.
- Demo GIFs in the README, rebuilt for the output style. One CI-triage prompt is answered under
  Claude Code's default style and under Katharsis, side by side, by each of Claude Sonnet 5,
  Opus 5, Opus 5.5, Fable 5, and Fable 5.1; the README shows Opus 5 and links the rest. A
  second GIF shows a session four days deep: the drawer and `kref` work through 226 coded items.
  `demo/` holds the sandbox repo, the verbatim captures, the recording scripts, and the steps to
  reproduce them.
- The Katharsis drawer, behind `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1`: a one-row band above the
  prompt with a label per code type that lists its latest titles on hover, a pane that groups every
  coded item by type and searches and filters them (`/kdrawer [query]`), and, in each reply,
  clickable codes plus a "Codes this turn" row whose hover cards name each code ("F3 · Finding 3").
  Codes and types are listed alphabetically. Under the latest reply, a "Still open" row names what
  someone still has to act on: open questions, your moves, blocks, and risks, the 3 newest of each
  with a count of the rest, so an unsettled question never drops out of sight. Its "show all" button
  opens them in the pane in full. A question closes on your answer or on a later action or check
  that cites it, as do next actions, your moves, and waits; a block or a risk closes on any later
  coded line that cites it. A closed code's card shows a check beside the code and what closed it:
  `✓ Answered: b · Closed by AT22`. A finding never closes, and its card lists the codes that cite
  it. The answer hint, `Ex: Q3 a or Q3 z <custom>`, shows on the row in your first 3 sessions and
  afterward only in a question's hover card; deleting `hint-sessions` in the data directory brings
  it back.
- Answers are read from your message without a model call: `1. a, 2. b`, `1a 2b`, `Q3: b`, one
  per line, or a numbered line of prose. An answer that reads only by position, or picks an option
  the question lacks, is confirmed with you before the model acts on it. `z` answers any question
  in your own words: `Q3 z - neither, keep both`.

### Changed

- The drawer opens a reply it redraws with `●`, the dot Claude Code draws, instead of `⏺`,
  which many terminal fonts render as a blue emoji. Those replies now look like every other reply.
- Every question, decision, and request for the user's input goes on its own line: a numbered
  question under `## Questions`, or an `MV` line for a step only the user can take. The detector
  now also flags a decision handed over in a prose sentence, such as "the PR is next whenever you
  want it", which it captures to the corpus without holding the reply.
- Setup checks that Claude Code is 2.1.278 or later and that `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1`
  is set, and prints the fix for either miss. It still grants the permission, but it exits 4 and
  leaves setup unfinished, so the session-start reminder asks again until both hold.
- Reference codes stay in the chat. Commit messages, PRs, tickets, docs, and files state the claim
  in words, because nobody reading them has the ledger that decodes a code.
- A coded line is written once. Later replies cite the code, and the drawer's row under the
  reply shows its card, so an item is never restated and reworded. Only an erratum restates a
  line. When the identity check does fire on a reworded item, the repair is one short line
  rather than an erratum for a claim that was never wrong.
- Replies act by default and ask far less. The model makes every call that is cheap to undo and
  asks only when a wrong answer is expensive or reaches past the machine and cannot be inferred.
  It never turns your own question back into a question, and at most two questions stay open.
  Replies no longer restate open questions, because the drawer lists them under the latest reply.
- Coded lines now sit under the topic they belong to, and replies no longer carry `## Findings`,
  `## Caveats`, or other sections that gather lines by code. Each fact appears once, and tables
  are used for values compared across items. `## Questions` stays the one grouped section.
- The `D` (Decisions) code is gone. A call worth knowing about is a clause in the `AT` line that
  carried it out, and routine steps are not reported.
- Progress notes sent while work runs carry no codes, and `E` errata cover only a factual claim
  from a finished reply that turned out wrong. The strongest case against a verdict is one
  optional `C` line. Ceilings now count coded lines.
- `kref` now shows everything by default: each item's full body, and for a question every option
  and the recommendation. `kref -s` shows titles only, and `-f` is gone. The ledger records the
  full body, a question's options and recommendation, and coded lines wherever they sit in a
  reply, but no longer lines quoted inside a code fence.
- `stop-verifier.sh` no longer holds a reply for an ask on a settled code's line. Its repair
  demanded an erratum plus a question, which made replies ask more and file errata for filing
  slips. The rule still records to the corpus.
- `stop-verifier.sh` now runs only in a session where Katharsis is the active style, as the other
  Stop hooks do. It had checked every reply in every session and could hold replies under another
  style.
- `telemetry/drift.jsonl` no longer records the title of a renumbered code, so no telemetry file
  holds reply text.
- The README, SECURITY.md, the design record, and the bug-report template now say that
  `ledger-stop.sh` can hold a reply as well as `stop-verifier.sh`. The README also documents the
  model notes, `kref -c`, `kref -n`, and which parts need python3.
- The real-path check's headless variant writes the style to the project's settings file. The
  hooks never read `--settings`, so the variant as written passed only where
  `~/.claude/settings.json` already named Katharsis.

The [real-path check](docs/release-check.md) ran on 2026-09-25 against Claude Code 2.1.282,
headless, on the release branch before the tag. The hook and ledger rows passed; the two bash-mode
rows are not yet run.

## [0.4.0] - 2026-09-22

### Added

- A model note per model family, in `styles/models/`. The prompt hook reads the active model and
  attaches the note for Fable, Opus, or Sonnet when the family changes and after a compaction,
  so each model gets the corrections Anthropic's prompting guide gives for its leans (D31).
- A decisions telemetry record per reply, `telemetry/decisions.jsonl`, counting questions,
  gate-shaped questions, re-asked questions, D lines, and lines carrying addresses. It holds
  counts only.
- A hooks module, `hooks/register.ts`, that Claude Code loads where function hooks are enabled
  (`CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1` on 2.1.278; the surface is early access and off by
  default). It takes over the per-turn reminder from `scripts/turn-reminder.sh`: the active style
  is read from the settings the engine runs under, and an untyped turn is told from the prompt's
  origin rather than from marker strings. The script exits at once when the module is loaded, and
  every other build runs the script alone as before.
- A Stop hook, `scripts/stop-verifier.sh`, that holds a reply once when it asks a decision from
  outside the Questions round, or opens by narrating the intended action. Its reason asks for an
  errata line plus the missing section, never for the reply again.
- `scripts/detect-reply.sh` and the word packs under `scripts/packs/`, which run the writing
  rules over a single reply and print one fix line per hit.
- The ledger hook, `scripts/ledger-stop.sh`, now holds a reply once when it gives a reference code
  a different claim than the one already on file for that session and carries no errata line
  naming that code. Its reason asks for an errata line plus the new claim under a fresh code,
  never for the reply again. A code renumbered across turns is recorded to
  `telemetry/drift.jsonl` in the data directory instead.
- The prompt hook now links a handoff chain. A prompt naming a `/tmp/punt-*.md` file whose
  contents carry a `Ledger parent: <id>` line records that pair under `ledger/chains/`, so the
  reference codes in the new session continue the parent's numbering instead of restarting at 1.

- A `## Prose headings` section in the styles README and both output styles: every idea in
  uncoded prose after the answer line sits under its own `##` heading, at most two paragraphs
  per heading, and a coded group of three or more items sharing a cause the answer line does not
  state opens with one sentence naming it. Items inside a group run most important first. The
  ledger hook records the per-reply heading counts to `telemetry/headings.jsonl`, counts only.

### Changed

- A correction keeps its code. The corrected line is restated under the original code ending
  with its erratum's code, and the E line holds the wording as first written, so one item never
  carries two codes (D30). The drift check passes such a restatement, and the verifier's repair
  texts ask for this form.
- Next actions start on the user's next message, so a reply no longer asks whether to start one,
  and an open question is asked once and then carried by code (D27).
- Craft calls that follow convention are made silently, and a D line holds only a call the user
  or a colleague would see (D28).
- A coded line states what is now true for the reader, and a path, hash, or command comes last as
  a pointer (D29).
- `scripts/turn-reminder.sh` no longer prints "<style> output style is active". Claude Code attaches
  that sentence itself on every turn of a custom style (seen on 2.1.278), so the line arrived twice.
  The hook is now silent for every style but Katharsis.
- The Questions form puts a blank line after the question line and after each option. Without
  them a markdown renderer folds the options into the question's paragraph, which is how the
  round read in clients that draw markdown rather than raw text.
- Every exchange type now carries a `## Questions` slot, including the three whose shape listed
  none, and the reference codes state when a decision is the user's to make rather than the
  model's.

### Fixed

- The ledger keeps a hyphen or colon inside a coded line's title. The unbolded title used to stop
  at the first one, so "Is ATD-1274 done for this session?" was stored as "Is ATD" and a line
  opening with a ticket key was stored as a code. The title now ends only at a dash with a space
  on both sides or a colon followed by a space, and a code prefix is letters with at most one
  inner hyphen. The verifier's code detector takes the same prefix.

The [real-path check](docs/release-check.md) ran on 2026-09-22 against Claude Code 2.1.280,
headless, on the release branch before the tag. The hook and ledger rows passed; the two bash-mode
rows are not yet run.

## [0.3.0] - 2026-09-04

Upgrading from 0.2.x: run 0.2.1's `scripts/uninstall-rules.sh apply` before installing this
version. 0.3.0 removes the rules, the managed block, and the uninstaller that reverses them, and
the `~/.claude/katharsis/` directory 0.2.x wrote has to be gone before 0.3.0 can put its symlink
there. The 0.2.1 scripts are at the
[`katharsis--v0.2.1`](https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.2.1)
tag.

### Added

- Two output styles, `katharsis:Katharsis` and `katharsis:Katharsis coding`, with one body: the
  model classifies each message into one of 11 exchange types, reads the guidance file for that
  type, and shapes the reply to its ceiling, opening line, and exclusion list. The second style
  keeps Claude Code's built-in software-engineering instructions.
- `styles/`, one guidance file per exchange type, each with cues, a ceiling, a shape,
  ambiguities, a verification list, and examples, plus the `README.md` that holds the rules
  shared by all of them.
- `scripts/katharsis-exchange-style.sh`, which prints a type's guidance file into the model's
  context and stamps the type. The model runs it once per typed turn.
- Four hooks, wired by `hooks/hooks.json`: a SessionStart hook that points `~/.claude/katharsis`
  at the plugin, a UserPromptSubmit hook that prints the per-turn reminder and the next free code
  numbers, and two Stop hooks, one that records a skipped classification to telemetry and one
  that writes every reference-coded item in the reply to a ledger. No hook blocks a reply.
- `kref`, which reads the ledger back by code or prefix, in the terminal or as an HTML page, so
  `F3` resolves after a compaction or in a later session. `bin/kref`, `kref-m`, and `kref-h` wrap
  it for bash mode.
- `/katharsis:setup` and `scripts/setup.sh`, which add the one `permissions.allow` entry the
  routing script needs and name the two styles.
- `~/.claude/katharsis-data/`, where the ledger, the telemetry, and the stamps live. It outlives
  the plugin.

### Removed

- The rule files under `rules/`, the loader, and the two machine-readable contracts.
- The pre-substituted build under `dist/`.
- `katharsis-setup` in its rules form, `katharsis-audit`, and `writing-examples`.
- `scripts/setup-rules.sh`, `uninstall-rules.sh`, `settings-edit.sh`, `profile-alias.sh`,
  `detect-prose.sh`, `audit-rewrite.sh`, `memory-inventory.sh`, and `make-dist.sh`, with their
  test suites.
- The managed block in the memory file, the install manifest, and the `kclaude` launch wrapper.
- `demo/`, the two README GIFs, and the evals that measured the rules: `ci-triage.md`,
  `ci-triage-compared.md`, `setup-skill.md`, `output-styles.md`, and the captures behind them.
- `docs/uninstall.md`. Uninstalling is `/plugin uninstall katharsis@openscribbler`, and the
  README says what stays behind.
- The rule-proposal issue template.

The [real-path check](docs/release-check.md) ran on 2026-09-04 against Claude Code 2.1.261,
headless, after the tag. The hook and ledger rows passed; the two bash-mode rows are not yet run.

## [0.2.1] - 2026-08-28

### Added

- A side-by-side demo GIF at the top of the README, replaying one CI-triage prompt answered by
  Claude Opus 5 with the rules and without them. `docs/evals/ci-triage.md` records the method and
  the numbers, `docs/evals/captures/` holds both replies verbatim, and `demo/` holds the sandbox
  repo, the prompt, and the tooling to reproduce both captures and rebuild the GIF.
- `docs/evals/`, an index of every measurement behind the README's claims, with the rules that
  keep two evals comparable. `docs/output-styles.md` moved to `docs/evals/output-styles.md`.
- `docs/evals/ci-triage-compared.md`, which pairs the two CI-triage replies part by part as text,
  because a GitHub-rendered GIF cannot be paused. Both replies appear in full.
- A second GIF in the README's Install section, replaying one real `katharsis-setup` run from
  discovery through the plan to the files written. `demo/capture-setup.txt` is the abridged
  script the GIF replays, and `demo/README.md` says what the abridgement cut.
- `docs/evals/setup-skill.md`, which runs `katharsis-setup` end to end with the rules loaded and
  without them. A skill fixes what has to be said, so the eval isolates the structural half of
  what the rules do: six bare questions became six carrying lettered options and a recommendation
  each, nine findings and actions gained a reference code, and 21 em dashes fell to 2, at a reply
  length that did not move. Both runs are stored verbatim under `docs/evals/captures/`.

### Changed

- The README leads with what changes in your replies rather than an inventory, and a new "Choices
  setup offers" section says what each setup decision does, why it exists, and when to pick it.
  The inventory stays, lower down, as "What's included".
- Prose across the repo names the shipped rules "the built-in rules" instead of counting them, so
  adding a rule does not leave a stale number in a dozen files.
- The README no longer says the audit rewrites the reference counts in the rule text, because that
  byproduct raised more questions than it answered. The audit's measurement, its before/after
  pairs, its gated rule proposals, and the memory inventory are unchanged.
- `demo/player.sh` reads the prompt from the replay file rather than carrying one prompt in the
  script, so one player serves both GIFs. A line starting with `> ` prints as a dimmed user turn,
  and code-fence lines are dropped.

## [0.2.0] - 2026-08-28

### Added

- A generic build of the rule files at `dist/rules/`, with every `{{PLACEHOLDER}}` already
  substituted: `READER_NAME` becomes "the user", and the rest take the defaults
  `rules/placeholders.yaml` declares. It serves distribution channels with no setup step, such
  as a cross-tool package manager or registry. `scripts/make-dist.sh` regenerates it, and the
  test suite fails when `rules/` and `dist/rules/` drift.

- Setup reports the installed Claude Code output style with measured guidance: Concise
  compounds with the rules, the default works as installed, and Explanatory or Learning
  re-add the narration the rules remove. The measurements are in `docs/evals/output-styles.md`.

- A system-prompt append mode: `setup-rules.sh apply --wrapper` writes a `kclaude` launch
  wrapper that concatenates the installed rule files plus `promoted.md` at every launch and
  execs `claude --append-system-prompt-file`, so the rules load only in sessions started
  through it. `scripts/profile-alias.sh` appends one alias line for the wrapper to a shell
  profile, records the profile path, the line, and the pre-append hash in the manifest, and
  the uninstall reverses both. The manifest version is now 2, and older uninstallers refuse
  a version-2 manifest rather than orphaning the alias line.

## [0.1.0] - 2026-08-27

### Added

- A MOAT attestation for the rule set: `.moat/publisher.yml` declares `rules/` as the
  `katharsis-rules` item, so every push to `main` signs it beside the three skills.
- A MOAT registry: `.github/workflows/moat-registry.yml` verifies the publisher attestation,
  signs each item under its own identity, and publishes a signed `registry.json` to the
  `moat-registry` branch, so every item is `Dual-Attested`. `SECURITY.md` documents what the
  attestations cover and how to check them.
- Three rule files under `rules/`, a loader, and the five-placeholder contract in
  `rules/placeholders.yaml`.
- `katharsis-setup`, which discovers the installer's memory file and conventions on disk,
  asks which rule files to install, substitutes the placeholders, generates a `loader.md` that
  imports the chosen files, and writes one managed block.
- `katharsis-audit`, which rewrites the reference counts from the installer's own transcripts,
  builds before/after pairs, gates rule proposals on evidence, and audits the memory store.
- `writing-examples`, with one worked pair per rule and three full-message rewrites.
- `scripts/detect-prose.sh`, which counts one failure mode per built-in rule in session logs with no
  model in the loop.
- A reversible install: every write lands in `.katharsis-install.json`, and
  `scripts/uninstall-rules.sh` and `scripts/settings-edit.sh` reverse only what it records.

[Unreleased]: https://github.com/OpenScribbler/Katharsis/compare/katharsis--v0.14.0...HEAD
[0.14.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.14.0
[0.13.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.13.0
[0.12.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.12.0
[0.11.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.11.0
[0.10.1]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.10.1
[0.10.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.10.0
[0.9.2]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.9.2
[0.9.1]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.9.1
[0.9.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.9.0
[0.8.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.8.0
[0.7.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.7.0
[0.6.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.6.0
[0.5.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.5.0
[0.4.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.4.0
[0.3.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.3.0
[0.2.1]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.2.1
[0.2.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.2.0
[0.1.0]: https://github.com/OpenScribbler/Katharsis/releases/tag/katharsis--v0.1.0
