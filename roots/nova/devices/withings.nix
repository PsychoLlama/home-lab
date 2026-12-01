# Withings health devices. Fixed addresses, so they can be told apart.
{ platform, define, ... }:

let
  inherit (platform.services.dhcp) reservation;
in

{
  unit = define.component {
    provides = [
      # Scale
      (reservation {
        mac = "00:24:E4:D0:77:56";
        address = "10.0.2.240";
      })

      # Blood pressure monitor
      (reservation {
        mac = "00:24:E4:C9:CA:0A";
        address = "10.0.2.241";
      })

      # Sleep tracker
      (reservation {
        mac = "00:24:E4:AB:2E:FE";
        address = "10.0.2.242";
      })
    ];
  };
}
