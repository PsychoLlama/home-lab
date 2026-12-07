# Monitoring, watched: whether everything that should be scraped is, what
# is firing, and how much the metrics, logs and traces kept are costing.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    logs
    stat
    table
    timeseries
    ;

  firing = ''ALERTS{alertstate="firing"}'';

  # VictoriaLogs reports some of the same metrics under its own job, and
  # VictoriaTraces is built on it.
  stored = ''sum(vm_data_size_bytes{job="victoriametrics"})'';
  logged = "sum(vl_data_size_bytes)";
  traced = "sum(vt_data_size_bytes)";

  # A value for each target, by the labels the table shows.
  target = expr: "max by (job, instance) (${expr})";
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "monitoring";
        title = "Monitoring";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Targets Up";
                expr = "count(up == 1)";
                decimals = 0;
              })

              (stat {
                title = "Targets Down";
                expr = "count(up == 0) or vector(0)";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Alerts Firing";
                expr = "count(${firing}) or vector(0)";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Series This Hour";
                expr = ''vm_cache_entries{type="storage/hour_metric_ids"}'';
                decimals = 0;
                trend = true;
              })

              (stat {
                title = "Metrics Kept";
                expr = stored;
                unit = "bytes";
                trend = true;
              })

              (stat {
                title = "Logs Kept";
                expr = logged;
                unit = "bytes";
                trend = true;
              })

              (stat {
                title = "Traces Kept";
                expr = traced;
                unit = "bytes";
                trend = true;
              })
            ];
          }

          {
            title = "Scrapes";

            panels = [
              (table {
                title = "Targets";

                labels = [
                  {
                    name = "job";
                    title = "Job";
                  }
                  {
                    name = "instance";
                    title = "Host";
                  }
                ];

                values = [
                  {
                    expr = target "up";
                    title = "Up";
                  }
                  {
                    expr = target "scrape_duration_seconds";
                    title = "Took";
                    unit = "s";
                  }
                  {
                    expr = target "scrape_samples_scraped";
                    title = "Samples";
                  }
                ];
              })

              (timeseries {
                title = "Time to Scrape";
                unit = "s";

                series = [
                  {
                    expr = "max by (job) (scrape_duration_seconds)";
                    legend = "{{job}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Alerts";

            panels = [
              (timeseries {
                title = "Firing";
                decimals = 0;
                stacked = true;

                series = [
                  {
                    expr = "count by (alertname) (${firing})";
                    legend = "{{alertname}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Metrics";

            panels = [
              (timeseries {
                title = "Samples Taken In";
                unit = "short";
                series = [
                  {
                    expr = "sum(rate(vm_rows_inserted_total[5m]))";
                    legend = "Per second";
                  }
                ];
              })

              (timeseries {
                title = "New Series";
                unit = "short";
                series = [
                  {
                    expr = "sum(increase(vm_new_timeseries_created_total[1h]))";
                    legend = "Per hour";
                  }
                ];
              })

              (timeseries {
                title = "Kept";
                unit = "bytes";
                series = [
                  {
                    expr = stored;
                    legend = "On disk";
                  }
                ];
              })
            ];
          }

          {
            title = "Logs";

            panels = [
              (timeseries {
                title = "Lines Taken In";
                unit = "short";
                series = [
                  {
                    expr = "sum(rate(vl_rows_ingested_total[5m]))";
                    legend = "Per second";
                  }
                ];
              })

              (timeseries {
                title = "Lines Dropped";
                unit = "short";

                series = [
                  {
                    expr = "sum by (reason) (increase(vl_rows_dropped_total[1h]))";
                    legend = "{{reason}}";
                  }
                ];
              })

              (timeseries {
                title = "Kept";
                unit = "bytes";
                series = [
                  {
                    expr = logged;
                    legend = "On disk";
                  }
                ];
              })
            ];
          }

          {
            title = "Traces";

            panels = [
              (timeseries {
                title = "Spans Taken In";
                unit = "short";
                series = [
                  {
                    expr = "sum(rate(vt_rows_ingested_total[5m]))";
                    legend = "Per second";
                  }
                ];
              })

              (timeseries {
                title = "Spans Dropped";
                unit = "short";

                series = [
                  {
                    expr = "sum by (reason) (increase(vt_rows_dropped_total[1h]))";
                    legend = "{{reason}}";
                  }
                ];
              })

              (timeseries {
                title = "Kept";
                unit = "bytes";
                series = [
                  {
                    expr = traced;
                    legend = "On disk";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT=~"victoriametrics\\.service|victorialogs\\.service|victoriatraces\\.service|vmalert\\.service|vmalert-logs\\.service|vmauth\\.service|alertmanager\\.service|grafana\\.service|alloy\\.service"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
