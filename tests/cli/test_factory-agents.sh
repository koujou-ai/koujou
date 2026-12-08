#!/bin/bash
# factory-agents: under --factory a pass is given that checkout's role files as its agent types. A workflow starts its
# agents by type (workflows/koujou-wave.js: factory-builder, factory-reviewer), and only an install has those types: the
# first real headless run of the Workflow tool was answered "agent type 'factory-builder' not found", which the wave's
# script logs for a slot before it ends the slot, so such a wave builds nothing. The loop therefore writes a type for
# each agents/factory-*.md of the checkout to a file in its own state and starts the pass with `--agents <file>`; a
# pass of an install gets none. The workflows a skill names are saved by an install too, so every --factory pass is
# told to call that checkout's script by its path.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude

# The fake claude logs its arguments on one line. Here it also keeps, for its n-th call, each argument on a line of its
# own ($FC/<n>.argv) and the file named after --agents as it was when the pass started ($FC/<n>.agents).
mv "$FC/bin/claude" "$FC/bin/claude.real"
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 ))
printf '%s\n' "$@" > "$F/$n.argv"
a=("$@"); i=0; for x in "$@"; do i=$((i + 1)); [[ $x == --agents ]] && cp "${a[i]}" "$F/$n.agents"; done
exec "$F/bin/claude.real" "$@"
SH
chmod +x "$FC/bin/claude"
printf '#!/bin/bash\ncat "%s/next.json"\n' "$FC" > "$FC/bin/next"; chmod +x "$FC/bin/next"   # koujou next, answering the step a check asks for
unset KOUJOU_FACTORY   # whatever this machine's shell has, a pass here is pointed only where a check points it

pass() { # pass <name> <step> [loop start arguments]: one pass of the loop at that step, ending DONE. In $WORK: <name>.argv, <name>.agents (when it had --agents), and the loop's <name>.out, <name>.rc and <name>.log
  local name="$1" step="$2"; shift 2
  script "$(mark DONE "$LOOP_EPIC")"; printf '{"epic":"%s","step":"%s"}' "$LOOP_EPIC" "$step" > "$FC/next.json"
  (PATH="$FC/bin:$PATH" KOUJOU_NEXT="$FC/bin/next" timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$LOOP_EPIC" --foreground "$@" > "$WORK/$name.out" 2>&1); echo $? > "$WORK/$name.rc"
  cp "$FC/1.argv" "$WORK/$name.argv"; cp "$FC/1.agents" "$WORK/$name.agents" 2>/dev/null; cp "$(loopd)/log" "$WORK/$name.log"; }
prompt() { sed -n 2p "$WORK/$1.argv"; }   # the argument after -p
after() { awk -v flag="$2" 'take { print; exit } $0 == flag { take = 1 }' "$WORK/$1.argv"; }   # after <name> <flag>: the argument that follows the flag

# types.py <the file a pass was given> <checkout> [<role> left out]...: the file holds a type for each
# agents/factory-*.md of the checkout but those, and nothing else. A role file is read here line by line, not as the
# loop reads it: the type's description is the frontmatter's, its tools are the frontmatter's as a list (no key where
# the role file has no such line), and its prompt is all that follows the frontmatter's closing line.
cat > "$WORK/types.py" <<'PY'
import json, pathlib, sys
given, out = json.load(open(sys.argv[1])), set(sys.argv[3:])
roles = [r for r in sorted(pathlib.Path(sys.argv[2], "agents").glob("factory-*.md")) if r.stem not in out]
assert isinstance(given, dict) and sorted(given) == [r.stem for r in roles], sorted(given)
assert {"factory-builder", "factory-reviewer"} <= set(given), sorted(given)   # the types the wave starts its agents with
for r in roles:
    lines = r.read_text(encoding="utf-8").split("\n")
    end = lines.index("---", 1)
    head, body, t = dict(l.split(": ", 1) for l in lines[1:end]), "\n".join(lines[end + 1:]).strip(), given[r.stem]
    assert lines[0] == "---" and head["name"] == r.stem and set(t) <= {"description", "prompt", "tools"}, (r.stem, sorted(t))
    assert t["description"].strip() and t["description"] == head["description"], (r.stem, t["description"])
    assert body and t["prompt"] == body and f"name: {r.stem}" not in t["prompt"], r.stem
    assert t.get("tools") == ([x.strip() for x in head["tools"].split(",")] if "tools" in head else None), (r.stem, t.get("tools"))
PY

echo "  a pass pointed at a checkout, and a pass of an install"
loop_project "$WORK/host" fa || exit 1
# The checkout a pass is pointed at: this checkout's role files, and one whose description holds a colon and whose body
# holds a rule, a line of `---` that ends no frontmatter.
OF="$WORK/otherfactory"; mkdir -p "$OF/skills/factory-run" "$OF/bin" && touch "$OF/skills/factory-run/SKILL.md" && printf '#!/bin/bash\n' > "$OF/bin/koujou" && chmod +x "$OF/bin/koujou"
cp -R "$TESTS_DIR/../agents" "$OF/agents"
printf -- '---\nname: factory-ruled\ndescription: a role of this test: its description holds a colon, and its body a rule\n---\n\nAbove the rule.\n\n---\n\nBelow the rule, which ends no frontmatter.\n' > "$OF/agents/factory-ruled.md"
OFP=$(cd "$OF" && pwd -P)
pass facwave wave --factory "$OF"
pass facval validate --factory "$OF"
pass plain wave
check "factory-agents: a --factory pass is started with --agents <file>, the file in the loop's own state: a type for each agents/factory-*.md of that checkout, with its description, its tools where it limits them, and its body without the frontmatter as the prompt" bash -c '[ "$(grep -cx -- --agents "$0/facwave.argv")" = 1 ] && [[ "$1" == "$2"/loop/*/* ]] && python3 "$0/types.py" "$0/facwave.agents" "$3"' "$WORK" "$(after facwave --agents)" "$(cd "$KOUJOU_STATE" && pwd -P)" "$OF"
check "factory-agents: only a pass pointed at a checkout gets them: the same project's pass of an install is started with no --agents, since the install has the types" bash -c 'grep -qx -- --agents "$0/facwave.argv" && [ -s "$0/plain.argv" ] && ! grep -qx -- --agents "$0/plain.argv" && [ ! -e "$0/plain.agents" ]' "$WORK"
check "factory-agents: every --factory pass is told that a workflow a skill names is that checkout's script, to be called by its path: a pass at the build step and a pass at validate; a pass of an install is not told so" bash -c '[[ "$0" == *"koujou-<name>"*"$3/workflows/koujou-<name>.js"*"by that path"* ]] && [[ "$1" == *"koujou-<name>"*"$3/workflows/koujou-<name>.js"*"by that path"* ]] && [[ -n "$2" && "$2" != *"koujou-<name>"* ]]' "$(prompt facwave)" "$(prompt facval)" "$(prompt plain)" "$OFP"

echo "  a role file that cannot be read as a type"
printf 'You are a role file with no frontmatter.\n' > "$OF/agents/factory-bare.md"
printf -- '---\nname: factory-loose\ndescription: a role whose tools line names no tool\ntools:\n---\n\nYou are loose.\n' > "$OF/agents/factory-loose.md"
pass facbad wave --factory "$OF"
check "factory-agents: a role file with no frontmatter, or whose tools line names no tool, is left out with a line in the loop's output and one in its log, and the pass still starts with the types of the others" python3 - "$WORK" "$OFP" <<'PY'
import json, pathlib, subprocess, sys
work, fac = pathlib.Path(sys.argv[1]), sys.argv[2]
out, log = (work / "facbad.out").read_text(), [json.loads(l) for l in (work / "facbad.log").read_text().splitlines()]
bad = {"factory-bare": "no frontmatter", "factory-loose": "its tools line names no tool"}
subprocess.run([sys.executable, str(work / "types.py"), str(work / "facbad.agents"), fac, *bad], check=True)
for name, why in bad.items():
    said = f"{fac}/agents/{name}.md: {why}"
    assert any(said in l for l in out.splitlines()), (name, out)
    assert [e for e in log if e["result"] == "role skipped" and said in e["arg"] and e["counted"] is False], (name, log)
assert log[-1]["marker"] == "DONE" and (work / "facbad.rc").read_text().strip() == "0" and "Traceback" not in out, log
PY
finish
