# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  datacenter = self;
  inherit (root.network.lib) v4;

  pool = {
    start = t.str;
    end = t.str;
  };

  # The host numbers below this one are static: never in a pool, and
  # kept by whoever claims them with `network.static-ip` or
  # `network.device`. Counted from the network address.
  static = t.int;

  # A network's place in IPv6. Its addresses are not written anywhere:
  # they come from whatever prefix the ISP delegates, and change with it.
  ipv6 = {
    # Which /64 of the delegated prefix is this network's, counted from
    # zero. A short prefix runs out, and the lowest numbers are served
    # first.
    subnet-id = t.int;
  };
in

{
  scope = define.scope { };

  zone = define.fact {
    scope = datacenter.scope;

    type = {
      # Public domain owned by the lab.
      domain = t.str;

      # Name of the datacenter. Becomes a subdomain.
      datacenter = t.str;

      # The domain machines on the tailnet are named under.
      tailnet = t.str;
    };
  };

  # The DNS domain the datacenter's machines and devices are named
  # under: `host.nova.example.com`.
  host-domain = define.derived {
    scope = datacenter.scope;
    uses = { inherit (datacenter) zone; };
    value = { zone }: "host.${zone.datacenter}.${zone.domain}";
  };

  # The IANA time zone the datacenter is in: `America/New_York`. For
  # whatever shows or schedules by local time.
  timezone = define.fact {
    scope = datacenter.scope;
    type = t.str;
  };

  # Every network, by name, with what `network.v4.parse` derives from its CIDR.
  networks = define.fact {
    scope = datacenter.scope;

    type = t.attrs-of (
      v4.type
      // {
        name = t.str;

        # The address its CIDR was written with.
        gateway = t.str;

        # Address ranges DHCP may hand out.
        pools = t.list pool;

        inherit static ipv6;
      }
    );
  };

  lib = {
    /**
      Everything about a network that follows from its CIDR.

      # Type

      ```
      Throws when a pool reaches into the host numbers kept static.

      # Type

      ```
      network :: String -> { cidr :: String, pools? :: [Pool], static? :: Int, ipv6 :: { subnet-id :: Int } } -> Network
      ```
    */
    network =
      name:
      {
        cidr,
        ipv6,
        pools ? [ ],
        static ? 0,
      }:
      let
        parsed = v4.parse cidr;
        leased = lib.filter (pool: v4.number cidr pool.start < static) pools;
      in
      lib.throwIf (leased != [ ])
        "datacenter: a pool of `${name}` starts at ${(lib.head leased).start}, among the ${toString static} host numbers kept static"
        (
          parsed
          // {
            inherit
              name
              pools
              static
              ipv6
              ;

            gateway = parsed.addresses.host;
          }
        );

    /**
      Every network of a datacenter, from what was written about each.
      Throws when two claim the same IPv6 subnet.

      # Type

      ```
      networks :: { [String] :: { cidr :: String, ... } } -> { [String] :: Network }
      ```
    */
    networks =
      input:
      let
        networks = lib.mapAttrs datacenter.lib.network input;

        claims = lib.groupBy (network: toString network.ipv6.subnet-id) (lib.attrValues networks);

        shared = lib.filterAttrs (_: claimants: lib.length claimants > 1) claims;
      in
      lib.throwIf (shared != { }) "datacenter: networks share an IPv6 subnet: ${
        lib.concatStringsSep ", " (
          lib.mapAttrsToList (
            id: claimants: "${id} (${lib.concatMapStringsSep ", " (network: network.name) claimants})"
          ) shared
        )
      }" networks;
  };

  instance = datacenter.scope.instance (input: {
    label = input.name;

    type = {
      name = t.str;
      domain = t.str;
      tailnet = t.str;
      timezone = datacenter.timezone.type;

      # Each network's `cidr` holds the gateway's address.
      networks = t.attrs-of {
        cidr = t.str;
        pools = t.default (t.list pool) [ ];
        static = t.default static 0;
        inherit ipv6;
      };
    };

    includes = [
      (datacenter.zone {
        inherit (input) domain tailnet;
        datacenter = input.name;
      })

      (datacenter.timezone input.timezone)
      (datacenter.networks (datacenter.lib.networks input.networks))
    ];
  });
}
