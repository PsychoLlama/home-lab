# Files in a user's home directory.
#
# NixOS manages `/etc` and nothing under `/home` or `/root`. This fills the
# gap for programs that only read their config from there.
#
# It works the way `/etc` does. A user's files are built as one tree, which
# the system keeps at a path that never changes, and each file at home is a
# link to its place in that tree. A new generation swaps the tree, and with
# it every file at once: the links are only made when a file is first
# declared, and removed once nothing declares it.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  home = self;
  inherit (root) nixos test user;

  # Where each user's tree is kept, under `/etc`. `MANAGED` in `link.py`
  # names it too.
  etc-dir = "home-files";
in

{
  file = define.collection {
    scope = user.scope;

    type = {
      # Where it goes, relative to the home directory.
      path = t.str;

      # What is found there: a path, or a function from `pkgs` to one.
      source = t.either t.path t.function;
    };
  };

  unit = define.unit {
    uses = {
      inherit (user) name;
      files = home.file;
      configs = root.home.xdg.config.file;
    };

    provides =
      {
        name,
        files,
        configs,
      }:

      let
        entries = files ++ map (file: file // { path = ".config/${file.path}"; }) configs;
      in

      [
        (test.vm ./vm.test.nix)

        (nixos.module (
          { config, pkgs, ... }:

          let
            account = config.users.users.${name};

            # Every file, laid out as it is at home.
            tree = pkgs.linkFarm "home-files-${name}" (
              map (file: {
                name = file.path;
                path = "${if lib.isFunction file.source then file.source pkgs else file.source}";
              }) entries
            );

            # What this generation wants in the home directory. The linker
            # keeps a copy of the last one it applied, and the difference
            # is what it does.
            #
            # Keyed by where each thing goes, with a description of what it
            # is. Only links exist so far. `type` leaves room for more, and
            # for a link to grow fields, without a new version.
            #
            # A link names the file's place in the tree, not what is there,
            # so a file whose content changed is no change to the manifest.
            #
            # The version is `VERSION` in `link.py`. Read the warning there
            # before changing either.
            manifest = (pkgs.formats.json { }).generate "home-files-${name}.json" {
              version = 1;

              entries = lib.listToAttrs (
                map (file: {
                  name = file.path;

                  value = {
                    type = "symlink";
                    source = "/etc/${etc-dir}/${name}/${file.path}";
                  };
                }) entries
              );
            };

            # Linted when built. It runs on every activation of every
            # machine, so its interpreter is one that seldom changes.
            #
            # Layout is the formatter's business (`just fmt`), so the
            # rules it disagrees with are off.
            link = pkgs.writers.writePython3 "link-home-files" {
              flakeIgnore = [
                "E203"
                "E501"
                "E701"
                "W503"
              ];
            } ./link.py;
          in

          {
            assertions = [
              {
                assertion = lib.allUnique (map (file: file.path) entries);
                message = "Two files were declared at the same path in the home of ${name}.";
              }
            ];

            environment.etc."${etc-dir}/${name}".source = tree;

            # Runs as the user, so nothing they put in their home directory
            # can point the linker at a file they couldn't write themselves.
            system.activationScripts."home-files-${name}" = {
              deps = [
                "users"
                "etc"
              ];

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
