{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) certificate dynamic-dns relay;
  inherit (relay.vars)
    port
    discovery-port
    http-port
    metrics-port
    service
    ;

  files = certificate.lib.files service;
in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      (relay.main { subdomain = "relay"; })

      # Nothing here issues certificates, publishes names or scrapes.
      (rhizome.discard certificate.request)
      (rhizome.discard dynamic-dns.name)
      (rhizome.discard metrics.scrape)

      (nixos.module (
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.openssl ];
          users.groups.${certificate.vars.group} = { };

          # The token, without a secret to read it from. Left out until
          # the test asks for it.
          systemd.services.${service} = {
            wantedBy = pkgs.lib.mkForce [ ];
            serviceConfig.EnvironmentFile = "-/run/relay-token";
          };
        }
      ))
    ])
  ];

  script =
    # python
    ''
      server.start()
      server.wait_for_unit("multi-user.target")

      # What an issuer would have left: a certificate the relay's group reads.
      server.succeed(
        "install -d -m 750 -g ${certificate.vars.group} $(dirname ${files.key})",
        "openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1"
        " -subj /CN=relay.example.com -keyout ${files.key} -out ${files.chain}",
        "chgrp ${certificate.vars.group} ${files.key} ${files.chain}",
        "chmod 640 ${files.key} ${files.chain}",
      )

      with subtest("refuses to start without a token"):
        server.systemctl("start ${service}.service")
        server.wait_until_succeeds("journalctl -u ${service}.service | grep -q 'shared_token must not be empty'")
        server.fail("ss -Hltn | grep -q ':${toString port} '")

      with subtest("serves over TLS once it has one"):
        server.succeed("echo IROH_RELAY_ACCESS_TOKEN=secret > /run/relay-token")
        server.systemctl("restart ${service}.service")
        server.wait_for_open_port(${toString port})
        server.succeed("curl --fail --insecure https://localhost:${toString port}/ping")

      with subtest("offers address discovery"):
        server.succeed("ss -Hlun | grep -q ':${toString discovery-port} '")

      with subtest("keeps plain HTTP to itself"):
        server.succeed("ss -Hltn | grep ':${toString http-port} ' | grep -q '\\[::1\\]'")

      with subtest("serves metrics"):
        server.succeed("curl --fail http://localhost:${toString metrics-port}/metrics")
    '';
}
