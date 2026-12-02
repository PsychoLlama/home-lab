# What this flake offers for each system.
{ root, define, ... }:

let
  inherit (root.per-system)
    checks
    dev-shell
    graph
    ;
in

{
  unit = define.group {
    includes = [
      checks.unit
      dev-shell.unit
      graph.unit
      root.terraform.unit
    ];
  };
}
