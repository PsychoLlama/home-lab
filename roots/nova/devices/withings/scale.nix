# The Withings scale: weight and body composition. A fixed address, so it can be told from
# the others.
{ platform, define, ... }:

let
  inherit (platform.services.dhcp) reservation;
in

{
  unit = define.component {
    provides = [
      (reservation {
        mac = "00:24:E4:D0:77:56";
        address = "10.0.2.240";
      })
    ];
  };
}
