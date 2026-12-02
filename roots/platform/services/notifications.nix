# Push notifications: ntfy.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  notifications = self;
  inherit (root)
    dashboards
    datacenter
    host
    ingress
    metrics
    nixos
    ;
  inherit (dashboards.lib) stat timeseries;
  inherit (notifications.vars) port metrics-port;
in

{
  vars = {
    port = 2586;
    metrics-port = 9095;
  };

  # Where to post a notification: `${url}/<topic>`. Null when the
  # datacenter has no server for them.
  server = define.fact {
    scope = datacenter.scope;
    default = null;
    type = t.optional { url = t.str; };
  };

  unit = define.component (input: {
    type = {
      # The subdomain of the lab's domain it is served under.
      subdomain = t.str;

      # Serve Prometheus metrics, and say so with a `metrics.scrape`.
      metrics = t.default t.bool false;
    };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      let
        address = "${input.subdomain}.${zone.domain}";
      in
      [
        (notifications.server { url = "https://${address}"; })

        (ingress.private {
          name = address;
          backend = {
            host = name;
            inherit port;
          };
          streaming = true;
        })

        (lib.optionals input.metrics [
          (metrics.scrape {
            job = "ntfy";
            host = name;
            port = metrics-port;
          })

          (dashboards.board {
            name = "ntfy";
            title = "ntfy";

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
            ];
          })
        ])

        (nixos.module {
          services.ntfy-sh = {
            enable = true;

            settings = {
              base-url = "https://${address}";
              listen-http = "0.0.0.0:${toString port}";
            }
            // lib.optionalAttrs input.metrics {
              enable-metrics = true;
              metrics-listen-http = "0.0.0.0:${toString metrics-port}";
            };
          };
        })
      ];
  });
}
