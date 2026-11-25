# Push notifications.
{ rhizome, units, ... }:

let
  inherit (units.platform)
    host
    ingress
    lab
    nixos
    prometheus
    vpn
    ;

  tag = "ntfy";
in

rhizome.component "ntfy" {
  uses = {
    inherit (lab) zone;
    inherit (host) name;
  };

  config =
    { zone, name }:
    [
      (vpn.tag tag)

      (ingress.private {
        name = "ntfy.${zone.domain}";
        backend = "${name}:2586";
        inherit tag;
        streaming = true;
      })

      (prometheus.target {
        job = "ntfy";
        host = name;
        port = 9095;
        inherit tag;
      })

      (nixos.module {
        lab.services.ntfy = {
          enable = true;
          prometheus.enable = true;
        };
      })
    ];
}
