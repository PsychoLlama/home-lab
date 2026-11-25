# The way in from the internet: a Cloudflare Tunnel. What it serves is
# configured remotely by Terraform, from `ingress.public`.
{ rhizome, units, ... }:

let
  inherit (units.platform) nixos secrets vpn;
in

[
  # Cloudflare Tunnel token.
  (secrets.use { file = "modules/platforms/nixos/lab/services/tunnel/cloudflare-tunnel-token.age"; })

  (rhizome.component "ingress.public" [
    (vpn.tag "public-gateway")
    (nixos.module { lab.services.tunnel.enable = true; })
  ])
]
