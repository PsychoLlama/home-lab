# A relay for iroh: where two endpoints meet when they cannot reach each
# other directly, and how they learn the addresses to try doing so.
#
# What passes through is encrypted between the endpoints, and the relay
# reads none of it. It does see who is talking to whom, and it spends
# this machine's bandwidth on them, so only endpoints holding the token
# may connect.
#
# It terminates TLS itself, on ports of its own. Address discovery is
# QUIC under the same certificate, so the relay has to hold it, and
# nothing in front of it could.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  relay = self;
  inherit (root)
    datacenter
    firewall
    metrics
    secrets
    test
    ;
  inherit (host) nixos;
  inherit (root.pkgs) unstable;
  inherit (root.services) certificate dynamic-dns;

  inherit (relay.vars)
    port
    discovery-port
    http-port
    metrics-port
    secret
    service
    ;
in

{
  vars = {
    # HTTPS, which endpoints connect to: `https://<name>:7843`.
    port = 7843;

    # QUIC address discovery. Endpoints assume this port.
    discovery-port = 7842;

    # Plain HTTP. The relay insists on serving it, and with TLS on it
    # holds only a probe for captive portals. This machine alone gets it.
    http-port = 7844;

    metrics-port = 9096;

    # The name the token is decrypted under.
    secret = "relay-token";

    # The systemd service, and what its certificate is kept under.
    service = "iroh-relay";
  };

  # Reads the token from the secret. Apart from `main`, so a test can
  # hand over a token without one.
  token = define.component {
    provides = [
      (nixos.module (
        { config, ... }:
        {
          systemd.services.${service}.serviceConfig.EnvironmentFile = config.age.secrets.${secret}.path;
        }
      ))
    ];
  };

  main = define.component (input: {
    # The name it is reached under, inside the datacenter's domain.
    type.subdomain = t.str;

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      inherit unstable;
    };

    provides =
      {
        zone,
        name,
        unstable,
      }:
      let
        domain = "${input.subdomain}.${zone.domain}";
        files = certificate.lib.files service;

        config = (unstable.formats.toml { }).generate "iroh-relay.toml" {
          http_bind_addr = "[::1]:${toString http-port}";
          metrics_bind_addr = "[::1]:${toString metrics-port}";
          enable_quic_addr_discovery = true;

          # Whoever holds the token. It is read from the environment as
          # `IROH_RELAY_ACCESS_TOKEN`, and with none there the relay
          # refuses to start: it does not fall back to letting everyone in.
          access.shared_token = [ ];

          tls = {
            https_bind_addr = "[::]:${toString port}";
            quic_bind_addr = "[::]:${toString discovery-port}";
            cert_mode = "Manual";
            manual_cert_path = files.chain;
            manual_key_path = files.key;
          };
        };
      in
      [
        (test.vm ./vm.test.nix)

        (dynamic-dns.name domain)

        (certificate.request {
          name = service;
          inherit domain;
          restart = [ "${service}.service" ];
        })

        (firewall.tcp { inherit port; })
        (firewall.udp { port = discovery-port; })

        (metrics.scrape {
          job = "iroh-relay";
          host = name;
          port = metrics-port;
        })

        (nixos.module {
          systemd.services.${service} = {
            description = "iroh relay";
            wantedBy = [ "multi-user.target" ];
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];

            serviceConfig = {
              ExecStart = "${lib.getExe unstable.iroh-relay} --config-path ${config}";

              # Until the first certificate arrives there is nothing to
              # serve with. It keeps trying.
              Restart = "always";
              RestartSec = 5;

              # It parses whatever the internet sends it, and needs
              # nothing of this machine but the network and its
              # certificate.
              DynamicUser = true;
              SupplementaryGroups = [ certificate.vars.group ];
              CapabilityBoundingSet = "";
              LockPersonality = true;
              MemoryDenyWriteExecute = true;
              NoNewPrivileges = true;
              PrivateDevices = true;
              PrivateTmp = true;
              ProcSubset = "pid";
              ProtectClock = true;
              ProtectControlGroups = true;
              ProtectHome = true;
              ProtectHostname = true;
              ProtectKernelLogs = true;
              ProtectKernelModules = true;
              ProtectKernelTunables = true;
              ProtectProc = "invisible";
              ProtectSystem = "strict";
              RestrictNamespaces = true;
              RestrictRealtime = true;
              RestrictSUIDSGID = true;
              SystemCallArchitectures = "native";

              RestrictAddressFamilies = [
                "AF_INET"
                "AF_INET6"
              ];

              SystemCallFilter = [
                "@system-service"
                "~@privileged"
              ];
            };
          };
        })
      ];
  });

  unit = define.group (input: {
    type = {
      # The name it is reached under, inside the datacenter's domain.
      subdomain = t.str;

      # The token endpoints must present, as `IROH_RELAY_ACCESS_TOKEN=…`:
      # the encrypted file.
      token = t.path;

      # What the certificate is issued with: see `certificate.unit`.
      credentials = t.path;
    };

    includes = [
      (relay.main { inherit (input) subdomain; })
      relay.token

      (secrets.use {
        name = secret;
        file = input.token;
      })

      (certificate.unit { inherit (input) credentials; })
    ];
  });
}
