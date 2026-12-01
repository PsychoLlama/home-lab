{
  lib,
  types,
  nixpkgs,
  root,
  self,
  define,
  ...
}:

let
  nushell = self;
  inherit (root)
    home
    nixos
    test
    user
    ;
in

{
  # More of `config.nu`, from a program that hooks into the shell.
  config = define.collection {
    scope = user.scope;
    type = types.str;
  };

  unit = define.component {
    uses = {
      inherit (nixpkgs) pkgs;
      snippets = nushell.config;
    };

    provides =
      { pkgs, snippets }:
      [
        (test.vm ./vm.test.nix)

        (home.xdg.config.file {
          path = "nushell/env.nu";

          source = pkgs.writeText "env.nu" ''
            ${lib.readFile ./env.nu}
            ### Add custom libraries to the search path ###
            $env.NU_LIB_DIRS ++= ["${./libraries}"]
          '';
        })

        (home.xdg.config.file {
          path = "nushell/config.nu";

          source = pkgs.writeText "config.nu" (lib.concatLines ([ (lib.readFile ./config.nu) ] ++ snippets));
        })

        # The login shell, for this user and everyone else.
        (nixos.module (
          { pkgs, ... }:
          {
            users.defaultUserShell = pkgs.nushell;
            environment.systemPackages = [ pkgs.nushell ];
          }
        ))
      ];
  };
}
