# The Xbox. It gets a fixed address so Xbox Live's ports can be forwarded
# to it.
{ rhizome, units, ... }:

let
  inherit (units.platform) device;

  address = "10.0.2.250";
in

rhizome.unit "xbox" {
  unit = rhizome.component [
    (device.reservation {
      name = "xbox";
      inherit address;

      # Belongs to one network adapter. Switching between wired and wireless
      # means changing this, and nothing else.
      mac = "C4:CB:76:F1:58:EC";
    })

    # Multiplayer on Xbox Live.
    (device.forward {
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
}
