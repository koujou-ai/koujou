#!/bin/bash
# p0-shim-guard: the stand-ins of tests/lib/shim reach every way a test's `bd init` is run, or the run ends with an error.
# Without the bd stand-in, on a machine whose git hooks are binaries, each `bd init` copies them into its project and the
# next commit there fails. Two ways around it were open: tests/lib/shim/env.sh sourced by a shell that is not bash (it then
# looked for its stand-ins in the current directory, and said nothing), and a scenario's setup.sh run on its own, as
# /factory-test runs it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
H="$TESTS_DIR/lib/shim/env.sh"
plain_path() { # the PATH without a bd that is a script (this suite's stand-in), so the bd a fixture starts with is the machine's
  local d out= IFS=:
  for d in $PATH; do
    [[ -f $d/bd && "$(head -c2 "$d/bd" | LC_ALL=C tr -d '\0')" == '#!' ]] && continue
    out="${out:+$out:}$d"
  done
  echo "$out"
}

echo "  env.sh where its stand-ins are not beside it"
mkdir -p "$WORK/alone" && cp "$H" "$WORK/alone/env.sh"   # what a shell that cannot say where the file is makes of it
check "p0-shim-guard: env.sh with no stand-in beside it fails, and says it is for bash" bash -c '. "$0" 2>"$1"; [ $? != 0 ] && grep -q "is for bash" "$1"' "$WORK/alone/env.sh" "$WORK/alone.err"
check "p0-shim-guard: …and defines nothing a caller could go on with" bash -c '. "$0" 2>/dev/null; ! declare -F koujou_shims >/dev/null' "$WORK/alone/env.sh"
# zsh is the shell of a macOS prompt; where there is none, the two checks above are the ones that count
check "p0-shim-guard: sourced by zsh, env.sh fails where it used to look in the current directory" bash -c 'command -v zsh >/dev/null 2>&1 || exit 0; cd / && ! zsh -f -c ". \"$0\"" 2>/dev/null' "$H"
check "p0-shim-guard: sourced by bash, env.sh still finds its stand-ins" bash -c '. "$0" && [ -f "$KOUJOU_SHIM_DIR/bd/bd" ] && declare -F koujou_shims >/dev/null' "$H"

echo "  a setup that cannot load"
C="$WORK/co"; mkdir -p "$C/tests/cli" "$C/bin" && cp "$TESTS_DIR/run.sh" "$C/tests/" && cp -R "$TESTS_DIR/lib" "$C/tests/"
printf '#!/bin/bash\n' > "$C/bin/koujou"; chmod +x "$C/bin/koujou"; rm "$C/tests/lib/shim/env.sh"
printf '%s\n' '. "$(dirname "$0")/../lib/cli.sh" || exit 1' 'check "one" true' finish > "$C/tests/cli/test_x.sh"
check "p0-shim-guard: a test file whose setup cannot load ends with an error, not as a skip" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(bash "$0/tests/cli/test_x.sh" 2>&1); [ $? != 0 ] && ! echo "$o" | grep -q "skip"' "$C"
check "p0-shim-guard: tests/run.sh stops before any tier when env.sh cannot load" bash -c 'unset KOUJOU_CHECK KOUJOU_ALL_SECTIONS; o=$(bash "$0/tests/run.sh" static 2>&1); [ $? = 2 ] && ! echo "$o" | grep -q "^static"' "$C"

echo "  a scenario's fixture built on its own"
check "p0-shim-guard: tests/lib/todo.sh sets DO_NOT_TRACK=1, so a setup run alone sends no usage metrics" env -u DO_NOT_TRACK bash -c '. "$0" && [ "$DO_NOT_TRACK" = 1 ]' "$TESTS_DIR/lib/todo.sh"
command -v bd >/dev/null 2>&1 || { echo "  skip  the fixture checks: bd (beads) is not installed"; finish; exit; }   # the checks above still count
# git's hooks path is set in a config file of the check's own (GIT_CONFIG_GLOBAL), never in this machine's
P="$(plain_path)"; mkdir -p "$WORK/binhooks"; cp "$(PATH="$P" type -P true)" "$WORK/binhooks/pre-commit"; cp "$WORK/binhooks/pre-commit" "$WORK/pristine"
printf '[core]\n\thooksPath = %s\n[user]\n\tname = koujou test\n\temail = test@koujou.invalid\n' "$WORK/binhooks" > "$WORK/bin.gitconfig"
# as a setup.sh does: source todo.sh, call todo_repo; here with no stand-in on the PATH it starts from
cat > "$WORK/fixture.sh" <<'SH'
. "$1"; todo_repo "$2" || exit 1
SH
check "p0-shim-guard: with a binary hook on git's hooks path, the todo fixture builds on its own" bash -c 'PATH="$0" GIT_CONFIG_GLOBAL="$1" timeout 120 bash "$2" "$3" "$4"' "$P" "$WORK/bin.gitconfig" "$WORK/fixture.sh" "$TESTS_DIR/lib/todo.sh" "$WORK/sc"
check "p0-shim-guard: …no hook was copied into it, and the hook git runs there is the machine's, unchanged" bash -c 'cd "$0/sc/todo" && test ! -e .beads/hooks/pre-commit && cmp "$0/pristine" "$0/binhooks/pre-commit" && [ "$(GIT_CONFIG_GLOBAL="$0/bin.gitconfig" git config --get core.hooksPath)" = "$0/binhooks" ]' "$WORK"
check "p0-shim-guard: …and a commit in the fixture works" env GIT_CONFIG_GLOBAL="$WORK/bin.gitconfig" bash -c 'cd "$0/sc/todo" && echo a > f && git add f && timeout 60 git commit -qm x' "$WORK"
finish
