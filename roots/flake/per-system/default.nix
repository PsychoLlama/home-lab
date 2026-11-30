# What this flake offers for each system.
{ root, define, ... }:

{
  unit = define.group {
    includes = [
      root.per-system.checks.unit
      root.per-system.dev-shell.unit
      root.per-system.graph.unit
      root.per-system.packages.unit
    ];
  };
}
