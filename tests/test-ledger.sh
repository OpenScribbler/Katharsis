#!/usr/bin/env bash
# Tests for ledger-stop.sh. The data path hangs off $HOME, so every case runs
# with HOME pointed at a sandbox and the real ledger stays untouched. Asserts
# the active-session gate, the record shape, the definitions-only anchoring,
# the per-session file layout, the code identity drift check, the
# prose-headings capture, the full-body and question-option
# capture, position independence, and the failsafes (exit 0, no output on
# every path but the one drift block).

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
LEDGER_HOOK="$DIR/../scripts/ledger-stop.sh"
PASS=0; FAIL=0
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
DATA="$SANDBOX/.claude/katharsis-data"
LEDGER="$DATA/ledger"
mkdir -p "$DATA"

run() { OUT="$(printf '%s' "$1" | HOME="$SANDBOX" "$LEDGER_HOOK" 2>&1)"; RC=$?; }

payload() { # $1 = reply text, $2 = session id, $3 = cwd
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name":"Stop","last_assistant_message":sys.argv[1],"session_id":sys.argv[2],"cwd":sys.argv[3]}))' "$1" "$2" "$3"
}

payload_active() { # $1 = reply text, $2 = session id, $3 = cwd: a stop already blocked
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name":"Stop","last_assistant_message":sys.argv[1],"session_id":sys.argv[2],"cwd":sys.argv[3],"stop_hook_active":True}))' "$1" "$2" "$3"
}

field_by_code() { # $1 = jsonl file, $2 = code, $3 = field
  python3 -c 'import json,sys
for line in open(sys.argv[1]):
    r = json.loads(line)
    if r["code"] == sys.argv[2]:
        print(r[sys.argv[3]]); break' "$1" "$2" "$3"
}

last_field() { # $1 = jsonl file, $2 = field: from the file's last line
  python3 -c 'import json,sys; print(json.loads(open(sys.argv[1]).readlines()[-1])[sys.argv[2]])' "$1" "$2"
}

json_by_code() { # $1 = jsonl file, $2 = code, $3 = field: printed as JSON
  python3 -c 'import json,sys
for line in open(sys.argv[1]):
    r = json.loads(line)
    if r["code"] == sys.argv[2]:
        print(json.dumps(r.get(sys.argv[3], "<absent>"), ensure_ascii=False)); break' "$1" "$2" "$3"
}

field() { # $1 = jsonl file, $2 = line index, $3 = field
  python3 -c 'import json,sys; print(json.loads(open(sys.argv[1]).readlines()[int(sys.argv[2])])[sys.argv[3]])' "$1" "$2" "$3"
}

check() { # $1 = name, $2 = got, $3 = want
  if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else
    echo "FAIL $1: got [$2] want [$3]"; FAIL=$((FAIL+1)); fi
}

assert_silent() { # a ledger hook must never block work or steer the model
  local name="$1"
  if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then PASS=$((PASS+1)); else
    echo "FAIL $name: rc=$RC out=$OUT"; FAIL=$((FAIL+1)); fi
}

# The transcript-path groups share these: the session folder, the fault
# module folder, and the helpers that read and write them.
SESSIONS="$DATA/sessions"
FAULTS="$SANDBOX/faults"
stop_with_path() { # $1 = session id, $2 = transcript path, $3 = reply (optional)
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name":"Stop","session_id":sys.argv[1],"transcript_path":sys.argv[2],"last_assistant_message":sys.argv[3],"cwd":"/home/x/repo-t"}))' "$1" "$2" "${3:-}"
}
side() { # $1 = session id: the path file's content, or <absent>
  if [ -e "$SESSIONS/$1.transcript" ]; then cat "$SESSIONS/$1.transcript"; else echo "<absent>"; fi
}
seen() { # $1 = session id
  if [ -e "$SESSIONS/$1.transcript-seen" ]; then echo seen; else echo unseen; fi
}
make_record() { # $1 = session id, $2 = file (default sessions/<sid>.json)
  printf '%s\n' '{"id":"'"$1"'","cwd":"/w","started":"t0","updated":"t0","title":"Fixing the café band","katharsis":[]}' > "${2:-$SESSIONS/$1.json}"
}
rec_field() { # $1 = record file, $2 = field, printed as JSON
  python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])).get(sys.argv[2], "<absent>"), ensure_ascii=False))' "$1" "$2"
}
ledger_title() { # $1 = session id: the title of its first ledger row, or <absent>
  if [ -e "$LEDGER/p/$1.jsonl" ]; then field "$LEDGER/p/$1.jsonl" 0 title; else echo "<absent>"; fi
}

# Runs the hook with a sitecustomize module on PYTHONPATH, which its python3
# imports at startup.
run_faulted() { # $1 = sitecustomize source, $2 = payload
  printf '%s\n' "$1" > "$FAULTS/sitecustomize.py"
  OUT="$(printf '%s' "$2" | PYTHONPATH="$FAULTS" HOME="$SANDBOX" "$LEDGER_HOOK" 2>&1)"; RC=$?
  rm -f "$FAULTS/sitecustomize.py"
}

REPLY='Some opening prose.

## Findings

A finding names the cause the user cannot act without.

F1 - **the parser drops CRLF** - the fixture uses LF, so the bug never fired in tests

More on F1 below, and do NA1 first.

## Next Actions

NA1 - **rerun the suite on the CRLF fixture** - it is the only unproven path

## Waves

Z2 - **second cut** - the bespoke code still gets captured

## Questions

❓ **Q1** - **which fixture ships?** - the CRLF one costs a regeneration
   a. keep LF
   b. regenerate the fixture

➡️ a - no regeneration this week
'

records() {
# 0. no active marker for the session: Katharsis is not the style here, so
# the hook writes nothing
run "$(payload "$REPLY" "sess-a" "/home/x/repo-one")"
assert_silent "inactive session silent"
if [ ! -e "$LEDGER" ]; then PASS=$((PASS+1)); else
  echo "FAIL inactive session wrote a ledger"; FAIL=$((FAIL+1)); fi
for s in a b c d e f m; do : > "$DATA/.active-sess-$s"; done  # hooks/register.ts writes these

# 1. a full reply: silent exit 0, one record per definition line
run "$(payload "$REPLY" "sess-a" "/home/x/repo-one")"
assert_silent "full reply silent"
FILE="$LEDGER/home-x-repo-one/sess-a.jsonl"
if [ -f "$FILE" ]; then PASS=$((PASS+1)); else
  echo "FAIL ledger file missing at $FILE"; FAIL=$((FAIL+1)); ls -R "$LEDGER" 2>&1; fi
check "record count (definitions only, references skipped)" "$(wc -l < "$FILE")" "4"

# 2. record shape on the first finding
check "code"         "$(field "$FILE" 0 code)"         "F1"
check "prefix"       "$(field "$FILE" 0 prefix)"       "F"
check "n"            "$(field "$FILE" 0 n)"            "1"
check "known"        "$(field "$FILE" 0 known)"        "True"
check "title"        "$(field "$FILE" 0 title)"        "the parser drops CRLF"
check "summary"      "$(field "$FILE" 0 summary)"      "the fixture uses LF, so the bug never fired in tests"
check "section"      "$(field "$FILE" 0 section)"      "Findings"
check "section_note" "$(field "$FILE" 0 section_note)" "A finding names the cause the user cannot act without."
check "session_id"   "$(field "$FILE" 0 session_id)"   "sess-a"
check "project"      "$(field "$FILE" 0 project)"      "home-x-repo-one"

# 3. a bespoke code is captured with known=false, and the Q line has its own branch
check "bespoke code"    "$(field "$FILE" 2 code)"  "Z2"
check "bespoke known"   "$(field "$FILE" 2 known)" "False"
check "question code"   "$(field "$FILE" 3 code)"  "Q1"
check "question title"  "$(field "$FILE" 3 title)" "which fixture ships?"
check "question known"  "$(field "$FILE" 3 known)" "True"
check "question options" "$(json_by_code "$FILE" Q1 options)" '[{"key": "a", "text": "keep LF"}, {"key": "b", "text": "regenerate the fixture"}]'
check "question rec"     "$(json_by_code "$FILE" Q1 rec)" '"a - no regeneration this week"'
check "a prose paragraph after the body stays out of it" "$(field "$FILE" 0 summary)" "the fixture uses LF, so the bug never fired in tests"
check "non-question record has no options" "$(json_by_code "$FILE" F1 options)" '"<absent>"'
check "non-question record has no rec"     "$(json_by_code "$FILE" F1 rec)" '"<absent>"'
}

positions_and_blocks_1() {
# 3a. position independence and the full body. A coded line under an arbitrary
# topic heading and one in a numbered list item are both recorded; a body that
# wraps joins into one paragraph; a question's options may sit behind blank
# lines, indented or not, and wrap; collection stops at the next coded line
# and at the next heading.
: > "$DATA/.active-sess-n"
run "$(payload $'Answer line.

## Some topic

The topic opens with prose.

1. F5 - **numbered item claim** - the body starts here
   and wraps onto a second line
2. Plain step with no code.

V3 - **checked under a topic** - ran the suite
wrapped once

A later paragraph that is not the body.

❓ **Q4** - **ship it today?** - the tag is ready
but CI is slow

   a. ship now

b. wait for CI, which
   takes an hour

   c. skip

➡️ b - the release has no deadline,
and a red CI costs more

Z7 - **bespoke after the question** - its own body

   d. not an option of Q4

❓ **Q5** - **second question?**

## Another topic

   a. under a new heading, not an option

➡️ nor a recommendation' "sess-n" "/home/x/pos")"
assert_silent "position capture silent"
PFILE="$LEDGER/home-x-pos/sess-n.jsonl"
check "codes captured anywhere" "$(python3 -c 'import json,sys; print(" ".join(json.loads(l)["code"] for l in open(sys.argv[1])))' "$PFILE")" "F5 V3 Q4 Z7 Q5"
check "numbered item title"     "$(field_by_code "$PFILE" F5 title)"   "numbered item claim"
check "numbered item body wraps" "$(field_by_code "$PFILE" F5 summary)" "the body starts here and wraps onto a second line"
check "topic heading is the section" "$(field_by_code "$PFILE" F5 section)" "Some topic"
check "coded line under a topic"   "$(field_by_code "$PFILE" V3 title)"   "checked under a topic"
check "wrapped body joins, later prose does not" "$(field_by_code "$PFILE" V3 summary)" "ran the suite wrapped once"
check "question body wraps"     "$(field_by_code "$PFILE" Q4 summary)" "the tag is ready but CI is slow"
check "options across blank lines, indented or not, wrapped" "$(json_by_code "$PFILE" Q4 options)" '[{"key": "a", "text": "ship now"}, {"key": "b", "text": "wait for CI, which takes an hour"}, {"key": "c", "text": "skip"}]'
check "recommendation wraps"    "$(json_by_code "$PFILE" Q4 rec)" '"b - the release has no deadline, and a red CI costs more"'
check "next coded line ends the options" "$(json_by_code "$PFILE" Z7 options)" '"<absent>"'
check "heading ends the options" "$(json_by_code "$PFILE" Q5 options)" '[]'
check "heading ends the recommendation" "$(json_by_code "$PFILE" Q5 rec)" '""'
check "question with no body"   "$(field_by_code "$PFILE" Q5 summary)" ""
}

positions_and_blocks_2() {
# 3a1. a fenced block directly under an MV line is that step's command, so it
# rides on the record as block: blank lines between the body and the fence are
# allowed, blank lines inside the fence stay, the fence's own indentation is
# dropped, and a tilde fence or an unterminated one counts. Prose between the
# body and the fence, a fence under a non-MV code, a second fence, and a list
# item leave the block off.
: > "$DATA/.active-sess-mvblock"
run "$(payload $'Two steps are yours.\n\nMV1 - **Merge both PRs** - each then shows\nas merged\n```\ngh pr merge 146 --admin\ngh pr merge 147 --admin\n```\n\nMV2 - **Delete the folders** - run in an elevated PowerShell\n\n  ~~~powershell\n  Remove-Item -Recurse C:\\Temp\\a\n\n    Remove-Item -Recurse C:\\Temp\\b\n  ~~~\n\n```\nnot MV2s block\n```\n\nMV3 - **Sign in** - the home page shows\n\nProse between.\n\n```\nnot MV3s block\n```\n\nF95 - **a finding** - with a fence\n```\nnot a step\n```\n\nMV5 - **Restart** - in the pane\n- a list item closes the record\n```\nnot MV5s block\n```\n\nMV4 - **Run it** - unclosed\n```\nmake all' "sess-mvblock" "/home/x/pos")"
assert_silent "MV block capture silent"
MVB="$LEDGER/home-x-pos/sess-mvblock.jsonl"
check "MV block kept"                   "$(json_by_code "$MVB" MV1 block)" '"gh pr merge 146 --admin\ngh pr merge 147 --admin"'
check "MV summary unchanged"            "$(field_by_code "$MVB" MV1 summary)" "each then shows as merged"
check "tilde block after a blank, dedented, inner blank and indent kept" "$(json_by_code "$MVB" MV2 block)" '"Remove-Item -Recurse C:\\Temp\\a\n\n  Remove-Item -Recurse C:\\Temp\\b"'
check "prose between, no block"         "$(json_by_code "$MVB" MV3 block)" '"<absent>"'
check "non-MV fence, no block"          "$(json_by_code "$MVB" F95 block)" '"<absent>"'
check "list item between, no block"     "$(json_by_code "$MVB" MV5 block)" '"<absent>"'
check "unclosed fence still kept"       "$(json_by_code "$MVB" MV4 block)" '"make all"'
check "a whole block carries no cut mark" "$(json_by_code "$MVB" MV1 block_cut)" '"<absent>"'
check "fenced lines are no items"       "$(python3 -c 'import json,sys; print(" ".join(json.loads(l)["code"] for l in open(sys.argv[1])))' "$MVB")" "MV1 MV2 MV3 F95 MV5 MV4"

# 3a1b. a block over the cap is cut at the last line break before it, never mid-line,
# and marked cut, so no surface offers a half command as the whole one.
: > "$DATA/.active-sess-mvlong"
LONGBLOCK="$(python3 -c 'print("\n".join("echo " + str(k) + " " + "a" * 990 for k in range(25)))')"
run "$(payload "$(printf 'One step.\n\nMV1 - **Run the setup** - it prints 25 lines\n```\n%s\n```' "$LONGBLOCK")" "sess-mvlong" "/home/x/pos")"
assert_silent "long MV block silent"
MVL="$LEDGER/home-x-pos/sess-mvlong.jsonl"
check "long block keeps its first 20 lines exactly, cut at a line break" "$(python3 -c 'import json,sys
r = json.loads(open(sys.argv[1]).readline())
want = "\n".join("echo " + str(k) + " " + "a" * 990 for k in range(20))
print(r["block"] == want, r.get("block_cut"))' "$MVL")" "True True"
# The cap's edge: a block of exactly 20,000 characters is whole, and a cut
# that lands after blank lines drops them, so the kept part ends on a command.
: > "$DATA/.active-sess-mvedge"
EDGE="$(python3 -c 'print("a" * 20000)')"
CUTBLANK="$(python3 -c 'print("\n".join(["echo " + "b" * 9990] * 2) + "\n\n\n" + "c" * 30)')"
run "$(payload "$(printf 'Two steps.\n\nMV1 - **Run it** - exactly the cap\n```\n%s\n```\n\nMV2 - **Run that** - cut after blanks\n```\n%s\n```' "$EDGE" "$CUTBLANK")" "sess-mvedge" "/home/x/pos")"
MVE="$LEDGER/home-x-pos/sess-mvedge.jsonl"
check "a block of exactly the cap is whole" "$(python3 -c 'import json,sys
r = [json.loads(l) for l in open(sys.argv[1])][0]; print(len(r["block"]), r.get("block_cut"))' "$MVE")" "20000 None"
check "a cut after blank lines drops them" "$(json_by_code "$MVE" MV2 block | python3 -c 'import json,sys; b = json.loads(sys.stdin.read()); print(b == "\n".join(["echo " + "b" * 9990] * 2))')" "True"
# A line indented less than its fence loses only its leading whitespace,
# never the start of its command.
: > "$DATA/.active-sess-mvunder"
run "$(payload $'One step.\n\nMV1 - **Run it** - in the pane\n\n    ```\n    make all\n  make test\nmake lint\n    ```' "sess-mvunder" "/home/x/pos")"
check "under-indented lines keep their commands" "$(json_by_code "$LEDGER/home-x-pos/sess-mvunder.jsonl" MV1 block)" '"make all\nmake test\nmake lint"'
: > "$DATA/.active-sess-mvone"
run "$(payload "$(printf 'One step.\n\nMV1 - **Run it** - one huge line\n```\necho %s\n```' "$(python3 -c 'print("a" * 25000)')")" "sess-mvone" "/home/x/pos")"
check "a single line over the cap keeps nothing and is marked cut" "$(python3 -c 'import json,sys
r = json.loads(open(sys.argv[1]).readline()); print(len(r["block"]), r.get("block_cut"))' "$LEDGER/home-x-pos/sess-mvone.jsonl")" "0 True"
}

positions_and_blocks_3() {
# 3a1c. a bodyless MV line adopts the next paragraph as its body, and a fence
# after that paragraph is not its own: only blank lines may sit between the MV
# line, or the lines wrapping under it, and the fence.
: > "$DATA/.active-sess-mvadopt"
run "$(payload $'One step.\n\nMV1 - **Restart the session**\n\nThe old hooks stay loaded until then.\n\n```\nrm -rf build\n```\n\nMV2 - **Merge it**\nwrapped under the line\n\n```\ngh pr merge 1\n```' "sess-mvadopt" "/home/x/pos")"
MVA="$LEDGER/home-x-pos/sess-mvadopt.jsonl"
check "adopted paragraph is the body"       "$(field_by_code "$MVA" MV1 summary)" "The old hooks stay loaded until then."
check "fence after an adopted paragraph stays off" "$(json_by_code "$MVA" MV1 block)" '"<absent>"'
check "fence after wrapped lines attaches"  "$(json_by_code "$MVA" MV2 block)" '"gh pr merge 1"'

}

positions_and_blocks_steps() {
# 3a1e. a numbered list directly under an MV line is its click steps, one per
# summary line, a wrapped step joins its item, and blank lines between items
# are allowed once the list starts; a list after prose, after a paragraph a
# bodyless line adopted, after a blank line, under an MV line that is itself a
# list item, a "1)" item, and a list under a non-MV code stay off the record.
: > "$DATA/.active-sess-mvsteps"
run "$(payload $'Steps.\n\nMV1 - **Restart each session** - the conversation reopens\n1. Type `/exit` and press Enter.\n\n2. Run `claude --continue` in the\n   same folder.\n\nAfter the list.\n\nMV2 - **Approve the plugin**\n1. Open Settings.\n2. Click Approve.\n\nMV3 - **Sign in** - the home page shows\n\nProse between.\n\n1. not MV3s step\n\nMV4 - **Open it** - it opens\n1) not a step form\n\nF96 - **a finding** - with a list\n1. not a step\n\nMV5 - **Restart it**\n\nThe old hooks stay loaded.\n1. not its step\n\n1. MV6 - **Restart Claude** - it loads the hooks\n2. I rebuild the cache after that.\n\nMV7 - **Merge** - run `gh pr merge 1`, and it merges\n\n1. The fix ships in 0.14.' "sess-mvsteps" "/home/x/pos")"
assert_silent "MV step lists silent"
MVS="$LEDGER/home-x-pos/sess-mvsteps.jsonl"
check "steps join the body, one per line" "$(json_by_code "$MVS" MV1 summary)" '"the conversation reopens\n1. Type `/exit` and press Enter.\n2. Run `claude --continue` in the same folder."'
check "a bodyless line takes its steps"   "$(json_by_code "$MVS" MV2 summary)" '"1. Open Settings.\n2. Click Approve."'
check "a list after prose stays off"      "$(field_by_code "$MVS" MV3 summary)" "the home page shows"
check "a 1) item stays off"               "$(field_by_code "$MVS" MV4 summary)" "it opens"
check "a non-MV list stays off"           "$(field_by_code "$MVS" F96 summary)" "with a list"
check "a list after an adopted paragraph stays off" "$(json_by_code "$MVS" MV5 summary)" '"The old hooks stay loaded."'
check "a list under a listed MV line stays off" "$(field_by_code "$MVS" MV6 summary)" "it loads the hooks"
check "a list after a blank line stays off" "$(field_by_code "$MVS" MV7 summary)" 'run `gh pr merge 1`, and it merges'

}

positions_and_blocks_step_fences() {
# 3a1f. a fence after a step list is still the step's command block.
: > "$DATA/.active-sess-mvstepfence"
run "$(payload $'One step.\n\nMV1 - **Check** - it is clean\n1. Open a terminal in the\n   project folder.\n```\ngit status\n```' "sess-mvstepfence" "/home/x/pos")"
MVF="$LEDGER/home-x-pos/sess-mvstepfence.jsonl"
check "steps then a fence keep both" "$(json_by_code "$MVF" MV1 summary) $(json_by_code "$MVF" MV1 block)" '"it is clean\n1. Open a terminal in the project folder." "git status"'

# 3a1g. a fence nested in a step list is the block, the item's text indented
# below the fence wraps on, and the steps after it stay on the record.
: > "$DATA/.active-sess-mvnested"
run "$(payload $'One step.\n\nMV1 - **Enable the hook** - it shows on\n1. Open Settings.\n2. Run this in a terminal:\n   ```\n   cd ~/src/app\n   ```\n   Then press Enter.\n3. Click Restart.\n\nAfter the steps.' "sess-mvnested" "/home/x/pos")"
MVN="$LEDGER/home-x-pos/sess-mvnested.jsonl"
check "steps after a nested fence stay" "$(json_by_code "$MVN" MV1 summary)" '"it shows on\n1. Open Settings.\n2. Run this in a terminal: Then press Enter.\n3. Click Restart."'
check "the nested fence is the block"   "$(json_by_code "$MVN" MV1 block)" '"cd ~/src/app"'

# 3a1h. every fence among the steps joins the block in order, and a fence
# under an MV line with no steps still closes the record.
: > "$DATA/.active-sess-mvtwofence"
run "$(payload $'Two blocks.\n\nMV1 - **Build it** - it prints done\n1. Run this:\n   ```\n   cd ~/src/app\n   ```\n2. Then this:\n   ```\n   make all\n   ```\n3. Click Reload.\n\nMV2 - **Build that**\n```\nmake all\n```\nThe old build stays until then.' "sess-mvtwofence" "/home/x/pos")"
MV2F="$LEDGER/home-x-pos/sess-mvtwofence.jsonl"
check "two fences join the block in order" "$(json_by_code "$MV2F" MV1 block)" '"cd ~/src/app\nmake all"'
check "steps around two fences stay"      "$(json_by_code "$MV2F" MV1 summary)" '"it prints done\n1. Run this:\n2. Then this:\n3. Click Reload."'
check "a fence with no steps closes the record" "$(field_by_code "$MV2F" MV2 summary)" ""

# 3a1d. the block keeps its bytes: a line separator inside an argument, and
# blank lines at the fence's edges, survive; a shorter fence inside a longer
# one is part of the block.
: > "$DATA/.active-sess-mvbytes"
run "$(payload "$(printf 'One step.\n\nMV1 - **Print it** - two lines\n```\n\nprintf \"a\xe2\x80\xa8b\"\n\n```\n\nMV2 - **Write the doc** - it holds a fence\n````\ncat <<EOF > a.md\n```\nx\n```\nEOF\n````\n\nMV3 - **After** - still parsed')" "sess-mvbytes" "/home/x/pos")"
MVY="$LEDGER/home-x-pos/sess-mvbytes.jsonl"
check "separator and edge blank lines kept" "$(json_by_code "$MVY" MV1 block)" '"\nprintf \"a b\"\n"'
check "nested shorter fence stays inside"   "$(json_by_code "$MVY" MV2 block)" '"cat <<EOF > a.md\n```\nx\n```\nEOF"'
check "a line after the nested fence parses" "$(field_by_code "$MVY" MV3 summary)" "still parsed"

# 3a2. a coded line quoted inside a fence is an example, so it is not recorded
: > "$DATA/.active-sess-fence"
run "$(payload $'Answer.\n\n```\nF90 - **example in a fence** - not an item\n```\n\nF91 - **real item** - recorded' "sess-fence" "/home/x/pos")"
assert_silent "fence capture silent"
check "fenced code skipped" "$(python3 -c 'import json,sys; print(" ".join(json.loads(l)["code"] for l in open(sys.argv[1])))' "$LEDGER/home-x-pos/sess-fence.jsonl")" "F91"
: > "$DATA/.active-sess-tilde"
run "$(payload $'Answer.\n\n~~~\nF92 - **example** - not an item\n```\nF93 - **still fenced** - a backtick line does not close a tilde fence\n~~~\n\nF94 - **real item** - recorded' "sess-tilde" "/home/x/pos")"
assert_silent "tilde fence capture silent"
check "tilde-fenced codes skipped" "$(python3 -c 'import json,sys; print(" ".join(json.loads(l)["code"] for l in open(sys.argv[1])))' "$LEDGER/home-x-pos/sess-tilde.jsonl")" "F94"

# 3b. the lenient forms the pattern documents: bold around code and title,
# and a bold title with the summary run on after it
run "$(payload $'## Actions Taken\n**AT2 — Fixed x** — because\nF8 — **claim** trailing prose\nD3 — **choice**' "sess-e" "/home/x/repo-one")"
assert_silent "lenient forms silent"
LFILE="$LEDGER/home-x-repo-one/sess-e.jsonl"
check "bold-code title"     "$(field "$LFILE" 0 title)"   "Fixed x"
check "bold-code summary"   "$(field "$LFILE" 0 summary)" "because"
check "run-on title"        "$(field "$LFILE" 1 title)"   "claim"
check "run-on summary"      "$(field "$LFILE" 1 summary)" "trailing prose"
check "bold title alone"    "$(field "$LFILE" 2 title)"   "choice"
check "bold title alone summary" "$(field "$LFILE" 2 summary)" ""

# 3c. a hyphen or colon inside the title is part of the title; only a dash with
# a space on both sides, or a colon followed by a space, ends it. A line that
# opens with a ticket key is prose, never a code.
run "$(payload $'## Findings\nF1 - Is ATD-1274 done for this session? - the comment posted\n❓ **Q2** - Ask Jon for a re-review? - his approval stands\nMV3 - Start a fresh session, then say:\nATD-741: Fix Kerberos SPN docs\nF4: bare claim with an in-word hyphen re-checked' "sess-e" "/home/x/repo-one")"
assert_silent "in-title hyphen silent"
check "ticket key kept in title"   "$(field_by_code "$LFILE" F1 title)"   "Is ATD-1274 done for this session?"
check "ticket key title summary"   "$(field_by_code "$LFILE" F1 summary)" "the comment posted"
check "hyphenated word kept"       "$(field_by_code "$LFILE" Q2 title)"   "Ask Jon for a re-review?"
check "trailing colon dropped"     "$(field_by_code "$LFILE" MV3 title)"  "Start a fresh session, then say"
check "colon-space still splits"   "$(field_by_code "$LFILE" F4 title)"   "bare claim with an in-word hyphen re-checked"
check "ticket key line not a code" "$(python3 -c 'import json,sys; print(sum(1 for l in open(sys.argv[1]) if json.loads(l)["prefix"].startswith("ATD")))' "$LFILE")" "0"
}

sessions_and_truncation() {
# 4. a second session in the same project gets its own file
run "$(payload 'F9 - **later** - a second session' "sess-b" "/home/x/repo-one")"
assert_silent "second session silent"
check "sess-a untouched" "$(wc -l < "$FILE")" "4"
check "sess-b own file"  "$(wc -l < "$LEDGER/home-x-repo-one/sess-b.jsonl")" "1"

# 4b. redefining a code in the same session supersedes the earlier record
run "$(payload 'F9 - **later, corrected** - the rewrite of a blocked reply' "sess-b" "/home/x/repo-one")"
assert_silent "redefinition silent"
check "supersede keeps one record" "$(wc -l < "$LEDGER/home-x-repo-one/sess-b.jsonl")" "1"
check "supersede keeps the newest" "$(field "$LEDGER/home-x-repo-one/sess-b.jsonl" 0 title)" "later, corrected"
run "$(payload 'AT4 - **a different code** - appends rather than replaces' "sess-b" "/home/x/repo-one")"
check "different code appends" "$(wc -l < "$LEDGER/home-x-repo-one/sess-b.jsonl")" "2"

# 4b. the project comes from the transcript's parent dir, so a cd inside the
# session does not split it across ledger directories (F25)
run "$(python3 -c 'import json; print(json.dumps({"hook_event_name":"Stop","last_assistant_message":"F1 - **moved** - cwd changed","session_id":"sess-m","cwd":"/home/x/repo-one/sub/dir","transcript_path":"/home/x/.claude/projects/-home-x-repo-one/sess-m.jsonl"}))')"
if [ -e "$LEDGER/home-x-repo-one/sess-m.jsonl" ]; then PASS=$((PASS+1)); else
  echo "FAIL moved cwd: no file under home-x-repo-one"; FAIL=$((FAIL+1)); fi
if [ ! -e "$LEDGER/home-x-repo-one-sub-dir/sess-m.jsonl" ]; then PASS=$((PASS+1)); else
  echo "FAIL moved cwd wrote under the cwd slug"; FAIL=$((FAIL+1)); fi
check "moved cwd project field" "$(field "$LEDGER/home-x-repo-one/sess-m.jsonl" 0 project)" "home-x-repo-one"

# 5. the summary field is truncated on write, since it is free text
LONG="$(python3 -c 'print("F1 - **long** - " + "x"*2500)')"
run "$(payload "$LONG" "sess-c" "/home/x/repo-two")"
check "summary truncated" "$(python3 -c 'import json,sys; print(len(json.loads(open(sys.argv[1]).readline())["summary"]))' "$LEDGER/home-x-repo-two/sess-c.jsonl")" "2000"
}

drift_1() {
# 7. code identity drift. A code carrying a different claim than the one
# on file blocks, and the record on file survives, because the repair the block
# asks for reinstates it.
for s in g h h2 h3 i j k l; do : > "$DATA/.active-sess-$s"; done
DFILE="$LEDGER/home-x-drift/sess-g.jsonl"
run "$(payload 'F1 - **the parser drops CRLF on the Windows fixture** - it never fired in tests' "sess-g" "/home/x/drift")"
assert_silent "drift baseline silent"
run "$(payload 'F1 - **the release tag points at the wrong commit entirely** - the tag moved' "sess-g" "/home/x/drift")"
check "redefinition blocks"        "$RC" "2"
check "redefinition keeps one record" "$(wc -l < "$DFILE")" "1"
check "redefinition keeps the original" "$(field "$DFILE" 0 title)" "the parser drops CRLF on the Windows fixture"
case "$OUT" in
  *"Katharsis code identity check"*"F1"*) PASS=$((PASS+1)) ;;
  *) echo "FAIL redefinition reason: $OUT"; FAIL=$((FAIL+1)) ;;
esac
case "$OUT" in
  *"Do NOT reprint the reply"*) PASS=$((PASS+1)) ;;
  *) echo "FAIL redefinition repair is not the appended one: $OUT"; FAIL=$((FAIL+1)) ;;
esac
case "$OUT" in
  *"same item in new words, send only"*"stands as on file"*) PASS=$((PASS+1)) ;;
  *) echo "FAIL redefinition repair offers no rewording case: $OUT"; FAIL=$((FAIL+1)) ;;
esac
# The rewording repair: "F1 stands as on file." defines nothing, so it passes.
run "$(payload 'F1 stands as on file.' "sess-g" "/home/x/drift")"
assert_silent "the stands-as-on-file repair passes"
check "the repair keeps the original" "$(field "$DFILE" 0 title)" "the parser drops CRLF on the Windows fixture"

# 7b. an E line naming the code is the escape: the reply already said which
# definition is current, so the new one is recorded and nothing blocks.
run "$(payload 'F1 - **the parser drops CRLF on the Windows fixture** - it never fired in tests' "sess-h" "/home/x/drift")"
assert_silent "E-escape baseline silent"
run "$(payload $'## Errata\nE2 - **F1 no longer means the CRLF fixture** - the reading below replaces it\n\n## Findings\nF1 - **the release tag points at the wrong commit entirely** - the tag moved' "sess-h" "/home/x/drift")"
assert_silent "E line naming the code escapes the block"
check "E-escape records the newest" "$(field_by_code "$LEDGER/home-x-drift/sess-h.jsonl" F1 title)" "the release tag points at the wrong commit entirely"

# 7b2. a correction keeps its code: the line restated under the same code ends
# with its erratum's code, the E line holds the old wording, nothing blocks, and
# the code's record carries the corrected line.
run "$(payload 'F1 - **the parser drops CRLF on the Windows fixture** - it never fired in tests' "sess-h2" "/home/x/drift")"
assert_silent "correction baseline silent"
run "$(payload $'## Findings\nF1 - **the release tag points at the wrong commit entirely** - the tag moved (E2)\n\n## Errata\nE2 - **as first written: the parser drops CRLF on the Windows fixture** - the fixture was never loaded' "sess-h2" "/home/x/drift")"
assert_silent "a correction marked with its erratum does not block"
check "correction records the corrected line under the old code" "$(field_by_code "$LEDGER/home-x-drift/sess-h2.jsonl" F1 title)" "the release tag points at the wrong commit entirely"
check "the erratum holds the old wording" "$(field_by_code "$LEDGER/home-x-drift/sess-h2.jsonl" E2 title)" "as first written: the parser drops CRLF on the Windows fixture"
run "$(payload 'F1 - **the parser drops CRLF on the Windows fixture** - it never fired in tests' "sess-h3" "/home/x/drift")"
run "$(payload 'F1 - **the release tag points at the wrong commit entirely** - the tag moved (E9)' "sess-h3" "/home/x/drift")"
check "a marker naming no erratum in the reply still blocks" "$RC" "2"
case "$OUT" in
  *"first written"*) PASS=$((PASS+1)) ;;
  *) echo "FAIL drift repair names the keep-the-code form: $OUT"; FAIL=$((FAIL+1)) ;;
esac

# 7c. a stop already blocked this turn always passes, so a false positive costs
# one appended paragraph rather than a deadlock.
run "$(payload 'F1 - **the parser drops CRLF on the Windows fixture** - it never fired in tests' "sess-i" "/home/x/drift")"
assert_silent "loop-guard baseline silent"
run "$(payload_active 'F1 - **the release tag points at the wrong commit entirely** - the tag moved' "sess-i" "/home/x/drift")"
assert_silent "stop_hook_active passes the drift check"
}

drift_2() {
# 7d. the same claim reworded is not drift: the reader can still tell what the
# code means, and a rule that fires here fires on every rewritten reply.
run "$(payload 'D3 - **ten waves, split on subtree boundaries, each under 42 pages** - the tree decides' "sess-j" "/home/x/drift")"
assert_silent "rewording baseline silent"
run "$(payload 'D3 - **ten waves on subtree boundaries, none over 42 pages** - the tree decides' "sess-j" "/home/x/drift")"
assert_silent "reworded claim does not block"

# 7e. a title short enough to be a CODE_RE fragment is never compared.
run "$(payload 'AT9 - **wrote test** - the fixture' "sess-k" "/home/x/drift")"
assert_silent "short-title baseline silent"
run "$(payload 'AT9 - **ran build** - the log' "sess-k" "/home/x/drift")"
assert_silent "short title is not compared"

# 7f. a cross-turn renumber captures to telemetry and never blocks: the harmful
# case sits at the same similarity as two genuinely distinct findings.
run "$(payload 'F4 - **the schema enum calls the type explanation** - doc-templates disagrees' "sess-l" "/home/x/drift")"
assert_silent "renumber baseline silent"
run "$(payload 'F7 - **the schema enum calls the type explanation** - doc-templates disagrees' "sess-l" "/home/x/drift")"
assert_silent "renumber captures without blocking"
check "renumber telemetry line" "$(wc -l < "$DATA/telemetry/drift.jsonl")" "1"
check "renumber names the old code" "$(field_by_code "$DATA/telemetry/drift.jsonl" F7 was_code)" "F4"
check "renumber names the new code" "$(field_by_code "$DATA/telemetry/drift.jsonl" F7 code)" "F7"
check "renumber records no reply text" "$(grep -c '"title"' "$DATA/telemetry/drift.jsonl")" "0"
}

telemetry_and_failsafes() {
# 8. prose headings: one telemetry record per reply, counts only.
# A `##` over prose is a heading; a stock group name or a coded line under the
# header makes it a group; a group opening with prose has a theme line.
HFILE="$DATA/telemetry/headings.jsonl"
: > "$DATA/.active-sess-p"
run "$(payload $'The answer line.\n\n## First idea\n\nPara one.\n\nPara two.\n\nPara three.\n\n## Findings\n\nAll three trace to one loader.\n\nF1 - **the loader shadows the config** - repo-local first\nF2 - **the pin never applied** - same loader\n\n## Questions\n\n❓ **Q1** - **which fixture?**\n   a. x\n\n➡️ a - because' "sess-p" "/home/x/prose")"
assert_silent "headings capture silent"
check "headings counts prose sections only" "$(last_field "$HFILE" headings)" "1"
check "max_run is the longest paragraph run"  "$(last_field "$HFILE" max_run)"  "3"
check "bare is 0 when the answer line stands alone" "$(last_field "$HFILE" bare)" "0"
check "themes counts a group opening with prose" "$(last_field "$HFILE" themes)" "1"
check "headings record carries no text" "$(python3 -c 'import json,sys; print(sorted(json.loads(open(sys.argv[1]).readlines()[-1])))' "$HFILE")" "['bare', 'headings', 'max_run', 'project', 'session_id', 'themes', 'ts']"
run "$(payload $'The answer line.\n\nA bare paragraph.\n\nAnother one, with a fence:\n\n```\ncode\n\nmore code\n```\n\n## Bespoke group\n\nZ1 - **a claim** - evidence' "sess-p" "/home/x/prose")"
assert_silent "bare capture silent"
check "bare counts paragraphs after the answer line under no heading" "$(last_field "$HFILE" bare)" "3"
check "a coded line makes a bespoke header a group" "$(last_field "$HFILE" headings)" "0"
check "a group opening with a coded line has no theme" "$(last_field "$HFILE" themes)" "0"
check "one record per reply" "$(wc -l < "$HFILE")" "$(python3 -c 'import sys; print(int(sys.argv[1]))' "$(wc -l < "$HFILE")")"

# 8b. questions: one record per reply, counts only.
QFILE="$DATA/telemetry/decisions.jsonl"
: > "$DATA/.active-sess-q"
run "$(payload $'Done.\n\n## Findings\nF1 - **the loader reads the repo copy first** - so the pin never applied; `src/load.ts:40`\nF2 - **two fixtures disagree** - `a/b.ts:3` and `c/d.ts:9` differ\n\n## Questions\n\n❓ **Q1** - **Start NA1 now?** - x\n\n❓ **Q2** - **Post the reply to Jon?** - y' "sess-q" "/home/x/q")"
assert_silent "decisions capture silent"
check "questions counted" "$(last_field "$QFILE" questions)" "2"
check "gate-shaped question counted" "$(last_field "$QFILE" gates)" "1"
check "addressed counts F lines with an address" "$(last_field "$QFILE" addressed)" "2"
check "multi counts lines with two or more" "$(last_field "$QFILE" multi)" "1"
check "first ask is not a re-ask" "$(last_field "$QFILE" reasked)" "0"
run "$(payload $'Still open.\n\n## Questions\n\n❓ **Q2** - **Post the reply to Jon?** - y' "sess-q" "/home/x/q")"
check "a restated question counts as re-asked" "$(last_field "$QFILE" reasked)" "1"
check "decisions record carries no text" "$(python3 -c 'import json,sys; print(sorted(json.loads(open(sys.argv[1]).readlines()[-1])))' "$QFILE")" "['addressed', 'gates', 'multi', 'project', 'questions', 'reasked', 'session_id', 'ts']"

# 6. failsafes: malformed payload, no coded items, no reply, unwritable ledger
run 'not json'
assert_silent "malformed payload silent"
run "$(payload 'Plain prose with no coded items.' "sess-d" "/home/x/repo-two")"
assert_silent "uncoded reply silent"
if [ ! -e "$LEDGER/home-x-repo-two/sess-d.jsonl" ]; then PASS=$((PASS+1)); else
  echo "FAIL uncoded reply wrote a file"; FAIL=$((FAIL+1)); fi
run '{"hook_event_name":"Stop","session_id":"sess-e","cwd":"/home/x/repo-two"}'
assert_silent "missing reply silent"
mkdir -p "$LEDGER/home-x-repo-three/sess-f.jsonl"
run "$(payload 'F1 - **a** - b' "sess-f" "/home/x/repo-three")"
assert_silent "unwritable ledger silent"
}

transcript_path_1() {
# The transcript path, written on every Stop because a mod hook on
# classic.Stop never runs on an organization-managed account. It goes in two
# files beside the record that only this hook writes: sessions/<sid>.transcript
# holds the path, and sessions/<sid>.transcript-seen appears once the
# transcript file exists and is never removed. The record itself is never
# rewritten here, so the prompt hook and the title can never lose a field to
# this hook or take one from it. Only a session with a record gets the files,
# a reply or none.
mkdir -p "$SESSIONS"
TRANSCRIPT="$SANDBOX/projects/p/sess-t.jsonl"

make_record sess-t
rec_before="$(cat "$SESSIONS/sess-t.json")"; stamp_before="$(stat -c %Y.%i "$SESSIONS/sess-t.json")"
run "$(stop_with_path sess-t "$TRANSCRIPT")"
assert_silent "transcript path silent"
check "transcript path recorded"  "$(side sess-t)" "$TRANSCRIPT"
check "path file ends in a newline" "$(tail -c 1 "$SESSIONS/sess-t.transcript" | od -An -c | tr -d ' ')" '\n'
check "transcript not yet seen"   "$(seen sess-t)" unseen
check "record left as it was"     "$(cat "$SESSIONS/sess-t.json")" "$rec_before"
check "record never replaced"     "$(stat -c %Y.%i "$SESSIONS/sess-t.json")" "$stamp_before"
mkdir -p "$(dirname "$TRANSCRIPT")" && : > "$TRANSCRIPT"
run "$(stop_with_path sess-t "$TRANSCRIPT")"
check "transcript seen once it exists" "$(seen sess-t)" seen
rm -f "$TRANSCRIPT"
path_stamp="$(stat -c %Y.%i "$SESSIONS/sess-t.transcript")"
run "$(stop_with_path sess-t "$TRANSCRIPT")"
check "seen transcript stays seen"    "$(seen sess-t)" seen
check "unchanged path not rewritten"  "$(stat -c %Y.%i "$SESSIONS/sess-t.transcript")" "$path_stamp"

run "$(payload 'F1 - **coded** - with a path' "sess-u" "/home/x/repo-t")"
run "$(stop_with_path sess-u "$TRANSCRIPT")"
assert_silent "no record silent"
if [ ! -e "$SESSIONS/sess-u.json" ] && [ ! -e "$SESSIONS/sess-u.transcript" ]; then PASS=$((PASS+1)); else
  echo "FAIL a session with no record got a record or a path"; FAIL=$((FAIL+1)); fi
}

transcript_path_2() {
# A session id that is a path never reaches a file outside sessions/: ../sess-x
# would name $DATA/sess-x.json and $DATA/sess-x.transcript.
make_record sess-x "$DATA/sess-x.json"
run "$(stop_with_path ../sess-x "$TRANSCRIPT")"
assert_silent "path-like session id silent"
if [ ! -e "$DATA/sess-x.transcript" ]; then PASS=$((PASS+1)); else
  echo "FAIL a path-like session id wrote outside sessions/"; FAIL=$((FAIL+1)); fi

# The folder run_faulted plants its sitecustomize module in.
mkdir -p "$FAULTS"
}

transcript_path_3() {
# On every fault path the rest of the Stop goes on: each session is active
# and its reply's coded line still lands in the ledger. A record that will
# not parse, or is not an object, still gets the path beside it, since the
# hook only checks that the record exists; kref's readSession reads no session
# from such a record, so the path is never shown. An unwritable sessions dir
# or a failed rename leaves no path.
for s in v o w r; do : > "$DATA/.active-sess-$s"; done
printf 'not json' > "$SESSIONS/sess-v.json"
run "$(stop_with_path sess-v "$TRANSCRIPT" 'F1 - **after an unreadable record** - x')"
assert_silent "unreadable record silent"
check "unreadable record left alone" "$(cat "$SESSIONS/sess-v.json")" "not json"
check "unreadable record keeps the ledger row" "$(ledger_title sess-v)" "after an unreadable record"
check "unreadable record still gets the path" "$(side sess-v)" "$TRANSCRIPT"
printf '%s\n' '[1, 2]' > "$SESSIONS/sess-o.json"
run "$(stop_with_path sess-o "$TRANSCRIPT" 'F1 - **after a non-object record** - x')"
assert_silent "non-object record silent"
check "non-object record left alone" "$(cat "$SESSIONS/sess-o.json")" "[1, 2]"
check "non-object record keeps the ledger row" "$(ledger_title sess-o)" "after a non-object record"
check "non-object record still gets the path" "$(side sess-o)" "$TRANSCRIPT"
make_record sess-w
chmod a-w "$SESSIONS"
run "$(stop_with_path sess-w "$TRANSCRIPT" 'F1 - **after an unwritable sessions dir** - x')"
chmod u+w "$SESSIONS"
assert_silent "unwritable sessions dir silent"
check "unwritable sessions dir writes no path" "$(side sess-w)" "<absent>"
check "unwritable sessions dir keeps the ledger row" "$(ledger_title sess-w)" "after an unwritable sessions dir"
# A rename that fails after the temp file is written leaves no path file and
# no temp file behind.
make_record sess-r
run_faulted 'import os
_replace = os.replace
def _fail(src, dst, *a, **k):
    if str(dst).endswith(".transcript"):
        raise OSError("planted rename failure")
    return _replace(src, dst, *a, **k)
os.replace = _fail' "$(stop_with_path sess-r "$TRANSCRIPT" 'F1 - **after a failed rename** - x')"
assert_silent "failed rename silent"
check "failed rename writes no path" "$(side sess-r)" "<absent>"
check "failed rename keeps the ledger row" "$(ledger_title sess-r)" "after a failed rename"
tmps=("$SESSIONS"/*.tmp)
if [ ! -e "${tmps[0]}" ]; then PASS=$((PASS+1)); else
  echo "FAIL a temp file was left in sessions/: ${tmps[*]}"; FAIL=$((FAIL+1)); fi
}

record_races() {
# The interleaving the review found: the title hook replaces the record while
# a Stop is writing. The planted fault plays the title hook at the moment of
# the Stop's rename. Both the late title and the path survive.
make_record sess-i
run_faulted 'import json, os
_replace = os.replace
def _title_lands(src, dst, *a, **k):
    rec = os.path.join(os.path.dirname(str(dst)), "sess-i.json")
    if os.path.basename(str(dst)).startswith("sess-i."):
        r = json.load(open(rec, encoding="utf-8"))
        r["title"] = "Late title"
        with open(rec, "w", encoding="utf-8") as w:
            w.write(json.dumps(r, indent=2) + "\n")
    return _replace(src, dst, *a, **k)
os.replace = _title_lands' "$(stop_with_path sess-i "$TRANSCRIPT")"
assert_silent "title during a Stop silent"
check "title during a Stop survives" "$(rec_field "$SESSIONS/sess-i.json" title)" '"Late title"'
check "path during a title survives" "$(side sess-i)" "$TRANSCRIPT"

# A Stop that saw no transcript file, after one that did, never takes the
# seen mark back.
make_record sess-c
mkdir -p "$(dirname "$TRANSCRIPT")" && : > "$TRANSCRIPT"
run "$(stop_with_path sess-c "$TRANSCRIPT")"
rm -f "$TRANSCRIPT"
run "$(stop_with_path sess-c "$SANDBOX/projects/p/other.jsonl")"
check "a later Stop that saw no file keeps the seen mark" "$(seen sess-c)" seen

# The path files take the record's mode: 0600 stays 0600 under umask 022, and
# 0644 stays 0644.
: > "$TRANSCRIPT"
for mode in 600 644; do
  make_record "sess-m$mode"
  chmod "$mode" "$SESSIONS/sess-m$mode.json"
  OUT="$(stop_with_path "sess-m$mode" "$TRANSCRIPT" | (umask 022; HOME="$SANDBOX" "$LEDGER_HOOK") 2>&1)"; RC=$?
  assert_silent "mode $mode silent"
  check "mode $mode gets the path" "$(side "sess-m$mode")" "$TRANSCRIPT"
  check "mode $mode on the path file" "$(stat -c %a "$SESSIONS/sess-m$mode.transcript")" "$mode"
  check "mode $mode on the seen mark" "$(stat -c %a "$SESSIONS/sess-m$mode.transcript-seen")" "$mode"
done
rm -f "$TRANSCRIPT"

# The ordinary Stop: an active session with a record, a reply with a coded
# line, and the transcript path. The path lands beside the record and the
# item in the ledger.
: > "$DATA/.active-sess-n"
make_record sess-n
run "$(stop_with_path sess-n "$TRANSCRIPT" 'F1 - **the reply is recorded** - with its path')"
assert_silent "ordinary Stop silent"
check "ordinary Stop records the path" "$(side sess-n)" "$TRANSCRIPT"
check "ordinary Stop writes the ledger" "$(ledger_title sess-n)" "the reply is recorded"
}

records
positions_and_blocks_1
positions_and_blocks_2
positions_and_blocks_3
positions_and_blocks_steps
positions_and_blocks_step_fences
sessions_and_truncation
drift_1
drift_2
telemetry_and_failsafes
transcript_path_1
transcript_path_2
transcript_path_3
record_races

echo
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
