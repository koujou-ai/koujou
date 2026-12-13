#!/bin/bash
# loop-untrusted: the loop starts in a workspace Claude Code has not trusted. Claude Code ignores the allow-list of a
# project's own settings file until the owner accepts the trust prompt there (kj-1vg.6), which is why `koujou allowlist
# check` fails such a workspace. But a pass is not left to find that file: the loop gives it with --settings, and rules
# given that way count without trust. A real pair of runs showed both: the same file, in the same untrusted
# repository, was ignored when it was only found and counted when it was passed. So the loop's own check
# (`koujou allowlist check --headless`) notes the missing trust and starts; every other fault of the file still stops it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude
K="$TESTS_DIR/../bin/koujou"

loop_project "$WORK/untrusted" lu || exit 1
TOP="$(pwd -P)"
python3 - "$CLAUDE_CONFIG_DIR/.claude.json" <<'PY'   # loop_project trusts what it makes: take that back
import json, sys
json.dump({"projects": {}}, open(sys.argv[1], "w"))
PY
runloop() { PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$LOOP_EPIC" --foreground > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }

echo "  the check, asked by a person and asked by the loop"
check "loop-untrusted: asked plainly, allowlist check still fails a workspace Claude Code has not trusted" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "^FAIL .*not trusted"' "$K"
check "loop-untrusted: asked with --headless it passes, counts the rules and notes that a pass is given the file with --settings" bash -c 'o=$("$0" allowlist check --headless); test $? = 0 && echo "$o" | grep -q "^ok .*allow rules" && echo "$o" | grep -q "note .*not trusted.*--settings"' "$K"
check "loop-untrusted: any other argument is refused with the usage" bash -c 'o=$("$0" allowlist check --nope); test $? = 2 && echo "$o" | grep -q "usage: koujou allowlist check \[--headless\]"' "$K"

echo "  the loop in that workspace"
script "$(mark DONE "$LOOP_EPIC")"; runloop
check "loop-untrusted: the loop starts its pass there, and the pass is given the project's settings file with --settings" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 1 ] && [ "$(cat "$1/loop.rc")" = 0 ] && ! grep -q "not starting" "$1/loop.out" && head -1 "$0/args" | grep -q -- "--settings $2/.claude/settings.json"' "$FC" "$WORK" "$TOP"

python3 - <<'PY'   # an allow-list that is not one: the file's own faults are what the check is for
import json
p = ".claude/settings.json"; s = json.load(open(p)); s["permissions"]["allow"] = []; json.dump(s, open(p, "w"))
PY
script "$(mark DONE "$LOOP_EPIC")"; runloop
check "loop-untrusted: a settings file with no allow rules still stops the loop before any pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && [ "$(cat "$1/loop.rc")" != 0 ] && grep -q "not starting: FAIL .*no permissions allow-list" "$1/loop.out"' "$FC" "$WORK"

finish
