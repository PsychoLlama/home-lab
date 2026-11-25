{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level;
in

{
  # A record in the lab's own zone, for whichever machine serves it.
  record = rhizome.channel "dns.record" {
    level = level.fleet;
    type.input = t.attrs-of t.str;
    merge = rhizome.merge.list;
    optional = true;
  };

  # The address of a DNS server, for DHCP to hand out.
  nameserver = rhizome.channel "dns.nameserver" {
    level = level.fleet;
    type.input = t.str;
    merge = rhizome.merge.list;
    optional = true;
  };

  # The names the lab's server answers for, as DNS suffixes. Split-horizon
  # resolvers delegate exactly these: delegating the whole zone would shadow
  # public records for names hosted outside the lab.
  authority = rhizome.channel "dns.authority" {
    level = level.fleet;
    type.input = {
      host = t.str;
      suffixes = t.list t.str;
    };
    merge = rhizome.merge.one;
    optional = true;
  };
}
