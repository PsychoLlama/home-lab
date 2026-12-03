# The Withings scale: weight and body composition. A fixed address, so it
# can be told from the others.
{ platform, ... }:

let
  inherit (platform) network;
in

{
  unit = network.device {
    network = "iot";
    host = 31;
    mac = "00:24:E4:D0:77:56";
  };
}
