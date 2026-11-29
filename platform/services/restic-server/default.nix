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

  # Directory where backups are stored.
  data-dir = t.default t.str "/var/lib/restic";

  secret = "restic-htpasswd";
in

{
  values.port = 8000;

  server = define.unit (input: {
    type = { inherit data-dir; };

    provides = [
      (nixos.module (
        { config, ... }:
        {
          services.restic.server = {
            enable = true;
            dataDir = input.data-dir;
            appendOnly = true;
            privateRepos = true;
            listenAddress = toString restic-server.values.port;
            extraFlags = [
              "--htpasswd-file"
              config.age.secrets.${secret}.path
            ];
          };
        }
      ))
    ];
  });

  unit = define.group (input: {
    type = {
      inherit data-dir;

      # Who may back up, as an encrypted htpasswd file.
      # Generate entries with: htpasswd -nB workstation-hostname
      htpasswd = t.path;
    };

    includes = [
      (secrets.use {
        name = secret;
        file = input.htpasswd;
        owner = "restic";
        group = "restic";
      })

      (restic-server.server { inherit (input) data-dir; })
    ];
  });
}
