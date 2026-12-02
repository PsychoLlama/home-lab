# The Withings sleep tracker, under the mattress. A fixed address, so it can be told from
# the others.
{ platform, define, ... }:

let
  inherit (platform.services.dhcp) reservation;
in

{
  unit = define.component {
    provides = [
      (reservation {
        mac = "00:24:E4:AB:2E:FE";
        address = "10.0.2.242";
      })
    ];
  };
}
