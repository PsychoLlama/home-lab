# Facts about the machine a host scope belongs to. The scope itself is
# `nixos.host`, which writes them.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level;

  fact =
    name: type:
    rhizome.channel "host.${name}" {
      level = level.host;
      type.input = type;
      merge = rhizome.merge.one;
      optional = true;
    };
in

{
  name = fact "name" t.str;

  # IPv4 address of the primary network interface.
  address = fact "address" t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact "keys" (t.list t.str);
}
