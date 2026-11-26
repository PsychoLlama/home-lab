# Push notifications.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    datacenter
    host
    ingress
    nixos
    prometheus
    ;
  inherit (units.services) vpn;

  tag = "ntfy";
  port = 2586;
  metrics-port = 9095;
in

rhizome.unit "ntfy" {
  unit = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    config =
      { zone, name }:
      let
        address = "ntfy.${zone.domain}";
      in
      [
        (vpn.tag tag)

        (ingress.private {
          name = address;
          backend = "${name}:${toString port}";
          inherit tag;
          streaming = true;
        })

        (prometheus.target {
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
