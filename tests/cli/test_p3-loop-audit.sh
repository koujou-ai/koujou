#!/bin/bash
# p3-loop-audit: every pass of the loop can host a workflow, not only one that starts at the build step. The panel is
# convened at validate, the plan review at the plan, and a pass that starts at validate goes on to the fix wave: so
# each pass is allowed the Workflow tool and runs with CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 (the pass timer stays
# the limit). Under --factory the saved workflow would be the installed one, so the build pass is given the
# checkout's script by its path, and where its agents' roles are.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude

# The fake claude logs its arguments on one line and not its environment. Here it also keeps, for its n-th call, each
# argument on a line of its own ($FC/<n>.argv) and the variable the pass was started with ($FC/<n>.ceiling, "unset"
# when it had none).
mv "$FC/bin/claude" "$FC/bin/claude.real"
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 ))
printf '%s\n' "$@" > "$F/$n.argv"; echo "${CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS-unset}" > "$F/$n.ceiling"
exec "$F/bin/claude.real" "$@"
SH
chmod +x "$FC/bin/claude"
printf '#!/bin/bash\ncat "%s/next.json"\n' "$FC" > "$FC/bin/next"; chmod +x "$FC/bin/next"   # koujou next, answering the step a check asks for
unset CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS KOUJOU_FACTORY   # whatever this machine's shell has, a pass here inherits none

pass() { # pass <name> <step> [loop start arguments]: one pass of the loop at that step, ending DONE; what it was started with in $WORK/<name>.argv and $WORK/<name>.ceiling
  local name="$1" step="$2"; shift 2
  script "$(mark DONE "$LOOP_EPIC")"; printf '{"epic":"%s","step":"%s"}' "$LOOP_EPIC" "$step" > "$FC/next.json"
  (PATH="$FC/bin:$PATH" KOUJOU_NEXT="$FC/bin/next" timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$LOOP_EPIC" --foreground "$@" > "$WORK/$name.out" 2>&1)
  cp "$FC/1.argv" "$WORK/$name.argv"; cp "$FC/1.ceiling" "$WORK/$name.ceiling"; }
prompt() { sed -n 2p "$WORK/$1.argv"; }   # the argument after -p
ruled() { awk 'seen && $0 == "Workflow" { found = 1 } $0 == "--allowedTools" { seen = 1 } END { exit !found }' "$1"; }   # Workflow among the rules after --allowedTools
export -f ruled

echo "  a pass at a step that is not the build step"
loop_project "$WORK/host" la || exit 1
# the settings of a project set up before the wave: no Workflow rule, so the pass has the tool only if the loop gives it
python3 -c 'import json; p = ".claude/settings.json"; s = json.load(open(p)); s["permissions"]["allow"] = [r for r in s["permissions"]["allow"] if r != "Workflow"]; json.dump(s, open(p, "w"))'
pass validate validate
check "p3-loop-audit: a pass at validate, where the panel is convened, has the Workflow rule and CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0" bash -c '[ "$(cat "$0/validate.ceiling")" = 0 ] && grep -qx -- "--permission-mode" "$0/validate.argv" && ruled "$0/validate.argv"' "$WORK"
check "p3-loop-audit: the sentence about the wave stays in the build step's prompt: a pass at validate has both and the prompt it had" bash -c '[ "$1" = "/factory-run $2 --headless --step validate" ] && [ "$(cat "$0/validate.ceiling")" = 0 ] && ruled "$0/validate.argv"' "$WORK" "$(prompt validate)" "$LOOP_EPIC"
pass plan plan
check "p3-loop-audit: so has a pass at any other step (plan, where the plan review is called)" bash -c '[ "$(cat "$0/plan.ceiling")" = 0 ] && ruled "$0/plan.argv" && [ "$1" = "/factory-run $2 --headless --step plan" ]' "$WORK" "$(prompt plan)" "$LOOP_EPIC"
pass bypass validate --bypass
check "p3-loop-audit: with permissions bypassed a pass at validate has no allow rules to add to and still gets the variable" bash -c '[ "$(cat "$0/bypass.ceiling")" = 0 ] && grep -qx -- "--dangerously-skip-permissions" "$0/bypass.argv" && ! grep -qx -- "--allowedTools" "$0/bypass.argv"' "$WORK"

echo "  --factory: the checkout's wave, not the installed one"
OF="$WORK/otherfactory"; mkdir -p "$OF/skills/factory-run" "$OF/bin" && touch "$OF/skills/factory-run/SKILL.md" && printf '#!/bin/bash\n' > "$OF/bin/koujou" && chmod +x "$OF/bin/koujou"
OFP=$(cd "$OF" && pwd -P)
pass facwave wave --factory "$OF"
check "p3-loop-audit: under --factory a build pass's prompt names <factory>/workflows/koujou-wave.js and where its agents' roles are, not the saved workflow" bash -c '[[ "$0" == "Read and follow $1/skills/factory-run/SKILL.md with arguments: $2 --headless --step wave."*"\`koujou wave args $2\`"*"call the workflow at $1/workflows/koujou-wave.js once"*"$1/agents/factory-<role>.md"* ]] && [[ "$0" != *"saved workflow"* ]]' "$(prompt facwave)" "$OFP" "$LOOP_EPIC"
pass facfix fix --factory "$OF"
pass facval validate --factory "$OF"
check "p3-loop-audit: so does a pass at fix; a --factory pass at validate is told nothing of the wave and has the rule and the variable" bash -c '[[ "$1" == *"call the workflow at $3/workflows/koujou-wave.js once"* ]] && [[ "$2" != *koujou-wave* ]] && [ "$(cat "$0/facval.ceiling")" = 0 ] && ruled "$0/facval.argv"' "$WORK" "$(prompt facfix)" "$(prompt facval)" "$OFP"
finish
