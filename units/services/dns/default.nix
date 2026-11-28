# The lab's DNS server: CoreDNS. Serves the records the datacenter's
# machines publish, hosts found by service discovery, a hosts file, and
# forwards the rest.
{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  inherit (units.platform) datacenter host nixos;
  inherit (units.services) discovery;

  optional = type: t.default (t.either type t.null) null;

  # How long answers are cached, in seconds.
  ttl = "60";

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
in

{
  # Where metrics are served, when asked for.
  values.metrics-port = 9153;

  # A record for whichever machine serves the zone.
  record = define.collection {
    scope = datacenter.scope;
    allow-unread = true;

    type = {
      zone = t.str;

      # Any record type: `A`, `CNAME`, `TXT`.
      type = t.str;

      # Any BIND zone record identifier, usually a subdomain. `@` for the
      # zone itself.
      name = t.str;

      value = t.str;
      ttl = t.default t.str ttl;
    };
  };

  # The address of a DNS server, for DHCP to hand out.
  nameserver = define.collection {
    scope = datacenter.scope;
    type = t.str;
    allow-unread = true;
  };

  # The names the lab's server answers for, as DNS suffixes. Split-horizon
  # resolvers delegate exactly these: delegating the whole zone would shadow
  # public records for names hosted outside the lab.
  authority = define.fact {
    scope = datacenter.scope;
    allow-unread = true;

    type = {
      host = host.name.type;
      suffixes = t.list t.str;
    };
  };

  lib = {
    /**
      The names a DNS server answers for, as suffixes: every discovery
      zone, plus one entry per record.

      # Type

      ```
      authoritative :: { discovery :: [String], zones :: { [String] :: [Record] } } -> [String]
      ```
    */
    authoritative =
      { discovery, zones }:
      lib.unique (
        discovery
        ++ lib.concatLists (
          lib.mapAttrsToList (
            zone:
            map (
              record:
              # A wildcard claims the whole zone, and "@" *is* the zone. Both
              # collapse to the zone name, which still suffix-matches.
              if record.name == "*" || record.name == "@" then zone else "${record.name}.${zone}"
            )
          ) zones
        )
      );
  };

  unit = define.unit (input: {
    type = {
      # Network interfaces to listen on. Loopback is always included.
      interfaces = t.default (t.list t.str) [ ];

      # Expose Prometheus metrics on `metrics-port`.
      metrics = t.default t.bool false;

      # An `/etc/hosts` structured file, given the package set. Can be used
      # with `pkgs.stevenblack-blocklist` for DNS-level adblock.
      hosts = optional t.function;

      # Where queries for other zones go. ORDER MATTERS. The first matching
      # zone is used even if a more specific zone is later in the list.
      forward = t.default (t.list {
        # The domain pattern being forwarded. `.` matches everything.
        zone = t.str;

        # `tls` (recommended), `udp`, or `resolv.conf`.
        method = t.default t.str "tls";

        # Address of the upstream server.
        ip = optional t.str;

        # Hostname used for session validation, for `tls`.
        servername = optional t.str;
      }) [ ];
    };

    uses = {
      inherit (host) name address;
      inherit (discovery) registry;
      records = self.record;
    };

    provides =
      {
        name,
        address,
        registry,
        records,
      }:
      let
        zones = lib.groupBy (record: record.zone) records;
        tailnet = lib.elem "tailscale0" input.interfaces;
        forwards = lib.concatMapStringsSep "\n" forward input.forward;
      in
      [
        (self.nameserver address)

        (self.authority {
          host = name;

          suffixes = self.lib.authoritative {
            discovery = lib.optional (registry != null) registry.zone;
            inherit zones;
          };
        })

        (nixos.module (
          { config, pkgs, ... }:

          let
            # A BIND zone file.
            file =
              zone: records:
              pkgs.unstable.writeText "${zone}.zone" ''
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
            # CoreDNS caches interface addresses at startup and won't rebind later.
            # Start after tailscaled so tailscale0 exists, but don't wait for
            # autoconnect (circular: Tailscale needs DNS to reach control plane).
            # Instead, restart CoreDNS after autoconnect assigns the Tailscale IPv4.
            systemd.services.coredns = lib.mkMerge [
              (lib.mkIf tailnet {
                wants = [ "tailscaled.service" ];
                after = [ "tailscaled.service" ];
              })

              # The same goes for every other interface. Under networkd the
              # default, `network.target`, comes before any address does.
              (lib.mkIf (input.interfaces != [ ]) {
                wants = [ "network-online.target" ];
                after = [ "network-online.target" ];
              })
            ];

            systemd.services.tailscaled-autoconnect = lib.mkIf tailnet {
              serviceConfig.ExecStartPost = [ "${config.systemd.package}/bin/systemctl restart coredns.service" ];
            };

            networking = {
              # Ignore advertised DNS servers and resolve queries locally,
              # before any other. In HA setups, other nameservers may be
              # unresponsive.
              nameservers = lib.mkBefore [ "127.0.0.1" ];

              # Expose DNS+UDP (no TCP support).
              firewall.interfaces = lib.genAttrs input.interfaces (_: {
                allowedUDPPorts = [ 53 ];
                allowedTCPPorts = lib.mkIf input.metrics [ self.values.metrics-port ];
              });
            };

            services.coredns = {
              enable = true;
              package = pkgs.coredns;

              # The server's name is sent as its Name Server Identifier, with
              # `OPT` records. Useful in HA setups to tell servers apart. At
              # the moment, only `dig` shows it.
              config = ''
                (common) {
                  bind ${toString ([ "lo" ] ++ input.interfaces)}

                  log
                  errors
                  local

                  nsid ${config.networking.fqdnOrHostName}
                }

                ${lib.optionalString (registry != null) ''
                  # Discovery zones get their own server block to avoid being
                  # shadowed by wildcard zones in parent domains.
                  ${registry.zone} {
                    import common
                    cache ${ttl}

                    etcd {
                      path ${registry.path}
                      fallthrough
                    }

                    ${forwards}
                  }
                ''}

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
                    prometheus 0.0.0.0:${toString self.values.metrics-port}
                  ''}

                  hosts ${if input.hosts == null then pkgs.emptyFile else input.hosts pkgs} {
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
