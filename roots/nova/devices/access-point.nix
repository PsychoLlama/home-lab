# UniFi U6-Lite access point.
{ platform, define, ... }:

let
  inherit (platform.services) dhcp discovery;

  address = "10.0.1.2";
in

{
  unit = define.unit {
    provides = [
      (dhcp.reservation {
        inherit address;
        mac = "24:5A:4C:13:7D:A0";
      })

      # It sends no hostname for service discovery to record.
      (discovery.host-record {
        name = "access-point";
        inherit address;
      })
    ];
  };
}
