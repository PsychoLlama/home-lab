# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{
  lib,
  rhizome,
  units,
  self,
  define,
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
  scope = define.scope { within = rhizome.root; };

  zone = define.fact (
    { one, ... }: {
      scope = self.scope;
      holds = one;
      allow-unread = true;

      type = {
        # Public domain owned by the lab.
        domain = t.str;

        # Name of the datacenter. Becomes a subdomain.
        datacenter = t.str;

        # MagicDNS domain of the lab's tailnet.
        tailnet = t.str;
      };
    }
  );

  # Every network, by name, with what `network.v4.parse` derives from its CIDR.
  networks = define.fact (
    { one, ... }: {
      scope = self.scope;
      holds = one;
      allow-unread = true;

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
    }
  );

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
      };
    };

    includes = [
      (self.zone {
        inherit (input) domain tailnet;
        datacenter = input.name;
      })

      (self.networks (lib.mapAttrs self.lib.network input.networks))
      units.platform.terraform.unit
    ];
  });
}
