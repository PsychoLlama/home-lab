{
  platform,
  flake,
  nova,
  define,
  ...
}:

let
  inherit (platform.pkgs) stable;
in

{
  unit = define.component {
    uses = {
      inherit (nova.terraform) config;
      inherit stable;
    };

    provides =
      { config, stable }:
      [
        (flake.per-system.package {
          # What the lab's machines say about themselves, as JSON for Terraform.
          terraform-config = (stable.formats.json { }).generate "terraform-config.json" config;
        })
      ];
  };
}
