{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) host;

  # Errors name the unit that wrote the module.
  locate =
    { from, value }:
    {
      _file = from;
      imports = [ value ];
    };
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
          modules = map locate entries;
        })
      ];
  };
})
