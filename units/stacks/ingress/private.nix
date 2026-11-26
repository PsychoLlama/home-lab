# The reverse proxy for the tailnet. Serves whatever the lab's machines ask
# to have served, and publishes a name for each.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  inherit (units.platform)
    datacenter
    dns
    host
    ingress
    nixos
    prometheus
    secrets
    ;
  inherit (units.services) vpn;

  tag = "ingress";
in

rhizome.unit "ingress.private" (self: {
  main = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      routes = ingress.private;
    };

    # One record per route, so the list depends on the routes.
    emits = [
      dns.record
      nixos.module
      prometheus.target
      vpn.tag
    ];

    config =
      {
        zone,
        name,
        routes,
      }:
      let
        sorted = lib.sort (a: b: a.name < b.name) routes;
      in
      [
        (vpn.tag tag)

        (prometheus.target {
          job = "caddy";
          host = name;
          port = 2019;
          inherit tag;
        })

        # A CNAME for each name served, pointing at this machine's MagicDNS
        # name. A wildcard would be simpler, but it swallows the whole
        # domain: any name not behind the proxy would resolve here too.
        (map (
          route:
          dns.record {
            type = "CNAME";
            name = if route.name == zone.domain then "@" else lib.removeSuffix ".${zone.domain}" route.name;
            value = "${name}.${zone.tailnet}.";
          }
        ) sorted)

        (nixos.module {
          lab.services.ingress = {
            enable = true;
            prometheus.enable = true;

            hosts = lib.listToAttrs (
              map (
                route:
                lib.nameValuePair route.name {
                  inherit (route) backend streaming;
                  tls.verify = route.tls-verify;
                  stripOrigin = route.strip-origin;
                }
              ) routes
            );
          };
        })
      ];
  };

  unit = [
    # Cloudflare API token for ACME DNS-01 challenge.
    # Create at: https://dash.cloudflare.com/profile/api-tokens
    # Permissions: Zone DNS Edit + Zone Read for selfhosted.city
    (secrets.use { file = "modules/platforms/nixos/lab/services/ingress/cloudflare-api-token.age"; })

    self.main
  ];
})
