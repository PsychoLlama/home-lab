# The way in from the internet: a Cloudflare Tunnel. What it serves is
# configured remotely by Terraform, from `ingress.public`.
{
  platform,
  self,
  define,
  ...
}:

let
  public = self;
  inherit (platform)
    nixos
    secrets
    ;
  inherit (platform.services) vpn;
in

{
  main = define.unit {
    provides = [
      (vpn.tag "public-gateway")

      (nixos.module (
        { config, pkgs, ... }:
        {
          age.secrets.cloudflare-tunnel-token.file = ./cloudflare-tunnel-token.age;

          # Token-based tunnel (remotely-managed ingress via Terraform)
          systemd.services.cloudflared-tunnel = {
            description = "Cloudflare Tunnel";
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            wantedBy = [ "multi-user.target" ];

            serviceConfig = {
              ExecStart = pkgs.writeShellScript "cloudflared-tunnel" ''
                exec ${pkgs.cloudflared}/bin/cloudflared tunnel \
                  --no-autoupdate \
                  run --token "$(cat $CREDENTIALS_DIRECTORY/token)"
              '';
              Restart = "on-failure";
              RestartSec = "5s";
              DynamicUser = true;
              LoadCredential = "token:${config.age.secrets.cloudflare-tunnel-token.path}";
            };
          };
        }
      ))
    ];
  };

  unit = define.group {
    includes = [
      # Cloudflare Tunnel token.
      (secrets.use { file = "nova/stacks/ingress/public/cloudflare-tunnel-token.age"; })

      public.main
    ];
  };
}
