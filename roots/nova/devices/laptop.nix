# My laptop, on the tailnet. The lab is run from it, so it reaches
# everything.
{ platform, define, ... }:

let
  inherit (platform.services) vpn;
in

{
  unit = define.component {
    provides = [
      (vpn.node {
        name = "laptop";
        kind = "device";
        tags = [ ];
      })

      (vpn.server.grant {
        from.node = "laptop";
        to.everyone = true;
      })

      (vpn.server.egress { node = "laptop"; })
    ];
  };
}
