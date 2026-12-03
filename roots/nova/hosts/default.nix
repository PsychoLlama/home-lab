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
    deploy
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

  # Public keys of whoever runs the lab.
  vars.keys = {
    # Mine. Logs in as root, and decrypts and edits every secret.
    admin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHAMADENOb8Pe0kysfLc6BxK2VUiPMt57IOaDYa7J/M5";

    # Logs in as root to deploy.
    deploy = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMkXjJPcjT6vwl1gB9ok8oQ6OiCMzqmeSyOulFyVg+tp";
  };

  # Reached over SSH, deployed with colmena, and tidy about its Nix store.
  baseline = define.component {
    uses = {
      inherit (datacenter) host-domain;
      inherit (host) name;
    };

    provides =
      { host-domain, name }:
      [
        (nixos.module (
          { config, lib, ... }:

          {
            imports = [ inputs.agenix.nixosModules.default ];

            # Deploy over Tailscale (MagicDNS resolves short hostnames)
            deployment.targetHost = config.networking.hostName;

            # Build on each host rather than trying to build locally.
            deployment.buildOnTarget = true;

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

            services.openssh = {
              enable = true;
              settings.PasswordAuthentication = false;
            };

            # Root access for deploys, and for me.
            users.users.root.openssh.authorizedKeys.keys = [
              hosts.vars.keys.deploy
              hosts.vars.keys.admin
            ];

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

  # The machine's address is its own: DHCP leases it to nobody else.
  reserved = define.component {
    uses = { inherit (network) address mac; };
    provides = { address, mac }: [ (services.dhcp.reservation { inherit address mac; }) ];
  };

  instance = host.scope.instance (input: {
    label = input.name;

    type = {
      name = host.name.type;

      # Only for a machine that keeps one. The rest take whatever DHCP
      # leases them, and are found by name.
      address = t.optional network.address.type;

      # Of the interface that has it. DHCP reserves the address for it,
      # and the gateway knows the machine by it over IPv6.
      mac = t.optional network.mac.type;
      keys = t.default secrets.keys.type [ ];

      # Offer this machine as a way out to the internet.
      exit-node = t.default t.bool false;
    };

    includes = [
      (host.name input.name)
      (lib.optional (input.address != null) (network.address input.address))
      (lib.optional (input.mac != null) (network.mac input.mac))
      (lib.optional (input.address != null && input.mac != null) hosts.reserved)
      (secrets.keys input.keys)

      (client.host {
        inherit (input) name keys;
      })

      hosts.baseline
      firewall.unit
      deploy.unit

      # Every machine is on the tailnet: it is how they are deployed to.
      (services.vpn.unit {
        inherit (input) exit-node;

        auth-key = ./tailscale-oauth.age;
      })

      services.host-metrics.unit
      services.collector.unit
      services.logs.ship
      programs.tmux.unit

      (home.instance { name = "root"; } [
        programs.nushell.unit
        programs.starship.unit
      ])
    ];
  });
}
