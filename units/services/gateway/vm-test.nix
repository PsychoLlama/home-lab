{ units, define, ... }:

let
  inherit (units.platform) nixos test;
  inherit (units.services) dhcp gateway;

  wan-vlan-id = 1;
  lan-vlan-id = 2;
  ip = {
    client = "10.60.5.10";
    world = "192.168.65.0";
    g8w_wan = "192.168.65.10";
    g8w_lan = "10.60.5.0";
  };
in

{
  unit = define.unit {
    provides = [
      (test.lib.vm "gateway" {
        tree =
          test.datacenter
            {
              networks = {
                lan.cidr = "${ip.g8w_lan}/24";

                wan = {
                  cidr = "${ip.world}/24";
                  pools = [
                    {
                      start = ip.g8w_wan;
                      end = ip.g8w_wan;
                    }
                  ];
                };
              };
            }
            [
              # The client's web server, offered to the world.
              (gateway.port-forward {
                address = ip.client;
                tcp = [ 80 ];
              })

              # `world` exists on the outer network segment.
              (test.host { name = "world"; } [
                (dhcp.unit { interfaces.wan = "eth1"; })

                (nixos.module {
                  services.httpd.enable = true;
                  networking.firewall.allowedTCPPorts = [ 80 ];
                  virtualisation.vlans = [ wan-vlan-id ];
                  networking.interfaces.eth1.ipv4.addresses = [
                    {
                      address = ip.world;
                      prefixLength = 24;
                    }
                  ];
                })
              ])

              # `gateway` bridges between the outer and inner network segments.
              (test.host { name = "gateway"; } [
                (gateway.unit {
                  wan = "eth1";
                  interfaces.lan = "eth2";
                })

                (nixos.module {
                  services.openssh.enable = true;
                  virtualisation.vlans = [
                    wan-vlan-id
                    lan-vlan-id
                  ];
                })
              ])

              # `client` exists on the inner network segment.
              (test.host { name = "client"; } [
                (nixos.module {
                  virtualisation.vlans = [ lan-vlan-id ];
                  services.httpd.enable = true;
                  services.httpd.virtualHosts.localhost.documentRoot = "/etc/www";
                  environment.etc."www/index.html".text = "client";
                  networking.firewall.allowedTCPPorts = [ 80 ];

                  networking = {
                    defaultGateway = {
                      address = ip.g8w_lan;
                      interface = "eth1";
                    };

                    interfaces.eth1.ipv4.addresses = [
                      {
                        address = ip.client;
                        prefixLength = 24;
                      }
                    ];
                  };
                })
              ])
            ];

        script =
          # python
          ''
            import json

            world.start()
            client.start()

            world.wait_for_unit("network.target")
            world.wait_for_unit("httpd.service")

            client.wait_for_unit("network.target")
            client.wait_for_unit("httpd.service")

            # This makes sure there's no magic in the test that allows the client and
            # outside world to communicate directly.
            with subtest("client cannot reach world without gateway"):
              client.fail("curl --fail --connect-timeout 2 http://${ip.world}")

            gateway.start()
            gateway.wait_for_unit("dhcpcd.service")
            gateway.wait_for_unit("sshd.service")

            with subtest("preflight checks"):
              world.succeed("curl --fail http://localhost")

              # Same network. If this fails, it implies a firewall issue on the "world".
              gateway.succeed("curl --fail http://${ip.world}")
              gateway.succeed("curl --fail http://${ip.client}")

              client.succeed("ping -c 1 ${ip.g8w_lan}")

            with subtest("gateway was assigned correct IP address"):
              result = json.loads(gateway.succeed("ip --json addr show eth1"))
              dynamic_ip4s = [
                addr["local"]
                for addr in result[0]["addr_info"]
                if addr["family"] == "inet" and "dynamic" in addr
              ]

              assert len(dynamic_ip4s) >= 1, "Gateway has no dynamic IP address"
              gateway_wan_ip = dynamic_ip4s[0]

              print(f"Gateway WAN IP: {gateway_wan_ip}")
              assert gateway_wan_ip == "${ip.g8w_wan}", "Gateway has wrong WAN IP"

            with subtest("client can communicate through the gateway"):
              gateway.succeed("curl --fail http://${ip.world}")

            with subtest("SSH is not open to the world"):
              world.fail("nc -w 1 -z ${ip.g8w_wan} 22")

            with subtest("SSH is open on the LAN"):
              client.succeed("nc -w 1 -z ${ip.g8w_lan} 22")

            with subtest("outside world cannot reach the client"):
              # Requests from the outside should fail.
              world.fail("curl --fail --connect-timeout 2 http://${ip.client}")

            with subtest("forwarded ports reach the client"):
              page = world.succeed("curl --fail --connect-timeout 2 http://${ip.g8w_wan}")
              assert page == "client", f"Unexpected response: {page}"

            with subtest("ports that are not forwarded stay closed"):
              world.fail("nc -w 1 -z ${ip.g8w_wan} 22")
          '';
      })
    ];
  };
}
