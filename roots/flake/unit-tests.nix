# The unit test suite as data, for `nix-unit --flake .#libTests`. Tests
# live beside the file they cover: `foo.nix` is tested by `foo.test.nix`.
{
  lib,
  flake,
  platform,
  nova,
  dashboards,
  root,
  define,
  ...
}:

{
  unit = define.component {
    uses = { inherit (flake) inputs; };

    provides =
      { inputs }:
      let
        # Each test receives what its neighbours do: `root` is the root it
        # sits in. Keyed by file, so a failure reads `<path>.<case>`.
        tests-in =
          directory: args:
          map
            (
              file:
              lib.nameValuePair (root.lib.from-repo file) (
                import file (
                  {
                    inherit lib;
                    rhizome = inputs.rhizome.lib;
                  }
                  // args
                )
              )
            )
            (
              lib.filter (file: lib.hasSuffix ".test.nix" (toString file) && baseNameOf file != "vm.test.nix") (
                lib.filesystem.listFilesRecursive directory
              )
            );
      in
      [
        (flake.export.outputs {
          libTests = lib.listToAttrs (
            tests-in ../platform { root = platform; }
            ++ tests-in ../dashboards { root = dashboards; }
            ++ tests-in ../nova {
              inherit platform;
              root = nova;
            }
          );
        })
      ];
  };
}
