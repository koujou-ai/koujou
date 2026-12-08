# Sourced by tests/run.sh and tests/lib/cli.sh, so a test file run alone gets the same environment as the suite.
#   koujou_shims            DO_NOT_TRACK=1, and the stand-ins of this directory on the PATH where the machine needs one
#   koujou_file_matches F   false when KOUJOU_CHECK is set and no check test file F names can match it
KOUJOU_SHIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" 2>/dev/null && pwd)"
# Only bash says where a sourced file is. Sourced by another shell (zsh, at a prompt) the directory above is the current
# one, no stand-in reaches the PATH, and where git's hooks are binaries every `bd init` of a test then copies them into
# its project. So a stand-in that is not beside this file ends the sourcing, loudly.
if [ ! -f "$KOUJOU_SHIM_DIR/bd/bd" ]; then
  echo "tests/lib/shim/env.sh: no stand-ins beside it. It is for bash (no other shell says where a sourced file is): run 'bash tests/run.sh' or 'bash tests/cli/test_<area>.sh'" >&2
  return 1 2>/dev/null || exit 1
fi

koujou_shims() {
  export DO_NOT_TRACK=1   # the suite's bd calls send no usage metrics
  # the suite calls `timeout DURATION COMMAND`, which macOS does not have
  command -v timeout >/dev/null 2>&1 || koujou_path_add "$KOUJOU_SHIM_DIR/timeout"
  if command -v bd >/dev/null 2>&1 && koujou_binary_hooks; then
    # the stand-in runs the bd found here, before it was on the PATH: no wrapper that calls `bd` again can loop back
    [[ "$(command -v bd)" == "$KOUJOU_SHIM_DIR/bd/bd" ]] || export KOUJOU_REAL_BD="$(command -v bd)"
    koujou_path_add "$KOUJOU_SHIM_DIR/bd"
  fi
}

koujou_path_add() { case ":$PATH:" in *":$1:"*) ;; *) export PATH="$1:$PATH" ;; esac; }

koujou_binary_hooks() { # does git's hooks path (global or system: what `bd init` in a new repository finds) hold a hook that is not a script?
  local dir f
  dir="$(git config --global --type=path --get core.hooksPath 2>/dev/null)" ||
    dir="$(git config --system --type=path --get core.hooksPath 2>/dev/null)" || return 1
  [[ -d $dir ]] || return 1
  for f in "$dir"/*; do
    [[ -f $f && -x $f ]] || continue
    [[ "$(head -c2 "$f" 2>/dev/null | LC_ALL=C tr -d '\0')" == '#!' ]] || return 0
  done
  return 1
}

koujou_file_matches() { # koujou_file_matches <test file>: a filtered run starts only the files that can have a matching check
  [[ -n "${KOUJOU_CHECK:-}" ]] || return 0
  python3 - "$1" "$KOUJOU_CHECK" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
try:
    rx = re.compile(sys.argv[2])
except re.error:
    sys.exit(0)  # bash's regex, not Python's: let check() judge it
raw = re.findall(r'\bcheck\s+"((?:[^"\\]|\\.)*)"', text)
# a name built at run time ($var, $(...)) or in single quotes cannot be read here, so such a file always runs
dynamic = re.search(r"\bcheck\s+'", text) or any(re.search(r'(?<!\\)[$`]', n) for n in raw)
sys.exit(0 if dynamic or any(rx.search(re.sub(r'\\(.)', r'\1', n)) for n in raw) else 1)
PY
}
