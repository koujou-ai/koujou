#!/bin/bash
# Tier 1: koujou awake keeps the machine awake with a stand-in caffeinate.
. "$(dirname "$0")/../lib/cli.sh" || exit 1

echo "  koujou awake"
export KOUJOU_STATE="$WORK/state"
# The stand-in idles for as long as this file's WORK is there: longer than the stop check waits for it to be gone, so
# only `awake stop` can have ended it by then, and one that a stop did not end goes when the file exits.
mkdir -p "$WORK/fakebin"; printf '#!/bin/bash\nwhile [ -e "$0" ]; do sleep 1; done\n' > "$WORK/fakebin/caffeinate"; chmod +x "$WORK/fakebin/caffeinate"
check "awake start keeps the machine awake and records the pid" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "keeping this machine awake" && kill -0 "$(cat "$KOUJOU_STATE/awake.pid")"' "$WORK/fakebin"
check "awake start twice does not start a second keeper" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "already"' "$WORK/fakebin"
check "awake status reports it" bash -c 'koujou awake status | grep -q "awake (pid"'
# `awake stop` signals the keeper and returns; the keeper is gone once the signal has reached it and it has been reaped,
# which a busy machine does not do at once. So the check polls for that, and the 300 s only stop a hang.
check "awake stop ends it" bash -c 'p=$(cat "$KOUJOU_STATE/awake.pid"); koujou awake stop | grep -q "stopped" || exit 1
  end=$((SECONDS + 300)); while kill -0 "$p" 2>/dev/null && [ $SECONDS -lt $end ]; do sleep 0.1; done
  ! kill -0 "$p" 2>/dev/null && test ! -e "$KOUJOU_STATE/awake.pid"'
export KOUJOU_STATE="$WORK/state"

finish
