#!/bin/bash
# Tier 1: fixes from the first real loop run (kj-po8.5).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  fixes from the first real loop run (kj-po8.5)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
FR="$WORK/firstrun"; mkdir "$FR" && cd "$FR" && git init -q -b main && bd init --non-interactive --skip-agents --prefix fr >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
fe=$(bd create "an epic with decisions" -t epic --silent); ft=$(bd create "a task" -t task --parent "$fe" --silent)
bd update "$ft" --set-metadata accept='true # fr-task' --set-metadata 'lane=["src/*"]' >/dev/null   # a command that runs and a lane: what koujou approve's plan check asks of a task
fd=$(bd create "a recorded decision" -t decision --parent "$fe" -l factory:decision --silent); bd close "$fd" -r recorded >/dev/null
check "kj-po8.5: accept --parent skips recorded decisions (no 'none' line for them)" bash -c 'o=$("$0" accept --parent "$1" 2>&1); ! echo "$o" | grep -q "none  $2"' "$K" "$fe" "$fd"
check "kj-po8.5: budget does not count decisions as planned tasks" bash -c '"$0" budget "$1" | grep -q "(1 planned tasks)"' "$K" "$fe"
check "kj-po8.5: accept --help prints the usage instead of a traceback" bash -c '"$0" accept --help 2>&1 | grep -q "^koujou accept" && ! "$0" accept --help 2>&1 | grep -q Traceback' "$K"
git worktree add -q -b "factory/$fe" "$WORK/firstrun-epic" && mkdir -p "$WORK/firstrun-epic/docs/factory/x" && printf -- '---\nstatus: draft\n---\n# R\n' > "$WORK/firstrun-epic/docs/factory/x/requirements.md" && git -C "$WORK/firstrun-epic" add -A && git -C "$WORK/firstrun-epic" -c user.name=t -c user.email=t@example.test commit -qm plan
bd update "$fe" --spec-id docs/factory/x/requirements.md >/dev/null 2>&1 || bd update "$fe" --set-metadata spec_id=docs/factory/x/requirements.md >/dev/null
check "kj-po8.5: approve finds the plan package on the epic branch's worktree and commits the approval there" bash -c 'git -c user.name=t -c user.email=t@example.test -C "$2" config user.name t; "$0" approve "$1" >/dev/null 2>&1; grep -q "^status: approved" "$2/docs/factory/x/requirements.md" && git -C "$2" log -1 --format=%s | grep -q "Plan approved"' "$K" "$fe" "$WORK/firstrun-epic"
printf '# P\n\n| Purpose | Command |\n|---|---|\n| Gate | `PORT=3000 npm start && npm test` |\n' > FACTORY.md
check "kj-po8.5: the allow-list allows each profile command's program (npm *) and validators' curl, without dead worktree rules" python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import importlib.util as u; s=u.spec_from_file_location("al", sys.argv[1]+"/koujou-allowlist.py"); m=u.module_from_spec(s); s.loader.exec_module(m); r=m.BASE+m.profile_commands(); assert "Bash(npm *)" in r and "Bash(node *)" in r and "Bash(curl *)" in r and not any("../" in x for x in r), r' "$TESTS_DIR/../bin"

finish
