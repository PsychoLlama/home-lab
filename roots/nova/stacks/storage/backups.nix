# Where other machines send their restic backups. See `BACKUPS.md`.
{
  platform,
  root,
  self,
  define,
  ...
}:

let
  backups = self;
  inherit (platform)
    datacenter
    host
    ingress
    nixos
    ;
  inherit (platform.services) restic-server zfs;
  inherit (root.stacks.storage) pool;
  inherit (pool.vars) datasets;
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
        (ingress.private {
          name = "restic.${zone.domain}";
          backend = {
            host = name;
            inherit (restic-server.vars) port;
          };
        })

        # The socket too, or it would listen from boot.
        (nixos.module (
          zfs.lib.bind datasets.restic {
            services = [ "restic-rest-server" ];
            sockets = [ "restic-rest-server" ];
          }
        ))
      ];
  };

  unit = define.group {
    includes = [
      (restic-server.unit {
        data-dir = datasets.restic;
        htpasswd = ./restic-htpasswd.age;
      })

      backups.main
    ];
  };
}
