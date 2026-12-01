# What this flake offers that no system owns.
{
  lib,
  root,
  define,
  ...
}:

let
  inherit (root)
    colmena
    secrets
    terraform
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

  unit = define.group {
    includes = [
      colmena.unit
      secrets.unit
      terraform.unit
      unit-tests.unit
    ];
  };
}
