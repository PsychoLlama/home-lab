{ root, ... }:

let
  inherit (root.devices) sensors;
in

{
  unit = sensors.main {
    name = "esp-002";
    room = "Living Room";
    host = 22;
    mac = "80:f1:b2:61:9b:ec";
  };
}
