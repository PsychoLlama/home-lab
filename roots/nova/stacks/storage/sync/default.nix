# Syncthing: folders kept in step with my other devices.
{
  host,
  platform,
  root,
  self,
  define,
  ...
}:

let
  sync = self;
  inherit (platform)
    datacenter
    firewall
    ingress
    metrics
    secrets
    ;
  inherit (host) nixos;
  inherit (platform.services) logs volumes;
  inherit (root.stacks.storage) pool;
  inherit (sync.vars) password port;
  inherit (pool.vars) datasets;
in

{
  # Where the web UI listens. It serves its metrics there too.
  vars.port = 8384;

  # The name the web UI's password is decrypted under.
  vars.password = "syncthing-gui-password";

  main = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (ingress.private {
          name = "syncthing.${zone.domain}";
          backend = {
            host = name;
            inherit port;
          };
        })

        # A date, a time, and how severe, in three letters.
        (logs.parse {
          unit = "syncthing.service";
          format = "regex";
          pattern = "^\\S+ \\S+ (?P<level>[A-Z]{3}) ";
          fields.level = "level";
        })

        (metrics.scrape {
          job = "syncthing";
          host = name;
          inherit port;
        })

        (firewall.tcp { port = 22000; }) # Sync

        (firewall.udp { port = 22000; }) # QUIC

        # `syncthing-init` applies the settings and requires Syncthing.
        (nixos.module (
          volumes.lib.bind datasets.syncthing {
            services = [
              "syncthing"
              "syncthing-init"
            ];
          }
        ))

        (nixos.module (
          { config, ... }:

          {
            services.syncthing = {
              enable = true;
              dataDir = datasets.syncthing;
              configDir = "${datasets.syncthing}/.config";
              guiAddress = "0.0.0.0:${toString port}";
              guiPasswordFile = config.age.secrets.${password}.path;

              settings = {
                options = {
                  urAccepted = 3;

                  # Peers are pinned to tailnet names. Nothing is announced,
                  # and nothing outside carries a connection.
                  globalAnnounceEnabled = false;
                  localAnnounceEnabled = false;
                  relaysEnabled = false;
                  natEnabled = false;
                };

                gui = {
                  theme = "dark";
                  user = "admin";

                  # The collector scrapes without signing in.
                  metricsWithoutAuth = true;
                };

                folders."${datasets.syncthing}/attic" = {
                  id = "attic";
                  label = "Attic";
                  devices = [
                    "laptop"
                    "phone"
                  ];
                };

                devices = {
                  laptop = {
                    addresses = [ "tcp://ava" ];
                    id = "JPX6IWF-HZIA465-YNSYU4H-YTHKJL6-CO3KN66-EKMNT7O-7DBTGWI-V6ICAQN";
                  };

                  phone = {
                    addresses = [ "tcp://pixel-7" ];
                    id = "7B5KM6T-7NXKMY5-KM7TIQJ-WFX2OBO-OHMZOPA-HAXTV5B-5RNKXFM-OEF5AAL";
                  };
                };
              };
            };
          }
        ))
      ];
  };

  unit = define.group {
    includes = [
      # The web UI's password, in plain text. `syncthing-init` hashes it.
      (secrets.use {
        name = password;
        file = ./gui-password.age;
        owner = "syncthing";
      })

      sync.main
    ];
  };
}
