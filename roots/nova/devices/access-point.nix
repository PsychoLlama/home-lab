# UniFi U6-Lite access point. It sends DHCP no hostname, and is named
# here.
{ platform, ... }:

let
  inherit (platform) network;
in

{
  unit = network.device {
    name = "access-point";
    network = "home";
    host = 2;
    mac = "24:5A:4C:13:7D:A0";
  };
}
