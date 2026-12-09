#!/bin/bash
# p1-followups: five small repairs. The usage header names --yield and --fresh; koujou ship shows what its gate says
# (stderr) and tells a Markdown-only diff without following renames; the hint after an owner's answer names the epic
# once; and the shared setup of a test file clears KOUJOU_ROLE.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"

echo "  the usage header"
"$K" help > "$WORK/help" 2>&1
gate=$("$K" gate --no-such-flag 2>&1 | sed -n 's/^usage: //p'); accept=$("$K" accept 2>&1 | sed -n 's/^usage: //p')
check "p1-followups: the usage header names the flags of koujou gate and koujou accept, as their own usage lines do" bash -c '
  case "$1" in *--yield*--fresh*) ;; *) exit 1;; esac; case "$2" in *--fresh*) ;; *) exit 1;; esac
  grep -qF -- "$1  " "$0" && grep -qF -- "$2  " "$0"' "$WORK/help" "$gate" "$accept"

echo "  koujou ship and its gate"
# A repository with no tracker: the gate runs and records its pass all the same, and the branch is handed over, so
# ship needs no remote. $RAN gets a line for each command that really ran.
export RAN="$WORK/ran"; : > "$RAN"
S="$WORK/ship"; mkdir -p "$S" && cd "$S" && git init -q -b main && git config user.name t && git config user.email t@t.invalid && git config diff.renames true
printf 'echo gate >> "$RAN"\n' > gate.sh; printf 'echo fast >> "$RAN"\n' > fast.sh; printf 'print("a code file")\n' > app.py
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `bash gate.sh` |\n| Fast gate | `bash fast.sh` |\n\n## Git policy\n- Base branch: `main`\n- Integration: hand over the branch\n' > FACTORY.md
git add -A && git commit -q -m init
ship() { # ship <branch>: koujou ship on it; output in $WORK/<branch>.out, and what really ran meanwhile, with the status, in $WORK/<branch>.ran
  git checkout -q "$1"; : > "$RAN"; "$K" ship > "$WORK/$1.out" 2>&1; echo "$(tr '\n' ' ' < "$RAN")$?" > "$WORK/$1.ran"; }
git checkout -q -b renamed main && git mv app.py app.md && git commit -q -m "a code file under a Markdown name"; ship renamed
check "p1-followups: a branch that renames a code file to .md is gated in full" bash -c '[ "$(cat "$0.ran")" = "gate 0" ] && grep -q "handed over" "$0.out" && ! grep -q "Markdown-only" "$0.out"' "$WORK/renamed"
git checkout -q -b docs main && echo notes > notes.md && git add -A && git commit -q -m "notes"; ship docs
check "p1-followups: …and a branch that changes only Markdown still ships on the Fast gate" bash -c '[ "$(cat "$0.ran")" = "fast 0" ] && grep -q "Markdown-only diff against main: the fast gate" "$0.out"' "$WORK/docs"
git checkout -q -b spared main && echo 'print("more")' >> app.py && git commit -q -a -m "code"
"$K" gate > /dev/null 2>&1; ship spared   # the gate passes on the tree and records it: the gate ship runs is spared
check "p1-followups: a ship whose gate is spared by the record shows the gate's own line saying so" bash -c '[ "$(cat "$0.ran")" = "0" ] && grep -q "^koujou gate: .bash gate.sh. passed on this tree at .*: not run again" "$0.out" && grep -q "handed over" "$0.out"' "$WORK/spared"
check "p1-followups: …and still drops what the gate's command prints" bash -c '
  cd "$1" && printf "echo the-command-speaks\n" > gate.sh && git commit -q -a -m "a gate that prints" && "$2" ship > "$0" 2>&1 && grep -q "handed over" "$0" && ! grep -q "the-command-speaks" "$0"' "$WORK/loud.out" "$S" "$K"

echo "  the hint after an answer"
H="$WORK/hint"; mkdir -p "$H" && cd "$H" && git init -q -b main && bd init --non-interactive --skip-agents --prefix fu >/dev/null 2>&1
E=$(bd create "an epic" -t epic --silent); held=$(bd create "a hold of the epic" -t task --parent "$E" -l factory:one-way --silent); alone=$(bd create "a hold of no epic" -t task -l factory:one-way --silent)
"$K" release "$held" > "$WORK/held.out" 2>&1; "$K" release "$alone" > "$WORK/alone.out" 2>&1
check "p1-followups: the hint names the epic once" bash -c '[ -n "$1" ] && [ "$(tail -1 "$0")" = "no loop is running for this project: koujou loop start --epic $1" ]' "$WORK/held.out" "$E"
check "p1-followups: …and with no epic it names the queue" bash -c '[ "$(tail -1 "$0")" = "no loop is running for this project: koujou loop start --queue" ]' "$WORK/alone.out"

echo "  the shared setup"
# A file as short as a test file can be, started as a builder's gate starts one. KOUJOU_CHECK is not passed on: the
# probe has no check for it to match, and the setup would end it there.
printf '. "%s/lib/cli.sh" || exit 1\necho "role: ${KOUJOU_ROLE-none}"\n' "$TESTS_DIR" > "$WORK/probe.sh"
check "p1-followups: a test file started with KOUJOU_ROLE=builder in its environment sees none after the setup" bash -c '
  [ "$(env -u KOUJOU_CHECK -u KOUJOU_ALL_SECTIONS KOUJOU_ROLE=builder bash "$0")" = "role: none" ]' "$WORK/probe.sh"

finish
