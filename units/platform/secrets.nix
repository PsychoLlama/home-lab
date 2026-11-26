# Who may decrypt what. A machine that uses a secret says so here, and
# `secrets.nix` encrypts each file to the machines that asked for it.
{ rhizome, units, ... }:

let
  t = rhizome.types;
in

rhizome.unit "secrets" (self: {
  # Reaches the root: `secrets.nix` reads it from outside the lab.
  recipients = rhizome.channel {
    merge = rhizome.merge.list;
    optional = true;

    type = {
      # Path of the encrypted file, from the repository root.
      file = t.str;
      keys = t.list t.str;
    };
  };

  # This machine decrypts the file.
  use = rhizome.component (input: {
    type.file = t.str;
    uses = { inherit (units.platform.host) keys; };

    config =
      { keys }:
      [
        (self.recipients {
          inherit (input) file;
          inherit keys;
        })
      ];
  });
})
