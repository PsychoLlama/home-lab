# What Terraform needs to know about the lab: DNS for the domain, and who
# may reach whom over the tailnet. Written to `terraform/config.json`.
{
  lib,
  platform,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  terraform = self;

  inherit (platform)
    datacenter
    ingress
    metrics
    ;
  inherit (platform.services) dns vpn;
in

{
  config = define.fact {
    type = t.attrs;
  };

  unit = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (dns) authority;
      inherit (ingress) private public;
      nodes = vpn.node;
      targets = metrics.scrape;
    };

    provides =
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

          # Every machine also carries a tag of its own name, so access can
          # be granted to one machine: `tag:nas-001`.
          vpn.nodes = lib.listToAttrs (
            map (node: lib.nameValuePair node.name { tags = node.tags ++ [ node.name ]; }) nodes
          );

          ingress = {
            private = lib.listToAttrs (
              map (route: lib.nameValuePair route.name { inherit (route) backend; }) private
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

          # Machine to ports. Prometheus is granted these, and nothing else.
          # What isn't on the tailnet needs no grant.
          monitoring.grants = lib.mapAttrs (_: group: lib.unique (map (target: target.port) group)) (
            lib.groupBy (target: target.host) (
              lib.filter (target: lib.elem target.host (map (node: node.name) nodes)) targets
            )
          );
        })
      ];
  };
}
