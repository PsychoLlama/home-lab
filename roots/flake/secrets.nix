# Who decrypts each secret, by file: the admin key, and the machines that
# use it. Read by `secrets.nix` at the repo root.
{
  lib,
  flake,
  platform,
  nova,
  root,
  define,
  ...
}:

{
  unit = define.unit {
    uses = { inherit (platform.secrets) recipients; };

    provides =
      { recipients }:
      [
        (flake.output {
          secrets = lib.mapAttrs (
            # A file may be read by several units of one machine.
            _: entries:
            lib.unique ([ nova.hosts.values.keys.admin ] ++ lib.concatMap (entry: entry.keys) entries)
          ) (lib.groupBy (entry: root.lib.from-repo entry.file) recipients);
        })
      ];
  };
}
