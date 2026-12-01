# What this flake offers for each system.
{ root, define, ... }:

let
  inherit (root.per-system)
    checks
    dev-shell
    graph
    packages
    ;
in

{
  unit = define.group {
    includes = [
      checks.unit
      dev-shell.unit
      graph.unit
      packages.unit
    ];
  };
}
