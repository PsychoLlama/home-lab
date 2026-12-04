{
  lib,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics network test;
  inherit (host) nixos;
  inherit (root.services) dhcp dns;

  gateway = "10.0.5.3";
  reserved-mac = "02:00:00:00:00:68";
in

{
  tree =
    test.datacenter
      {
        networks.test = {
          cidr = "${gateway}/24";
          static = 20;
          ipv6.subnet-id = 0;
          pools = [
            {
              start = "10.0.5.22";
              end = "10.0.5.22";
            }
          ];
        };
      }
      [
        # Nothing collects here. The exporter is asked directly.
        (rhizome.discard metrics.scrape)

        (test.host { name = "server"; } [
          (dhcp.unit {
            interfaces.test = "eth1";
            metrics = true;
          })
          (dns.nameserver gateway)

          (network.device {
            network = "test";
            host = 8;
            mac = reserved-mac;
          })

          (nixos.module (
            { config, ... }:
            {
              virtualisation.vlans = [ 1 ];
              networking.useDHCP = false;

              assertions = [
                {
                  assertion = lib.any (port: port == 67) config.networking.firewall.interfaces.eth1.allowedUDPPorts;

                  message = ''
                    DHCP server did not open firewall.
                  '';
                }
              ];

              # Use scripted networking instead of systemd-networkd to avoid
              # port 67 binding conflicts with Kea DHCP server.
              networking.interfaces.eth1.ipv4.addresses = [
                {
                  address = "10.0.5.11";
                  prefixLength = 24;
                }
              ];
            }
          ))
        ])

        (test.host { name = "client"; } [
          (nixos.module {
            virtualisation.vlans = [ 1 ];
            systemd.services.systemd-networkd = {
              environment.SYSTEMD_LOG_LEVEL = "debug";
            };

            networking = {
              useNetworkd = true;
              useDHCP = false;
              interfaces.eth1.useDHCP = true;
            };
          })
        ])

        (test.host { name = "reserved"; } [
          (nixos.module {
            virtualisation.vlans = [ 1 ];

            networking = {
              useDHCP = false;

              interfaces.eth1 = {
                useDHCP = true;
                macAddress = reserved-mac;
              };
            };
          })
        ])
      ];

  script =
    # python
    ''
      import json

      server.start()
      client.start()

      server.wait_for_unit("kea-dhcp4-server.service")

      with subtest("correct client IP is assigned"):
        client.wait_until_succeeds("ip addr show eth1 | grep -q '10.0.5.22/24'")

      with subtest("default gateway is assigned"):
        routes = json.loads(client.succeed("ip --json route"))
        gateways = {
          route["gateway"] for route in routes
          if (
            route["dev"] == "eth1" and
            route["protocol"] == "dhcp" and
            "gateway" in route
          )
        }

        assert "10.0.5.3" in gateways, f"Gateway was not assigned: {gateways}"

      with subtest("expected DNS servers are provided"):
        client.succeed("resolvectl dns eth1 | grep -q '10.0.5.3'")

      with subtest("reservations are given to recognized hosts"):
        reserved.start()
        reserved.wait_until_succeeds("ip addr show eth1 | grep -q '10.0.5.8/24'")

      with subtest("metrics are read from the server"):
        server.wait_for_unit("prometheus-kea-exporter.service")

        server.wait_until_succeeds(
          "curl -sf http://127.0.0.1:${toString dhcp.vars.metrics-port}/metrics | grep -q '^kea_dhcp4_addresses_assigned_total'"
        )
    '';
}
