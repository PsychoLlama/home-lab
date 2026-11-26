# Home Manager, for the root user's shell on every machine.
{
  rhizome,
  units,
  inputs,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) host nixos;
in

rhizome.unit "home-manager" (home-manager: {
  # A Home Manager module, for every user on the machine.
  module = rhizome.channel {
    level = host.level;
    type = t.any;
    merge = rhizome.merge.entries;
  };

  unit = rhizome.component {
    uses.entries = home-manager.module;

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
})
