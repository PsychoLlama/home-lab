{ root, ... }:

let
  inherit (root.devices) sensors;
in

{
  unit = sensors.main {
    name = "esp-002";
    room = "Living Room";
  };
}
