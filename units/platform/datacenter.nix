# A datacenter: every machine in it, and what is true of all of them. What
# one host offers, another may use.
{ rhizome, units, ... }:

let
  t = rhizome.types;
in

rhizome.unit "datacenter" (self: {
  level = rhizome.level { within = rhizome.root; };

  zone = rhizome.channel {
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

  # Every network, by name. Each is `{ ipv4 = { cidr; dhcp.pools; }; }`,
  # where the address in `cidr` is the gateway.
  networks = rhizome.channel {
    level = self.level;
    type = t.attrs;
    merge = rhizome.merge.one;
    optional = true;
  };

  scope = rhizome.scope (input: {
    level = self.level;
    label = input.name;

    type = {
      name = t.str;
      domain = t.str;
      tailnet = t.str;
      networks = t.attrs;
    };

    members = [
      (self.zone {
        inherit (input) domain tailnet;
        datacenter = input.name;
      })

      (self.networks input.networks)
      units.platform.terraform.unit
    ];
  });
})
