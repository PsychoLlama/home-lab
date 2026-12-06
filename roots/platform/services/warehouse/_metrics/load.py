"""Load the metrics archive into the warehouse.

The archive is a file for each day of a scrape job:
`<dir>/<job>/<year>/<date>.jsonl`. Each is loaded once, as the hours of
its series, and again if it was written again: `metrics-archive --since`
does that, for history that arrived late.

Nothing here is the only copy. Drop the `metrics` schema and the next
run loads every file again.

`psql` does the work, and finds the warehouse from its environment. Only
the standard library is used, so the interpreter is all it needs.
"""

import datetime
import os
import pathlib
import subprocess
import sys

# All from `default.nix`: where the archive is, and the SQL beside this.
DIRECTORY = pathlib.Path(os.environ["ARCHIVE_DIR"])
SQL = pathlib.Path(os.environ["WAREHOUSE_SQL"])

# Stop at the first statement that fails, and say only what went wrong.
PSQL = ["psql", "--quiet", "--no-psqlrc", "--set", "ON_ERROR_STOP=1"]


def loaded() -> dict[tuple[str, str], int]:
    """When each file in the warehouse was written, by job and day."""
    rows = subprocess.run(
        [*PSQL, "--tuples-only", "--no-align", "--field-separator", "\t"]
        + ["--command", "select job, day, modified from metrics.file"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.splitlines()

    return {(job, day): int(modified) for job, day, modified in map(str.split, rows)}


def load(file: pathlib.Path, job: str, modified: int) -> None:
    """Replace a day of a job with what its file holds."""
    with file.open("rb") as lines:
        subprocess.run(
            [*PSQL, "--single-transaction", "--file", SQL / "load.sql"]
            + ["--set", f"job={job}"]
            + ["--set", f"day={file.stem}"]
            + ["--set", f"modified={modified}"],
            check=True,
            stdin=lines,
        )


def main() -> None:
    subprocess.run([*PSQL, "--file", SQL / "schema.sql"], check=True)

    known = loaded()
    count = 0

    for file in sorted(DIRECTORY.glob("*/*/*.jsonl")):
        job = file.parts[-3]
        modified = file.stat().st_mtime_ns

        # Anything not named for a day is a mistake, and fails the load.
        datetime.date.fromisoformat(file.stem)

        if known.get((job, file.stem)) != modified:
            load(file, job, modified)
            count += 1

    print(f"{count} files loaded", file=sys.stderr, flush=True)


if __name__ == "__main__":
    main()
