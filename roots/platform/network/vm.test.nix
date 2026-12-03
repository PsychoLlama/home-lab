{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) network test;
  inherit (host) nixos;
  inherit (root.services) dns;

  gateway = "10.0.6.1";
in

{
  tree =
    test.datacenter
      {
        networks.test = {
          cidr = "${gateway}/24";
          static = 20;
          ipv6.subnet-id = 0;
        };
      }
      [
        # Nothing here hands out the claims, or serves the names.
        (rhizome.discard network.claim)
        (rhizome.discard dns.record)

        (dns.nameserver gateway)

        (test.host
          {
            name = "router";
            address = gateway;
          }
          [
            (nixos.module {
              virtualisation.vlans = [ 1 ];

              networking = {
                useDHCP = false;

                interfaces.eth1.ipv4.addresses = [
                  {
                    address = gateway;
                    prefixLength = 24;
                  }
                ];
              };
            })
          ]
        )

        (test.host
          {
            name = "machine";
            address = null;
            network = "test";
            interface = "eth1";
          }
          [
            (network.static-ip 7)

            (nixos.module {
              # Left to it, the test driver gives the interface an address
              # of its own.
              virtualisation.interfaces.eth1 = {
                vlan = 1;
                assignIP = false;
              };
            })
          ]
        )
      ];

  script =
    # python
    ''
      import json

      start_all()
      machine.wait_for_unit("network.target")

      with subtest("the machine has the address it claimed, and no other"):
        addresses = json.loads(machine.succeed("ip -4 --json addr show eth1"))[0]["addr_info"]
        found = {f"{address['local']}/{address['prefixlen']}" for address in addresses}
        assert found == {"10.0.6.7/24"}, f"unexpected addresses: {found}"

      with subtest("nothing asks DHCP for one"):
        machine.fail("systemctl is-active dhcpcd.service")

      with subtest("the way out is the network's gateway"):
        routes = json.loads(machine.succeed("ip --json route show default dev eth1"))
        assert [route["gateway"] for route in routes] == ["${gateway}"], f"unexpected routes: {routes}"
        machine.wait_until_succeeds("ping -c 1 ${gateway}")

      with subtest("names are asked of the datacenter's server"):
        machine.succeed("grep -q 'nameserver ${gateway}' /etc/resolv.conf")

      with subtest("the gateway's advertisements are heard, forwarding or not"):
        assert machine.succeed("sysctl -n net.ipv6.conf.eth1.accept_ra").strip() == "2"
    '';
}
