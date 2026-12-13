# Pool Setup

The storage stack keeps everything on one encrypted ZFS pool, with a
dataset each for Syncthing folders, restic backups, metrics, logs, traces, the
archive, the warehouse and the Wi-Fi controller.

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

zfs create pool0/warehouse

zfs create pool0/wifi
```

VictoriaMetrics, VictoriaLogs, VictoriaTraces and PostgreSQL each write to the root of their dataset.
Once they are mounted:

```sh
chown victoriametrics:victoriametrics /mnt/pool0/metrics
chown victorialogs:victorialogs /mnt/pool0/logs
chown victoriatraces:victoriatraces /mnt/pool0/traces
chown postgres:postgres /mnt/pool0/warehouse
chmod 700 /mnt/pool0/warehouse
```

The Wi-Fi controller and its database each keep a directory of the same
dataset, and own what is in it as users only their containers know. So
the dataset is closed to everyone else:

```sh
chmod 700 /mnt/pool0/wifi
mkdir /mnt/pool0/wifi/config /mnt/pool0/wifi/db
```

## The Archive

`pool0/archive` holds what is kept for good, as plain files: data that
must outlive whatever database reads it. Nothing in it is edited or
deleted. Each source has a directory, and says how it lays out its own:

- `metrics/<job>/<year>/<date>.jsonl`: every sample a scrape job reported
  in a UTC day, a series to a line, as VictoriaMetrics exports and imports
  them. Written each night for the jobs that state `archive = true`.

## The Warehouse

`pool0/warehouse` holds PostgreSQL's copy of the archive, which Grafana
reads as the `Warehouse` datasource. It is not snapshotted: nothing is
only there.

It listens on a socket, and lets in users of the machine by name. To ask
it something as its owner:

```sh
sudo -u warehouse psql warehouse
```

The metrics archive is loaded after it is written each night, and
whenever the pool is attached. To load now, or see how the last went:

```sh
systemctl start warehouse-metrics
journalctl --unit warehouse-metrics
```

To load everything again, drop what was loaded and load:

```sh
sudo -u warehouse psql warehouse --command 'drop schema metrics cascade'
systemctl start warehouse-metrics
```

To move to a newer PostgreSQL, change the package, then empty the dataset
and let it start over:

```sh
systemctl stop postgresql
rm --recursive /mnt/pool0/warehouse/*
systemctl start postgresql
```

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
