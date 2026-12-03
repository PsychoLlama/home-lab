{
  lib,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root)
    datacenter
    metrics
    test
    ;
  inherit (host) nixos;
  inherit (root.services) dns proxy vpn;
  inherit (vpn.server.vars) relay-port;

  # The name the server is reached under.
  name = "vpn.example.com";

  # The tailnet's own domain.
  tailnet = "tailnet.example.com";

  # Where a machine finds the certificate authority the test hands it.
  authority = "/run/test-authority.crt";

  party =
    given:
    {
      node = null;
      role = null;
      kind = null;
      everyone = false;
    }
    // given;

  # A machine that can join: it finds the server by name, and trusts
  # whatever certificate authority the test hands it.
  peer = nixos.module (
    { nodes, pkgs, ... }:
    {
      services.tailscale.enable = true;
      systemd.services.tailscaled.environment.SSL_CERT_FILE = authority;
      networking.hosts.${nodes.server.networking.primaryIPAddress} = [ name ];
      networking.firewall.trustedInterfaces = [ "tailscale0" ];

      environment.systemPackages = [
        pkgs.dig
        pkgs.netcat
      ];
    }
  );

  # Something to reach, on a port.
  listen =
    port:
    nixos.module (
      { pkgs, ... }:
      {
        systemd.services."listen-${toString port}" = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server ${toString port}";
        };
      }
    );
in

{
  tree = test.datacenter { inherit tailnet; } [
    (rhizome.discard metrics.scrape)
    (rhizome.discard metrics.alert)
    (rhizome.discard dns.record)

    (dns.authority {
      host = "router";
      suffixes = [ "internal.example.com" ];
    })

    (vpn.node {
      name = "router";
      tags = [ "exit-node" ];
    })

    (vpn.node {
      name = "web";
      tags = [ "ingress" ];
    })

    (vpn.node {
      name = "nas";
      tags = [ ];
    })

    (vpn.node {
      name = "laptop";
      kind = "device";
      tags = [ ];
    })

    (vpn.server.grant {
      from = party { role = "ingress"; };
      to = party { node = "nas"; };
      ports = [ 8080 ];
    })

    (vpn.server.grant {
      from = party { node = "laptop"; };
      to = party { everyone = true; };
    })

    (vpn.server.grant {
      from = party { everyone = true; };
      to = party { node = "router"; };
      ports = [ 53 ];
    })

    (vpn.server.egress (party {
      node = "laptop";
    }))

    (test.host { name = "server"; } [
      # Where the audit leaves its metrics, without the exporter that
      # serves them.
      (nixos.module {
        systemd.tmpfiles.rules = [ "d /run/metrics 0755 root root" ];
      })

      (vpn.server.unit {
        subdomain = "vpn";

        # The router joins first, and addresses are handed out in order.
        resolver = "100.64.0.1";
      })

      # The way in is the proxy's public one, as it is from the internet.
      (proxy.unit { issuers = [ { module = "internal"; } ]; })
      (proxy.public { interfaces = [ "eth1" ]; })
    ])

    (test.host { name = "router"; } [
      peer

      (nixos.module {
        boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

        # Stands in for the lab's DNS server.
        services.dnsmasq = {
          enable = true;
          resolveLocalQueries = false;

          settings = {
            address = "/service.internal.example.com/10.9.9.9";
            no-resolv = true;
          };
        };
      })
    ])

    (test.host { name = "web"; } [
      peer
      (listen 8080)
    ])

    (test.host { name = "nas"; } [
      peer
      (listen 8080)
      (listen 9090)
    ])

    (test.host { name = "laptop"; } [ peer ])
  ];

  script =
    # python
    ''
      import json

      start_all()
      server.wait_for_unit("headscale.service")
      server.wait_for_unit("caddy.service")

      peers = {"router": router, "web": web, "nas": nas, "laptop": laptop}
      tags = {"router": "host.router", "web": "host.web", "nas": "host.nas", "laptop": "device.laptop"}

      # The proxy issues its own certificates here. Whoever joins must
      # trust who signed them.
      root = "/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt"
      server.wait_for_file(root)
      certificate = server.succeed(f"cat {root}")

      for peer in peers.values():
        peer.succeed(f"cat > ${authority} <<'END'\n{certificate}END")
        peer.succeed("systemctl restart tailscaled.service")
        peer.wait_for_unit("tailscaled.service")
        peer.wait_until_succeeds("curl --silent --fail --cacert ${authority} https://${name}/key?v=130")

      def nodes():
        return json.loads(server.succeed("headscale nodes list --output json"))

      def find(name):
        return next(node for node in nodes() if node["given_name"] == name)

      def key(tag):
        return server.succeed(
          f"headscale preauthkeys create --reusable --expiration 876000h --tags tag:{tag}"
        ).strip()

      def join(peer, key, flags=""):
        return peer.execute(f"tailscale up --login-server https://${name} --auth-key {key} --timeout 30s {flags}")[0]

      keys = {name: key(tag) for name, tag in tags.items()}

      with subtest("each joins as whoever its key says, through the proxy"):
        assert join(router, keys["router"], "--advertise-exit-node") == 0
        assert join(web, keys["web"]) == 0
        assert join(nas, keys["nas"]) == 0
        assert join(laptop, keys["laptop"]) == 0

        for name, tag in tags.items():
          assert find(name)["tags"] == [f"tag:{tag}"], find(name)

      address = {node["given_name"]: node["ip_addresses"][0] for node in nodes()}

      with subtest("addresses are handed out in the order machines join"):
        assert address["router"] == "100.64.0.1", address

      with subtest("a machine cannot name itself another"):
        join(web, keys["web"], "--advertise-tags tag:host.nas")
        assert find("web")["tags"] == ["tag:host.web"], find("web")

        join(web, keys["web"], "--advertise-tags= --hostname nas --force-reauth")
        assert find("web")["tags"] == ["tag:host.web"], find("web")
        assert find("nas")["tags"] == ["tag:host.nas"], find("nas")
        assert find("web")["ip_addresses"][0] == address["web"], find("web")

      with subtest("a grant opens one port, one way"):
        web.wait_until_succeeds(f"nc -z -w 3 {address['nas']} 8080", timeout=60)
        web.fail(f"nc -z -w 3 {address['nas']} 9090")
        nas.fail(f"nc -z -w 3 {address['web']} 8080")

      with subtest("a grant to everyone reaches everyone"):
        laptop.wait_until_succeeds(f"nc -z -w 3 {address['nas']} 9090", timeout=60)
        laptop.succeed(f"nc -z -w 3 {address['web']} 8080")

      with subtest("the way out is approved for the role, by nobody's hand"):
        assert find("router")["approved_routes"] == ["0.0.0.0/0", "::/0"], find("router")
        laptop.wait_until_succeeds("tailscale exit-node list | grep router", timeout=60)

      with subtest("the lab's names are asked of the lab"):
        answer = laptop.wait_until_succeeds("dig +short @100.100.100.100 service.internal.example.com", timeout=60)
        assert answer.strip() == "10.9.9.9", answer

        answer = laptop.succeed("dig +short @100.100.100.100 nas.${tailnet}")
        assert answer.strip() == address["nas"], answer

      with subtest("the server relays, and nobody else is asked to"):
        relays = json.loads(laptop.succeed("tailscale debug derp-map"))["Regions"]
        assert [region["RegionCode"] for region in relays.values()] == ["test"], relays
        print(laptop.succeed("tailscale debug derp test"))
        server.succeed("ss -Hlun | grep -q ':${toString relay-port} '")

      with subtest("the tailnet is as declared"):
        server.succeed("systemctl start vpn-audit.service")

        served = server.succeed("cat /run/metrics/vpn-audit.prom")
        assert 'vpn_node_online{name="nas",tag="tag:host.nas",address="' in served, served
        assert "vpn_audit_findings 0" in served, served

      with subtest("a machine that joins again is noticed"):
        nas.succeed(
          "systemctl stop tailscaled.service",
          "rm -rf /var/lib/tailscale/*",
          "systemctl start tailscaled.service",
        )
        assert join(nas, keys["nas"]) == 0

        server.fail("systemctl start vpn-audit.service")
        journal = server.succeed("journalctl --unit vpn-audit.service --no-pager")
        assert "are both tag:host.nas: one of them is stale" in journal, journal
        assert "vpn_audit_findings 1" in server.succeed("cat /run/metrics/vpn-audit.prom")

      with subtest("the internet finds only what a machine asks for"):
        for path in ["/", "/health", "/register/anything", "/auth/anything", "/api/v1/node", "/swagger", "/windows", "/verify", "/bootstrap-dns"]:
          status = laptop.succeed(
            f"curl --silent --cacert ${authority} --output /dev/null --write-out '%{{http_code}}' https://${name}{path}"
          )
          assert status == "404", f"{path}: {status}"

      with subtest("the policy is the file, and nothing else"):
        server.succeed("echo '{}' > /tmp/policy.json")
        server.fail("headscale policy set --file /tmp/policy.json")
    '';
}
