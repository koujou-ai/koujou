#!/bin/bash
# p0-static: tests/static/check.py counts what R17 bounds (words read, lines in bin/, steps, markers) against the baseline
# in tests/static/r17.json, reports them, and fails on words, steps or markers above it once `enforce` is set.
# Each check runs check.py in a copy of this checkout, which it resolves as its root, so it can add files or flip enforce.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$(cd "$TESTS_DIR/.." && pwd)"
copy() { # copy <dir>: this checkout's files, without git or beads
  mkdir -p "$1" && (cd "$R" && tar --exclude ./.git --exclude ./.beads --exclude ./lab/workspace -cf - .) | tar -xf - -C "$1"
}
static() { python3 "$1/tests/static/check.py"; }
count() { # count <dir> <words|lines|steps|markers>: the count check.py prints
  static "$1" | sed -n 's/^  r17: //p' | grep -oE "$2 [0-9]+" | head -1 | cut -d' ' -f2
}
base() { # base <dir> <python dict of keys to set>: rewrite the copy's r17.json; `now` holds the copy's current counts
  python3 - "$1" "$2" "$(static "$1" | sed -n 's/^  r17: //p')" <<'PY'
import json, re, sys
f = sys.argv[1] + "/tests/static/r17.json"
now = {k: int(v) for k, v in re.findall(r"(\w+) (\d+) \(baseline", sys.argv[3])}
b = json.load(open(f)); b.update(eval(sys.argv[2], {"now": now})); json.dump(b, open(f, "w"))
PY
}
add() { mkdir -p "$(dirname "$1/$2")" && printf '%s\n' "$3" > "$1/$2"; }   # add <dir> <path> <text>

prints() {
  local c="$WORK/prints"; copy "$c"
  static "$c" | grep -qE '^  r17: words [0-9]+ \(baseline 36886\), lines [0-9]+ \(baseline 4165\), steps [0-9]+ \(baseline 10\), markers [0-9]+ \(baseline 6\)'
}
check "p0-static: the four counts print against the baseline" prints

baseline_held() { # the commit is for a reader and is never looked up: the tests run where that history is absent
  python3 - "$R/tests/static/r17.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
assert isinstance(b["commit"], str) and b["commit"].strip(), b
assert all(type(b[k]) is int and b[k] >= 0 for k in ("words", "lines", "steps", "markers")), b
assert b["enforce"] is False, b
PY
}
check "p0-static: r17.json names a commit, holds the four counts as whole numbers, and has enforce off" baseline_held

counted() { # counted <path> <text> <words>: a file added at path raises the word count by its words
  local c="$WORK/counted"; rm -rf "$c"; copy "$c"; local before; before=$(count "$c" words)
  add "$c" "$1" "$2"
  [ "$(count "$c" words)" = $((before + $3)) ]
}
check "p0-static: a file added under skills/factory-run/briefs/ is counted" counted skills/factory-run/briefs/builder.md "one two three four five" 5
check "p0-static: a *.schema.json beside a role file is counted" counted agents/factory-builder.schema.json '{"title": "a b c"}' 4

over() { # over <enforce> <python dict>: with the baseline at the copy's counts but for the dict, does check.py pass?
  local c="$WORK/over"; rm -rf "$c"; copy "$c"; base "$c" "dict(now, enforce=$1, **$2)"; static "$c" > "$c/out"
}
one_word_over() {
  local c="$WORK/over"
  over True '{}' || return 1   # at the baseline it passes
  add "$c" skills/factory-run/briefs/one.md "word"
  ! static "$c" > "$c/out" && grep -q 'FAIL  R17: words' "$c/out"
}
check "p0-static: with enforce on, one word over fails" one_word_over
one_over_fails() { # one_over_fails <steps|markers>: one above a baseline set to the count less one, with enforce on
  ! over True "{'$1': now['$1'] - 1}" && grep -q "FAIL  R17: $1" "$WORK/over/out"
}
check "p0-static: with enforce on, a step over the baseline fails" one_over_fails steps
check "p0-static: with enforce on, a marker over the baseline fails" one_over_fails markers
lines_pass() { over True "{'lines': now['lines'] - 1}" && grep -q '^  r17: .*enforce on' "$WORK/over/out"; }
check "p0-static: with enforce on, lines in bin/ over the baseline are reported and pass" lines_pass
off_passes() {
  over False "{'words': now['words'] - 1}" && grep -q '^  r17: .*enforce off' "$WORK/over/out" && ! grep -q 'FAIL  R17' "$WORK/over/out"
}
check "p0-static: with enforce off, words over the baseline are reported and pass" off_passes
finish
