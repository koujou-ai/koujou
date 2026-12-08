#!/bin/bash
# p0-loop-safety: the loop's lock is a flock held for its life, and a limit is read from the error, not the whole output.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude; loop_project "$WORK/loop" || exit 1

echo "  the lock"
# The session checks, from inside the pass, that the lock is held and that no descriptor of its own is on it. Then it
# stays until the three other starts have ended (polled; the five minutes only stop a hang), so each of them meets a held
# lock however late it gets there: a start that came once the loop had let go would run a pass of its own, and rightly.
lockseen() { cat > "$FC/1.sh" <<SH
python3 - "\$(echo "$KOUJOU_STATE"/loop/*)/lock" > "$FC/lockseen" <<'PY'
import fcntl, os, sys
st = os.stat(sys.argv[1]); key = (st.st_dev, st.st_ino)
mine = []
for n in os.listdir("/dev/fd"):
    try:
        f = os.fstat(int(n))
    except OSError:
        continue
    if (f.st_dev, f.st_ino) == key:
        mine.append(n)
f = open(sys.argv[1])
try:
    fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB); held = "free"
except OSError:
    held = "held"
print(held, "inherited" if mine else "not-inherited")
PY
for _ in \$(seq 1500); do [ \$(ls "$WORK"/start*.rc 2>/dev/null | wc -l) -ge 3 ] && break; sleep 0.2; done
SH
}
script "$(mark DONE "$LOOP_EPIC")"; lockseen
koujou loop status >/dev/null 2>&1; dead=$(bash -c 'echo $$'); sleep 0.1; printf '{"pid": %s}' "$dead" > "$(loopd)/lock"
for i in 1 2 3 4; do   # each under a limit that only stops a hang
  (PATH="$FC/bin:$PATH" timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$LOOP_EPIC" --foreground > "$WORK/start$i.out" 2>&1; echo $? > "$WORK/start$i.rc") &
done
wait
# one ran its pass and three were refused, each while the first held the lock: the flock is what refused them, not the timing
check "p0-loop-safety: two loops started at once on a stale lock leave one" bash -c '[ "$(cat "$0"/start*.rc | sort | tr -d "\n")" = 0111 ] && [ "$(cat "$1/count")" = 1 ] && [ "$(grep -l "already running" "$0"/start*.out | wc -l | tr -d " ")" = 3 ] && [ "$(grep -l "recovered a stale lock" "$0"/start*.out | wc -l | tr -d " ")" = 1 ] && read held _ < "$1/lockseen" && [ "$held" = held ]' "$WORK" "$FC"
check "p0-loop-safety: the loop holds its lock with flock while it runs, and the session it starts has no descriptor on it" test "$(cat "$FC/lockseen")" = "held not-inherited"

echo "  limits"
# an error that is not a limit, from a session whose output quotes code it wrote; then no result JSON, stdout naming a 429
script '{"type":"result","subtype":"error_max_turns","is_error":true,"permission_denials":[{"tool_name":"Write","tool_input":{"content":"RATE_LIMIT = 100  # then 429 Too Many Requests"}}]}' 'wrote the rate limiter; a 429 now retries'
echo 1 > "$FC/1.rc"; echo 1 > "$FC/2.rc"; runloop
check "p0-loop-safety: a session that fails and whose text only mentions a rate limit is counted as failed" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 1 ] && '"$(declare -f logok loopd)"'; logok -:retry -:parked' "$FC" "$WORK/loop.rc"
script '{"type":"result","subtype":"success","is_error":false,"result":"Added a rate limit of 10 requests a second; no marker"}' ""; runloop
check "p0-loop-safety: a session with no error whose result mentions a rate limit is counted as failed" bash -c '[ "$(cat "$0/count")" = 2 ] && '"$(declare -f logok loopd)"'; logok -:retry -:parked' "$FC"
script '{"type":"result","subtype":"success","is_error":true,"result":"Claude AI usage limit reached|1700000000"}' "" "$(mark DONE "$LOOP_EPIC")"
echo 1 > "$FC/1.rc"; echo 1 > "$FC/2.rc"; echo 'echo "API Error: 529 overloaded" >&2' > "$FC/2.sh"; runloop --max-passes 1
check "p0-loop-safety: an error result that names a usage limit sleeps and is not counted" bash -c '[ "$(cat "$0/count")" = 3 ] && grep -q "usage limit reached" "$1"/loop/*/log && grep -q "\"counted\": false" "$1"/loop/*/log && '"$(declare -f logok loopd)"'; logok -:rate-limited -:rate-limited DONE:done' "$FC" "$KOUJOU_STATE"
finish
