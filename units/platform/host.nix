# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it.
{ rhizome, units, ... }:

let
  t = rhizome.types;
in

rhizome.unit "host" (
  host:

  let
    fact =
      type:
      rhizome.channel {
        level = host.level;
        inherit type;
        merge = rhizome.merge.one;
        optional = true;
      };
  in

  {
    level = rhizome.level { within = units.platform.datacenter.level; };

    name = fact t.str;
    system = fact t.str;

    # IPv4 address of the primary network interface.
    address = fact t.str;

    # SSH host keys, for encrypting secrets to this machine.
    keys = fact (t.list t.str);

    scope = host.level.scope (cfg: {
      label = cfg.name;

      type = {
        name = host.name.type;
        system = host.system.type;
        address = host.address.type;
        keys = t.default host.keys.type [ ];
      };

      config = [
        (host.name cfg.name)
        (host.system cfg.system)
        (host.address cfg.address)
        (host.keys cfg.keys)

        units.platform.baseline.unit
        units.platform.home-manager.unit
        units.platform.nixos.unit

        units.services.node-exporter.unit
        units.programs.nushell.unit
        units.programs.starship.unit
        units.programs.tmux.unit
      ];
    });
  }
)
