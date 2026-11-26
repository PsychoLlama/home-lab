# What Terraform needs to know about the lab: DNS for the domain, and who
# may reach whom over the tailnet. Written to `terraform/config.json`.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;

  inherit (units.platform)
    datacenter
    dns
    ingress
    prometheus
    ;
  inherit (units.services) vpn;
in

rhizome.unit "terraform" (terraform: {
  config = rhizome.channel {
    type = t.attrs;
    merge = rhizome.merge.one;
  };

  unit = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (dns) authority;
      inherit (ingress) private public;
      nodes = vpn.node;
      targets = prometheus.target;
    };

    config =
      {
        zone,
        authority,
        private,
        public,
        nodes,
        targets,
      }:
      [
        (terraform.config {
          lab = { inherit (zone) domain datacenter; };

          router = {
            hostName = authority.host;

            # Suffixes to point at the router's CoreDNS via Tailscale split DNS.
            dns.authoritative = authority.suffixes;
          };

          vpn.nodes = lib.listToAttrs (
            map (node: lib.nameValuePair node.name { inherit (node) tags; }) nodes
          );

          ingress = {
            private = lib.listToAttrs (
              map (
                route:
                lib.nameValuePair route.name {
                  inherit (route) backend;
                  acl.tag = route.tag;
                }
              ) private
            );

            public = lib.listToAttrs (
              map (
                route:
                lib.nameValuePair route.name {
                  inherit (route) service path;
                  tlsVerify = route.tls-verify;
                }
              ) public
            );
          };

          # Tag to ports. Prometheus is granted these, and nothing else.
          monitoring.grants = lib.mapAttrs (_: group: lib.unique (map (target: target.port) group)) (
            lib.groupBy (target: target.tag) (lib.filter (target: target.tag != null) targets)
          );
        })
      ];
  };
})
