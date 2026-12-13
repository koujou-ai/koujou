#!/bin/bash
# Tier 1: the owner's commands: approve, supply, release, notify (kj-po8.3, kj-7ez).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  the owner's commands: approve, supply, release, notify (kj-po8.3)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
O="$WORK/owner"; mkdir "$O" && cd "$O" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ow >/dev/null 2>&1
mkdir -p docs/factory/x && printf -- '---\nstatus: draft\n---\n# R\n\nstatus: draft stays in the body\n' > docs/factory/x/requirements.md && printf -- '---\nstatus: draft\n---\n# D\n' > docs/factory/x/design.md
oep=$(bd create "owner epic" -t epic --spec-id docs/factory/x/requirements.md --silent)
bd gate create --blocks "$oep" --reason "Waiting on the user: approve the plan" >/dev/null
bd gate create --blocks "$oep" --reason "not converging: R2 keeps failing" >/dev/null
check "kj-po8.3: approve stamps plan_approved_at and marks the work order approved (frontmatter only)" bash -c '"$0" approve "$1" --note "looks right" >/dev/null && bd show "$1" --json | grep -q plan_approved_at && grep -qx "status: approved" docs/factory/x/requirements.md && grep -qx "status: approved" docs/factory/x/design.md && grep -q "status: draft stays" docs/factory/x/requirements.md' "$K" "$oep"
check "kj-po8.3: approve resolves the approval gate and leaves any other gate" bash -c 'bd gate list --json | python3 -c "import json,sys; g=json.load(sys.stdin); assert len(g)==1 and \"converging\" in g[0][\"description\"], g"'
check "kj-po8.3: approve of a bead that does not exist fails" bash -c '! "$0" approve ow-nope' "$K"
key=$(bd create "P1: maps key in .env.local as MAPS_KEY" -t task -l factory:needs-user --silent); bd gate create --blocks "$key" --reason "Waiting on the user: maps key" >/dev/null
real=$(bd create "real maps call" -t task --silent); bd dep add "$real" "$key" >/dev/null
check "kj-po8.3: supply refuses a note that looks like the secret, and changes nothing" bash -c '! "$0" supply "$1" --note "$(printf sk_%s_%s live 0123456789abcdefABCDEF0123)" && test "$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"status\"])")" = open' "$K" "$key"
check "kj-po8.3: supply resolves the gate, closes the input with the note, and unblocks the work behind it" bash -c '"$0" supply "$1" --note "in .env.local" >/dev/null && bd show "$1" --json | python3 -c "import json,sys; d=json.load(sys.stdin)[0]; assert d[\"status\"]==\"closed\" and \"in .env.local\" in d[\"close_reason\"] and d[\"metadata\"][\"supplied_at\"], d" && bd ready --json | grep -q "\"$2\""' "$K" "$key" "$real"
check "kj-po8.3: supply refuses a bead that is not a factory:needs-user input" bash -c '! "$0" supply "$1"' "$K" "$real"
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `true` |\n\n## Git policy\n\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n- Merge: factory; method: merge.\n' > FACTORY.md
git add FACTORY.md && git -c user.name=t -c user.email=t@example.test commit -qm profile && git branch "factory/$oep"
ow=$(bd create "Drop the legacy column" -t decision --parent "$oep" -l factory:decision,factory:one-way --silent); bd gate create --blocks "$ow" --reason "one-way: drops a column" >/dev/null
check "kj-po8.3: ship holds the epic branch while a one-way decision is open" bash -c '"$0" ship --branch "factory/$1" --no-gate --dry-run | grep -q "held: one-way decision $2" && ! "$0" ship --branch "factory/$1" --no-gate --dry-run | grep -q "would: merge"' "$K" "$oep" "$ow"
check "kj-po8.3: release refuses a bead that is not a one-way hold" bash -c '! "$0" release "$1"' "$K" "$real"
check "kj-po8.3: release lifts the hold: gate resolved, decision closed, the ship would merge" bash -c '"$0" release "$1" >/dev/null && bd show "$1" --json | python3 -c "import json,sys; d=json.load(sys.stdin)[0]; assert d[\"status\"]==\"closed\" and d[\"metadata\"][\"released_at\"], d" && test "$(bd gate list --json | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")" = 1 && "$0" ship --branch "factory/$2" --no-gate --dry-run | grep -q "would: merge"' "$K" "$ow" "$oep"
mkdir -p "$WORK/notifybin"; printf '#!/bin/bash\nprintf "%%s|" "$@" > "%s/osascript.args"\n' "$WORK" > "$WORK/notifybin/osascript"; chmod +x "$WORK/notifybin/osascript"
check "kj-po8.3: notify logs the title and message and shows them with osascript" bash -c 'PATH="$0:$PATH" KOUJOU_NOTIFY= KOUJOU_STATE="$1/nstate" "$2" notify "proj: needs you" "maps key — then: koujou supply ow-1" && grep -q "	proj: needs you	maps key — then: koujou supply ow-1$" "$1/nstate/notifications.log" && grep -q "proj: needs you|maps key" "$1/osascript.args"' "$WORK/notifybin" "$WORK" "$K"
printf '#!/bin/bash\nexit 1\n' > "$WORK/notifybin/osascript"
check "kj-po8.3: notify never fails the caller (osascript failing, state not writable)" bash -c 'PATH="$0:$PATH" KOUJOU_STATE="$1/nstate" "$2" notify "t" "m" && touch "$1/afile" && PATH="$0:$PATH" KOUJOU_STATE="$1/afile/x" "$2" notify "t" "m" && test "$(wc -l < "$1/nstate/notifications.log")" -eq 2' "$WORK/notifybin" "$WORK" "$K"

for c in approve supply release; do
  check "kj-7ez: koujou $c with no argument prints its usage line and fails" bash -c 'o=$("$0" "$1" 2>&1); rc=$?; test $rc != 0 && echo "$o" | grep -q "^usage: koujou $1 <"' "$TESTS_DIR/../bin/koujou" $c
done

finish
