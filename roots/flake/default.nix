# What this flake offers that no system owns.
{
  lib,
  flake,
  platform,
  nova,
  dashboards,
  root,
  define,
  ...
}:

let
  inherit (root)
    colmena
    per-system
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

  # Everything the flake returns, given what it was handed.
  unit = define.group (input: {
    type.inputs = flake.inputs.type;

    includes = [
      (flake.inputs input.inputs)

      (flake.root {
        inherit platform nova dashboards;
        flake = root;
      })

      flake.unit
      nova.unit

      colmena.unit
      secrets.unit
      unit-tests.unit

      (map (
        system:
        flake.per-system.instance {
          source = input.inputs.nixpkgs;
          inherit system;
        } [ per-system.unit ]
      ) (import input.inputs.systems))
    ];
  });
}
