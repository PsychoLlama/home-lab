# Encrypted ZFS pools, mounted after boot. Changes the kernel and the boot
# process: reboot the machine after adding this.
#
# Use `zfs-attach` and `zfs-detach` to decrypt/encrypt pools after boot.
# Services depending on ZFS datasets should wait on `zfs.values.decryption-target`.
#
# Pools are created by hand. See the file-server README.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  zfs = self;
  inherit (lib) concatMapStringsSep;
in

{
  # The systemd target reached once datasets are decrypted and mounted.
  values.decryption-target = "zfs-decryption.target";

  unit = define.unit (input: {
    # Mount points and the dataset at each: `{ "/mnt/tank" = "tank"; }`.
    type.mounts = t.attrs-of t.str;

    provides = [
      (root.nixos.module (
        { config, pkgs, ... }:

        let
          # Example: "/mnt/tank" must be mounted before "/mnt/tank/library".
          # FS dependency order can be inferred by string length.
          topoSortedMounts = lib.pipe input.mounts [
            lib.attrsToList
            (lib.sortOn (mount: lib.stringLength mount.name))
            (map (mount: mount.name))
          ];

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

          # This is used by other units to defer start until FS mounts are ready.
          systemd.targets.zfs-decryption = {
            description = "ZFS Dataset Decryption";
            wants = [ "local-fs.target" ];
            after = [ "local-fs.target" ];

            # Requiring the target starts it, and a target has nothing to
            # wait for. Without this, a unit pulled in at boot would bring
            # it up and run on the bare directory under the mount point.
            unitConfig.AssertPathIsMountPoint = topoSortedMounts;
          };

          environment.systemPackages = [
            (pkgs.writeShellScriptBin "zfs-attach" ''
              set -euo pipefail
              zpool import -a
              zfs load-key -a
              ${concatMapStringsSep "\n" (mountpoint: "mount ${mountpoint}") topoSortedMounts}
              systemctl start ${zfs.values.decryption-target}
            '')

            (pkgs.writeShellScriptBin "zfs-detach" ''
              set -euo pipefail
              systemctl stop ${zfs.values.decryption-target}
              ${concatMapStringsSep "\n" (mountpoint: "umount ${mountpoint}") (lib.reverseList topoSortedMounts)}
              zfs unload-key -a
            '')
          ];

          fileSystems = lib.mapAttrs (mountpoint: dataset: {
            device = dataset;
            fsType = "zfs";

            # Using `noauto` to prevent systemd from trying to mount the device at
            # boot, which fails because it is encrypted. The `zfs-attach` command
            # will mount the device later.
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
