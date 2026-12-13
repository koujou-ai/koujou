#!/bin/bash
# p3-wave-host: the loop's headless pass can host the build wave. A pass at the build step (koujou next says wave, or
# fix, a wave of bugs) is allowed the Workflow tool, runs with CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 and is told in
# its prompt what the build step is; a pass at any other step has the rule and the variable too (it may call a
# workflow of its own, or go on to the build step) and the prompt it had. The allow-list koujou init writes holds the
# rule, and one written before it gets the rule added.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude

# The fake claude logs its arguments on one line, where a rule cannot be told from a word of the prompt, and not its
# environment. Here it also keeps, for its n-th call, each argument on a line of its own ($FC/<n>.argv) and the
# variable the pass was started with ($FC/<n>.ceiling, "unset" when it had none).
mv "$FC/bin/claude" "$FC/bin/claude.real"
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 ))
printf '%s\n' "$@" > "$F/$n.argv"; echo "${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS-unset}" > "$F/$n.ceiling"
exec "$F/bin/claude.real" "$@"
SH
chmod +x "$FC/bin/claude"
printf '#!/bin/bash\ncat "%s/next.json"\n' "$FC" > "$FC/bin/next"; chmod +x "$FC/bin/next"   # koujou next, answering the step a check asks for
unset CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS   # whatever this machine's shell has, a pass here inherits none

pass() { # pass <name> <step> [loop start arguments]: one pass of the loop at that step, ending DONE; what it was started with in $WORK/<name>.argv and $WORK/<name>.ceiling
  local name="$1" step="$2"; shift 2
  script "$(mark DONE "$LOOP_EPIC")"; printf '{"epic":"%s","step":"%s"}' "$LOOP_EPIC" "$step" > "$FC/next.json"
  (PATH="$FC/bin:$PATH" KOUJOU_NEXT="$FC/bin/next" timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$LOOP_EPIC" --foreground "$@" > "$WORK/$name.out" 2>&1)
  cp "$FC/1.argv" "$WORK/$name.argv"; cp "$FC/1.ceiling" "$WORK/$name.ceiling"; }
prompt() { sed -n 2p "$WORK/$1.argv"; }   # the argument after -p

echo "  a pass at the build step, and at another"
loop_project "$WORK/host" wh || exit 1
pass wave wave
check "p3-wave-host: a pass at the build step is started with the Workflow rule and CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0" bash -c '[ "$(cat "$0/wave.ceiling")" = 0 ] && grep -qx -- "--permission-mode" "$0/wave.argv" && awk "seen && \$0 == \"Workflow\" { found = 1 } \$0 == \"--allowedTools\" { seen = 1 } END { exit !found }" "$0/wave.argv"' "$WORK"
check "p3-wave-host: the build pass is told, in the prompt the loop gives it, to run koujou wave args <epic> and call the saved workflow koujou-wave once" bash -c '[[ "$0" == "/factory-run $1 --headless --step wave "*"\`koujou wave args $1\`"*"saved workflow \`koujou-wave\` once"* ]]' "$(prompt wave)" "$LOOP_EPIC"
pass validate validate
check "p3-wave-host: every pass has the rule and the variable, a pass at another step as the build pass has, and its prompt is the one it had" bash -c '[ "$(cat "$0/validate.ceiling")" = 0 ] && grep -qx Workflow "$0/validate.argv" && [ "$1" = "/factory-run $2 --headless --step validate" ] && grep -qx -- "--allowedTools" "$0/validate.argv" && [ "$(cat "$0/wave.ceiling")" = 0 ] && grep -qx Workflow "$0/wave.argv"' "$WORK" "$(prompt validate)" "$LOOP_EPIC"
pass fix fix
check "p3-wave-host: a pass at fix builds bugs as a wave, so it is started as a build pass" bash -c '[ "$(cat "$0/fix.ceiling")" = 0 ] && grep -qx Workflow "$0/fix.argv" && [[ "$1" == *"koujou wave args $2"* ]]' "$WORK" "$(prompt fix)" "$LOOP_EPIC"
pass bypass wave --bypass
check "p3-wave-host: with permissions bypassed a build pass has no allow rules to add to and still gets the variable" bash -c '[ "$(cat "$0/bypass.ceiling")" = 0 ] && grep -qx -- "--dangerously-skip-permissions" "$0/bypass.argv" && ! grep -qx -- "--allowedTools" "$0/bypass.argv"' "$WORK"

echo "  the allow-list"
AL="$TESTS_DIR/../bin/koujou-allowlist.py"
allows() { python3 -c 'import json,sys; a = json.load(open(".claude/settings.json"))["permissions"]["allow"]; sys.exit(0 if all(a.count(r) == 1 for r in sys.argv[1:]) else 1)' "$@"; }
export -f allows
check "p3-wave-host: the allow-list koujou-allowlist.py write makes holds the Workflow rule, and check accepts it" bash -c 'cd "$0/host" && allows Workflow Read && python3 "$1" check | grep -q "^ok "' "$WORK" "$AL"
mkdir -p "$WORK/old/.claude" && cd "$WORK/old" && git init -q -b main && trust "$WORK/old"
printf '{"permissions": {"allow": ["Read", "Bash(make mine)"]}}\n' > .claude/settings.json
python3 "$AL" write > "$WORK/old.out" 2>&1
check "p3-wave-host: an allow-list without the rule is repaired as any missing rule is: write adds it, keeps the owner's rules, and check accepts the result" bash -c 'allows Workflow Read "Bash(make mine)" && grep -q "kept your 2 rules" "$0/old.out" && python3 "$1" check | grep -q "^ok "' "$WORK" "$AL"
# a project set up before the wave, not set up again: its settings have no such rule, and the loop starts on them as on any allow-list
cd "$WORK/host" && python3 -c 'import json; p = ".claude/settings.json"; s = json.load(open(p)); s["permissions"]["allow"] = [r for r in s["permissions"]["allow"] if r != "Workflow"]; json.dump(s, open(p, "w"))'
pass unrepaired wave
check "p3-wave-host: until it is repaired, the build pass still gets the rule, on its command line" bash -c '! grep -q Workflow "$0/host/.claude/settings.json" && [ "$1" = 1 ] && grep -qx Workflow "$0/unrepaired.argv"' "$WORK" "$(calls)"
finish
