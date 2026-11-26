# UniFi U6-Lite access point.
{ rhizome, units, ... }:

rhizome.unit "access-point" {
  unit = rhizome.component [
    (units.platform.device.reservation {
      name = "access-point";
      mac = "24:5A:4C:13:7D:A0";
      address = "10.0.1.2";
      publish = true;
    })
  ];
}
