# What this flake offers that no system owns.
{
  inputs,
  lib,
  flake,
  nova,
  root,
  define,
  ...
}:

let
  inherit (root)
    colmena
    per-system
    rhizome
    secrets
    unit-tests
    ;
in

{
  /**
    A path from the repo root. Whatever is named by where it is uses
    this: a secret, a VM test, a file of unit tests.

    # Type

    ```
    from-repo :: Path -> String
    ```
  */
  lib.from-repo = file: lib.removePrefix "./" (lib.path.removePrefix ../.. file);

  # What the flake returns: `outputs = inputs: roots.flake.vars.outputs`.
  vars.outputs = rhizome.vars.evaluations.flake.collect flake.output;

  # Everything stated to get there.
  unit = define.group {
    includes = [
      (flake.inputs inputs)

      flake.unit
      nova.unit

      colmena.unit
      rhizome.unit
      secrets.unit
      unit-tests.unit

      (map (
        system:
        flake.per-system.instance {
          source = inputs.nixpkgs;
          inherit system;
        } [ per-system.unit ]
      ) (import inputs.systems))
    ];
  };
}
