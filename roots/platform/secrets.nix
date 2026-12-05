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
          age.identityPaths = [ secrets.vars.identity ];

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

  # The public half of the machine's identity, which its secrets are
  # encrypted to. A machine that has booted once has it, on the
  # `# public key:` line of its identity.
  recipient = define.fact {
    scope = host.scope;
    type = t.str;
    allow-unread = true;
  };

  # Reaches the root: `agenix-rules.nix` reads it from outside the lab.
  recipients = define.collection {
    type = {
      # The encrypted file.
      file = t.path;
      recipient = secrets.recipient.type;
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

    uses = { inherit (secrets) recipient; };

    provides =
      { recipient }:
      [
        (secrets.recipients {
          inherit (input) file;
          inherit recipient;
        })

        (nixos.module {
          age.secrets.${input.name} = lib.filterAttrs (_: value: value != null) {
            inherit (input) file owner group;
          };
        })
      ];
  });
}
