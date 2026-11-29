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
  inherit (units.platform) nixos secrets;
in

{
  values.port = 8000;

  server = define.unit (input: {
    # Directory where backups are stored.
    type.data-dir = t.default t.str "/var/lib/restic";

    provides = [
      (nixos.module (
        { config, ... }:
        {
          age.secrets.restic-htpasswd = {
            file = ./restic-htpasswd.age;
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
    type.data-dir = t.default t.str "/var/lib/restic";

    includes = [
      # htpasswd file for client authentication.
      # Generate entries with: htpasswd -nB workstation-hostname
      (secrets.use { file = "units/services/restic-server/restic-htpasswd.age"; })

      (restic-server.server input)
    ];
  });
}
