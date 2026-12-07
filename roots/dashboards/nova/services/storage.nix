# Storage: one machine's ZFS pools, what is filling them, and the drives
# under them. The machine is chosen at the top of the board from those
# with a pool.
# What the kernel reports, and what the drives say of their own health.
# Scrubs and checksum errors are not measured.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    pie
    stat
    table
    timeseries
    ;

  # What each dataset holds. They share the pool's free space, so the
  # pool's size is what they hold and what is left.
  used = ''(node_filesystem_size_bytes{instance="$host", fstype="zfs"} - node_filesystem_avail_bytes{instance="$host", fstype="zfs"})'';
  free = ''max(node_filesystem_avail_bytes{instance="$host", fstype="zfs"})'';
  full = "100 * sum(${used}) / (sum(${used}) + ${free})";

  # Of what was read, how much the cache already had.
  hits = ''rate(node_zfs_arc_hits{instance="$host"}[5m])'';
  misses = ''rate(node_zfs_arc_misses{instance="$host"}[5m])'';
  cached = "100 * ${hits} / (${hits} + ${misses})";

  # What a drive says of itself, a series for each drive.
  health = metric: ''smartctl_device_${metric}{instance="$host"}'';
  drive = metric: "sum by (device) (${health metric})";

  datasets = expr: [
    {
      inherit expr;
      legend = "{{dataset}}";
    }
  ];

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
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "storage";
        title = "Storage";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        variables = [
          {
            name = "host";
            title = "Host";
            metric = "node_zfs_zpool_state";
            label = "instance";
          }
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Pools Online";
                expr = ''count(node_zfs_zpool_state{instance="$host", state="online"} == 1) or vector(0)'';
                decimals = 0;
              })

              (stat {
                title = "Pools Not Online";
                expr = ''count(node_zfs_zpool_state{instance="$host", state!="online"} == 1) or vector(0)'';
                decimals = 0;

                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Drives Unwell";
                expr = "count(${health "smart_status"} == 0 or ${health "critical_warning"} > 0) or vector(0)";
                decimals = 0;

                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Full";
                expr = full;
                unit = "percent";
                thresholds = crowded;
              })

              (stat {
                title = "Free";
                expr = free;
                unit = "bytes";
              })

              (stat {
                title = "Cache";
                expr = ''node_zfs_arc_size{instance="$host"}'';
                unit = "bytes";
                trend = true;
              })

              (stat {
                title = "Read from Cache";
                expr = cached;
                unit = "percent";
                trend = true;
              })
            ];
          }

          {
            title = "Space";

            panels = [
              (pie {
                title = "Share by Dataset";
                unit = "bytes";
                width = 6;

                series = [
                  {
                    expr = used;
                    legend = "{{device}}";
                  }
                ];
              })

              (timeseries {
                title = "Held by Dataset";
                unit = "bytes";

                series = [
                  {
                    expr = used;
                    legend = "{{device}}";
                  }
                ];
              })

              (timeseries {
                title = "Full";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;

                series = [
                  {
                    expr = full;
                    legend = "Pool";
                  }
                ];
              })
            ];
          }

          {
            title = "Activity";

            panels = [
              (timeseries {
                title = "Written";
                unit = "Bps";
                series = datasets ''rate(node_zfs_zpool_dataset_nwritten{instance="$host"}[5m])'';
              })

              (timeseries {
                title = "Read";
                unit = "Bps";
                series = datasets ''rate(node_zfs_zpool_dataset_nread{instance="$host"}[5m])'';
              })
            ];
          }

          {
            title = "Cache";

            panels = [
              (timeseries {
                title = "Size";
                unit = "bytes";

                series = [
                  {
                    expr = ''node_zfs_arc_size{instance="$host"}'';
                    legend = "In use";
                  }
                  {
                    expr = ''node_zfs_arc_c{instance="$host"}'';
                    legend = "Aiming for";
                  }
                  {
                    expr = ''node_zfs_arc_c_max{instance="$host"}'';
                    legend = "At most";
                  }
                ];
              })

              (timeseries {
                title = "Read from Cache";
                unit = "percent";
                min = 0;
                max = 100;

                series = [
                  {
                    expr = cached;
                    legend = "Hits";
                  }
                ];
              })
            ];
          }

          {
            title = "Drives";

            panels = [
              (table {
                title = "Health";

                labels = [
                  {
                    name = "device";
                    title = "Drive";
                  }
                ];

                values = [
                  {
                    expr = drive "smart_status";
                    title = "Passing";
                  }
                  {
                    expr = drive "critical_warning";
                    title = "Warnings";
                  }
                  {
                    expr = drive "percentage_used";
                    title = "Worn";
                    unit = "percent";
                  }
                  {
                    expr = drive "available_spare";
                    title = "Spare";
                    unit = "percent";
                  }
                  {
                    expr = drive "media_errors";
                    title = "Media Errors";
                  }
                  {
                    expr = drive "bytes_written";
                    title = "Written";
                    unit = "bytes";
                  }
                  {
                    expr = drive "power_on_seconds";
                    title = "Powered";
                    unit = "s";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Temperature";
                unit = "fahrenheit";

                # Warm, then throttling: 70 and 80 Celsius.
                thresholds = [
                  {
                    above = 158;
                    color = "yellow";
                  }
                  {
                    above = 176;
                    color = "red";
                  }
                ];

                series = [
                  {
                    expr = ''node_hwmon_temp_celsius{instance="$host", chip=~"nvme.*", sensor="temp1"} * 9/5 + 32'';
                    legend = "{{chip}}";
                  }
                ];
              })

              (timeseries {
                title = "Read and Written";
                unit = "Bps";

                series = [
                  {
                    expr = ''rate(node_disk_read_bytes_total{instance="$host", device=~"nvme[0-9]+n[0-9]+"}[5m])'';
                    legend = "Read {{device}}";
                  }
                  {
                    expr = ''rate(node_disk_written_bytes_total{instance="$host", device=~"nvme[0-9]+n[0-9]+"}[5m])'';
                    legend = "Written {{device}}";
                  }
                ];
              })
            ];
          }
        ];
      })
    ];
  };
}
