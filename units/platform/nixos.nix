{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) host;
in

rhizome.unit "nixos" (nixos: {
  # A NixOS module for the machine.
  module = rhizome.channel {
    level = host.level;
    type = t.any;
    merge = rhizome.merge.entries;
  };

  # A machine, ready to be built: its name, platform and modules.
  machine = rhizome.channel {
    merge = rhizome.merge.list;

    type = {
      name = t.str;
      system = t.str;
      modules = t.list t.any;
    };
  };

  lib = {
    /**
      A module as its writer emitted it, wrapped so errors name the unit.

      # Type

      ```
      locate :: { from :: String, value :: Module } -> Module
      ```
    */
    locate =
      { from, value }:
      {
        _file = from;
        imports = [ value ];
      };
  };

  # Hands the host's modules to whoever builds it.
  unit = rhizome.component {
    uses = {
      inherit (host) name system;
      entries = nixos.module;
    };

    config =
      {
        name,
        system,
        entries,
      }:
      [
        (nixos.machine {
          inherit name system;
          modules = map nixos.lib.locate entries;
        })
      ];
  };
})
