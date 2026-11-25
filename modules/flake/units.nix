{
  config,
  inputs,
  lib,
  loadPkgs,
  withSystem,
  ...
}:

let
  rhizome = inputs.rhizome.lib;
  units = import ../../units { inherit lib inputs rhizome; };

  # The whole lab, evaluated once. Everything below is read from it.
  lab = rhizome.eval { } units.fleet;

  machines = lib.listToAttrs (
    map (machine: lib.nameValuePair machine.name machine) (lab.collect units.platform.nixos.machine)
  );

  terraform = lab.collect units.platform.terraform.config;
in

{
  flake = {
    colmena = lib.mapAttrs (_: machine: { imports = machine.modules; }) machines // {
      meta = {
        description = terraform.lab.domain;

        # This value is required, but I want host to specify it instead.
        # By selecting an intentionally wrong value they are forced to
        # override it; Bad things will happen if they do not.
        nixpkgs = loadPkgs "riscv64-linux";

        # Match each host with the packages for its architecture.
        nodeNixpkgs = lib.mapAttrs (_: machine: withSystem machine.system ({ pkgs, ... }: pkgs)) machines;

        # Expose the flake's outputs (e.g. `flake.lib`) to every node.
        specialArgs = { inherit (config) flake; };
      };
    };

    # Workaround for unlocked inputs in pure evaluations using newer
    # versions of Nix. Supports Colmena's `--experimental-flake-eval` flag.
    # See: https://github.com/zhaofengli/colmena/issues/202
    colmenaHive = inputs.colmena.lib.makeHive config.flake.colmena;

    # What Terraform reads, as data. `packages.terraform-config` is the file.
    inherit terraform;

    # Which machines decrypt each secret, by file. Read by `secrets.nix`.
    secrets = lib.mapAttrs (_: lib.concatMap (entry: entry.keys)) (
      lib.groupBy (entry: entry.file) (lab.collect units.platform.secrets.recipients)
    );

    # Who writes what to whom, as Graphviz. See `just graph`.
    graphs.lab = rhizome.graph.dot lab.routes;
  };
}
