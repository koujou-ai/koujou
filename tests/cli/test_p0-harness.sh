#!/bin/bash
# p0-harness: tests/run.sh cli runs every tests/cli/test_*.sh; a file gets its setup from tests/lib/cli.sh; the suite runs
# where the machine has no GNU timeout or has binary git hooks, through the stand-ins of tests/lib/shim.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
H="$TESTS_DIR/lib/shim/env.sh"
co() { # co <dir>: a checkout holding this tests/run.sh and tests/lib, a koujou stub, and no test file
  rm -rf "$1"; mkdir -p "$1/tests/cli" "$1/bin" && cp "$TESTS_DIR/run.sh" "$1/tests/" && cp -R "$TESTS_DIR/lib" "$1/tests/"
  printf '#!/bin/bash\n' > "$1/bin/koujou"; chmod +x "$1/bin/koujou"
}
tf() { # tf <checkout> <name> <body>: tests/cli/test_<name>.sh, sourcing expect.sh, the body, then finish
  printf '. "$(dirname "$0")/../lib/expect.sh"\n%s\nfinish\n' "$3" > "$1/tests/cli/test_$2.sh"
}
plain_path() { # the PATH without stand-ins (this suite's, or a runner's like them): a directory whose bd or timeout is a script goes
  local d out= IFS=:
  for d in $PATH; do
    [[ -f $d/bd && "$(head -c2 "$d/bd" | LC_ALL=C tr -d '\0')" == '#!' ]] && continue
    [[ -f $d/timeout && "$(head -c2 "$d/timeout" | LC_ALL=C tr -d '\0')" == '#!' ]] && continue
    out="${out:+$out:}$d"
  done
  echo "$out"
}

echo "  tests/run.sh cli runs every file"
C="$WORK/co"; co "$C"
tf "$C" a 'check "alpha one" true'; tf "$C" b 'check "beta one" true'
check "p0-harness: tests/run.sh cli runs a second test file" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(bash "$0/tests/run.sh" cli) && echo "$o" | grep -q "ok    alpha one" && echo "$o" | grep -q "ok    beta one"' "$C"
tf "$C" a 'check "alpha one" false'
check "p0-harness: one failing file fails the run, and the file after it still runs" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(bash "$0/tests/run.sh" cli); [ $? != 0 ] && echo "$o" | grep -q "FAIL  alpha one" && echo "$o" | grep -q "ok    beta one" && [ "$(echo "$o" | tail -1)" = FAIL ]' "$C"
tf "$C" a 'check "alpha one" test "$DO_NOT_TRACK" = 1'
check "p0-harness: tests/run.sh sets DO_NOT_TRACK=1 for every file" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(env -u DO_NOT_TRACK bash "$0/tests/run.sh" cli) && echo "$o" | grep -q "ok    alpha one"' "$C"

echo "  KOUJOU_CHECK across files"
C2="$WORK/co2"; co "$C2"
tf "$C2" a 'check "alpha one" true; check "alpha two" true'; tf "$C2" b 'check "beta one" true'
tf "$C2" c "touch \"$WORK/c-ran\"; check \"gamma one\" true"
check "p0-harness: KOUJOU_CHECK picks checks across files" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(KOUJOU_CHECK="one$" bash "$0/tests/run.sh" cli) && echo "$o" | grep -q "ok    alpha one" && echo "$o" | grep -q "ok    beta one" && ! echo "$o" | grep -q "alpha two"' "$C2"
check "p0-harness: a file with no check matching KOUJOU_CHECK is not started" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; rm -f "$1"; KOUJOU_CHECK="^(alpha|beta)" bash "$0/tests/run.sh" cli >/dev/null && test ! -e "$1" && bash "$0/tests/run.sh" cli >/dev/null && test -e "$1"' "$C2" "$WORK/c-ran"
tf "$C2" d 'n="delta one"; check "$n" true'
check "p0-harness: a file whose check names are built at run time still runs under KOUJOU_CHECK" bash -c 'unset KOUJOU_ALL_SECTIONS; KOUJOU_CHECK="^delta" bash "$0/tests/run.sh" cli | grep -q "ok    delta one"' "$C2"

echo "  tests/run.sh cli runs files side by side"
C6="$WORK/co6"; co "$C6"
# Two files that meet: each says it runs, then waits to see the other say so, and its check passes only if it did. So
# the run passes only when the two ran at once, on a machine of any speed; the seconds a run takes say that only on a
# fast one. A file that ran alone gives up after 300 s, which only stops a hang.
meets() { # meets <letter> <the other's letter> <check name>: test_<letter>.sh, which prints <letter>1, meets the other, prints <letter>2
  tf "$C6" "$1" "echo ${1}1; touch \"$C6/$1.on\"; end=\$((SECONDS + 300)); until [ -e \"$C6/$2.on\" ] || [ \$SECONDS -ge \$end ]; do sleep 0.1; done; echo ${1}2; check \"$3\" test -e \"$C6/$2.on\""
}
meets a b alpha; meets b a beta
cat > "$WORK/jobs.sh" <<'SH'
unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS   # jobs.sh <checkout> <jobs>: the cli tier's output in <checkout>/out, its seconds in /took
s=$SECONDS; KOUJOU_JOBS=$2 bash "$1/tests/run.sh" cli > "$1/out"; rc=$?; echo $((SECONDS - s)) > "$1/took"; exit $rc
SH
check "p0-harness: with KOUJOU_JOBS=2 two files run at once (the run takes less than the sum of their times)" bash -c 'rm -f "$0"/a.on "$0"/b.on; bash "$1" "$0" 2' "$C6" "$WORK/jobs.sh"
check "p0-harness: each file's output is printed whole and in the files' order" bash -c '[ "$(grep -E "^(cli test_|a[12]|b[12]|    ok)" "$0/out" | tr "\n" " ")" = "cli test_a.sh a1 a2     ok    alpha cli test_b.sh b1 b2     ok    beta " ]' "$C6"
check "p0-harness: the time each file took is printed, one line a file" bash -c 'grep -qE "^ +[0-9]+ s  test_a\.sh$" "$0/out" && grep -qE "^ +[0-9]+ s  test_b\.sh$" "$0/out" && [ "$(tail -1 "$0/out")" = PASS ]' "$C6"
# One after another the two take at least the sum of their sleeps, however slow the machine: a lower bound.
tf "$C6" a 'echo a1; sleep 3; echo a2; check "alpha" true'; tf "$C6" b 'echo b1; sleep 3; echo b2; check "beta" true'
check "p0-harness: with KOUJOU_JOBS=1 the files run one after another" bash -c 'bash "$1" "$0" 1 && [ "$(cat "$0/took")" -ge 6 ]' "$C6" "$WORK/jobs.sh"
tf "$C6" a 'echo a1; sleep 1; check "alpha" false'
check "p0-harness: side by side, a failing file fails the run and the other file's output is still there" bash -c '! bash "$1" "$0" 2 && grep -q "FAIL  alpha" "$0/out" && grep -q "^b2$" "$0/out" && grep -q "ok    beta" "$0/out" && [ "$(tail -1 "$0/out")" = FAIL ]' "$C6" "$WORK/jobs.sh"
# The file's child sleeps longer than the check waits for it to be gone, so only the interrupt can have ended it. The
# interrupt is sent once the child is started, and the file and its child are gone once the signals have reached them
# and they have been reaped: the check polls for both, and each 300 s only stops a hang. What an interrupt left running
# is ended here, and fails the check.
tf "$C6" a "echo \$\$ > \"$C6/a.pid\"; sleep 900 & echo \$! > \"$C6/a.child\"; wait"
check "p0-harness: an interrupt stops the running files, what they started, and the run's temp files" bash -c 'unset KOUJOU_CHECK; rm -f "$0"/a.pid "$0"/a.child; mkdir -p "$0/tmp"
  (TMPDIR="$0/tmp" KOUJOU_JOBS=2 exec bash "$0/tests/run.sh" cli >/dev/null 2>&1) & r=$!
  end=$((SECONDS + 300)); until [ -s "$0/a.child" ] || [ $SECONDS -ge $end ]; do sleep 0.1; done
  p=$(cat "$0/a.pid" 2>/dev/null); c=$(cat "$0/a.child" 2>/dev/null); kill -TERM $r; wait $r
  [ -n "$p" ] && [ -n "$c" ] || exit 1   # the file never started its child: there was nothing to stop
  end=$((SECONDS + 300)); while { kill -0 "$p" || kill -0 "$c"; } 2>/dev/null && [ $SECONDS -lt $end ]; do sleep 0.1; done
  if kill -0 "$p" 2>/dev/null || kill -0 "$c" 2>/dev/null; then kill "$c" "$p" 2>/dev/null; exit 1; fi
  [ -z "$(ls -A "$0/tmp")" ]' "$C6"

echo "  tests/lib/cli.sh"
C3="$WORK/co3"; co "$C3"
cat > "$C3/tests/cli/test_setup.sh" <<'SH'
. "$(dirname "$0")/../lib/cli.sh" || exit 1
echo "$WORK" > "$0.work"
in_work() { [[ $KOUJOU_STATE == "$WORK"/* && $CLAUDE_CONFIG_DIR == "$WORK"/* && $KOUJOU_NOTIFY == log && $DO_NOT_TRACK == 1 ]]; }
check "setup state" in_work
check "setup koujou" bash -c 'test "$(command -v koujou)" -ef "$0/../../bin/koujou"' "$(dirname "$0")"
trust "$WORK/p"
check "setup trust" grep -q hasTrustDialogAccepted "$CLAUDE_CONFIG_DIR/.claude.json"
finish
SH
check "p0-harness: a file run alone gets its setup from tests/lib/cli.sh: state, config and notices in a temp WORK, the checkout's koujou, DO_NOT_TRACK" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(env -u DO_NOT_TRACK -u KOUJOU_STATE -u CLAUDE_CONFIG_DIR bash "$0/tests/cli/test_setup.sh") && [ "$(echo "$o" | grep -c "^    ok    setup")" = 3 ]' "$C3"
check "p0-harness: tests/lib/cli.sh removes WORK when the file exits" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; bash "$0/tests/cli/test_setup.sh" >/dev/null; w=$(cat "$0/tests/cli/test_setup.sh.work") && [ -n "$w" ] && test ! -e "$w"' "$C3"
fake_claude; script "first" "second"
check "p0-harness: fake_claude plays one file per call and logs its arguments" bash -c '[ "$("$KOUJOU_CLAUDE" -p one)$("$KOUJOU_CLAUDE" -p two)" = firstsecond ] && [ "$(cat "$0/count")" = 2 ] && [ "$(cat "$0/args")" = "$(printf -- "-p one\n-p two")" ]' "$FC"

echo "  the timeout stand-in"
mkdir -p "$WORK/bare"   # the tools a test file needs and no timeout, as on macOS
for t in bash sh dirname python3 sleep head tr cat rm mkdir mktemp env grep; do ln -sf "$(PATH="$(plain_path)" type -P "$t")" "$WORK/bare/$t"; done
# A command that must have set its trap when the signal comes gets a limit of 5 s, not 1: bash on a busy machine has
# started by then. Each command would sleep 300 s, and the case must take less than that: the stand-in ended it at its
# limit and did not wait the sleep out, whatever the stand-ins themselves took to start.
cat > "$WORK/limits.sh" <<'SH'
. "$1"; koujou_shims   # limits.sh <env.sh> <case> [dir]
[ "$2" = has ] && { [ "$(command -v timeout)" = "$3/timeout" ]; exit; }
[ "$(command -v timeout)" = "$(dirname "$1")/timeout/timeout" ] || exit 9
s=$SECONDS
case $2 in
  limit) timeout 1 sleep 300; [ $? = 124 ] || exit 1 ;;
  kill)  timeout -k 1 5 bash -c 'trap "" TERM; sleep 300'; [ $? = 137 ] || exit 1 ;;
  signal)
    timeout -s USR1 5 bash -c 'trap "exit 7" USR1; sleep 300 & wait'; [ $? = 124 ] || exit 1
    timeout --preserve-status -s USR1 5 bash -c 'trap "exit 7" USR1; sleep 300 & wait'; [ $? = 7 ] || exit 1
    timeout 300 bash -c 'exit 3'; [ $? = 3 ] || exit 1 ;;
esac
[ $((SECONDS - s)) -lt 300 ]
SH
check "p0-harness: with no timeout on the path the stand-in ends a command at its limit" env PATH="$WORK/bare" bash "$WORK/limits.sh" "$H" limit
check "p0-harness: the stand-in kills, after -k, a command that ignores the signal" env PATH="$WORK/bare" bash "$WORK/limits.sh" "$H" kill
check "p0-harness: the stand-in sends the signal -s names, keeps the command's status with --preserve-status, and passes on its exit" env PATH="$WORK/bare" bash "$WORK/limits.sh" "$H" signal
mkdir -p "$WORK/has-timeout" && printf '#!/bin/bash\n' > "$WORK/has-timeout/timeout" && chmod +x "$WORK/has-timeout/timeout"
check "p0-harness: where the machine has a timeout, the suite uses it" env PATH="$WORK/has-timeout:$WORK/bare" bash "$WORK/limits.sh" "$H" has "$WORK/has-timeout"
C5="$WORK/co5"; co "$C5"
tf "$C5" t 'check "limit" bash -c '"'"'timeout 1 sleep 30; [ $? = 124 ]'"'"
check "p0-harness: …and a test file tests/run.sh runs gets the stand-in" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(PATH="$1" bash "$0/tests/run.sh" cli) && echo "$o" | grep -q "ok    limit"' "$C5" "$WORK/bare"

echo "  the bd stand-in"
check "p0-harness: the bd stand-in adds --skip-hooks to bd init only, running the next bd on the path" bash -c 'unset KOUJOU_REAL_BD; d=$(mktemp -d) && printf "#!/bin/bash\necho \"\$*\"\n" > "$d/bd" && chmod +x "$d/bd" && p="$0/bd:$d:$PATH" && [ "$(PATH="$p" bd init --prefix x)" = "init --prefix x --skip-hooks" ] && [ "$(PATH="$p" bd init --skip-hooks)" = "init --skip-hooks" ] && [ "$(PATH="$p" bd list --json)" = "list --json" ]; r=$?; rm -rf "$d"; exit $r' "$TESTS_DIR/lib/shim"
# a recording wrapper before the stand-in that runs the bd it found (the stand-in) must not be run again by it
cat > "$WORK/loopbd.sh" <<'SH'
d=$(mktemp -d); mkdir "$d/w" "$d/real"   # loopbd.sh <shim dir> [env]: one bd call through a wrapper, the stand-in, a real bd
printf '#!/bin/bash\necho call >> "%s/calls"\nexec "%s" "$@"\n' "$d" "$1/bd/bd" > "$d/w/bd"
printf '#!/bin/bash\necho "real $*"\n' > "$d/real/bd"; chmod +x "$d/w/bd" "$d/real/bd"
unset KOUJOU_REAL_BD; [ "$2" = env ] && export KOUJOU_REAL_BD="$d/real/bd" && p="$d/w:$1/bd:$PATH" || p="$d/w:$1/bd:$d/real:$PATH"
o=$(PATH="$p" timeout 300 bd list); rc=$?   # the limit only ends the two if they run each other without end
[ $rc = 0 ] && [ "$o" = "real list" ] && [ "$(cat "$d/calls")" = call ]; r=$?; rm -rf "$d"; exit $r
SH
check "p0-harness: a wrapper before the bd stand-in that runs \$(command -v bd) ends: one call recorded, the real bd after the stand-in ran" bash "$WORK/loopbd.sh" "$TESTS_DIR/lib/shim"
check "p0-harness: …and the stand-in runs the bd env.sh found, wherever it is on the path" bash "$WORK/loopbd.sh" "$TESTS_DIR/lib/shim" env
need_bd
# git's hooks path is set in a config file of the check's own (GIT_CONFIG_GLOBAL), never in this machine's
P="$(plain_path)"; mkdir -p "$WORK/binhooks" "$WORK/shhooks"; cp "$(PATH="$P" type -P true)" "$WORK/binhooks/pre-commit"
printf '#!/bin/sh\nexit 0\n' > "$WORK/shhooks/pre-commit"; chmod +x "$WORK/shhooks/pre-commit"
for k in bin sh; do printf '[core]\n\thooksPath = %s\n[user]\n\tname = koujou test\n\temail = test@koujou.invalid\n' "$WORK/${k}hooks" > "$WORK/$k.gitconfig"; done
# the file commits in a new repository with beads; the pre-commit hook git runs there must be the one on the hooks path
HOOKT='r=$(mktemp -d); cd "$r" && git init -q -b main && bd init --non-interactive --skip-agents --prefix hk >/dev/null 2>&1; echo a > f; git add -A
check "hook commits" git commit -qm x
check "hook kept" cmp "$HOOK" "$(git config --get core.hooksPath)/pre-commit"
cd /; rm -rf "$r"'
C4="$WORK/co4"; co "$C4"; tf "$C4" hook "$HOOKT"
printf '%s\n' '. "$(dirname "$0")/../lib/cli.sh" || exit 1' "$HOOKT" finish > "$C4/alone.sh"
check "p0-harness: with a binary hook on git's hooks path a fixture repository still commits, running that hook as it is" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(PATH="$1" GIT_CONFIG_GLOBAL="$2" HOOK="$3" bash "$0/tests/run.sh" cli) && [ "$(echo "$o" | grep -c "^    ok    hook")" = 2 ]' "$C4" "$P" "$WORK/bin.gitconfig" "$WORK/binhooks/pre-commit"
mv "$C4/alone.sh" "$C4/tests/cli/alone.sh"
check "p0-harness: …and in a test file run alone, through tests/lib/cli.sh" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(PATH="$1" GIT_CONFIG_GLOBAL="$2" HOOK="$3" bash "$0/tests/cli/alone.sh") && [ "$(echo "$o" | grep -c "^    ok    hook")" = 2 ]' "$C4" "$P" "$WORK/bin.gitconfig" "$WORK/binhooks/pre-commit"
check "p0-harness: with script hooks bd is the machine's own" bash -c 'PATH="$1" GIT_CONFIG_GLOBAL="$2" bash -c ". \"\$0\"; koujou_shims; [ \"\$(command -v bd)\" = \"\$(PATH=\"\$1\" command -v bd)\" ]" "$0" "$1"' "$H" "$P" "$WORK/sh.gitconfig"

echo "  the loop with no model"
need_bd; fake_claude
loop_project "$WORK/loop"
script "$(mark CONTINUE "$LOOP_EPIC")" "$(mark DONE "$LOOP_EPIC")"; runloop
check "p0-harness: runloop drives koujou loop with the fake claude: CONTINUE, then DONE" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 0 ] && '"$(declare -f logok loopd)"'; logok CONTINUE:continue DONE:done' "$FC" "$WORK/loop.rc"
finish
