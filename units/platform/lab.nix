# What is true of the whole lab, and the scope that says so.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level terraform;

  zone-type = {
    # Public domain owned by the lab.
    domain = t.str;

    # Name of the datacenter hosting the lab. Becomes a subdomain.
    datacenter = t.str;

    # MagicDNS domain of the lab's tailnet.
    tailnet = t.str;
  };
in

rec {
  zone = rhizome.channel "lab.zone" {
    level = level.fleet;
    type.input = zone-type;
    merge = rhizome.merge.one;
    optional = true;
  };

  # Every network in the lab, by name. Each is `{ ipv4 = { cidr; dhcp.pools; }; }`,
  # where the address in `cidr` is the gateway.
  networks = rhizome.channel "lab.networks" {
    level = level.fleet;
    type.input = t.attrs;
    merge = rhizome.merge.one;
    optional = true;
  };

  fleet = rhizome.scope "fleet" (input: {
    level = level.fleet;
    type.input = zone-type // {
      networks = t.attrs;
    };

    members = [
      (zone (removeAttrs input [ "networks" ]))
      (networks input.networks)
      terraform.component
    ];
  });
}
