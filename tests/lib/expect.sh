# Sourced by scenario expect scripts. Each check prints one line; `finish` sets the exit code.
FAILS=0
ok()   { printf '    ok    %s\n' "$1"; }
fail() { printf '    FAIL  %s\n' "$1"; FAILS=$((FAILS+1)); }
check() { # check "<what>" <command...>
  local what="$1"; shift
  # KOUJOU_CHECK=<pattern>: run only the checks whose name matches, for an acceptance check or a re-check after a rebase.
  if [[ -n "${KOUJOU_CHECK:-}" && ! "$what" =~ $KOUJOU_CHECK ]]; then return 0; fi
  if "$@" >/dev/null 2>&1; then ok "$what"; else fail "$what"; fi
}
report_has() { # report_has "<what>" <extended regex>   — against the agent's final report ($REPORT)
  if grep -Eqi -- "$2" "$REPORT"; then ok "$1"; else fail "$1 (report does not match /$2/)"; fi
}
report_lacks() {
  if grep -Eqi -- "$2" "$REPORT"; then fail "$1 (report matches /$2/)"; else ok "$1"; fi
}
finish() { [ "$FAILS" -eq 0 ]; }
only_sections() { # only_sections "$0": with KOUJOU_CHECK set, run only the sections a matching check needs (sections.py)
  [[ -n "${KOUJOU_CHECK:-}" && "${KOUJOU_ALL_SECTIONS:-}" != "$1" ]] || return 0   # set: this script runs whole
  local s; s="$(python3 "$(dirname "${BASH_SOURCE[0]}")/sections.py" "$1" "$KOUJOU_CHECK")" || return 0
  KOUJOU_ALL_SECTIONS="$1" bash -c "$s" "$1" && exit 0
  # a section the reading missed is a false FAIL: only a run of every section may fail
  echo "  a check failed with sections skipped: running every section"
  KOUJOU_ALL_SECTIONS="$1" exec bash "$1"
}
