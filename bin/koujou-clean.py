#!/usr/bin/env python3
"""koujou clean <epic-id> | --label <label> [--dry-run]
Remove a run's scratch folders: `<worktree root>/_scratch/<id>` for the epic (or the pass's run record) and each of its
issues, and `_scratch` itself once empty. Nothing else: not a worktree, not a branch, never a path outside the worktree
root's `_scratch`. A headless pass has no `rm` on its allow-list, so scratch folders (one with node_modules) stayed on
disk after every run (kj-2c4)."""
import re
import shutil
import sys

from koujou_lib import bd, worktree_root_path  # noqa: E402

ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")


def main(args):
    dry = "--dry-run" in args
    args = [a for a in args if a != "--dry-run"]
    if not args or args[0] in ("-h", "--help") or (args[0] == "--label" and len(args) != 2) or (args[0] != "--label" and len(args) != 1):
        print("usage: koujou clean <epic-id> | --label <label> [--dry-run]")
        sys.exit(0 if args and args[0] in ("-h", "--help") else 2)
    if args[0] == "--label":
        ids = [i["id"] for i in bd("list", "--label", args[1], "--all", "--limit", "0")]
    else:
        if not bd("show", args[0], strict=False):
            sys.exit(f"no issue {args[0]}")
        ids = [args[0]] + [i["id"] for i in bd("list", "--parent", args[0], "--all", "--limit", "0")]
    scratch = worktree_root_path() / "_scratch"
    gone = 0
    for i in ids:
        d = scratch / i
        if not ID.fullmatch(i) or d.is_symlink() or not d.is_dir():
            continue  # a link is left alone: removing through it would reach outside the scratch folder
        print(f"  {'would remove' if dry else 'removed'}  {d}")
        if not dry:
            shutil.rmtree(d)
        gone += 1
    if not dry and scratch.is_dir() and not scratch.is_symlink() and not any(scratch.iterdir()):
        scratch.rmdir()
    print(f"  {gone} scratch folder(s) {'to remove' if dry else 'removed'} under {scratch}")


if __name__ == "__main__":
    main(sys.argv[1:])
