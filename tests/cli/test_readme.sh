#!/bin/bash
# Tier 1: the README tells a new user how to run the factory without a chat (kj-07q.1).
. "$(dirname "$0")/../lib/cli.sh" || exit 1

echo "  the README tells a new user how to run the factory without a chat (kj-07q.1)"
RD="$TESTS_DIR/../README.md"
check "kj-07q.1: the README has a section on running without a chat, at most 250 words, naming the loop's commands, the notifications log, the board and the design" python3 -c 'import re,sys,pathlib
t = pathlib.Path(sys.argv[1]).read_text()
m = re.search(r"^## [^\n]*without a chat[^\n]*\n.*?(?=^## |\Z)", t, re.S | re.M | re.I)
assert m, "no section"
s = m.group(0)
for need in ["koujou loop start --epic", "--queue", "koujou approve", "koujou supply", "koujou release", "koujou loop status", "koujou loop log", "koujou loop stop", "~/.koujou/notifications.log", "board", "](docs/design/loop.md)"]:
    assert need in s, need
assert len(s.split()) <= 250, len(s.split())' "$RD"
check "kj-07q.1: the README no longer says the factory merges on the owner's approval" bash -c '! grep -q -i -e "merges when you approve" -e "merge with your approval" -e "Approve, and the factory merges it" "$0"' "$RD"
check "kj-07q.1: the pull request bullet, the /factory-ship row and step 5 each say the factory merges once the pull request is mergeable" bash -c 'grep "^\* \*\*Ships by pull request:\*\*" "$0" | grep -q "mergeable" && grep "^| ./factory-ship. |" "$0" | grep -q "mergeable" && grep "^\*\*5\. It ships\.\*\*" "$0" | grep -q "mergeable"' "$RD"

finish
