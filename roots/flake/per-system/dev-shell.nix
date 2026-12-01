{
  nixpkgs,
  flake,
  define,
  ...
}:

{
  unit = define.component {
    uses = {
      inherit (nixpkgs) system;
      inherit (flake) inputs;
      inherit (nixpkgs) pkgs;
    };

    provides =
      {
        system,
        inputs,
        pkgs,
      }:
      [
        (flake.per-system.dev-shell {
          default = pkgs.mkShell {
            packages = [
              inputs.agenix.packages.${system}.default
              inputs.colmena.packages.${system}.colmena
              pkgs.just
              pkgs.mcp-grafana
              pkgs.nix-prefetch-docker
              pkgs.nix-unit
              pkgs.nixVersions.latest
              pkgs.nixfmt
              pkgs.opentofu
              pkgs.ruff
              pkgs.treefmt
            ];

            RHIZOME_SKILL = inputs.rhizome.skills.default;
          };
        })
      ];
  };
}
