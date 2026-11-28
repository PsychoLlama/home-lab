{
  lib,
  units,
  define,
  ...
}:

let
  inherit (units.platform) nixos test;
  inherit (units.services) discovery dns;
in

{
  unit = define.unit {
    provides = [
      (test.lib.vm "dns" {
        tree =
          test.datacenter
            {
              name = "dyn";
              domain = "example.com";
            }
            [
              (test.host { name = "machine"; } [
                # TODO: Manage service discovery in a separate and focused test.
                (discovery.unit { path = "skydns"; })

                (dns.unit {
                  interfaces = [ "eth1" ];

                  hosts =
                    pkgs:
                    pkgs.writeText "hosts" ''
                      127.1.2.3  custom-host.arpa
                    '';

                  # These are not used, but it is important to test the generation
                  # code paths to validate that at least the server does not crash.
                  forward = [
                    {
                      zone = "non.existent.domain.one";
                      method = "udp";
                      ip = "9.9.9.9";
                    }
                    {
                      zone = "non.existent.domain.two";
                      method = "resolv.conf";
                    }
                    {
                      zone = ".";
                      method = "tls";
                      ip = "1.1.1.1";
                      servername = "cloudflare-dns.com";
                    }
                  ];
                })

                # Several zones, in a hierarchy. A wildcard for services, apart
                # from the discovery zone.
                (dns.record {
                  zone = "services.test";
                  type = "CNAME";
                  name = "*";
                  value = "ingress.services.test.";
                })

                (dns.record {
                  zone = "services.test";
                  type = "A";
                  name = "ingress";
                  value = "192.168.1.1";
                })

                # The more specific zone takes precedence over its parent's wildcard.
                (dns.record {
                  zone = "host.services.test";
                  type = "TXT";
                  name = "custom-record";
                  value = "magic-string-record";
                })

                (nixos.module (
                  { config, pkgs, ... }:
                  {
                    environment.systemPackages = [
                      config.services.etcd.package
                      pkgs.dig
                      pkgs.doggo
                    ];

                    assertions = [
                      {
                        assertion = lib.any (port: port == 53) config.networking.firewall.interfaces.eth1.allowedUDPPorts;
                        message = ''
                          DNS server did not open firewall.
                        '';
                      }
                    ];
                  }
                ))
              ])
            ];

        script =
          # python
          ''
            import json

            start_all()
            machine.wait_for_unit("coredns.service")
            machine.wait_for_unit("etcd.service")
            machine.wait_for_unit("network-online.target")

            with subtest("NSID is advertised in responses"):
              nsid_line = machine.succeed("dig +nsid @localhost localhost | grep NSID")
              print(nsid_line)
              assert "machine" in nsid_line, "NSID not in response"

            with subtest("resolves custom records"):
              result = machine.succeed("doggo @localhost TXT custom-record.host.services.test")
              print(result)
              assert "magic-string-record" in result, "Custom record not in response"

            with subtest("uses local server as system DNS resolver"):
              # Not specifying the server address - pull from `/etc/resolv.conf`.
              result = machine.succeed("doggo TXT custom-record.host.services.test")
              print(result)
              assert "magic-string-record" in result, "Local server was not used"

            with subtest("serves records from the host file"):
              result = machine.succeed("doggo custom-host.arpa")
              print(result)
              assert "127.1.2.3" in result, "Record from host file was not found"

            with subtest("resolves dynamic hosts from etcd"):
              payload = json.dumps({ "host": "10.20.30.40", "ttl": 3600, "type": "A" })
              machine.succeed(f"etcdctl put /skydns/com/example/dyn/host/test '{payload}'")

              resolved = machine.succeed("doggo @localhost A test.host.dyn.example.com")
              print(resolved)
              assert "10.20.30.40" in resolved, "Dynamic record not in response"

            with subtest("wildcard zone resolves subdomains"):
              # The wildcard *.services.test should return a CNAME to ingress.services.test
              result = machine.succeed("doggo @localhost CNAME foo.services.test")
              print(result)
              assert "ingress.services.test." in result, "Wildcard CNAME not in response"

            with subtest("wildcard CNAME chain resolves to A record"):
              # Following the CNAME to ingress.services.test should resolve to an A record
              result = machine.succeed("doggo @localhost A foo.services.test")
              print(result)
              assert "192.168.1.1" in result, "Wildcard CNAME chain did not resolve to A record"

            with subtest("specific zone takes precedence over wildcard"):
              # host.services.test is more specific than services.test, so its records
              # should be served instead of the wildcard from services.test
              result = machine.succeed("doggo @localhost TXT custom-record.host.services.test")
              print(result)
              assert "magic-string-record" in result, "Specific zone did not take precedence"

            with subtest("answers nobody outside its networks"):
              # Asked at its own address, the query comes from that
              # address, which is in no network the server knows.
              address = json.loads(machine.succeed("ip -4 --json addr show eth1"))[0]["addr_info"][0]["local"]
              machine.succeed("doggo --timeout 2s @127.0.0.1 TXT custom-record.host.services.test")
              machine.fail(f"doggo --timeout 2s @{address} TXT custom-record.host.services.test")

            # No tests for DNS forwarding. Just try not to break it :)
          '';
      })
    ];
  };
}
