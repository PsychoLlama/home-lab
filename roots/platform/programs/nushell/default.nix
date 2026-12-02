{
  lib,
  types,
  host,
  user,
  root,
  self,
  define,
  ...
}:

let
  nushell = self;
  inherit (root) home test;
  inherit (host) nixos;
  inherit (root.pkgs) stable;
in

{
  # More of `config.nu`, from a program that hooks into the shell.
  config = define.collection {
    scope = user.scope;
    type = types.str;
  };

  unit = define.component {
    uses = {
      inherit stable;
      snippets = nushell.config;
    };

    provides =
      { stable, snippets }:
      [
        (test.vm ./vm.test.nix)

        (home.xdg.config.file {
          path = "nushell/env.nu";

          source = stable.writeText "env.nu" ''
            ${lib.readFile ./env.nu}
            ### Add custom libraries to the search path ###
            $env.NU_LIB_DIRS ++= ["${./libraries}"]
          '';
        })

        (home.xdg.config.file {
          path = "nushell/config.nu";

          source = stable.writeText "config.nu" (
            lib.concatLines ([ (lib.readFile ./config.nu) ] ++ snippets)
          );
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
