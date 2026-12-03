# What `terraform/network` reads about the lab: DNS for the domain, and
# who may reach whom over the tailnet.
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
    ;
  inherit (platform.services) dns ingest vpn;
in

{
  network = define.fact {
    type = t.attrs;
  };

  unit = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (dns) authority;
      inherit (ingress) private public;
      nodes = vpn.node;
      telemetry = ingest.server;
    };

    provides =
      {
        zone,
        authority,
        private,
        public,
        nodes,
        telemetry,
      }:
      [
        (terraform.network {
          lab = { inherit (zone) domain datacenter; };

          router = {
            hostName = authority.host;

            # Suffixes to point at the router's CoreDNS via Tailscale split DNS.
            dns.authoritative = authority.suffixes;
          };

          # Every machine also carries a tag of its own name, so access can
          # be granted to one machine: `tag:nas-001`.
          vpn.nodes = lib.listToAttrs (
            map (node: lib.nameValuePair node.name { tags = node.tags ++ [ node.name ]; }) (
              # Terraform looks each one up by name, and a device is not
              # known to Tailscale by the name it has here.
              lib.filter (node: node.kind == "host") nodes
            )
          );

          ingress = {
            private = lib.listToAttrs (
              map (route: lib.nameValuePair route.name { inherit (route) backend; }) private
            );

            public = lib.listToAttrs (
              map (route: lib.nameValuePair route.name { inherit (route) backend; }) public
            );
          };

          # Where every machine sends its metrics and logs: the one thing
          # each is let in for.
          telemetry = lib.throwIf (
            telemetry == null
          ) "terraform: nothing takes in the lab's telemetry" telemetry;
        })
      ];
  };
}
