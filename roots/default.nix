inputs:

/**
  The lab's roots, each a directory here loaded with `rhizome.lib.load`.
  Later ones build on earlier ones, and all of them on the roots rhizome
  ships.
*/
let
  inherit (inputs.nixpkgs) lib;
  inherit (inputs) rhizome;
in

rec {
  # What a machine can be given, knowing nothing of this lab.
  platform = rhizome.lib.load { name = "home-lab/platform"; } ./platform {
    inherit inputs lib;
    inherit (rhizome.roots)
      flake
      nixpkgs
      host
      user
      ;
    rhizome = rhizome.lib;
  };

  # This lab, built from the platform.
  nova = rhizome.lib.load { name = "home-lab/nova"; } ./nova {
    inherit inputs lib platform;
    inherit (rhizome.roots) flake nixpkgs host;
    rhizome = rhizome.lib;
  };

  # What the lab looks like in Grafana.
  dashboards = rhizome.lib.load { name = "home-lab/dashboards"; } ./dashboards {
    inherit lib nova;
  };

  # What the flake returns, read from the rest.
  flake = rhizome.lib.load { name = "home-lab/flake"; } ./flake {
    inherit
      inputs
      lib
      platform
      nova
      dashboards
      ;
    inherit (rhizome.roots) flake nixpkgs;
    rhizome = rhizome.lib;
  };
}
