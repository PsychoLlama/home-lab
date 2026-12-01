# Virtual machine tests of the units the lab uses. A unit states its test
# as `test.vm ./vm.test.nix`, and the check is named by the directory
# holding it: `roots/platform/services/dhcp`.
{
  lib,
  nixpkgs,
  flake,
  platform,
  root,
  define,
  ...
}:

let
  inherit (platform) test;
  inherit (platform.pkgs) stable;
in

{
  unit = define.component {
    uses = {
      inherit (nixpkgs) system;
      inherit stable;
      tests = test.vm;
    };

    provides =
      {
        system,
        stable,
        tests,
      }:
      [
        (flake.output {
          # A unit on several machines states its test on every one, so
          # each is taken once.
          checks.${system} = lib.listToAttrs (
            map (
              file:
              let
                name = root.lib.from-repo (dirOf file);
              in
              lib.nameValuePair name (stable.testers.runNixOSTest (test.lib.check stable name file))
            ) (lib.unique tests)
          );
        })
      ];
  };
}
