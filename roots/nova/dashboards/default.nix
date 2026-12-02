# The lab's dashboards, a file each. They are written here and not beside
# what they watch: a dashboard is about what I want to see, which is often
# several services at once, or none.
{ root, define, ... }:

let
  inherit (root.dashboards)
    caddy
    coredns
    etcd
    health
    home
    home-assistant
    kea-dhcp
    ntfy
    syncthing
    ;
in

{
  unit = define.group {
    includes = [
      caddy.unit
      coredns.unit
      etcd.unit
      health.unit
      home.unit
      home-assistant.unit
      kea-dhcp.unit
      ntfy.unit
      syncthing.unit
    ];
  };
}
