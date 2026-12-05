# The encrypted volumes: ZFS datasets, mounted by hand after boot.

# The systemd mount unit of each mount point.
def units []: list<string> -> list<string> {
  systemd-escape --path --suffix=mount ...$in | str trim | split row ' '
}

# Where each dataset is mounted, and whether it is now.
#
# A pool comes before the datasets under it. The machine's configuration
# puts them in fstab.
export def 'storage list' [] {
  findmnt --fstab --types zfs --json
  | from json
  | get filesystems.target
  | sort-by { str length }
  | each {|path|
    { path: $path, mounted: ((findmnt --mountpoint $path | complete).exit_code == 0) }
  }
}

# Decrypt and mount the volumes, starting whatever runs from them.
#
# Asks for each pool's passphrase.
export def 'storage attach' [] {
  zpool import -a
  zfs load-key -a

  # Through systemd, and not `mount`: a mount unit starts what is bound
  # to it only when it is started itself.
  systemctl start ...(storage list | get path | units)
}

# Stop what runs from the volumes, unmount them, and forget their keys.
export def 'storage detach' [] {
  systemctl stop ...(storage list | get path | reverse | units)
  zfs unload-key -a
}
