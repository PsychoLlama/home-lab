# A restic REST server, for backups over the network. Append-only, with a
# private repository per user.
{
  rhizome,
  units,
  self,
  module,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) nixos secrets;
in

{
  values.port = 8000;

  server = module.component "server" (cfg: {
    # Directory where backups are stored.
    input.data-dir = t.default t.str "/var/lib/restic";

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
            listenAddress = toString self.values.port;
            extraFlags = [
              "--htpasswd-file"
              config.age.secrets.restic-htpasswd.path
            ];
          };
        }
      ))
    ];
  });

  unit = module.group "unit" (cfg: {
    input.data-dir = t.default t.str "/var/lib/restic";

    config = [
      # htpasswd file for client authentication.
      # Generate entries with: htpasswd -nB workstation-hostname
      (secrets.use { file = "units/services/restic-server/restic-htpasswd.age"; })

      (self.server cfg)
    ];
  });
}
