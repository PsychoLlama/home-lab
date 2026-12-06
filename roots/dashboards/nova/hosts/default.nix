# How the lab's machines are doing: all of them side by side, and each
# alone. Both are drawn from the same measures and the same events, a
# little of everything: enough to see that something is wrong and where
# to look, not to find out why. One of a machine's units alone is where
# that starts.
{ nova, ... }:

let
  inherit (nova.hosts.vars) activation;
in

{
  vars = {
    # High, then too high, for what is a share of something.
    crowded = [
      {
        above = 80;
        color = "yellow";
      }
      {
        above = 90;
        color = "red";
      }
    ];

    # Warm, then throttling, in Fahrenheit: 70 and 80 Celsius.
    hot = [
      {
        above = 158;
        color = "yellow";
      }
      {
        above = 176;
        color = "red";
      }
    ];
  };

  /**
    PromQL for what is worth knowing about a machine, from the node
    exporter. `where` narrows it to some machines, as label matchers:
    `instance="nas-001"`. `by` is the label to keep them apart by, or
    null for one answer about all of them.

    # Type

    ```
    measures :: { where? :: String, by? :: String | Null } -> { [String] :: String }
    ```
  */
  lib.measures =
    {
      where ? "",
      by ? null,
    }:
    let
      # A selector for one metric, with matchers of its own.
      of =
        metric: matchers:
        "${metric}{${
          builtins.concatStringsSep ", " (
            builtins.filter (matcher: matcher != "") [
              matchers
              where
            ]
          )
        }}";

      # An aggregation over whatever is being kept apart.
      over = function: expr: "${function}${if by == null then "" else " by (${by})"} (${expr})";

      # Disks that hold something: not memory, and not the boot partition.
      disks = ''fstype!~"tmpfs|ramfs|overlay|squashfs|vfat"'';

      # The processor as a whole. Some machines report every cluster of
      # cores, the GPU and more besides, all within a degree of it.
      processor = ''type=~"cpu-thermal|package-thermal"'';

      # The same, on a machine whose thermal zones are named for its
      # firmware's tables and say nothing of which is the processor.
      package = ''chip=~"platform_coretemp.*", sensor="temp1"'';

      # Whole drives. A partition's bytes are its drive's too, and would
      # be counted twice.
      drives = ''device=~"nvme[0-9]+n[0-9]+|mmcblk[0-9]+|sd[a-z]+"'';

      # Interfaces that carry the machine's traffic, not a container's.
      interfaces = ''device!~"lo|veth.*|podman.*"'';
    in
    {
      up = of "up" ''job="node"'';
      uptime = over "max" "time() - ${of "node_boot_time_seconds" ""}";

      cpu = "100 * (1 - ${over "avg" "rate(${of "node_cpu_seconds_total" ''mode="idle"''}[5m])"})";
      iowait = "100 * ${over "avg" "rate(${of "node_cpu_seconds_total" ''mode="iowait"''}[5m])"}";

      # Load for each core, so a machine with eight isn't worse off than
      # one with four.
      load = "${over "max" (of "node_load5" "")} / ${over "count" (of "node_cpu_seconds_total" ''mode="idle"'')}";

      memory = "100 * (1 - ${over "max" (of "node_memory_MemAvailable_bytes" "")} / ${over "max" (of "node_memory_MemTotal_bytes" "")})";

      # The share of time something was left waiting for each resource.
      pressure = {
        cpu = over "max" "rate(${of "node_pressure_cpu_waiting_seconds_total" ""}[5m])";
        memory = over "max" "rate(${of "node_pressure_memory_waiting_seconds_total" ""}[5m])";
        io = over "max" "rate(${of "node_pressure_io_waiting_seconds_total" ""}[5m])";
      };

      # How full each disk is, and the fullest.
      filesystems = "100 * (1 - ${of "node_filesystem_avail_bytes" disks} / ${of "node_filesystem_size_bytes" disks})";
      disk = over "max" "100 * (1 - ${of "node_filesystem_avail_bytes" disks} / ${of "node_filesystem_size_bytes" disks})";

      read = over "sum" "rate(${of "node_disk_read_bytes_total" drives}[5m])";
      written = over "sum" "rate(${of "node_disk_written_bytes_total" drives}[5m])";

      received = "8 * rate(${of "node_network_receive_bytes_total" interfaces}[5m])";
      sent = "8 * rate(${of "node_network_transmit_bytes_total" interfaces}[5m])";
      traffic = over "sum" "8 * (rate(${of "node_network_receive_bytes_total" interfaces}[5m]) + rate(${of "node_network_transmit_bytes_total" interfaces}[5m]))";

      # The kernel reports Celsius.
      temperature = "(${over "max" (of "node_thermal_zone_temp" processor)} or ${over "max" (of "node_hwmon_temp_celsius" package)}) * 9/5 + 32";
      drives.temperature = "${of "node_hwmon_temp_celsius" ''chip=~"nvme.*", sensor="temp1"''} * 9/5 + 32";

      failed = "${over "count" "${of "node_systemd_unit_state" ''state="failed"''} == 1"}";
    };

  /**
    PromQL for what the systemd units of a machine take of it, from the
    kernel's accounting of each one's control group. A group is known by
    its path among the others, as `id`: `/system.slice/coredns.service`.
    A slice is the sum of what is in it, and `/` of everything.

    `where` narrows it to some groups, as label matchers:
    `instance="nas-001", id="/system.slice"`. Each answer is by machine
    and group.

    # Type

    ```
    units :: { where? :: String } -> { [String] :: String }
    ```
  */
  lib.units =
    {
      where ? "",
    }:
    let
      of = metric: "${metric}{${where}}";
      each = expr: "sum by (instance, id) (${expr})";

      # A share of the machine it is on, of what `whole` says that has.
      share = expr: whole: "100 * ${each expr} / on (instance) group_left () ${whole}";

      cores = ''count by (instance) (node_cpu_seconds_total{mode="idle"})'';
      memory = "max by (instance) (machine_memory_bytes)";

      waiting = resource: each "rate(${of "container_pressure_${resource}_waiting_seconds_total"}[5m])";
    in
    {
      # Of every core, as the machine's own is.
      cpu = share "rate(${of "container_cpu_usage_seconds_total"}[5m])" cores;
      user = share "rate(${of "container_cpu_user_seconds_total"}[5m])" cores;
      system = share "rate(${of "container_cpu_system_seconds_total"}[5m])" cores;

      # What it couldn't do without: what it holds, less the files the
      # kernel keeps for it and could let go of.
      memory = share (of "container_memory_working_set_bytes") memory;
      held = each (of "container_memory_working_set_bytes");
      anonymous = each (of "container_memory_rss");
      files = each (of "container_memory_cache");

      read = each "rate(${of "container_fs_reads_bytes_total"}[5m])";
      written = each "rate(${of "container_fs_writes_bytes_total"}[5m])";

      # The share of time something in it was left waiting for each.
      pressure = {
        cpu = waiting "cpu";
        memory = waiting "memory";
        io = waiting "io";
      };

      # Times the kernel killed something in it to free memory, over the
      # time the board looks back on.
      killed = each "increase(${of "container_oom_events_total"}[$__range])";

      # How long ago the group was made: for a service, since it started.
      age = "time() - ${each (of "container_start_time_seconds")}";
    };

  /**
    LogsQL for what happens to a machine, from its journal. `where`
    narrows it to some machines, as a stream filter:
    `{_HOSTNAME="nas-001"}`.

    # Type

    ```
    events :: { where? :: String } -> { [String] :: String }
    ```
  */
  lib.events =
    {
      where ? "",
    }:
    {
      # Each time a machine activated something: how it was asked to,
      # `test` or `switch`, and the revisions of the lab and of nixpkgs
      # it was built from, shortened. Said as it starts, so one that
      # went on to fail is here too.
      deploys = ''
        ${where} SYSLOG_IDENTIFIER:${activation}
          | unpack_json fields (config, nixpkgs)
          | replace_regexp ("^([0-9a-f]{8})[0-9a-f]*", "$1") at config
          | replace_regexp ("^([0-9a-f]{8})[0-9a-f]*", "$1") at nixpkgs
      '';

      # Each one that failed, as NixOS says so.
      failures = ''${where} SYSLOG_IDENTIFIER:nixos "system configuration" failed'';

      # Everyone sshd let in: as whom, from where, and by which key.
      logins = ''
        ${where} {_SYSTEMD_UNIT="sshd.service"} Accepted
          | extract "Accepted <ssh.method> for <ssh.user> from <ssh.from> port <ssh.port> ssh2: <ssh.kind> <ssh.key>"
      '';

      # Everyone it didn't.
      refused = ''${where} {_SYSTEMD_UNIT="sshd.service"} (preauth or "Authentication failure")'';

      # What went wrong, or says it might.
      warnings = "${where} (level:in(warn, error, fatal) or PRIORITY:<5)";
    };
}
