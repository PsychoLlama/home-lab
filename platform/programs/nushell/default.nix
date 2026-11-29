{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  nushell = self;
  inherit (units)
    home
    nixos
    test
    user
    ;
in

{
  # More of `config.nu`, from a program that hooks into the shell. Given
  # `pkgs`, returns the lines to add.
  config = define.collection {
    scope = user.scope;
    type = types.function;
  };

  unit = define.unit {
    uses.snippets = nushell.config;

    provides =
      { snippets }:
      [
        (test.vm ./vm.test.nix)

        (home.xdg.config.file {
          path = "nushell/env.nu";

          source =
            pkgs:
            pkgs.writeText "env.nu" ''
              ${lib.readFile ./env.nu}
              ### Add custom libraries to the search path ###
              $env.NU_LIB_DIRS ++= ["${./libraries}"]
            '';
        })

        (home.xdg.config.file {
          path = "nushell/config.nu";

          source =
            pkgs:
            pkgs.writeText "config.nu" (
              lib.concatLines ([ (lib.readFile ./config.nu) ] ++ map (snippet: snippet pkgs) snippets)
            );
        })

        # The login shell, for this user and everyone else.
        (nixos.module (
          { pkgs, ... }:
          {
            users.defaultUserShell = pkgs.unstable.nushell;
            environment.systemPackages = [ pkgs.unstable.nushell ];
          }
        ))
      ];
  };
}
