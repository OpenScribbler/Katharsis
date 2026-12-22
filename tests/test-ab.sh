#!/usr/bin/env bash
# Tests for ab.py, the A/B harness. Each case builds a run from a planted
# prompt set and two planted plugin roots, plants the replies a generator
# would write, and asserts the exact output and exit code of each step:
# init, status, blind (the shuffle), judge (verdicts), and report (the
# unblinding and the bar arithmetic).

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
AB="$DIR/ab.py"
PASS=0; FAIL=0
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

# Each helper makes one assertion. CTX is what a failed expect or refute prints.
CTX=""
pass() { PASS=$((PASS+1)); }
fail() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
# expect <name> <command...>: passes when the command succeeds
expect() { local name="$1"; shift; if "$@"; then pass; else fail "$name" "expected success of: $* :: $CTX"; fi; }
# refute <name> <command...>: passes when the command fails
refute() { local name="$1"; shift; if "$@"; then fail "$name" "expected failure of: $* :: $CTX"; else pass; fi; }
# same <name> <got> <want>: string equality
same() { if [ "$2" = "$3" ]; then pass; else fail "$1" "got <$2> want <$3>"; fi; }
starts() { [[ "$1" == "$2"* ]]; }
# exits <name> <rc>: the last exit code, printing the output on failure
exits() { CTX="rc=$RC out=$OUT"; same "$1 (exit code; out=$OUT)" "$RC" "$2"; }
# outcome <name> <rc> <out>: the last exit code and exact output
outcome() { exits "$1" "$2"; same "$1 (output)" "$OUT" "$3"; }
# outcome_last <name> <rc> <line>: the last exit code and last line of the output
outcome_last() { exits "$1" "$2"; same "$1 (last line)" "$(tail -1 <<<"$OUT")" "$3"; }
# outcome_starts <name> <rc> <prefix>: the last exit code and the start of the output
outcome_starts() { exits "$1" "$2"; expect "$1 (output)" starts "$OUT" "$3"; }

run() { OUT="$(python3 "$AB" "$@" 2>&1)"; RC=$?; CTX="rc=$RC out=$OUT"; }

# lbl <run> <side>: the label init drew for <side>
lbl() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["labels"][sys.argv[2]])' "$1/run.json" "$2"; }

# plant <run> <prompt>... : every reply written, its text naming its side so placement can be checked
plant() {
  local r="$1" p s; shift
  for p in "$@"; do for s in baseline changed; do
    printf 'Reply %s %s.\n' "$p" "$s" > "$r/replies/$p-$(lbl "$r" "$s").md"
  done; done
}

# side <dir> <marker>: a plugin root whose style and guidance carry <marker>
side() {
  mkdir -p "$1/output-styles" "$1/styles/models"
  printf -- '---\nname: Katharsis\n---\n\nStyle %s. Read `~/.claude/katharsis/styles/default.md`.\n' "$2" > "$1/output-styles/katharsis.md"
  printf 'Guidance %s.\n' "$2" > "$1/styles/default.md"
  printf 'Note %s.\n' "$2" > "$1/styles/models/opus.md"
  mkdir -p "$1/scripts"
  printf '#!/bin/sh\necho "Printed %s $*"\n' "$2" > "$1/scripts/katharsis-exchange-style.sh"
  chmod +x "$1/scripts/katharsis-exchange-style.sh"
}
# fresh <dir> [init args]: a run of the 3 prompts with every reply written
fresh() {
  python3 "$AB" init "$1" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3 "${@:2}" >/dev/null 2>&1
  plant "$1" alpha beta gamma
}

# picks <run> <w|l|t>...: the judge's answers that give the changed side a win, a loss, or a tie, pair by pair
picks() {
  local run="$1"; shift; local n=0
  for want in "$@"; do
    n=$((n+1))
    first="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pairs"][int(sys.argv[2])-1]["first"])' "$run/key.json" "$n")"
    case "$want$first" in
      wchanged|lbaseline) echo 1 ;;
      wbaseline|lchanged) echo 2 ;;
      t*) echo t ;;
    esac
  done
}

setup_fixtures() {
  side "$T/base" BASE
  side "$T/chg" CHANGED

  cat > "$T/prompts.json" <<'EOF'
[
 {"id": "alpha", "message": "How does the stop hook decide to hold?"},
 {"id": "beta", "message": "I didn't read that, walk me through it", "context": "Earlier reply: the hold fires once."},
 {"id": "gamma", "message": "Rename the flag."}
]
EOF
}

# --- init ---
test_init_run() {
  R_DIR="$T/run1"
  run init "$R_DIR" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3
  outcome "init output" 0 "run $R_DIR: 3 prompts, 6 briefs, bar 2 of 3"
  LB="$(lbl "$R_DIR" baseline)"; LC="$(lbl "$R_DIR" changed)"
  same "init labels the two sides a and b (baseline=$LB changed=$LC)" "$(printf '%s\n' "$LB" "$LC" | sort | tr -d '\n')" ab
}

test_init_layout() {
  CTX="$(grep -rlE 'baseline|changed' "$R_DIR/briefs")"
  refute "no brief names a side" grep -rqE 'baseline|changed' "$R_DIR/briefs"
  refute "no snapshot path names a side" test -e "$R_DIR/sides/changed"

  CTX="$(ls "$R_DIR/briefs" 2>&1)"
  expect "init writes the baseline brief for alpha" test -f "$R_DIR/briefs/alpha-$LB.md"
  expect "init writes the changed brief for gamma" test -f "$R_DIR/briefs/gamma-$LC.md"
  expect "init writes one brief per prompt per side" test "$(ls "$R_DIR/briefs" | wc -l)" -eq 6
}

test_brief_paths() {
  B="$(cat "$R_DIR/briefs/beta-$LC.md" 2>/dev/null)"; CTX="$B"
  expect "brief carries its side's style" grep -q 'Style CHANGED' <<<"$B"
  refute "brief omits the other side's style" grep -q 'Style BASE' <<<"$B"
  expect "brief points at its snapshot's guidance" grep -qF "$R_DIR/sides/$LC/styles/default.md" <<<"$B"
  # The literal ~/.claude/katharsis/ is the installed-plugin path the brief must not keep.
  # shellcheck disable=SC2088
  refute "brief drops the installed-plugin path" grep -qF '~/.claude/katharsis/' <<<"$B"
  expect "brief names its reply path" grep -qF "$R_DIR/replies/beta-$LC.md" <<<"$B"
  expect "brief sends the plain script run to its snapshot's printed output" grep -qF "$R_DIR/sides/$LC/script/<type>.txt" <<<"$B"
  expect "brief sends the --full script run to its snapshot's printed output" grep -qF "$R_DIR/sides/$LC/script/<type>--full.txt" <<<"$B"
}

test_brief_prompt() {
  CTX="$B"
  expect "brief carries the prompt" grep -qF 'I didn'"'"'t read that, walk me through it' <<<"$B"
  expect "brief carries the context" grep -qF 'Earlier reply: the hold fires once.' <<<"$B"
  refute "brief strips the style frontmatter" grep -q 'name: Katharsis' <<<"$B"

  CTX="$(cat "$R_DIR/briefs/alpha-$LB.md")"
  refute "brief without context has no conversation block" grep -q '<conversation>' "$R_DIR/briefs/alpha-$LB.md"
}

test_init_snapshots() {
  same "init records what the changed side's own script prints" \
    "$(cat "$R_DIR/sides/$LC/script/default.txt" 2>/dev/null)" "Printed CHANGED default"
  same "init records what the baseline side's own script prints with --full" \
    "$(cat "$R_DIR/sides/$LB/script/default--full.txt" 2>/dev/null)" "Printed BASE --full default"
  same "init snapshots the baseline side's model notes" \
    "$(cat "$R_DIR/sides/$LB/styles/models/opus.md" 2>/dev/null)" "Note BASE."
  same "init snapshots the changed side's guidance" \
    "$(cat "$R_DIR/sides/$LC/styles/default.md" 2>/dev/null)" "Guidance CHANGED."

  CTX="$(cat "$R_DIR/generate.md" 2>&1)"
  expect "init writes the generator prompt" grep -qF "$R_DIR/briefs" "$R_DIR/generate.md"
  expect "generator prompt names the default model" grep -q 'with model opus,' "$R_DIR/generate.md"
}

test_init_bad_args() {
  run init "$R_DIR" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3
  outcome "init refuses an existing run" 2 "ab.py: $R_DIR already exists"

  run init "$T/run-fullid" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3 --model claude-opus-5-5
  exits "init refuses a model the Agent tool cannot take" 2
  refute "a refused model writes no run" test -e "$T/run-fullid"
}

test_init_bad_bar() {
  run init "$T/run-badbar" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/30
  outcome "init refuses a bar whose pair count differs from the prompt set" 2 "ab.py: the bar is out of 30 pairs, but the prompt set has 3 prompts"
  refute "a refused bar writes no run" test -e "$T/run-badbar"

  run init "$T/run-badbar2" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 4/3
  outcome "init refuses a bar above its pair count" 2 "ab.py: --bar takes WINS/PAIRS with 1 <= WINS <= PAIRS, got 4/3"
}

test_init_bad_prompts() {
  printf '[{"id": "a", "message": "x"}, {"id": "a", "message": "y"}]' > "$T/dup.json"
  run init "$T/run-dup" --prompts "$T/dup.json" --baseline "$T/base" --changed "$T/chg" --bar 1/2
  outcome "init refuses a repeated prompt id" 2 "ab.py: prompt 2: id 'a' is repeated"

  printf '[{"id": "Bad id", "message": "x"}]' > "$T/badid.json"
  run init "$T/run-badid" --prompts "$T/badid.json" --baseline "$T/base" --changed "$T/chg" --bar 1/1
  outcome "init refuses an id that cannot name a file" 2 "ab.py: prompt 1: id must match [a-z0-9-]+, got 'Bad id'"
}

test_init_bad_roots() {
  run init "$T/run-noside" --prompts "$T/prompts.json" --baseline "$T/nope" --changed "$T/chg" --bar 2/3
  outcome "init refuses a side that is not a plugin root" 2 "ab.py: $T/nope has no output-styles/katharsis.md"

  mkdir -p "$T/nostyles/output-styles"; cp "$T/base/output-styles/katharsis.md" "$T/nostyles/output-styles/"
  run init "$T/run-nostyles" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/nostyles" --bar 2/3
  outcome "init refuses a side with no guidance files" 2 "ab.py: $T/nostyles has no styles/"
  refute "a side with no guidance files writes nothing" test -e "$T/run-nostyles"
}

test_init_no_script() {
  mkdir -p "$T/noscript"; cp -r "$T/base/output-styles" "$T/base/styles" "$T/noscript/"
  run init "$T/run-noscript" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/noscript" --bar 2/3
  outcome "init refuses a side with no routing script" 2 "ab.py: $T/noscript has no executable scripts/katharsis-exchange-style.sh"
  refute "a side with no routing script writes nothing" test -e "$T/run-noscript"
}

test_init_unreadable() {
  printf '{"id": "a", "message": "x"}' > "$T/obj.json"
  run init "$T/run-obj" --prompts "$T/obj.json" --baseline "$T/base" --changed "$T/chg" --bar 1/1
  outcome "init refuses a prompt set that is not a list" 2 "ab.py: the prompt set must be a JSON list of prompts"

  printf '[{"id": "a", "message": "x"},' > "$T/broken.json"
  run init "$T/run-broken" --prompts "$T/broken.json" --baseline "$T/base" --changed "$T/chg" --bar 1/1
  outcome_starts "init refuses a prompt set that is not JSON" 2 "ab.py: cannot read the prompt set: "
  refute "a broken prompt set writes no run" test -e "$T/run-broken"

  printf '[{"id": "a", "message": "x", "context": ["y"]}]' > "$T/ctx.json"
  run init "$T/run-ctx" --prompts "$T/ctx.json" --baseline "$T/base" --changed "$T/chg" --bar 1/1
  outcome "init refuses a context that is not a string" 2 "ab.py: prompt 1: context must be a string"
}

test_init_unwritable() {
  touch "$T/afile"
  run init "$T/afile/run" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3
  outcome_starts "init reports a run path it cannot create as a usage error" 2 "ab.py: cannot write $T/afile/run: "

  side "$T/dangle" DANGLE; ln -s "$T/nowhere" "$T/dangle/styles/broken.md"
  mkdir -p "$T/initfail"
  run init "$T/initfail/run" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/dangle" --bar 2/3
  outcome_starts "init that fails mid-copy is a usage error" 2 "ab.py: cannot write $T/initfail/run: "
  same "init that fails mid-copy leaves nothing behind" "$(ls -A "$T/initfail")" ""
}

# --- status ---
test_status() {
  run status "$R_DIR"
  outcome "status lists every missing reply" 1 "0 of 6 replies written; missing: alpha-a alpha-b beta-a beta-b gamma-a gamma-b"

  plant "$R_DIR" alpha beta gamma
  : > "$R_DIR/replies/gamma-$LC.md"
  run status "$R_DIR"
  outcome "status counts an empty reply as missing" 1 "5 of 6 replies written; missing: gamma-$LC"

  printf 'Reply gamma changed.\n' > "$R_DIR/replies/gamma-$LC.md"
  run status "$R_DIR"
  outcome "status passes a complete run" 0 "6 of 6 replies written"
}

# --- blind ---
test_blind() {
  R_MISS="$T/run-miss"; fresh "$R_MISS"; M="beta-$(lbl "$R_MISS" baseline)"; rm "$R_MISS/replies/$M.md"
  run blind "$R_MISS"
  outcome "blind refuses a run with a reply missing" 1 "2 of 3 pairs complete; write the missing replies first: $M"
  refute "a refused blind writes no key" test -e "$R_MISS/key.json"

  run blind "$R_DIR" --seed 7
  outcome "blind output" 0 "blinded 3 pairs into $R_DIR/judge"
}

# Every judge file holds one prompt's message and that prompt's two replies, in the
# order the key records, and names neither side.
check_judge_file() { # <pair number>
  local n="$1" pid first second msg heading=""
  read -r pid first < <(python3 -c 'import json,sys; k=json.load(open(sys.argv[1]))["pairs"][int(sys.argv[2])-1]; print(k["prompt"], k["first"])' "$R_DIR/key.json" "$n")
  second=changed; [ "$first" = changed ] && second=baseline
  msg="$(python3 -c 'import json,sys; print([p for p in json.load(open(sys.argv[1])) if p["id"]==sys.argv[2]][0]["message"])' "$T/prompts.json" "$pid")"
  [ "$pid" = beta ] && heading=$'## Conversation so far\n\nEarlier reply: the hold fires once.\n\n'
  # The planted replies name their side so the test can check placement; real ones do not.
  same "judge file $n matches the key" "$(cat "$R_DIR/judge/0$n.md")" \
    "$(printf '# Pair %s of 3\n\n%s## Message\n\n%s\n\n===== Reply 1 =====\n\nReply %s %s.\n\n===== Reply 2 =====\n\nReply %s %s.' "$n" "$heading" "$msg" "$pid" "$first" "$pid" "$second")"
}

test_judge_files() {
  local n
  for n in 1 2 3; do check_judge_file "$n"; done
  same "judge files cover every prompt once" \
    "$(python3 -c 'import json,sys; print(sorted(p["prompt"] for p in json.load(open(sys.argv[1]))["pairs"]))' "$R_DIR/key.json")" \
    "['alpha', 'beta', 'gamma']"
}

test_blind_names() {
  R_SA="$T/run-seedA"; fresh "$R_SA"
  for p in alpha beta gamma; do printf 'Reply text %s.\n' "$p" > "$R_SA/replies/$p-$(lbl "$R_SA" baseline).md"; printf 'Other text %s.\n' "$p" > "$R_SA/replies/$p-$(lbl "$R_SA" changed).md"; done
  python3 "$AB" blind "$R_SA" --seed 7 >/dev/null
  CTX="$(grep -rliE 'baseline|changed' "$R_SA/judge")"
  refute "judge files never name a side" grep -rqiE 'baseline|changed' "$R_SA/judge"
  refute "the key sits outside the judge files" test -e "$R_SA/judge/key.json"
  same "the same seed gives the same order and sides" "$(cat "$R_SA/key.json")" "$(cat "$R_DIR/key.json")"
}

# seed_order <seed>: the pair order and first sides a fresh run draws under <seed>
seed_order() {
  local d="$T/seed-$1"
  fresh "$d"; python3 "$AB" blind "$d" --seed "$1" >/dev/null
  python3 -c 'import json,sys; k=json.load(open(sys.argv[1])); print(" ".join(p["prompt"] for p in k["pairs"]), "|", " ".join(p["first"] for p in k["pairs"]))' "$d/key.json"
}

# Across 40 seeds the shuffle moves both the pair order and the sides.
test_blind_seeds() {
  ORDERS="$(for s in $(seq 1 40); do seed_order "$s"; done)"
  same "40 seeds reach all 6 pair orders ($ORDERS)" "$(cut -d'|' -f1 <<<"$ORDERS" | sort -u | wc -l)" 6
  same "40 seeds reach all 8 side patterns ($ORDERS)" "$(cut -d'|' -f2 <<<"$ORDERS" | sort -u | wc -l)" 8
}

test_blind_cut_short() {
  run blind "$R_DIR" --seed 8
  outcome "blind refuses a second shuffle" 1 "$R_DIR is already blinded; the order stays as first drawn"

  # A blind cut short leaves judge/ without the key: judge refuses it, and blind starts over.
  R_CUT="$T/run-cut"; fresh "$R_CUT"; python3 "$AB" blind "$R_CUT" --seed 2 >/dev/null; rm "$R_CUT/key.json" "$R_CUT/judge/02.md"
  run judge "$R_CUT"
  outcome "judge refuses a blind cut short" 2 "ab.py: $R_CUT is not blinded yet; run ab.py blind first"
  run blind "$R_CUT" --seed 2
  exits "blind redoes a blind cut short" 0
  expect "a redone blind writes the missing pair" test -f "$R_CUT/judge/02.md"
  expect "a redone blind writes the key" test -f "$R_CUT/key.json"
}

test_damaged_blind() {
  rm "$R_CUT/judge/03.md"
  OUT="$(printf '1\n1\n' | python3 "$AB" judge "$R_CUT" 2>&1)"; RC=$?
  exits "judge refuses a pair file gone missing" 2
  expect "judge names the missing pair file" grep -qxF "ab.py: $R_CUT/judge has no 03.md; the blind output is incomplete" <<<"$OUT"

  printf '{"seed": 1, "pa' > "$R_CUT/key.json"
  run report "$R_CUT"
  outcome_starts "report refuses a key that is not JSON" 2 "ab.py: $R_CUT/key.json is not valid JSON: "
}

# --- judge and report ---
test_unblinded_run() {
  R_F="$T/run-fresh"; fresh "$R_F"
  run judge "$R_F"
  outcome "judge refuses an unblinded run" 2 "ab.py: $R_F is not blinded yet; run ab.py blind first"

  run report "$R_F"
  outcome "report refuses an unblinded run" 2 "ab.py: $R_F is not blinded yet; run ab.py blind first"
}

test_judge_pass() {
  R_P="$T/run-pass"; fresh "$R_P"; python3 "$AB" blind "$R_P" --seed 3 >/dev/null
  printf 'my notes\n' > "$R_P/judge/notes.md"; printf 'stray\n' > "$R_P/judge/1.md"; printf 'stray\n' > "$R_P/judge/2026.md"
  OUT="$( { echo x; picks "$R_P" w l w; } | python3 "$AB" judge "$R_P" 2>&1)"; RC=$?
  exits "judge completes a run" 0
  same "judge re-asks on a bad answer" "$(grep -c '^Answer 1, 2, or t\.$' <<<"$OUT")" 1
  same "judge repeats the re-asked pair's prompt" "$(grep -c '^Pair 1 of 3\. Better reply' <<<"$OUT")" 2
  expect "judge shows each pair" grep -qF '===== Reply 2 =====' <<<"$OUT"
  same "judge counts the pairs" "$(tail -1 <<<"$OUT")" "3 of 3 pairs judged"
  refute "judge skips stray files" grep -q '^stray$' <<<"$OUT"
}

test_pass_report() {
  CTX="$(cat "$R_P/verdicts.jsonl")"
  same "verdicts are one line per pair" "$(cat "$R_P/verdicts.jsonl" | wc -l)" 3
  refute "verdicts record the judge's pick, not the side" grep -qiE 'baseline|changed' "$R_P/verdicts.jsonl"

  run report "$R_P"
  outcome "report unblinds a pass at the bar" 0 "$(printf '3 of 3 pairs judged\nchanged side: wins 2, losses 1, ties 0\nbar: 2 wins of 3\nresult: pass')"
}

# judged_run <dir> <picks...> -- [init args]: a fresh run judged with the picks.
judged_run() {
  local dir="$1"; shift; local ps=()
  while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do ps+=("$1"); shift; done
  [ "$#" -gt 0 ] && shift
  fresh "$dir" "$@"; python3 "$AB" blind "$dir" --seed 3 >/dev/null
  picks "$dir" "${ps[@]}" | python3 "$AB" judge "$dir" >/dev/null 2>&1
}

test_report_max_losses() {
  judged_run "$T/ml1" w l w -- --max-losses 1
  run report "$T/ml1"
  outcome "a run registered with --max-losses passes at the loss ceiling" 0 "$(printf '3 of 3 pairs judged\nchanged side: wins 2, losses 1, ties 0\nbar: at most 1 losses of 3\nresult: pass')"
  judged_run "$T/ml0" w l w -- --max-losses 0
  run report "$T/ml0"
  outcome "one loss past the registered ceiling fails, whatever the wins" 1 "$(printf '3 of 3 pairs judged\nchanged side: wins 2, losses 1, ties 0\nbar: at most 0 losses of 3\nresult: inconclusive')"
  judged_run "$T/ties" t t t
  run report "$T/ties"
  outcome "all ties miss the wins bar" 1 "$(printf '3 of 3 pairs judged\nchanged side: wins 0, losses 0, ties 3\nbar: 2 wins of 3\nresult: inconclusive')"
  judged_run "$T/ties0" t t t -- --max-losses 0
  run report "$T/ties0"
  outcome "a loss ceiling replaces the wins bar, so all ties pass" 0 "$(printf '3 of 3 pairs judged\nchanged side: wins 0, losses 0, ties 3\nbar: at most 0 losses of 3\nresult: pass')"
  same "the ceiling is stored with the run" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["bar"]["max_losses"])' "$T/ties0/run.json")" 0
  run init "$T/ml-neg" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3 --max-losses -1
  outcome "init refuses a negative --max-losses" 2 "ab.py: --max-losses takes a count from 0 to 3, got -1"
  run init "$T/ml-big" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3 --max-losses 4
  outcome "init refuses a ceiling above the pair count" 2 "ab.py: --max-losses takes a count from 0 to 3, got 4"
}

test_report_partial() {
  R_I="$T/run-incon"; fresh "$R_I"; python3 "$AB" blind "$R_I" --seed 4 >/dev/null
  picks "$R_I" w t t | python3 "$AB" judge "$R_I" >/dev/null 2>&1
  run report "$R_I"
  outcome "report calls ties below the bar inconclusive" 1 "$(printf '3 of 3 pairs judged\nchanged side: wins 1, losses 0, ties 2\nbar: 2 wins of 3\nresult: inconclusive')"

  R_H="$T/run-half"; fresh "$R_H"; python3 "$AB" blind "$R_H" --seed 5 >/dev/null
  OUT="$(picks "$R_H" w | python3 "$AB" judge "$R_H" 2>&1)"; RC=$?
  outcome_last "judge stops at end of input and says how far it got" 1 "1 of 3 pairs judged"

  run report "$R_H"
  outcome "report on a partly judged run is inconclusive and shows no counts" 1 "$(printf '1 of 3 pairs judged\nresult: inconclusive')"
}

test_report_early() {
  R_E="$T/run-early"; fresh "$R_E"; python3 "$AB" blind "$R_E" --seed 6 >/dev/null
  picks "$R_E" w w | python3 "$AB" judge "$R_E" >/dev/null 2>&1
  run report "$R_E"
  outcome "report holds a pass until every pair is judged" 1 "$(printf '2 of 3 pairs judged\nresult: inconclusive')"
}

# A second judge on the same run repeats pair 1; it counts once and pair 3 stays owed.
test_verdict_lines() {
  head -1 "$R_E/verdicts.jsonl" >> "$R_E/verdicts.jsonl"
  run report "$R_E"
  outcome "a repeated verdict counts once" 1 "$(printf '2 of 3 pairs judged\nresult: inconclusive')"

  # A judge killed mid-write leaves a cut line; the next judge records pair 3 on its own line.
  printf '{"pair": 3' >> "$R_E/verdicts.jsonl"
  OUT="$(picks "$R_E" w w l | tail -1 | python3 "$AB" judge "$R_E" 2>&1)"; RC=$?
  outcome_last "judge resumes past a cut verdict line" 0 "3 of 3 pairs judged"
  run report "$R_E"
  outcome "report after a cut line counts each pair once" 0 "$(printf '3 of 3 pairs judged\nchanged side: wins 2, losses 1, ties 0\nbar: 2 wins of 3\nresult: pass')"
}

# Verdicts for pairs the run lacks, or with a pick judge never writes, count for nothing.
test_foreign_verdicts() {
  R_V="$T/run-foreign"; fresh "$R_V"; python3 "$AB" blind "$R_V" --seed 6 >/dev/null
  printf '{"pair": 99, "pick": "1"}\n{"pair": 1, "pick": "x"}\n[]\n{"pair": 2, "pick": "1"}\n{"pair": 3, "pick": "2"}\n' > "$R_V/verdicts.jsonl"
  OUT="$(python3 "$AB" judge "$R_V" </dev/null 2>&1)"; RC=$?
  outcome_last "judge counts only valid verdicts for the run's own pairs" 1 "2 of 3 pairs judged"
  run report "$R_V"
  outcome "report counts only valid verdicts for the run's own pairs" 1 "$(printf '2 of 3 pairs judged\nresult: inconclusive')"
}

# Resuming judges only what is left: pair 1 is not asked again.
test_judge_resume() {
  OUT="$(picks "$R_H" w w w | tail -2 | python3 "$AB" judge "$R_H" 2>&1)"; RC=$?; CTX="rc=$RC out=$OUT"
  refute "judge does not ask a recorded pair again" grep -qF 'Pair 1 of 3' <<<"$OUT"
  exits "judge resumes after the last recorded verdict" 0
  run report "$R_H"
  exits "report after a resumed judging passes" 0
  same "report after a resumed judging counts every pair" "$(sed -n 2p <<<"$OUT")" "changed side: wins 3, losses 0, ties 0"
}

# A reply that cites its snapshot reaches the judge with the label replaced.
test_judge_cite() {
  R_CITE="$T/run-cite"; fresh "$R_CITE"
  printf 'See %s/sides/a/styles/default.md and %s/sides/b/styles/x.md.\n' "$R_CITE" "$R_CITE" > "$R_CITE/replies/alpha-a.md"
  python3 "$AB" blind "$R_CITE" --seed 1 >/dev/null
  CTX="$(grep -rh 'See' "$R_CITE/judge")"
  expect "judge files replace a cited snapshot path's label" grep -rqF 'See <side>/styles/default.md and <side>/styles/x.md.' "$R_CITE/judge"
  refute "judge files keep no cited label" grep -rqE 'sides/[ab]' "$R_CITE/judge"
}

test_bad_run_paths() {
  run status "$T/afile/run"
  outcome_starts "status reports a run path under a file as a usage error" 2 "ab.py: $T/afile/run: cannot use this run: "

  R_U="$T/run-utf"; fresh "$R_U"; printf '\xff\xfe\n' > "$R_U/replies/alpha-a.md"
  run status "$R_U"
  outcome_starts "status reports a reply that is not UTF-8 as a usage error" 2 "ab.py: $R_U: cannot use this run: "
}

# generate.md's status command works from a run path with a space in it.
test_quoting() {
  mkdir -p "$T/with space"; R_SP="$T/with space/run"
  python3 "$AB" init "$R_SP" --prompts "$T/prompts.json" --baseline "$T/base" --changed "$T/chg" --bar 2/3 >/dev/null
  CMD="$(grep -o 'run `[^`]*`' "$R_SP/generate.md" | sed 's/^run `//; s/`$//')"
  OUT="$(bash -c "$CMD" 2>&1)"; RC=$?
  outcome_starts "generate.md quotes the paths in its status command (cmd=$CMD)" 1 "0 of 6 replies written; missing: "
}

# At 101 pairs, file names sort 100 before 11; each verdict still lands on its own pair.
test_many_pairs() {
  python3 -c 'import json; print(json.dumps([{"id": f"p{i}", "message": f"m{i}"} for i in range(101)]))' > "$T/big.json"
  R_BIG="$T/run-big"
  python3 "$AB" init "$R_BIG" --prompts "$T/big.json" --baseline "$T/base" --changed "$T/chg" --bar 101/101 >/dev/null
  for i in $(seq 0 100); do printf 'r\n' > "$R_BIG/replies/p$i-a.md"; printf 'r\n' > "$R_BIG/replies/p$i-b.md"; done
  python3 "$AB" blind "$R_BIG" --seed 9 >/dev/null
  mapfile -t WINS < <(yes w | head -101)
  OUT="$(picks "$R_BIG" "${WINS[@]}" | python3 "$AB" judge "$R_BIG" 2>&1)"
  run report "$R_BIG"
  exits "verdicts past 99 pairs reach a pass" 0
  same "verdicts land on their own pair past 99 pairs" "$(sed -n 2p <<<"$OUT")" "changed side: wins 101, losses 0, ties 0"
}

setup_fixtures
test_init_run
test_init_layout
test_brief_paths
test_brief_prompt
test_init_snapshots
test_init_bad_args
test_init_bad_bar
test_init_bad_prompts
test_init_bad_roots
test_init_no_script
test_init_unreadable
test_init_unwritable
test_status
test_blind
test_judge_files
test_blind_names
test_blind_seeds
test_blind_cut_short
test_damaged_blind
test_unblinded_run
test_judge_pass
test_pass_report
test_report_max_losses
test_report_partial
test_report_early
test_verdict_lines
test_foreign_verdicts
test_judge_resume
test_judge_cite
test_bad_run_paths
test_quoting
test_many_pairs

echo "test-ab: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
