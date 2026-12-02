# The lab's dashboards, a file each, laid out as Grafana's folders are:
# `lab/services/caddy.nix` is filed under Lab/Services. They are written
# here and not beside what they watch: a dashboard is about what I want
# to see, which is often several services at once, or none.
{ root, define, ... }:

let
  inherit (root.dashboards) health home lab;
in

{
  unit = define.group {
    includes = [
      health.health.unit
      home.home.unit

      lab.hosts.host.unit
      lab.hosts.overview.unit

      lab.services.dhcp.unit
      lab.services.discovery.unit
      lab.services.dns.unit
      lab.services.home-automation.unit
      lab.services.monitoring.unit
      lab.services.notifications.unit
      lab.services.proxy.unit
      lab.services.relay.unit
      lab.services.sync.unit
    ];
  };
}
