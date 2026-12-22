#!/usr/bin/env bash
# The token-cut journey through the script and the Stop gate, in one session
# with its own data directory: a typed turn answered from its card with no tool
# call is counted carded, and a work turn that runs the routing script beside
# its first other tool call prints one line and passes the gate. The prompt
# hook's half of the journey (a silent untyped turn, the question rules
# attached after an open question, the re-attach after a compaction) runs
# under `claude plugin test .` in tests/token-journey.test.ts, since the hook
# needs the engine and CI runs this suite without it.

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$DIR/.."
SCRIPT="$ROOT/scripts/katharsis-exchange-style.sh"
GATE="$ROOT/scripts/stop-classify.sh"
PASS=0; FAIL=0
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
SID=journey-1
DATA="$T/data"
MISSES="$DATA/telemetry/gate-misses.jsonl"
TR="$T/transcript.jsonl"

expect() { local name="$1"; shift; if "$@"; then PASS=$((PASS+1)); else echo "FAIL $name"; FAIL=$((FAIL+1)); fi; }
misses() { [ -f "$MISSES" ] && wc -l < "$MISSES" || echo 0; }
stop() { printf '{"hook_event_name":"Stop","session_id":"%s","transcript_path":"%s","last_assistant_message":"%s"}' "$SID" "$TR" "$1" \
  | HOME="$T" KATHARSIS_DATA="$DATA" "$GATE" >/dev/null 2>&1; }

# A typed question the card answers: no tool call, no script, counted carded.
turn_carded() {
  printf '%s\n' '{"type":"user","message":{"content":[{"type":"text","text":"does kref have a json mode?"}]}}' \
    '{"type":"assistant","message":{"content":[{"type":"text","text":"Yes: kref --json."}]}}' > "$TR"
  stop "Yes: kref --json."
  expect "the no-tool turn is counted once" [ "$(misses)" -eq 1 ]
  expect "the no-tool turn is carded" grep -q '"status": "carded"' "$MISSES"
}

# A work turn: the script runs in the same request as a Read, prints its one
# line, stamps, and the gate passes the turn without a line.
turn_batched() {
  local out
  out="$(CLAUDE_CODE_SESSION_ID="$SID" KATHARSIS_DIR="$ROOT" KATHARSIS_DATA="$DATA" "$SCRIPT" work-request)"
  expect "the stamp-only run prints one line and the END line: $out" \
    [ "$out" = "$(printf '=== PRIMARY: work-request — stamped; the style'"'"'s card for this type shapes the reply ===\n\n=== END: work-request ===')" ]
  expect "the run stamps the session" grep -q 'work-request' "$DATA/.exchange-state-$SID"
  python3 -c 'import json,sys
cmd = "~/.claude/katharsis/scripts/katharsis-exchange-style.sh work-request >/dev/null"
rs = [{"type":"user","message":{"content":[{"type":"text","text":"fix the typo in the README"}]}},
      {"type":"assistant","message":{"content":[{"type":"tool_use","id":"r1","name":"Read","input":{"file_path":"README.md"}},
                                                {"type":"tool_use","id":"s1","name":"Bash","input":{"command":cmd}}]}},
      {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"r1","content":"text"},
                                           {"type":"tool_result","tool_use_id":"s1","content":""}]}},
      {"type":"assistant","message":{"content":[{"type":"text","text":"Fixed."}]}}]
for r in rs:
    print(json.dumps(r))' > "$TR"
  stop "Fixed."
  expect "the batched turn passes the gate uncounted" [ "$(misses)" -eq 1 ]
  expect "the gate spends the stamp" [ ! -e "$DATA/.exchange-state-$SID" ]
}

mkdir -p "$DATA"
: > "$DATA/.active-$SID"
turn_carded
turn_batched

echo
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
