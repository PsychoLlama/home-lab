# Machine metrics. Every machine in the lab runs it.
{ units, module, ... }:

let
  inherit (units.platform)
    host
    nixos
    prometheus
    ;

  port = 9100;
in

{
  unit = module.component "unit" {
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
