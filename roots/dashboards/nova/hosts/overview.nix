# Every machine side by side: which one is the odd one out.
{
  nova,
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
  inherit (root.nova.hosts.lib) events measures;
  inherit (root.nova.hosts.vars) crowded hot;
  inherit (nova.hosts.vars) activation;

  all = measures { };
  each = measures { by = "instance"; };
  journal = events { };

  # A column naming a machine, which opens the board about it alone.
  machine = {
    name = "_HOSTNAME";
    title = "Host";

    opens = {
      board = "host";
      variable = "host";
    };
  };

  # A line of the journal as `journalctl` writes one, so that those of
  # every machine can be read together: who said it, then what.
  named = ''format "<_HOSTNAME> <SYSLOG_IDENTIFIER>: <_msg>"'';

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

        tags = [
          "nova"
          "host"
        ];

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
            title = "CPU";

            panels = [
              (timeseries {
                title = "Busy";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = hosts each.cpu;
              })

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
                series = hosts each.memory;
              })

              (timeseries {
                title = "Left Waiting";
                unit = "percentunit";
                min = 0;
                max = 1;
                series = hosts each.pressure.memory;
              })
            ];
          }

          {
            title = "Disk";

            panels = [
              (timeseries {
                title = "Fullest";
                unit = "percent";
                min = 0;
                max = 100;
                thresholds = crowded;
                series = hosts each.disk;
              })

              (timeseries {
                title = "Waiting on I/O";
                unit = "percentunit";
                min = 0;
                max = 1;
                series = hosts each.pressure.io;
              })
            ];
          }

          {
            title = "Network";

            panels = [
              (timeseries {
                title = "Traffic";
                unit = "bps";
                series = hosts each.traffic;
              })
            ];
          }

          {
            title = "Temperature";

            panels = [
              (timeseries {
                title = "Processor";
                unit = "fahrenheit";
                thresholds = hot;
                series = hosts each.temperature;
              })
            ];
          }

          {
            title = "Deploys";

            panels = [
              (logs.table {
                title = "By Host";
                width = 6;

                query = ''
                  (SYSLOG_IDENTIFIER:${activation} or (${journal.failures}))
                    | stats by (_HOSTNAME)
                        count() if (ACTIVATION:test) tests,
                        count() if (ACTIVATION:switch) switches,
                        count() if (SYSLOG_IDENTIFIER:nixos) failed
                '';

                labels = [ machine ];

                values = [
                  {
                    name = "tests";
                    title = "Tests";
                  }
                  {
                    name = "switches";
                    title = "Switches";
                  }
                  {
                    name = "failed";
                    title = "Failed";
                  }
                ];
              })

              (logs.records {
                title = "Activated";
                query = journal.deploys;

                fields = [
                  {
                    name = "_HOSTNAME";
                    title = "Host";
                  }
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
                query = "${journal.failures} | ${named}";
              })
            ];
          }

          {
            title = "SSH";

            panels = [
              (logs.table {
                title = "Let In";
                query = "${journal.logins} | stats by (_HOSTNAME, ssh.user, ssh.from, ssh.key) count() logins";

                labels = [
                  machine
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
                query = "${journal.refused} | ${named}";
              })
            ];
          }

          {
            title = "Logs";

            panels = [
              (logs.table {
                title = "By Unit";
                width = 8;
                query = "${journal.warnings} | stats by (_HOSTNAME, _SYSTEMD_UNIT) count() lines";

                labels = [
                  machine
                  {
                    name = "_SYSTEMD_UNIT";
                    title = "Unit";
                  }
                ];

                values = [
                  {
                    name = "lines";
                    title = "Warnings";
                  }
                ];
              })

              (logs.lines {
                title = "Warnings";
                query = "${journal.warnings} | ${named}";
              })
            ];
          }
        ];
      })
    ];
  };
}
