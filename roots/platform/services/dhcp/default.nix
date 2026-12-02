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
    dashboards
    datacenter
    firewall
    host
    metrics
    nixos
    python
    test
    ;
  inherit (root.services) discovery dns;

  inherit (dashboards.lib)
    gauge
    stat
    table
    timeseries
    ;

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

  unit = define.component (input: {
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

        (lib.optionals input.metrics [
          (metrics.scrape {
            job = "kea";
            host = name;
            port = metrics-port;
          })

          (dashboards.board {
            name = "kea-dhcp";
            title = "Kea DHCP";

            rows = [
              {
                panels = [
                  (stat {
                    title = "Addresses Assigned";
                    expr = "sum(kea_dhcp4_addresses_assigned_total)";
                    decimals = 0;
                  })
                  (stat {
                    title = "Total Pool Size";
                    expr = "sum(kea_dhcp4_addresses_total)";
                    decimals = 0;
                  })

                  (gauge {
                    title = "Pool Utilization";
                    expr = "sum(kea_dhcp4_addresses_assigned_total) / sum(kea_dhcp4_addresses_total) * 100";
                    unit = "percent";
                    min = 0;
                    max = 100;

                    thresholds = [
                      {
                        above = 70;
                        color = "yellow";
                      }
                      {
                        above = 90;
                        color = "red";
                      }
                    ];
                  })

                  (stat {
                    title = "Declined Addresses";
                    expr = "sum(kea_dhcp4_addresses_declined_total)";
                    decimals = 0;
                    thresholds = [
                      {
                        above = 1;
                        color = "red";
                      }
                    ];
                  })
                ];
              }

              {
                panels = [
                  (table {
                    title = "Pool Utilization by Subnet";

                    labels = [
                      {
                        name = "subnet";
                        title = "Subnet";
                      }
                      {
                        name = "pool";
                        title = "Pool";
                      }
                    ];

                    values = [
                      {
                        expr = ''sum by (subnet, pool) (kea_dhcp4_addresses_assigned_total{pool!=""})'';
                        title = "Assigned";
                      }
                      {
                        expr = ''sum by (subnet, pool) (kea_dhcp4_addresses_total{pool!=""})'';
                        title = "Total";
                      }
                    ];
                  })
                ];
              }

              {
                panels = [
                  (timeseries {
                    title = "DHCP Packets";
                    unit = "pps";

                    series = [
                      {
                        expr = "rate(kea_dhcp4_packets_received_total[5m])";
                        legend = "Recv {{operation}}";
                      }
                      {
                        expr = "rate(kea_dhcp4_packets_sent_total[5m])";
                        legend = "Sent {{operation}}";
                      }
                    ];
                  })

                  (timeseries {
                    title = "Lease Activity";
                    unit = "ops";

                    series = [
                      {
                        expr = "sum by (subnet) (rate(kea_dhcp4_leases_reused_total[5m]))";
                        legend = "Reused {{subnet}}";
                      }
                      {
                        expr = "sum by (subnet) (rate(kea_dhcp4_addresses_reclaimed_total[5m]))";
                        legend = "Reclaimed {{subnet}}";
                      }
                    ];
                  })
                ];
              }
            ];
          })
        ])

        (firewall.udp {
          port = 67;
          interfaces = lib.attrValues input.interfaces;
        })

        (nixos.module (
          { config, pkgs, ... }:

          let
            kea = pkgs.kea; # Not configurable outside nixpkgs.
          in

          {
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
