# A machine in the datacenter. Its scope says what it is, and hands what was
# written inside to whoever builds it. What a machine is given is the
# business of whoever makes an instance: see `test.host` for a bare one.
{
  types,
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

  # IPv4 address of the primary network interface, for a machine that
  # keeps one.
  address = fact t.str;

  # MAC address of the primary network interface. It is how the machine
  # is known where its addresses are not: to DHCP, and over IPv6.
  mac = fact t.str;

  # SSH host keys, for encrypting secrets to this machine.
  keys = fact (t.list t.str);
}
