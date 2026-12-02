{
  lib,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services)
    dhcp
    dns
    gateway
    host-metrics
    ;

  # Answered by the gateway's DNS server.
  zone = "lab.test";

  wan-vlan-id = 1;
  lan-vlan-id = 2;
  far-vlan-id = 3;
  apart-vlan-id = 4;

  # The world plays the ISP. It has one address to lease and one prefix to
  # delegate, so the test knows what the gateway will be given. The prefix
  # is a /60, shorter than the /56 the gateway asks for.
  ip6 = {
    world = "2001:db8::1";
    g8w_wan = "2001:db8::10";
    delegated = "2001:db8:100::";
    lan = "2001:db8:100:3:";
    apart = "2001:db8:100:4:";

    # In the delegated prefix, and in no network.
    unassigned = "2001:db8:100:9::1";
  };

  # The test driver gives every interface a fixed IPv6 address. Left in
  # place, they are preferred over the ones under test.
  without-ipv6.ipv6.addresses = lib.mkForce [ ];

  # How IPv6 knows the client, whatever address it picks.
  client-mac = "02:00:00:00:00:10";
  ip = {
    client = "10.60.5.10";
    world = "192.168.65.0";
    g8w_wan = "192.168.65.10";
    g8w_lan = "10.60.5.0";
    g8w_far = "10.60.6.0";
    g8w_apart = "10.60.7.0";
    stranger = "10.60.6.10";
    stranger_apart = "10.60.7.10";
  };
in

{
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

            ipv6.subnet-id = 3;
          };

          # A /60 holds subnets 0 to 15. This one does without.
          far = {
            cidr = "${ip.g8w_far}/24";
            ipv6.subnet-id = 16;
          };

          # Kept apart like `far`, and inside the prefix.
          apart = {
            cidr = "${ip.g8w_apart}/24";
            ipv6.subnet-id = 4;
          };

          # The world's own. Nothing delegates to it.
          wan = {
            cidr = "${ip.world}/24";
            ipv6.subnet-id = 0;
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
          mac = client-mac;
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

          # The ISP's side of IPv6: an address for the gateway, a prefix
          # for its networks, and a route to that prefix through it.
          (nixos.module {
            networking.firewall.allowedUDPPorts = [ 547 ];

            # A router, or it would not be advertised as the way out.
            boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = 1;

            networking.interfaces.eth1.ipv6 = {
              addresses = lib.mkForce [
                {
                  address = ip6.world;
                  prefixLength = 64;
                }
              ];

              routes = [
                {
                  address = ip6.delegated;
                  prefixLength = 60;
                  via = ip6.g8w_wan;
                }
              ];
            };

            # Tells the gateway to ask DHCPv6 for its address.
            services.radvd = {
              enable = true;
              config = ''
                interface eth1 {
                  AdvSendAdvert on;
                  AdvManagedFlag on;
                  prefix 2001:db8::/64 { AdvAutonomous off; };
                };
              '';
            };

            services.kea.dhcp6 = {
              enable = true;
              settings = {
                interfaces-config.interfaces = [ "eth1" ];

                lease-database = {
                  type = "memfile";
                  persist = false;
                };

                subnet6 = [
                  {
                    id = 1;
                    subnet = "2001:db8::/64";
                    interface = "eth1";
                    pools = [ { pool = "${ip6.g8w_wan} - ${ip6.g8w_wan}"; } ];

                    pd-pools = [
                      {
                        prefix = ip6.delegated;
                        prefix-len = 60;
                        delegated-len = 60;
                      }
                    ];
                  }
                ];
              };
            };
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
              interfaces.far = "eth3";
              interfaces.apart = "eth4";
              advertise-dns = true;

              # One way only: `far` is reached, and reaches nothing.
              reach.lan = [ "far" ];
              ssh = [ "lan" ];
            })

            (dhcp.unit { interfaces.lan = "eth2"; })
            (dns.unit { interfaces = [ "eth2" ]; })

            # Nothing here delegates names to the server.
            (rhizome.discard dns.authority)

            # Serves the gateway's metrics. Nothing scrapes them, or
            # alerts on them.
            host-metrics.unit
            (rhizome.discard metrics.scrape)
            (rhizome.discard metrics.alert)

            (dns.record {
              inherit zone;
              type = "A";
              name = "world";
              value = ip.world;
            })

            (dns.record {
              inherit zone;
              type = "AAAA";
              name = "world";
              value = ip6.world;
            })

            (nixos.module {
              networking.interfaces = lib.genAttrs [ "eth1" "eth2" "eth3" "eth4" ] (_: without-ipv6);

              services.openssh.enable = true;
              virtualisation.vlans = [
                wan-vlan-id
                lan-vlan-id
                far-vlan-id
                apart-vlan-id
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

            # Open on the client, so only the gateway keeps the world out.
            services.openssh.enable = true;

            # Address, route and DNS server all come from the gateway.
            networking = {
              useDHCP = false;

              interfaces.eth1 = without-ipv6 // {
                useDHCP = true;
                macAddress = client-mac;
              };
            };

            # The test driver's own network advertises a route too.
            boot.kernel.sysctl."net.ipv6.conf.eth0.accept_ra" = 0;
          })
        ])

        # `stranger` is on the networks the gateway keeps apart: one
        # without IPv6, and one with.
        (test.host { name = "stranger"; } [
          (nixos.module {
            virtualisation.vlans = [
              far-vlan-id
              apart-vlan-id
            ];

            # Open here, so only the gateway decides who gets in.
            services.openssh.enable = true;

            networking = {
              useDHCP = false;
              defaultGateway = ip.g8w_far;

              interfaces.eth1 = without-ipv6 // {
                ipv4.addresses = lib.mkForce [
                  {
                    address = ip.stranger;
                    prefixLength = 24;
                  }
                ];
              };

              # Its IPv6 address comes from what the gateway advertises.
              interfaces.eth2 = without-ipv6 // {
                ipv4.addresses = lib.mkForce [
                  {
                    address = ip.stranger_apart;
                    prefixLength = 24;
                  }
                ];
              };
            };

            boot.kernel.sysctl = {
              # The test driver's own network advertises a route too.
              "net.ipv6.conf.eth0.accept_ra" = 0;

              # So does the gateway on `far`, which has no prefix to go
              # with it. Taken, half of what leaves would go that way
              # under an address from the other network, and be dropped
              # as spoofed.
              "net.ipv6.conf.eth1.accept_ra" = 0;
            };
          })
        ])
      ];

  script =
    # python
    ''
      import json

      def advertised_dns():
        """The DNS server the gateway advertised to the client over IPv6."""
        return client.succeed("awk '/^nameserver fe80::/ { print $2; exit }' /etc/resolv.conf").strip()

      world.start()
      world.wait_for_unit("network.target")
      world.wait_for_unit("httpd.service")
      world.wait_for_unit("kea-dhcp4-server.service")

      gateway.start()
      gateway.wait_for_unit("sshd.service")
      gateway.wait_until_succeeds("ip addr show eth1 | grep -q '${ip.g8w_wan}/'")

      stranger.start()
      stranger.wait_for_unit("sshd.service")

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

      with subtest("SSH is open only on the networks named"):
        stranger.fail("nc -w 1 -z ${ip.g8w_far} 22")
        stranger.fail("nc -w 1 -z ${ip.g8w_lan} 22")

      with subtest("a network reaches the ones it was given"):
        client.succeed("nc -w 1 -z ${ip.stranger} 22")

      with subtest("a network given nothing reaches only the world"):
        stranger.succeed("ping -c 1 ${ip.g8w_far}")
        stranger.fail("nc -w 1 -z ${ip.client} 22")
        stranger.succeed("curl --fail http://${ip.world}")

      with subtest("outside world cannot reach the client"):
        # Requests from the outside should fail.
        world.fail("curl --fail --connect-timeout 2 http://${ip.client}")

      with subtest("forwarded ports reach the client"):
        page = world.succeed("curl --fail --connect-timeout 2 http://${ip.g8w_wan}")
        assert page == "client", f"Unexpected response: {page}"

      with subtest("ports that are not forwarded stay closed"):
        world.fail("nc -w 1 -z ${ip.g8w_wan} 22")

      with subtest("networks get their part of the delegated prefix"):
        gateway.wait_until_succeeds("ip -6 addr show eth2 | grep -q '${ip6.lan}:1/64'")
        gateway.succeed("ip -6 route show default | grep -q eth1")

      with subtest("the length of the delegated prefix is served as a metric"):
        gateway.succeed("systemctl start delegated-prefix-metric.service")
        gateway.succeed(
          "curl --fail --silent localhost:${toString host-metrics.vars.port}/metrics"
          " | grep --count --line-regexp 'gateway_delegated_prefix_length 60'"
        )

      with subtest("networks beyond the delegated prefix do without"):
        gateway.fail("ip -6 addr show eth3 scope global | grep -q inet6")

      with subtest("unused parts of the prefix are not sent back to the world"):
        gateway.succeed("ip -6 route show type unreachable | grep -q '${ip6.delegated}/60'")

      with subtest("nor are they when the route protecting them is lost"):
        gateway.succeed("ip -6 route flush type unreachable")
        world.fail("ping -c 1 -W 1 ${ip6.unassigned}")
        gateway.succeed("nft list chain inet nixos-fw forward-early | grep 'back the way' | grep -q 'packets [1-9]'")

      with subtest("client is configured for IPv6 by the gateway"):
        client.wait_until_succeeds("ip -6 addr show eth1 scope global | grep -q '${ip6.lan}'")
        client.wait_until_succeeds("grep -q 'nameserver fe80::' /etc/resolv.conf")
        client.succeed(f"host world.${zone} {advertised_dns()}")

      with subtest("client can communicate through the gateway over IPv6"):
        client.wait_until_succeeds("curl --fail -6 http://world.${zone}")

      # The address the client just used, which is the one the world
      # would know to answer.
      route = json.loads(client.succeed("ip -6 --json route get ${ip6.world}"))
      client_ip6 = route[0]["prefsrc"]
      assert client_ip6.startswith("${ip6.lan}"), f"Client used the wrong address: {client_ip6}"

      with subtest("outside world cannot reach the client over IPv6"):
        client.succeed("nc -w 1 -z ::1 22")
        world.succeed(f"ping -c 1 {client_ip6}")
        world.fail(f"nc -w 1 -z {client_ip6} 22")

      with subtest("forwarded ports reach the client over IPv6"):
        page = world.succeed(f"curl --fail --connect-timeout 2 'http://[{client_ip6}]'")
        assert page == "client", f"Unexpected response: {page}"

      with subtest("forwarded ports reach the client from a network kept apart"):
        stranger.wait_until_succeeds("ip -6 addr show eth2 scope global -tentative | grep -q '${ip6.apart}'")
        page = stranger.succeed(f"curl --fail --connect-timeout 2 'http://[{client_ip6}]'")
        assert page == "client", f"Unexpected response: {page}"

      with subtest("and nothing else of the client does"):
        stranger.fail(f"nc -w 1 -z {client_ip6} 22")

      with subtest("SSH is not open to the world over IPv6"):
        world.fail("nc -w 1 -z ${ip6.g8w_wan} 22")
        world.fail("nc -w 1 -z ${ip6.lan}:1 22")

      with subtest("the gateway serves its networks without the world"):
        world.shutdown()
        gateway.shutdown()
        gateway.start()

        # DNS and DHCP are bound to the LAN address. Neither may wait
        # for a lease the WAN will never get.
        gateway.wait_for_unit("kea-dhcp4-server.service")
        gateway.wait_for_unit("coredns.service")
        gateway.wait_until_succeeds("ss -Hlun | grep -q '${ip.g8w_lan}:67 '", timeout=60)

        # The link-local address is not usable the moment the link
        # comes up. DNS has to answer on it all the same.
        client.wait_until_succeeds("host world.${zone} ${ip.g8w_lan}")
        client.wait_until_succeeds(f"host world.${zone} {advertised_dns()}")
    '';
}
