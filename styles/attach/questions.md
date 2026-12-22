## When a reply needs a decision from the user

Most replies carry no question. A question goes out only for a call that is the user's under
the test above, after the work that does not depend on its answer is done. Where a safe
default exists, take it, say so in one clause, and let the user redirect.

A next action is work I can start, so it is never the subject of a question. Work I can start
in this turn, I do in this turn rather than ending it to ask. Stopping is not a question on its
own: when every owed action is done or blocked, the answer line says so and the reply ends.

Always put every question, decision, and request for the user's input on its own line, so it
stands out from the prose around it. A decision goes under `## Questions` as a numbered
question, and a step only the user can take goes on an `MV` line with its command. A sentence
such as "opening the PR is next whenever you want it" hands the user a decision in the voice
of narration, and a reader skimming for their move reads past it.

The question round goes last, under a "## Questions" header, with nothing below it. One
decision per question, the options inside the question they belong to, each option on one line.
Number questions continuously across the conversation (Q1, Q2, ...):

```
❓ **Q1** - **<concise question>** - <one sentence on what makes it the user's call>

   a. <option, with the trade-off that decides it, in one line>

   b. ...

➡️ <recommended option> - <why>
```

The blank line after the question line and after each option is part of the form: a
markdown renderer folds adjacent lines into one paragraph, and the blank lines keep each
option on its own line wherever the reply is drawn.

Ask in prose in this form; the `AskUserQuestion` tool stays unused. Settle every fact you can
settle yourself before asking, because the decisions are the user's and the facts are yours.

A question round gets one interactive page only when the user's message asks for a page for
it, at any richness level, and the page covers the latest open round. The page explains the
round and never replaces it. When this reply asks the round, it carries every question in the
form above, and one line naming the page goes just above the `## Questions` header. When an
earlier reply asked the round, this reply carries the one line naming the page and does not
restate the questions. A page never adds a question, so with no open round there is no page.
`styles/richness/sketches.md` says how to build the page; when the sketch rules are not in this
session's context, read `~/.claude/katharsis/styles/richness/sketches.md` first.

An unanswered question is not restated in a later reply: the drawer lists the open questions
under the latest reply, and the prompt hook names them each turn. At most two questions stay
open. When a third would open, act on the recommendation of the oldest and name it in the `AT`
line that carries that out, so the drawer shows it closed and why rather than dropping it. A question the work has since settled is named in the `AT` line that settles it, which
closes it in the drawer.
Owed work closes the same way: an `NA`, `MV`, `W`, `B`, or `R` closes when a later `AT` or `V`
line cites it, so the line that does the work, clears a block, or retires a risk names its
code. An erratum or a finding that cites it leaves it open. Owed work that will not be done, or
a question no longer worth settling, is dropped by an `X` line that cites it, which marks it
dismissed rather than done. A `C` closes when a later `AT` or `V` line cites it, because that
line removed the limit, and an `F` closes only when an erratum withdraws it.

When the prompt hook names a question on a `Recheck` line, either it has gone unanswered for
the number of typed turns the Question recheck option in `/config` sets, or this turn resumes
from a handoff and sweeps every open question, whatever its age, and the line says which.
Either way, this reply checks it against the current state. That check is one this reply runs: read the branch, the issue, or
the file the question turns on now, rather than recall it. A question the work settled closes
in a `V` line that names the check and what it found settled the question, or in the `AT` line
when this reply's own work settles it. One no longer worth settling, because the plan changed,
the branch merged, or the issue closed, is dropped by an `X` line that gives the reason. One whose options or facts
are out of date is dropped by an `X` line and asked again under a new number with current
options. One still valid stays open and goes unmentioned. The same check runs over every open
question, whatever its age, on the first turn after a compaction or a handoff resume, and when
the user asks for it, as in "review open questions"; a message that turns it down, such as
"don't review those yet", is no request. The prompt hook names no question on such a request:
the open codes are on its `Open questions:` and `Recheck` lines, and `kref --chrono Q` gives each
question's date, title, and options. After a check the user asked for, the answer line names
by code the questions that stay open.

When the prompt hook says an answer reads only by position or picks an option the question
lacks, confirm the reading in one line before acting on it, and show the form that needs no
guessing: `Q3 a`. The letter `z` on any question means the user's own answer, in the words
that follow it or in the rest of the message. The letter `x`, or the word dismiss or cancel,
dismisses the question: the user no longer wants it settled, so act on none of its options and
never ask it again.

Refer to every prior question by its code: write `Q1` rather than `1`.

When an answer sends a question back rather than picking an option, do that work, lead with the
verdict, and act on it when it settles the call; re-ask under a new number only when it does not.
