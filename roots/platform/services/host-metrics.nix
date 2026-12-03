# Machine metrics: the Prometheus node exporter.
{
  host,
  root,
  self,
  define,
  ...
}:

let
  host-metrics = self;
  inherit (root) metrics;
  inherit (host) nixos;
  inherit (host-metrics.vars) port textfiles;
in

{
  vars = {
    port = 9100;

    # Where a unit leaves metrics of its own to be served with the
    # machine's, in a file named `<unit>.prom`.
    textfiles = "/run/metrics";
  };

  unit = define.component {
    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (nixos.module {
          services.prometheus.exporters.node = {
            enable = true;
            enabledCollectors = [ "systemd" ];
            extraFlags = [ "--collector.textfile.directory=${textfiles}" ];
            inherit port;

            # Whoever scrapes it is on this machine.
            listenAddress = "127.0.0.1";
          };

          systemd.tmpfiles.rules = [ "d ${textfiles} 0755 root root" ];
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
