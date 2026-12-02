# The reverse proxy: whether its configuration loaded, and whether what
# it forwards to is answering.
{ platform, define, ... }:

let
  inherit (platform) dashboards;
  inherit (dashboards.lib) stat table;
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
        ];
      })
    ];
  };
}
