# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it.
{ rhizome, units, ... }:

let
  t = rhizome.types;
in

rhizome.unit "host" (
  self:

  let
    fact =
      type:
      rhizome.channel {
        level = self.level;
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

    scope = rhizome.scope (input: {
      level = self.level;
      label = input.name;

      type = {
        name = t.str;
        system = t.str;
        address = t.str;
        keys = t.default (t.list t.str) [ ];
      };

      members = [
        (self.name input.name)
        (self.system input.system)
        (self.address input.address)
        (self.keys input.keys)

        units.system.baseline.unit
        units.services.node-exporter.unit
        units.platform.nixos.unit
      ];
    });
  }
)
