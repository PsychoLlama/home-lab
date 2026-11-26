# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform.network) v4;

  pool = {
    start = t.str;
    end = t.str;
  };
in

rhizome.unit "datacenter" (datacenter: {
  level = rhizome.level { within = rhizome.root; };

  zone = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.one;
    optional = true;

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
  networks = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.one;
    optional = true;

    type = t.attrs-of (
      v4.type
      // {
        name = t.str;

        # The address its CIDR was written with.
        gateway = t.str;

        # Address ranges DHCP may hand out.
        pools = t.list pool;
      }
    );
  };

  lib = {
    /**
      Everything about a network that follows from its CIDR.

      # Type

      ```
      network :: String -> { cidr :: String, pools? :: [Pool] } -> Network
      ```
    */
    network =
      name:
      {
        cidr,
        pools ? [ ],
      }:
      let
        parsed = v4.parse cidr;
      in
      parsed
      // {
        inherit name pools;
        gateway = parsed.addresses.host;
      };
  };

  scope = datacenter.level.scope (cfg: {
    label = cfg.name;

    type = {
      name = t.str;
      domain = t.str;
      tailnet = t.str;

      # Each network's `cidr` holds the gateway's address.
      networks = t.attrs-of {
        cidr = t.str;
        pools = t.default (t.list pool) [ ];
      };
    };

    config = [
      (datacenter.zone {
        inherit (cfg) domain tailnet;
        datacenter = cfg.name;
      })

      (datacenter.networks (lib.mapAttrs datacenter.lib.network cfg.networks))
      units.platform.terraform.unit
    ];
  });
})
