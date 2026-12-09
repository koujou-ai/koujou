#!/bin/bash
# Tier 1: koujou board: init lists the project for the board, and the board is koujou-ui or says how to install it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"

echo "  koujou board"
check "init puts the project on the board's list" bash -c 'd=$(mktemp -d) && cd "$d" && git init -q && KOUJOU_STATE="$d/state" "$0" init >/dev/null 2>&1 && grep -qx "$(pwd)" "$d/state/projects"' "$K"
check "board runs koujou-ui, or says how to install it" bash -c 'out=$("$0" board list 2>&1); rc=$?; [ $rc = 0 ] || echo "$out" | grep -q "npm install -g ."' "$K"

finish
