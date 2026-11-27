{ units, module, ... }:

let
  inherit (units.platform) home-manager nixos;
in

{
  unit = module.component "unit" {
    config = [
      (home-manager.module (
        { lib, pkgs, ... }:

        let
          libraries = lib.fileset.toSource {
            root = ./libraries;
            fileset = ./libraries;
          };
        in

        {
          programs.nushell = {
            enable = true;
            package = pkgs.unstable.nushell;
            extraConfig = lib.readFile ./config.nu;

            extraEnv = lib.mkMerge [
              (lib.readFile ./env.nu)

              ''
                ### Add custom libraries to the search path ###
                $env.NU_LIB_DIRS ++= ${lib.hm.nushell.toNushell { } [ (toString libraries) ]}
              ''
            ];
          };
        }
      ))

      # The login shell, for root and everyone else.
      (nixos.module (
        { config, ... }:
        {
          users.defaultUserShell = config.home-manager.users.root.programs.nushell.package;
        }
      ))
    ];
  };
}
