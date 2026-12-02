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
    dashboards
    datacenter
    firewall
    host
    ingress
    metrics
    nixos
    secrets
    test
    ;

  inherit (proxy.vars)
    port
    public-port
    metrics-port
    admin-port
    secret
    not-found
    input-type
    ;

  inherit (dashboards.lib) stat table;

  inherit (proxy.lib)
    withoutNulls
    forward
    private-route
    public-route
    ;
in

{
  vars = {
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
      hash = t.optional t.str;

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

  main = define.component (input: {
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

        (dashboards.board {
          name = "caddy";
          title = "Caddy";
          folder = "Lab";

          rows = [
            {
              panels = [
                (stat {
                  title = "Config Reload";
                  expr = "caddy_config_last_reload_successful";

                  values = {
                    "0" = {
                      text = "Failed";
                      color = "red";
                    };

                    "1" = {
                      text = "OK";
                      color = "green";
                    };
                  };
                })

                (stat {
                  title = "Last Reload";
                  expr = "caddy_config_last_reload_success_timestamp_seconds * 1000";
                  unit = "dateTimeFromNow";
                })

                (stat {
                  title = "Healthy Upstreams";
                  expr = "sum(caddy_reverse_proxy_upstreams_healthy)";
                  decimals = 0;
                  color = "green";
                })
              ];
            }

            {
              panels = [
                (table {
                  title = "Upstream Health";
                  expr = "caddy_reverse_proxy_upstreams_healthy";

                  columns = [
                    {
                      field = "upstream";
                      title = "Upstream";
                    }

                    {
                      field = "instance";
                      title = "Instance";
                    }

                    {
                      field = "Value";
                      title = "Healthy";
                    }
                  ];
                })
              ];
            }
          ];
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
  public = define.component (input: {
    type.interfaces = t.list t.str;

    provides = [
      (firewall.tcp {
        port = public-port;
        inherit (input) interfaces;
      })

      (nixos.module (
        { lib, ... }:
        {
          networking.nftables.enable = true;

          # Rewritten before the firewall sees it, which is why the port
          # opened is the public server's own.
          networking.nftables.tables.proxy-public = {
            family = "inet";

            content = ''
              chain prerouting {
                type nat hook prerouting priority dstnat; policy accept;
                iifname { ${
                  lib.concatMapStringsSep ", " (interface: ''"${interface}"'') input.interfaces
                } } tcp dport ${toString port} redirect to :${toString public-port} comment "to the public server"
              }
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
      environment = t.optional t.path;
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
