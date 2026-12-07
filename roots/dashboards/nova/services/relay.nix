# The iroh relay: who is connecting through it, and how much it carries
# for them.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "relay";
        title = "Relay";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Clients (24h)";
                expr = "sum(increase(relayserver_unique_client_keys_total[24h]))";
                decimals = 0;
              })

              (stat {
                title = "Connections (24h)";
                expr = "sum(increase(relayserver_accepts_total[24h]))";
                decimals = 0;
              })

              (stat {
                title = "Relayed (24h)";
                expr = "sum(increase(relayserver_bytes_sent_total[24h]))";
                unit = "bytes";
              })

              (stat {
                title = "Packets Dropped (24h)";
                expr = "sum(increase(relayserver_send_packets_dropped_total[24h]) + increase(relayserver_other_packets_dropped_total[24h]))";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "yellow";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Traffic";
                unit = "bps";

                series = [
                  {
                    expr = "8 * sum(rate(relayserver_bytes_recv_total[5m]))";
                    legend = "Received";
                  }
                  {
                    expr = "8 * sum(rate(relayserver_bytes_sent_total[5m]))";
                    legend = "Sent";
                  }
                ];
              })

              (timeseries {
                title = "Connections";
                decimals = 0;

                series = [
                  {
                    expr = "sum(increase(relayserver_accepts_total[1h]))";
                    legend = "Accepted";
                  }
                  {
                    expr = "sum(increase(relayserver_disconnects_total[1h]))";
                    legend = "Disconnected";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="iroh-relay.service"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
