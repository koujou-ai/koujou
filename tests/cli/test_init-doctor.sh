#!/bin/bash
# Tier 1: koujou init and doctor against real beads in a temp directory; the suite's own guards.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou init / doctor"
mkdir "$WORK/new" && cd "$WORK/new" && git init -q -b main
koujou init >/dev/null 2>&1
check "init creates .beads, FACTORY.md, AGENTS.md, CLAUDE.md" test -d .beads -a -f FACTORY.md -a -f AGENTS.md -a -f CLAUDE.md
check "AGENTS.md has exactly one factory block" test "$(grep -c 'BEGIN SOFTWARE FACTORY' AGENTS.md)" = 1
check "CLAUDE.md imports AGENTS.md" grep -qx '@AGENTS.md' CLAUDE.md
check "init leaves the factory's own files uncommitted" bash -c 'git status --porcelain | grep -q "FACTORY.md" && git status --porcelain | grep -q "AGENTS.md"'
check "init adds no beads blocks or other tools' files (bd init --skip-agents)" bash -c '! grep -q "BEGIN BEADS" AGENTS.md CLAUDE.md && test ! -e .codex -a ! -e .cursor -a ! -e .agents'
check "init installs the bd prime session hook" grep -q 'bd prime' .claude/settings.json
check "init names the identity bd committed with" bash -c 'd=$(mktemp -d) && cd "$d" && git init -q && KOUJOU_STATE="$d/state" "$0" init 2>&1 | grep -q "bd committed .* as "' "$TESTS_DIR/../bin/koujou"
koujou init >/dev/null 2>&1
check "init twice leaves one session hook" test "$(grep -c 'bd prime' .claude/settings.json)" = 1
check "init twice leaves one block and one import" test "$(grep -c 'BEGIN SOFTWARE FACTORY' AGENTS.md)$(grep -cx '@AGENTS.md' CLAUDE.md)" = 11
check "doctor fails while FACTORY.md is still the template" bash -c '! "$0" doctor' "$TESTS_DIR/../bin/koujou"
check "doctor says what to run" bash -c '"$0" doctor 2>&1 | grep -q "/factory-setup"' "$TESTS_DIR/../bin/koujou"
echo "kept" > "$WORK/keep" && mkdir "$WORK/has" && cd "$WORK/has" && git init -q -b main && printf '# Mine\n\nmy rules\n' > CLAUDE.md && printf '# Mine\n' > FACTORY.md
koujou init >/dev/null 2>&1
check "init keeps an existing FACTORY.md" test "$(cat FACTORY.md)" = "# Mine"
check "init keeps existing CLAUDE.md rules" grep -q 'my rules' CLAUDE.md

cd "$TESTS_DIR/fixtures/todo"
check "doctor accepts a current profile" bash -c '"$0" doctor 2>&1 | grep -q "ok    FACTORY.md"' "$TESTS_DIR/../bin/koujou"
mkdir "$WORK/old" && cd "$WORK/old" && git init -q -b main && koujou init >/dev/null 2>&1
grep -v -e '^## Security review' -e 'max_rebases' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
check "doctor flags a profile from an older factory, naming what is missing" bash -c '"$0" doctor 2>&1 | grep -q "predates.*Security review.*max_rebases"' "$TESTS_DIR/../bin/koujou"

grep -v -e '^## Test map' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
check "doctor flags a profile with no Test map" bash -c '"$0" doctor 2>&1 | grep -q "predates.*Test map"' "$TESTS_DIR/../bin/koujou"

mkdir -p "$WORK/prof/src/deep" && cd "$WORK/prof" && git init -q -b trunk && printf -- '- Base branch: `trunk`\n\n## Limits\n- max_agent_runs: 7\n- max_fix_depth: 2\n' > FACTORY.md
check "the helpers read FACTORY.md from the repository's top whatever directory they run in (koujou next and converge read ./FACTORY.md and fell back to defaults)" bash -c 'cd src/deep && test "$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.profile_base(), int(l.profile_limit(\"max_agent_runs\")), int(l.profile_limit(\"max_fix_depth\")))")" = "trunk 7 2"' "$TESTS_DIR/../bin"
git worktree add -q "$WORK/prof-wt" -b side 2>/dev/null || { git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init && git worktree add -q "$WORK/prof-wt" -b side; }
check "…and from a worktree whose checkout has no profile, the main checkout's" bash -c 'cd "$1" && test "$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.profile_base())")" = trunk' "$TESTS_DIR/../bin" "$WORK/prof-wt"

# The suite is now many files: both guards read every tests/cli/test_*.sh. A file gets the checkout's bin on its PATH
# from tests/lib/cli.sh, or by exporting it itself.
check "kj-0g3: no section of this suite unsets the state directory" bash -c '! grep -nE "^unset ([A-Z_]+ )*KOUJOU_STAT[E]" "$0" "$@"' "$TESTS_DIR"/cli/test_*.sh
check "kj-372: a bare koujou inside bash -c is the checkout under test" bash -c 'test "$(command -v koujou)" -ef "$0/../bin/koujou" && for f in "$0"/cli/test_*.sh; do grep -qF -e "$1" -e "$2" "$f" || exit 1; done' "$TESTS_DIR" '/../lib/cli.sh" || exit 1' 'export PATH="$TESTS_DIR/../bin:$PATH"'

finish
