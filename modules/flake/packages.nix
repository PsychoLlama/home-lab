{ config, ... }:

{
  perSystem =
    { pkgs, ... }:
    {
      # What the lab's machines say about themselves, as JSON for Terraform.
      packages.terraform-config =
        (pkgs.formats.json { }).generate "terraform-config.json"
          config.flake.terraform;
    };
}
