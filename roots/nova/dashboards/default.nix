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

      lab.services.caddy.unit
      lab.services.coredns.unit
      lab.services.etcd.unit
      lab.services.home-assistant.unit
      lab.services.kea-dhcp.unit
      lab.services.monitoring.unit
      lab.services.ntfy.unit
      lab.services.relay.unit
      lab.services.syncthing.unit
    ];
  };
}
