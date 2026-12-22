#!/usr/bin/env bash
# katharsis-exchange-style.sh: stamps the exchange type the Katharsis output
# style routes to, and with --full prints that type's guidance file.
#
# The model classifies the exchange and runs this with the type it chose. The
# script never classifies; that judgment stays with the model.
#
# A plain run stamps and prints one line. The style's card for each type
# carries the opening, the exclusions, and the ceiling, so the guidance file
# no longer has to reach the context every turn: a replay of two months of
# transcripts (tests/cost-replay.py) found models sent 76% of full prints to
# /dev/null, and the prints plus the round trip each lone run cost were a
# third of Katharsis's overhead. --full prints the file, without its Cues
# section, for a turn where the card leaves the shape unclear; the type is
# already chosen by then, so the cues add nothing.
#
# Two types are allowed, for a message carrying two exchange types. Both are
# validated and stamped; only the primary governs, and --full prints only the
# primary. Three or more types go to default.md, so a third argument is an
# error.
#
# The state line exists for the Stop gate in stop-classify.sh: it reads the
# file, and a turn with nothing stamped means the classification step was
# skipped. Written before anything prints, so a closed stdout cannot cost the
# stamp. Overwritten rather than appended, since only the current turn
# matters, and keyed by CLAUDE_CODE_SESSION_ID so two concurrent sessions
# neither satisfy nor consume each other's stamp. The gate deletes the file it
# reads, which is what makes a stamp belong to one turn.
#
# Exits non-zero on a bad or missing type and prints the valid set, so a typo
# cannot pass silently as a successful stamp.
#
# Code lives at ~/.claude/katharsis, the symlink session-link.sh points at the
# plugin root; when the link is missing the script's own location serves,
# since scripts/ sits beside styles/ in the plugin. Stamps go to the data
# directory, ~/.claude/katharsis-data, because the plugin directory is a
# read-only cache under a marketplace install. KATHARSIS_DIR and
# KATHARSIS_DATA override the two for tests.

set -u

SELF="$(cd "$(dirname "$0")" && pwd)"
DIR="${KATHARSIS_DIR:-$HOME/.claude/katharsis}"
[ -n "${KATHARSIS_DIR-}" ] || [ -d "$DIR/styles" ] || DIR="$(dirname "$SELF")"
STYLES="$DIR/styles"
DATA="${KATHARSIS_DATA:-$HOME/.claude/katharsis-data}"
STATE="$DATA/.exchange-state${CLAUDE_CODE_SESSION_ID:+-$CLAUDE_CODE_SESSION_ID}"

# Every .md in styles/ is a type except the shared contract and the skeleton.
types() {
  find "$STYLES" -maxdepth 1 -name '*.md' 2>/dev/null |
    sed 's#.*/##; s#\.md$##' |
    grep -vx -e README -e katharsis-style-template |
    sort
}

die() {
  printf '%s\n\n' "$1" >&2
  printf 'Usage: %s [--full] <type> [secondary-type]\n\nValid types:\n' "${0##*/}" >&2
  types | sed 's/^/  /' >&2
  exit 2
}

valid() { types | grep -qxF -- "$1"; }

# Exits 2 unless the arguments name one or two valid, distinct types.
check_types() {
  [ -d "$STYLES" ] || { printf 'No styles directory at %s\n' "$STYLES" >&2; exit 2; }
  [ "$#" -ge 1 ] || die "No exchange type given."
  [ "$#" -le 2 ] || die "Three or more types go to default.md. Pass at most two."
  valid "$1" || die "Unknown exchange type: $1"
  [ "$#" -eq 2 ] || return 0
  valid "$2" || die "Unknown exchange type: $2"
  [ "$2" != "$1" ] || die "Primary and secondary are the same type: $1"
}

# Stamped before anything prints. The stamp records that routing happened,
# which is already true here: the types are validated. Writing it last made it
# hostage to anything that closes stdout early -- `| head -20` sends SIGPIPE
# mid-print, the script dies before the write, and the Stop gate reports a
# skip for a turn that classified fine. A second copy the Stop gate never
# consumes lets the prompt hook carry the type forward onto a turn nobody
# typed (bash output, a task notification).
stamp() {
  mkdir -p "$DATA" 2>/dev/null || true
  printf '%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" > "$STATE" 2>/dev/null || true
  cp -f "$STATE" "${STATE/.exchange-state/.exchange-last}" 2>/dev/null || true
}

# The plain line, or with --full every section of the guidance file but
# ## Cues, which runs from its header to the next `## `. The END line prints
# last, so an output that lacks it was cut short; the Stop gate reads this
# turn's transcript for it and counts a --full run without it as truncated,
# so a guidance file awk cannot read exits 1 before END.
show() {
  if [ -z "$2" ]; then
    printf '=== PRIMARY: %s — stamped; the style'"'"'s card for this type shapes the reply ===\n' "$1"
  else
    printf '=== PRIMARY: %s — governs the opening line, the exclusion list, and the ceiling ===\n\n' "$1"
    awk '/^## / { cues = ($0 == "## Cues") } !cues' "$STYLES/$1.md" || exit 1
  fi
  printf '\n=== END: %s ===\n' "$1"
}

FULL=""
[ "${1-}" = "--full" ] && { FULL=1; shift; }
check_types "$@"
stamp "$1" "${2-}"
show "$1" "$FULL"
