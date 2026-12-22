#!/usr/bin/env bash
# Tests for cost-replay.py. Each case plants a projects directory holding one
# transcript and a plugin root, then asserts the exact report and exit code.
#
# The planted session runs on claude-opus-5-5 ($8/MTok 1h cache write, $0.20
# cache read, $20 output) and holds a 3,200-character style (1,000 tokens), a
# 320-character prompt-hook line (100 tokens) the changed hook drops, and one
# routing-script run alone in its request whose 640-character output (200
# tokens) is followed by a request with no tool call. Baseline: style $0.0082,
# hook $0.00082, guidance $0.0016, the lone run's extra request $0.002 and its
# output $0.002, $0.01462 in all. Changed: the plugin root's 320-character
# style (100 tokens), $0.00082; the no-tool turn runs no script.

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
REPLAY="$DIR/cost-replay.py"
PASS=0; FAIL=0
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

expect_rc() { # expect_rc <name> <code>
  if [ "$RC" -eq "$2" ]; then PASS=$((PASS+1)); else echo "FAIL $1: rc=$RC, want $2; $OUT"; FAIL=$((FAIL+1)); fi
}

expect_out() { # expect_out <name> <exact output>
  if [ "$OUT" = "$2" ]; then PASS=$((PASS+1)); else echo "FAIL $1: $OUT"; FAIL=$((FAIL+1)); fi
}

expect_has() { # expect_has <name> <substring>
  case "$OUT" in *"$2"*) PASS=$((PASS+1)) ;; *) echo "FAIL $1: no '$2' in $OUT"; FAIL=$((FAIL+1)) ;; esac
}

run() { OUT="$(python3 "$REPLAY" "$@" 2>&1)"; RC=$?; }

mkdir -p "$T/root/output-styles" "$T/root/styles/attach" "$T/root/scripts" "$T/projects/p" "$T/empty/p" "$T/untyped/p"
python3 - "$T" <<'PY'
import json, sys
t = sys.argv[1]
open(f"{t}/root/output-styles/katharsis.md", "w").write("---\nname: Katharsis\n---\n" + "x" * 318 + "\n")
ts = "2026-12-01T00:00:00Z"
def usage(write, read, out):
    return {"input_tokens": 0, "cache_creation_input_tokens": write, "cache_read_input_tokens": read,
            "output_tokens": out, "cache_creation": {"ephemeral_1h_input_tokens": write, "ephemeral_5m_input_tokens": 0}}
rows = [
    {"type": "attachment", "timestamp": ts, "attachment": {"type": "output_style_instructions",
        "style": {"name": "katharsis:Katharsis", "prompt": "s" * 3200}}},
    {"type": "attachment", "timestamp": ts, "attachment": {"type": "hook_additional_context", "hookName": "prompt.submit",
        "content": [("Classify the user's message by exchange type" + "h" * 400)[:320]]}},
    {"type": "assistant", "timestamp": ts, "requestId": "r1", "message": {"model": "claude-opus-5-5",
        "usage": usage(10000, 0, 100), "content": [{"type": "tool_use", "id": "t1", "name": "Bash",
        "input": {"command": "~/.claude/katharsis/scripts/katharsis-exchange-style.sh factual-question"}}]}},
    {"type": "user", "timestamp": ts, "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "content": "g" * 640}]}},
    {"type": "assistant", "timestamp": ts, "requestId": "r2", "message": {"model": "claude-opus-5-5",
        "usage": usage(1000, 10000, 50), "content": [{"type": "text", "text": "done"}]}},
]
open(f"{t}/projects/p/s.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in rows))
# An untyped fire before the first typed one, priced on a 5m cache write.
w5 = {"input_tokens": 0, "cache_creation_input_tokens": 1000, "cache_read_input_tokens": 0, "output_tokens": 0,
      "cache_creation": {"ephemeral_1h_input_tokens": 0, "ephemeral_5m_input_tokens": 1000}}
fire = lambda *lines: {"type": "attachment", "timestamp": ts, "attachment": {"type": "hook_additional_context",
    "hookName": "prompt.submit", "content": ["\n".join(lines)]}}
untyped = [rows[0], fire("Untyped turn (task-notification): " + "u" * 286), fire("Katharsis codes continue" + "k" * 296),
           {"type": "assistant", "timestamp": ts, "requestId": "r1", "message": {"model": "claude-opus-5-5",
            "usage": w5, "content": [{"type": "text", "text": "ok"}]}}]
open(f"{t}/untyped/p/s.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in untyped))
open(f"{t}/empty/p/s.jsonl", "w").write(json.dumps(rows[4]) + "\n")
PY

# A Katharsis session: exact totals, and a reduction that clears the default bar.
run --projects "$T/projects" --root "$T/root" --since 2026-11-01
expect_rc "pass exit" 0
expect_out "pass report" "sessions: 1
style: 320 chars; attach: {}
baseline overhead: \$0.0128
changed overhead: \$0.0008
reduction: 93.8% (bar 80%)"

# The same session against a bar it misses.
run --projects "$T/projects" --root "$T/root" --since 2026-11-01 --bar 95
expect_rc "missed bar exit" 1
expect_has "missed bar line" "reduction: 93.8% (bar 95%)"

# Requests before --since are not priced.
run --projects "$T/projects" --root "$T/root" --since 2026-12-02
expect_rc "out of range exit" 1
expect_has "out of range total" "baseline overhead: \$0.0000"

# The changed hook adds nothing on the untyped fire, so the typed fire after it
# keeps its counters line; the first request's 5m write is priced at the 5m
# rate: baseline 3200+320+320 chars, changed 320+320, at $5/MTok.
run --projects "$T/untyped" --root "$T/root" --since 2026-11-01
expect_has "untyped baseline at the 5m rate" "baseline overhead: \$0.0060"
expect_has "untyped changed keeps the typed fire's counters" "changed overhead: \$0.0010"

# A transcript with no Katharsis in it counts no session.
run --projects "$T/empty" --root "$T/root" --since 2026-11-01
expect_rc "no session exit" 1
expect_has "no session count" "sessions: 0"

# A missing projects directory is a usage error.
run --projects "$T/nowhere" --root "$T/root"
expect_rc "missing dir exit" 2
expect_out "missing dir message" "no projects directory at $T/nowhere"

# A malformed --since is a usage error.
run --projects "$T/projects" --root "$T/root" --since 12/01/2026
expect_rc "bad since exit" 2
expect_out "bad since message" "--since takes a date as YYYY-MM-DD, got 12/01/2026"

# The changed hook keeps a compaction resume's owed list but drops a task
# notification's whole output and every untyped line.
OUT="$(python3 -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("replay", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(m.changed_hook_lines(["Untyped turn (compaction-resume): x", "Owed before the compaction: AT1"], True))
print(m.changed_hook_lines(["Untyped turn (task-notification): x", "Owed: AT1"], True))' "$REPLAY")"
expect_out "compaction resume keeps its owed list" "$(printf '%s\n%s' "['Owed before the compaction: AT1']" '[]')"

echo "cost-replay: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
