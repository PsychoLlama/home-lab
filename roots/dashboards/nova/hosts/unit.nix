# One systemd unit of one machine, or a slice of them: what it takes, and
# what it says. Both are chosen at the top of the board, the unit by its
# control group's path.
{
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;
  inherit (root.nova.hosts.lib) units;
  inherit (root.nova.hosts.vars) crowded;

  unit = units { where = ''instance="$host", id="$unit"''; };

  # A share of time: at 1, something was always waiting.
  waiting =
    title: expr:
    (timeseries {
      inherit title;
      unit = "percentunit";
      min = 0;
      max = 1;

      series = [
        {
          inherit expr;
          legend = "Waiting";
        }
      ];
    });
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "unit";
        title = "Unit";
        folder = "Nova/Hosts";

        tags = [
          "nova"
          "host"
        ];

        variables = [
          {
            name = "host";
            title = "Host";
            metric = "container_cpu_usage_seconds_total";
            label = "instance";
          }
          {
            name = "unit";
            title = "Unit";
            metric = ''container_cpu_usage_seconds_total{instance="$host"}'';
            label = "id";
          }
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Running";
                expr = unit.age;
                unit = "s";
              })

              (stat {
                title = "CPU";
                expr = unit.cpu;
                unit = "percent";
                decimals = 1;
                trend = true;
                thresholds = crowded;
              })

              (stat {
                title = "Memory";
                expr = unit.memory;
                unit = "percent";
                decimals = 1;
                trend = true;
                thresholds = crowded;
              })

              (stat {
                title = "Held";
                expr = unit.held;
                unit = "bytes";
                trend = true;
              })

              (stat {
                title = "Killed for Memory";
                expr = unit.killed;
                decimals = 0;

                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            title = "CPU";

            panels = [
              # Of the whole machine, as on its own board. Sized to what
              # the unit takes: most take little of it.
              (timeseries {
                title = "Busy";
                unit = "percent";
                stacked = true;

                series = [
                  {
                    expr = unit.user;
                    legend = "User";
                  }
                  {
                    expr = unit.system;
                    legend = "Kernel";
                  }
                ];
              })

              (waiting "Left Waiting" unit.pressure.cpu)
            ];
          }

          {
            title = "Memory";

            panels = [
              (timeseries {
                title = "Held";
                unit = "bytes";

                series = [
                  {
                    expr = unit.held;
                    legend = "Working set";
                  }
                  {
                    expr = unit.anonymous;
                    legend = "Anonymous";
                  }
                  {
                    expr = unit.files;
                    legend = "File cache";
                  }
                ];
              })

              (waiting "Left Waiting" unit.pressure.memory)
            ];
          }

          {
            title = "Disk";

            panels = [
              (timeseries {
                title = "Read and Written";
                unit = "Bps";

                series = [
                  {
                    expr = unit.read;
                    legend = "Read";
                  }
                  {
                    expr = unit.written;
                    legend = "Written";
                  }
                ];
              })

              (waiting "Left Waiting" unit.pressure.io)
            ];
          }

          {
            title = "Logs";

            panels = [
              # Of the unit, and of whatever is inside it.
              (logs.lines {
                title = "Latest";
                query = ''{_HOSTNAME="$host"} _SYSTEMD_CGROUP:="$unit"*'';
              })
            ];
          }
        ];
      })
    ];
  };
}
