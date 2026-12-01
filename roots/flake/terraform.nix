# What Terraform reads, as data: `nix eval --json .#terraform`. The file is
# `packages.terraform-config`.
{
  flake,
  nova,
  define,
  ...
}:

{
  unit = define.component {
    uses = { inherit (nova.terraform) config; };
    provides = { config }: [ (flake.output { terraform = config; }) ];
  };
}
