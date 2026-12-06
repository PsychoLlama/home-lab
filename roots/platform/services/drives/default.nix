# Drive health, as the drives report it themselves: SMART, read by the
# Prometheus smartctl exporter. It finds the drives on its own. Those that
# can't say, like SD cards, are not among them.
#
# It is let into NVMe drives as they appear: reboot the machine after
# adding this.
{
  host,
  root,
  self,
  define,
  ...
}:

let
  drives = self;
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (drives.vars) interval port;
in

{
  vars = {
    port = 9633;

    # How often a drive is asked. Scraped no more often: it would only be
    # told the same again.
    interval = "60s";
  };

  unit = define.component {
    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (test.vm ./vm.test.nix)

        (nixos.module (
          { config, ... }:

          {
            services.prometheus.exporters.smartctl = {
              enable = true;
              maxInterval = interval;
              inherit port;

              # Whoever scrapes it is on this machine.
              listenAddress = "127.0.0.1";
            };
          }
        ))

        (metrics.scrape {
          job = "drives";
          host = name;
          inherit interval port;
        })

        (metrics.alert.each [
          {
            name = "drive-failing";
            expr = "smartctl_device_smart_status == 0";
            summary = "{{ $labels.device }} on {{ $labels.instance }} fails its own health check";
          }

          # It found drives and can't read them: nothing above would say.
          {
            name = "drives-unread";
            expr = "smartctl_devices > on (instance) (count by (instance) (smartctl_device_smart_status) or on (instance) smartctl_devices * 0)";
            "for" = "15m";
            summary = "{{ $labels.instance }} can't read the health of every drive it has";
          }

          # NVMe's own: spare blocks running out, too hot, gone read-only
          # or no longer reliable. A bit for each.
          {
            name = "drive-warning";
            expr = "smartctl_device_critical_warning > 0";
            summary = "{{ $labels.device }} on {{ $labels.instance }} warns of itself: {{ $value }}";
          }

          # Of the writes it was built to take. It may outlive them, and
          # is replaced before finding out.
          {
            name = "drive-worn";
            expr = "smartctl_device_percentage_used >= 90";
            "for" = "1h";
            summary = "{{ $labels.device }} on {{ $labels.instance }} has used {{ $value }}% of its life";
          }

          # Data it could not give back. The count never falls, so it is
          # said when it rises.
          {
            name = "drive-lost-data";
            expr = "increase(smartctl_device_media_errors[1h]) > 0";
            "for" = "0m";
            summary = "{{ $labels.device }} on {{ $labels.instance }} had {{ $value }} media errors in an hour";
            event = true;
          }
        ])
      ];
  };
}
