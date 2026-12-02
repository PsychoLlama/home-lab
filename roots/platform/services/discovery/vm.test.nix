{
  lib,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) test;
  inherit (host) nixos;
  inherit (root.services) dhcp discovery dns;

  server = "10.0.5.11";
  leased = "10.0.5.22";
  printer = "10.0.5.99";
in

{
  tree =
    test.datacenter
      {
        networks.test = {
          cidr = "10.0.5.3/24";
          ipv6.subnet-id = 0;
          pools = [
            {
              start = leased;
              end = leased;
            }
          ];
        };
      }
      [
        # Something that can't announce its own name.
        (discovery.host-record {
          name = "printer";
          address = printer;
        })

        (test.host
          {
            name = "server";
            address = server;
          }
          [
            (discovery.unit { })

            # What writes a name for each lease, and what answers for it.
            (dhcp.unit { interfaces.test = "eth1"; })
            (dns.unit { interfaces = [ "eth1" ]; })

            # Nothing here delegates names to the server.
            (rhizome.discard dns.authority)

            (nixos.module (
              { config, ... }:
              {
                virtualisation.vlans = [ 1 ];
                networking.useDHCP = false;
                environment.systemPackages = [ config.services.etcd.package ];

                # What Kea runs for each event, so the test can run it too:
                # a lease that ends on its own takes an hour.
                environment.etc."record-leases".source =
                  (lib.head config.services.kea.dhcp4.settings.hooks-libraries).parameters.name;

                # Use scripted networking instead of systemd-networkd to avoid
                # port 67 binding conflicts with Kea DHCP server.
                networking.interfaces.eth1.ipv4.addresses = [
                  {
                    address = server;
                    prefixLength = 24;
                  }
                ];
              }
            ))
          ]
        )

        (test.host { name = "client"; } [
          (nixos.module {
            virtualisation.vlans = [ 1 ];

            networking = {
              useNetworkd = true;
              useDHCP = false;
              interfaces.eth1.useDHCP = true;
            };

            # Not a name as it should be recorded: a full one, in mixed case.
            systemd.network.networks."40-eth1".dhcpV4Config.Hostname = "Laptop.lan";
          })
        ])
      ];

  script =
    # python
    ''
      import json

      zone = "host.test.example.com"
      prefix = "/dns/com/example/test/host"

      server.start()
      server.wait_for_unit("etcd.service")
      server.wait_for_unit("coredns.service")
      server.wait_for_unit("kea-dhcp4-server.service")

      with subtest("the server and what asked for a name are recorded"):
        for name, address in [("server", "${server}"), ("printer", "${printer}")]:
          record = json.loads(server.succeed(f"etcdctl get --print-value-only {prefix}/{name}"))
          assert record["host"] == address, f"Wrong record for {name}: {record}"

      with subtest("a lease is recorded under a single lowercase label"):
        client.start()
        client.wait_until_succeeds("ip addr show eth1 | grep -q '${leased}/24'")

        # Wait on etcd, not on a name. Asked too soon, the DNS server would
        # remember that there is no such name.
        record = server.wait_until_succeeds(f"etcdctl get --print-value-only {prefix}/laptop | grep host")
        assert json.loads(record) == {"host": "${leased}"}, f"Wrong record: {record}"

        keys = server.succeed(f"etcdctl get --prefix --keys-only {prefix}/").split()
        assert sorted(keys) == [f"{prefix}/{name}" for name in ("laptop", "printer", "server")], keys

      with subtest("recorded names resolve"):
        # The client was told where the DNS server is by its lease.
        for name, address in [("laptop", "${leased}"), ("printer", "${printer}"), ("server", "${server}")]:
          answer = client.succeed(f"resolvectl query --legend=no {name}.{zone}")
          assert address in answer, f"{name} did not resolve to {address}: {answer}"

      with subtest("a record is removed with the lease it was written for"):
        ended = {
          "DELETED_LEASES4_SIZE": "1",
          "DELETED_LEASES4_AT0_HOSTNAME": "Laptop.lan",
          "LEASES4_SIZE": "0",
        }

        def end_lease(address):
          env = " ".join(f"{key}={value}" for key, value in ended.items())
          server.succeed(f"{env} DELETED_LEASES4_AT0_ADDRESS={address} /etc/record-leases leases4_committed")

        # Another device took the name since: the record is its own.
        end_lease("10.0.5.23")
        server.succeed(f"etcdctl get --print-value-only {prefix}/laptop | grep -q '${leased}'")

        end_lease("${leased}")
        assert server.succeed(f"etcdctl get --print-value-only {prefix}/laptop") == ""
    '';
}
