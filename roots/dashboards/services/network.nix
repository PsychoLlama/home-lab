# The network: what crosses the line to the internet, how near its
# throughput is to what the ISP sells, and what Wi-Fi carries: by
# network, by client, and how the access point is doing.
{
  nova,
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards.lib)
    gauge
    stat
    table
    timeseries
    ;
  inherit (nova.stacks.router.vars) wan;

  # What the ISP sells, in bits a second. It names 50 Mbps down and no
  # figure up. A speed test measured 55.1 down and 11.2 up, so up is
  # taken to be 10.
  plan = {
    download = 50 * 1000 * 1000;
    upload = 10 * 1000 * 1000;
  };

  # Bytes over the line since the router started, as it counts them: what
  # it receives there is downloaded.
  line = {
    download = ''node_network_receive_bytes_total{device="${wan}"}'';
    upload = ''node_network_transmit_bytes_total{device="${wan}"}'';
  };

  # The same over Wi-Fi, as the access point counts it: what it transmits
  # is downloaded. All of it, wherever it went: the internet for the most
  # part, and the rest of the lab too.
  wifi = {
    # By the client it was for, under `name`.
    client = {
      download = "unpoller_client_transmit_bytes_total";
      upload = "unpoller_client_receive_bytes_total";
    };

    # By the network it was on, under `essid`. A network is broadcast on
    # both bands, and counted on each.
    network = {
      download = "unpoller_device_vap_transmit_bytes_total";
      upload = "unpoller_device_vap_receive_bytes_total";
    };
  };

  # What the access point says of itself.
  access-point = metric: ''unpoller_device_${metric}{type="uap"}'';

  # Bits a second, of a count of bytes.
  throughput = counter: "rate(${counter}[5m]) * 8";

  # Bytes over the period the board looks at.
  total = counter: "increase(${counter}[$__range])";

  # The colour of each direction: of its line, and of the plan's.
  color = {
    download = "blue";
    upload = "orange";
  };

  # Throughput against what the plan allows: the dial ends there.
  dial =
    title: direction:
    gauge {
      inherit title;
      expr = throughput line.${direction};
      unit = "bps";
      min = 0;
      max = plan.${direction};
    };

  # Throughput over Wi-Fi, a line for each value of `label`: each
  # client, or each network.
  split =
    label: counters: title: direction:
    timeseries {
      inherit title;
      unit = "bps";
      min = 0;

      series = [
        {
          expr = "sum by (${label}) (${throughput counters.${direction}})";
          legend = "{{${label}}}";
        }
      ];
    };

  by-client = split "name" wifi.client;
  by-network = split "essid" wifi.network;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "network";
        title = "Network";
        folder = "Services";

        tags = [
          "nova"
          "service"
        ];

        period = "24h";

        rows = [
          {
            title = "Internet";

            panels = [
              (stat {
                title = "Downloaded";
                expr = total line.download;
                unit = "bytes";
              })

              (stat {
                title = "Uploaded";
                expr = total line.upload;
                unit = "bytes";
              })

              (dial "Download" "download")
              (dial "Upload" "upload")
            ];
          }

          {
            panels = [
              # A line across for what the plan allows of each, in its
              # colour.
              (timeseries {
                title = "Throughput";
                unit = "bps";
                min = 0;

                thresholds = [
                  {
                    above = plan.upload;
                    color = color.upload;
                  }
                  {
                    above = plan.download;
                    color = color.download;
                  }
                ];

                series = [
                  {
                    expr = throughput line.download;
                    legend = "Download";
                    color = color.download;
                  }
                  {
                    expr = throughput line.upload;
                    legend = "Upload";
                    color = color.upload;
                  }
                ];
              })
            ];
          }

          {
            title = "Wi-Fi";

            panels = [
              (stat {
                title = "Clients";
                width = 4;
                expr = ''sum(unpoller_site_users{subsystem="wlan"})'';
                decimals = 0;
                trend = true;
              })

              (table {
                title = "By Network";
                width = 10;

                labels = [
                  {
                    name = "essid";
                    title = "Network";
                  }
                ];

                values = [
                  {
                    expr = "sum by (essid) (${total wifi.network.download})";
                    title = "Downloaded";
                    unit = "bytes";
                  }
                  {
                    expr = "sum by (essid) (${total wifi.network.upload})";
                    title = "Uploaded";
                    unit = "bytes";
                  }
                  {
                    # Named for what it is counted for. It is how many
                    # are connected.
                    expr = "sum by (essid) (unpoller_device_vap_satisfaction_stations)";
                    title = "Clients";
                  }
                ];
              })

              # How much of the time a channel is in use, by anyone: the
              # neighbours' networks too.
              (timeseries {
                title = "Channel in Use";
                width = 10;
                unit = "percentunit";
                min = 0;
                max = 1;

                series = [
                  {
                    expr = "sum by (band) (unpoller_device_radio_channel_utilization_total_ratio)";
                    legend = "{{band}} GHz";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (by-network "Download" "download")
              (by-network "Upload" "upload")

              (timeseries {
                title = "Clients";
                decimals = 0;
                min = 0;

                series = [
                  {
                    expr = "sum by (essid) (unpoller_device_vap_satisfaction_stations)";
                    legend = "{{essid}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Wi-Fi Clients";

            panels = [
              (table {
                title = "By Client";
                width = 8;

                labels = [
                  {
                    name = "name";
                    title = "Name";
                  }
                ];

                values = [
                  {
                    expr = "sum by (name) (${total wifi.client.download})";
                    title = "Downloaded";
                    unit = "bytes";
                  }
                  {
                    expr = "sum by (name) (${total wifi.client.upload})";
                    title = "Uploaded";
                    unit = "bytes";
                  }
                ];
              })

              (by-client "Download" "download")
              (by-client "Upload" "upload")
            ];
          }

          {
            panels = [
              (table {
                title = "Connections";
                width = 12;

                labels = [
                  {
                    name = "name";
                    title = "Name";
                  }
                  {
                    name = "essid";
                    title = "Network";
                  }
                  {
                    name = "channel";
                    title = "Channel";
                  }
                ];

                values = [
                  {
                    expr = "sum by (name, essid, channel) (unpoller_client_radio_signal_db)";
                    title = "Signal";
                    unit = "dBm";
                  }
                  {
                    # The controller's own score of how well it goes.
                    expr = "sum by (name, essid, channel) (unpoller_client_satisfaction_ratio)";
                    title = "Experience";
                    unit = "percentunit";
                  }
                  {
                    expr = "sum by (name, essid, channel) (unpoller_client_uptime_seconds)";
                    title = "Connected For";
                    unit = "s";
                  }
                ];
              })

              (timeseries {
                title = "Signal";
                width = 12;
                unit = "dBm";

                series = [
                  {
                    expr = "sum by (name) (unpoller_client_radio_signal_db)";
                    legend = "{{name}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Access Point";

            panels = [
              (stat {
                title = "Firmware";
                expr = access-point "info";
                label = "{{version}}";
              })

              (stat {
                title = "Up For";
                expr = access-point "uptime_seconds";
                unit = "s";
              })

              (stat {
                title = "Processor";
                expr = access-point "cpu_utilization_ratio";
                unit = "percentunit";
                trend = true;
              })

              (stat {
                title = "Memory";
                expr = access-point "memory_utilization_ratio";
                unit = "percentunit";
                trend = true;
              })

              (stat {
                title = "Update";
                expr = access-point "upgradable";

                values = {
                  "0" = {
                    text = "None";
                    color = "green";
                  };

                  "1" = {
                    text = "Waiting";
                    color = "yellow";
                  };
                };
              })
            ];
          }
        ];
      })
    ];
  };
}
