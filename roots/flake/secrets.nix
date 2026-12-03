# Who decrypts each secret, by file: the admin key, and the machines that
# use it. Read by `agenix-rules.nix` at the repo root.
{
  lib,
  flake,
  platform,
  nova,
  root,
  define,
  ...
}:

let
  inherit (nova.hosts.vars) keys;
in

{
  unit = define.component {
    uses = { inherit (platform.secrets) recipients; };

    provides =
      { recipients }:
      [
        (flake.export.outputs {
          secrets = lib.mapAttrs (
            # A file may be read by several units of one machine.
            _: entries: lib.unique ([ keys.admin ] ++ lib.concatMap (entry: entry.keys) entries)
          ) (lib.groupBy (entry: root.lib.from-repo entry.file) recipients);
        })
      ];
  };
}
