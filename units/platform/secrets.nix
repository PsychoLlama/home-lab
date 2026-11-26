# Who may decrypt what. A machine that uses a secret says so here, and
# `secrets.nix` encrypts each file to the machines that asked for it.
{ rhizome, units, ... }:

let
  t = rhizome.types;
in

rhizome.unit "secrets" (secrets: {
  # Reaches the root: `secrets.nix` reads it from outside the lab.
  recipients = rhizome.channel {
    merge = rhizome.merge.list;
    optional = true;

    type = {
      # Path of the encrypted file, from the repository root.
      file = t.str;
      keys = units.platform.host.keys.type;
    };
  };

  # This machine decrypts the file.
  use = rhizome.component (cfg: {
    type.file = t.str;
    uses = { inherit (units.platform.host) keys; };

    config =
      { keys }:
      [
        (secrets.recipients {
          inherit (cfg) file;
          inherit keys;
        })
      ];
  });
})
