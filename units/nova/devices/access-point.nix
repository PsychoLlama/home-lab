# UniFi U6-Lite access point.
{ units, define, ... }:

let
  address = "10.0.1.2";
in

{
  unit = define.unit {
    provides = [
      (units.services.dhcp.reservation {
        inherit address;
        mac = "24:5A:4C:13:7D:A0";
      })

      # It sends no hostname for service discovery to record.
      (units.services.discovery.host-record {
        name = "access-point";
        inherit address;
      })
    ];
  };
}
