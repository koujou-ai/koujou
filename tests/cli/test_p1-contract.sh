#!/bin/bash
# p1-contract: the two numbers phase 1 reads from the contract with the board are at its top level:
# check_record_hours (how long the record of a passed check counts) and gate_timeout_minutes (when a hung gate is
# killed). koujou-ui keeps a copy of the contract, and each repository's contract test fails when the copies differ.
# The board is another repository, so the second check runs this one's contract test, the static check, against
# stand-in boards in $WORK: it must fail a board whose copy lacks either number. Reads files only: no beads.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$(cd "$TESTS_DIR/.." && pwd)"

echo "  bin/contract.json"
check "p1-contract: the contract has check_record_hours 24 and gate_timeout_minutes 60 at its top level" python3 - "$R/bin/contract.json" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
for key, want in (("check_record_hours", 24), ("gate_timeout_minutes", 60)):
    assert c.get(key) == want, (key, c.get(key))
PY

echo "  the board's copy"
board() { # board <name> [key]: a stand-in koujou-ui checkout, $WORK/<name>, whose copy is this contract less one top-level key
  mkdir -p "$WORK/$1/server" && python3 - "$R/bin/contract.json" "$WORK/$1/server/contract.json" "${2:-}" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
c.pop(sys.argv[3], None)
json.dump(c, open(sys.argv[2], "w"))
PY
}
differs() { # differs <name>: the static check, told that board is koujou-ui, fails its copy as not this contract
  local out; out="$(KOUJOU_UI="$WORK/$1" python3 "$R/tests/static/check.py" 2>&1)"
  grep -q '^  FAIL  bin/contract.json and .* differ' <<<"$out"
}
held_equal() {
  board whole && ! differs whole || return 1   # a whole copy is equal: the two failures below are the missing number's
  board no-hours check_record_hours && differs no-hours || return 1
  board no-timeout gate_timeout_minutes && differs no-timeout
}
check "p1-contract: the board's copy is equal: the static check passes a board with a whole copy and fails one whose copy lacks either number" held_equal

finish
