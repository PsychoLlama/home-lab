# My phone, on the tailnet. It uses what the lab serves, and keeps its
# folders in step with the laptop and the NAS.
{ platform, define, ... }:

let
  inherit (platform.services) proxy vpn;
in

{
  unit = define.component {
    provides = [
      (vpn.node {
        name = "phone";
        kind = "device";
        tags = [ ];
      })

      (vpn.server.grant {
        from.node = "phone";
        to.role = "ingress";

        ports = [
          80
          proxy.vars.port
        ];
      })

      # Syncthing.
      (vpn.server.grant {
        from.node = "phone";
        to.node = "laptop";
        ports = [ 22000 ];
      })

      (vpn.server.grant {
        from.node = "phone";
        to.role = "nas";
        ports = [ 22000 ];
      })

      (vpn.server.egress { node = "phone"; })
    ];
  };
}
