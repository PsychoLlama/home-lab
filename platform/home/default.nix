# Files in a user's home directory.
#
# NixOS manages `/etc` and nothing under `/home` or `/root`. This fills the
# gap for programs that only read their config from there: each file is a
# link into the store, made when the system activates, and removed again
# once nothing declares it.
{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  home = self;
  inherit (units) nixos test user;
in

{
  file = define.collection {
    scope = user.scope;

    type = {
      # Where it goes, relative to the home directory.
      path = t.str;

      # What it links to: a path, or a function from `pkgs` to one.
      source = t.either t.path t.function;
    };
  };

  unit = define.unit {
    uses = {
      inherit (user) name;
      files = home.file;
    };

    provides =
      { name, files }:
      [
        (test.vm ./vm.test.nix)

        (nixos.module (
          { config, pkgs, ... }:

          let
            account = config.users.users.${name};

            # What this generation wants in the home directory. The linker
            # keeps a copy of the last one it applied, and the difference
            # is what it does.
            # Keyed by where each thing goes, with a description of what it
            # is. Only links exist so far. `type` leaves room for more, and
            # for a link to grow fields, without a new version.
            #
            # The version is `VERSION` in `link.nu`. Read the warning there
            # before changing either.
            manifest = (pkgs.formats.json { }).generate "home-files-${name}.json" {
              version = 1;

              entries = lib.listToAttrs (
                map (file: {
                  name = file.path;

                  value = {
                    type = "symlink";
                    source = "${if lib.isFunction file.source then file.source pkgs else file.source}";
                  };
                }) files
              );
            };

            link = pkgs.unstable.writers.writeNu "link-home-files.nu" {
              makeWrapperArgs = [
                "--set"
                "PATH"
                (lib.makeBinPath [ pkgs.coreutils ])
              ];
            } ./link.nu;
          in

          {
            assertions = [
              {
                assertion = lib.allUnique (map (file: file.path) files);
                message = "Two files were declared at the same path in the home of ${name}.";
              }
            ];

            # Runs as the user, so nothing they put in their home directory
            # can point the linker at a file they couldn't write themselves.
            system.activationScripts."home-files-${name}" = {
              deps = [ "users" ];

              text = ''
                ${pkgs.util-linux}/bin/setpriv \
                  --reuid ${name} --regid ${account.group} --init-groups --reset-env \
                  ${link} ${manifest} ${account.home}
              '';
            };
          }
        ))
      ];
  };
}
