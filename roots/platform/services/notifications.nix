# Push notifications: ntfy.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  notifications = self;
  inherit (root)
    datacenter
    ingress
    metrics
    ;
  inherit (host) nixos;
  inherit (root.services) logs;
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

      # Whether a client that knows no post-quantum key exchange may
      # still subscribe: see `ingress.private`.
      classical-tls = t.default t.bool false;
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
          inherit (input) classical-tls;
        })

        # A date, a time, and how severe.
        (logs.parse {
          unit = "ntfy-sh.service";
          format = "regex";
          pattern = "^\\S+ \\S+ (?P<level>[A-Z]+) ";
          fields.level = "level";
        })

        (lib.optional input.metrics (
          metrics.scrape {
            job = "ntfy";
            host = name;
            port = metrics-port;
          }
        ))

        (nixos.module {
          services.ntfy-sh = {
            enable = true;

            settings = {
              base-url = "https://${address}";
              listen-http = "0.0.0.0:${toString port}";
            }
            // lib.optionalAttrs input.metrics {
              enable-metrics = true;
              metrics-listen-http = "127.0.0.1:${toString metrics-port}";
            };
          };
        })
      ];
  });
}
