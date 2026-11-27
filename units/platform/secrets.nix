# Who may decrypt what. A machine that uses a secret says so here, and
# `secrets.nix` encrypts each file to the machines that asked for it.
{
  rhizome,
  units,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
in

{
  # Reaches the root: `secrets.nix` reads it from outside the lab.
  recipients = define.fact (
    { many, as, ... }: {
      holds = many as.list;
      allow-unread = true;

      type = {
        # Path of the encrypted file, from the repository root.
        file = t.str;
        keys = units.platform.host.keys.type;
      };
    }
  );

  # This machine decrypts the file.
  use = define.unit (input: {
    type.file = t.str;
    uses = { inherit (units.platform.host) keys; };

    provides =
      { keys }:
      [
        (self.recipients {
          inherit (input) file;
          inherit keys;
        })
      ];
  });
}
