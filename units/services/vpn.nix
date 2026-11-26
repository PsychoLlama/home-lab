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

rhizome.unit "vpn" (vpn: {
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
      name = host.name.type;
      tags = t.list vpn.tag.type;
    };
  };

  # Joins the machine to the tailnet, carrying whatever tags the units on
  # it ask for.
  client = rhizome.component (cfg: {
    # Offer this machine as a way out to the internet.
    type.exit-node = t.default t.bool false;

    uses = {
      inherit (host) name;
      tags = vpn.tag;
    };

    config =
      { name, tags }:
      [
        (vpn.node {
          inherit name;
          tags = lib.optional cfg.exit-node "exit-node" ++ tags;
        })

        (nixos.module {
          lab.services.vpn.client = {
            enable = true;
            exitNode = cfg.exit-node;
          };
        })
      ];
  });

  unit = cfg: [
    (vpn.client cfg)

    # Tailscale OAuth client secret for automatic node authentication.
    # Create at: https://login.tailscale.com/admin/settings/oauth
    # Scope: auth_keys (write), with tags containing all lab node tags.
    (secrets.use { file = "modules/platforms/nixos/lab/services/vpn/tailscale-oauth.age"; })
  ];
})
