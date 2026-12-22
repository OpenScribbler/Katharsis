# The A/B harness

A guidance change ships only after it clears a bar fixed before the run. `tests/ab.py` runs the
comparison: a fixed prompt set, one reply per prompt under the baseline style and one under the
changed style, the pairs judged blind in a shuffled order, and a report of wins against the bar.

## A run, step by step

1. **Write the prompt set.** A JSON list of prompts, each with an `id` (lowercase letters, digits,
   and hyphens) and a `message`, plus an optional `context` that stands for the conversation before
   the message. Every prompt must be answerable without doing work, because each brief tells the
   generating subagent to read and search files and change nothing. That limit is an instruction
   the subagent follows, not a sandbox. A work request needs a `context` that holds the work's
   results, or the replies describe edits that never happened. `tests/ab-dry-run.json` is a small example.
2. **Register the bar and start the run.** The bar is `WINS/PAIRS`, and `PAIRS` must equal the
   number of prompts:

   ```
   python3 tests/ab.py init RUN --prompts set.json --baseline ../katharsis --changed . --bar 20/30
   ```

   Each side is a plugin root, such as `main` and a worktree. `init` copies each side's
   `output-styles/` and `styles/` into `RUN/sides/`, so editing a worktree after `init` changes
   nothing about the run. It labels the sides `a` and `b` at random and uses only the labels in
   snapshot, brief, and reply paths, so a reply that cites a path names no side. The mapping sits in
   `RUN/run.json`, and each brief tells its subagent to read nothing in the run but its own style
   files. It writes one brief per prompt per side into `RUN/briefs/`, and the
   generator's instructions into `RUN/generate.md`. The bar sits in `RUN/run.json`, and no command
   changes it.
3. **Generate the replies.** Start one interactive Claude Code session, on bigbiscuit for a long
   run, and give it `RUN/generate.md`. It spawns a subagent per brief, and each subagent writes its
   reply to `RUN/replies/`. `python3 tests/ab.py status RUN` lists the replies still missing.
4. **Shuffle.** `python3 tests/ab.py blind RUN` shuffles the pair order and which side shows first
   in each pair, writes `RUN/judge/NN.md` for each pair, with any snapshot path a reply cites shown
   as `<side>/`, and keeps the mapping in `RUN/key.json`. It refuses a second shuffle, so the order
   stays as first drawn.
5. **Judge.** `python3 tests/ab.py judge RUN` shows each pair from `RUN/judge/` and records `1`,
   `2`, or `t` for a tie in `RUN/verdicts.jsonl`. It never reads the key, and it reads only the
   pair files `blind` wrote, so notes you keep in `RUN/judge/` are safe. A second verdict on a pair
   counts as nothing. Stop at any point with end of input (`Ctrl-D`), and the next `judge` resumes
   at the first unjudged pair. To read a pair somewhere else, open `RUN/judge/NN.md`, and never
   `RUN/key.json`, `RUN/run.json`, `RUN/replies/`, `RUN/briefs/`, or `RUN/sides/`: each of them
   ties a reply to its side.
6. **Report.** `python3 tests/ab.py report RUN` unblinds the verdicts and prints the changed
   side's wins, losses, and ties against the bar. For a change meant to cost less while replying
   no worse, a run that `init` registered with `--max-losses N` passes when the changed side loses
   at most `N` pairs, since ties are the verdict such a change hopes for. The ceiling is stored
   with the run before any reply exists, as the wins bar is; state it in the PR. It exits 0 on `result: pass` and 1 on
   `result: inconclusive`. A run with pairs still unjudged is inconclusive, and its report shows only
   how many pairs are judged, because counts read between verdicts would unblind the pair just
   judged. An inconclusive run
   blocks the change.

## What the replies stand for

Each reply comes from a subagent that is handed the side's style as text and told to follow it as
its system prompt. Where the style says to run the routing script, the subagent reads what that
side's own script prints instead: `init` runs each side's `scripts/katharsis-exchange-style.sh`
against its snapshot for every type, plain and with `--full`, and keeps the output in
`RUN/sides/<label>/script/`. A side whose script prints the whole guidance file shows the whole
file, and one whose script prints a single line shows that line. That reproduces the style, the
guidance files, and what the script hands the model. It leaves out the hooks: no prompt-hook
context, no stamp, no Stop-hook hold, and no model note, because the prompt hook attaches those. A change that works through a hook needs a live session to
test, and the harness does not reach it.

A subagent also loads what any session in its working directory loads: the project's instruction
files and the parent session's git snapshot. Both sides get the same, so the comparison holds, but
a reply can cite them. Start the generating session in a directory whose instruction files you
want the replies to see.

## What a run keeps

The prompt set, the two snapshots, the briefs, the replies, the key, and the verdicts. The only
message text a run holds is its prompt set and the replies to it. Keep each run directory outside the repo, and cite
it in the PR that the run decides.
