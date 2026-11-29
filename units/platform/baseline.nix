# What every machine in the lab gets.
{
  units,
  inputs,
  self,
  define,
  ...
}:

let
  inherit (units.platform)
    datacenter
    host
    nixos
    ;

  baseline = self;
in

{
  # Public keys of whoever runs the lab.
  values.keys = {
    # Mine. Logs in as root, and decrypts and edits every secret.
    admin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHAMADENOb8Pe0kysfLc6BxK2VUiPMt57IOaDYa7J/M5";

    # Logs in as root to deploy.
    deploy = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMkXjJPcjT6vwl1gB9ok8oQ6OiCMzqmeSyOulFyVg+tp";
  };

  unit = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (nixos.module (
          { config, lib, ... }:

          {
            imports = [ inputs.agenix.nixosModules.default ];

            # Deploy over Tailscale (MagicDNS resolves short hostnames)
            deployment.targetHost = config.networking.hostName;

            # Build on each host rather than trying to build locally.
            deployment.buildOnTarget = true;

            # Used in the SSH prompt.
            environment.sessionVariables.DATACENTER = zone.datacenter;

            networking = {
              hostName = lib.mkDefault name;
              domain = "host.${zone.datacenter}.${zone.domain}";
            };

            nix = {
              # Run garbage collection on a schedule.
              gc.automatic = true;

              # Use hard links to save disk space.
              optimise.automatic = true;

              # Enable Flake support.
              settings.experimental-features = [
                "nix-command"
                "flakes"
              ];
            };

            services.openssh = {
              enable = true;
              settings.PasswordAuthentication = false;
            };

            # Root access for deploys, and for me.
            users.users.root.openssh.authorizedKeys.keys = [
              baseline.values.keys.deploy
              baseline.values.keys.admin
            ];

            system = {
              configurationRevision = inputs.self.rev or inputs.self.dirtyRev or "dirty";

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
}
