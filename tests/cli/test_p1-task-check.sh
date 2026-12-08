#!/bin/bash
# p1-task-check: a profile may name a Task check (what a builder's `koujou gate` runs in place of the gate) and its
# Gate files (what a task may change only inside its lane). Both are in the profile template, and koujou doctor names a
# profile that has neither: as a note, because nothing in such a profile is wrong. The builder's steps say what its gate
# command runs; no skill tells a session to pass --no-gate; the retro runs the factory's tests and its ship as the retro.
# The prose is checked by the words an agent or the code depends on.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
K="$TESTS_DIR/../bin/koujou"; ROOT="$TESTS_DIR/.."
TEMPLATE="$ROOT/skills/factory/reference/profile-template.md"

# profile <name> <Task check row> <Gate files line>: a repository of its own, $WORK/<name>, whose FACTORY.md is the todo
# fixture's with that row after its Gate row and that line under its commands (less any the fixture may come to have),
# and what koujou doctor says of it, in $WORK/<name>.out.
profile() {
  mkdir -p "$WORK/$1" && cd "$WORK/$1" && git init -q -b main || return 1
  grep -v -e '^| Task check |' -e '^- Gate files:' "$TESTS_DIR/fixtures/todo/FACTORY.md" |
    ROW="$2" LINE="$3" awk '/^Known gaps in the gate/ && ENVIRON["LINE"] != "" { print ENVIRON["LINE"]; print "" }
      { print }
      /^\| Gate \|/ && ENVIRON["ROW"] != "" { print ENVIRON["ROW"] }' > FACTORY.md
  timeout 300 "$K" doctor > "$WORK/$1.out" 2>&1
  cd "$WORK"
}
noted() { grep -q "^  note  FACTORY.md $1" "$WORK/$2.out"; }   # noted <words> <name>: doctor has a note on that profile that starts with them

echo "  koujou doctor: a profile with no Task check, with no Gate files"
profile bare "" ""                                                    # neither
profile full '| Task check | `npm test` (the unit tests: nothing shared, a free port each) |' '- Gate files: `package.json`, `test/*.js`'
profile none '| Task check | none: the gate takes a second |' '- Gate files: package.json, test/*.js'   # a row with no command, paths not in backticks
profile tmpl "$(grep -m1 '^| Task check |' "$TEMPLATE")" "$(grep -m1 '^- Gate files:' "$TEMPLATE")"     # as the template has them, not filled in
check "p1-task-check: koujou doctor names a profile with no Task check as a warning: a note, with what it costs the builders" noted "names no Task check, so each builder runs the full gate, one at a time" bare
check "p1-task-check: …and a profile that lists no Gate files, with what a task can then land" noted "lists no Gate files, so a task can change what the gate runs outside its lane and still land" bare
# The Project line holds each repository's path; every other line is the same for the two profiles, but the two notes.
check "p1-task-check: …and the two notes are all it says of that profile and not of one that names both: the profile is still ok, with no warning and nothing more to fix" bash -c '
  d=$(diff <(grep -v "^Project (" "$0/full.out") <(grep -v "^Project (" "$0/bare.out") | grep "^[<>]")
  [ "$(grep -c "^>   note  FACTORY.md " <<<"$d")" = 2 ] && [ "$(grep -c . <<<"$d")" = 2 ] && grep -q "^  ok    FACTORY.md$" "$0/bare.out"' "$WORK"
check "p1-task-check: a Task check row that holds no command names none: one that says none, and the template's row not filled in" bash -c 'for p in none tmpl; do grep -q "^  note  FACTORY.md names no Task check" "$0/$p.out" || exit 1; done' "$WORK"
check "p1-task-check: a Gate files line with no path in backticks lists none, and neither does the template's line not filled in" bash -c 'for p in none tmpl; do grep -q "^  note  FACTORY.md lists no Gate files" "$0/$p.out" || exit 1; done' "$WORK"

echo "  the profile template, the builder, the ship step, the retro"
cd "$WORK"
check "p1-task-check: the profile template has a Task check row among its commands, and a Gate files line with each path or glob in backticks, separated by commas" bash -c '
  awk "/^## Commands/ { c = 1; next } /^## / { c = 0 } c" "$0" > "$1/commands"
  grep -q "^| Task check | \`<optional: " "$1/commands" && grep -Eq "^- Gate files: \`<[^\`]+>\`, \`<[^\`]+>\`" "$1/commands"' "$TEMPLATE" "$WORK"
check "p1-task-check: the builder's steps 6 and 8 say what koujou gate runs for a builder" bash -c '
  for n in 6 8; do grep "^$n\. " "$0" | grep "env KOUJOU_ROLE=builder koujou gate" | grep -q "Task check" || exit 1; done' "$ROOT/agents/factory-builder.md"
check "p1-task-check: no skill tells a session to pass --no-gate" bash -c '! grep -rq -e "--no-gate" "$0/skills" "$0/agents"' "$ROOT"
check "p1-task-check: the retro's skill names KOUJOU_ROLE=retro for its tests and its ship" bash -c 'grep -q "env KOUJOU_ROLE=retro koujou gate" "$0" && grep -q "env KOUJOU_ROLE=retro koujou ship" "$0"' "$ROOT/skills/factory-retro/SKILL.md"

finish
