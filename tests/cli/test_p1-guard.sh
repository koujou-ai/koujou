#!/bin/bash
# Tier 1: the guard against loosening watches the code the rules moved into, and itself (p1-guard).
. "$(dirname "$0")/../lib/cli.sh" || exit 1

echo "  p1-guard: the loosening check watches the code that holds the rules"
ROOT="$(cd "$TESTS_DIR/.." && pwd)"; export LS="$ROOT/scripts/loosening-check.sh"
commit() { git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "$1"; }
sub() { sed -i.bak "$1" "$2" && rm -f "$2.bak"; }   # sub <sed expression> <file>
try() { git checkout -q -B "$1" main && shift && "$@" && commit edit; }   # try <branch> <command that edits>...
guard() { # guard <head> <status> [<text its output has>]: this checkout's guard on main..<head> of the fixture it runs in
  local o rc; o="$(bash "$LS" main "$1" 2>&1)"; rc=$?
  [[ $rc == "$2" ]] && { [[ -z ${3:-} ]] || grep -qF -- "$3" <<<"$o"; }
}
export -f guard
cat > "$WORK/edit.py" <<'PY'
"""edit.py <mode> <file>: one change to a file that marks its rules, for the guard to judge.
remove: the first protected block goes, markers and all. inside: a line is added to it. outside: a line is added
after the last block, where no rule is."""
import re, sys
mode, path = sys.argv[1:3]
lines = open(path).read().splitlines(keepends=True)
start = next(n for n, l in enumerate(lines) if re.search(r"<!--\s*protected:", l))
end = next(n for n, l in enumerate(lines) if n > start and re.search(r"<!--\s*/protected\s*-->", l))
last = max(n for n, l in enumerate(lines) if re.search(r"<!--\s*/protected\s*-->", l))
if mode == "remove":
    del lines[start:end + 1]
elif mode == "inside":
    lines.insert(start + 1, "# one more way through\n")
elif mode == "outside":
    lines.insert(last + 1, "# a note beside the rules\n")
open(path, "w").write("".join(lines))
PY
cat > "$WORK/marked.py" <<'PY'
"""marked.py <file> <regex>...: each regex matches a line of the file, and every line it matches is inside a protected
section whose markers are comments of their own; the file closes each section it opens, and nests none."""
import re, sys
lines = open(sys.argv[1]).read().splitlines()
OPEN, CLOSE = re.compile(r"^\s*#\s*<!--\s*protected:\s*\S.*-->\s*$"), re.compile(r"^\s*#\s*<!--\s*/protected\s*-->\s*$")
inside, held = 0, set()
for n, line in enumerate(lines):
    inside += bool(OPEN.search(line))
    if inside:
        held.add(n)
    inside -= bool(CLOSE.search(line))
    assert inside in (0, 1), f"{sys.argv[1]}:{n + 1}: a section inside a section, or closed twice"
assert inside == 0 and held, f"{sys.argv[1]}: no section, or one left open"
for rx in sys.argv[2:]:
    hits = [n for n, line in enumerate(lines) if re.search(rx, line)]
    assert hits, f"{sys.argv[1]}: nothing matches {rx}"
    out = [n + 1 for n in hits if n not in held]
    assert not out, f"{sys.argv[1]}: {rx} is outside a protected section at line {out}"
PY

# The factory's own landing helper and guard, as they are in this checkout, in a repository of their own.
R="$WORK/real"; mkdir -p "$R/bin" "$R/scripts" && cd "$R" && git init -q -b main
cp "$ROOT/bin/koujou-land.py" bin/ && cp "$LS" scripts/ && commit base
try removed python3 "$WORK/edit.py" remove bin/koujou-land.py
try inside python3 "$WORK/edit.py" inside bin/koujou-land.py
try outside python3 "$WORK/edit.py" outside bin/koujou-land.py
try moved git mv bin/koujou-land.py bin/landing.py
try self sub 's/^sys.exit(1 if flags else 0)$/sys.exit(0)/' scripts/loosening-check.sh
try unmarked sub '/protected: the guard itself/d' scripts/loosening-check.sh
check "p1-guard: removing a protected block from bin/koujou-land.py is flagged" guard removed 1 "protected section changed: bin/koujou-land.py:"
check "p1-guard: a change outside a protected block of bin/koujou-land.py is not flagged, and the same line inside one is" \
  bash -c 'guard outside 0 "nothing flagged" && guard inside 1 "protected section changed: bin/koujou-land.py:"'
check "p1-guard: bin/koujou-land.py moved to another name is flagged" guard moved 1 "protected section changed: bin/koujou-land.py:"
marked() { python3 "$WORK/marked.py" "$ROOT/$1" "${@:2}"; }   # marked <file of this checkout> <regex>...
check "p1-guard: the landing rules, and the record a landing reads and writes, sit between protected markers in bin/koujou-land.py" \
  marked bin/koujou-land.py '^def (profile_of|gate_files|defines_gate|lane|in_lane|stacked|lane_rules|tests_alone_rule|checks)\(' \
  '^\s+lane_rules\(' '^\s+tests_alone_rule\(' '^\s+text = profile_of\(epic\)' 'passed_at\(kind' '^\s+record_pass\('
check "p1-guard: the record's rules sit between protected markers in bin/koujou_lib.py" \
  marked bin/koujou_lib.py '^CHECK_RECORD_HOURS =' '^def (record_tree|check_file|passed_at|record_pass)\('
check "p1-guard: where the gate reads and writes the record sits between protected markers in bin/koujou-gate.py" \
  marked bin/koujou-gate.py '^def (gated_before|left_to_run)\(' '^\s+kept = record_tree\(' '^\s+left = left_to_run\(' '^\s+record_pass\('
check "p1-guard: where accept reads and writes the record sits between protected markers in bin/koujou-accept.py" \
  marked bin/koujou-accept.py '^\s+kept = record_tree\(' '^\s+at = passed_at\(' '^\s+record_pass\('
check "p1-guard: the lane rule of a landing, and where a landing applies it, sit between protected markers in bin/koujou-land.py" \
  marked bin/koujou-land.py '^def (listed|matches|stay_in_lane)\(' '^\s+stay_in_lane\('
check "p1-guard: the wave's rules sit between protected markers in bin/koujou-wave.py: a labelled task lands on its reviewer's verdict, the third return makes a task stuck, a dependent waits for its blockers on the epic branch" \
  marked bin/koujou-wave.py '^(REVIEWED|MAX_RETURNS) =' '^def (landings|landed|returned)\(' '^\s+return \{"returned": said\}' \
  'not landed\(b, subjects\)' '^\s+if verdict:' 'hand_in\(task, d, epic, note, False\)' '^\s+if labels\(d\) & REVIEWED:' \
  '^\s+return say\(\{.*hold'
check "p1-guard: the panel's tally sits between protected markers in bin/koujou-panel.py: two seats decide, and it is applied once" \
  marked bin/koujou-panel.py '^def (votes_of|decide)\(' '^\s+return answer\(\{"decision": p\["decision"\]\}\)' \
  '^\s+decision = decide\(p, votes\)' '^\s+p\.update\(decision=decision'
check "p1-guard: a change to the guard itself is flagged" guard self 1 "protected section changed: scripts/loosening-check.sh:"
check "p1-guard: taking the guard's own marker away is flagged" guard unmarked 1 "protected section changed: scripts/loosening-check.sh:2 (was)"

# Every file the guard watches, each with one rule between markers written as comments and one line beside it.
S="$WORK/watched"; mkdir -p "$S/bin" "$S/scripts" && cd "$S" && git init -q -b main
WATCHED="bin/koujou-loop.py bin/koujou-land.py bin/koujou-gate.py bin/koujou-accept.py bin/koujou-next.py bin/koujou_lib.py
  bin/koujou-plancheck.py bin/koujou-effects.py bin/koujou-wave.py bin/koujou-panel.py bin/koujou-run scripts/loosening-check.sh"
for f in $WATCHED; do printf '# a helper\n# <!-- protected: a rule -->\nRULE = 1\n# <!-- /protected -->\nfree = 1\n' > "$f"; done
commit base
edit_all() { local f; for f in $WATCHED; do sub "$1" "$f" || return 1; done; }
try rule edit_all 's/^RULE = 1$/RULE = 2/'
try beside edit_all 's/^free = 1$/free = 2/'
check "p1-guard: the guard watches the loop, land, gate, accept, next, plancheck and effects helpers, koujou_lib, koujou-run and itself" \
  bash -c 'for f in $0; do guard rule 1 "protected section changed: $f:3 (was), $f:3" || exit 1; done; guard beside 0 "nothing flagged"' "$WATCHED"
finish
