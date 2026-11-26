# What every machine in the lab gets.
{
  rhizome,
  units,
  inputs,
  ...
}:

let
  inherit (units.platform)
    datacenter
    host
    nixos
    ;
in

rhizome.unit "baseline" {
  unit = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    config =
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
            users.users.root.openssh.authorizedKeys.keyFiles = [
              ../../lib/keys/deploy.pub
              ../../lib/keys/admin.pub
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
