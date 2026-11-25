{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) host level;
in

rec {
  # A NixOS module for the machine.
  module = rhizome.channel "nixos.module" {
    level = level.host;
    type.input = t.any;
    merge = rhizome.merge.entries;
  };

  # A machine, ready to be built: its name, platform and modules.
  machine = rhizome.channel "nixos.machine" {
    type.input = {
      name = t.str;
      system = t.str;
      modules = t.list t.any;
    };
    merge = rhizome.merge.list;
  };

  # Errors name the unit that wrote the module.
  locate =
    { from, value }:
    {
      _file = from;
      imports = [ value ];
    };

  # A machine in the lab. Starts its host scope, says what it is, and hands
  # what the scope wrote to whoever builds it.
  scope = rhizome.scope "host" (input: {
    level = level.host;
    label = input.name;

    type.input = {
      name = t.str;
      system = t.str;

      # IPv4 address of the primary network interface.
      address = t.str;

      # SSH host keys, for encrypting secrets to this machine.
      keys = t.default (t.list t.str) [ ];
    };

    members = [
      (host.name input.name)
      (host.address input.address)
      (host.keys input.keys)

      units.system.baseline
      units.services.node-exporter

      (rhizome.component "nixos" {
        uses.entries = module;

        config =
          { entries }:
          [
            (machine {
              inherit (input) name system;
              modules = map locate entries;
            })
          ];
      })
    ];
  });
}
