{
  inputs,
  lib,
  rhizome,
}:

/**
  The lab's roots, each a directory here loaded with `rhizome.lib.load`.
  Later ones build on earlier ones, and all of them on the roots rhizome
  ships.
*/
let
  inherit (rhizome.roots) flake nixpkgs;

  roots = {
    # What a machine can be given, knowing nothing of this lab.
    platform = rhizome.lib.load { name = "home-lab/platform"; } ./platform {
      inherit
        inputs
        lib
        flake
        nixpkgs
        ;
      rhizome = rhizome.lib;
    };

    # This lab, built from the platform.
    nova = rhizome.lib.load { name = "home-lab/nova"; } ./nova {
      inherit
        inputs
        lib
        flake
        nixpkgs
        ;
      inherit (roots) platform;
      rhizome = rhizome.lib;
    };

    # What the lab looks like in Grafana.
    dashboards = rhizome.lib.load { name = "home-lab/dashboards"; } ./dashboards {
      inherit lib;
      inherit (roots) nova;
    };

    # What the flake returns, read from the rest.
    flake = rhizome.lib.load { name = "home-lab/flake"; } ./flake {
      inherit lib flake nixpkgs;
      inherit (roots) platform nova dashboards;
    };
  };
in

roots
