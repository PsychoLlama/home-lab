# Machine metrics. Every machine in the lab runs it.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    host
    nixos
    prometheus
    ;

  port = 9100;
in

rhizome.unit "node-exporter" {
  unit = rhizome.component {
    uses = { inherit (host) name; };

    config =
      { name }:
      [
        (nixos.module {
          services.prometheus.exporters.node = {
            enable = true;
            enabledCollectors = [ "systemd" ];
            inherit port;
          };
        })

        (prometheus.target {
          job = "node";
          host = name;
          inherit port;

          # Carried by every machine in the lab.
          tag = "lab";
        })
      ];
  };
}
