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

        (metrics.alert.each [
          {
            name = "disk-filling";
            expr = ''node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs"} / node_filesystem_size_bytes < 0.1'';
            "for" = "15m";
            summary = "{{ $labels.instance }} has under a tenth of {{ $labels.mountpoint }} left";
          }

          {
            name = "unit-failed";
            expr = ''node_systemd_unit_state{state="failed"} == 1'';
            summary = "{{ $labels.name }} failed on {{ $labels.instance }}";
          }
        ])
      ];
  };
}
