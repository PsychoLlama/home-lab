# Home Manager, for the root user's shell on every machine.
{
  rhizome,
  units,
  inputs,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) host nixos;
in

{
  # A Home Manager module, for every user on the machine.
  module = define.collection {
    scope = host.scope;
    type = t.module;
    combine = map nixos.lib.locate;
  };

  unit = define.unit {
    uses.modules = self.module;

    provides =
      { modules }:
      [
        (nixos.module (
          { lib, ... }:
          {
            imports = [ inputs.home-manager.nixosModules.home-manager ];

            home-manager = {
              useGlobalPkgs = lib.mkDefault true;
              useUserPackages = lib.mkDefault true;
              sharedModules = modules;
            };
          }
        ))
      ];
  };
}
