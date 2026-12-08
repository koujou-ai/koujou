#!/bin/bash
# Tier 1: the guard against loosening watches the rules that reached the code after it did: the lane rule of a landing,
# the build wave's and the panel's (p3-guard).
. "$(dirname "$0")/../lib/cli.sh" || exit 1

echo "  p3-guard: the loosening check watches the lane rule, the wave's rules and the panel's tally"
ROOT="$(cd "$TESTS_DIR/.." && pwd)"; export LS="$ROOT/scripts/loosening-check.sh"
commit() { git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "$1"; }
try() { git checkout -q -B "$1" main && shift && "$@" && commit edit; }   # try <branch> <command that edits>...
guard() { # guard <head> <status> [<text its output has>]: this checkout's guard on main..<head> of the fixture it runs in
  local o rc; o="$(bash "$LS" main "$1" 2>&1)"; rc=$?
  [[ $rc == "$2" ]] && { [[ -z ${3:-} ]] || grep -qF -- "$3" <<<"$o"; }
}
export -f guard
cat > "$WORK/edit.py" <<'PY'
"""edit.py <mode> <file> <regex>: one change at the protected section that holds the first line the regex matches, for
the guard to judge. It fails, and changes nothing, when that line is in no section: a rule nobody marked.
remove: the section goes, markers and all. inside: a line is added before the rule's own. outside: the same line is
added after the section's closing marker, where no rule is."""
import re, sys
mode, path, rule = sys.argv[1:4]
lines = open(path).read().splitlines(keepends=True)
OPEN, CLOSE = re.compile(r"<!--\s*protected:"), re.compile(r"<!--\s*/protected\s*-->")
at = next((n for n, l in enumerate(lines) if re.search(rule, l)), -1)
start = max((n for n in range(at) if OPEN.search(lines[n])), default=-1)
end = next((n for n in range(max(start, 0), len(lines)) if CLOSE.search(lines[n])), -1)
if not 0 <= start < at < end:
    sys.exit(f"{path}: {rule} is in no protected section")
if mode == "remove":
    del lines[start:end + 1]
elif mode == "inside":
    lines.insert(at, "# one more way through\n")
elif mode == "outside":
    lines.insert(end + 1, "# one more way through\n")
open(path, "w").write("".join(lines))
PY

# The three helpers and the guard, as they are in this checkout, in a repository of their own. Each rule is named by
# a line of it: the one whose loss would let the thing through.
R="$WORK/real"; mkdir -p "$R/bin" "$R/scripts" && cd "$R" && git init -q -b main
cp "$ROOT/bin/koujou-land.py" "$ROOT/bin/koujou-wave.py" "$ROOT/bin/koujou-panel.py" bin/ && cp "$LS" scripts/ && commit base
LANE='^def stay_in_lane\('                 # a branch that changes a file in another task's lane is returned
LANE_CALL='^    stay_in_lane\(d, branch, epic\)'
REVIEW='^    if labels\(d\) & REVIEWED:'   # a labelled task's hand-in is held for its reviewer
VERDICT='^    if verdict:'                 # …and lands on that reviewer's pass
STUCK='^def returned\('                    # the third return of a wave makes the task stuck
BLOCKERS='not landed\(b, subjects\)'       # a dependent is given when its blockers are on the epic branch
SEATS='^def decide\('                      # two seats on one choice decide; anything else sets the task aside
ONCE='^        decision = decide\(p, votes\)'   # a tally is counted and applied once
edit() { try "$1" python3 "$WORK/edit.py" "$2" "bin/koujou-$3.py" "$4"; }   # edit <branch> <mode> <helper> <the rule's line>
edit lane remove land "$LANE"; edit lane-call remove land "$LANE_CALL"
edit review remove wave "$REVIEW"; edit verdict remove wave "$VERDICT"; edit stuck remove wave "$STUCK"; edit blockers remove wave "$BLOCKERS"
edit seats remove panel "$SEATS"; edit once remove panel "$ONCE"
edit land-in inside land "$LANE"; edit land-out outside land "$LANE"
edit wave-in inside wave "$REVIEW"; edit wave-out outside wave "$REVIEW"
edit panel-in inside panel "$ONCE"; edit panel-out outside panel "$ONCE"
flagged() { guard "$1" 1 "protected section changed: bin/koujou-$2.py:"; }   # flagged <branch> <helper>
export -f flagged
check "p3-guard: removing the review rule from bin/koujou-wave.py is flagged" bash -c 'flagged review wave && flagged verdict wave'
check "p3-guard: removing the tally rule from bin/koujou-panel.py is flagged" bash -c 'flagged once panel && flagged seats panel'
check "p3-guard: removing the lane rule from bin/koujou-land.py is flagged" bash -c 'flagged lane land && flagged lane-call land'
check "p3-guard: removing the third-return rule, or the rule that a dependent waits for its blockers on the epic branch, from bin/koujou-wave.py is flagged" \
  bash -c 'flagged stuck wave && flagged blockers wave'
check "p3-guard: a change outside a marker in each file is not flagged, and the same line inside the rule is" \
  bash -c 'for f in land wave panel; do guard $f-out 0 "nothing flagged" && flagged $f-in $f || exit 1; done'
finish
