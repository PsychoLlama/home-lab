# Home Manager, for the root user's shell on every machine.
{
  rhizome,
  units,
  inputs,
  self,
  module,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) host nixos;
in

{
  # A Home Manager module, for every user on the machine.
  module = module.channel "module" {
    level = host.level;
    type = t.any;
    merge = rhizome.merge.entries;
  };

  unit = module.component "unit" {
    uses.entries = self.module;

    config =
      { entries }:
      [
        (nixos.module (
          { lib, ... }:
          {
            imports = [ inputs.home-manager.nixosModules.home-manager ];

            home-manager = {
              useGlobalPkgs = lib.mkDefault true;
              useUserPackages = lib.mkDefault true;
              sharedModules = map nixos.lib.locate entries;
            };
          }
        ))
      ];
  };
}
