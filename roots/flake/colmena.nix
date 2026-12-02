# The hive colmena deploys: every machine the lab stated.
{
  lib,
  flake,
  platform,
  nova,
  define,
  ...
}:

let
  inherit (platform) deploy;
in

{
  unit = define.component {
    uses = {
      inherit (flake) inputs;
      inherit (nova.terraform) network;
      machines = deploy.machine;
    };

    provides =
      {
        inputs,
        network,
        machines,
      }:
      let
        named = lib.listToAttrs (map (machine: lib.nameValuePair machine.name machine) machines);

        hive = lib.mapAttrs (_: machine: { imports = machine.modules; }) named // {
          meta = {
            description = network.lab.domain;

            # This value is required, but I want host to specify it instead.
            # By selecting an intentionally wrong value they are forced to
            # override it; Bad things will happen if they do not.
            nixpkgs = import inputs.nixpkgs { system = "riscv64-linux"; };

            # Each machine is built from the package set it sits in.
            nodeNixpkgs = lib.mapAttrs (_: machine: machine.pkgs) named;
          };
        };
      in
      [
        (flake.export.outputs {
          colmena = hive;

          # Workaround for unlocked inputs in pure evaluations using newer
          # versions of Nix. Supports Colmena's `--experimental-flake-eval` flag.
          # See: https://github.com/zhaofengli/colmena/issues/202
          colmenaHive = inputs.colmena.lib.makeHive hive;
        })
      ];
  };
}
