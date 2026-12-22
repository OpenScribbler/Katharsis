#!/usr/bin/env bash
# stop-classify.sh: Stop hook that checks whether this turn classified the
# exchange type. katharsis-exchange-style.sh stamps .exchange-state-<sessionId>
# every time it runs; this hook consumes the stamp. When none exists, it records
# the miss to telemetry/gate-misses.jsonl and exits 0; a stamp whose --full read
# of the guidance was cut short is recorded there too, as "truncated", and a
# typed turn that made no tool call is recorded as "carded", since the style
# tells the model to skip the script on such a turn. It never blocks: a block
# after the reply is on screen can only produce a second reply, and the audit
# (30 misses over 19 sessions, 2026-09-03) showed every miss had a mechanical
# cause the prompt hook now handles, so the gate's job is to count.
#
# A bash-mode turn (`! kref F3`) is the one untyped turn the prompt hook never
# sees: no hook event at all fires for `!` input before the model replies. A
# probe on 2026-09-04 logged every documented event except Setup and the two
# Worktree events across two `!` turns, and only MessageDisplay and Stop fired,
# both after the reply. So nothing can stamp it mid-turn. The reply to such a turn inherits the last
# typed message's type under the style's rule, and this gate records that
# inheritance from .exchange-last-<sessionId> with status "inherited" rather
# than counting a miss the model had no way to avoid. Nothing reads the stamp
# mid-turn, so the gate is the only place the inheritance needs recording.
#
# Keyed by the payload's session_id, so two concurrent sessions neither satisfy
# nor consume each other's stamp. A shell that ran the script without
# CLAUDE_CODE_SESSION_ID falls back to the unkeyed .exchange-state.
#
# Gate: plugin hooks fire in every session whatever output style is active,
# so this hook does nothing unless the prompt hook (hooks/register.ts) has
# marked the session active (.active-<sessionId> in the data directory). That
# marker is the single place "Katharsis is active" is decided.
#
# Failsafe: every path exits 0. Stamps and telemetry live in the data
# directory, ~/.claude/katharsis-data; KATHARSIS_DATA overrides it for tests,
# so a stamp test cannot delete the real stamp out from under the live turn
# running it.

set -u
DATA="${KATHARSIS_DATA:-$HOME/.claude/katharsis-data}"
command -v python3 >/dev/null 2>&1 || exit 0

HOOKJSON="$(mktemp)" || exit 0
trap 'rm -f "$HOOKJSON"' EXIT
cat > "$HOOKJSON"

python3 - "$HOOKJSON" "$DATA" <<'PYEOF'
import json, os, sys, time

def ok():
    sys.exit(0)

try:
    hook = json.load(open(sys.argv[1], encoding="utf-8", errors="replace"))
except Exception:
    ok()

# A second Stop on the same turn, after stop-verifier.sh blocked the first one.
# The stamp was already spent by that first run, so going on would record the
# turn as a gate miss it never was. The verifier's repair is appended text with
# no classification of its own, so there is nothing here to count.
if hook.get("stop_hook_active"):
    ok()

d = sys.argv[2]
session = str(hook.get("session_id") or "")
if not os.path.exists(os.path.join(d, f".active-{session}" if session else ".active")):
    ok()  # Katharsis is not the active style in this session
paths = [os.path.join(d, f".exchange-state-{session}")] if session else []
paths.append(os.path.join(d, ".exchange-state"))
stamped = next((p for p in paths if os.path.exists(p)), None)
stamp_type = ""
if stamped:
    try:
        parts = open(stamped, encoding="utf-8").read().split("\t")
        stamp_type = parts[1].strip() if len(parts) > 1 else ""
    except Exception:
        pass

for p in paths:  # the stamp is spent either way
    try:
        os.remove(p)
    except Exception:
        pass

# Every other session's stamp is invisible to this gate, so a session that ends
# without a Stop hook firing leaves one behind forever. Reap the ones no turn
# can still be running against. Six hours is well past the longest real turn.
REAP_S = 6 * 3600
try:
    cutoff = time.time() - REAP_S
    for name in os.listdir(d):
        if not name.startswith((".exchange-state", ".exchange-last", ".active", ".attached")):
            continue
        stale = os.path.join(d, name)
        if os.path.getmtime(stale) < cutoff:
            os.remove(stale)
except Exception:
    pass

# A miss is recorded, never punished. Blocking here could only add a second
# reply after the first was already read, so the gate counts instead: one JSON
# line per miss under telemetry/, with no message text, so the file can be
# shared. Fields: when, which session and project, what kind of turn started it
# (typed, bash-input, task-notification, skill, compaction), how many tool
# calls the turn made, how long the reply was, and a status: "missed" for a
# turn the model should have classified, "carded" for a typed turn that made
# no tool call, which the style answers from its card without the script,
# "inherited" for a bash-mode turn, which also carries the type it
# inherited, and "truncated" for a turn that stamped but read only part of
# its guidance, with the type it stamped.
#
# The transcript records a `!` turn as two user lines, <bash-input> then
# <bash-stdout>/<bash-stderr>, and the walk backwards meets the output line
# first, so all three markers name the same kind.
def trigger_kind(text):
    t = text or ""
    for marker, kind in (("<bash-input>", "bash-input"), ("<bash-stdout>", "bash-input"),
                         ("<bash-stderr>", "bash-input"), ("<task-notification>", "task-notification"),
                         ("<command-name>", "skill"), ("Base directory for this skill", "skill"),
                         ("<local-command-stdout>", "local-command"),
                         ("This session is being continued from a previous conversation", "compaction-resume")):
        if marker in t:
            return kind
    return "typed"

trigger, tool_calls, results, read = "unknown", None, {}, None
try:
    path = hook.get("transcript_path") or ""
    with open(path, "rb") as f:
        f.seek(0, 2); size = f.tell(); start = max(0, size - 400_000); f.seek(start)
        lines = f.read().decode("utf-8", "replace").splitlines()
        if start:
            lines = lines[1:]  # the first line of a mid-file read is a torn one
    turn = []
    for line in reversed(lines):
        try:
            r = json.loads(line)
        except Exception:
            continue
        if r.get("type") not in ("user", "assistant"):
            continue
        c = r.get("message", {}).get("content")
        if r["type"] == "user":
            if isinstance(c, list) and c and all(x.get("type") == "tool_result" for x in c):
                for x in c:
                    body = x.get("content")
                    if isinstance(body, list):
                        body = " ".join(y.get("text", "") for y in body if isinstance(y, dict))
                    results[x.get("tool_use_id")] = str(body or "")
                continue
            text = " ".join(x.get("text", "") for x in c if x.get("type") == "text") if isinstance(c, list) else str(c)
            # The harness answers an empty reply by re-invoking the model with
            # this line as a user message. It is not the turn's trigger, so keep
            # walking to the message the user or the harness actually sent.
            if text.strip().startswith("[Your previous response had no visible output"):
                continue
            trigger = trigger_kind(text)
            break
        turn.append(r)
    uses = [x for r in reversed(turn) for x in (r.get("message", {}).get("content") or [])
            if isinstance(x, dict) and x.get("type") == "tool_use"]
    tool_calls = len(uses)
    # The turn's last run of the routing script, and, when it was a --full
    # read, whether its output reached the END line the script prints after
    # the guidance. A plain run prints one line the model may send to
    # /dev/null, so only a --full read can be cut short. A run is the script
    # in command position, so a grep that names the file is not one. Only the
    # output after the last PRIMARY header counts, so a cut second run in one
    # call is not rescued by a full first one. A run older than the 400 KB
    # read above leaves read unset, and the turn passes.
    import re
    run_re = re.compile(r"(?:^|[;&|(]\s*|\bbash\s+)(?:\w+=\S*\s+)*(?:\S*/)?katharsis-exchange-style\.sh\b", re.M)
    for x in reversed(uses):
        cmd = str((x.get("input") or {}).get("command", ""))
        if run_re.search(cmd):
            if re.search(r"katharsis-exchange-style\.sh\s+--full\b", cmd):
                out = results.get(x.get("id"), "")
                read = f"=== END: {stamp_type} ===" in out[out.rfind("=== PRIMARY: "):]
            break
except Exception:
    pass

def slug(path):
    import re
    return re.sub(r"[^A-Za-z0-9]+", "-", path or "").strip("-").lower() or "unknown"

def project_of(hook):
    # Same rule as ledger-stop.sh: the transcript's parent dir is the launch-project
    # slug and holds still when cwd moves (F25).
    parent = os.path.basename(os.path.dirname(hook.get("transcript_path") or ""))
    return slug(parent or hook.get("cwd") or "")

# A stamped turn passes unless its read of the guidance was cut short, which
# only the transcript shows: the script's output lacks its END line, because
# `| head` or the like dropped the tail. That turn is counted as "truncated",
# with the type it stamped, and never held, since reading the guidance again
# is not a repair a few appended lines can make.
if stamped and read is not False:
    ok()

rec = {
    "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "session_id": session,
    "project": project_of(hook),
    "trigger": trigger,
    "tool_calls": tool_calls,
    "reply_words": len((hook.get("last_assistant_message") or "").split()),
    "status": "missed",
}
if stamped:
    rec["status"] = "truncated"
    rec["type"] = stamp_type
elif trigger == "typed" and tool_calls == 0:
    rec["status"] = "carded"
elif trigger == "bash-input":
    # No hook could have stamped this turn, so the type is whatever the last
    # script run stamped (a carded turn stamps nothing); a session whose first turn is a `!` has nothing to
    # inherit and falls to the style's default for an untyped turn.
    rec["status"] = "inherited"
    rec["type"] = "status-and-resume"
    for p in ([os.path.join(d, f".exchange-last-{session}")] if session else []) + [os.path.join(d, ".exchange-last")]:
        try:
            parts = open(p, encoding="utf-8").read().split("\t")
            if len(parts) > 1 and parts[1].strip():
                rec["type"] = parts[1].strip()
                break
        except Exception:
            continue
try:
    os.makedirs(os.path.join(d, "telemetry"), exist_ok=True)
    with open(os.path.join(d, "telemetry", "gate-misses.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")
except Exception:
    pass
ok()
PYEOF
exit 0
