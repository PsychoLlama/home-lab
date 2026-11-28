{
  lib,
  units,
  define,
  ...
}:

let
  inherit (units.platform) nixos test;
  inherit (units.services) dhcp dns;

  gateway = "10.0.5.3";
  reserved = "10.0.5.68";
in

{
  unit = define.unit {
    provides = [
      (test.lib.vm "dhcp" {
        tree =
          test.datacenter
            {
              networks.test = {
                cidr = "${gateway}/24";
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
              (test.host { name = "server"; } [
                (dhcp.unit { interfaces.test = "eth1"; })
                (dns.nameserver gateway)

                (dhcp.reservation {
                  address = reserved;
                  client-id = dhcp.lib.client-id reserved;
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
                    interfaces.eth1.useDHCP = true;

                    dhcpcd.extraConfig = ''
                      clientid ${dhcp.lib.client-id reserved}
                    '';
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
              reserved.wait_until_succeeds("ip addr show eth1 | grep -q '10.0.5.68/24'")
          '';
      })
    ];
  };
}
