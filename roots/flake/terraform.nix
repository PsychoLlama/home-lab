# What Terraform reads, a file for each of its roots:
# `terraform/observability` builds `packages.terraform-observability`.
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
      let
        json = name: (stable.formats.json { }).generate "terraform-${name}.json";
      in
      [
        (flake.export.packages {
          terraform-observability = json "observability" (
            root.rhizome.vars.evaluations.dashboards.collect dashboards.terraform.config
          );
        })
      ];
  };
}
