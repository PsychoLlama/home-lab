# Joins the machine to the tailnet, carrying whatever tags the units on it
# ask for.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform)
    host
    nixos
    secrets
    vpn
    ;

  client = rhizome.component "vpn" (input: {
    # Offer this machine as a way out to the internet.
    type.input.exit-node = t.default t.bool false;

    uses = {
      inherit (host) name;
      tags = vpn.tag;
    };

    config =
      { name, tags }:
      [
        (vpn.node {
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
in

input: [
  (client input)

  # Tailscale OAuth client secret for automatic node authentication.
  # Create at: https://login.tailscale.com/admin/settings/oauth
  # Scope: auth_keys (write), with tags containing all lab node tags.
  (secrets.use { file = "modules/platforms/nixos/lab/services/vpn/tailscale-oauth.age"; })
]
