# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it.
{
  rhizome,
  units,
  self,
  define,
  ...
}:

let
  t = rhizome.types;

  fact =
    type:
    define.fact {
      level = self.level;
      inherit type;
      merge = rhizome.merge.one;
      optional = true;
    };
in

{
  level = define.level { within = units.platform.datacenter.level; };

  name = fact t.str;
  system = fact t.str;

  # IPv4 address of the primary network interface.
  address = fact t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact (t.list t.str);

  instance = self.level.instance (cfg: {
    label = cfg.name;

    input = {
      name = self.name.type;
      system = self.system.type;
      address = self.address.type;
      keys = t.default self.keys.type [ ];
    };

    config = [
      (self.name cfg.name)
      (self.system cfg.system)
      (self.address cfg.address)
      (self.keys cfg.keys)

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
