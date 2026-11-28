{
  types,
  units,
  self,
  define,
  ...
}:

let
  inherit (units.platform) home-manager host nixos;
in

{
  # More of `config.nu`, from a program that hooks into the shell. Given
  # `pkgs`, returns the lines to add.
  config = define.collection {
    scope = host.scope;
    type = types.function;
  };

  unit = define.unit {
    uses.snippets = self.config;

    provides =
      { snippets }:
      [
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

              extraConfig = lib.mkMerge ([ (lib.readFile ./config.nu) ] ++ map (snippet: snippet pkgs) snippets);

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
