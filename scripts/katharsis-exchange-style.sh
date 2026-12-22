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

FULL=""
[ "${1-}" = "--full" ] && { FULL=1; shift; }

[ -d "$STYLES" ] || { printf 'No styles directory at %s\n' "$STYLES" >&2; exit 2; }
[ "$#" -ge 1 ] || die "No exchange type given."
[ "$#" -le 2 ] || die "Three or more types go to default.md. Pass at most two."

valid() { types | grep -qx "$1"; }

PRIMARY="$1"
valid "$PRIMARY" || die "Unknown exchange type: $PRIMARY"

SECONDARY=""
if [ "$#" -eq 2 ]; then
  SECONDARY="$2"
  valid "$SECONDARY" || die "Unknown exchange type: $SECONDARY"
  [ "$SECONDARY" != "$PRIMARY" ] || die "Primary and secondary are the same type: $PRIMARY"
fi

# Stamped before anything prints. The stamp records that routing happened,
# which is already true here: the types are validated. Writing it last made it
# hostage to anything that closes stdout early -- `| head -20` sends SIGPIPE
# mid-print, the script dies before the write, and the Stop gate reports a
# skip for a turn that classified fine.
mkdir -p "$DATA" 2>/dev/null || true
printf '%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PRIMARY" "$SECONDARY" > "$STATE" 2>/dev/null || true
# A second copy the Stop gate never consumes, so the prompt hook can carry the
# type forward onto a turn nobody typed (bash output, a task notification).
cp -f "$STATE" "${STATE/.exchange-state/.exchange-last}" 2>/dev/null || true

if [ -z "$FULL" ]; then
  printf '=== PRIMARY: %s — stamped; the style'"'"'s card for this type shapes the reply ===\n' "$PRIMARY"
else
  printf '=== PRIMARY: %s — governs the opening line, the exclusion list, and the ceiling ===\n\n' "$PRIMARY"
  # Every section but ## Cues, which runs from its header to the next `## `.
  awk '/^## / { cues = ($0 == "## Cues") } !cues' "$STYLES/$PRIMARY.md"
fi

# The completion field. It prints last, so an output that lacks it was cut
# short, and the Stop gate reads this turn's transcript for it and counts a
# run without it as truncated.
printf '\n=== END: %s ===\n' "$PRIMARY"
