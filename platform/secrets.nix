# Secrets, and who may decrypt them. A machine that uses one says so here.
# It is decrypted there when the machine activates, and `secrets.nix`
# encrypts each file to the machines that asked for it.
{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  secrets = self;
  inherit (units) host nixos;

  optional = type: t.default (t.either type t.null) null;
in

{
  # Reaches the root: `secrets.nix` reads it from outside the lab.
  recipients = define.collection {
    type = {
      # The encrypted file.
      file = t.path;
      keys = host.keys.type;
    };
  };

  # This machine decrypts the file. Whoever reads it finds it at
  # `config.age.secrets.<name>.path`.
  use = define.unit (input: {
    type = {
      name = t.str;

      # The encrypted file.
      file = t.path;

      # Who may read it once decrypted. Root, unless given.
      owner = optional t.str;
      group = optional t.str;
    };

    uses = { inherit (host) keys; };

    provides =
      { keys }:
      [
        (secrets.recipients {
          inherit (input) file;
          inherit keys;
        })

        (nixos.module {
          age.secrets.${input.name} = lib.filterAttrs (_: value: value != null) {
            inherit (input) file owner group;
          };
        })
      ];
  });
}
