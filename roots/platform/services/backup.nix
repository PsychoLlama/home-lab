# Somewhere to send backups over the network: a restic REST server.
# Append-only, with a private repository per user.
{
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  backup = self;
  inherit (root) datacenter secrets;
  inherit (host) nixos;

  # Directory where backups are stored.
  data-dir = t.default t.str "/var/lib/restic";
  inherit (backup.vars) port secret;
in

{
  vars = {
    port = 8000;

    # The name the htpasswd file is decrypted under.
    secret = "restic-htpasswd";

    # The systemd units that serve it, for whoever must hold them back
    # until the data directory is there.
    systemd = {
      services = [ "restic-rest-server" ];
      sockets = [ "restic-rest-server" ];
    };
  };

  # Where backups are sent, as a URL, for whoever sends them.
  url = define.fact {
    scope = datacenter.scope;
    type = t.str;
  };

  server = define.component (input: {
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
            listenAddress = toString port;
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

      (backup.server { inherit (input) data-dir; })
    ];
  });
}
