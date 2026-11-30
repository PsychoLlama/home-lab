# Storage: a ZFS pool holding Syncthing folders and restic backups.
{
  platform,
  self,
  define,
  ...
}:

let
  file-server = self;
  inherit (platform)
    datacenter
    host
    ingress
    metrics
    nixos
    ;
  inherit (platform.services) restic-server vpn zfs;

in

{
  main = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (vpn.tag "nas")

        (ingress.private {
          name = "syncthing.${zone.domain}";
          backend = {
            host = name;
            port = 8384;
          };
        })

        (ingress.private {
          name = "restic.${zone.domain}";
          backend = {
            host = name;
            inherit (restic-server.values) port;
          };
        })

        (metrics.scrape {
          job = "syncthing";
          host = name;
          port = 8384;
        })

        (nixos.module (
          {
            config,
            lib,
            pkgs,
            ...
          }:

          {
            deployment.tags = [ "file-server" ];
            systemd.services.syncthing = {
              requires = [ zfs.values.decryption-target ];
              after = [ zfs.values.decryption-target ];

              # Don't start automatically. Wait for pool decryption.
              wantedBy = lib.mkForce [ zfs.values.decryption-target ];
            };

            # Applies the settings below, and requires Syncthing. Wanted at
            # boot, it would start Syncthing before the pool is there.
            systemd.services.syncthing-init = {
              wantedBy = lib.mkForce [ zfs.values.decryption-target ];

              # A target orders itself after what it wants, unless that is
              # already ordered after it. Unsaid, this is a cycle through
              # Syncthing, and systemd breaks it by not running this.
              after = [ zfs.values.decryption-target ];
            };

            systemd.services.restic-rest-server = {
              requires = [ zfs.values.decryption-target ];
              after = [ zfs.values.decryption-target ];

              # Don't start automatically. Wait for pool decryption.
              wantedBy = lib.mkForce [ zfs.values.decryption-target ];
            };

            services = {
              syncthing = {
                enable = true;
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
                      addresses = [ "tcp://pixel-7" ];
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
                  pools = [ "pool0" ];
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

  unit = define.group {
    includes = [
      # The pool itself is created by hand: see the README. For the record,
      # `pool0` is a raidz1 of nvme0n1, nvme1n1 and nvme2n1, created with
      # xattr=on, acltype=posix, atime=off, keylocation=prompt,
      # compression=on and mountpoint=none. The `restic` and `syncthing`
      # datasets set `com.sun:auto-snapshot=true`.
      (zfs.unit {
        mounts = {
          "/mnt/pool0" = "pool0";
          "/mnt/pool0/restic" = "pool0/restic";
          "/mnt/pool0/syncthing" = "pool0/syncthing";
        };
      })

      (restic-server.unit {
        data-dir = "/mnt/pool0/restic";

        htpasswd = ./restic-htpasswd.age;
      })
      file-server.main
    ];
  };
}
