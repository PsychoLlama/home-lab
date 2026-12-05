# Pool Setup

The storage stack keeps everything on one encrypted ZFS pool, with a
dataset each for Syncthing folders, restic backups, metrics, logs, traces and
the archive.

## Initial Setup

ZFS pools and datasets must be created manually. The configuration in
`default.nix` documents the expected state but doesn't apply it automatically.

### 1. Create the Pool

Encryption must be enabled at creation time:

```sh
zpool create \
  -O encryption=on \
  -O keylocation=prompt \
  -O keyformat=passphrase \
  -O xattr=on \
  -O acltype=posix \
  -O atime=off \
  -O compression=on \
  -O mountpoint=none \
  pool0 raidz1 nvme0n1 nvme1n1 nvme2n1
```

### 2. Create Datasets

```sh
zfs create pool0/syncthing
zfs set com.sun:auto-snapshot=true pool0/syncthing

zfs create pool0/restic
zfs set com.sun:auto-snapshot=true pool0/restic

zfs create pool0/metrics
zfs set com.sun:auto-snapshot=true pool0/metrics

zfs create pool0/logs
zfs set com.sun:auto-snapshot=true pool0/logs

zfs create pool0/traces
zfs set com.sun:auto-snapshot=true pool0/traces

zfs create pool0/archive
zfs set com.sun:auto-snapshot=true pool0/archive
```

VictoriaMetrics, VictoriaLogs and VictoriaTraces each write to the root of their dataset.
Once they are mounted:

```sh
chown victoriametrics:victoriametrics /mnt/pool0/metrics
chown victorialogs:victorialogs /mnt/pool0/logs
chown victoriatraces:victoriatraces /mnt/pool0/traces
```

## The Archive

`pool0/archive` holds what is kept for good, as plain files: data that
must outlive whatever database reads it. Nothing in it is edited or
deleted. Each source has a directory, and says how it lays out its own:

- `metrics/<job>/<year>/<date>.jsonl`: every sample a scrape job reported
  in a UTC day, a series to a line, as VictoriaMetrics exports and imports
  them. Written each night for the jobs that state `archive = true`.

## Daily Operations

After boot, decrypt and mount the pool:

```nu
lab storage attach
```

To unmount before shutdown or maintenance:

```nu
lab storage detach
```

## References

- `zpoolconcepts(7)` - Pool and vdev types
- `zfsprops(7)` - Dataset properties
- `zpoolprops(7)` - Pool properties
