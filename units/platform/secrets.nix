# Who may decrypt what. A machine that uses a secret says so here, and
# `secrets.nix` encrypts each file to the machines that asked for it.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) host;
in

rec {
  # Reaches the root: `secrets.nix` reads it from outside the lab.
  recipients = rhizome.channel "secrets.recipients" {
    type.input = {
      # Path of the encrypted file, from the repository root.
      file = t.str;
      keys = t.list t.str;
    };
    merge = rhizome.merge.list;
    optional = true;
  };

  # This machine decrypts the file.
  use = rhizome.component "secret" (input: {
    type.input.file = t.str;
    uses = { inherit (host) keys; };

    config =
      { keys }:
      [
        (recipients {
          inherit (input) file;
          inherit keys;
        })
      ];
  });
}
