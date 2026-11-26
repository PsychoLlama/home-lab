# A restic REST server, for backups over the network. Append-only, with a
# private repository per user.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) nixos secrets;
in

rhizome.unit "restic-server" (restic: {
  port = 8000;

  server = rhizome.component (cfg: {
    # Directory where backups are stored.
    type.data-dir = t.default t.str "/var/lib/restic";

    config = [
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
            dataDir = cfg.data-dir;
            appendOnly = true;
            privateRepos = true;
            listenAddress = toString restic.port;
            extraFlags = [
              "--htpasswd-file"
              config.age.secrets.restic-htpasswd.path
            ];
          };
        }
      ))
    ];
  });

  unit = cfg: [
    # htpasswd file for client authentication.
    # Generate entries with: htpasswd -nB workstation-hostname
    (secrets.use { file = "units/services/restic-server/restic-htpasswd.age"; })

    (restic.server cfg)
  ];
})
