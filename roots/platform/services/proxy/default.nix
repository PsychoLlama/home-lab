# A reverse proxy: Caddy, with automatic HTTPS. Serves whatever the
# datacenter's machines ask to have served.
#
# It listens twice. Private routes are answered on 443, and whoever runs it
# decides who gets that far. Public routes are answered there too, and on
# a port of their own by a server that knows no other name: a request for
# a private one finds nothing there, whatever it claims to be for.
{
  lib,
  types,
  host,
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
    firewall
    ingress
    metrics
    secrets
    test
    ;
  inherit (host) nixos;
  inherit (root.services) logs;

  inherit (proxy.vars)
    port
    public-port
    metrics-port
    admin-port
    secret
    not-found
    post-quantum
    input-type
    ;

  inherit (proxy.lib)
    withoutNulls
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

    # How a connection is secured: the one key exchange that pairs
    # X25519 with ML-KEM, over TLS 1.3. A recorded session stays closed
    # while either half holds, and whoever offers neither is refused.
    post-quantum = {
      curves = [ "x25519mlkem768" ];
      protocol_min = "tls1.3";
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

    /**
      Where a backend is dialed from the machine named. One on the machine
      itself is reached over loopback: its name leads through the tailnet,
      and what the tailnet itself is served by could never be reached.

      # Type

      ```
      dial :: String -> { host :: String, port :: Int } -> String
      ```
    */
    dial =
      name: backend:
      "${if backend.host == name then "localhost" else backend.host}:${toString backend.port}";

    # Sends a request to where a route's backend listens, from the machine
    # named.
    forward =
      name: route:
      let
        tls = route.tls-verify != null;
      in
      withoutNulls {
        handler = "reverse_proxy";
        upstreams = [ { dial = proxy.lib.dial name route.backend; } ];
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

    # A Caddy route for one private name, on the machine named.
    private-route = name: route: {
      match = [ { host = [ route.name ]; } ];
      handle = [ (proxy.lib.forward name route) ];
    };

    # A Caddy route for one public name, on the machine named, and only
    # the paths it asked for.
    public-route = name: route: {
      match = [
        (withoutNulls {
          host = [ route.name ];
          path_regexp = if route.path == null then null else { pattern = "^(?:${route.path})$"; };
        })
      ];

      handle = [
        {
          handler = "reverse_proxy";
          upstreams = [ { dial = proxy.lib.dial name route.backend; } ];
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

        # The names among some routes whose clients cannot do better.
        classical =
          routes:
          lib.unique (map (route: route.name) (lib.filter (route: route.classical-tls) (by-name routes)));

        # How a listener's connections are secured. Caddy takes the first
        # policy that matches: names that asked are left Caddy's
        # defaults, and everyone else agrees post-quantum keys or none.
        policies =
          routes:
          lib.optional (classical routes != [ ]) { match.sni = classical routes; } ++ [ post-quantum ];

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

        # Caddy writes JSON. A request it answered says for which name,
        # how, and how long it took.
        (logs.parse {
          unit = "caddy.service";
          format = "json";

          fields = {
            level = "level";
            logger = "logger";
            "http.host" = "request.host";
            "http.method" = "request.method";
            "http.uri" = "request.uri";
            "http.client" = "request.remote_ip";
            "http.status" = "status";
            "http.duration" = "duration";
          };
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
                    # Both log every request they answer. The server
                    # for metrics, asked every few seconds, doesn't.
                    main = {
                      listen = [ ":${toString port}" ];

                      # A public name's exception is not made here: it
                      # is the internet's, and nobody inside gets it.
                      tls_connection_policies = policies private;

                      # What the internet may ask for, so may whoever got
                      # this far: this machine among them, which reaches
                      # its own address without passing the public
                      # server. A name served both ways is private here.
                      routes =
                        map (private-route name) (by-name private)
                        ++ map (public-route name) (
                          lib.filter (route: !lib.elem route.name (map (route: route.name) private)) (by-name public)
                        );

                      logs = { };
                    };

                    public = {
                      listen = [ ":${toString public-port}" ];

                      tls_connection_policies = policies public;

                      routes = map (public-route name) (by-name public) ++ [ not-found ];
                      logs = { };
                    };

                    # Prometheus metrics, and nothing else of the admin
                    # API they used to be read from.
                    metrics = {
                      listen = [ "localhost:${toString metrics-port}" ];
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

                      # P-384 keys. No issuer signs for a post-quantum
                      # key yet, and this is the strongest it does sign
                      # for.
                      key_type = "p384";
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
