# One machine alone, a board for each that reports. They are all the same
# board, about a different machine.
{
  lib,
  platform,
  root,
  define,
  ...
}:

let
  inherit (platform) dashboards metrics;
  inherit (dashboards.lib) stat timeseries;
  inherit (root.dashboards.lab.hosts.lib) measures;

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
in

{
  unit = define.component {
    uses = { inherit (metrics) scrape; };

    provides =
      { scrape }:
      [
        (dashboards.board.each (
          map
            (
              name:
              let
                host = measures { where = ''instance="${name}"''; };
              in
              {
                name = "host-${name}";
                title = name;
                folder = "Lab/Hosts";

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
                        unit = "celsius";
                        decimals = 0;
                        trend = true;

                        thresholds = [
                          {
                            above = 70;
                            color = "yellow";
                          }
                          {
                            above = 80;
                            color = "red";
                          }
                        ];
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
                        title = "Left Waiting";
                        unit = "percentunit";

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
                    title = "Memory";

                    panels = [
                      (timeseries {
                        title = "In Use";
                        unit = "percent";
                        min = 0;
                        max = 100;
                        series = [
                          {
                            expr = host.memory;
                            legend = "Memory";
                          }
                        ];
                      })

                      (timeseries {
                        title = "Load per Core";
                        decimals = 2;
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
                    title = "Disk";

                    panels = [
                      (timeseries {
                        title = "Full";
                        unit = "percent";
                        min = 0;
                        max = 100;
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
                        unit = "celsius";
                        series = [
                          {
                            expr = host.temperatures;
                            legend = "{{type}}";
                          }
                        ];
                      })
                    ];
                  }
                ];
              }
            )
            (
              lib.sort (a: b: a < b) (
                map (target: target.host) (lib.filter (target: target.job == "node") scrape)
              )
            )
        ))
      ];
  };
}
