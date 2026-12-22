#!/usr/bin/env bash
# Tests for katharsis-exchange-style.sh: a valid type stamps the state and
# prints one line, --full prints the file without its Cues, a second type is
# stamped and never printed, and every bad-input path exits 2 with the valid
# set on stderr.

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$DIR/.." && pwd)"
SCRIPT="$ROOT/scripts/katharsis-exchange-style.sh"
PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); }
bad()  { echo "FAIL $1"; FAIL=$((FAIL+1)); }
# expect <name> <command...>: passes when the command succeeds
expect() { local name="$1"; shift; if "$@"; then ok; else bad "$name"; fi; }
# refute <name> <command...>: passes when the command fails
refute() { local name="$1"; shift; if "$@"; then bad "$name"; else ok; fi; }
# has <text> <needle>: the text holds the needle
has() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }
lacks() { ! has "$1" "$2"; }
# same <name> <got> <want>: passes when the two strings are equal
same() { if [ "$2" = "$3" ]; then ok; else bad "$1: got <$2> want <$3>"; fi; }
last_line_is() { [ "$(printf '%s\n' "$1" | tail -1)" = "$2" ]; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/styles"

cat > "$T/styles/work-request.md" <<'EOF'
# Work request
Intro line.
## Cues
cue text
## Ceiling
400 words
## Shape
shape text
## Ambiguities
ambiguity text
## Verification
verification text
## Examples
example text
EOF
cat > "$T/styles/diagnosis.md" <<'EOF'
# Diagnosis
## Cues
diag cues
## Shape
diag shape
## Verification
diag verification
EOF
cp "$T/styles/work-request.md" "$T/styles/default.md"
: > "$T/styles/README.md"
: > "$T/styles/katharsis-style-template.md"

run() { KATHARSIS_DIR="$T" KATHARSIS_DATA="$T" "$SCRIPT" "$@" 2>"$T/err"; }

PLAIN_LINE='=== PRIMARY: work-request — stamped; the style'"'"'s card for this type shapes the reply ==='
FULL_HEAD='=== PRIMARY: work-request — governs the opening line, the exclusion list, and the ceiling ==='

# A plain run stamps and prints exactly its one line and the END line.
test_plain() {
  local out rc
  out="$(run work-request)"; rc=$?
  expect "plain rc=$rc" [ "$rc" -eq 0 ]
  expect "plain output: $out" [ "$out" = "$(printf '%s\n\n=== END: work-request ===' "$PLAIN_LINE")" ]
  expect "state not stamped" grep -qs "work-request" "$T/.exchange-state"
}

# --full prints every section but Cues, then the END line.
test_full() {
  local out want
  out="$(run --full work-request)"
  for want in "Intro line." "400 words" "shape text" "ambiguity text" "verification text" "example text"; do
    expect "full missing '$want'" has "$out" "$want"
  done
  expect "full printed Cues" lacks "$out" "cue text"
  expect "full lacks its END line" last_line_is "$out" "=== END: work-request ==="
}

# Two types: both stamped, neither printed past the primary's line.
test_two_types() {
  local out
  out="$(run work-request diagnosis)"
  expect "secondary printed" lacks "$out" "diag shape"
  expect "secondary not stamped" grep -qs "work-request	diagnosis" "$T/.exchange-state"
  out="$(run --full work-request diagnosis)"
  expect "--full printed the secondary" lacks "$out" "diag shape"
}

# Bad input exits 2 and lists the valid types, which exclude the contract and
# the skeleton.
test_bad_input() {
  local args rc
  for args in "" "--full" "nonsense" "work-request nonsense" "work-request work-request" "a b c" "work.request"; do
    # shellcheck disable=SC2086
    run $args >/dev/null; rc=$?
    expect "bad input '$args' rc=$rc want=2" [ "$rc" -eq 2 ]
    expect "bad input '$args' no type list" grep -q "Valid types" "$T/err"
  done
  refute "type list includes README" grep -qx "  README" "$T/err"
  refute "type list includes the template" grep -qx "  katharsis-style-template" "$T/err"
  expect "type list missing default" grep -qx "  default" "$T/err"
}

# A --full read of a guidance file awk cannot open exits 1 with no END line,
# so the Stop gate counts it as cut short, not read.
test_unreadable_full() {
  local out rc
  ln -s "$T/missing.md" "$T/styles/ghost.md"
  out="$(run --full ghost)"; rc=$?
  expect "an unreadable --full read exits 1, got $rc" [ "$rc" -eq 1 ]
  expect "an unreadable --full read prints no END line" lacks "$out" "=== END: ghost ==="
  rm -f "$T/styles/ghost.md"
}

# A --full read cut by `| head` lacks the END line, and the stamp is written
# either way, which is why the stamp cannot carry the completion field. The
# script's own exit under head is a race, so the case asserts the output and
# the stamp rather than an exit code.
test_cut_read() {
  local out
  rm -f "$T/.exchange-state"
  out="$(run --full work-request | head -3)"
  expect "a read cut by head lacks the END line: $out" [ "$out" = "$(printf '%s\n\n# Work request' "$FULL_HEAD")" ]
  expect "a read cut by head still stamps" [ "$(cut -f2 "$T/.exchange-state" 2>/dev/null)" = "work-request" ]
}

# Stamps land in the data directory, which the script creates; a missing styles
# directory fails; with no KATHARSIS_DIR and no ~/.claude/katharsis link the
# script finds the styles beside its own directory.
test_directories() {
  local out rc
  KATHARSIS_DIR="$T/absent" KATHARSIS_DATA="$T" "$SCRIPT" work-request >/dev/null 2>&1; rc=$?
  expect "absent styles dir rc=$rc" [ "$rc" -eq 2 ]
  rm -rf "$T/data"
  KATHARSIS_DIR="$T" KATHARSIS_DATA="$T/data" CLAUDE_CODE_SESSION_ID=s1 "$SCRIPT" work-request >/dev/null 2>&1
  expect "stamp not in KATHARSIS_DATA" grep -qs "work-request" "$T/data/.exchange-state-s1"
  expect "last-type copy not in KATHARSIS_DATA" grep -qs "work-request" "$T/data/.exchange-last-s1"
  mkdir -p "$T/home"
  out="$(HOME="$T/home" KATHARSIS_DATA="$T/data" "$SCRIPT" default 2>&1)"; rc=$?
  expect "fallback to the script's own root rc=$rc: $out" [ "$rc" -eq 0 ]
  expect "fallback did not stamp default" has "$out" "PRIMARY: default"
}

# The two shipped styles are one body under different frontmatter, so the body
# is edited once and the keep-coding-instructions variant cannot drift.
body() { awk 'f>=2{print} /^---$/{f++}' "$1"; }
test_style_bodies() {
  local os="$ROOT/output-styles"
  expect "katharsis.md and katharsis-coding.md differ below the frontmatter" diff -q <(body "$os/katharsis.md") <(body "$os/katharsis-coding.md")
  expect "coding variant lacks keep-coding-instructions: true" grep -q '^keep-coding-instructions: true$' "$os/katharsis-coding.md"
  refute "plain style sets keep-coding-instructions" grep -q '^keep-coding-instructions' "$os/katharsis.md"
  expect "plain style is not named Katharsis" grep -q '^name: Katharsis$' "$os/katharsis.md"
  expect "coding style is not named Katharsis coding" grep -q '^name: Katharsis coding$' "$os/katharsis-coding.md"
}

# Drift between the shipped routing table and the shipped styles directory. The
# table's Type column is the script's argument, so a row without a file routes
# nowhere and a file without a row is unreachable from classification. Every
# shipped type resolves through the real script, stamping into the sandbox.
shipped_types() {
  find "$ROOT/styles" -maxdepth 1 -name '*.md' | sed 's#.*/##; s#\.md$##' |
    grep -vx -e README -e katharsis-style-template | sort -u
}
# Every shipped type, through the real script and guidance files: a plain run
# prints its exact line and stamps the type, and --full prints the file
# without its Cues section, then END.
test_every_type() {
  local t out want
  for t in $(shipped_types); do
    out="$(KATHARSIS_DIR="$ROOT" KATHARSIS_DATA="$T/every" CLAUDE_CODE_SESSION_ID=every "$SCRIPT" "$t")"
    want="$(printf '=== PRIMARY: %s — stamped; the style'"'"'s card for this type shapes the reply ===\n\n=== END: %s ===' "$t" "$t")"
    same "plain $t" "$out" "$want"
    same "plain $t stamp" "$(cut -f2 "$T/every/.exchange-state-every")" "$t"
    out="$(KATHARSIS_DIR="$ROOT" KATHARSIS_DATA="$T/every" CLAUDE_CODE_SESSION_ID=every "$SCRIPT" --full "$t")"
    want="$(printf '=== PRIMARY: %s — governs the opening line, the exclusion list, and the ceiling ===\n\n' "$t"
      awk '/^## / { cues = ($0 == "## Cues") } !cues' "$ROOT/styles/$t.md"
      printf '\n=== END: %s ===' "$t")"
    same "full $t" "$out" "$want"
  done
}

test_table_drift() {
  local rows files t drift=""
  rows="$(sed -n 's/^| `\([a-z-]*\)` |.*/\1/p' "$ROOT/output-styles/katharsis.md" | sort -u)"
  files="$(shipped_types)"
  expect "no Type values parsed from the routing table" [ -n "$rows" ]
  expect "table rows with no style file" [ -z "$(comm -23 <(printf '%s\n' "$rows") <(printf '%s\n' "$files"))" ]
  expect "style files with no table row" [ -z "$(comm -13 <(printf '%s\n' "$rows") <(printf '%s\n' "$files"))" ]
  for t in $files; do
    KATHARSIS_DIR="$ROOT" KATHARSIS_DATA="$T" "$SCRIPT" "$t" >/dev/null 2>&1 || drift="$drift $t"
  done
  expect "types that failed to resolve:$drift" [ -z "$drift" ]
}

# The style's content: one body under 10,000 characters that carries a Types
# row with a ceiling and a card with an opening and exclusions for every type,
# every code of the README's table, the call and question cores, and the
# classify, stamp, and verify steps; no section the hook attaches; and the
# README still holding the shared rules in full.
section_of() { awk -v h="$2" '$0 == h {f=1; next} f && /^## / {exit} f' "$1"; }
test_style_content() {
  local style="$ROOT/output-styles/katharsis.md" readme="$ROOT/styles/README.md" t code codes refs a head
  expect "the style's body runs past 10,000 characters" [ "$(body "$style" | wc -c)" -le 10000 ]
  for t in $(shipped_types); do
    expect "no Types row with a ceiling for $t" grep -Eq "^\| \`$t\` \|.*\| [^|]*[0-9a-z][^|]* \|$" "$style"
    expect "no card with an opening and exclusions for $t" grep -Eq "^- \*\*$t:\*\* open .*" "$style"
  done
  expect "a card lacks its exclusions" [ "$(section_of "$style" "## Cards" | grep -c 'Exclude')" -eq "$(shipped_types | wc -l)" ]
  refs="$(section_of "$style" "## Reference codes")"
  codes="$(sed -n 's/^| `\([A-Z-]*\)` |.*/\1/p' "$readme")"
  expect "no codes parsed from the README's table" [ -n "$codes" ]
  for code in $codes; do expect "the style's Reference codes lack $code" has "$refs" "\`$code\`"; done
  expect "the style lacks When a call is mine" grep -qx '## When a call is mine' "$style"
  expect "the style's Questions lack the question form" has "$(section_of "$style" "## Questions")" '❓ **Q1**'
  expect "the workflow lacks the classify step" has "$(section_of "$style" "## Workflow")" 'Classify what the user typed'
  expect "the workflow lacks the verify step" has "$(section_of "$style" "## Workflow")" 're-read what the user asked'
  expect "the workflow does not batch the script" has "$(section_of "$style" "## Workflow")" "in the same
   request as the turn's first other tool call"
  expect "the workflow runs the script on a turn with no tool call" has "$(section_of "$style" "## Workflow")" 'A reply that makes no tool call runs no script'
  for a in "$ROOT"/styles/attach/*.md; do
    expect "${a##*/} has no heading" grep -q '^## ' "$a"
    while IFS= read -r head; do
      refute "the style still holds the attached section '$head'" grep -qxF "$head" "$style"
    done < <(grep '^## ' "$a")
  done
  for head in '## Reference codes' '## When a call is mine' '## Questions'; do
    expect "styles/README.md lost '$head'" grep -qxF "$head" "$readme"
  done
}

export CLAUDE_CODE_SESSION_ID=''
test_plain
test_full
test_two_types
test_bad_input
test_cut_read
test_unreadable_full
test_directories
test_style_bodies
test_every_type
test_table_drift
test_style_content

echo
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
