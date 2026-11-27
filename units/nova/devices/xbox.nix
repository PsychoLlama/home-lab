# The Xbox. It gets a fixed address so Xbox Live's ports can be forwarded
# to it.
{ units, module, ... }:

let
  inherit (units.services) dhcp gateway;

  address = "10.0.2.250";
in

{
  unit = module.component "unit" {
    config = [
      (dhcp.reservation {
        inherit address;

        # Belongs to one network adapter. Switching between wired and wireless
        # means changing this, and nothing else.
        mac = "C4:CB:76:F1:58:EC";
      })

      # Multiplayer on Xbox Live.
      (gateway.port-forward {
        inherit address;
        tcp = [ 3074 ];
        udp = [
          3074
          3075
          88
          500
          3544
          4500
        ];
      })
    ];
  };
}
