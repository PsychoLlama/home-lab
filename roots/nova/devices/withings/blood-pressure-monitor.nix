# The Withings blood pressure monitor. A fixed address, so it can be told from
# the others.
{ platform, define, ... }:

let
  inherit (platform.services.dhcp) reservation;
in

{
  unit = define.component {
    provides = [
      (reservation {
        mac = "00:24:E4:C9:CA:0A";
        address = "10.0.2.241";
      })
    ];
  };
}
