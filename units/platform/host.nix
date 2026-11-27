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
    define.fact (
      { one, ... }: {
        scope = self.scope;
        inherit type;
        holds = one;
        allow-unread = true;
      }
    );
in

{
  scope = define.scope { within = units.platform.datacenter.scope; };

  name = fact t.str;
  system = fact t.str;

  # IPv4 address of the primary network interface.
  address = fact t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact (t.list t.str);

  instance = self.scope.instance (input: {
    label = input.name;

    type = {
      name = self.name.type;
      system = self.system.type;
      address = self.address.type;
      keys = t.default self.keys.type [ ];
    };

    includes = [
      (self.name input.name)
      (self.system input.system)
      (self.address input.address)
      (self.keys input.keys)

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
