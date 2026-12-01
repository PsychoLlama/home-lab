# Syncthing: folders kept in step with my other devices.
{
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
    host
    ingress
    metrics
    nixos
    ;
  inherit (platform.services) volumes;
  inherit (root.stacks.storage) pool;
  inherit (sync.vars) port;
  inherit (pool.vars) datasets;
in

{
  # Where the web UI listens. It serves its metrics there too.
  vars.port = 8384;

  unit = define.unit {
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

        (metrics.scrape {
          job = "syncthing";
          host = name;
          inherit port;
        })

        # `syncthing-init` applies the settings and requires Syncthing.
        (nixos.module (
          volumes.lib.bind datasets.syncthing {
            services = [
              "syncthing"
              "syncthing-init"
            ];
          }
        ))

        (nixos.module {
          services.syncthing = {
            enable = true;
            dataDir = datasets.syncthing;
            configDir = "${datasets.syncthing}/.config";
            guiAddress = "0.0.0.0:${toString port}";

            settings = {
              options.urAccepted = 3;
              gui.theme = "dark";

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

          networking.firewall = {
            allowedTCPPorts = [ 22000 ]; # TCP Sync
            allowedUDPPorts = [
              22000
              21027
            ]; # QUIC + LAN Discovery
          };
        })
      ];
  };
}
