# The reverse proxy for the tailnet: Caddy, with automatic HTTPS. Serves
# whatever the lab's machines ask to have served, and publishes a name for
# each.
{
  lib,
  units,
  self,
  module,
  ...
}:

let
  inherit (units.platform)
    datacenter
    host
    ingress
    nixos
    prometheus
    secrets
    ;
  inherit (units.services) dns vpn;

  tag = "ingress";
  metrics-port = 2019;

  withoutNulls = lib.filterAttrsRecursive (_: value: value != null);

  # A Caddy route for one name. Nulls are dropped, leaving:
  #   { match: [{ host: [string] }], handle: [{ handler, upstreams, transport?, flush_interval? }] }
  proxy =
    route:
    let
      tls = route.tls-verify != null;
    in
    withoutNulls {
      match = [ { host = [ route.name ]; } ];
      handle = [
        (withoutNulls {
          handler = "reverse_proxy";
          upstreams = [ { dial = route.backend; } ];
          flush_interval = if route.streaming then -1 else null;

          # Strip Origin/Referer so backends don't reject proxied
          # requests as cross-origin (CSRF protection).
          headers =
            if route.strip-origin then
              {
                request.delete = [
                  "Origin"
                  "Referer"
                ];
              }
            else
              null;

          transport =
            if tls || route.streaming then
              withoutNulls {
                protocol = "http";
                tls = if tls then { insecure_skip_verify = !route.tls-verify; } else null;
                read_timeout = if route.streaming then 0 else null;
                write_timeout = if route.streaming then 0 else null;
              }
            else
              null;
        })
      ];
    };
in

{
  main = module.component "main" {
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

        # Only names inside the lab's zone can be served.
        outside = lib.filter (
          route: route.name != zone.domain && !lib.hasSuffix ".${zone.domain}" route.name
        ) routes;
      in
      [
        (vpn.tag tag)

        (prometheus.target {
          job = "caddy";
          host = name;
          port = metrics-port;
          inherit tag;
        })

        # A CNAME for each name served, pointing at this machine's MagicDNS
        # name. A wildcard would be simpler, but it swallows the whole
        # domain: any name not behind the proxy would resolve here too.
        (map (
          route:
          dns.record {
            zone = zone.domain;
            type = "CNAME";
            name = if route.name == zone.domain then "@" else lib.removeSuffix ".${zone.domain}" route.name;
            value = "${name}.${zone.tailnet}.";
          }
        ) sorted)

        (nixos.module (
          { config, pkgs, ... }:

          {
            age.secrets.cloudflare-api-token.file = ./cloudflare-api-token.age;

            # A name outside the zone is broken twice over: the router can't
            # publish DNS for it, and the ACME policy below only holds a
            # token for the zone, so it can't get a certificate either.
            # Always a typo.
            assertions = [
              {
                assertion = outside == [ ];
                message = ''
                  ingress: names must be inside ${zone.domain}, but found
                  ${lib.concatMapStringsSep ", " (route: route.name) outside}.
                '';
              }
            ];

            services.caddy = {
              enable = true;

              package = pkgs.caddy.withPlugins {
                plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
                hash = "sha256-tubXIDCJnO2mvdnPlZclwDhNGaeeYLSt7lnni3+pXDo=";
              };

              settings = {
                # Prometheus metrics.
                admin = {
                  listen = "0.0.0.0:${toString metrics-port}";
                  origins = [ "0.0.0.0:${toString metrics-port}" ];
                };

                apps = {
                  http.servers.main = {
                    listen = [ ":443" ];
                    routes = map proxy sorted;
                  };

                  tls.automation.policies = [
                    {
                      subjects = map (route: route.name) sorted;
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
                    }
                  ];
                };
              };
            };

            systemd.services.caddy.serviceConfig.EnvironmentFile = config.age.secrets.cloudflare-api-token.path;
          }
        ))
      ];
  };

  unit = module.group "unit" {
    config = [
      # Cloudflare API token for ACME DNS-01 challenge.
      # Create at: https://dash.cloudflare.com/profile/api-tokens
      # Permissions: Zone DNS Edit + Zone Read for selfhosted.city
      (secrets.use { file = "units/stacks/ingress/private/cloudflare-api-token.age"; })

      self.main
    ];
  };
}
