# Withings health devices. Fixed addresses, so they can be told apart.
{ rhizome, units, ... }:

let
  inherit (units.platform.device) reservation;
in

rhizome.unit "withings" {
  unit = rhizome.component [
    (reservation {
      name = "withings-scale";
      mac = "00:24:E4:D0:77:56";
      address = "10.0.2.240";
    })

    (reservation {
      name = "withings-bpm";
      mac = "00:24:E4:C9:CA:0A";
      address = "10.0.2.241";
    })

    (reservation {
      name = "withings-sleep";
      mac = "00:24:E4:AB:2E:FE";
      address = "10.0.2.242";
    })
  ];
}
