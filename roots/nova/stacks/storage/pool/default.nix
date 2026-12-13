# The pool everything is kept on, and how it is looked after.
#
# It is created by hand: see the README. For the record, `pool0` is a
# raidz1 of nvme0n1, nvme1n1 and nvme2n1, created with xattr=on,
# acltype=posix, atime=off, keylocation=prompt, compression=on and
# mountpoint=none. Its datasets set `com.sun:auto-snapshot=true`, all but
# the warehouse and the Wi-Fi controller's.
{
  lib,
  host,
  platform,
  self,
  define,
  ...
}:

let
  pool = self;
  inherit (platform) metrics;
  inherit (host) nixos;
  inherit (platform.services) drives volumes;
  inherit (pool.vars) name path datasets;
in

{
  vars = {
    name = "pool0";

    # Where the pool is mounted.
    path = "/mnt/${name}";

    # Where each dataset is mounted, by name. Whatever keeps its data on
    # one binds itself to that mount: nothing runs until
    # `lab storage attach`.
    datasets = lib.genAttrs [
      # Kept for good, as files: what must outlive whatever reads it.
      "archive"
      "logs"
      "metrics"
      "restic"
      "syncthing"
      "traces"

      # A copy of the archive, for asking questions of.
      "warehouse"

      # The Wi-Fi controller and its database.
      "wifi"
    ] (dataset: "${path}/${dataset}");
  };

  unit = define.group {
    includes = [
      (volumes.unit {
        mounts = {
          ${path} = name;
        }
        // lib.mapAttrs' (dataset: mount: lib.nameValuePair mount "${name}/${dataset}") datasets;
      })

      # The pool says when a drive has failed. The drives say sooner.
      drives.unit

      (metrics.alert {
        name = "pool-unhealthy";
        expr = ''node_zfs_zpool_state{state!="online"} == 1'';
        summary = "{{ $labels.zpool }} on {{ $labels.instance }} is {{ $labels.state }}";
      })

      (nixos.module {
        services.zfs = {
          autoSnapshot = {
            enable = true;
            flags = "-kp --utc";
          };

          autoScrub = {
            enable = true;
            pools = [ name ];
          };
        };
      })
    ];
  };
}
