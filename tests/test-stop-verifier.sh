#!/usr/bin/env bash
# Tests for stop-verifier.sh. Builds hook payloads carrying
# last_assistant_message, then asserts when the hook blocks (exit 2 + reason
# on stderr), what the reason carries, and every failsafe (exit 0, silent).

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
HOOK="$DIR/../scripts/stop-verifier.sh"
PASS=0; FAIL=0
KATHARSIS_DATA="$(mktemp -d)"; export KATHARSIS_DATA
trap 'rm -rf "$KATHARSIS_DATA"' EXIT
: > "$KATHARSIS_DATA/.active"  # Katharsis active for every case but the gate test

# run <reply_text> <stop_hook_active>: sets OUT (stderr) and RC
run() {
  OUT="$(python3 -c 'import json,sys; print(json.dumps({
    "hook_event_name": "Stop",
    "stop_hook_active": sys.argv[2] == "true",
    "last_assistant_message": sys.argv[1]}))' "$1" "$2" \
    | "$HOOK" 2>&1 >/dev/null)"
  RC=$?
}

# raw <payload>: same, for hand-built payloads
raw() {
  OUT="$(printf '%s' "$1" | "$HOOK" 2>&1 >/dev/null)"
  RC=$?
}

assert_block() { # assert_block <name> <must_contain>  (checks OUT/RC)
  local name="$1" want="$2"
  if [ "$RC" -eq 2 ] && grep -qF "$want" <<<"$OUT"; then
    PASS=$((PASS+1))
  else
    echo "FAIL $name: expected exit 2 + stderr containing '$want', got rc=$RC out: $OUT"
    FAIL=$((FAIL+1))
  fi
}

assert_pass() { # assert_pass <name>  (checks OUT/RC)
  local name="$1"
  if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then PASS=$((PASS+1)); else
    echo "FAIL $name: expected exit 0 and no stderr, got rc=$RC out: $OUT"
    FAIL=$((FAIL+1)); fi
}

DIRTY='The test fails — the fixture is stale.'
CLEAN='The fixture predates the schema, so the test fails.'
# Trips r4-opening-narration, whose repair is the finding appended on its own line.
BLOCKING="Let me check the fixture. The fixture predates the schema, so the test fails."
# Trips r2-comprehension, which left the blocking set once a block was confined to
# repairs that append: an opener already read cannot be un-read by adding lines.
SYCOPHANT="You're absolutely right. The fixture predates the schema, so the test fails."

# Trips r19 (MV1, no command), r20 (MV2 points away), and r21 (MV3 builds its
# command with git -C), all capture-only.
USERSTEP="$(printf 'Two steps are yours.\n\nMV1 - **Restart the sessions** - they still run the old hooks.\n\nMV2 - **Merge it** - run `gh pr merge 1` as before.\n\nMV3 - **Check it** - run `git -C ~/src/app status`, and it is clean.')"

# 0. the user-step rules capture and never hold
run "$USERSTEP" false
assert_pass "user-step rules never hold"

# 1. a blocking-set hit exits 2, and stderr carries the rule and fix
run "$BLOCKING" false
assert_block "blocking rule blocks" "r4-opening-narration"
assert_block "reason asks for the finding appended alone" "the finding, stated on its own line"
assert_block "reason forbids a reprint" "Do NOT reprint the reply"

# 1a. the reply is never demanded again, whichever class fired
if ! grep -qiE 'rewrite that reply|write (the|that) reply again' <<<"$OUT"; then
  PASS=$((PASS+1)); else
  echo "FAIL reason demands no rewrite: got: $OUT"; FAIL=$((FAIL+1)); fi

# 1b. r2 captures without blocking, because nothing appended repairs it
run "$SYCOPHANT" false
assert_pass "announced comprehension does not block"

# 1c. a preference hit captures without blocking, so a colon or dash never
# costs a reply reprint
run "$DIRTY" false
assert_pass "preference rule does not block"

# 2. block path writes nothing to stdout (the reason travels on stderr only)
out_stdout="$(python3 -c 'import json,sys; print(json.dumps({
  "hook_event_name": "Stop", "stop_hook_active": False,
  "last_assistant_message": sys.argv[1]}))' "$BLOCKING" | "$HOOK" 2>/dev/null)"
if [ -z "$out_stdout" ]; then PASS=$((PASS+1)); else
  echo "FAIL block stdout empty: got: $out_stdout"; FAIL=$((FAIL+1)); fi

# 3. loop guard: same reply, stop_hook_active=true passes
run "$BLOCKING" true
assert_pass "stop_hook_active guard"

# 4. clean final reply passes
run "$CLEAN" false
assert_pass "clean reply passes"

# 5. dirty text inside a code fence is out of scope
run "$(printf 'The build passes.\n\n```\nrobust — paradigm\n```')" false
assert_pass "fenced code out of scope"

# 6. missing last_assistant_message passes
raw '{"hook_event_name": "Stop", "stop_hook_active": false}'
assert_pass "missing reply field passes"

# 7. whitespace-only reply passes
run "   " false
assert_pass "blank reply passes"

# 8. malformed hook payload passes
raw 'not json'
assert_pass "malformed payload passes"

# 9. non-string last_assistant_message passes
raw '{"stop_hook_active": false, "last_assistant_message": ["x"]}'
assert_pass "non-string reply passes"

# --- r15 captures without blocking ------------------------------------------------
# r15's old repair demanded an erratum plus a question, which taught asking and
# errata for filing slips (2026-09-23 reviews), so an ask on a settled code's line
# now passes and only reaches the corpus.
ASK_IN_NA='Done.

## Next Actions

NA1 - **Commit the change** - three files, on main. Say the word and I will branch and commit.'
run "$ASK_IN_NA" false
assert_pass "r15 captures without blocking"

# r18, a question worded as a request for a fact, captures and never holds: its
# repair is research, and a hold on asking taught the model to ask more.
FACT_Q='The fix is ready.

## Questions

❓ **Q1** - **Which Jira key does the PR go under?** - it is visible to colleagues.

   a. DOCS-412

   b. a new ticket

➡️ a - it is the open umbrella ticket.'
run "$FACT_Q" false
assert_pass "r18 captures without blocking"

# A preference-only reply still passes.
run 'The fixture is stale, so the test fails: the schema moved.' false
assert_pass "connector colon alone still passes"

# 10. gate: with no active marker the same blocking reply passes, because the
# session is not running Katharsis; a session's own marker re-enables it.
rm -f "$KATHARSIS_DATA/.active"
run "$BLOCKING" false
assert_pass "no active marker passes"
OUT="$(python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
  "stop_hook_active": False, "session_id": "s1", "last_assistant_message": sys.argv[1]}))' "$BLOCKING" \
  | "$HOOK" 2>&1 >/dev/null)"; RC=$?
assert_pass "another session's marker does not count"
: > "$KATHARSIS_DATA/.active-s1"
OUT="$(python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
  "stop_hook_active": False, "session_id": "s1", "last_assistant_message": sys.argv[1]}))' "$BLOCKING" \
  | "$HOOK" 2>&1 >/dev/null)"; RC=$?
assert_block "the session's own marker enables it" "r4-opening-narration"

# 11. telemetry: one counts-only row per reply in replies.jsonl, carrying the full
# model id, the last stamped type, the word count, the ask flag, and rule counts.
ROWS="$KATHARSIS_DATA/telemetry/replies.jsonl"
rm -f "$ROWS"
printf 'claude-opus-5-5\n' > "$KATHARSIS_DATA/.model-id-s1"
printf '2026-09-25T00:00:00Z\tdiagnosis\t\n' > "$KATHARSIS_DATA/.exchange-last-s1"
send() { # send <reply>: a payload for session s1, stderr dropped
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
    "stop_hook_active": False, "session_id": "s1",
    "transcript_path": "/x/-home-me-proj/s1.jsonl", "last_assistant_message": sys.argv[1]}))' "$1" \
    | "$HOOK" >/dev/null 2>&1
}
field() { # field <row-number> <python expression over row r>
  python3 -c 'import json,sys; rows=[json.loads(l) for l in open(sys.argv[1])]; r=rows[int(sys.argv[2])]; print(eval(sys.argv[3]))' "$ROWS" "$1" "$2"
}
check() { # check <name> <got> <want>
  if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else
    echo "FAIL $1: want '$3', got '$2'"; FAIL=$((FAIL+1)); fi
}
row_shape() { # one row per reply: its fields, and what sets ends_on_ask and after_hold
  send "$CLEAN"
  check "row carries the full model id" "$(field 0 'r["model"]')" "claude-opus-5-5"
  check "row carries the stamped type" "$(field 0 'r["type"]')" "diagnosis"
  check "row counts words" "$(field 0 'r["reply_words"]')" "9"
  check "row names the project" "$(field 0 'r["project"]')" "home-me-proj"
  check "clean reply has no rules" "$(field 0 'r["rules"]')" "{}"
  check "clean reply does not end on an ask" "$(field 0 'r["ends_on_ask"]')" "False"
  send "$BLOCKING"
  check "a blocked reply still gets its row" "$(field 1 'r["rules"].get("r4-opening-narration")')" "1"
  send "$(printf 'The fix is in.\n\nWant me to open the PR?')"
  check "a closing question sets ends_on_ask" "$(field 2 'r["ends_on_ask"]')" "True"
  send "$(printf 'The fix is in.\n\n## Questions\n\n1. Merge now?')"
  check "a question inside the round does not" "$(field 3 'r["ends_on_ask"]')" "False"
  send "$(printf 'The fix is in.\n\n```\nwhy?\n```')"
  check "a fenced line does not" "$(field 4 'r["ends_on_ask"]')" "False"
  send "$(printf 'The fix is in.\n\n~~~\nwhy?\n```\nstill fenced?\n~~~')"
  check "a line in a tilde fence does not, past a backtick line" "$(field 5 'r["ends_on_ask"]')" "False"
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
    "stop_hook_active": True, "session_id": "s1", "last_assistant_message": sys.argv[1]}))' "$BLOCKING" \
    | "$HOOK" >/dev/null 2>&1
  check "a hold's repair gets its own row" "$(field 6 'r["after_hold"]')" "True"
}
rule_rows() { # the capture-only rules reach the row, and no row carries reply text
  # r17 counts a caveat left open without holding the reply.
  OUT="$(python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
    "stop_hook_active": False, "session_id": "s1", "last_assistant_message": sys.argv[1]}))' \
    "$(printf 'The fix-all works.\n\nC2 - **Two edge cases are left open** - redo restores one note.')" \
    | "$HOOK" 2>&1 >/dev/null)"; RC=$?
  assert_pass "r17 captures without blocking"
  check "r17 is counted in the row" "$(field 7 'r["rules"].get("r17-caveat-unblocked")')" "1"
  check "a first stop is not after a hold" "$(field 0 'r["after_hold"]')" "False"
  send "$FACT_Q"
  check "r18 reaches the reply's row" "$(field -1 'r["rules"].get("r18-fact-question")')" "1"
  # Two fact questions in one reply are counted twice in the row.
  send "$(printf 'Q1 - **Where is the hook?** - x\n\nQ2 - **What is the key?** - y')"
  check "two r18 hits count two in the row" "$(field -1 'r["rules"].get("r18-fact-question")')" "2"
  # With the packs dir missing, r18 still reaches the row; the pack-fed rules go quiet.
  nopacks="$(mktemp -d)"
  cp "$DIR/../scripts/stop-verifier.sh" "$DIR/../scripts/detect-reply.sh" "$nopacks/"
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
    "stop_hook_active": False, "session_id": "s1",
    "transcript_path": "/x/-home-me-proj/s1.jsonl", "last_assistant_message": sys.argv[1]}))' \
    "Q1 - **Where is the hook?** - x" | "$nopacks/stop-verifier.sh" >/dev/null 2>&1
  check "r18 reaches the row with packs missing" "$(field -1 'r["rules"].get("r18-fact-question")')" "1"
  rm -rf "$nopacks"
  send "$USERSTEP"
  check "a user step with no command is recorded" "$(field -1 'r["rules"].get("r19-user-step-no-command")')" "1"
  check "a user step that points away is recorded" "$(field -1 'r["rules"].get("r20-user-step-points-away")')" "1"
  check "a user step built the clever way is recorded" "$(field -1 'r["rules"].get("r21-user-step-clever-command")')" "1"
  # Checked after every row is written, the r18 and user-step rows included.
  if grep -qE 'fix is in|Jira key|DOCS-412|Where is the hook' "$ROWS"; then echo "FAIL rows carry no reply text"; FAIL=$((FAIL+1)); else PASS=$((PASS+1)); fi
  # The user-step rules' rows carry counts only, never the step's title, body, or command.
  for s in 'Restart the sessions' 'old hooks' 'gh pr merge' 'as before' 'git -C'; do
    if grep -qF "$s" "$ROWS"; then echo "FAIL user-step rows carry no reply text: $s"; FAIL=$((FAIL+1)); else PASS=$((PASS+1)); fi
  done
}
row_shape
rule_rows
# an unwritable telemetry dir costs the row, never the check
rm -rf "$KATHARSIS_DATA/telemetry"; : > "$KATHARSIS_DATA/telemetry"
OUT="$(python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop",
  "stop_hook_active": False, "session_id": "s1", "last_assistant_message": sys.argv[1]}))' "$BLOCKING" \
  | "$HOOK" 2>&1 >/dev/null)"; RC=$?
assert_block "unwritable telemetry still blocks r4" "r4-opening-narration"
rm -f "$KATHARSIS_DATA/telemetry"

echo
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
