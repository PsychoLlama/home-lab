{
  nixpkgs,
  flake,
  nova,
  define,
  ...
}:

{
  unit = define.component {
    uses = {
      inherit (nova.terraform) config;
      inherit (nixpkgs) pkgs;
    };

    provides =
      { config, pkgs }:
      [
        (flake.per-system.package {
          # What the lab's machines say about themselves, as JSON for Terraform.
          terraform-config = (pkgs.formats.json { }).generate "terraform-config.json" config;
        })
      ];
  };
}
