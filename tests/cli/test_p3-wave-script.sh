#!/bin/bash
# p3-wave-script: workflows/koujou-wave.js, run under Node by tests/lib/workflow.mjs with bash players for its agents
# (tests/lib/players), against the real `koujou wave` and real beads; and `koujou link` links it where Claude Code
# finds a workflow by name. Node is a need of these checks only: where it is missing they are skipped by name.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
WF="$TESTS_DIR/../workflows/koujou-wave.js"; RUN="$TESTS_DIR/lib/workflow.mjs"
export PLAY="$WORK/play"; mkdir -p "$PLAY"   # what directs the players, and their log (tests/lib/players/play.sh)
# A task's code is its file saying good, with a test named with the task that reads it.
cat > "$PLAY/build.sh" <<'SH'
mkdir -p test && echo good > "$1.txt"
printf 'grep -q good %s.txt && echo "%s passes" || { echo "%s fails"; exit 1; }\n' "$1" "$1" "$1" > "test/$1.sh"
SH
wave() { # wave <name> <args json> [--players <dir>]: run the script on those args; what it returned in $WORK/<name>.json, its agents' starts and ends in $WORK/<name>.events
  local name="$1" args="$2"; shift 2
  timeout 900 node "$RUN" "$WF" --args "$args" --events "$WORK/$name.events" "$@" > "$WORK/$name.json" 2> "$WORK/$name.err"; echo $? > "$WORK/$name.rc"
}
epic() { # epic <title>: an approved epic in progress, on its branch in this checkout; prints the id
  local e; e=$(bd create "$1" -t epic --silent) || return 1
  bd update "$e" -s in_progress --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
  git checkout -qb "factory/$e" && echo "$e"
}
task() { # task <epic> <title> [bd create options]: a task whose test is `sh test/<id>.sh`, red on the epic branch until it is built; prints the id
  local e="$1" title="$2" t; shift 2
  t=$(bd create "$title" -t task --parent "$e" -d d --acceptance "- x" "$@" --silent) || return 1
  bd update "$t" --set-metadata accept="sh test/$t.sh" >/dev/null
  echo bad > "$t.txt" && git add "$t.txt" && git commit -qm "seed $t" && echo "$t"
}
status_of() { bd show "$1" --json | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["status"])'; }
built() { # built <epic> <task>...: each task is closed, and its code is on the epic branch
  local e="$1" t; shift
  for t in "$@"; do [[ "$(status_of "$t")" == closed && "$(git show "factory/$e:$t.txt")" == good ]] || return 1; done
}
# see <check> <wave name> ...: one reading of a wave's return, its events and the players' log
cat > "$WORK/see.py" <<'PY'
import json, re, sys
W, check, name, *more = sys.argv[1:]
assert open(f"{W}/{name}.rc").read().strip() == "0", open(f"{W}/{name}.err").read()
out = json.load(open(f"{W}/{name}.json"))
ev = [json.loads(l) for l in open(f"{W}/{name}.events")]
log = open(f"{W}/play/log").read().splitlines() if check in ("order", "hold", "again") else []
slot = lambda e: e["label"].split(":")[0]                       # "slot 2: build" and "slot 2: review <task>" are slot 2's
outcome = lambda e: (e["result"] or {}).get("outcome", "died")
saw = [(r["task"], r["outcome"]) for r in out["result"]]
kinds = [o for _, o in saw]
at = lambda pattern: next(i for i, l in enumerate(log) if re.match(pattern, l))
after = lambda i, s: next((j for j in range(i + 1, len(ev)) if ev[j]["ev"] == "start" and slot(ev[j]) == s), None)

if check == "landed":      # landed <task>...: the script saw each land
    assert all((t, "landed") in saw for t in more), saw
elif check == "order":     # order <first> <behind>: the task behind was taken only once the first had landed
    assert at(rf'report {more[0]} .*"landed": true') < at(rf'take .*"id": "{more[1]}"'), log
elif check == "peak":      # peak <n>: that many agents were alive at once, and never more
    alive = peak = 0
    for e in ev:
        alive += 1 if e["ev"] == "start" else -1
        peak = max(peak, alive)
    assert peak == int(more[0]) == out["peak"], (peak, out["peak"])
elif check == "waits":     # waits <most agents>: a slot told to wait asked again only after another slot's agent returned
    again = 0
    for i, e in enumerate(ev):
        if e["ev"] == "end" and outcome(e) == "wait":
            j = after(i, slot(e))
            if j is not None:
                again += 1
                assert any(x["ev"] == "end" and slot(x) != slot(e) for x in ev[i + 1:j]), ev[i:j + 1]
    assert again >= 1 and out["agents"] <= int(more[0]), (again, out["agents"], saw)
elif check == "ends":      # ends <outcome> <slots> <times>: each slot's last agent returned that, and it was returned that often in all
    last = {}
    for e in ev:
        if e["ev"] == "end":
            last[slot(e)] = outcome(e)
    assert len(last) == int(more[1]) and set(last.values()) == {more[0]} and kinds.count(more[0]) == int(more[2]), (last, saw)
elif check == "hold":      # hold <task>: its builder returned hold, the same slot then started its reviewer, whose verdict landed it
    i = next(i for i, e in enumerate(ev) if e["ev"] == "end" and ((e["result"] or {}).get("task"), outcome(e)) == (more[0], "hold"))
    assert (ev[i]["agentType"], ev[i]["phase"]) == ("factory-builder", "Build"), ev[i]
    nxt = ev[after(i, slot(ev[i]))]
    assert (nxt["agentType"], nxt["phase"]) == ("factory-reviewer", "Review") and more[0] in nxt["label"], nxt
    at(rf'verdict {more[0]} .*"landed": true')
    assert (more[0], "landed") in saw, saw
elif check == "dead":      # dead <task>: one agent died; the wave went on, and the next agent of its slot landed its task
    i = next(i for i, e in enumerate(ev) if e["ev"] == "end" and e["result"] is None)
    j = after(i, slot(ev[i]))
    assert j is not None and kinds.count("died") == 1, saw
    assert next(e for e in ev[j:] if e["ev"] == "end" and e["n"] == ev[j]["n"])["result"] == {"task": more[0], "outcome": "landed"}, ev
elif check == "again":     # again <task>: taken a second time, as begun
    takes = [l for l in log if re.match(rf'take .*"id": "{more[0]}"', l)]
    assert len(takes) == 2 and '"continue": false' in takes[0] and '"continue": true' in takes[1], takes
else:
    sys.exit(f"see.py: no check {check}")
PY
see() { python3 "$WORK/see.py" "$WORK" "$@"; }

echo "  koujou link"
HOME="$WORK/home" koujou link > "$WORK/link.out" 2>&1
check "p3-wave-script: koujou link links the workflow into ~/.claude/workflows" bash -c 'test -L "$1" && test "$1" -ef "$2"' _ "$WORK/home/.claude/workflows/koujou-wave.js" "$WF"

# What the script may not grow into: a plan, or a decision. It keeps loops asking, with the tool's agent and log alone.
check "p3-wave-script: the script stays under 60 lines and calls only agent and log of the tool" bash -c '
  test "$(wc -l < "$1")" -lt 60 && grep -q "agent(" "$1" && grep -q "log(" "$1" &&
  ! grep -Eq "(^|[^.[:alnum:]_])(parallel|pipeline|phase|workflow|budget)[[:space:]]*[(.]" "$1"' _ "$WF"

if ! command -v node >/dev/null 2>&1; then
  grep -o 'check "p3-wave-script: [^"]*"' "$0" | grep -v -e 'koujou link links' -e 'under 60 lines' | sed -e 's/^check "/    skip  /' -e 's/"$/ (node is not installed)/'
  finish; exit
fi

echo "  the script, with no tracker"
check "p3-wave-script: the script parses and its meta is a literal with the name koujou-wave" bash -c 'node "$1" "$2" --meta | python3 -c "
import json, sys
m = json.load(sys.stdin)
assert m[\"name\"] == \"koujou-wave\" and m[\"description\"] and [p[\"title\"] for p in m[\"phases\"]] == [\"Build\", \"Review\"], m"' _ "$RUN" "$WF"
sed 's/name: .koujou-wave.,/name: NAME,/' "$WF" > "$WORK/impure.js"
check "p3-wave-script: …and a meta that names a variable is refused, as the tool refuses it" bash -c 'node "$1" "$2" --meta 2>&1 | grep -q "not a pure literal"' _ "$RUN" "$WORK/impure.js"
mkdir -p "$WORK/dying" && echo 'cat > /dev/null' > "$WORK/dying/factory-builder.sh"   # an agent that returns nothing
wave dying '{"epic": "none", "slots": 2, "wave": "none"}' --players "$WORK/dying"
check "p3-wave-script: a slot whose agents die twice running ends: two slots, four agents, and the script returns" see ends dying died 2 4

command -v bd >/dev/null 2>&1 || { echo "  skip  bd (beads) is not installed"; finish; exit; }
echo "  three tasks, two of them ready, two slots"
R="$WORK/pw"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pw >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '## Commands\n\n| Purpose | Command |\n|---|---|\n| Fast gate | `test ! -e broken.flag` |\n' > FACTORY.md
git add -A && git commit -qm base
E=$(epic "a wave of three"); A=$(task "$E" "ready"); B=$(task "$E" "ready too"); C=$(task "$E" "behind the first"); bd dep add "$C" "$A" >/dev/null
# The first is handed in only once the other slot has been told to wait: by then the second has landed and its slot
# has asked again, so the third can start on nothing but the first's landing, and a slot that spins shows.
echo '^take \{"wait"' > "$PLAY/after-$A"
wave three "$(koujou wave args "$E" --slots 2)"
check "p3-wave-script: with three tasks, two ready and one behind the first, and two slots, all three land" built "$E" "$A" "$B" "$C"
check "p3-wave-script: …and the script returns each as landed" see landed three "$A" "$B" "$C"
check "p3-wave-script: …and the third starts only after the first has landed" see order three "$A" "$C"
check "p3-wave-script: no more than slots agents run at once: two side by side, never three" see peak three 2
check "p3-wave-script: a slot that gets wait asks again after another slot's agent returns, and does not spin" see waits three 7
check "p3-wave-script: done ends the loops: each slot's last agent returned it" see ends three done 2 2

echo "  a wave id that is not the epic's"
wave stale "{\"epic\": \"$E\", \"slots\": 3, \"wave\": \"w-gone\"}"
check "p3-wave-script: stop ends the loops: three slots, three agents, one turn each" see ends stale stop 3 3

echo "  a task held for review, and an agent that dies"
F=$(epic "a wave of two"); H=$(task "$F" "held for review" -l review); D=$(task "$F" "its builder dies"); touch "$PLAY/die-$D"
wave held "$(koujou wave args "$F" --slots 2)"
check "p3-wave-script: a hold starts the reviewer, and its verdict lands the task" see hold held "$H"
check "p3-wave-script: …and the task is closed, its code on the epic branch" built "$F" "$H"
check "p3-wave-script: a player that returns nothing (a dead agent) does not end the wave: its slot asks again and lands its task" see dead held "$D"
check "p3-wave-script: …and its task is taken again, as it stood" see again held "$D"
check "p3-wave-script: …and is closed, its code on the epic branch" built "$F" "$D"
check "p3-wave-script: …and the wave ends on done" see ends held done 2 2
finish
