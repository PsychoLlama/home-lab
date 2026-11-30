"""Record DHCP leases in etcd, where the DNS server finds them.

Kea runs this for every event, with the event's name as the only argument
and what happened in the environment. Leases given out are written under
their hostname, and leases that ended are removed.

A lease that fails doesn't stop the others. Each is tried, and the run
fails if any did.

Only the standard library is used, so the interpreter is all it needs.
"""

import json
import os
import subprocess
import sys

# The only event handled: leases were given out, or ended.
COMMITTED = "leases4_committed"

# Both come from `default.nix`: the program that talks to etcd, and the
# key every record is kept under.
ETCDCTL = os.environ["ETCDCTL"]
PREFIX = os.environ["ETCD_PREFIX"]


def log(message: str) -> None:
    """Say something in the journal, through Kea."""
    print(message, file=sys.stderr, flush=True)


def etcdctl(*args: str, stdin: str | None = None) -> str:
    """Run `etcdctl`, and return what it printed."""
    result = subprocess.run(
        [ETCDCTL, *args],
        input=stdin,
        capture_output=True,
        text=True,
        check=False,
    )

    if result.returncode != 0:
        raise RuntimeError(f"etcdctl {args[0]} failed: {result.stderr.strip()}")

    return result.stdout


def leases(variable: str) -> list[tuple[str, str]]:
    """The leases Kea lists under a variable, as hostnames and addresses."""
    count = int(os.environ.get(f"{variable}_SIZE", "0"))

    return [
        (
            os.environ.get(f"{variable}_AT{index}_HOSTNAME", ""),
            os.environ[f"{variable}_AT{index}_ADDRESS"],
        )
        for index in range(count)
    ]


def label(hostname: str) -> str:
    """Reduce a hostname a client sent to a single DNS label.

    Clients send whatever they like: trailing dots ("xbox."), full names
    ("laptop.local") and mixed case all show up. Every record sits directly
    under one zone, so only the first label means anything. Whatever else is
    kept makes a key that never resolves.
    """
    return hostname.strip().split(".")[0].lower()


def add(hostname: str, address: str) -> None:
    """Record a lease."""
    name = label(hostname)

    # A client may send no hostname, or one that reduces to nothing. Writing
    # it would replace the key of the zone itself.
    if not name:
        log(f"Ignoring lease with no hostname ip={address}")
        return

    key = f"{PREFIX}/{name}"
    log(f"Adding record ip={address} key={key}")

    # The value is read from stdin, so nothing in it is taken for a flag.
    etcdctl("put", "--", key, stdin=json.dumps({"host": address}))


def remove(hostname: str, address: str) -> None:
    """Forget a lease that ended."""
    name = label(hostname)

    if not name:
        log(f"Ignoring ended lease with no hostname ip={address}")
        return

    key = f"{PREFIX}/{name}"
    current = etcdctl("get", "--print-value-only", "--", key).strip()

    if not current:
        log(f"No record to remove key={key}")
        return

    # Records are keyed by hostname alone, so two devices sending the same
    # one share a key. The older lease ending must not remove the record the
    # newer device just wrote: only remove it while it still holds the
    # address of the lease that ended.
    try:
        stored = json.loads(current)["host"]
    except (ValueError, KeyError, TypeError):
        log(f"Ignoring malformed record key={key} value={current}")
        return

    if stored != address:
        log(
            f"Keeping record of another lease key={key} stored={stored} ended={address}"
        )
        return

    log(f"Removing record key={key}")
    etcdctl("del", "--", key)


def main() -> int:
    event = sys.argv[1] if len(sys.argv) > 1 else ""

    if event != COMMITTED:
        return 0

    ended = leases("DELETED_LEASES4")
    given = leases("LEASES4")
    failures = 0

    for action, entries in ((remove, ended), (add, given)):
        for hostname, address in entries:
            try:
                action(hostname, address)
            except (RuntimeError, OSError) as error:
                log(f"Failed to {action.__name__} lease ip={address}: {error}")
                failures += 1

    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
