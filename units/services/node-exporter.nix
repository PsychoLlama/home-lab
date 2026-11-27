# Machine metrics. Every machine in the lab runs it.
{ units, define, ... }:

let
  inherit (units.platform)
    host
    nixos
    prometheus
    ;

  port = 9100;
in

{
  unit = define.unit {
    uses = { inherit (host) name; };

    provides =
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
