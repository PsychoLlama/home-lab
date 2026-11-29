# A restic REST server, for backups over the network. Append-only, with a
# private repository per user.
{
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  restic-server = self;
  inherit (units) nixos secrets;

  type = {
    # Directory where backups are stored.
    data-dir = t.default t.str "/var/lib/restic";

    # Who may back up, as an encrypted htpasswd file.
    # Generate entries with: htpasswd -nB workstation-hostname
    htpasswd = {
      # The encrypted file.
      source = t.path;

      # Its path from the repository root, as `secrets.nix` names it.
      file = t.str;
    };
  };
in

{
  values.port = 8000;

  server = define.unit (input: {
    inherit type;

    provides = [
      (nixos.module (
        { config, ... }:
        {
          age.secrets.restic-htpasswd = {
            file = input.htpasswd.source;
            owner = "restic";
            group = "restic";
          };

          services.restic.server = {
            enable = true;
            dataDir = input.data-dir;
            appendOnly = true;
            privateRepos = true;
            listenAddress = toString restic-server.values.port;
            extraFlags = [
              "--htpasswd-file"
              config.age.secrets.restic-htpasswd.path
            ];
          };
        }
      ))
    ];
  });

  unit = define.group (input: {
    inherit type;

    includes = [
      (secrets.use { inherit (input.htpasswd) file; })

      (restic-server.server input)
    ];
  });
}
