{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter;
in

rhizome.unit "dns" {
  # A record in the lab's own zone, for whichever machine serves it.
  record = rhizome.channel {
    level = datacenter.level;
    type = t.attrs-of t.str;
    merge = rhizome.merge.list;
    optional = true;
  };

  # The address of a DNS server, for DHCP to hand out.
  nameserver = rhizome.channel {
    level = datacenter.level;
    type = t.str;
    merge = rhizome.merge.list;
    optional = true;
  };

  # The names the lab's server answers for, as DNS suffixes. Split-horizon
  # resolvers delegate exactly these: delegating the whole zone would shadow
  # public records for names hosted outside the lab.
  authority = rhizome.channel {
    level = datacenter.level;
    type = {
      host = units.platform.host.name.type;
      suffixes = t.list t.str;
    };
    merge = rhizome.merge.one;
    optional = true;
  };

  lib = {
    /**
      The names a DNS server answers for, as suffixes: every discovery
      zone, plus one entry per record.

      # Type

      ```
      authoritative :: { discovery :: [String], zones :: { [String] :: [Record] } } -> [String]
      ```
    */
    authoritative =
      { discovery, zones }:
      lib.unique (
        discovery
        ++ lib.concatLists (
          lib.mapAttrsToList (
            zone:
            map (
              record:
              # A wildcard claims the whole zone, and "@" *is* the zone. Both
              # collapse to the zone name, which still suffix-matches.
              if record.name == "*" || record.name == "@" then zone else "${record.name}.${zone}"
            )
          ) zones
        )
      );
  };
}
