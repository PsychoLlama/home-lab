"""Keep what a scrape job reported, as a file for each day.

Monitoring forgets what is older than its retention. Jobs that asked to be
archived are exported before then: every sample of a UTC day, exactly as
stored, to `<dir>/<job>/<year>/<date>.jsonl`. A line is one series, in the
format VictoriaMetrics exports and imports.

Each run picks up after the newest file of a job, through yesterday: a day
is only written once it is over. A job with no files starts at yesterday.
`--since` starts earlier and writes those days again, for history that
arrived late.

A day with nothing recorded gets no file. A file is whole or absent: it is
written elsewhere in the archive and moved in.

Only the standard library is used, so the interpreter is all it needs.
"""

import argparse
import datetime
import os
import pathlib
import shutil
import sys
import urllib.parse
import urllib.request

# All from `default.nix`: where to ask, where to write, and which jobs.
URL = os.environ["METRICS_URL"]
DIRECTORY = pathlib.Path(os.environ["ARCHIVE_DIR"])
JOBS = os.environ["ARCHIVE_JOBS"].split()

DAY = datetime.timedelta(days=1)


def newest(job: str) -> datetime.date | None:
    """The last day a job has a file for."""
    days = [
        datetime.date.fromisoformat(file.stem)
        for file in (DIRECTORY / job).glob("*/*.jsonl")
    ]

    return max(days, default=None)


def export(job: str, day: datetime.date) -> bool:
    """Write a job's samples of one day. False when there were none."""
    query = urllib.parse.urlencode(
        {
            "match[]": f'{{job="{job}"}}',
            "start": f"{day}T00:00:00Z",
            # The end is included, and midnight is the next day's.
            "end": f"{day}T23:59:59.999Z",
        }
    )

    file = DIRECTORY / job / str(day.year) / f"{day}.jsonl"

    # Beside the jobs until it is known to hold anything, so a year with
    # nothing recorded gets no directory either.
    partial = DIRECTORY / f"{job}-{day}.partial"
    DIRECTORY.mkdir(parents=True, exist_ok=True)

    with urllib.request.urlopen(f"{URL}/api/v1/export?{query}") as response:
        with partial.open("wb") as output:
            shutil.copyfileobj(response, output)

    if partial.stat().st_size == 0:
        partial.unlink()
        return False

    file.parent.mkdir(parents=True, exist_ok=True)
    partial.replace(file)
    return True


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--since",
        type=datetime.date.fromisoformat,
        help="write every day from this one again: 2025-11-01",
    )
    since = parser.parse_args().since

    yesterday = datetime.datetime.now(datetime.UTC).date() - DAY

    for job in JOBS:
        last = newest(job)
        day = since or (last + DAY if last else yesterday)
        written = 0

        while day <= yesterday:
            written += export(job, day)
            day += DAY

        print(f"{job}: {written} days written", file=sys.stderr, flush=True)


if __name__ == "__main__":
    main()
