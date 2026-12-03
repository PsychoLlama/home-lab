# The Withings blood pressure monitor. A fixed address, so it
# can be told from the others.
{ platform, ... }:

let
  inherit (platform) network;
in

{
  unit = network.device {
    network = "iot";
    host = 32;
    mac = "00:24:E4:C9:CA:0A";
  };
}
