{ root, ... }:

let
  inherit (root.devices) sensors;
in

{
  unit = sensors.main {
    name = "esp-001";
    room = "Bedroom";
    host = 21;
    mac = "80:f1:b2:61:a0:b0";
  };
}
