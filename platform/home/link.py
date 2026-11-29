"""Make a home directory hold what a manifest describes.

What the last manifest applied here described, and this one doesn't, is
removed. Nothing is touched that Nix didn't put there: if such a file is
in the way, it is reported and nothing at all is changed.

A step that fails doesn't stop the others. What was done is recorded,
what wasn't is tried again on the next run, and this run fails.

Only the standard library is used, so the interpreter is all it needs.
"""

import argparse
import dataclasses
import errno
import json
import os
import sys
from pathlib import Path

# The manifest format this reads and writes.
#
# Careful: the state saved in every home directory is in this format too.
# After a change here, a linker meeting state of another version ignores it
# and forgets every link it made, on upgrade and on rollback alike. A new
# `type`, or a new field with a default, needs no new version.
VERSION = 1

# Links to these were made by Nix, by us or by something before us. One can
# always be replaced, since what it points to can always be had again.
#
# The second is where the system keeps each user's files, and where our own
# links point: `root` in `default.nix`.
MANAGED = ("/nix/store/", "/etc/home-files/")

# Where the last manifest applied is kept, relative to the home directory.
STATE = ".local/state/home-files/manifest.json"

# A manifest's entries: where each thing goes, and a description of it.
Entries = dict[str, dict[str, str]]


@dataclasses.dataclass
class Step:
    """One change to the home directory.

    `op` is one of:

    - `remove`: a link of ours that is no longer wanted.
    - `link`: nothing is there yet.
    - `replace`: a link made by Nix is there, pointing elsewhere.
    - `conflict`: something else is there. It can't be applied.
    """

    op: str
    path: str
    target: Path
    source: str | None = None


def log(message: str) -> None:
    print(message, file=sys.stderr)


def link_target(path: Path) -> str | None:
    """What a path links to, or None when it isn't a link."""
    return os.readlink(path) if path.is_symlink() else None


def load_wanted(manifest: Path) -> Entries:
    """What we are asked for.

    Anything not understood is an error, before anything is touched.
    """
    wanted = json.loads(manifest.read_text())

    if wanted["version"] != VERSION:
        sys.exit(
            f"Manifest is version {wanted['version']}, and this linker reads {VERSION}"
        )

    entries: Entries = wanted["entries"]
    unknown = sorted({entry["type"] for entry in entries.values()} - {"symlink"})

    if unknown:
        sys.exit(f"Don't know how to make: {', '.join(unknown)}")

    return entries


def load_applied(state: Path) -> Entries:
    """What we left behind last time.

    Entries we don't understand were written by a newer linker, and are no
    longer ours to remove.
    """
    if not state.exists():
        return {}

    applied = json.loads(state.read_text())

    if applied["version"] != VERSION:
        log(f"Ignoring {state}: it is version {applied['version']}")
        return {}

    return {
        path: entry
        for path, entry in applied["entries"].items()
        if entry["type"] == "symlink"
    }


def plan(wanted: Entries, applied: Entries, home: Path) -> list[Step]:
    """The steps from what was applied to what is wanted.

    Reads the disk and changes nothing.
    """
    steps = []

    for path, entry in applied.items():
        target = home / path

        # Only if it is still what we left there.
        if path not in wanted and link_target(target) == entry["source"]:
            steps.append(Step("remove", path, target))

    for path, entry in wanted.items():
        target = home / path
        source = entry["source"]
        current = link_target(target)

        if current == source:
            continue
        elif not os.path.lexists(target):
            op = "link"
        elif current is not None and current.startswith(MANAGED):
            op = "replace"
        else:
            op = "conflict"

        steps.append(Step(op, path, target, source))

    return steps


def apply(step: Step, home: Path) -> None:
    """Carry out one step of a plan."""
    if step.op == "remove":
        step.target.unlink()

        # And the directories it leaves empty, up to the home directory.
        for parent in list(Path(step.path).parents)[:-1]:
            try:
                (home / parent).rmdir()
            except OSError as failure:
                if failure.errno != errno.ENOTEMPTY:
                    raise

                break

    elif step.op == "link":
        assert step.source is not None
        step.target.parent.mkdir(parents=True, exist_ok=True)
        os.symlink(step.source, step.target)

    # Swapped in with a rename, so the file is never missing.
    elif step.op == "replace":
        assert step.source is not None
        new = step.target.with_name(f"{step.target.name}.new")
        new.unlink(missing_ok=True)
        os.symlink(step.source, new)
        os.replace(new, step.target)

    log(f"{step.op} {step.target}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Make a home directory hold what a manifest describes."
    )
    parser.add_argument(
        "manifest",
        type=Path,
        help="what is wanted: { version, entries: { <path>: { type, source } } }",
    )
    parser.add_argument("home", type=Path, help="the directory to fill")
    parser.add_argument(
        "--dry-run", action="store_true", help="print the plan and change nothing"
    )
    args = parser.parse_args()

    home: Path = args.home
    state = home / STATE
    wanted = load_wanted(args.manifest)
    applied = load_applied(state)
    steps = plan(wanted, applied, home)

    if args.dry_run:
        json.dump(
            [dataclasses.asdict(step) for step in steps],
            sys.stdout,
            default=str,
            indent=2,
        )
        return

    conflicts = [step for step in steps if step.op == "conflict"]

    if conflicts:
        for step in conflicts:
            log(f"{step.target} is in the way, and was not put there by Nix")

        sys.exit(1)

    failed = set()

    for step in steps:
        try:
            apply(step, home)
        except OSError as failure:
            log(f"Could not {step.op} {step.target}: {failure}")
            failed.add(step.path)

    # What is there now: what was wanted, except where a step failed. There
    # it is still whatever was applied before, to be tried again next time.
    present = {path: entry for path, entry in wanted.items() if path not in failed}
    present |= {path: entry for path, entry in applied.items() if path in failed}

    state.parent.mkdir(parents=True, exist_ok=True)
    new = state.with_name(f"{state.name}.new")
    new.write_text(json.dumps({"version": VERSION, "entries": present}))
    os.replace(new, state)

    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
