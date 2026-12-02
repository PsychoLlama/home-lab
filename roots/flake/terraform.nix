# What Terraform reads, a file for each of its roots: `terraform/network`
# builds `packages.terraform-network`.
{
  platform,
  flake,
  nova,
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
    uses = {
      inherit (nova.terraform) network;
      inherit stable;
    };

    provides =
      { network, stable }:
      let
        json = name: (stable.formats.json { }).generate "terraform-${name}.json";
      in
      [
        (flake.per-system.package {
          terraform-network = json "network" network;
          terraform-observability = json "observability" (
            root.rhizome.vars.evaluations.dashboards.collect dashboards.terraform.config
          );
        })
      ];
  };
}
