# Machine metrics. Every machine in the lab runs it.
{
  root,
  self,
  define,
  ...
}:

let
  node-exporter = self;
  inherit (root)
    host
    metrics
    nixos
    ;
  inherit (node-exporter.vars) port;
in

{
  vars.port = 9100;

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
