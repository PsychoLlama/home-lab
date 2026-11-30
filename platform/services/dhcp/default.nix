# A DHCP server: Kea. Serves the datacenter's networks on the interfaces it
# is given, and honors whatever reservations the datacenter holds.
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
  dhcp = self;
  inherit (units)
    datacenter
    host
    metrics
    nixos
    test
    ;
  inherit (units.services) discovery dns;

  optional = type: t.default (t.either type t.null) null;

  # Where metrics are served, when asked for.
  metrics-port = 9547;
in

{
  # A fixed address for one client, known by its MAC or by a client ID.
  reservation = define.collection {
    scope = datacenter.scope;

    type = {
      address = t.str;
      mac = optional t.str;
      client-id = optional t.str;
    };
  };

  lib = {
    /**
      A subnet ID for a network, hashed from its name.

      # Type

      ```
      subnet-id :: String -> Int
      ```
    */
    subnet-id =
      network:
      lib.pipe network [
        (builtins.hashString "md5")

        # Trim to avoid exceeding the max integer size of 2^32.
        (lib.substring 0 7)

        # Hashes are hex encoded.
        lib.fromHexString

        # Subnet IDs must never be zero.
        (builtins.add 1)
      ];

    /**
      A DHCP client identifier for an IPv4 address. Useful to "hard-code"
      the address but keep the router, DNS, and other fields dynamic.

      A hex string, for compatibility with Kea.

      # Type

      ```
      client-id :: String -> String
      ```
    */
    client-id =
      address:
      lib.pipe address [
        # ["127", "0", "0", "1"]
        (lib.splitString ".")

        # [127, 0, 0, 1]
        (map lib.strings.toInt)

        # ["7F", "0", "0", "1"]
        (map lib.trivial.toHexString)

        # ["7F", "00", "00", "01"]
        (map (lib.strings.fixedWidthString 2 "0"))

        # "7F:00:00:01"
        (lib.concatStringsSep ":")

        # "FE:01:7F:00:00:01"
        (id: "FE:01:${id}")
      ];
  };

  unit = define.unit (input: {
    type = {
      # The interface each network is served on, by network name.
      interfaces = t.attrs-of t.str;

      # Serve Prometheus metrics, and say so with a `metrics.scrape`.
      metrics = t.default t.bool false;
    };

    uses = {
      inherit (host) name;
      inherit (datacenter) networks;
      nameservers = dns.nameserver;
      reservations = dhcp.reservation;
      inherit (discovery) registry;
    };

    provides =
      {
        name,
        networks,
        nameservers,
        reservations,
        registry,
      }:
      let
        served = lib.mapAttrs (
          name: interface:
          (networks.${name} or (throw "dhcp: `${name}` is not a network in this datacenter"))
          // {
            inherit interface;
          }
        ) input.interfaces;
      in
      [
        (test.vm ./vm.test.nix)

        (lib.optional input.metrics (
          metrics.scrape {
            job = "kea";
            host = name;
            port = metrics-port;
          }
        ))

        (nixos.module (
          { config, pkgs, ... }:

          let
            kea = pkgs.kea; # Not configurable outside nixpkgs.
            json = pkgs.formats.json { };
          in

          {
            # Open DHCP ports on participating LAN interfaces.
            networking.firewall.interfaces = lib.mapAttrs' (_: network: {
              name = network.interface;
              value.allowedUDPPorts = [ 67 ];
            }) served;

            # Prometheus exporter for Kea DHCP metrics
            services.prometheus.exporters.kea = lib.mkIf input.metrics {
              enable = true;
              port = metrics-port;
              targets = [ "http://localhost:8000" ];
            };

            services.kea = {
              # Control agent provides HTTP API for metrics
              ctrl-agent = lib.mkIf input.metrics {
                enable = true;
                settings = {
                  http-host = "127.0.0.1";
                  http-port = 8000;
                  control-sockets.dhcp4 = {
                    socket-type = "unix";
                    socket-name = "/run/kea/dhcp4.sock";
                  };
                };
              };

              dhcp4 = {
                enable = true;
                settings = {
                  valid-lifetime = 3600;
                  renew-timer = 900;
                  rebind-timer = 1800;

                  control-socket = lib.mkIf input.metrics {
                    socket-type = "unix";
                    socket-name = "/run/kea/dhcp4.sock";
                  };

                  # Record leases for service discovery, so clients get DNS names.
                  hooks-libraries = lib.mkIf (registry != null) [
                    {
                      library = "${kea}/lib/kea/hooks/libdhcp_run_script.so";
                      parameters = {
                        sync = false; # Non-blocking script
                        # Linted when built. Kea runs it for every event, so
                        # its interpreter is one that seldom changes.
                        #
                        # Layout is the formatter's business (`just fmt`), so
                        # the rules it disagrees with are off.
                        name = pkgs.writers.writePython3 "record-leases" {
                          flakeIgnore = [
                            "E203"
                            "E501"
                            "E701"
                            "W503"
                          ];

                          makeWrapperArgs = [
                            "--set"
                            "ETCDCTL"
                            "${config.services.etcd.package}/bin/etcdctl"

                            "--set"
                            "ETCD_PREFIX"
                            registry.prefix
                          ];
                        } ./record-leases.py;
                      };
                    }
                  ];

                  lease-database = {
                    type = "memfile";
                    persist = true;
                    name = "/var/lib/kea/dhcp4.leases";
                  };

                  interfaces-config = {
                    dhcp-socket-type = "raw";
                    interfaces = lib.mapAttrsToList (_: network: network.interface) served;
                  };

                  subnet4 = map (network: {
                    id = dhcp.lib.subnet-id network.name;
                    subnet = network.subnet.cidr;
                    pools = map (lease: { pool = "${lease.start} - ${lease.end}"; }) network.pools;

                    option-data =
                      (lib.optionals (nameservers != [ ]) [
                        {
                          name = "domain-name-servers";
                          data = lib.concatStringsSep ", " nameservers;
                        }
                      ])
                      ++ [
                        {
                          name = "routers";
                          data = network.gateway;
                        }
                        {
                          name = "broadcast-address";
                          data = network.addresses.broadcast;
                        }
                      ];
                  }) (lib.attrValues served);

                  host-reservation-identifiers = [
                    "hw-address"
                    "client-id"
                  ];

                  reservations-global = true;
                  reservations-in-subnet = true;
                  reservations-out-of-pool = false;
                  reservations = map (
                    reservation:
                    {
                      ip-address = reservation.address;
                    }
                    // (
                      if reservation.mac != null then
                        { hw-address = reservation.mac; }
                      else
                        { client-id = reservation.client-id; }
                    )
                  ) reservations;
                };
              };
            };
          }
        ))
      ];
  });
}
