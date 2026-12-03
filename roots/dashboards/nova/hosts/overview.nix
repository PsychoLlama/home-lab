# Every machine side by side: which one is the odd one out.
{
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards.lib)
    logs
    stat
    table
    timeseries
    ;
  inherit (root.nova.hosts.lib) measures;
  inherit (root.nova.hosts.vars) crowded hot;

  all = measures { };
  each = measures { by = "instance"; };

  # A line for each machine.
  hosts = expr: [
    {
      inherit expr;
      legend = "{{instance}}";
    }
  ];
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "hosts";
        title = "Overview";
        folder = "Nova/Hosts";

        rows = [
          {
            panels = [
              (stat {
                title = "Up";
                width = 4;
                expr = "count(${all.up} == 1)";
                decimals = 0;
              })

              (stat {
                title = "Failed Units";
                width = 4;
                expr = "${all.failed} or vector(0)";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (table {
                title = "Now";

                labels = [
                  {
                    name = "instance";
                    title = "Host";

                    opens = {
                      board = "host";
                      variable = "host";
                    };
                  }
                ];

                values = [
                  {
                    expr = each.uptime;
                    title = "Uptime";
                    unit = "s";
                  }
                  {
                    expr = each.cpu;
                    title = "CPU";
                    unit = "percent";
                  }
                  {
                    expr = each.memory;
                    title = "Memory";
                    unit = "percent";
                  }
                  {
                    expr = each.disk;
                    title = "Fullest Disk";
                    unit = "percent";
                  }
                  {
                    expr = each.temperature;
                    title = "Temperature";
                    unit = "fahrenheit";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "CPU";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = hosts each.cpu;
              })

              (timeseries {
                title = "Memory";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = hosts each.memory;
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Load per Core";
                decimals = 2;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
                series = hosts each.load;
              })

              (timeseries {
                title = "Waiting on I/O";
                unit = "percentunit";
                series = hosts each.pressure.io;
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Fullest Disk";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = hosts each.disk;
              })

              (timeseries {
                title = "Network";
                unit = "bps";
                series = hosts each.traffic;
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Temperature";
                unit = "fahrenheit";
                thresholds = hot;
                series = hosts each.temperature;
              })
            ];
          }

          {
            title = "Logs";

            panels = [
              (logs.table {
                title = "Warnings";

                query = ''
                  (level:in(warn, error, fatal) or PRIORITY:<5) | stats by (_HOSTNAME, _SYSTEMD_UNIT) count() lines
                '';

                labels = [
                  {
                    name = "_HOSTNAME";
                    title = "Host";
                  }
                  {
                    name = "_SYSTEMD_UNIT";
                    title = "Unit";
                  }
                ];

                values = [
                  {
                    name = "lines";
                    title = "Lines";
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
