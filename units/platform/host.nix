# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it.
{
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  host = self;

  fact =
    type:
    define.fact {
      scope = host.scope;
      inherit type;
      allow-unread = true;
    };
in

{
  scope = define.scope { };

  name = fact t.str;
  system = fact t.str;

  # IPv4 address of the primary network interface.
  address = fact t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact (t.list t.str);

  instance = host.scope.instance (input: {
    label = input.name;

    type = {
      name = host.name.type;
      system = host.system.type;
      address = host.address.type;
      keys = t.default host.keys.type [ ];
    };

    includes = [
      (host.name input.name)
      (host.system input.system)
      (host.address input.address)
      (host.keys input.keys)

      units.platform.baseline.unit
      units.platform.nixos.unit

      units.services.node-exporter.unit
      units.programs.tmux.unit

      (units.platform.user.instance { name = "root"; } [
        units.programs.nushell.unit
        units.programs.starship.unit
      ])
    ];
  });
}
