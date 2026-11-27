{
  rhizome,
  units,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) host;
in

{
  # A NixOS module for the machine.
  module = define.fact {
    scope = host.scope;
    type = t.any;
    merge = rhizome.merge.entries;
  };

  # A machine, ready to be built: its name, platform and modules.
  machine = define.fact {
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
  unit = define.unit {
    uses = {
      inherit (host) name system;
      entries = self.module;
    };

    provides =
      {
        name,
        system,
        entries,
      }:
      [
        (self.machine {
          inherit name system;
          modules = map self.lib.locate entries;
        })
      ];
  };
}
