# Push notifications.
{ units, define, ... }:

let
  inherit (units)
    datacenter
    host
    ingress
    metrics
    nixos
    ;
  port = 2586;
  metrics-port = 9095;
in

{
  unit = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      let
        address = "ntfy.${zone.domain}";
      in
      [
        (ingress.private {
          name = address;
          backend = {
            host = name;
            inherit port;
          };
          streaming = true;
        })

        (metrics.scrape {
          job = "ntfy";
          host = name;
          port = metrics-port;
        })

        (nixos.module {
          services.ntfy-sh = {
            enable = true;

            settings = {
              base-url = "https://${address}";
              listen-http = "0.0.0.0:${toString port}";
              enable-metrics = true;
              metrics-listen-http = "0.0.0.0:${toString metrics-port}";
            };
          };
        })
      ];
  };
}
