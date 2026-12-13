#!/usr/bin/env python3
"""koujou defer <epic-id> | --label factory:pass-<n>
When nothing of the run is ready, in flight or live, move out of it, as factory:deferred, each remaining task that is
not built and waits, directly or through other such tasks, behind an open gate or an open factory:needs-user bead:
`bd update <task> --parent "" --add-label factory:deferred` (blockers.md, stage 3). The gate stays, so the task returns
to `bd ready` once its input is supplied, for the next pass. Each id moved goes on the run's `deferred`.

It never moves a task in progress, built (`built_at`) or labelled factory:stuck, nor one behind a one-way hold or a
stuck task, and it moves nothing while anything of the run can still be built: then the run is not finished, only
waiting on its builders. The run is read as koujou next reads it (one `bd export`).

Prints each task it moved; exit 0 when it moved one, 1 when there was nothing to move, 2 when the call is wrong."""
import sys

from koujou_lib import append_list, bd_write, export, labels, load, meta  # noqa: E402

NX = load("next")
DEFERRED = "factory:deferred"
ASK = "factory:needs-user"
STUCK = "factory:stuck"


def movable(issues, remaining):
    """The ids of the remaining tasks to move out: open, not built, not stuck, with at least one open blocker, each of
    which is an open gate, an open factory:needs-user bead, or another task to move. Taken to a fixed point, so a task
    behind one that waits on a gate goes with it, and one that also waits on anything else (a stuck task, a one-way
    hold, a task being built) stays."""
    out = {d["id"] for d in remaining
           if d.get("status") == "open" and not meta(d).get("built_at") and STUCK not in labels(d)}

    def waits_out(i):
        b = issues.get(i)
        return b is not None and (b.get("issue_type") == "gate" or ASK in labels(b))

    while True:
        keep = set()
        for i in out:
            blockers = [b for b in NX.deps(issues[i], "blocks") if not NX.finished(issues.get(b))]
            if blockers and all(b in out or waits_out(b) for b in blockers):
                keep.add(i)
        if keep == out:
            return sorted(out)
        out = keep


def main(args):
    usage = "usage: koujou defer <epic-id> | --label factory:pass-<n>"
    if len(args) == 2 and args[0] == "--label" and args[1].startswith("factory:pass-"):
        sel = args[1]
    elif len(args) == 1 and not args[0].startswith("-"):
        sel = args[0]
    else:
        print(usage, file=sys.stderr)
        return 2
    issues = export()
    holder, members = NX.run_of(issues, sel)
    tasks, remaining, ready, flight, live, _ = NX.standing(issues, members)
    if ready or flight or live:
        print(f"nothing to defer: {len(ready)} ready, {len(flight)} in flight and {len(live)} live in {sel} can still be built")
        return 1
    ids = movable(issues, remaining)
    if not ids:
        print(f"nothing to defer in {sel}: no unbuilt task waits only behind a gate or an ask")
        return 1
    moved = []
    for i in ids:
        r = bd_write("update", i, "--parent", "", "--add-label", DEFERRED)
        if r.returncode != 0:
            print(f"could not defer {i}: {r.stderr.strip() or 'bd update failed'}", file=sys.stderr)
            continue
        moved.append(i)
        if holder is not None:
            append_list(holder["id"], "deferred", i)
        print(f"deferred {i}  {issues[i].get('title', '')}")
    return 0 if moved else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
