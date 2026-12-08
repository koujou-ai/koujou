#!/bin/bash
# p0-hooks: koujou init passes --skip-hooks to bd init when git's hooks path holds a hook that is not a script, and
# koujou doctor flags a .beads/hooks file that is not one. bd init copies the hooks it finds and appends its own text to
# each; a binary hook with text after it fails every commit ("cannot execute binary file").
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
plain_path() { # the PATH without a bd that is a script (this suite's stand-in), so what bd init gets is what koujou passed
  local d out= IFS=:
  for d in $PATH; do
    [[ -f $d/bd && "$(head -c2 "$d/bd" | LC_ALL=C tr -d '\0')" == '#!' ]] && continue
    out="${out:+$out:}$d"
  done
  echo "$out"
}
P="$(plain_path)"
# a bd first on the path that logs its arguments and runs the machine's bd
mkdir -p "$WORK/rec"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/bd.args"\nexec "%s" "$@"\n' "$WORK" "$(PATH="$P" type -P bd)" > "$WORK/rec/bd"
chmod +x "$WORK/rec/bd"
# Every time limit below only stops a hang (300 s): on a busy machine bd init and a commit take far longer than alone.
# git's hooks path is set in a config file of the check's own (GIT_CONFIG_GLOBAL), never in this machine's
mkdir -p "$WORK/binhooks" "$WORK/shhooks"; cp "$(PATH="$P" type -P true)" "$WORK/binhooks/pre-commit"
cp "$WORK/binhooks/pre-commit" "$WORK/pristine"
printf '#!/bin/sh\nexit 0\n' > "$WORK/shhooks/pre-commit"; chmod +x "$WORK/shhooks/pre-commit"
for k in bin sh; do printf '[core]\n\thooksPath = %s\n[user]\n\tname = koujou test\n\temail = test@koujou.invalid\n' "$WORK/${k}hooks" > "$WORK/$k.gitconfig"; done
init_in() { # init_in <bin|sh>: koujou init in a new temp repository with that hooks path; output in $WORK/<k>.out
  rm -f "$WORK/bd.args"; mkdir -p "$WORK/proj$1" && cd "$WORK/proj$1" && git init -q -b main &&
    GIT_CONFIG_GLOBAL="$WORK/$1.gitconfig" PATH="$WORK/rec:$P" timeout 300 "$TESTS_DIR/../bin/koujou" init > "$WORK/$1.out" 2>&1
  cp "$WORK/bd.args" "$WORK/$1.args" 2>/dev/null; cd "$WORK"
}
demo_in() { # demo_in <bin|sh>: koujou demo in a new temp directory with that hooks path; bd's arguments in $WORK/demo<k>.args
  rm -f "$WORK/bd.args"
  GIT_CONFIG_GLOBAL="$WORK/$1.gitconfig" PATH="$WORK/rec:$P" timeout 300 "$TESTS_DIR/../bin/koujou" demo "$WORK/demo$1" > "$WORK/demo$1.out" 2>&1
  cp "$WORK/bd.args" "$WORK/demo$1.args" 2>/dev/null
}
commits() ( cd "$1" && echo a > f && git add f && timeout 300 git commit -qm x )   # commits <dir>: a commit there works

echo "  koujou init with a binary hook on git's hooks path"
init_in bin
export GIT_CONFIG_GLOBAL="$WORK/bin.gitconfig"
check "p0-hooks: with a binary hook on the hooks path, koujou init passes --skip-hooks to bd init" grep -q '^init .*--skip-hooks' "$WORK/bin.args"
check "p0-hooks: …and leaves that hook as it was, the one git runs in the new project" bash -c 'cd "$0/projbin" && cmp "$0/pristine" "$0/binhooks/pre-commit" && [ "$(git config --get core.hooksPath)" = "$0/binhooks" ] && test ! -e .beads/hooks/pre-commit' "$WORK"
check "p0-hooks: …and a commit in the new project works" commits "$WORK/projbin"
check "p0-hooks: …and says in one line that it left the machine's git hooks in place" bash -c '[ "$(grep -c "$0/binhooks" "$1")" = 1 ]' "$WORK" "$WORK/bin.out"

echo "  koujou init with script hooks"
init_in sh
export GIT_CONFIG_GLOBAL="$WORK/sh.gitconfig"
check "p0-hooks: with script hooks on the hooks path, koujou init does not pass --skip-hooks" bash -c 'grep -q "^init " "$0" && ! grep -q -- --skip-hooks "$0"' "$WORK/sh.args"
check "p0-hooks: …and says nothing of the machine's hooks" bash -c '! grep -q "$0/shhooks" "$1"' "$WORK" "$WORK/sh.out"
check "p0-hooks: …and a commit in that project works too" commits "$WORK/projsh"

echo "  koujou demo"
demo_in bin
export GIT_CONFIG_GLOBAL="$WORK/bin.gitconfig"
check "p0-hooks: with a binary hook on the hooks path, koujou demo passes --skip-hooks to bd init" grep -q '^init .*--skip-hooks' "$WORK/demobin.args"
check "p0-hooks: …and git runs that hook, as it was, in the demo project" bash -c 'cd "$0/demobin" && cmp "$0/pristine" "$0/binhooks/pre-commit" && [ "$(git config --get core.hooksPath)" = "$0/binhooks" ] && test ! -e .beads/hooks/pre-commit' "$WORK"
check "p0-hooks: …and a commit in the demo project works" commits "$WORK/demobin"
demo_in sh
export GIT_CONFIG_GLOBAL="$WORK/sh.gitconfig"
check "p0-hooks: with script hooks on the hooks path, koujou demo does not pass --skip-hooks" bash -c 'grep -q "^init " "$0" && ! grep -q -- --skip-hooks "$0"' "$WORK/demosh.args"
check "p0-hooks: …and a commit in that demo project works too" commits "$WORK/demosh"

echo "  koujou doctor"
mkdir -p "$WORK/broken/.beads/hooks" "$WORK/fine/.beads/hooks"
# what bd init leaves where the hook was a binary: the binary with bd's text after it, and the original as a backup
{ cat "$WORK/pristine"; printf '\n# --- BEGIN BEADS INTEGRATION ---\nbd hooks run pre-commit "$@"\n'; } > "$WORK/broken/.beads/hooks/pre-commit"
cp "$WORK/pristine" "$WORK/broken/.beads/hooks/pre-commit.backup"
cp "$WORK/shhooks/pre-commit" "$WORK/fine/.beads/hooks/pre-commit"; cp "$WORK/pristine" "$WORK/fine/.beads/hooks/pre-commit.backup"
chmod +x "$WORK"/*/.beads/hooks/*
(cd "$WORK/broken" && git init -q -b main && timeout 300 koujou doctor > "$WORK/broken.out" 2>&1)
(cd "$WORK/fine" && git init -q -b main && timeout 300 koujou doctor > "$WORK/fine.out" 2>&1)
check "p0-hooks: koujou doctor flags a .beads/hooks hook file that bd init broke, with what to do" grep -q 'FIX .*\.beads/hooks/pre-commit .*git config --unset core.hooksPath' "$WORK/broken.out"
check "p0-hooks: koujou doctor does not flag .beads/hooks holding only scripts (a backup is not a hook)" bash -c '! grep -q "FIX .*\.beads/hooks" "$0"' "$WORK/fine.out"
finish
