# What Terraform needs to know about the lab: DNS for the domain, who may
# reach whom over the tailnet, and where dashboards are shown. Written to
# `terraform/config.json`.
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
    dashboards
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

  unit = define.component {
    uses = {
      inherit (dashboards) board server;
      inherit (datacenter) zone;
      inherit (dns) authority;
      inherit (ingress) private public;
      nodes = vpn.node;
      targets = metrics.scrape;
    };

    provides =
      {
        board,
        server,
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

          dashboards = {
            inherit (server) url;

            # Each board as Grafana stores it, by the name in its link.
            boards = lib.listToAttrs (
              map (
                board:
                lib.nameValuePair board.name {
                  folder = if board.folder == null then server.folder else board.folder;
                  json = dashboards.lib.render server.datasources board;
                }
              ) board
            );
          };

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
              map (route: lib.nameValuePair route.name { inherit (route) backend; }) public
            );
          };

          # Machine to ports. Monitoring is granted these, and nothing else.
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
