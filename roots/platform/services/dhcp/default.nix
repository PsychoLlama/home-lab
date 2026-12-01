# A DHCP server: Kea. Serves the datacenter's networks on the interfaces it
# is given, and honors whatever reservations the datacenter holds.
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
  dhcp = self;
  inherit (root)
    datacenter
    host
    metrics
    nixos
    python
    test
    ;
  inherit (root.services) discovery dns;

  inherit (dhcp.vars) metrics-port;
in

{
  # Where metrics are served, when asked for.
  vars.metrics-port = 9547;

  # A fixed address for one client, known by its MAC address.
  reservation = define.collection {
    scope = datacenter.scope;

    type = {
      address = t.str;
      mac = t.str;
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
      inherit (python) script;
      nameservers = dns.nameserver;
      reservations = dhcp.reservation;
      inherit (discovery) registry;
    };

    provides =
      {
        name,
        networks,
        script,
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
                        # Kea runs it for every event.
                        name = script "record-leases" {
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

                  host-reservation-identifiers = [ "hw-address" ];

                  reservations-global = true;
                  reservations-in-subnet = true;
                  reservations-out-of-pool = false;
                  reservations = map (reservation: {
                    ip-address = reservation.address;
                    hw-address = reservation.mac;
                  }) reservations;
                };
              };
            };
          }
        ))
      ];
  });
}
