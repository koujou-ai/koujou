#!/bin/bash
# The factory's deterministic tests: no model, a few seconds. Scenarios that need agents are run by /factory-test.
#   tests/run.sh            static + cli
#   tests/run.sh static     broken references, frontmatter, scripts parse, scenarios well formed
#   tests/run.sh cli        every tests/cli/test_*.sh: the koujou command against real beads in a temp directory
#   tests/run.sh setups     every scenario's setup.sh builds its fixture (catches a rotted scenario)
# KOUJOU_CHECK=<regex> runs only the checks it matches, in every file; a file with none to run is not started.
# KOUJOU_JOBS=<n> CLI files at once (default: half the cores); each file's output is printed whole, in order.
cd "$(dirname "$0")/.." || exit 2
. tests/lib/shim/env.sh || exit 2; koujou_shims   # DO_NOT_TRACK=1; a timeout and a bd stand-in where the machine needs them
# The CLI files run side by side, KOUJOU_JOBS at a time (default half the cores; 1 runs them one after another): each
# makes its own WORK, state and beads projects, so they share nothing. A file's output is kept in a temp file and printed
# whole, in the files' order, so the lines read as if they had run one by one. Bash 3.2 has no `wait -n`: a polled pool.
run_cli() {
  local jobs="${KOUJOU_JOBS:-}" tmp f k i=0 next=0 running=0 failed=0
  local -a files=() pids=() starts=() took=() state=()
  if [[ -z $jobs ]]; then
    jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2); jobs=$((jobs / 2))
  fi
  [[ $jobs =~ ^[0-9]+$ && $jobs -ge 1 ]] || jobs=1
  for f in tests/cli/test_*.sh; do [[ -f $f ]] && files[${#files[@]}]="$f"; done
  tmp="$(mktemp -d)"
  # an interrupt stops every running file, with what it started, and leaves no temp file behind
  trap 'for k in "${!pids[@]}"; do [[ ${state[k]} == run ]] && kill_tree "${pids[k]}"; done; rm -rf "$tmp"; exit 130' INT TERM
  while (( next < ${#files[@]} )); do
    for k in "${!pids[@]}"; do
      if [[ ${state[k]} == run ]] && ! kill -0 "${pids[k]}" 2>/dev/null; then
        wait "${pids[k]}"; echo $? > "$tmp/$k.rc"; took[k]=$((SECONDS - starts[k])); state[k]=done; running=$((running - 1))
      fi
    done
    while (( i < ${#files[@]} && running < jobs )); do
      f="${files[i]}"
      if koujou_file_matches "$f"; then
        echo "cli ${f##*/}" > "$tmp/$i.out"
        bash "$f" >> "$tmp/$i.out" 2>&1 & pids[i]=$!; starts[i]=$SECONDS; state[i]=run; running=$((running + 1))
      else
        echo "cli ${f##*/}: no check matches KOUJOU_CHECK" > "$tmp/$i.out"; echo 0 > "$tmp/$i.rc"; state[i]=skip
      fi
      i=$((i + 1))
    done
    while (( next < ${#files[@]} )) && [[ ${state[next]} == done || ${state[next]} == skip ]]; do
      cat "$tmp/$next.out"; [[ "$(cat "$tmp/$next.rc")" == 0 ]] || failed=1   # one failing file fails the run
      next=$((next + 1))
    done
    (( next < ${#files[@]} )) && sleep 0.2
  done
  trap - INT TERM
  echo "cli times (KOUJOU_JOBS=$jobs)"
  for k in "${!took[@]}"; do printf '  %4d s  %s\n' "${took[k]}" "${files[k]##*/}"; done
  rm -rf "$tmp"
  return $failed
}
kill_tree() { # stopped first, so it starts nothing while its children are found and ended
  local c; kill -STOP "$1" 2>/dev/null
  for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done
  kill -TERM "$1" 2>/dev/null; kill -CONT "$1" 2>/dev/null
}
rc=0
want="${1:-all}"
if [[ $want == all || $want == static ]]; then echo "static"; python3 tests/static/check.py || rc=1; fi
if [[ $want == all || $want == cli ]]; then run_cli || rc=1; fi
if [[ $want == all || $want == setups ]]; then
  echo "scenario setups"
  if command -v bd >/dev/null 2>&1; then
    tmp="$(mktemp -d)"
    for s in tests/scenarios/*/; do
      n="$(basename "$s")"
      if bash "$s/setup.sh" "$tmp/$n" >/dev/null 2>"$tmp/$n.err"; then printf '    ok    %s\n' "$n"; else printf '    FAIL  %s\n' "$n"; tail -3 "$tmp/$n.err"; rc=1; fi
    done
    rm -rf "$tmp"
  else echo "  skip  bd (beads) is not installed"; fi
fi
[[ $rc == 0 ]] && echo "PASS" || echo "FAIL"
exit $rc
