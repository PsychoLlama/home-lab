# UniFi U6-Lite access point.
{ platform, define, ... }:

let
  address = "10.0.1.2";
in

{
  unit = define.unit {
    provides = [
      (platform.services.dhcp.reservation {
        inherit address;
        mac = "24:5A:4C:13:7D:A0";
      })

      # It sends no hostname for service discovery to record.
      (platform.services.discovery.host-record {
        name = "access-point";
        inherit address;
      })
    ];
  };
}
