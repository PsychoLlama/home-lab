{ units, define, ... }:

let
  inherit (units.platform) nixos test;
  inherit (units.services) dhcp dns gateway;

  # Answered by the gateway's DNS server.
  zone = "lab.test";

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
                lan = {
                  cidr = "${ip.g8w_lan}/24";
                  pools = [
                    {
                      start = ip.client;
                      end = ip.client;
                    }
                  ];
                };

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
              #
              # It serves DHCP and DNS too, as a router does. Both bind to the
              # addresses the gateway assigns, and have to find them at boot.
              (test.host
                {
                  name = "gateway";
                  address = ip.g8w_lan;
                }
                [
                  (gateway.unit {
                    wan = "eth1";
                    interfaces.lan = "eth2";
                  })

                  (dhcp.unit { interfaces.lan = "eth2"; })
                  (dns.unit { interfaces = [ "eth2" ]; })

                  (dns.record {
                    inherit zone;
                    type = "A";
                    name = "world";
                    value = ip.world;
                  })

                  (nixos.module {
                    services.openssh.enable = true;
                    virtualisation.vlans = [
                      wan-vlan-id
                      lan-vlan-id
                    ];
                  })
                ]
              )

              # `client` exists on the inner network segment.
              (test.host { name = "client"; } [
                (nixos.module {
                  virtualisation.vlans = [ lan-vlan-id ];
                  services.httpd.enable = true;
                  services.httpd.virtualHosts.localhost.documentRoot = "/etc/www";
                  environment.etc."www/index.html".text = "client";
                  networking.firewall.allowedTCPPorts = [ 80 ];

                  # Address, route and DNS server all come from the gateway.
                  networking = {
                    useDHCP = false;
                    interfaces.eth1.useDHCP = true;
                  };
                })
              ])
            ];

        script =
          # python
          ''
            import json

            world.start()
            world.wait_for_unit("network.target")
            world.wait_for_unit("httpd.service")
            world.wait_for_unit("kea-dhcp4-server.service")

            gateway.start()
            gateway.wait_for_unit("sshd.service")
            gateway.wait_until_succeeds("ip addr show eth1 | grep -q '${ip.g8w_wan}/'")

            client.start()
            client.wait_for_unit("httpd.service")
            client.wait_until_succeeds("ip addr show eth1 | grep -q '${ip.client}/'")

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

              assert dynamic_ip4s == ["${ip.g8w_wan}"], f"Gateway has wrong WAN IP: {dynamic_ip4s}"

            with subtest("client can communicate through the gateway"):
              client.succeed("curl --fail http://${ip.world}")

            with subtest("client resolves names through the gateway"):
              client.succeed("curl --fail http://world.${zone}")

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

            with subtest("the gateway serves its networks without the world"):
              world.shutdown()
              gateway.shutdown()
              gateway.start()

              # DNS and DHCP are bound to the LAN address. Neither may wait
              # for a lease the WAN will never get.
              gateway.wait_for_unit("kea-dhcp4-server.service")
              gateway.wait_for_unit("coredns.service")
              gateway.succeed("ss -Hlun | grep -q '${ip.g8w_lan}:53 '")
              gateway.succeed("ss -Hlun | grep -q '${ip.g8w_lan}:67 '")

              client.succeed("host world.${zone} ${ip.g8w_lan}")
          '';
      })
    ];
  };
}
