# Storage: a ZFS pool holding Syncthing folders and restic backups.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    datacenter
    host
    ingress
    nixos
    prometheus
    secrets
    ;
  inherit (units.services) vpn;

  tag = "nas";
in

rhizome.unit "file-server" (server: {
  main = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    config =
      { zone, name }:
      [
        (vpn.tag tag)

        (ingress.private {
          name = "syncthing.${zone.domain}";
          backend = "${name}:8384";
          inherit tag;
        })

        (ingress.private {
          name = "restic.${zone.domain}";
          backend = "${name}:8000";
          inherit tag;
        })

        (prometheus.target {
          job = "syncthing";
          host = name;
          port = 8384;
          inherit tag;
        })

        (nixos.module (
          {
            config,
            lib,
            pkgs,
            ...
          }:

          let
            inherit (config.lab.filesystems.zfs) decryption pools;
          in

          {
            deployment.tags = [ "file-server" ];
            lab.filesystems.zfs = {
              enable = true;
              mounts = {
                "/mnt/pool0" = "pool0";
                "/mnt/pool0/restic" = "pool0/restic";
                "/mnt/pool0/syncthing" = "pool0/syncthing";
              };

              pools.pool0 = {
                vdevs = [
                  {
                    type = "raidz1";
                    sources = [
                      "nvme0n1"
                      "nvme1n1"
                      "nvme2n1"
                    ];
                  }
                ];

                # NOTE: Some properties must be set at creation time.
                properties = {
                  xattr = "on";
                  acltype = "posix";
                  atime = "off";
                  keylocation = "prompt";
                  compression = "on";
                  mountpoint = "none";
                };

                datasets.restic.properties."com.sun:auto-snapshot" = "true";
                datasets.syncthing.properties."com.sun:auto-snapshot" = "true";
              };
            };

            systemd.services.syncthing = {
              requires = [ decryption.target ];
              after = [ decryption.target ];

              # Don't start automatically. Wait for pool decryption.
              wantedBy = lib.mkForce [ decryption.target ];
            };

            systemd.services.restic-rest-server = {
              requires = [ decryption.target ];
              after = [ decryption.target ];

              # Don't start automatically. Wait for pool decryption.
              wantedBy = lib.mkForce [ decryption.target ];
            };

            lab.services.restic-server = {
              enable = true;
              dataDir = "/mnt/pool0/restic";
            };

            services = {
              syncthing = {
                enable = true;
                package = pkgs.unstable.syncthing;
                dataDir = "/mnt/pool0/syncthing";
                configDir = "/mnt/pool0/syncthing/.config";
                guiAddress = "0.0.0.0:8384";

                settings = {
                  options.urAccepted = 3;
                  gui.theme = "dark";

                  folders."/mnt/pool0/syncthing/attic" = {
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
                      addresses = [ "tcp://google-pixel-7" ];
                      id = "7B5KM6T-7NXKMY5-KM7TIQJ-WFX2OBO-OHMZOPA-HAXTV5B-5RNKXFM-OEF5AAL";
                    };
                  };
                };
              };

              zfs = {
                autoSnapshot = {
                  enable = true;
                  flags = "-kp --utc";
                };

                autoScrub = {
                  enable = true;
                  pools = lib.attrNames pools;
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
          }
        ))
      ];
  };

  unit = [
    # Restic REST server htpasswd file for client authentication.
    # Generate entries with: htpasswd -nB workstation-hostname
    (secrets.use { file = "modules/platforms/nixos/lab/services/restic-server/restic-htpasswd.age"; })

    server.main
  ];
})
