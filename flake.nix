{
  description = "Hobbyist home lab";

  inputs = {
    systems.url = "github:nix-systems/default";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Read a package at a time, as `platform.pkgs.unstable`.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        stable.follows = "nixpkgs";
        systems.follows = "systems";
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

      roots = import ./roots {
        inherit inputs lib rhizome;
      };

      inherit (roots.nova.devices) sensors;
      inherit (roots.nova.stacks.observability) grafana;

      # The datacenter and every output, evaluated once.
      flake = rhizome.lib.eval { name = "home-lab"; } [
        (rhizome.roots.flake.inputs inputs)
        (rhizome.roots.flake.root roots)
        (roots.flake.per-system.graph.routes flake.routes)
        (roots.flake.terraform.observability (dashboards.collect roots.dashboards.terraform.config))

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

      # The dashboards, told what they need of the lab. Nothing reads
      # this but Terraform's file, so a deploy never evaluates it.
      dashboards = rhizome.lib.eval { name = "home-lab/dashboards"; } [
        (grafana (flake.collect grafana))
        (sensors.location.each (flake.collect sensors.location))

        roots.dashboards.unit
      ];
    in

    flake.collect rhizome.roots.flake.output;
}
