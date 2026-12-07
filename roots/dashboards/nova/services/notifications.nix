# Notifications: who is listening, and what is being published.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "notifications";
        title = "Notifications";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Messages Cached";
                expr = "ntfy_messages_cached_total";
                decimals = 0;
              })
              (stat {
                title = "Topics";
                expr = "ntfy_topics_total";
                decimals = 0;
              })
              (stat {
                title = "Subscribers";
                expr = "ntfy_subscribers_total";
                decimals = 0;
              })
              (stat {
                title = "Users";
                expr = "ntfy_users_total";
                decimals = 0;
              })
            ];
          }

          {
            panels = [
              (stat {
                title = "HTTP Requests (24h)";
                expr = "sum(increase(ntfy_http_requests_total[24h]))";
                decimals = 0;
              })
              (stat {
                title = "Attachments Size";
                expr = "ntfy_attachments_total_size";
                unit = "bytes";
              })
              (stat {
                title = "Visitors";
                expr = "ntfy_visitors_total";
                decimals = 0;
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Messages Published (1h)";
                decimals = 0;

                series = [
                  {
                    expr = "increase(ntfy_messages_published_success[1h])";
                    legend = "Published";
                  }
                  {
                    expr = "increase(ntfy_messages_published_failure[1h])";
                    legend = "Failed";
                  }
                ];
              })

              (timeseries {
                title = "HTTP Requests";
                unit = "reqps";

                series = [
                  {
                    expr = "rate(ntfy_http_requests_total[5m])";
                    legend = "{{http_method}} {{http_code}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="ntfy-sh.service"} !"Server stats"'';
              })
            ];
          }
        ];
      })
    ];
  };
}
