{
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  inherit (units.platform) host;
in

{
  # A NixOS module for the machine.
  module = define.collection {
    scope = host.scope;
    type = t.module;
    combine = map self.lib.locate;
  };

  # A machine, ready to be built: its name, platform and modules.
  machine = define.collection {
    type = {
      name = t.str;
      system = t.str;
      modules = t.list t.module;
    };
  };

  lib = {
    /**
      A module as its writer emitted it, wrapped so errors name the file
      of the unit that wrote it.

      # Type

      ```
      locate :: { file :: Path, value :: Module } -> Module
      ```
    */
    locate =
      { file, value }:
      {
        _file = file;
        imports = [ value ];
      };
  };

  # Hands the host's modules to whoever builds it.
  unit = define.unit {
    uses = {
      inherit (host) name system;
      modules = self.module;
    };

    provides =
      {
        name,
        system,
        modules,
      }:
      [
        (self.machine {
          inherit name system;
          inherit modules;
        })
      ];
  };
}
