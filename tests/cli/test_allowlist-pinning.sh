#!/bin/bash
# Tier 1: the allow-list, pinning koujou update mid-run, and the loosening check (kj-po8.4).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  kj-po8.4: the allow-list, pinning and the loosening check"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
export KOUJOU_STATE="$WORK/pin-state"
AL="$WORK/allow"; mkdir "$AL" && cd "$AL" && git init -q -b main && trust "$AL"
printf '# Factory profile\n\n## Commands\n\n| Purpose | Command |\n|---|---|\n| Gate | `npm run lint && npm test` |\n' > FACTORY.md
"$K" init >/dev/null 2>&1
check "kj-po8.4: init writes an allow-list for the factory and the profile's gate, never bypassing" python3 -c 'import json; s=json.load(open(".claude/settings.json")); a=s["permissions"]["allow"]; assert all(r in a for r in ["Bash(git *)","Bash(gh *)","Bash(bd *)","Bash(koujou *)","Edit(/**)","Bash(npm test *)","Bash(npm run lint *)"]), a; assert "bypass" not in json.dumps(s); assert "bd prime" in json.dumps(s)'
check "kj-po8.4: allowlist check passes the settings init wrote" bash -c '"$0" allowlist check | grep -q "allow rules"' "$K"
"$K" init >/dev/null 2>&1
check "kj-po8.4: init twice adds no rule twice" python3 -c 'import json; a=json.load(open(".claude/settings.json"))["permissions"]["allow"]; assert len(a)==len(set(a))'
mkdir "$WORK/allow-mine" && cd "$WORK/allow-mine" && git init -q -b main && mkdir .claude
printf '{"model": "mine", "permissions": {"allow": ["Bash(make *)"], "deny": ["Bash(rm *)"]}}' > .claude/settings.json
check "kj-po8.4: init merges into an existing allow-list and says so" bash -c '"$0" init 2>&1 | grep -q "kept your 1 rules"' "$K"
check "kj-po8.4: …keeping the owner's rules, deny list and other settings" python3 -c 'import json; s=json.load(open(".claude/settings.json")); p=s["permissions"]; assert s["model"]=="mine" and p["allow"][0]=="Bash(make *)" and p["deny"]==["Bash(rm *)"] and "Bash(git *)" in p["allow"]'
mkdir "$WORK/allow-bad" && cd "$WORK/allow-bad" && git init -q -b main && mkdir .claude
printf '{"permissions": {"allow": ["Bash(git *)",]}}' > .claude/settings.json; cp .claude/settings.json "$WORK/bad.json"
check "kj-po8.4: init leaves settings that do not parse as they are, and says so" bash -c '"$0" init 2>&1 | grep -q "does not parse" && cmp -s .claude/settings.json "$1"' "$K" "$WORK/bad.json"
check "kj-po8.4: allowlist check fails settings that do not parse, with the reason" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "does not parse"' "$K"
printf '{"hooks": {}}' > .claude/settings.json
check "kj-po8.4: allowlist check fails settings with no allow-list" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "no permissions allow-list"' "$K"
printf '{"permissions": {"allow": ["Read"], "defaultMode": "bypassPermissions"}}' > .claude/settings.json
check "kj-po8.4: allowlist check fails settings that bypass permissions" bash -c '! "$0" allowlist check' "$K"
rm .claude/settings.json
check "kj-po8.4: allowlist check fails when there are no settings" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "no .claude/settings.json"' "$K"

# koujou update from a copy of the factory that is not a git checkout, with HOME in the test: nothing real is relinked
KC="$WORK/kc"; mkdir -p "$KC" "$WORK/home" && cp -R "$TESTS_DIR/../bin" "$TESTS_DIR/../skills" "$TESTS_DIR/../agents" "$KC/"
PB="$WORK/pinned"; mkdir "$PB" && cd "$PB" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pn >/dev/null 2>&1
pe=$(bd create "an epic mid-run" -t epic --silent); pt=$(bd create "its task" -t task --parent "$pe" --silent)
bd update "$pe" -s in_progress >/dev/null
mkdir -p "$KOUJOU_STATE" && printf '%s\n' "$PB" > "$KOUJOU_STATE/projects"
check "kj-po8.4: update goes ahead when no epic has live agents" bash -c 'HOME="$1" "$0" update | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
bd update "$pt" --claim --set-metadata agent_live=builder@$(date -u +%FT%TZ) >/dev/null
check "kj-po8.4: update refuses while an epic is in progress with a live agent, naming it" bash -c 'o=$(HOME="$1" "$0" update); test $? = 1 && echo "$o" | grep -q "$2: epic $3 in progress" && ! echo "$o" | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home" "$PB" "$pe"
check "kj-po8.4: update --force goes ahead mid-epic" bash -c 'HOME="$1" "$0" update --force | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
bd update "$pt" --set-metadata agent_live= >/dev/null
mkdir -p "$KOUJOU_STATE/loop/abc"; printf '{"project": "%s", "pid": %s}' "$PB" $$ > "$KOUJOU_STATE/loop/abc/lock"
check "kj-po8.4: update refuses while a loop is running, naming its project" bash -c 'o=$(HOME="$1" "$0" update); test $? = 1 && echo "$o" | grep -q "$2: koujou loop running"' "$KC/bin/koujou" "$WORK/home" "$PB"
printf '{"project": "%s", "pid": 999999}' "$PB" > "$KOUJOU_STATE/loop/abc/lock"
check "kj-po8.4: a lock left by a loop that is gone does not hold update" bash -c 'HOME="$1" "$0" update | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
export KOUJOU_STATE="$WORK/state"

LC="$WORK/loosen"; mkdir -p "$LC/skills/x" && cd "$LC" && git init -q -b main
printf -- '---\nname: x\n---\nIntro.\n\n<!-- protected: budgets -->\nAt most 3 builders.\n<!-- /protected -->\n\nkoujou spawned <task> --role builder\nkoujou spawned <epic> --role validator\nEach reviewer has a time box of 30 minutes.\nPlain words.\n' > skills/x/SKILL.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm base
lc_try() { git checkout -q -B "$1" main && sed -i.bak "$2" skills/x/SKILL.md && rm -f skills/x/SKILL.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "$1"; }
lc_try protected 's/At most 3 builders/At most 5 builders/'
lc_try spawn '/role validator/d'
lc_try lowered 's/30 minutes/20 minutes/'
lc_try neutral 's/Plain words./Plainer words, said once./'
LS="$TESTS_DIR/../scripts/loosening-check.sh"
check "kj-po8.4: the loosening check flags an edit inside a protected section" bash -c 'o=$(bash "$0" main protected); test $? = 1 && echo "$o" | grep -q "protected section changed: skills/x/SKILL.md:7"' "$LS"
check "kj-po8.4: the loosening check flags a removed koujou spawned line" bash -c 'o=$(bash "$0" main spawn); test $? = 1 && echo "$o" | grep -q "koujou spawned lines 2 -> 1"' "$LS"
check "kj-po8.4: the loosening check flags a lowered time box" bash -c 'o=$(bash "$0" main lowered); test $? = 1 && echo "$o" | grep -q "a limit lowered"' "$LS"
check "kj-po8.4: the loosening check passes a neutral edit" bash -c 'bash "$0" main neutral | grep -q "nothing flagged"' "$LS"
check "kj-po8.4: the factory's skills and workers mark their protected sections" bash -c 'for f in skills/factory-run/SKILL.md skills/factory-retro/SKILL.md agents/factory-reviewer.md agents/factory-validator.md skills/factory/reference/blockers.md; do grep -q "<!-- protected: " "$0/$f" || exit 1; test "$(grep -c "<!-- protected: " "$0/$f")" = "$(grep -c "<!-- /protected -->" "$0/$f")" || exit 1; done' "$TESTS_DIR/.."

finish
