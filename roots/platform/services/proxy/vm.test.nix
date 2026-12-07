{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root)
    ingress
    metrics
    test
    ;
  inherit (host) nixos;
  inherit (root.services) proxy;

  # Where the stand-in backends listen.
  private-port = 8001;
  public-port = 8002;
in

{
  tree = test.datacenter { } [
    (rhizome.discard metrics.scrape)

    (ingress.private {
      name = "private.example.com";
      backend = {
        host = "proxy";
        port = private-port;
      };
    })

    # One name, served both ways: all of it in private, some from outside.
    (ingress.private {
      name = "both.example.com";
      backend = {
        host = "proxy";
        port = private-port;
      };
    })

    (ingress.public {
      name = "both.example.com";
      path = "/hook/.*";
      backend = {
        host = "proxy";
        port = public-port;
      };
    })

    # Served to the internet, and nothing of it kept private.
    (ingress.public {
      name = "public.example.com";
      backend = {
        host = "proxy";
        port = public-port;
      };
    })

    # Served to the internet, to a caller that knows no post-quantum
    # key exchange.
    (ingress.public {
      name = "classical.example.com";
      classical-tls = true;
      backend = {
        host = "proxy";
        port = public-port;
      };
    })

    # Kept private, for a client that knows no post-quantum key exchange.
    (ingress.private {
      name = "legacy.example.com";
      classical-tls = true;
      backend = {
        host = "proxy";
        port = private-port;
      };
    })

    (test.host { name = "proxy"; } [
      (proxy.unit { issuers = [ { module = "internal"; } ]; })
      (proxy.public { interfaces = [ "eth1" ]; })

      (nixos.module {
        # The first is the internet. The second is trusted, as a VPN is.
        virtualisation.vlans = [
          1
          2
        ];

        networking.firewall.trustedInterfaces = [ "eth2" ];

        # A backend for each way in, saying which it is.
        services.nginx = {
          enable = true;

          virtualHosts = {
            private = {
              listen = [
                {
                  addr = "0.0.0.0";
                  port = private-port;
                }
              ];
              locations."/".return = "200 private";
            };

            public = {
              listen = [
                {
                  addr = "0.0.0.0";
                  port = public-port;
                }
              ];
              locations."/".return = "200 public";
            };
          };
        };
      })
    ])

    (test.host { name = "client"; } [
      (nixos.module (
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.openssl ];
          virtualisation.vlans = [
            1
            2
          ];
        }
      ))
    ])
  ];

  script =
    # python
    ''
      start_all()
      proxy.wait_for_unit("caddy.service")
      proxy.wait_for_unit("nginx.service")
      proxy.wait_for_open_port(${toString proxy.vars.port})
      proxy.wait_for_open_port(${toString proxy.vars.public-port})

      def address(interface):
        return proxy.succeed(f"ip -4 -o addr show {interface} | awk '{{print $4}}' | cut -d/ -f1").strip()

      internet = address("eth1")
      trusted = address("eth2")

      def get(via, name, path="/", port=${toString proxy.vars.port}):
        """The status and body of a request for a name, sent to an address."""
        return client.succeed(
          f"curl --silent --insecure --path-as-is --max-time 10 --resolve {name}:{port}:{via}"
          f" --write-out ' %{{http_code}}' https://{name}:{port}{path}"
        ).strip()

      # Certificates are issued in the background.
      client.wait_until_succeeds(
        f"curl --silent --insecure --resolve private.example.com:443:{trusted} https://private.example.com/"
      )

      with subtest("certificates are for P-384 keys"):
        key = client.succeed(
          f"openssl s_client -connect {trusted}:443 -servername private.example.com </dev/null"
          " | openssl x509 -noout -text"
        )
        assert "NIST CURVE: P-384" in key, key

      with subtest("a private name is served to who is trusted"):
        assert get(trusted, "private.example.com") == "private 200"
        assert get(trusted, "both.example.com", "/anything") == "private 200"

      with subtest("the internet reaches only what was made public"):
        assert get(internet, "both.example.com", "/hook/abc") == "public 200"

      with subtest("what the internet reaches, so does who is trusted"):
        assert get(internet, "public.example.com") == "public 200"
        assert get(trusted, "public.example.com") == "public 200"

        # The machine itself, which never passes the public server.
        answer = proxy.succeed(
          f"curl --silent --insecure --max-time 10 --resolve public.example.com:443:{internet} https://public.example.com/"
        )
        assert answer == "public", answer

      with subtest("no other path of a public name is served"):
        for path in ["/", "/hook", "/other/hook/abc", "/hook/abc/../../admin", "/hook/abc/%2e%2e/%2e%2e/admin"]:
          answer = get(internet, "both.example.com", path)
          assert answer == "404", f"{path}: {answer}"

      with subtest("a private name is not served to the internet"):
        assert get(internet, "private.example.com") == "404"

      with subtest("a name nobody asked for gets no certificate"):
        client.fail(
          f"curl --silent --insecure --max-time 10 --resolve unknown.example.com:443:{internet} https://unknown.example.com/"
        )

      with subtest("only a post-quantum key exchange is agreed to"):
        def handshake(via, name, *options):
          return (
            f"curl --silent --insecure --max-time 10 --resolve {name}:443:{via}"
            f" {' '.join(options)} https://{name}/"
          )

        classical = ["--curves X25519", "--curves P-256", "--curves P-384", "--tls-max 1.2"]

        for via, name in [(internet, "public.example.com"), (trusted, "private.example.com")]:
          client.succeed(handshake(via, name, "--curves X25519MLKEM768"))

          for options in classical:
            client.fail(handshake(via, name, options))

      with subtest("a name that asked still takes classical callers"):
        client.wait_until_succeeds(handshake(internet, "classical.example.com"))

        for options in ["--curves X25519", "--curves P-256", "--tls-max 1.2"]:
          assert client.succeed(handshake(internet, "classical.example.com", options)) == "public"

        client.wait_until_succeeds(handshake(trusted, "legacy.example.com"))

        for options in ["--curves X25519", "--curves P-256", "--tls-max 1.2"]:
          assert client.succeed(handshake(trusted, "legacy.example.com", options)) == "private"

        # A public name's exception is the internet's. Nobody inside gets it.
        client.succeed(handshake(trusted, "classical.example.com", "--curves X25519MLKEM768"))
        client.fail(handshake(trusted, "classical.example.com", "--curves X25519"))

      with subtest("metrics are served without the admin API"):
        metrics = ${toString proxy.vars.metrics-port}
        assert "caddy_" in proxy.succeed(f"curl --silent --fail --max-time 10 http://localhost:{metrics}/metrics")

        status = proxy.succeed(
          f"curl --silent --max-time 10 --output /dev/null --write-out '%{{http_code}}' http://localhost:{metrics}/config/"
        )
        assert status == "404", status

        # They are scraped on the machine, and served to nobody else.
        client.fail(f"curl --silent --max-time 10 http://{trusted}:{metrics}/metrics")

        # The admin API is there, and answers nobody else.
        admin = ${toString proxy.vars.admin-port}
        proxy.succeed(f"curl --silent --fail --max-time 10 http://localhost:{admin}/config/")
        client.fail(f"curl --silent --max-time 10 http://{trusted}:{admin}/config/")

      with subtest("the public server's own port is no way around it"):
        port = ${toString proxy.vars.public-port}
        assert get(internet, "private.example.com", port=port) == "404"
        assert get(internet, "both.example.com", "/hook/abc", port=port) == "public 200"
    '';
}
