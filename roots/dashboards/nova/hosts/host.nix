# One machine alone, chosen at the top of the board from those that
# report.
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
  inherit (root.nova.hosts.lib) events measures units;
  inherit (root.nova.hosts.vars) crowded hot;

  host = measures { where = ''instance="$host"''; };
  journal = events { where = ''{_HOSTNAME="$host"}''; };

  # Every control group, and those that are a unit: neither everything
  # nor a slice, which would be drawn over what is in it.
  groups = units { where = ''instance="$host"''; };
  leaves = units { where = ''instance="$host", id!~"/|.+[.]slice"''; };

  # A line for each unit.
  each = expr: [
    {
      inherit expr;
      legend = "{{id}}";
    }
  ];
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "host";
        title = "Host";
        folder = "Nova/Hosts";

        tags = [
          "nova"
          "host"
        ];

        variables = [
          {
            name = "host";
            title = "Host";
            metric = "node_uname_info";
            label = "instance";
          }
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Uptime";
                expr = host.uptime;
                unit = "s";
              })

              (stat {
                title = "CPU";
                expr = host.cpu;
                unit = "percent";
                decimals = 0;
                trend = true;
                thresholds = crowded;
              })

              (stat {
                title = "Memory";
                expr = host.memory;
                unit = "percent";
                decimals = 0;
                trend = true;
                thresholds = crowded;
              })

              (stat {
                title = "Fullest Disk";
                expr = host.disk;
                unit = "percent";
                decimals = 0;
                thresholds = crowded;
              })

              (stat {
                title = "Temperature";
                expr = host.temperature;
                unit = "fahrenheit";
                decimals = 0;
                trend = true;
                thresholds = hot;
              })

              (stat {
                title = "Failed Units";
                expr = "${host.failed} or vector(0)";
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
              (timeseries {
                title = "Busy";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;

                series = [
                  {
                    expr = host.cpu;
                    legend = "Busy";
                  }
                  {
                    expr = host.iowait;
                    legend = "Waiting on I/O";
                  }
                ];
              })

              (timeseries {
                title = "Load per Core";
                decimals = 2;

                # More to run than cores to run it on.
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
                series = [
                  {
                    expr = host.load;
                    legend = "Load";
                  }
                ];
              })
            ];
          }

          {
            title = "Memory";

            panels = [
              (timeseries {
                title = "In Use";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = [
                  {
                    expr = host.memory;
                    legend = "Memory";
                  }
                ];
              })

              (timeseries {
                title = "Left Waiting";
                unit = "percentunit";
                # A share of time: at 1, something was always waiting.
                min = 0;
                max = 1;

                series = [
                  {
                    expr = host.pressure.cpu;
                    legend = "For CPU";
                  }
                  {
                    expr = host.pressure.memory;
                    legend = "For memory";
                  }
                  {
                    expr = host.pressure.io;
                    legend = "For I/O";
                  }
                ];
              })
            ];
          }

          {
            title = "Disk";

            panels = [
              (timeseries {
                title = "Full";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = [
                  {
                    expr = host.filesystems;
                    legend = "{{mountpoint}}";
                  }
                ];
              })

              (timeseries {
                title = "Read and Written";
                unit = "Bps";

                series = [
                  {
                    expr = host.read;
                    legend = "Read";
                  }
                  {
                    expr = host.written;
                    legend = "Written";
                  }
                ];
              })
            ];
          }

          {
            title = "Network";

            panels = [
              (timeseries {
                title = "Received";
                unit = "bps";
                series = [
                  {
                    expr = host.received;
                    legend = "{{device}}";
                  }
                ];
              })

              (timeseries {
                title = "Sent";
                unit = "bps";
                series = [
                  {
                    expr = host.sent;
                    legend = "{{device}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Temperature";

            panels = [
              (timeseries {
                title = "Sensors";
                unit = "fahrenheit";
                thresholds = hot;
                series = [
                  {
                    expr = host.temperature;
                    legend = "Processor";
                  }
                  {
                    expr = host.drives.temperature;
                    legend = "{{chip}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Units";

            panels = [
              # In the order of their paths, so a slice is followed by
              # what is in it.
              (table {
                title = "Now";

                labels = [
                  {
                    name = "id";
                    title = "Unit";

                    opens = {
                      board = "unit";
                      variable = "unit";
                      keeps = [ "host" ];
                    };
                  }
                ];

                values = [
                  {
                    expr = groups.cpu;
                    title = "CPU";
                    unit = "percent";
                  }
                  {
                    expr = groups.memory;
                    title = "Memory";
                    unit = "percent";
                  }
                  {
                    expr = groups.held;
                    title = "Held";
                    unit = "bytes";
                  }
                  {
                    expr = groups.age;
                    title = "Running";
                    unit = "s";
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
                series = each leaves.cpu;
              })

              (timeseries {
                title = "Memory";
                unit = "percent";
                series = each leaves.memory;
              })
            ];
          }

          {
            title = "Deploys";

            panels = [
              (logs.records {
                title = "Activated";
                query = journal.deploys;

                fields = [
                  {
                    name = "ACTIVATION";
                    title = "Activation";
                  }
                  {
                    name = "config";
                    title = "Lab";
                  }
                  {
                    name = "nixpkgs";
                    title = "Nixpkgs";
                  }
                ];
              })

              (logs.lines {
                title = "Failed";
                width = 8;
                query = journal.failures;
              })
            ];
          }

          {
            title = "SSH";

            panels = [
              (logs.table {
                title = "Let In";
                query = "${journal.logins} | stats by (ssh.user, ssh.from, ssh.key) count() logins";

                labels = [
                  {
                    name = "ssh.user";
                    title = "User";
                  }
                  {
                    name = "ssh.from";
                    title = "From";
                  }
                  {
                    name = "ssh.key";
                    title = "Key";
                  }
                ];

                values = [
                  {
                    name = "logins";
                    title = "Logins";
                  }
                ];
              })

              (logs.lines {
                title = "Turned Away";
                query = journal.refused;
              })
            ];
          }

          {
            title = "Logs";

            panels = [
              (logs.table {
                title = "By Unit";
                width = 8;

                query = ''
                  {_HOSTNAME="$host"} _SYSTEMD_UNIT:* | stats by (_SYSTEMD_UNIT) count() lines, count() if (level:in(warn, error, fatal) or PRIORITY:<5) trouble
                '';

                labels = [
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
                  {
                    name = "trouble";
                    title = "Warnings";
                  }
                ];
              })

              (logs.lines {
                title = "Warnings";
                query = journal.warnings;
              })
            ];
          }
        ];
      })
    ];
  };
}
