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
  module = define.fact (
    { many, as, ... }: {
      scope = host.scope;
      type = t.any;
      holds = many as.entries;
    }
  );

  unit = define.unit {
    uses.entries = self.module;

    provides =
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
