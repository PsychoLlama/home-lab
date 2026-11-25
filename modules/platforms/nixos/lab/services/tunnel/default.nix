{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.lab.services.tunnel;
in

{
  options.lab.services.tunnel = {
    enable = lib.mkEnableOption "Cloudflare Tunnel for public ingress";
  };

  config = lib.mkIf cfg.enable {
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
  };
}
