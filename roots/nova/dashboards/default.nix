# The lab's dashboards, a file each, laid out as Grafana's folders are:
# `nova/services/dns.nix` is filed under Nova/Services, and `home.nix`
# under nothing. They are written
# here and not beside what they watch: a dashboard is about what I want
# to see, which is often several services at once, or none.
{ root, define, ... }:

let
  inherit (root.dashboards) health home nova;
in

{
  unit = define.group {
    includes = [
      health.unit
      home.unit

      nova.hosts.host.unit
      nova.hosts.overview.unit

      nova.services.dhcp.unit
      nova.services.discovery.unit
      nova.services.dns.unit
      nova.services.home-automation.unit
      nova.services.monitoring.unit
      nova.services.notifications.unit
      nova.services.proxy.unit
      nova.services.relay.unit
      nova.services.storage.unit
      nova.services.sync.unit
    ];
  };
}
