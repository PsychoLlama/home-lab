# Machine metrics. Every machine in the lab runs it.
{ root, define, ... }:

let
  inherit (root)
    host
    metrics
    nixos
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

        (metrics.scrape {
          job = "node";
          host = name;
          inherit port;
        })
      ];
  };
}
