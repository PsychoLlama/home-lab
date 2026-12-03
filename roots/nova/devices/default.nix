# What is on the network and isn't managed by Nix. Each device is a file
# that says everything the lab needs to know about it.
{ root, define, ... }:

let
  inherit (root.devices)
    access-point
    hue-bridge
    laptop
    phone
    sensors
    withings
    xbox
    ;
in

{
  unit = define.group {
    includes = [
      access-point.unit
      hue-bridge.unit
      laptop.unit
      phone.unit
      xbox.unit

      sensors.esp-001.unit
      sensors.esp-002.unit

      withings.scale.unit
      withings.blood-pressure-monitor.unit
      withings.sleep-tracker.unit
    ];
  };
}
