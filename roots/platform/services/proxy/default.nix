# A reverse proxy: Caddy, with automatic HTTPS. Serves whatever the
# datacenter's machines ask to have served.
#
# It listens twice. Private routes are answered on 443, and whoever runs it
# decides who gets that far. Public routes are answered on a port of their
# own, by a server that knows no other name: a request for a private one
# finds nothing there, whatever it claims to be for.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  proxy = self;
  inherit (root)
    datacenter
    host
    ingress
    metrics
    nixos
    secrets
    test
    ;

  inherit (proxy.values)
    port
    public-port
    metrics-port
    admin-port
    secret
    not-found
    input-type
    ;

  inherit (proxy.lib)
    withoutNulls
    forward
    private-route
    public-route
    ;
in

{
  values = {
    port = 443;
    public-port = 8443;
    metrics-port = 2019;

    # Caddy's admin API can rewrite all of its configuration, and asks for
    # no credentials. It answers this machine alone.
    admin-port = 2018;

    # The name the environment file is decrypted under.
    secret = "proxy-environment";

    # Caddy answers what matches no route with an empty 200.
    not-found = {
      handle = [
        {
          handler = "static_response";
          status_code = 404;
        }
      ];
    };

    # What both `main` and `unit` take.
    input-type = {
      # Caddy plugins to build with, and the hash of the result.
      plugins = t.default (t.list t.str) [ ];
      hash = t.default (t.either t.str t.null) null;

      # Who issues the certificates: Caddy issuer modules, tried in order.
      issuers = t.list t.attrs;
    };
  };

  lib = {
    withoutNulls = lib.filterAttrsRecursive (_: value: value != null);

    # Sends a request to where a route's backend listens.
    forward =
      route:
      let
        tls = route.tls-verify != null;
      in
      withoutNulls {
        handler = "reverse_proxy";
        upstreams = [ { dial = "${route.backend.host}:${toString route.backend.port}"; } ];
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
      };

    # A Caddy route for one private name.
    private-route = route: {
      match = [ { host = [ route.name ]; } ];
      handle = [ (forward route) ];
    };

    # A Caddy route for one public name, and only the paths it asked for.
    public-route = route: {
      match = [
        (withoutNulls {
          host = [ route.name ];
          path_regexp = if route.path == null then null else { pattern = "^(?:${route.path})$"; };
        })
      ];

      handle = [
        {
          handler = "reverse_proxy";
          upstreams = [ { dial = "${route.backend.host}:${toString route.backend.port}"; } ];
        }
      ];
    };
  };

  main = define.unit (input: {
    type = input-type // {
      # Whether there is an environment file to read.
      environment = t.bool;
    };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      inherit (ingress) private public;
    };

    provides =
      {
        zone,
        name,
        private,
        public,
      }:
      let
        by-name = lib.sort (a: b: a.name < b.name);

        # Only names inside the datacenter's zone can be served.
        outside = lib.filter (
          route: route.name != zone.domain && !lib.hasSuffix ".${zone.domain}" route.name
        ) (private ++ public);
      in
      [
        (test.vm ./vm.test.nix)

        (metrics.scrape {
          job = "caddy";
          host = name;
          port = metrics-port;
        })

        (nixos.module (
          { config, pkgs, ... }:

          {
            # A name outside the zone is always a typo. Nobody publishes
            # DNS for it, and an issuer holding a token for the zone can't
            # get it a certificate.
            assertions = [
              {
                assertion = outside == [ ];
                message = ''
                  proxy: names must be inside ${zone.domain}, but found
                  ${lib.concatMapStringsSep ", " (route: route.name) outside}.
                '';
              }
            ];

            services.caddy = {
              enable = true;

              package = lib.mkIf (input.plugins != [ ]) (
                pkgs.caddy.withPlugins { inherit (input) plugins hash; }
              );

              settings = {
                admin.listen = "localhost:${toString admin-port}";

                apps = {
                  http.servers = {
                    main = {
                      listen = [ ":${toString port}" ];
                      routes = map private-route (by-name private);
                    };

                    public = {
                      listen = [ ":${toString public-port}" ];
                      routes = map public-route (by-name public) ++ [ not-found ];
                    };

                    # Prometheus metrics, and nothing else of the admin
                    # API they used to be read from.
                    metrics = {
                      listen = [ ":${toString metrics-port}" ];
                      automatic_https.disable = true;

                      routes = [
                        {
                          match = [ { path = [ "/metrics" ]; } ];
                          handle = [ { handler = "metrics"; } ];
                        }
                        not-found
                      ];
                    };
                  };

                  tls.automation.policies = [
                    {
                      subjects = lib.unique (map (route: route.name) (by-name (private ++ public)));
                      inherit (input) issuers;
                    }
                  ];
                };
              };
            };

            systemd.services.caddy.serviceConfig.EnvironmentFile = lib.mkIf input.environment [
              config.age.secrets.${secret}.path
            ];
          }
        ))
      ];
  });

  # Lets the internet in. What arrives on these interfaces for 443 is
  # handed to the public server, and can reach no other.
  public = define.unit (input: {
    type.interfaces = t.list t.str;

    provides = [
      (nixos.module (
        { config, lib, ... }:
        let
          chain = "proxy-public";
        in
        {
          assertions = [
            {
              assertion = !config.networking.nftables.enable;
              message = "proxy: the redirect to the public server is written for iptables.";
            }
          ];

          networking.firewall = {
            interfaces = lib.genAttrs input.interfaces (_: {
              allowedTCPPorts = [ public-port ];
            });

            # A chain of its own, emptied each time: the firewall only
            # clears what it made itself.
            extraCommands = ''
              ip46tables -t nat -N ${chain} 2>/dev/null || true
              ip46tables -t nat -F ${chain}
              ${lib.concatMapStrings (interface: ''
                ip46tables -t nat -A ${chain} -i ${interface} -p tcp --dport ${toString port} -j REDIRECT --to-ports ${toString public-port}
              '') input.interfaces}
              ip46tables -t nat -C PREROUTING -j ${chain} 2>/dev/null || ip46tables -t nat -A PREROUTING -j ${chain}
            '';

            extraStopCommands = ''
              ip46tables -t nat -D PREROUTING -j ${chain} 2>/dev/null || true
              ip46tables -t nat -F ${chain} 2>/dev/null || true
              ip46tables -t nat -X ${chain} 2>/dev/null || true
            '';
          };
        }
      ))
    ];
  });

  unit = define.group (input: {
    type = input-type // {
      # What the issuers read from the environment, as `{env.NAME}`: the
      # encrypted file.
      environment = t.default (t.either t.path t.null) null;
    };

    includes = [
      (proxy.main {
        inherit (input) plugins hash issuers;
        environment = input.environment != null;
      })

      (lib.optional (input.environment != null) (
        secrets.use {
          name = secret;
          file = input.environment;
        }
      ))
    ];
  });
}
