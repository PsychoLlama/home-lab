{ root, ... }:

let
  inherit (root.devices) sensors;
in

{
  unit = sensors.main {
    name = "esp-001";
    room = "Bedroom";
  };
}
