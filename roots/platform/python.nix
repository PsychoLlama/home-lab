# Python scripts the platform's units run on machines.
{
  nixpkgs,
  root,
  define,
  ...
}:

let
  inherit (root.pkgs) stable;
in

{
  /**
    A Python script, linted when it is built. Whatever runs these runs
    them often, so the interpreter is one that seldom changes and only the
    standard library is there.

    Layout is the formatter's business (`just fmt`), so the rules it
    disagrees with are off.

    # Type

    ```
    script :: String -> AttrSet -> Path -> Derivation
    ```
  */
  script = define.derived {
    scope = nixpkgs.scope;
    uses = { inherit stable; };

    value =
      { stable }:
      name: args:
      stable.writers.writePython3 name (
        {
          flakeIgnore = [
            "E203"
            "E501"
            "E701"
            "W503"
          ];
        }
        // args
      );
  };
}
