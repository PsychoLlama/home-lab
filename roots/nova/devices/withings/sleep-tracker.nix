# The Withings sleep tracker, under the mattress. A fixed address, so it
# can be told from the others.
{ platform, ... }:

let
  inherit (platform) network;
in

{
  unit = network.device {
    network = "iot";
    host = 33;
    mac = "00:24:E4:AB:2E:FE";
  };
}
