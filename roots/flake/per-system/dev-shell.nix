# The tools this repo is worked on with. They come from unstable: what
# runs on a workstation gains from being current, and risks no machine.
{
  nixpkgs,
  platform,
  flake,
  define,
  ...
}:

let
  inherit (platform.pkgs) unstable;
in

{
  unit = define.component {
    uses = {
      system = nixpkgs.host-platform;
      inherit (flake) inputs;
      inherit unstable;
    };

    provides =
      {
        system,
        inputs,
        unstable,
      }:
      [
        (flake.export.dev-shells {
          default = unstable.mkShell {
            packages = [
              inputs.agenix.packages.${system}.default
              unstable.curl
              unstable.jq
              unstable.just
              unstable.mcp-grafana
              unstable.nix-prefetch-docker
              unstable.nix-unit
              unstable.nixVersions.latest
              unstable.nixfmt
              unstable.nixos-rebuild-ng
              unstable.opentofu
              unstable.ruff
              unstable.treefmt
            ];

            RHIZOME_SKILL = inputs.rhizome.skills.default;
          };
        })
      ];
  };
}
