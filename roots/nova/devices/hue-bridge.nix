# The Philips Hue bridge. Home Assistant drives the lights through it, and
# so do I, by name.
{ platform, ... }:

let
  inherit (platform) network;
in

{
  unit = network.device {
    name = "hue-bridge";
    network = "datacenter";
    host = 10;
    mac = "00:17:88:2A:D6:7E";
  };
}
