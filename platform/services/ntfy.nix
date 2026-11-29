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
  inherit (units.services) vpn;

  tag = "ntfy";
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
        (vpn.tag tag)

        (ingress.private {
          name = address;
          backend = {
            host = name;
            inherit port;
          };
          inherit tag;
          streaming = true;
        })

        (metrics.scrape {
          job = "ntfy";
          host = name;
          port = metrics-port;
          inherit tag;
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
