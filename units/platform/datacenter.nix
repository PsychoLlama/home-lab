# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{
  lib,
  rhizome,
  units,
  self,
  module,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform.network.lib) v4;

  pool = {
    start = t.str;
    end = t.str;
  };
in

{
  level = module.level "level" { within = rhizome.root; };

  zone = module.channel "zone" {
    level = self.level;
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
  networks = module.channel "networks" {
    level = self.level;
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

  scope = self.level.scope module "scope" (cfg: {
    label = cfg.name;

    input = {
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
      (self.zone {
        inherit (cfg) domain tailnet;
        datacenter = cfg.name;
      })

      (self.networks (lib.mapAttrs self.lib.network cfg.networks))
      units.platform.terraform.unit
    ];
  });
}
