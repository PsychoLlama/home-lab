# Machine metrics. Every machine in the lab runs it.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    host
    nixos
    prometheus
    ;
in

rhizome.unit "node-exporter" {
  unit = rhizome.component {
    uses = { inherit (host) name; };

    config =
      { name }:
      [
        (nixos.module { lab.services.node-exporter.enable = true; })

        (prometheus.target {
          job = "node";
          host = name;
          port = 9100;

          # Carried by every machine in the lab.
          tag = "lab";
        })
      ];
  };
}
