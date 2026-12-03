# What OpenTofu reads in `terraform/`, built as `packages.terraform`.
{
  platform,
  flake,
  dashboards,
  root,
  define,
  ...
}:

let
  inherit (platform.pkgs) stable;
in

{
  unit = define.component {
    uses = { inherit stable; };

    provides =
      { stable }:
      [
        (flake.export.packages {
          terraform = (stable.formats.json { }).generate "terraform.json" (
            root.rhizome.vars.evaluations.dashboards.collect dashboards.terraform.config
          );
        })
      ];
  };
}
