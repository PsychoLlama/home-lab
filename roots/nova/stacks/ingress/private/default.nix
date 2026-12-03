# The reverse proxy for the tailnet. Serves whatever the lab's machines ask
# to have served, and publishes a name for each.
{
  lib,
  host,
  platform,
  self,
  define,
  ...
}:

let
  # The platform's collection of the same name is `platform.ingress.private`.
  ingress.private = self;
  inherit (platform) datacenter;
  inherit (platform.services) dns proxy vpn;
  inherit (ingress.private.vars) cloudflare-token;
  inherit (ingress.private.lib) reach;
in

{
  /**
    The way through the tailnet from the proxy to a route's backend.

    # Type

    ```
    reach :: Route -> Grant
    ```
  */
  lib.reach = route: {
    from.role = "ingress";
    to.node = route.backend.host;
    ports = [ route.backend.port ];
  };

  # Cloudflare API token, for the zone's DNS.
  # Create at: https://dash.cloudflare.com/profile/api-tokens
  # Permissions: Zone DNS Edit + Zone Read for selfhosted.city
  vars.cloudflare-token = ./cloudflare-api-token.age;

  main = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      routes = platform.ingress.private;
    };

    provides =
      {
        zone,
        name,
        routes,
      }:
      [
        (vpn.tag "ingress")

        # The proxy reaches each backend on the machine it runs on, and
        # nowhere else.
        (vpn.server.grant.each (map reach routes))

        # A CNAME for each name served, pointing at this machine's MagicDNS
        # name. A wildcard would be simpler, but it swallows the whole
        # domain: any name not behind the proxy would resolve here too.
        (dns.record.each (
          map (route: {
            zone = zone.domain;
            type = "CNAME";
            name = if route.name == zone.domain then "@" else lib.removeSuffix ".${zone.domain}" route.name;
            value = "${name}.${zone.tailnet}.";
          }) (lib.sort (a: b: a.name < b.name) routes)
        ))
      ];
  };

  unit = define.group {
    includes = [
      (proxy.unit {
        plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
        hash = "sha256-tubXIDCJnO2mvdnPlZclwDhNGaeeYLSt7lnni3+pXDo=";
        environment = cloudflare-token;

        # Certificates by DNS challenge: nothing has to be reachable.
        issuers = [
          {
            module = "acme";
            challenges.dns = {
              provider = {
                name = "cloudflare";
                api_token = "{env.CLOUDFLARE_API_TOKEN}";
              };

              # Use public resolvers for ACME propagation checks.
              # The default system resolver (Tailscale MagicDNS)
              # follows CNAMEs into .ts.net which returns NOTIMP.
              resolvers = [ "1.1.1.1" ];
            };
          }
        ];
      })

      ingress.private.main
    ];
  };
}
