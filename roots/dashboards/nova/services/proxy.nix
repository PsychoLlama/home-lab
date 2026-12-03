# The reverse proxy: whether its configuration loaded, and whether what
# it forwards to is answering.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat table;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "proxy";
        title = "Proxy";
        folder = "Nova/Services";

        rows = [
          {
            panels = [
              (stat {
                title = "Config Reload";
                expr = "caddy_config_last_reload_successful";

                values = {
                  "0" = {
                    text = "Failed";
                    color = "red";
                  };

                  "1" = {
                    text = "OK";
                    color = "green";
                  };
                };
              })

              (stat {
                title = "Last Reload";
                expr = "caddy_config_last_reload_success_timestamp_seconds * 1000";
                unit = "dateTimeFromNow";
              })

              (stat {
                title = "Healthy Upstreams";
                expr = "sum(caddy_reverse_proxy_upstreams_healthy)";
                decimals = 0;
                color = "green";
              })
            ];
          }

          {
            panels = [
              (table {
                title = "Upstream Health";

                labels = [
                  {
                    name = "upstream";
                    title = "Upstream";
                  }

                  {
                    name = "instance";
                    title = "Instance";
                  }
                ];

                values = [
                  {
                    expr = "caddy_reverse_proxy_upstreams_healthy";
                    title = "Healthy";
                  }
                ];
              })
            ];
          }

          {
            title = "Requests";

            panels = [
              (logs.table {
                title = "By Name";

                query = ''
                  {_SYSTEMD_UNIT="caddy.service"} http.host:* | stats by (http.host) count() requests, count() if (http.status:>=500) failed, median(http.duration) duration
                '';

                labels = [
                  {
                    name = "http.host";
                    title = "Name";
                  }
                ];

                values = [
                  {
                    name = "requests";
                    title = "Requests";
                  }
                  {
                    name = "failed";
                    title = "Failed";
                  }
                  {
                    name = "duration";
                    title = "Median";
                    unit = "s";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Failed";
                query = ''{_SYSTEMD_UNIT="caddy.service"} http.status:>=400 | format "<http.status> <http.method> <http.host><http.uri>" as _msg'';
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="caddy.service"} !http.host:*'';
              })
            ];
          }
        ];
      })
    ];
  };
}
