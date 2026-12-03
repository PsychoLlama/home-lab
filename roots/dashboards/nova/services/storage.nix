# Storage: the ZFS pool, what is filling it, and the drives under it.
# What the kernel reports and no more. Scrubs, checksum errors and drive
# wear are not measured.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;

  # What each dataset holds. They share the pool's free space, so the
  # pool's size is what they hold and what is left.
  used = ''(node_filesystem_size_bytes{fstype="zfs"} - node_filesystem_avail_bytes{fstype="zfs"})'';
  free = ''max(node_filesystem_avail_bytes{fstype="zfs"})'';
  full = "100 * sum(${used}) / (sum(${used}) + ${free})";

  # Of what was read, how much the cache already had.
  cached = "100 * rate(node_zfs_arc_hits[5m]) / (rate(node_zfs_arc_hits[5m]) + rate(node_zfs_arc_misses[5m]))";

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

        rows = [
          {
            panels = [
              (stat {
                title = "Pools Online";
                expr = ''count(node_zfs_zpool_state{state="online"} == 1) or vector(0)'';
                decimals = 0;
              })

              (stat {
                title = "Pools Not Online";
                expr = ''count(node_zfs_zpool_state{state!="online"} == 1) or vector(0)'';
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
                expr = "node_zfs_arc_size";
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
                series = datasets "rate(node_zfs_zpool_dataset_nwritten[5m])";
              })

              (timeseries {
                title = "Read";
                unit = "Bps";
                series = datasets "rate(node_zfs_zpool_dataset_nread[5m])";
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
                    expr = "node_zfs_arc_size";
                    legend = "In use";
                  }
                  {
                    expr = "node_zfs_arc_c";
                    legend = "Aiming for";
                  }
                  {
                    expr = "node_zfs_arc_c_max";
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
                    expr = ''node_hwmon_temp_celsius{chip=~"nvme.*", sensor="temp1"} * 9/5 + 32'';
                    legend = "{{chip}}";
                  }
                ];
              })

              (timeseries {
                title = "Read and Written";
                unit = "Bps";

                series = [
                  {
                    expr = ''rate(node_disk_read_bytes_total{device=~"nvme[0-9]+n[0-9]+"}[5m])'';
                    legend = "Read {{device}}";
                  }
                  {
                    expr = ''rate(node_disk_written_bytes_total{device=~"nvme[0-9]+n[0-9]+"}[5m])'';
                    legend = "Written {{device}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT=~"zfs-.*|restic-.*"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
