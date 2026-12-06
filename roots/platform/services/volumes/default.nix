# Encrypted volumes, mounted after boot: ZFS pools. Changes the kernel and the boot
# process: reboot the machine after adding this.
#
# Use `lab storage attach` and `lab storage detach` to decrypt/encrypt pools
# after boot.
# What runs from a dataset is bound to its mount with `volumes.lib.bind`.
#
# Pools are created by hand.
{
  lib,
  types,
  host,
  root,
  define,
  ...
}:

let
  t = types;
  inherit (host) nixos;
  inherit (root.programs.nushell) lab;
in

{
  /**
    A NixOS module binding units to the mount of a dataset. They start
    when `lab storage attach` mounts it and stop before it is unmounted. Pulled in
    any sooner, they fail: systemd tries the mount, and its key isn't
    loaded.

    # Type

    ```
    bind :: String -> { services :: [String]?; sockets :: [String]?; targets :: [String]?; } -> Module
    ```
  */
  lib.bind =
    mountpoint:
    {
      services ? [ ],
      sockets ? [ ],
      targets ? [ ],
    }:
    { utils, ... }:
    let
      mount = "${utils.escapeSystemdPath mountpoint}.mount";

      bound = {
        bindsTo = [ mount ];
        after = [ mount ];

        # And not by boot, as most are.
        wantedBy = lib.mkForce [ mount ];
      };
    in
    {
      systemd.services = lib.genAttrs services (_: bound);
      systemd.sockets = lib.genAttrs sockets (_: bound);
      systemd.targets = lib.genAttrs targets (_: bound);
    };

  unit = define.component (input: {
    # Mount points and the dataset at each: `{ "/mnt/tank" = "tank"; }`.
    type.mounts = t.attrs-of t.str;

    provides = [
      (lab.command {
        name = "storage";
        source = ./storage.nu;
      })

      (nixos.module (
        { config, ... }:

        let
          # "tank/library" is a dataset of the pool "tank".
          pools = lib.unique (
            map (dataset: lib.head (lib.splitString "/" dataset)) (lib.attrValues input.mounts)
          );

          hostId = lib.pipe config.networking.hostName [
            # Convert to a 32-bit hex string.
            (builtins.hashString "md5")

            # Split into a list of characters.
            (lib.splitString "")

            # Grab 32-bits of entropy (8 hex chars).
            (lib.take 9)

            # And back to a string.
            (lib.concatStrings)
          ];
        in

        {
          boot = {
            supportedFilesystems = [ "zfs" ];

            # Disable the prompt for encryption credentials on boot. It blocks ssh,
            # and RPi3 boot loaders aren't expressive enough to securely run an SSH
            # server in stage 1.
            zfs.requestEncryptionCredentials = false;

            # Adopt the safer default landing in 26.11. Root boots from ext4 here
            # (ZFS holds only data pools), so this has no practical effect beyond
            # silencing the deprecation warning.
            zfs.forceImportRoot = false;
          };

          # Required by `zpool`. It uses the host ID as a unique marker ensuring
          # only one host mounts the disk at once.
          networking.hostId = lib.mkDefault hostId;

          # The unit that imports a pool names every mount of it, so a
          # dataset added or removed changes the unit. Restarting it stops
          # all of them, and whatever runs from them, until someone mounts
          # them again by hand. The pool is already imported: leave it be.
          systemd.services = lib.genAttrs (map (pool: "zfs-import-${pool}") pools) (_: {
            restartIfChanged = false;
          });

          fileSystems = lib.mapAttrs (mountpoint: dataset: {
            device = dataset;
            fsType = "zfs";

            # Using `noauto` to prevent systemd from trying to mount the device at
            # boot, which fails because it is encrypted. It still gets a mount
            # unit, which `lab storage attach` starts later.
            options = [
              "zfsutil"
              "noauto"
            ];
          }) input.mounts;
        }
      ))
    ];
  });
}
