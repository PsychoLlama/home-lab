# `nix build .#graph`: who states what for whom, across the whole tree.
# See `just graph`.
{
  lib,
  platform,
  flake,
  root,
  define,
  ...
}:

let
  # The name without what is the same everywhere. `hosts.instance[nas-001]`
  # is `hosts[nas-001]`, and `services.dns.unit` is `services.dns`. What
  # isn't the platform's or nova's leads with its root: `rhizome/nixpkgs:set`.
  display =
    { address, label }:
    let
      parts =
        address.path
        ++ lib.optional (
          !lib.elem address.name [
            "unit"
            "instance"
          ]
        ) address.name;

      path = lib.concatStringsSep "." parts;

      name =
        if
          lib.elem address.root [
            null
            "home-lab/platform"
            "home-lab/nova"
          ]
        then
          path
        else
          "${address.root}:${path}";
    in
    if label == null then name else "${name}[${label}]";
in

{
  unit = define.component {
    uses = {
      inherit (platform.pkgs) stable;
      inherit (flake) inputs;
    };

    provides =
      {
        stable,
        inputs,
      }:
      [
        (flake.per-system.package {
          graph = stable.callPackage inputs.rhizome.lib.render.dot {
            inherit (root.rhizome.vars.evaluations.flake) routes;
            inherit display;
            format = "svg";
          };
        })
      ];
  };
}
