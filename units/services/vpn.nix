# The tailnet. Access between machines is granted by tag, and Terraform
# applies the tags, so a machine only has to say which ones it carries.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform)
    datacenter
    host
    nixos
    secrets
    ;
in

rhizome.unit "vpn" (self: {
  # A tag this machine carries, written by whatever runs on it.
  tag = rhizome.channel {
    level = host.level;
    type = t.str;
    merge = rhizome.merge.list;
  };

  # A machine on the tailnet, with every tag it carries.
  node = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.list;
    optional = true;

    type = {
      name = t.str;
      tags = t.list t.str;
    };
  };

  # Joins the machine to the tailnet, carrying whatever tags the units on
  # it ask for.
  client = rhizome.component (input: {
    # Offer this machine as a way out to the internet.
    type.exit-node = t.default t.bool false;

    uses = {
      inherit (host) name;
      tags = self.tag;
    };

    config =
      { name, tags }:
      [
        (self.node {
          inherit name;
          tags = lib.optional input.exit-node "exit-node" ++ tags;
        })

        (nixos.module {
          lab.services.vpn.client = {
            enable = true;
            exitNode = input.exit-node;
          };
        })
      ];
  });

  unit = input: [
    (self.client input)

    # Tailscale OAuth client secret for automatic node authentication.
    # Create at: https://login.tailscale.com/admin/settings/oauth
    # Scope: auth_keys (write), with tags containing all lab node tags.
    (secrets.use { file = "modules/platforms/nixos/lab/services/vpn/tailscale-oauth.age"; })
  ];
})
