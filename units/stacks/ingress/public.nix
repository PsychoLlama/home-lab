# The way in from the internet: a Cloudflare Tunnel. What it serves is
# configured remotely by Terraform, from `ingress.public`.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    nixos
    secrets
    ;
  inherit (units.services) vpn;
in

rhizome.unit "ingress.public" (public: {
  main = rhizome.component [
    (vpn.tag "public-gateway")
    (nixos.module { lab.services.tunnel.enable = true; })
  ];

  unit = [
    # Cloudflare Tunnel token.
    (secrets.use { file = "modules/platforms/nixos/lab/services/tunnel/cloudflare-tunnel-token.age"; })

    public.main
  ];
})
