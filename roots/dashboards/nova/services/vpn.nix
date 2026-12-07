# The tailnet: who is on it, whether it is as declared, and what its
# server is asked.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    logs
    stat
    table
    timeseries
    ;

  # What a machine is known by, on every series about it.
  machine = "name, tag, address";
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "vpn";
        title = "VPN";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Machines";
                expr = "count(vpn_node_online)";
                decimals = 0;
              })

              (stat {
                title = "Connected";
                expr = "sum(vpn_node_online)";
                decimals = 0;
                trend = true;
              })

              (stat {
                title = "Not as Declared";
                expr = "max(vpn_audit_findings)";
                decimals = 0;
                color = "green";

                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Requests";
                expr = ''sum(rate(http_requests_total{job="headscale"}[5m]))'';
                unit = "reqps";
                decimals = 2;
                trend = true;
              })

              (stat {
                title = "Refused (24h)";
                expr = ''sum(increase(http_requests_total{job="headscale", status=~"4..|5.."}[24h])) or vector(0)'';
                decimals = 0;

                thresholds = [
                  {
                    above = 1;
                    color = "yellow";
                  }
                ];
              })

              (stat {
                title = "Memory";
                expr = ''process_resident_memory_bytes{job="headscale"}'';
                unit = "bytes";
                trend = true;
              })
            ];
          }

          {
            panels = [
              (table {
                title = "Machines";
                width = 12;

                labels = [
                  {
                    name = "name";
                    title = "Name";
                  }
                  {
                    name = "tag";
                    title = "Known As";
                  }
                  {
                    name = "address";
                    title = "Address";
                  }
                ];

                values = [
                  {
                    expr = "sum by (${machine}) (vpn_node_online)";
                    title = "Connected";
                  }
                  {
                    expr = "sum by (${machine}) (time() - vpn_node_last_seen_timestamp_seconds)";
                    title = "Last Heard From";
                    unit = "s";
                  }
                ];
              })

              (timeseries {
                title = "Connected";
                width = 12;
                decimals = 0;

                # Each machine is or isn't.
                min = 0;
                max = 1;

                series = [
                  {
                    expr = "sum by (name) (vpn_node_online)";
                    legend = "{{name}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Server";

            panels = [
              (timeseries {
                title = "Requests";
                unit = "reqps";

                series = [
                  {
                    expr = ''sum by (endpoint) (rate(http_requests_total{job="headscale"}[5m]))'';
                    legend = "{{endpoint}}";
                  }
                ];
              })

              (timeseries {
                title = "Updates Sent to Machines";
                decimals = 0;

                series = [
                  {
                    expr = "sum by (response_type) (increase(headscale_mapresponse_generated_total[1h]))";
                    legend = "{{response_type}}";
                  }
                ];
              })

              (timeseries {
                title = "Time to Answer";
                unit = "s";

                series = [
                  {
                    expr = ''histogram_quantile(0.5, sum by (le) (rate(http_request_duration_seconds_bucket{job="headscale", endpoint!~".*(map|derp|ts2021)"}[5m])))'';
                    legend = "p50";
                  }
                  {
                    expr = ''histogram_quantile(0.99, sum by (le) (rate(http_request_duration_seconds_bucket{job="headscale", endpoint!~".*(map|derp|ts2021)"}[5m])))'';
                    legend = "p99";
                  }
                ];
              })
            ];
          }

          {
            title = "Requests";

            panels = [
              (logs.table {
                title = "Asked For";

                query = ''
                  {_SYSTEMD_UNIT="headscale.service"} http.uri:* | stats by (http.method, http.uri, http.status) count() requests
                '';

                labels = [
                  {
                    name = "http.method";
                    title = "Method";
                  }
                  {
                    name = "http.uri";
                    title = "Path";
                  }
                  {
                    name = "http.status";
                    title = "Status";
                  }
                ];

                values = [
                  {
                    name = "requests";
                    title = "Requests";
                  }
                ];
              })

              (logs.table {
                title = "What Happened to Machines";

                query = ''
                  {_SYSTEMD_UNIT="headscale.service"} vpn.node:* | stats by (vpn.node, vpn.event) count() times
                '';

                labels = [
                  {
                    name = "vpn.node";
                    title = "Machine";
                  }
                  {
                    name = "vpn.event";
                    title = "Event";
                  }
                ];

                values = [
                  {
                    name = "times";
                    title = "Times";
                  }
                ];
              })

              (logs.records {
                title = "Not a Machine Asking";
                query = ''{_SYSTEMD_UNIT="headscale.service"} http.uri:* http.uri:!~"^/(machine|ts2021|derp|key)"'';

                fields = [
                  {
                    name = "http.client";
                    title = "From";
                  }
                  {
                    name = "http.method";
                    title = "Method";
                  }
                  {
                    name = "http.uri";
                    title = "Path";
                  }
                  {
                    name = "http.status";
                    title = "Status";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              # Empty when the tailnet is as declared. Otherwise, what the
              # count above is counting.
              (logs.lines {
                title = "What the Audit Found";
                query = ''{_SYSTEMD_UNIT="vpn-audit.service"} _COMM:vpn-audit'';
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="headscale.service"} !http.uri:*'';
              })
            ];
          }
        ];
      })
    ];
  };
}
