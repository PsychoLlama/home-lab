# The lab's machines: what every one of them gets, and the instance each
# is made from. The machines themselves are the files beside this one.
{
  lib,
  host,
  platform,
  inputs,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  hosts = self;

  inherit (platform)
    datacenter
    firewall
    home
    network
    programs
    secrets
    services
    ;
  inherit (host) nixos;

  inherit (root) client;
  inherit (hosts.vars) generations;
in

{
  # System generations kept on each machine.
  vars.generations = 10;

  # Who an activation says it is in the journal, when it says what it
  # activated.
  vars.activation = "lab-activation";

  # Public keys of whoever runs the lab.
  vars.keys = {
    # My laptop's. Logs in as root. It makes the key itself:
    # `~/.ssh/home-lab.pub`.
    admin = lib.fileContents ./admin-ssh.pub;

    # Mine. Decrypts and edits every secret.
    secrets = lib.fileContents ./admin.pub;
  };

  # Built as NixOS, tidy about its Nix store, and open to me as root.
  baseline = define.component {
    uses = {
      inherit (datacenter) host-domain;
      inherit (host) name;
    };

    provides =
      { host-domain, name }:
      [
        (nixos.module (
          {
            config,
            lib,
            pkgs,
            ...
          }:

          {
            imports = [ inputs.agenix.nixosModules.default ];

            networking = {
              hostName = lib.mkDefault name;
              domain = host-domain;

              # One firewall for every machine, whatever else it does:
              # rules written for one are valid on all.
              nftables.enable = true;

              # A server is found at its address. The rotating ones the
              # kernel prefers by default hide a laptop from the websites
              # it visits, and here would only move what DNS and firewall
              # rules point at.
              tempAddresses = "disabled";
            };

            # Nothing is evaluated on a machine, so none of them carries
            # the nixpkgs source `nixosSystem` would pin for `nix` to read.
            nixpkgs.flake = {
              setFlakeRegistry = false;
              setNixPath = false;
            };

            nix = {
              # Run garbage collection on a schedule.
              gc.automatic = true;

              # Use hard links to save disk space.
              optimise.automatic = true;

              settings = {
                # Enable Flake support.
                experimental-features = [
                  "nix-command"
                  "flakes"
                ];

                # Keep build tools, or every deploy fetches them again.
                keep-outputs = true;
              };
            };

            # `nix.gc.options` can only prune generations by age.
            systemd.services.nix-gc.preStart = ''
              ${config.nix.package}/bin/nix-env \
                --profile /nix/var/nix/profiles/system \
                --delete-generations +${toString generations}
            '';

            boot.loader.generic-extlinux-compatible.configurationLimit = generations;

            # Root access for me, which is also how deploys arrive.
            users.users.root.openssh.authorizedKeys.keys = [ hosts.vars.keys.admin ];

            system = {
              # Read by `lab version`. Not `configurationRevision`: that is
              # in the system path, so each commit rebuilt and restarted
              # what depends on it.
              systemBuilderCommands = ''
                echo ${
                  lib.escapeShellArg (
                    builtins.toJSON {
                      config = inputs.self.rev or inputs.self.dirtyRev or "dirty";
                      nixpkgs = config.system.nixos.revision;
                    }
                  )
                } > $out/revisions.json
              '';

              # Says in the journal what was activated, each time something
              # is: the same revisions, and whether as a `test` or a
              # `switch`. A boot says nothing. The journal isn't up yet.
              #
              # It reads the file, so that its own text never changes and
              # the system path stays as it was from commit to commit.
              activationScripts.revisions.text = ''
                case "''${NIXOS_ACTION-}" in
                  switch | test)
                    printf '%s\n' \
                      "SYSLOG_IDENTIFIER=${hosts.vars.activation}" \
                      "ACTIVATION=$NIXOS_ACTION" \
                      "MESSAGE=$(< "$systemConfig/revisions.json")" \
                      | ${pkgs.util-linux}/bin/logger --journald || true
                    ;;
                esac
              '';

              # Flake inputs don't write .git-revision into the source tree, so the
              # defaults read by lib.trivial.revisionWithDefault return null and we end
              # up with "25.11pre-git" + "Nixpkgs commit hash is unknown". Set these
              # explicitly from the locked input.
              nixos = {
                revision = inputs.nixpkgs.rev or inputs.nixpkgs.dirtyRev or "dirty";
                versionSuffix =
                  ".${builtins.substring 0 8 (inputs.nixpkgs.lastModifiedDate or "19700101")}"
                  + ".${inputs.nixpkgs.shortRev or "dirty"}";
              };
            };
          }
        ))
      ];
  };

  instance = host.scope.instance (input: {
    label = input.name;

    type = {
      name = host.name.type;

      # The network its primary interface is on. The machine says which
      # address of it is its own, with `network.static-ip`.
      network = t.default network.primary.type "datacenter";

      # The primary interface, for a machine that configures it.
      interface = t.optional network.interface.type;

      # Of the primary interface, for a machine the gateway lets the
      # internet through to: it is known by it over IPv6.
      mac = t.optional network.mac.type;

      # Offer this machine as a way out to the internet.
      exit-node = t.default t.bool false;
    };

    includes = [
      (host.name input.name)
      (nixos.builder inputs.nixpkgs.lib.nixosSystem)
      nixos.mount.flake
      (network.primary input.network)
      (lib.optional (input.interface != null) (network.interface input.interface))
      (lib.optional (input.mac != null) (network.mac input.mac))
      secrets.unit
      (secrets.recipient (lib.fileContents (./. + "/${input.name}.pub")))

      # The SSH host key it is known by: `ssh_host_mldsa44_ed25519_key.pub`
      # from its `/etc/ssh`, without the comment.
      (client.host {
        inherit (input) name;
        keys = [ (lib.fileContents (./ssh-keys + "/${input.name}.pub")) ];
      })

      hosts.baseline
      services.ssh.unit
      firewall.unit

      # Every machine is on the tailnet: it is how they are deployed to.
      (services.vpn.unit {
        inherit (input) exit-node;

        auth-key = ./vpn-keys + "/${input.name}.age";
      })

      services.host-metrics.unit
      services.unit-metrics.unit
      services.collector.unit
      services.logs.ship
      programs.tmux.unit

      (home.instance { name = "root"; } [
        programs.nushell.unit
        programs.nushell.lab.unit
        programs.starship.unit
      ])
    ];
  });
}
