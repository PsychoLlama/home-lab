# Storage: an encrypted ZFS pool, and what is kept on it. Syncthing folders
# and restic backups each have a dataset of their own, and so does whatever
# else the host keeps there.
{
  host,
  platform,
  root,
  self,
  define,
  ...
}:

let
  storage = self;
  inherit (host) nixos;
  inherit (platform.services) vpn;
  inherit (root.stacks.storage) backups pool sync;
in

{
  main = define.component {
    provides = [
      (vpn.tag "nas")

      (nixos.module {
        deployment.tags = [ "storage" ];
      })
    ];
  };

  unit = define.group {
    includes = [
      storage.main
      pool.unit
      backups.unit
      sync.unit
    ];
  };
}
