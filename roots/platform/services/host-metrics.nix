# Machine metrics: the Prometheus node exporter.
{
  root,
  self,
  define,
  ...
}:

let
  host-metrics = self;
  inherit (root)
    host
    metrics
    nixos
    ;
  inherit (host-metrics.vars) port;
in

{
  vars.port = 9100;

  unit = define.component {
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
