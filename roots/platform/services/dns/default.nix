# The lab's DNS server: CoreDNS. Serves the records the datacenter's
# machines publish, a hosts file, and forwards the rest.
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
  dns = self;
  inherit (root)
    datacenter
    firewall
    metrics
    network
    test
    ;
  inherit (host) nixos;
  inherit (root.services) logs;

  inherit (dns.vars) ttl metrics-port;
in

{
  vars = {
    # How long answers are cached, in seconds.
    ttl = "60";

    # Where metrics are served, when asked for.
    metrics-port = 9153;

    # A query as the `log` plugin writes it. A name is kept without the
    # dot it ends in, unless the dot is all of it.
    query = lib.concatStrings [
      "^\\[(?P<level>\\w+)\\] (?P<client>\\S+):\\d+ - \\d+ "
      ''"(?P<type>\S+) \S+ (?P<name>\S+?)\.? (?P<protocol>\S+) [^"]*" ''
      "(?P<rcode>\\S+) \\S+ \\d+ (?P<duration>[\\d.]+)s$"
    ];
  };

  # A record for whichever machine serves the zone.
  record = define.collection {
    scope = datacenter.scope;

    type = {
      zone = t.str;

      # Any record type: `A`, `CNAME`, `TXT`.
      type = t.str;

      # Any BIND zone record identifier, usually a subdomain. `@` for the
      # zone itself.
      name = t.str;

      value = t.str;
      ttl = t.default t.str ttl;

      # Answered to whoever asks this server, and left out of what
      # split-horizon resolvers delegate to it: an address that only
      # leads somewhere from inside the datacenter.
      lan-only = t.default t.bool false;
    };
  };

  # The address of a DNS server, for DHCP to hand out.
  nameserver = define.collection {
    scope = datacenter.scope;
    type = t.str;
  };

  # The names the lab's server answers for, as DNS suffixes. Split-horizon
  # resolvers delegate exactly these: delegating the whole zone would shadow
  # public records for names hosted outside the lab.
  authority = define.fact {
    scope = datacenter.scope;

    type = {
      host = host.name.type;
      suffixes = t.list t.str;
    };
  };

  # An `/etc/hosts` structured file to answer from. Can be used with
  # `pkgs.stevenblack-blocklist` for DNS-level adblock.
  hosts = define.fact {
    scope = host.scope;
    type = t.optional t.path;
    default = null;
  };

  lib = {
    /**
      The CoreDNS `forward` block for one upstream.

      # Type

      ```
      forward :: { zone :: String, method :: String, ip :: String?, servername :: String? } -> String
      ```
    */
    forward =
      upstream:
      {
        tls = ''
          forward ${upstream.zone} tls://${upstream.ip} {
            tls_servername ${upstream.servername}
            health_check 1h
          }
        '';

        udp = ''
          forward ${upstream.zone} ${upstream.ip} {
            health_check 1h
          }
        '';

        "resolv.conf" = ''
          forward ${upstream.zone} /etc/resolv.conf
        '';
      }
      .${upstream.method};

    /**
      The names a DNS server answers for, as suffixes: one entry per
      record that is not `lan-only`, and a zone in `whole` as itself. Such a zone has no names
      anywhere else for the suffix to shadow, and those it has come and
      go without the list changing.

      # Type

      ```
      authoritative :: { whole :: [String], zones :: { [String] :: [Record] } } -> [String]
      ```
    */
    authoritative =
      { whole, zones }:
      lib.unique (
        lib.concatLists (
          lib.mapAttrsToList (
            zone: records:
            map
              (
                record:
                # A wildcard claims the whole zone, and "@" *is* the zone. Both
                # collapse to the zone name, which still suffix-matches.
                if lib.elem zone whole || record.name == "*" || record.name == "@" then
                  zone
                else
                  "${record.name}.${zone}"
              )
              # A resolver elsewhere is better off with the public answer.
              (lib.filter (record: !(record.lan-only or false)) records)
          ) zones
        )
      );
  };

  unit = define.component (input: {
    type = {
      # Network interfaces queries are accepted from. The server listens
      # on every address, and the firewall keeps the rest out.
      interfaces = t.default (t.list t.str) [ ];

      # Address ranges answered besides the datacenter's networks. The
      # server answers nobody else, with or without a firewall.
      clients = t.default (t.list t.str) [ ];

      # Serve Prometheus metrics, and say so with a `metrics.scrape`.
      metrics = t.default t.bool false;

      # Where queries for other zones go. ORDER MATTERS. The first matching
      # zone is used even if a more specific zone is later in the list.
      forward = t.default (t.list {
        # The domain pattern being forwarded. `.` matches everything.
        zone = t.str;

        # `tls` is recommended.
        method = t.default (t.enum [
          "tls"
          "udp"
          "resolv.conf"
        ]) "tls";

        # Address of the upstream server.
        ip = t.optional t.str;

        # Hostname used for session validation, for `tls`.
        servername = t.optional t.str;
      }) [ ];
    };

    uses = {
      inherit (host) name;
      inherit (network) address;
      inherit (datacenter) networks host-domain;
      inherit (dns) hosts;
      records = dns.record;
    };

    provides =
      {
        name,
        address,
        networks,
        host-domain,
        hosts,
        records,
      }:
      let
        zones = lib.groupBy (record: record.zone) records;
        forwards = lib.concatMapStringsSep "\n" dns.lib.forward input.forward;

        # Everyone the server answers. Over IPv6 a network's devices ask
        # from link-local addresses, which never leave the link, so the
        # prefix the ISP delegates need not be known.
        clients = [
          "127.0.0.0/8"
          "::1/128"
          "fe80::/10"
        ]
        ++ lib.mapAttrsToList (_: network: network.subnet.cidr) networks
        ++ input.clients;
      in
      [
        (test.vm ./vm.test.nix)

        (dns.nameserver address)

        # A line for each query, as the `log` plugin writes them: who
        # asked, for what, and what they were told.
        (logs.parse {
          unit = "coredns.service";
          format = "regex";
          pattern = dns.vars.query;

          fields = {
            level = "level";
            "dns.client" = "client";
            "dns.type" = "type";
            "dns.name" = "name";
            "dns.protocol" = "protocol";
            "dns.rcode" = "rcode";
            "dns.duration" = "duration";
          };
        })

        (lib.optional input.metrics (
          metrics.scrape {
            job = "coredns";
            host = name;
            port = metrics-port;
          }
        ))

        (dns.authority {
          host = name;

          # The datacenter's machines and devices are named nowhere else.
          suffixes = dns.lib.authoritative {
            whole = [ host-domain ];
            inherit zones;
          };
        })

        # DNS over UDP. Nothing is served over TCP.
        (firewall.udp {
          port = 53;
          inherit (input) interfaces;
        })

        (nixos.module (
          { config, pkgs, ... }:

          let
            # A BIND zone file.
            file =
              zone: records:
              pkgs.writeText "${zone}.zone" ''
                $ORIGIN ${zone}.
                @       IN SOA dns trash (
                        1         ; Version number
                        60        ; Zone refresh interval
                        30        ; Zone update retry timeout
                        180       ; Zone TTL
                        3600)     ; Negative response TTL

                ; Custom records
                ${lib.concatMapStrings (record: ''
                  ${record.name}  ${record.ttl} IN ${record.type} ${record.value}
                '') records}
              '';
          in

          {
            networking = {
              # Ignore advertised DNS servers and resolve queries locally,
              # before any other. In HA setups, other nameservers may be
              # unresponsive.
              nameservers = lib.mkBefore [ "127.0.0.1" ];
            };

            services.coredns = {
              enable = true;
              package = pkgs.coredns;

              # The server's name is sent as its Name Server Identifier, with
              # `OPT` records. Useful in HA setups to tell servers apart. At
              # the moment, only `dig` shows it.
              config = ''
                (common) {
                  # No `bind`. Given interfaces, CoreDNS looks up their
                  # addresses once at startup and never again. It then misses
                  # every address that arrives later: a link-local one still
                  # being checked for duplicates, a delegated prefix, the
                  # tailnet's.

                  log
                  errors
                  local

                  # Strangers get no reply at all. Even a refusal can be
                  # aimed at someone by forging the address it was asked
                  # from.
                  acl {
                    allow net ${lib.concatStringsSep " " clients}
                    drop
                  }

                  nsid ${config.networking.fqdnOrHostName}
                }

                ${lib.concatStrings (
                  lib.mapAttrsToList (zone: records: ''
                    # Zone server block for ${zone}
                    ${zone} {
                      import common
                      cache ${ttl}

                      file ${file zone records} {
                        reload 0
                        fallthrough
                      }

                      ${forwards}
                    }
                  '') zones
                )}

                . {
                  import common
                  cache ${ttl}

                  ${lib.optionalString input.metrics ''
                    prometheus 127.0.0.1:${toString metrics-port}
                  ''}

                  hosts ${if hosts == null then pkgs.emptyFile else hosts} {
                    fallthrough
                    reload 0
                    ttl ${ttl}
                  }

                  # Upstream DNS servers
                  ${forwards}
                }
              '';
            };
          }
        ))
      ];
  });
}
