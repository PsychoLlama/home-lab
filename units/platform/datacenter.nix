# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  inherit (units.platform.network.lib) v4;

  pool = {
    start = t.str;
    end = t.str;
  };

  # A network's place in IPv6. Its addresses are not written anywhere:
  # they come from whatever prefix the ISP delegates, and change with it.
  ipv6 = t.either t.null (
    t.from {
      # Which /64 of the delegated prefix is this network's, counted from
      # zero. A short prefix runs out, and the lowest numbers are served
      # first.
      subnet-id = t.int;
    }
  );
in

{
  scope = define.scope { };

  zone = define.fact {
    scope = self.scope;
    allow-unread = true;

    type = {
      # Public domain owned by the lab.
      domain = t.str;

      # Name of the datacenter. Becomes a subdomain.
      datacenter = t.str;

      # MagicDNS domain of the lab's tailnet.
      tailnet = t.str;
    };
  };

  # Every network, by name, with what `network.v4.parse` derives from its CIDR.
  networks = define.fact {
    scope = self.scope;
    allow-unread = true;

    type = t.attrs-of (
      v4.type
      // {
        name = t.str;

        # The address its CIDR was written with.
        gateway = t.str;

        # Address ranges DHCP may hand out.
        pools = t.list pool;

        # Null for a network without IPv6.
        inherit ipv6;
      }
    );
  };

  lib = {
    /**
      Everything about a network that follows from its CIDR.

      # Type

      ```
      network :: String -> { cidr :: String, pools? :: [Pool], ipv6? :: { subnet-id :: Int } | Null } -> Network
      ```
    */
    network =
      name:
      {
        cidr,
        pools ? [ ],
        ipv6 ? null,
      }:
      let
        parsed = v4.parse cidr;
      in
      parsed
      // {
        inherit name pools ipv6;
        gateway = parsed.addresses.host;
      };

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
        networks = lib.mapAttrs self.lib.network input;

        claims = lib.groupBy (network: toString network.ipv6.subnet-id) (
          lib.filter (network: network.ipv6 != null) (lib.attrValues networks)
        );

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

  instance = self.scope.instance (input: {
    label = input.name;

    type = {
      name = t.str;
      domain = t.str;
      tailnet = t.str;

      # Each network's `cidr` holds the gateway's address.
      networks = t.attrs-of {
        cidr = t.str;
        pools = t.default (t.list pool) [ ];
        ipv6 = t.default ipv6 null;
      };
    };

    includes = [
      (self.zone {
        inherit (input) domain tailnet;
        datacenter = input.name;
      })

      (self.networks (self.lib.networks input.networks))
      units.platform.terraform.unit
    ];
  });
}
