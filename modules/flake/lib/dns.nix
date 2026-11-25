{ lib, ... }:

let
  /**
    The names a DNS server answers for, as suffixes: every discovery zone,
    plus one entry per record.

    Split-horizon resolvers delegate exactly these. Delegating a whole zone
    instead would shadow public records for any name in that zone hosted
    outside the lab.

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
in

{
  flake.lib.dns.authoritative = authoritative;
}
