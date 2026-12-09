#!/bin/bash
# p2-plancheck: `koujou plan-check <epic>` refuses a plan for each thing a run would later fail on because of the plan
# itself, warns when the profile has no Task check, and `koujou approve` stamps nothing for a plan it refuses; the static
# check reads a command with a hyphen. One small project, made once: a profile with a Test map, a few work orders and
# one graph of beads (a single bd call) in which every epic holds one kind of plan. A check reads one epic and changes
# none of them, so no check leans on another; the two that run `koujou approve` come last.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
sleeping() { [ -n "$1" ] && ps -o command= -p "$1" 2>/dev/null | grep -q '^sleep 900'; }   # sleeping <pid>: the sleep a hung command started still runs
trap 'p="$(cat "$WORK/slow.pid" 2>/dev/null)"; sleeping "$p" && kill "$p"; rm -rf "$WORK"' EXIT   # if a broken koujou left it running
P="$WORK/plan"; mkdir -p "$P" && cd "$P" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pc >/dev/null 2>&1 || exit 1
git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
git worktree add -q -b factory/pc-wt "$WORK/plan-epic" || exit 1   # an epic branch's worktree: where a headless pass writes its plan
profile() { # profile <the Test map's rows>: the project's FACTORY.md, with a Task check
  printf '%s\n' '# Factory profile' '' '## Commands' '' '| Purpose | Command |' '|---|---|' '| Gate | `true` |' '| Task check | `true` |' '' \
    '## Test map' '' '| Module | Exercise it through | Its state lives in | Cross-check, read-only | Access |' '|---|---|---|---|---|' "$@" '' \
    '## Limits' '' '- `max_rebases`: 3' > "$P/FACTORY.md"
}
ROWS=('| the app (`src/`) | the API, with `curl` | memory | none | local: yes |'
      '| the importer (`tools/import.py`, `tools/lib`) | `python3 tools/import.py` | `data/import.json` | `cat data/import.json` | local: yes |')
profile "${ROWS[@]}"
order() { # order <file> <a line of its prerequisites table>...: a draft of a work order's requirements (or a pass's intake)
  local f="$1"; shift; mkdir -p "$(dirname "$f")"
  printf '%s\n' '---' 'status: draft' '---' '# Requirements' '' '## Prerequisites' '' "$@" '' '## Open questions' '' 'None.' > "$f"
}
HEAD='| # | What | Needed by | Why | Status | If unavailable |'; RULE='|---|---|---|---|---|---|'
order docs/factory/good/requirements.md "$HEAD" "$RULE" \
  '| P1 | A maps key, as `MAPS_KEY` in `.env.local` | R1 | Geocoding | `Provided`: a test call worked | - |' \
  '| P2 | A paid plan | R2 | More calls | `next pass` | Left out of this epic |'
order docs/factory/pre/requirements.md "$HEAD" "$RULE" \
  '| P1 | A maps key | R1 | Geocoding | provided | - |' \
  '| P2 | A mail account | R2 | Sending | pending | A fake sender |' \
  '| P3 | A domain | R3 | Links | next pass | Left out |' \
  '| P4 | A payment account | R4 | Charging | pending | A fake gateway |' \
  '| P5 | An SMS number | R5 | Texts | pending | A fake sender |' \
  '| P6 | A push certificate | R6 | Notifications | pending | A fake sender |'
order docs/factory/lane/requirements.md
order docs/factory/pass-7/intake.md "$HEAD" "$RULE" '| P1 | A test account | all | Signing in | pending | - |'
order "$WORK/plan-epic/docs/factory/wt/requirements.md" '| # | Status | What |' '|---|---|---|' '| P1 | pending | A staging account |' '| P2 | provided | A logo |'
printf '%s\n' '#!/bin/sh' 'exit 0' > run-tests.sh   # not executable: the shell may not run it
python3 - "$WORK" > "$WORK/plan.json" <<'PY'
import json, sys
work, nodes, edges = sys.argv[1], [], []


def bead(i, title, type="task", parent=None, labels=(), after=(), status=None, spec=None, raw=None, **meta):
    """One bead. A list in its metadata is stored as factory-plan stores it, a JSON string; `raw` is stored as given."""
    n = {"key": i, "id": i, "title": title, "type": type, "labels": list(labels),
         "metadata": {**{k: v if isinstance(v, str) else json.dumps(v) for k, v in meta.items()}, **(raw or {})}}
    n.update({k: v for k, v in (("parent_key", parent), ("status", status), ("spec_id", spec)) if v})
    nodes.append(n)
    edges.extend({"from_key": i, "to_key": a, "type": "blocks"} for a in after)


def task(i, lane=None, accept="true", **kw):
    """A task of the epic its id is numbered under (pc-good1 is pc-good's), with a command that runs unless given another."""
    bead(i, "task " + i, parent=i.rstrip("0123456789"), **{k: v for k, v in (("lane", lane), ("accept", accept)) if v}, **kw)


# a plan with nothing wrong, holding what must not be refused
bead("pc-good", "a plan with nothing wrong", "epic", spec="docs/factory/good/requirements.md",
     criteria=[{"text": "A todo can be marked done", "task": "pc-good1"}, {"text": "The list shows its count", "task": "pc-good6"}])
task("pc-good1", ["src/store.js", "test/store*.test.js"])
task("pc-good2", ["src/server.js"], accept='echo "collected 3 items / 3 deselected / 0 selected"; exit 5')   # no test is the task's yet
task("pc-good3", ["src/page.js", "docs/page.md"], accept='echo "not ok 1 - pc-good3: the page lists todos"; exit 1')   # its own tests ran, red
task("pc-good4", ["e2e/*", "playwright.config.js"], labels=["qa"], covers=["pc-good1", "pc-good2", "pc-good3"])
bead("pc-good5", "a one-way decision, held open", "decision", "pc-good", ["factory:one-way"])
task("pc-good6", accept=None, status="closed")   # landed: it owns a criterion and is held to nothing
bead("pc-good7", "an input only the owner has", parent="pc-good", labels=["factory:needs-user"])
bead("pc-good8", "a decision filed as a task", parent="pc-good", labels=["factory:decision"])
bead("pc-good9", "a task moved out for the next pass", parent="pc-good", labels=["factory:deferred"])
bead("pc-good10", "an issue another task covers", parent="pc-good", covered_by="pc-good1")
bead("pc-good11", "an epic under the epic", "epic", "pc-good")
bead("pc-good12", "landed, open until the merge", parent="pc-good", labels=["factory:awaiting-merge"], status="in_progress")
task("pc-good13", accept='echo "Error: No tests found"; exit 1', raw={"lane": ["src/native.js"]})   # a list bd kept as a list

# lanes that can match one file, each two kept apart by a dependency or by shares
bead("pc-apart", "lanes kept apart", "epic")
task("pc-apart1", ["src/a.js"]); task("pc-apart2", ["src/a.js"], after=["pc-apart1"])                   # the later waits on the earlier
task("pc-apart3", ["src/b.js"], after=["pc-apart4"]); task("pc-apart4", ["src/b.js"])                   # the earlier on the later
task("pc-apart5", ["src/c.js"]); task("pc-apart6", ["src/c6.js"], after=["pc-apart5"]); task("pc-apart7", ["src/c.js"], after=["pc-apart6"])   # through a third
task("pc-apart8", ["src/d.js"], shares=["pc-apart9"]); task("pc-apart9", ["src/d.js"])                  # the earlier lists the later
task("pc-apart10", ["src/e.js"]); task("pc-apart11", ["src/e.js"], shares=["pc-apart10"])               # the later lists the earlier

# acceptance commands that do not run
bead("pc-acc", "commands that do not run", "epic")
task("pc-acc1", ["src/acc1.js"], accept="no-such-runner --filter pc-acc1")
task("pc-acc2", ["src/acc2.js"], accept=None)
task("pc-acc3", ["src/acc3.js"], accept='echo "ERROR: file or directory not found: tests/test_acc.py"; echo "no tests ran in 0.01s"; exit 4')
task("pc-acc4", ["src/acc4.js"], accept='echo "runner: error: unrecognized arguments: --filtr"; exit 2')
task("pc-acc5", ["src/acc5.js"], accept="./run-tests.sh pc-acc5")
task("pc-acc6", ["src/acc6.js"], accept='''echo "ENOTDIR: not a directory, open '/tmp/factory-task/pc-acc6/test'"; exit 1''')   # the id only in a path
task("pc-acc7", ["src/acc7.js"], accept="cat trace.txt; exit 3 # pc-acc7")   # the id only in the command, which trace.txt echoes
open("trace.txt", "w").write("+ cat trace.txt; exit 3 # pc-acc7\n")
task("pc-acc8", ["src/acc8.js"], accept=r"""printf 'runner \033[31mfailed\033[0m\n'; printf '%0500d\n' 0; exit 1""")   # a colour code, a line of 500
bead("pc-slow", "a command that never ends", "epic")
task("pc-slow1", ["src/slow.js"], accept=f'sleep 900 >/dev/null 2>&1 & echo $! > "{work}/slow.pid"; wait; echo ended > "{work}/slow.ended"')

# criteria nobody owns
bead("pc-crit", "criteria nobody owns", "epic", criteria=[{"text": "A todo can be deleted", "task": "pc-crit1"},
     {"text": "The list can be filtered", "task": "pc-good1"}, {"text": "The count is shown in a header"}])
task("pc-crit1", ["src/crit.js"])
bead("pc-crix", "criteria no code can read", "epic", criteria="1. deleting works (pc-crit1)")

# tasks with no lane; this plan waits behind an approval gate
bead("pc-lane", "tasks with no lane", "epic", spec="docs/factory/lane/requirements.md")
task("pc-lane1")
task("pc-lane2", "src/lane2.js")   # a path, not a list of globs
task("pc-lane3", ["src/lane3.js"])
task("pc-lane4", raw={"lane": "[]"})   # a list with nothing in it

# lanes that can match one file, and lanes that only look alike
bead("pc-over", "lanes that meet", "epic")
task("pc-over1", ["src/api/server.js"]); task("pc-over2", ["src/api/*.js"])
task("pc-over3", ["src/web/routes/*"]); task("pc-over4", ["src/web/*/todo.js"])
task("pc-over5", ["src/cli/*.js"]); task("pc-over6", ["src/cli/*.css"])
task("pc-over7", ["src/db/schema.sql"]); task("pc-over8", ["src/db/schema.sql.bak"])
task("pc-over9", ["src/q/file?.js"]); task("pc-over10", ["src/q/file1.js"])
task("pc-over11", ["src/s/[ab].js"]); task("pc-over12", ["src/s/a.js"])

# qa tasks
bead("pc-qa", "qa tasks", "epic")
task("pc-qa1", ["src/qa1.js"])
task("pc-qa2", ["e2e/*"], labels=["qa"])
task("pc-qa3", ["e2e-api/*"], labels=["qa"], covers=["pc-good1"])
task("pc-qa4", ["acceptance/*"], labels=["qa"], covers=["pc-qa1"])
task("pc-qa5", ["e2e-self/*"], labels=["qa"], covers=["pc-qa5"])

# lanes and the Test map
bead("pc-map", "lanes and the Test map", "epic")
task("pc-map1", ["tools/import.py"])                       # the file a row names
task("pc-map2", ["tools/lib/csv.py"])                      # under a directory a row names
task("pc-map3", ["tools/export.py"])                       # in no row
task("pc-map4", ["lib/billing.js", "src/map4.js"])         # one of its paths in no row
task("pc-map5", ["src/map5/*", "docs/guide.md", "CHANGES.markdown", "test/map5.test.js"])   # tests and Markdown need none
task("pc-map6", ["data/import.json"])                      # named by a row, but not as its module

# prerequisites: P2 is behind a gate that pc-pre1 waits on. P4's bead is gated and waited on but is no factory:needs-user
# input; nothing of the epic waits on P5's; P6's has no gate
bead("pc-pre", "prerequisites", "epic", spec="docs/factory/pre/requirements.md")
task("pc-pre1", ["src/pre1.js"], after=["pc-p2", "pc-p4", "pc-p6"])
bead("pc-p2", "P2: a mail account, as MAIL_KEY in .env.local", labels=["factory:needs-user"])
bead("pc-p4", "P4: a payment account")
bead("pc-p5", "P5: an SMS number", labels=["factory:needs-user"])
bead("pc-p6", "P6: a push certificate", labels=["factory:needs-user"])
bead("pc-wt", "a plan written on its epic branch", "epic", spec="docs/factory/wt/requirements.md")

bead("pc-none", "a plan with no task", "epic")

# a pass from the backlog: its issues carry its label, its run record holds the run and names the intake
bead("pc-run", "Factory pass 7 (run record)", labels=["factory:pass-7", "factory:run"], spec="docs/factory/pass-7/intake.md")
bead("pc-pass1", "a picked issue", labels=["factory:pass-7"], lane=["src/pass1.js"], accept="true")
bead("pc-pass2", "a picked issue with no lane", labels=["factory:pass-7"], accept="true")
json.dump({"nodes": nodes, "edges": edges}, sys.stdout)
PY
bd create --graph "$WORK/plan.json" >/dev/null 2>&1 || { echo "the fixture's beads were not created" >&2; exit 1; }
for g in "pc-p2:the mail account" "pc-p4:the payment account" "pc-p5:the SMS number" "pc-lane:approve the plan"; do
  bd gate create --blocks "${g%%:*}" --reason "Waiting on the user: ${g#*:}" >/dev/null 2>&1 || exit 1
done

run() { OUT="$("$K" plan-check "$@" 2>&1)"; RC=$?; }   # run <epic> | --label <pass>: plan-check's output and exit status
# said <status or -> <regex>...: the last command ended with that status (- for any), and its output has a line for each
# regex and none for a regex written after a `!`
said() {
  local want="$1" r; shift
  [ "$want" = - ] || [ "$RC" = "$want" ] || return 1
  for r in "$@"; do
    if [ "${r#!}" != "$r" ]; then ! grep -Eq -- "${r#!}" <<<"$OUT" || return 1; else grep -Eq -- "$r" <<<"$OUT" || return 1; fi
  done
}

echo "  a plan with nothing to refuse"
cd "$P"; run pc-good
check "p2-plancheck: a plan with nothing wrong passes, with no refusal and no warning" said 0 "plan check: pc-good passes \(5 tasks checked\)" "!refused" "!warn"
check "p2-plancheck: a command that fails because no test is the task's yet, or because the task's own tests fail, runs" said - "plan check: pc-good " "!refused  pc-good(2|3|13)  "
check "p2-plancheck: a decision, an owner's input, a task moved out or covered, an epic and a landed task are held to nothing" said - "plan check: pc-good " "!refused  pc-good(5|6|7|8|9|10|11|12)  "
check "p2-plancheck: a landed task still owns its criterion" said - "plan check: pc-good " "!names pc-good6"
check "p2-plancheck: a qa task that says what it covers is not refused, nor its lane for having no Test map row" said - "plan check: pc-good " "!refused  pc-good4  "
check "p2-plancheck: a lane bd kept as a list is read like one kept as a JSON string" said - "plan check: pc-good " "!refused  pc-good13  no lane"
check "p2-plancheck: a prerequisite that is provided, or marked for the next pass, is settled however its cell words it" said - "plan check: pc-good " "!prerequisite"
run pc-apart
check "p2-plancheck: two lanes that can match one file are not refused when one task depends on the other, directly or through a third" said - "plan check: pc-apart " "!refused  pc-apart(1|3|5)  its lane"
check "p2-plancheck: two lanes that can match one file are not refused when either task lists the other under shares" said - "plan check: pc-apart " "!refused  pc-apart(8|10)  its lane"
run pc-none
check "p2-plancheck: an epic with no task has nothing to refuse" said 0 "plan check: pc-none passes \(0 tasks checked\)"
wrong_call() {
  run pc-nope; said 2 "no issue pc-nope" || return 1
  run --label factory:pass-99; said 2 "no issue is labelled factory:pass-99" || return 1
  run ""; said 2 "^usage: koujou plan-check <epic-id>" || return 1
  run; said 2 "^usage: koujou plan-check <epic-id>"
}
check "p2-plancheck: an epic or a pass that is not there, or none named, is a wrong call (exit 2): neither a pass nor a refusal" wrong_call

echo "  acceptance commands"
cd "$P"; run pc-acc
check "p2-plancheck: an acceptance command that cannot start is refused" said 1 "refused  pc-acc1  its acceptance command cannot start \(exit 127\).*: no-such-runner --filter pc-acc1"
check "p2-plancheck: a command the shell may not run is refused the same way" said 1 "refused  pc-acc5  its acceptance command cannot start \(exit 126\)"
check "p2-plancheck: a task with no acceptance command is refused" said 1 "refused  pc-acc2  no acceptance command"
check "p2-plancheck: a command that names a missing file is refused, though its runner goes on to say no tests ran" said 1 "refused  pc-acc3  its acceptance command cannot start \(exit 4\)" "file or directory not found: tests/test_acc.py"
check "p2-plancheck: a command that fails before any test ran is refused, with what it printed" said 1 "refused  pc-acc4  its acceptance command fails before any test ran \(exit 2\)" "unrecognized arguments: --filtr"
check "p2-plancheck: a task's id in a path, or in the command echoed back, is no test of the task: the command is refused" said 1 "refused  pc-acc6  its acceptance command fails before any test ran \(exit 1\)" "refused  pc-acc7  its acceptance command fails before any test ran \(exit 3\)"
check "p2-plancheck: what a refused command printed is shown fit for a terminal: no control character, no line of any length" said 1 "refused  pc-acc8  " "runner \?\[31mfailed\?\[0m" "!$(printf '\033')" "0{200} …" "!0{201}"
OUT="$(KOUJOU_PLAN_CHECK_SECONDS=soon "$K" plan-check pc-crit 2>&1)"; RC=$?
check "p2-plancheck: a limit that is no number is taken for none set: the commands are run all the same" said 1 "with 2 to put right" "!Traceback"
# The command sleeps far longer than any wait below, so what is seen depends on the limit alone, never on the machine.
OUT="$(KOUJOU_PLAN_CHECK_SECONDS=2 "$K" plan-check pc-slow 2>&1)"; RC=$?
check "p2-plancheck: an acceptance command that never ends is refused at the limit" said 1 "refused  pc-slow1  its acceptance command did not end within 2 s"
ended() { # its shell never got past the wait, and the sleep it started is gone (killed before it wrote the pid, it started none)
  said 1 "did not end within" && [ ! -e "$WORK/slow.ended" ] || return 1
  local pid end=$((SECONDS + 300)); pid="$(cat "$WORK/slow.pid" 2>/dev/null)"
  while sleeping "$pid"; do [ $SECONDS -lt $end ] || return 1; sleep 0.2; done   # 300 s only stops a hang
}
check "p2-plancheck: at the limit the command and all it started are ended, none left running" ended

echo "  criteria and lanes"
cd "$P"; run pc-crit
check "p2-plancheck: a criterion with no task is refused" said 1 'refused  pc-crit  the criterion "The count is shown in a header" names no task'
check "p2-plancheck: a criterion that names a bead which is no task of the epic is refused, and one a task owns is not" said 1 'refused  pc-crit  the criterion "The list can be filtered" names pc-good1, which is not a task of pc-crit' "!A todo can be deleted" "with 2 to put right"
run pc-crix
check "p2-plancheck: criteria no code can read are refused" said 1 "refused  pc-crix  its criteria .* are not a JSON list"
run pc-lane
check "p2-plancheck: a task with no lane is refused" said 1 "refused  pc-lane1  no lane"
check "p2-plancheck: a lane that is not a list of globs, or an empty one, is no lane, and a task that has one is not refused" said 1 "refused  pc-lane2  no lane" "refused  pc-lane4  no lane" "!pc-lane3" "with 3 to put right"
run pc-over
check "p2-plancheck: two lanes that can match one file with neither dependency nor shares are refused" said 1 "refused  pc-over1  its lane and pc-over2's can match the same file \(src/api/server.js and src/api/\*.js\)"
check "p2-plancheck: two globs that can both match a file the repository does not have yet are refused" said 1 "refused  pc-over3  its lane and pc-over4's can match the same file \(src/web/routes/\* and src/web/\*/todo.js\)"
check "p2-plancheck: a ? and a [set] in a lane are read as fnmatch reads them" said 1 "refused  pc-over10  its lane and pc-over9's can match the same file" "refused  pc-over11  its lane and pc-over12's can match the same file"
check "p2-plancheck: lanes that share a directory, or the start of a name, and can match no one file are not refused" said 1 "with 4 to put right" "!pc-over[5-8]"
run pc-qa
check "p2-plancheck: a qa task that covers nothing is refused" said 1 "refused  pc-qa2  a qa task says what it covers"
check "p2-plancheck: a qa task that covers itself, or a bead which is no task of the epic, is refused, and one that covers a task is not" said 1 "refused  pc-qa3  it covers pc-good1, which is not another task of pc-qa" "refused  pc-qa5  it covers pc-qa5, which is not another task of pc-qa" "!refused  pc-qa4  " "with 3 to put right"

echo "  the profile and the work order"
cd "$P"; run pc-map
check "p2-plancheck: a lane with no Test map row is refused" said 1 "refused  pc-map3  no row of the profile's Test map names tools/export.py"
check "p2-plancheck: a lane is refused for the paths no row names, not for the ones a row does" said 1 "refused  pc-map4  no row of the profile's Test map names lib/billing.js: "
check "p2-plancheck: a path a row names outside its Module cell has no row" said 1 "refused  pc-map6  no row of the profile's Test map names data/import.json"
check "p2-plancheck: a file a row names, a path under a directory it names, tests and Markdown are not refused" said 1 "with 3 to put right" "!pc-map[125]"
profile '| `<name, and its paths>` | `<web UI at /…, API route, CLI command>` | `<table, bucket, file>` | `<the command that reads it back>` | `<local: yes>` |'; run pc-map
check "p2-plancheck: a Test map that is still the template's placeholder names nothing, so every path lacks a row" said 1 "refused  pc-map1  no row" "refused  pc-map2  no row" "with 6 to put right"
rm FACTORY.md; run pc-map
check "p2-plancheck: with no FACTORY.md it warns that there is no Test map, and refuses no lane for it" said 0 "warn     no FACTORY.md found" "plan check: pc-map passes" "!refused"
profile "${ROWS[@]}"; grep -v '^| Task check |' FACTORY.md > "$WORK/no-task-check.md" && cp "$WORK/no-task-check.md" FACTORY.md; run pc-good
check "p2-plancheck: it warns when the profile has no Task check, and still passes the plan" said 0 "warn     the profile has no Task check row" "plan check: pc-good passes"
profile "${ROWS[@]}"; run pc-pre
check "p2-plancheck: a prerequisite neither provided, gated nor marked for the next pass is refused" said 1 "refused  pc-pre  prerequisite P4 \(A payment account\) in requirements.md is pending"
check "p2-plancheck: a gate no task of the epic waits on, and an input with no gate, settle no prerequisite" said 1 "prerequisite P5 " "prerequisite P6 "
check "p2-plancheck: a prerequisite behind an open gate on an owner's input that a task waits on is settled, like one provided or marked" said 1 "with 3 to put right" "!prerequisite P[123] "
run pc-wt
check "p2-plancheck: the prerequisites are read from the epic branch's worktree, by their table's own header" said 1 "refused  pc-wt  prerequisite P1 \(A staging account\) in requirements.md is pending" "!prerequisite P2" "with 1 to put right"
run --label factory:pass-7
check "p2-plancheck: a pass is checked through its label: its issues and its intake, not its run record" said 1 "refused  pc-pass2  no lane" "prerequisite P1 \(A test account\) in intake.md is pending" "!refused  pc-(run|pass1)  " "with 2 to put right"
run pc-run
check "p2-plancheck: a pass is checked through its run record, as koujou approve names it" said 1 "refused  pc-pass2  no lane" "!refused  pc-(run|pass1)  " "plan check: factory:pass-7 is refused, with 2 to put right"

echo "  koujou approve"
cd "$P"; profile "${ROWS[@]}"; OUT="$("$K" approve pc-lane --note "looks right" 2>&1)"; RC=$?
unapproved() {
  said 1 "refused  pc-lane1  no lane" "not approved: pc-lane" && ! bd show pc-lane --json | grep -q plan_approved_at \
    && grep -qx "status: draft" docs/factory/lane/requirements.md && bd gate list --json | grep -q "approve the plan"
}
check "p2-plancheck: approve leaves a refused plan unapproved: no stamp, its documents as they were, its approval gate shut" unapproved
OUT="$("$K" approve pc-good 2>&1)"; RC=$?
approved() {
  said 0 "plan check: pc-good passes" "^approved pc-good" && bd show pc-good --json | grep -q plan_approved_at \
    && grep -qx "status: approved" docs/factory/good/requirements.md
}
check "p2-plancheck: approve checks the plan first, and stamps one that passes" approved

echo "  the static check reads a command with a hyphen"
cd "$P"; R="$(cd "$TESTS_DIR/.." && pwd)"; C="$WORK/copy"   # check.py takes the checkout it is in as its root: a copy it can spoil
mkdir -p "$C" && (cd "$R" && tar --exclude ./.git --exclude ./.beads --exclude ./lab/workspace -cf - .) | tar -xf - -C "$C"
static() { python3 "$C/tests/static/check.py" 2>&1; }
undocumented() { # as it stands the copy passes; with the command's row gone from the README, its dispatch line is missed there
  static >/dev/null || return 1
  grep -v 'koujou plan-check' "$R/README.md" > "$C/README.md"
  static | grep -qF 'README.md: `koujou plan-check` is implemented but not documented'
}
check "p2-plancheck: the static check reads plan-check from the dispatch: without its README row it fails" undocumented
unknown() { { cat "$R/README.md"; echo 'Then run `koujou plan-chek <epic>`.'; } > "$C/README.md"; static | grep -qF 'README.md: mentions `koujou plan-chek`, which bin/koujou does not implement'; }
check "p2-plancheck: the static check reads a mentioned command whole: an unknown one with a hyphen is named in full" unknown

finish
