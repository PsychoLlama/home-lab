# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it.
{
  rhizome,
  units,
  self,
  module,
  ...
}:

let
  t = rhizome.types;

  fact =
    name: type:
    module.channel name {
      level = self.level;
      inherit type;
      merge = rhizome.merge.one;
      optional = true;
    };
in

{
  level = module.level "level" { within = units.platform.datacenter.level; };

  name = fact "name" t.str;
  system = fact "system" t.str;

  # IPv4 address of the primary network interface.
  address = fact "address" t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact "keys" (t.list t.str);

  scope = self.level.scope module "scope" (cfg: {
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
