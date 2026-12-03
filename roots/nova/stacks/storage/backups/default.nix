# Where other machines send their backups. See the README.
{
  host,
  platform,
  root,
  self,
  define,
  ...
}:

let
  backups = self;
  inherit (platform) datacenter ingress;
  inherit (host) nixos;
  inherit (platform.services) backup volumes;
  inherit (root.stacks.storage) pool;
  inherit (pool.vars) datasets;
in

{
  main = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (backup.url "https://restic.${zone.domain}")

        (ingress.private {
          name = "restic.${zone.domain}";
          backend = {
            host = name;
            inherit (backup.vars) port;
          };
        })

        # The socket too, or it would listen from boot.
        (nixos.module (volumes.lib.bind datasets.restic backup.vars.systemd))
      ];
  };

  unit = define.group {
    includes = [
      (backup.unit {
        data-dir = datasets.restic;
        htpasswd = ./restic-htpasswd.age;
      })

      backups.main
    ];
  };
}
