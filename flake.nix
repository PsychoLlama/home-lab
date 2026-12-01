{
  description = "Hobbyist home lab";

  inputs = {
    systems.url = "github:nix-systems/default";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Read a package at a time, as `platform.pkgs.unstable`.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        stable.follows = "nixpkgs";
        flake-utils.inputs.systems.follows = "systems";
      };
    };

    rhizome = {
      url = "github:PsychoLlama/rhizome.nix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
      };
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      rhizome,
      systems,
      ...
    }@inputs:

    let
      inherit (nixpkgs) lib;

      # Each directory of `roots/`. Later ones build on earlier ones, and
      # all of them on the roots rhizome ships.
      roots = {
        # What a machine can be given, knowing nothing of this lab.
        platform = rhizome.lib.load { name = "home-lab/platform"; } ./roots/platform {
          inherit inputs lib;
          inherit (rhizome.roots) flake nixpkgs;
          rhizome = rhizome.lib;
        };

        # This lab, built from the platform.
        nova = rhizome.lib.load { name = "home-lab/nova"; } ./roots/nova {
          inherit inputs lib;
          inherit (rhizome.roots) flake nixpkgs;
          inherit (roots) platform;
          rhizome = rhizome.lib;
        };

        # What the flake returns, read from the lab.
        flake = rhizome.lib.load { name = "home-lab/flake"; } ./roots/flake {
          inherit lib;
          inherit (rhizome.roots) flake nixpkgs;
          inherit (roots) platform nova;
        };
      };

      # The datacenter and every output, evaluated once.
      flake = rhizome.lib.eval { name = "home-lab"; } [
        (rhizome.roots.flake.inputs inputs)
        (rhizome.roots.flake.root roots)
        (roots.flake.per-system.graph.routes flake.routes)

        rhizome.roots.flake.unit
        roots.flake.unit
        roots.nova.unit

        (map (
          system:
          rhizome.roots.flake.per-system.instance {
            source = nixpkgs;
            inherit system;
          } [ roots.flake.per-system.unit ]
        ) (import systems))
      ];
    in

    flake.collect rhizome.roots.flake.output;
}
