# Secrets, and who may decrypt them. A machine that uses one says so here.
# It is decrypted there when the machine activates, and `agenix-rules.nix`
# encrypts each file to the machines that asked for it.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  secrets = self;
  inherit (host) nixos;
in

{
  # The post-quantum key a machine decrypts its secrets with. It is made on
  # the machine and never leaves it.
  vars.identity = "/var/lib/age/identity";

  unit = define.component {
    provides = [
      (nixos.module (
        { pkgs, ... }:

        {
          # Secrets are still encrypted to the SSH host key. It goes once
          # they are encrypted to the identity instead.
          age.identityPaths = [
            secrets.vars.identity
            "/etc/ssh/ssh_host_ed25519_key"
          ];

          systemd.services.age-identity = {
            description = "Make the key secrets are decrypted with";
            wantedBy = [ "multi-user.target" ];
            unitConfig.ConditionPathExists = "!${secrets.vars.identity}";

            serviceConfig = {
              Type = "oneshot";
              UMask = "0077";
            };

            script = ''
              mkdir --parents ${dirOf secrets.vars.identity}
              ${lib.getExe' pkgs.age "age-keygen"} -pq --output ${secrets.vars.identity}
            '';
          };
        }
      ))
    ];
  };

  # SSH host keys of the machine, for encrypting secrets to it.
  keys = define.fact {
    scope = host.scope;
    type = t.list t.str;
    allow-unread = true;
  };

  # Reaches the root: `agenix-rules.nix` reads it from outside the lab.
  recipients = define.collection {
    type = {
      # The encrypted file.
      file = t.path;
      keys = secrets.keys.type;
    };
  };

  # This machine decrypts the file. Whoever reads it finds it at
  # `config.age.secrets.<name>.path`.
  use = define.component (input: {
    type = {
      name = t.str;

      # The encrypted file.
      file = t.path;

      # Who may read it once decrypted. Root, unless given.
      owner = t.optional t.str;
      group = t.optional t.str;
    };

    uses = { inherit (secrets) keys; };

    provides =
      { keys }:
      [
        (secrets.recipients {
          inherit (input) file;
          inherit keys;
        })

        (nixos.module {
          age.secrets.${input.name} = lib.filterAttrs (_: value: value != null) {
            inherit (input) file owner group;
          };
        })
      ];
  });
}
