# UniFi U6-Lite access point.
{
  platform,
  self,
  define,
  ...
}:

let
  access-point = self;
  inherit (platform.services) dhcp discovery;
  inherit (access-point.vars) address;
in

{
  vars.address = "10.0.1.2";

  unit = define.component {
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
