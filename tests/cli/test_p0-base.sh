#!/bin/bash
# p0-base: the record's one writer (append_list under the project's lock), the holder of a run for a branch or a bead,
# flock, tree_of, and the commands gate, close and defer dispatched to their helpers.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
LIB="$TESTS_DIR/../bin"
py() { PYTHONPATH="$LIB" python3 -c "$@"; }   # py '<code>' [args]: koujou_lib in this project, args in sys.argv[1:]
R="$WORK/rec"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix rb >/dev/null 2>&1
git -c user.name=t -c user.email=t@t.invalid commit -q --allow-empty -m init
E=$(bd create "an epic" -t epic --silent); T=$(bd create "a task" -t task --parent "$E" --silent)
S=$(bd create "a subtask" -t task --parent "$T" --silent)
RUN=$(bd create "pass 1 run record" -t task -l factory:run -l factory:pass-1 --silent)
P=$(bd create "a pass task" -t task -l factory:pass-1 --silent)
D=$(bd create "a direct change" -t task -l factory:direct --silent)
L=$(bd create "a direct epic" -t epic --silent); bd update "$L" --set-metadata lane=direct >/dev/null
O=$(bd create "an orphan task" -t task --silent)

echo "  append_list"
check "p0-base: eight processes appending at once lose no entry" bash -c '
  for i in 1 2 3 4 5 6 7 8; do PYTHONPATH="$1" python3 -c "import sys, koujou_lib as l
for j in range(3): assert l.append_list(sys.argv[1], \"check_log\", {\"p\": int(sys.argv[2]), \"j\": j})" "$0" "$i" & done; wait
  PYTHONPATH="$1" python3 -c "import json, sys, koujou_lib as l
got = json.loads(l.meta(l.bd(\"show\", sys.argv[1])[0])[\"check_log\"])
assert sorted((e[\"p\"], e[\"j\"]) for e in got) == [(p, j) for p in range(1, 9) for j in range(3)], got" "$0"' "$E" "$LIB"
bd update "$T" --set-metadata "waits=$(python3 -c 'import json; print(json.dumps([{"n": i} for i in range(500)]))')" >/dev/null
check "p0-base: a list keeps its newest 500" py 'import json, sys, koujou_lib as l
assert l.append_list(sys.argv[1], "waits", {"n": 500})
got = json.loads(l.meta(l.bd("show", sys.argv[1])[0])["waits"])
assert [e["n"] for e in got] == list(range(1, 501)), got[:3]' "$T"
bd update "$S" --set-metadata asks=garbage >/dev/null
check "p0-base: a key that holds no list counts as empty" py 'import json, sys, koujou_lib as l
assert l.append_list(sys.argv[1], "asks", {"a": 1})
assert json.loads(l.meta(l.bd("show", sys.argv[1])[0])["asks"]) == [{"a": 1}]' "$S"
check "p0-base: a failed write returns False and raises nothing" py 'import koujou_lib as l
assert l.append_list("rb-nosuch", "asks", {"a": 1}) is False'
check "p0-base: the project's state is the same from a worktree of it" bash -c 'git worktree add -q "$1/rec-wt" -b side >/dev/null 2>&1 &&
  a=$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.project_state())") && b=$(cd "$1/rec-wt" && PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.project_state())") &&
  [ "$a" = "$b" ] && [ -d "$a" ] && case "$a" in "$KOUJOU_STATE"/*) ;; *) false;; esac' "$LIB" "$WORK"

check "p0-base: repositories that share one tracker through BEADS_DIR take one lock, named after it" bash -c 'mkdir -p "$1/r1" "$1/r2" && git -C "$1/r1" init -q && git -C "$1/r2" init -q &&
  a=$(cd "$1/r1" && BEADS_DIR="$0/.beads" PYTHONPATH="$2" python3 -c "import koujou_lib as l; print(l.record_lock())") && b=$(cd "$1/r2" && BEADS_DIR="$0/.beads" PYTHONPATH="$2" python3 -c "import koujou_lib as l; print(l.record_lock())") &&
  c=$(cd "$1/r1" && env -u BEADS_DIR PYTHONPATH="$2" python3 -c "import koujou_lib as l; print(l.record_lock())") &&
  [ "$a" = "$b" ] && [ "$a" != "$c" ] && [ "$(basename "$a")" = "$(python3 -c "import hashlib, os, sys; print(hashlib.sha1(os.path.realpath(sys.argv[1]).encode()).hexdigest()[:12])" "$0/.beads").lock" ]' "$R" "$WORK" "$LIB"
check "p0-base: a repository with its own .beads and no BEADS_DIR locks one named after that" bash -c 'a=$(cd "$1/rec-wt" && env -u BEADS_DIR PYTHONPATH="$2" python3 -c "import koujou_lib as l; print(l.record_lock())") &&
  [ "$(basename "$a")" = "$(python3 -c "import hashlib, os, sys; print(hashlib.sha1(os.path.realpath(sys.argv[1]).encode()).hexdigest()[:12])" "$0/.beads").lock" ] && case "$a" in "$KOUJOU_STATE"/*) ;; *) false;; esac' "$R" "$WORK" "$LIB"

echo "  log_check, log_wait, log_ask"
check "p0-base: log_check writes the contract's entry, seconds to one decimal, no empty field" py 'import json, sys, koujou_lib as l
assert l.log_check(sys.argv[1], "gate", "abc", "pass", 12.345, "builder")
e = json.loads(l.meta(l.bd("show", sys.argv[1])[0])["check_log"])[-1]
assert set(e) == {"at", "kind", "tree", "result", "seconds", "who"} and e["seconds"] == 12.3 and l.ts(e["at"]), e' "$O"
check "p0-base: log_wait and log_ask write onto waits and asks" py 'import json, sys, koujou_lib as l
assert l.log_wait(sys.argv[1], "landing-lock", "2026-12-03T00:00:00Z", "2026-12-03T00:00:05Z", id="rb-1")
assert l.log_ask(sys.argv[1], "approval", "PARK", sys.argv[1])
m = l.meta(l.bd("show", sys.argv[1])[0])
assert json.loads(m["waits"]) == [{"kind": "landing-lock", "start": "2026-12-03T00:00:00Z", "end": "2026-12-03T00:00:05Z", "id": "rb-1"}], m
a = json.loads(m["asks"])[0]; assert (a["clause"], a["marker"], a["arg"]) == ("approval", "PARK", sys.argv[1]) and "at" in a, a' "$P"
check "p0-base: a holder of None logs nothing and calls no tracker" env PATH="$WORK/nobd" PYTHONPATH="$LIB" "$(command -v python3)" -c 'import koujou_lib as l
assert l.log_check(None, "gate", None, "pass", 1, "session") is False and l.log_wait(None, "ci", "a", "b") is False and l.log_ask(None, "none", "STOP", "") is False'

echo "  holder_of"
H() { py 'import sys, koujou_lib as l; print(l.holder_of(sys.argv[1]))' "$1"; }
export LIB; export -f py H   # for the checks' bash -c
check "p0-base: the holder of a task branch is its epic" bash -c '[ "$(H "factory-task/$0")" = "$1" ] && [ "$(H "$0")" = "$1" ]' "$T" "$E"
check "p0-base: …and of a subtask, the epic above its task" bash -c '[ "$(H "factory-task/$0")" = "$1" ]' "$S" "$E"
check "p0-base: the holder of a pass is its run record" bash -c '[ "$(H factory/pass-1)" = "$1" ] && [ "$(H "factory-task/$0")" = "$1" ] && [ "$(H "$0")" = "$1" ] && [ "$(H "$1")" = "$1" ]' "$P" "$RUN"
check "p0-base: the holder of an epic branch or an epic id is the epic" bash -c '[ "$(H "factory/$0")" = "$0" ] && [ "$(H "$0")" = "$0" ] && [ "$(H "refs/heads/factory/$0")" = "$0" ]' "$E"
check "p0-base: the holder of a Direct branch or bead is that bead" bash -c '[ "$(H "direct/$0")" = "$0" ] && [ "$(H "$0")" = "$0" ] && [ "$(H "$1")" = "$1" ]' "$D" "$L"
check "p0-base: no holder for an unknown bead, a task with no epic, or a pass with no run record" bash -c '[ "$(H rb-nosuch)" = None ] && [ "$(H "$0")" = None ] && [ "$(H factory/pass-9)" = None ] && [ "$(H main)" = None ]' "$O"
mkdir -p "$WORK/countbd"   # a bd that logs each call, then runs the bd of the PATH as it was (a stand-in included)
printf '#!/bin/bash\necho "$1" >> "%s/bd.calls"\nPATH="%s" exec bd "$@"\n' "$WORK" "$PATH" > "$WORK/countbd/bd"; chmod +x "$WORK/countbd/bd"
check "p0-base: holder_of reads the tracker once, and not at all when given the issues" bash -c 'rm -f "$1/bd.calls"
  PATH="$1/countbd:$PATH" PYTHONPATH="$2" python3 -c "import sys, koujou_lib as l; assert l.holder_of(\"factory-task/\" + sys.argv[1]) is not None" "$0" &&
  [ "$(cat "$1/bd.calls")" = export ] && rm -f "$1/bd.calls" &&
  PATH="$1/countbd:$PATH" PYTHONPATH="$2" python3 -c "import sys, koujou_lib as l; assert l.holder_of(\"x\", issues={}) is None" && test ! -e "$1/bd.calls"' "$T" "$WORK" "$LIB"

echo "  flock, tree_of, profile_command"
check "p0-base: flock makes its directory and holds others off until it is let go" py 'import subprocess, sys, time, koujou_lib as l
p = sys.argv[1] + "/locks/a/x.lock"
with l.flock(p):
    c = subprocess.Popen([sys.executable, "-c", "import sys, koujou_lib as l\nwith l.flock(sys.argv[1]): print(\"got\")", p], stdout=subprocess.PIPE, text=True)
    time.sleep(0.5); assert c.poll() is None
assert c.communicate(timeout=10)[0].strip() == "got"' "$WORK"
check "p0-base: tree_of is HEAD's tree, and None outside a repository" bash -c '[ "$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.tree_of())")" = "$(git rev-parse "HEAD^{tree}")" ] &&
  [ "$(PYTHONPATH="$0" python3 -c "import sys, koujou_lib as l; print(l.tree_of(sys.argv[1]))" "$1")" = None ]' "$LIB" "$(mktemp -d "$WORK/norepo.XXXX")"
check "p0-base: profile_command with first takes the row's first code, one word or not" py 'import koujou_lib as l
t = "| Gate | `tests/run.sh` (everything); CI also runs `tests/run.sh setups` |\n| Fast gate | none (`x y`) |\n"
assert l.profile_command("Gate", t, first=True) == "tests/run.sh" and l.profile_command("Gate", t) == "tests/run.sh setups"
assert l.profile_command("Fast gate", t, first=True) is None'

echo "  the new commands"
check "p0-base: koujou with no command lists gate, close and defer" bash -c 'o=$(koujou) && for c in gate close defer; do echo "$o" | grep -q "^  koujou $c " || exit 1; done'
finish
