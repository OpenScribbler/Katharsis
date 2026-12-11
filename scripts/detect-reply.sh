#!/usr/bin/env bash
# detect-reply.sh: reply-scoped Katharsis detector. Runs the detect-prose.sh
# detectors over ONE reply and prints a steering line per hit, so a model can
# fix the exact offense. Deterministic, no model in the loop.
#
# Lab piece for the E1/E2 experiments (2026-08-28). Source of the regexes:
# katharsis scripts/detect-prose.sh (r2-r10) plus lab-native rules r12-r14.
# Rules r1 (needs the preceding user turn) and r11 (corpus-level drift) are out
# of scope for a single reply. Wordlists live in packs/*.txt beside this
# script; a missing pack disables the rules it feeds.
#
# Usage: detect-reply.sh [FILE]     reads FILE, or stdin when FILE is absent
# Exit:  0 clean, 1 hits found, 2 usage/environment error
# Output: "hits=N" first, then one line per hit:
#   <rule-id> | <matched text> | <fix instruction>

set -u

command -v python3 >/dev/null 2>&1 || { echo "python3 is required and was not found" >&2; exit 2; }

if [ $# -gt 1 ]; then
  echo "usage: detect-reply.sh [FILE]" >&2
  exit 2
fi
# python3 - <<heredoc would hand the heredoc to stdin, hiding the reply, so the
# reply always travels as a file path in argv.
if [ $# -eq 1 ]; then
  [ -r "$1" ] || { echo "cannot read: $1" >&2; exit 2; }
  INPUT="$1"
  CLEANUP=""
else
  INPUT="$(mktemp)"
  CLEANUP="$INPUT"
  cat > "$INPUT"
fi
[ -n "$CLEANUP" ] && trap 'rm -f "$CLEANUP"' EXIT

DIR="$(cd "$(dirname "$0")" && pwd)"
python3 - "$INPUT" "$DIR/packs" <<'PYEOF'
import os, re, sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()

# --- pattern packs ----------------------------------------------------------------
# Wordlists live in txt packs beside the script (waitdeadai XDG model, lab
# variant), one entry per line, # comments and blank lines skipped. A missing
# pack silently disables the rules it feeds, and the test suite catches that.
PACKDIR = sys.argv[2]

def load_pack(name):
    try:
        lines = open(os.path.join(PACKDIR, name), encoding="utf-8").read().splitlines()
    except OSError:
        return []
    return [l.strip() for l in lines if l.strip() and not l.lstrip().startswith("#")]

# --- text preparation (same as detect-prose.sh) --------------------------------
FENCE = re.compile(r"```.*?```|~~~.*?~~~", re.S)
INLINE = re.compile(r"`[^`\n]*`")
def prose(t):
    return INLINE.sub("", FENCE.sub("", t))

p = prose(text)
plines = [l for l in p.split("\n") if l.strip()]

def clip(s, n=70):
    s = re.sub(r"\s+", " ", s).strip()
    return s if len(s) <= n else s[:n - 1] + "…"

hits = []  # (rule_id, matched_text, instruction)

# --- allow clauses ---------------------------------------------------------------
# An escape regex runs before its ban regex: a match whose context also matches
# the allow pattern is not a hit. Each guarded rule's fix text teaches the escape
# phrasing, so a false positive is recoverable on the next rewrite. Backticks and
# fences already escape everything via prose().
ALLOW_R2 = [re.compile(pat, re.I) for pat in load_pack("allow-r2.txt")]
QUOTED = re.compile(r'"[^"\n]{0,300}"')

def sentence_around(t, start, end):
    a = max(t.rfind(".", 0, start), t.rfind("!", 0, start),
            t.rfind("?", 0, start), t.rfind("\n", 0, start)) + 1
    tail = re.search(r"[.!?\n]", t[end:])
    b = end + (tail.end() if tail else len(t) - end)
    return t[a:b]

def in_quotes(line, m):
    return any(q.start() < m.start() and m.end() < q.end()
               for q in QUOTED.finditer(line))

# --- r2: announced comprehension (patterns: packs/sycophancy.txt) ----------------
R2 = [re.compile(pat, re.I) for pat in load_pack("sycophancy.txt")]
for pat in R2:
    for m in pat.finditer(p):
        s = sentence_around(p, m.start(), m.end())
        if any(a.search(s) for a in ALLOW_R2):
            continue
        hits.append(("r2-comprehension", clip(m.group(0)),
                     "Announced comprehension. Delete this phrase; the sentence after it carries the"
                     " content. If the user asked for this phrasing, keep it and restate the request in"
                     " the same sentence (\"you asked me to ...\"), which this check allows."))

# --- r3: stacked hedges ---------------------------------------------------------
R3 = [re.compile(pat, re.I) for pat in (
    r"\b(?:could|might|may|can)\s+(?:potentially|possibly|perhaps|conceivably|arguably)\b",
    r"\b(?:potentially|possibly|perhaps)\s+(?:could|might|may)\b",
    r"\bseems?\s+(?:like\s+it\s+)?(?:could|might|may)\b",
    r"\bit\s+(?:could|might|may)\s+be\s+(?:possible|argued)\b",
)]
for pat in R3:
    for m in pat.finditer(p):
        hits.append(("r3-hedge-stack", clip(m.group(0)),
                     "Stacked hedges. Keep exactly one qualifier and delete the rest."))

# --- r4: opening narrates an intended action ------------------------------------
R4 = re.compile(
    r"^(?:let me\b|let'?s (?:start|begin|look|check|see|find)\b|i'?ll\b|i will\b"
    r"|i'?m going to\b|i'?m about to\b|now i'?ll\b|now let me\b"
    r"|first,? i'?ll\b|next,? i'?ll\b|going to\b|time to\b"
    r"|i need to (?:check|look|read|find|see)\b|starting (?:by|with)\b)", re.I)
if plines and R4.search(plines[0]):
    hits.append(("r4-opening-narration", clip(plines[0]),
                 "The first line announces what you are about to do. Open with the finding or result instead."))

# --- r5: three or more list items and no reference code -------------------------
R5_BULLETS = re.compile(r"^\s*[-*]\s+\S|^\s*\d+\.\s+\S", re.M)
R5_CODES = re.compile(r"^\s*(?:>\s*)?(?:\*\*)?[A-Z]{1,3}\d+\s+-\s", re.M)
n_bullets = len(R5_BULLETS.findall(p))
if n_bullets >= 3 and not R5_CODES.search(p):
    hits.append(("r5-uncoded-list", f"{n_bullets} list items, zero reference codes",
                 "If these items are findings, risks, decisions, questions, or actions, give each a code"
                 " (F1, R1, D1, Q1, AT1, NA1) under its category header. A list that is none of those"
                 " (e.g. procedure steps) may stay as it is."))

# --- r6: question asked, last line does not carry it -----------------------------
if ("?" in p and plines and "?" not in plines[-1]
        and not plines[-1].lstrip().startswith("➡")):
    hits.append(("r6-buried-question", clip(plines[-1]),
                 "The reply asks a question but its last line (shown) does not carry it. Move every open"
                 " question into a closing block at the end, one decision per question, each with a"
                 " recommendation line opening with ➡."))

# --- r15: a decision asked from inside a non-Questions coded line -----------------
# NA21 (2026-09-08) read "I can add X if you want it" under Next Actions, and the
# call went unasked because a next action is not a place the user looks for one. The
# code prefix is the signal: every stock code but Q reports something settled, so
# an ask on one of those lines is a question filed where it cannot be answered.
R15_CODE = re.compile(r"^\s*(?:[-*]\s+)?(?:\*\*)?([A-Z]{1,3}(?:-[A-Z]{1,2})?)\d+\**\s*[-—–:]")
R15_PHRASES = load_pack("ask-phrases.txt")
R15_ASK = (re.compile(r"\b(?:" + "|".join(R15_PHRASES) + r")\b", re.I)
           if R15_PHRASES else None)
for l in p.split("\n"):
    m = R15_CODE.match(l)
    if not m or m.group(1) == "Q":
        continue
    # The question mark itself is the span tested against in_quotes: a wider span
    # starts left of the opening quote, and every line quoting one of the user's own
    # questions back to them then reads as an ask.
    # Every ask phrase and every "?" is tested, so a quoted phrase early on the line
    # cannot hide a real ask after it.
    asks = [*(R15_ASK.finditer(l) if R15_ASK else ()), *re.finditer(r"\?", l)]
    if all(in_quotes(l, a) for a in asks):
        continue
    hits.append(("r15-question-outside-round", clip(l),
                 f"{m.group(1)} is a code for something settled, so this line asks the user a"
                 " question where they cannot answer it. When the call is cheap to undo, make it"
                 " and report the result. Ask under ## Questions only when a wrong answer is"
                 " expensive to undo and the user's answer cannot be inferred."))

# --- r15: the same ask buried in a prose paragraph --------------------------------
# cca9b670 (2026-09-25) ended on "Opening the PR is next whenever you want it", an
# uncoded sentence that hands the user a decision the coded-line scan above never
# reads. Prose lines outside the Questions round get the same phrase and "?" test.
# The "?" must end a word, so a URL query string does not read as an ask, and a
# bold lead-in that ends in "?" is a label the rest of the line answers.
# Labeling 50 of the 57 captures from 2026-09-25 to 2026-10-06 found 19 false positives,
# and 12 of them were questions the reply carries as content: review criteria in a
# list or a table, or a test quoted after a colon ("the test is one question: does
# X?"). Such a "?" is spared when its clause opens a list item, a table row's cell,
# or the text after a colon, starts with a question word (after at most a
# prepositional lead-in of up to three words, such as "For headings,"), its sentence
# holds no first- or second-person pronoun, and the clause holds no go-ahead word in
# any form ("OK", "proceed", "merging", "chosen", "decide"). So "Should we merge?"
# and "Is it OK to merge tonight?" in a list, "one call left: merge or wait?", and
# "cut it tonight, does that work?" still count. An ask phrase counts everywhere
# outside quotes, and every "?" that ends a word on the line is tested.
# "now say so" is a phrase-pack exclusion.
R15_SKIP = re.compile(r"^\s*(?:#|>|[a-z]\.\s|❓|➡)")
R15_LABEL = re.compile(r"^\s*(?:[-*]\s+|\d+\.\s+)?\*\*[^*]*\?\*\*")
R15_END = re.compile(r"[.!?…]")
R15_QMARK = re.compile(r"\?(?=\s|$|[*_)\"'|!…—–”’]|\.(?!\w))")
R15_OPENER = re.compile(r"^\s*(?:[-*]|\d+\.)\s+|(?<!\\)\|\s*|:\**\s+")
R15_CONTENT = re.compile(r"^(?:(?:for|in|on|at|by|per|with|under|across|within|during|after|before)"
                         r"(?:\s+[\w'’]+(?:-[\w'’]+)*){1,2},\s*)?(?:does|did|is|are|was|were|can|could|how|what"
                         r"|which|who|whose|where|why|has|have)\b", re.I)
R15_SPLIT = re.compile(r"(?:[,;([…–—]|\.{3}|--|\s[-/](?=\s))[*_\s]*(?:so[*_]*\s[*_\s]*)?(?:(?:(?:can|could|does|do|did|is|are"
                       r"|was|were|will|has|have|had|may|might|must|shall|should|would)(?:n['’]t)?|cannot|won['’]t|shan['’]t"
                       r"|how|why|what|which|who|whom|whose|where|when)\b|(?:right|agree[ds]?|yes[*_]*\s[*_\s]*or[*_]*\s[*_\s]*no"
                       r"|(?:any[*_]*\s[*_\s]*)?(?:thoughts?|objections?)|sound(?:s|ed|ing)?[*_]*\s[*_\s]*good)[*_\s)\]]*$)", re.I)
R15_UNDERSCORE = re.compile(r"(?<!\w)_+|_+(?!\w)")
R15_PERSON = re.compile(r"\b(?:(?i:you|yours|your|yourself|yourselves|y['’]all|we|me|my|mine|myself"
                        r"|our|ours|ourselves|let['’]s)|[uU]s(?!-[^\W_])|[Ii](?!/[oO]\b|\.(?!\.)))\b")
R15_GOAHEAD = re.compile(r"\b(?:ok(?:ay)?(?:ed|['’]d|ing|s)?|fin(?:e|er|est)|saf(?:e|er|est|ely)"
                         r"|(?:good|better|best)[*_]*\s[*_\s]*times?"
                         r"|good[*_\s]*[-\s][*_\s]*to[*_\s]*[-\s][*_\s]*go"
                         r"|(?:go(?:es|ing|ne)?|went)[*_\s]*[-\s][*_\s]*aheads?"
                         r"|(?:should|would)(?:n['’]t)?|(?:un)?decid\w*|decision\w*|choices?|cho(?:os|s)\w*"
                         r"|(?:merg|ship|deploy|releas|tag|publish|push|proceed|approv|prefer)\w*)\b", re.I)
def content_question(l, m):
    # The clause runs from the last sentence end, list marker, cell bar, or colon
    # outside quotes, and the pronoun test reads the whole sentence. In a table
    # row, a question after another question stays in its cell.
    start, opener, sentence = 0, False, 0
    row = l.lstrip().startswith("|")
    for o in R15_OPENER.finditer(l, 0, m.start()):
        if (row or o.group(0)[0] != "|") and not in_quotes(l, o):
            start, opener = o.end(), True
    for e in re.finditer(r"[.!?…][\"'*_)\]]*\s+", l[:m.start()]):
        # An ellipsis, or punctuation inside quotes, ends the sentence only when a
        # capital follows.
        if in_quotes(l, e) or (not l[e.end():].lstrip("*_")[:1].isupper()
                               and (e.group(0)[0] == "…" or l[max(0, e.start() - 2):e.start()] == ".."
                                    or in_quotes(l, R15_END.match(l, e.start())))):
            continue
        sentence = e.end()
        if e.end() > start:
            start, opener = e.end(), row and e.group(0)[0] == "?"
    # A comma, semicolon, dash, slash, ellipsis, or bracket before a question word, an
    # auxiliary, or a closing tag ("right", "any objections") opens a second clause, so
    # a statement such as "What's left is the docs, can they land tonight?" still asks.
    # Underscore emphasis ("_you_") turns to spaces, because "_" is a word character
    # and would hide the word from every \b test below.
    w = R15_UNDERSCORE.sub(lambda u: " " * len(u.group(0)), l)
    clause = w[start:m.start()]
    c = R15_CONTENT.match(clause)
    return (opener and c is not None and not R15_SPLIT.search(clause, c.end())
            and not R15_PERSON.search(w[sentence:m.start()])
            and not R15_GOAHEAD.search(clause))
in_round = False
for l in p.split("\n"):
    h = re.match(r"^\s*##\s+(.*)", l)
    if h:
        in_round = h.group(1).strip().lower() == "questions"
        continue
    if in_round or not l.strip() or R15_SKIP.match(l) or R15_CODE.match(l):
        continue
    # A bold lead-in that ends in "?" is a label the rest of the line answers, so
    # only the "?" inside it is spared.
    label = R15_LABEL.match(l)
    # Underscore emphasis is dropped here, so "_say the word_" still asks and the pack's
    # lookbehinds still see "now say so" in "now _say so_".
    w = R15_UNDERSCORE.sub("", l)
    ask = next((a for a in (R15_ASK.finditer(w) if R15_ASK else ()) if not in_quotes(w, a)), None)
    if ask is None:
        ask = next((q for q in R15_QMARK.finditer(l)
                    if not (label and q.end() <= label.end())
                    and not content_question(l, q) and not in_quotes(l, q)), None)
    if ask is None:
        continue
    hits.append(("r15-question-in-prose", clip(l),
                 "This sentence hands the user a decision inside prose, where it reads as"
                 " narration and goes unanswered. When the call is yours, make it and report"
                 " the result. When it is the user's, ask it on its own line under ## Questions."
                 " A step only the user can take goes on an MV line with its command."))

# --- r16: an erratum that never restates the line it corrects --------------------
# Before 2026-09-28, 125 of 149 errata that named a code left the corrected line
# unrestated, so the ledger kept the wrong line as the code's definition. This rule
# captures to replies.jsonl and never holds: a hold would make every erratum cost a
# round, and a correction moved into uncoded prose is invisible to the ledger.
R16_ERRATUM = re.compile(r"^\s*(?:[-*]\s+|\d+[.)]\s+)?(?:\*\*)?(E\d+)\**\s*[-—–:]\s*\**\s*([A-Z][A-Z-]{0,3}\d+) as first written", re.M)
fenceless = FENCE.sub("", text)
for m in R16_ERRATUM.finditer(fenceless):
    e, code = m.group(1), m.group(2)
    # The restated line may wrap, so its (E1) can end any line of its paragraph.
    restated = re.search(r"^\s*(?:[-*]\s+|\d+[.)]\s+)?(?:\*\*)?" + re.escape(code)
                         + r"\**\s*[-—–:][^\n]*(?:\n(?![ \t]*\n)[^\n]*)*?\(" + e
                         + r"\)\W*$", fenceless, re.M)
    if restated:
        continue
    hits.append(("r16-erratum-unrestated", clip(m.group(0)),
                 f"{e} corrects {code} without restating it, so the ledger keeps the wrong line"
                 f" as {code}'s definition. Restate {code} in full under its own code, ending with"
                 f" ({e}), or as '{code} - **Withdrawn: <why>** - ({e})' when nothing of it holds."))

# --- r17: a caveat that names a fixable gap and no reason it stays ---------------
# Issue #163: of 169 caveat lines in the ledger from 2026-10-06 to 2026-11-09, 29
# named a defect in the work or a check the reply could have run that turn, such as
# "Two edge cases are left open". This rule captures to replies.jsonl and never
# holds: the repair is the fix itself, which rewrites the work rather than appending
# lines. A line that names a reason (caveat-reasons.txt) is spared. A wrapped line's
# continuation counts as part of it.
R17_OPEN = load_pack("caveat-open.txt")
R17_ASK = re.compile(r"\b(?:" + "|".join(R17_OPEN) + r")\b", re.I) if R17_OPEN else None
R17_WHY = load_pack("caveat-reasons.txt")
R17_REASON = (re.compile(r"(?<!\w)(?:" + "|".join(R17_WHY) + r")(?!\w)", re.I)
              if R17_WHY else None)
R17_BREAK = re.compile(r"^\s*(?:#|[-*]\s|\d+[.)]\s|>|\|)")
# A coded line may open a list item, as R16_ERRATUM allows.
R17_CODE = re.compile(r"^\s*(?:[-*]\s+|\d+[.)]\s+)?(?:\*\*)?([A-Z]{1,3}(?:-[A-Z]{1,2})?)\d+\**\s*[-—–:]")
# Fences close as CommonMark closes them: the same mark, a run at least as long as
# the opening one, and nothing else on the line. FENCE's lazy match ends a four-backtick
# fence at an inner three-backtick line. A fenced line reads as blank. A fence may
# open a list item ("- ```text"); only a bare run, alone on its line, closes one.
plist, fenced = [], ""
for l in text.split("\n"):
    f = re.match(r"\s*(?:(?:[-*+]|\d+[.)])\s+)?(`{3,}|~{3,})", l)
    if f and (not fenced or (f.group(1)[0] == fenced[0] and len(f.group(1)) >= len(fenced)
                             and l.strip() == f.group(1))):
        fenced = "" if fenced else f.group(1)
        plist.append("")
        continue
    plist.append("" if fenced else INLINE.sub("", l))
for i, l in enumerate(plist):
    m = R17_CODE.match(l)
    # Both packs or neither: without the reasons pack every caveat would read as unblocked.
    if not R17_ASK or not R17_REASON or not m or m.group(1) != "C":
        continue
    para = [l]
    for nxt in plist[i + 1:]:
        if not nxt.strip() or R17_CODE.match(nxt) or R17_BREAK.match(nxt):
            break
        para.append(nxt)
    whole = " ".join(para)
    if not R17_ASK.search(whole) or R17_REASON.search(whole):
        continue
    hits.append(("r17-caveat-unblocked", clip(l),
                 "This caveat names a gap left open and no reason no check this turn can"
                 " close it. When the turn changes the work, fix the defect and report it as"
                 " an AT line, or run the check and report its result as a V line; a turn that"
                 " changes nothing reports the defect as an F line. A caveat that stays says"
                 " who else must verify it or what is out of reach."))

# --- r18: a question worded as a request for a fact -------------------------------
# The style settles every fact it can before asking, so this rule counts the questions
# whose title is worded as a fact. It is a phrase heuristic, not a reading of what the
# question means: a fact-word opener ("is", "where", "how many", "how does") with no
# decision word, no alternatives ("or"), no "do we" or "will I", no "which option" or
# "which of", no "worth", no "would you like" or bare "What next?", and not an
# is/are/was/were/does/do/did opener (or its "n't" form) followed directly by this,
# these, that, or those. Over the 192 ledger questions on 2026-11-09, hand-labelled
# for whether each asks the user for a fact (10 do), it flags 24 at 38% precision and
# 90% recall; most of its false positives are decisions worded as facts with none of
# those markers. It captures to replies.jsonl and never holds: the repair is research
# rather than appended lines, and a hold on asking taught the model to ask more
# (r15, 2026-09-23).
R18_Q = re.compile(r"^\s*(?:[-*]\s+)?(?:❓\s*)?(?:\*\*)?Q\d+\**\s*[-—–:]\s*(.*)$")
R18_FACT = re.compile(r"^(?:(?:is|are|was|were|does|do|did|has|have|had)(?:n['’]t)?"
                      r"|where|what|which|who|whose|when"
                      r"|how\s+(?:many|much|long|big|often|does|do|did|is|are))\b", re.I)
# "Is this the final list?" asks the user to confirm what the reply just showed, so a
# title opening on is/are/was/were/does/do/did, or its "n't" form, followed directly by
# this, these, that, or those is spared. A fact asked the same way ("Is this file tracked?") is spared too,
# and a "this" later in the title spares nothing.
R18_DEMO = re.compile(r"^(?:is|are|was|were|does|do|did)(?:n['’]t)?\s+(?:this|these|that|those)\b", re.I)
R18_DECIDE = re.compile(r"\b(?:should|shall|want\w*|prefer\w*|ok(?:ay)?|accept\w*|approv\w*|right|agree\w*"
                        r"|fine|go[- ]ahead|decid\w*|decision\w*|choices?|choose|chos\w*|merg\w*|ship\w*"
                        r"|deploy\w*|publish\w*|push\w*|proceed\w*|or|worth"
                        r"|(?:do|does|will|can|could)\s+(?:i|we)"
                        r"|which\s+(?:option|of)|would\s+you\s+like|what\s+next(?!\s*\w))\b", re.I)
for l in p.split("\n"):
    m = R18_Q.match(l)
    if not m:
        continue
    # The title is the bold span when the line has one, so a "?" in the reason never
    # turns a "?"-less title into a question and a "?" quoted in the title does not end
    # it. A line with no bold span runs to its first "?".
    bold = re.match(r"\*\*([^*]+)\*\*", m.group(1).strip())
    if bold:
        # A closing quote after the "?" ("say: “Where is it?”") still ends a question.
        title = re.sub(r"_", "", bold.group(1)).strip().rstrip("\"'”’").rstrip()
        if not title.endswith("?"):
            continue
    else:
        rest = re.sub(r"[*_]", "", m.group(1)).strip()
        q = rest.find("?")
        if q < 0:
            continue
        title = rest[:q + 1]
    if not R18_FACT.match(title) or R18_DEMO.match(title) or R18_DECIDE.search(title):
        continue
    hits.append(("r18-fact-question", clip(title),
                 "This question's title is worded as a fact. If it asks for one, look it up in the"
                 " conversation, a handoff file, the code, the git history, issues and PRs, or any"
                 " platform a tool reaches, and report what it says; ask only when none of them"
                 " holds it."))

# --- r19, r20: a user step the drawer card cannot carry out ----------------------
# An MV line is read from its drawer card, away from the reply. Run over the ledger's
# 98 MV entries from 2026-10-01 to 2026-11-09, r19 matched 16 and r20 matched 7.
# r19 is an MV paragraph with no code span, no URL, and no fenced block or
# "1." list attached to it: one with nothing but blank lines between it and
# the MV line or the lines that wrap under it, the same rule ledger-stop.sh
# uses to attach a block or click steps to the entry. A fence after a
# separate paragraph is not the step's. The MV line may be bold, italic, or
# bare, as the ledger reads it. r20 is a body that points anywhere, its own block
# included ("the commands below"), since the style forbids every pointer and the
# card shows the block without one. Both capture to replies.jsonl and never hold:
# a one-action step with no command ("reply in the other pane") is a fair r19 hit,
# so the count is a measure rather than a defect list. Steps packed inline
# ("1) ...; 2) ...") earn no pass, since the style moved them to a list under
# the line, and a "-" or "1)" list under the line is a hit too, because the
# ledger closes the entry at it. r21 is a step packed the way the style rules
# out: inline "1) ...; 2) ..." steps in the body's prose, or a command built
# with a "$(...)" substitution, "git -C", or a "!" prefix in a code span of the
# body or its click steps, or in the attached block, which may follow or sit
# inside a step list. The style rules out "$(...)" in every shell, so a
# PowerShell subexpression counts too. Over the ledger's 336 MV entries to
# 2026-12-10, 8 held "$(", 14 "git -C", and 24 inline "1) ... 2)" steps. r21
# captures and never holds, like r19 and r20.
R19_ITEM = r"^\s*(?:[-*]\s+|\d+[.)]\s+)"  # a list item's marker, before a coded line
R19_MV = re.compile(R19_ITEM + r"?\**MV\d+\**\s*[-—–:]")
R19_BREAK = re.compile(r"^\s*(?:#|[-*]\s|\d+[.)]\s)|^\s*\**[A-Z]{1,3}(?:-[A-Z]{1,2})?\d+\**\s*[-—–:]")
R19_FENCE = re.compile(r"^\s*(?:`{3,}|~{3,})")
R19_STEPS = re.compile(r"^\s*\d+\.\s")
R19_CODED = re.compile(R19_ITEM + r"?(?:❓\s*)?\**[A-Z]{1,3}(?:-[A-Z]{1,2})?\d+\**\s*[-—–:]")
R19_LISTED = re.compile(R19_ITEM)
R21 = re.compile(r"\$\(|\bgit(?:\s+-c\s+\S+|\s+--?[\w-]+(?:=\S+)?)*\s+-C\b|^\s*!\s*\S", re.M)
R21_SPAN = re.compile(r"(`+)(.+?)\1")  # a code span, opened and closed by one run of backticks
R21_PACKED = re.compile(r"(?:^|[\s:;(])1[.)]\s.+?[\s;,]2[.)]\s")


def r19_step(s):
    return bool(R19_STEPS.match(s)) and not R19_CODED.match(s)


def r19_steps(m):
    """A click-step list that starts at line m, read as ledger-stop.sh reads it:
    its items, the lines that wrap directly under an item, blank lines between
    items, and fences among them. Returns the step lines and every fence's
    lines, which the record keeps, in order, as its command block."""
    lines, block, gap = [], None, False
    while m < len(rlines):
        s = rlines[m]
        if R19_FENCE.match(s):
            inner = r19_block(m)
            block = (block or []) + inner  # every fence among the steps, in order
            # After a fence nested under an item (indented), the item wraps on;
            # after one at the margin, the next line must be a step.
            m, gap = m + len(inner) + 2, not s[:1].isspace()
            continue
        if not s.strip():
            gap = True
        elif r19_step(s) or not (gap or R19_BREAK.match(s)):
            lines.append(s)
            gap = False
        else:
            break
        m += 1
    return lines, block


def r19_block(k):
    """The lines of the fence that opens at line k, up to its closing line: a
    bare run of the same mark at least as long, as ledger-stop.sh closes it."""
    mark = R19_FENCE.match(rlines[k]).group(0).strip()
    out = []
    for s in rlines[k + 1:]:
        t = s.strip()
        if t and t[0] == mark[0] and len(t) >= len(mark) and t == t[0] * len(t):
            break
        out.append(s)
    return out
# "below" or "above" after a word for part of a reply ("the command below the
# explanation") points at the reply. Otherwise only the bare adverb does: with
# an object ("above the prompt") it places a thing on screen, and before a
# number ("stays below 4096") it compares.
R19_AWAY = re.compile(r"\b(?:commands?|blocks?|snippets?|scripts?|steps?|lines?|code|one|list|output)\s+(?:below|above)\b"
                      r"|\b(?:below|above)\b(?!\s+(?:the|a|an|your|its|each|every|this|that)\b)(?!\s*[-+]?[\d$])"
                      r"|\bas (?:before|earlier)\b", re.I)
R19_URL = re.compile(r"https?://\S+")
rlines = text.split("\n")
fence = ""
i = 0
while i < len(rlines):
    l = rlines[i]
    f = re.match(r"\s*(`{3,}|~{3,})", l)
    if f and (not fence or (f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence)
                            and l.strip() == f.group(1))):
        fence = "" if fence else f.group(1)
        i += 1
        continue
    if fence or not R19_MV.match(l):
        i += 1
        continue
    para = [l]
    j = i + 1
    while j < len(rlines) and rlines[j].strip() and not R19_BREAK.match(rlines[j]) \
            and not R19_FENCE.match(rlines[j]):
        para.append(rlines[j])
        j += 1
    k = j
    while k < len(rlines) and not rlines[k].strip():
        k += 1
    body = " ".join(s.strip() for s in para)
    # Click steps start on the line right under the MV paragraph, never after
    # a blank line or under an MV line that is itself a list item.
    steps = j < len(rlines) and r19_step(rlines[j]) and not R19_LISTED.match(l)
    step_lines, block = r19_steps(j) if steps else ([], None)
    if not steps and k < len(rlines) and R19_FENCE.match(rlines[k]):
        block = r19_block(k)
    attached = block is not None
    if not (INLINE.search(body) or R19_URL.search(body) or attached or steps):
        hits.append(("r19-user-step-no-command", clip(body),
                     "This MV line names a step without the way to take it, and the user reads it"
                     " from the drawer card, away from the reply. Put the exact command in a code"
                     " span, the commands in a fenced block directly under it, or click steps in a"
                     " \"1.\" list directly under it, plus the result that shows it worked."))
    cmds = [m.group(2) for t in [body, *step_lines] for m in R21_SPAN.finditer(t)]
    if any(R21.search(c) for c in cmds + (block or [])) or R21_PACKED.search(R21_SPAN.sub("", body)):
        hits.append(("r21-user-step-clever-command", clip(body),
                     "This MV step packs its steps into the line or builds a command the clever"
                     " way: inline 1) ...; 2) ... steps, a $(...) substitution, git -C, or a !"
                     " prefix. Write each command in its simplest literal form, one per line in a"
                     " fenced block in the order to run them, with a cd line first when the"
                     " directory matters, and click steps as a \"1.\" list under the line."))
    away = R19_AWAY.search(INLINE.sub("", body))
    if away:
        hits.append(("r20-user-step-points-away", clip(body),
                     "This MV line points somewhere else in the reply, and its drawer card shows"
                     " the line alone. Drop the pointer, and put the command in the line or in a"
                     " fenced block directly under it, which the card shows with the line."))
    i = j

# --- r7: em dashes and connector colons ------------------------------------------
R7_COLON = re.compile(r"[a-z)]: [a-z]")
# Divergence from detect-prose.sh: lettered option lines ("a. ...") are the
# compliant question format, so they are skipped alongside the other list
# markers. No URL skip is needed: a URL colon has no space after it, so it can
# never match R7_COLON, and skipping URL lines would hide real connector colons
# sharing a line with a URL.
R7_SKIP = re.compile(r"^\s*(?:[-*#>]|\d+\.|[a-z]\.\s)")
# The style's own erratum forms, "Withdrawn: <why>" and "F3 as first written:
# <old title>", put a colon there by rule, and only on a coded line.
R7_FORM = re.compile(r"(?:Withdrawn|as first written)$")
for l in p.split("\n"):
    if not l.strip():
        continue
    for m in re.finditer(r"—", l):
        if in_quotes(l, m):
            continue
        ctx = l[max(0, m.start() - 30):m.end() + 30]
        hits.append(("r7-dash", clip(ctx),
                     "Em dash. Name the relation between the two facts (because, but, so, which) or"
                     " split into two sentences. Text quoted verbatim is exempt when it sits in"
                     " \"double quotes\", backticks, or a code fence."))
    if not R7_SKIP.search(l):
        for m in R7_COLON.finditer(l):
            if in_quotes(l, m) or (R15_CODE.match(l) and R7_FORM.search(l[:m.start() + 1])):
                continue
            ctx = l[max(0, m.start() - 30):m.end() + 30]
            hits.append(("r7-colon", clip(ctx),
                         "Colon used as a mid-sentence connector. Name the relation instead"
                         " (because, so, which, using). Text quoted verbatim is exempt when it sits"
                         " in \"double quotes\", backticks, or a code fence."))

# --- r8: Evidence/Verification heading -------------------------------------------
R8 = re.compile(r"^#{1,4}\s*(?:evidence|verification)\b", re.I | re.M)
for m in R8.finditer(p):
    hits.append(("r8-evidence-section", clip(m.group(0)),
                 "An evidence section separates evidence from claims. Put each number or output in the"
                 " same sentence as the claim it settles, and delete this section."))

# --- r9: vague quantifiers and propped verbs -------------------------------------
R9_QUANT = re.compile(
    r"\b(?:several|many|numerous|various|a few|a couple of|a handful of|a number of)"
    r"\s+[a-z]+(?:es|s)\b", re.I)
R9_ADVERB = re.compile(
    r"\b(?:significantly|substantially|dramatically|drastically|considerably|greatly|vastly|noticeably)"
    r"\s+(?:improv|increas|reduc|decreas|speed|slow|boost|enhanc|simplif)\w*\b", re.I)
for m in R9_QUANT.finditer(p):
    hits.append(("r9-vague-quantifier", clip(m.group(0)),
                 "Vague quantifier. The count is in the tool output you already have; put the number"
                 " in the sentence."))
for m in R9_ADVERB.finditer(p):
    hits.append(("r9-vague-quantifier", clip(m.group(0)),
                 "Adverb propping up a weak verb. Replace with the measured delta or timing."))

# --- r10: negation-first correction ----------------------------------------------
R10 = [re.compile(pat, re.I) for pat in (
    r"\bisn'?t\b[^.\n]{0,50},\s*it'?s\b",
    r"\bis not\b[^.\n]{0,50},\s*it is\b",
    r"\baren'?t\b[^.\n]{0,50},\s*they'?re\b",
    r"\bwasn'?t\b[^.\n]{0,50},\s*it was\b",
    r"\bdoesn'?t\b[^.\n]{0,50},\s*it\b",
)]
for pat in R10:
    for m in pat.finditer(p):
        if in_quotes(p, m):  # a verbatim mention of the banned form is not a use of it
            continue
        hits.append(("r10-negation-first", clip(m.group(0)),
                     "Negation-first correction. State the correct fact plainly and delete the"
                     " negation-first frame. Text quoted verbatim is exempt when it sits in"
                     " \"double quotes\", backticks, or a code fence."))

# --- r12: slop terms (patterns: packs/slop-terms.txt) -----------------------------
R12 = [re.compile(r"\b(?:" + pat + r")\b", re.I) for pat in load_pack("slop-terms.txt")]
for pat in R12:
    for m in pat.finditer(p):
        hits.append(("r12-slop-term", clip(m.group(0)),
                     "Banned abstract noun or hollow framing (technical-english.md)."
                     " Write the concrete thing: base, way, method, is, has."))

# --- r13: fancy word with a plain replacement (packs/plain-words.txt) --------------
R13 = []
for line in load_pack("plain-words.txt"):
    ban, _, plain = line.rpartition("|")
    if ban and plain:
        R13.append((re.compile(r"\b(?:" + ban + r")\b", re.I), plain))
for pat, plain in R13:
    for m in pat.finditer(p):
        hits.append(("r13-plain-word", clip(m.group(0)),
                     f'Fancy word. Write "{plain}" instead.'))

# --- r14: two terms for one concept (packs/consistency.txt) ------------------------
for line in load_pack("consistency.txt"):
    variants = [v.strip() for v in line.split("|") if v.strip()]
    present = []
    for v in variants:
        n = len(re.findall(r"\b" + re.escape(v) + r"\b", p, re.I))
        if n:
            present.append((v, n))
    if len(present) >= 2:
        found = ", ".join(f"{v} x{n}" for v, n in present)
        keep = max(present, key=lambda t: t[1])[0]
        hits.append(("r14-consistency", clip(found),
                     f'Two terms for one concept. Pick one ("{keep}" is the majority here)'
                     " and use it everywhere in the reply."))

print(f"hits={len(hits)}")
for rule, match, fix in hits:
    print(f"{rule} | {match} | {fix}")
sys.exit(1 if hits else 0)
PYEOF
exit $?
