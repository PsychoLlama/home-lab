# What Terraform reads, a file for each of its roots: `terraform/network`
# builds `packages.terraform-network`.
{
  platform,
  flake,
  nova,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  terraform = self;
  inherit (platform.pkgs) stable;
in

{
  # What `terraform/observability` reads. Dashboards are a tree of their
  # own, so whoever evaluates that tree states what came of it.
  observability = define.fact {
    type = t.attrs;
  };

  unit = define.component {
    uses = {
      inherit (nova.terraform) network;
      inherit (terraform) observability;
      inherit stable;
    };

    provides =
      {
        network,
        observability,
        stable,
      }:
      let
        json = name: (stable.formats.json { }).generate "terraform-${name}.json";
      in
      [
        (flake.per-system.package {
          terraform-network = json "network" network;
          terraform-observability = json "observability" observability;
        })
      ];
  };
}
