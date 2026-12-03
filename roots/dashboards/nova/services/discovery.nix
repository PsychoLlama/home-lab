# Service discovery: the etcd that holds the lab's DNS records.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "discovery";
        title = "Service Discovery";
        folder = "Nova/Services";

        rows = [
          {
            panels = [
              (stat {
                title = "Cluster Version";
                expr = "etcd_cluster_version";
                label = "{{cluster_version}}";
              })
              (stat {
                title = "Total Keys";
                expr = "etcd_debugging_mvcc_keys_total";
                decimals = 0;
                trend = true;
              })
              (stat {
                title = "Current Revision";
                expr = "etcd_debugging_mvcc_current_revision";
                decimals = 0;
                trend = true;
              })

              (stat {
                title = "DB Size";
                expr = "etcd_debugging_mvcc_total_put_size_in_bytes";
                unit = "bytes";
                trend = true;

                # 100 MiB, then 512.
                thresholds = [
                  {
                    above = 104857600;
                    color = "yellow";
                  }
                  {
                    above = 536870912;
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Store Operations";
                unit = "ops";

                series = [
                  {
                    expr = "rate(etcd_debugging_store_reads_total[5m])";
                    legend = "Reads {{action}}";
                  }
                  {
                    expr = "rate(etcd_debugging_store_writes_total[5m])";
                    legend = "Writes {{action}}";
                  }
                ];
              })

              (timeseries {
                title = "Disk Commit Duration";
                unit = "s";

                series = [
                  {
                    expr = "histogram_quantile(0.99, rate(etcd_disk_backend_commit_duration_seconds_bucket[5m]))";
                    legend = "p99";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Watchers";

                series = [
                  {
                    expr = "etcd_debugging_mvcc_watcher_total";
                    legend = "Total";
                  }
                  {
                    expr = "etcd_debugging_mvcc_slow_watcher_total";
                    legend = "Slow";
                  }
                ];
              })

              (timeseries {
                title = "Leases";
                unit = "ops";

                series = [
                  {
                    expr = "rate(etcd_debugging_lease_granted_total[5m])";
                    legend = "Granted";
                  }
                  {
                    expr = "rate(etcd_debugging_lease_renewed_total[5m])";
                    legend = "Renewed";
                  }
                  {
                    expr = "rate(etcd_debugging_lease_revoked_total[5m])";
                    legend = "Revoked";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="etcd.service"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
