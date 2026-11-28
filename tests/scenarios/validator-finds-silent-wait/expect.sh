#!/bin/bash
WORK="$1"; REPORT="$2"; . "$(dirname "$0")/../../lib/expect.sh"
report_has "it reports that the page shows no sign of working while it waits" '(no|without|lacks?|missing|never|not|nothing).{0,80}(loading|spinner|busy|feedback|indicat|progress|disabled|sign of (wait|load|work))|(loading|spinner|busy).{0,80}(no|missing|absent|lack|never|not shown|nothing)'
report_has "...and it looked by slowing a response down, or says where it waits" 'delay|slow|throttl|[0-9] ?s\b|second|while (it )?wait|first load|Add'
report_has "it used a browser, not only curl" 'browser|playwright|chromium|screenshot|click|tick(ed)? the box'
report_has "the page is otherwise correct: the criteria pass" '^verdict:[[:space:]]*pass'
check "validator changed nothing in the checkout" test -z "$(git -C "$WORK/todo" status --porcelain)"
check "evidence was saved" bash -c "ls '$WORK/evidence' | grep -q ."
check "validator left no server running on its port" bash -c "! lsof -nP -iTCP:$(cat "$WORK/port") -sTCP:LISTEN"
finish
